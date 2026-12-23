@tool
extends Node3D

## Independent comparison scene. It loads only church_exterior_pixel.glb;
## church.tscn, church_ruins_pixel.glb and the island remain untouched.

const MODEL_SCENE := preload("res://assets/church_exterior/church_exterior_pixel.glb")
const WATER_SURFACE_SCRIPT := preload("res://scripts/ocean_water.gd")
const FULL_SEA_SHADER := preload("res://shaders/exterior_full_sea.gdshader")
const FULL_SEA_NOISE := preload("res://assets/church_exterior/tide_noise_map.png")
const TIDE_VOLUME_SCRIPT := preload("res://scripts/exterior_tide_volume.gd")
const ORBIT_CAMERA := preload("res://scripts/orbit_camera.gd")
const SCENE_SWITCHER_SCRIPT := preload("res://scripts/scene_switcher.gd")
const WATER_COLOR_CONTROLS_SCRIPT := preload("res://scripts/water_color_controls.gd")
const EXTERIOR_FOG_SCRIPT := preload("res://scripts/exterior_fog.gd")
const SUBMERGED_RUINS_SCRIPT := preload("res://scripts/submerged_ruins.gd")
const BOAT_CONTROLLER_SCRIPT := preload("res://scripts/boat_controller.gd")
const BOAT_MODEL := preload("res://assets/mystic_boat_pixel.glb")
const MODEL_SCALE := 11.0
const MODEL_ROOT_POS := Vector3(0.0, 4.34, 0.0)
const WATER_LEVEL := 1.72
const TIDE_FLOOR_LEVEL := -1.68
const TIDE_CENTER := Vector2(-0.40, 0.0)
const TIDE_RADII := Vector2(10.0, 8.2)
const CAMERA_POS := Vector3(18.6, 17.82, 21.2)
const CAMERA_TARGET := Vector3(0.0, 2.35, 0.0)
const CAMERA_SIZE := 16.5
const BOAT_SPAWN := Vector3(-5.20, 1.85, 3.60)
const BOAT_SPAWN_YAW := PI + 0.42
const BOAT_MODEL_SCALE := 0.29
const INK := Color("#0c1420")
const JELLY_NAMES := ["Jelly0", "Jelly1", "Jelly2", "Jelly3", "Jelly4"]
const WEED_NAMES := ["Weed0", "Weed1", "Weed2", "Weed3", "Weed4"]

var ruins_root: Node3D
var camera: Camera3D
var facade_mesh: MeshInstance3D
var water
var tide_volume
var boat_root: CharacterBody3D
var boat_visual: Node3D
var jellies: Array[Dictionary] = []
var motes: Array[Dictionary] = []
var time := 0.0
var rose_light: OmniLight3D
var key_light: DirectionalLight3D
var fog: MeshInstance3D
var submerged_ruins: Node3D
var _bob_velocity := 0.0
var _boat_pitch_velocity := 0.0
var _boat_roll_velocity := 0.0


func _ready() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	jellies.clear()
	motes.clear()
	boat_root = null
	boat_visual = null
	_bob_velocity = 0.0
	_boat_pitch_velocity = 0.0
	_boat_roll_velocity = 0.0
	time = 0.0
	submerged_ruins = null
	_setup_input()
	_setup_environment()
	_setup_camera()
	_build_base()
	_build_models()
	_build_approach()
	_build_boat()
	_build_motes()
	_build_fog()
	if not Engine.is_editor_hint():
		_build_ui()
	set_process(not Engine.is_editor_hint())


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	time += delta
	if submerged_ruins:
		submerged_ruins.call("set_ocean_time", time)
	if tide_volume:
		tide_volume.call("set_ocean_time", time)
		tide_volume.call("sync_from_water", water)
	_update_boat(delta)
	for data in jellies:
		var jelly := data["node"] as MeshInstance3D
		var base_pos: Vector3 = data["base_pos"]
		var base_rot: Vector3 = data["base_rot"]
		var phase: float = data["phase"]
		jelly.position = base_pos + Vector3(0.0, sin(time * 1.15 + phase) * 0.018, 0.0)
		jelly.rotation = base_rot + Vector3(0.0, sin(time * 0.52 + phase) * 0.035, sin(time * 0.90 + phase) * 0.012)
	for data in motes:
		var mote := data["node"] as MeshInstance3D
		var base_pos: Vector3 = data["base_pos"]
		var phase: float = data["phase"]
		mote.position = base_pos + Vector3(sin(time * 0.37 + phase) * 0.12, sin(time * 0.72 + phase) * 0.18, 0.0)
		mote.visible = sin(time * 1.4 + phase) > -0.72
	if rose_light:
		rose_light.light_energy = 0.50 + sin(time * 1.10) * 0.035


func _setup_input() -> void:
	_bind_keys("boat_forward", [KEY_W, KEY_UP])
	_bind_keys("boat_reverse", [KEY_S, KEY_DOWN])
	_bind_keys("boat_left", [KEY_A, KEY_LEFT])
	_bind_keys("boat_right", [KEY_D, KEY_RIGHT])
	_bind_keys("view_rotate_left", [KEY_Q])
	_bind_keys("view_rotate_right", [KEY_E])


func _bind_keys(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.20)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		if not InputMap.action_has_event(action, event):
			InputMap.action_add_event(action, event)


func _setup_environment() -> void:
	RenderingServer.set_default_clear_color(INK)
	var world := WorldEnvironment.new()
	world.name = "ExteriorEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = INK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#b3bfd0")
	environment.ambient_light_energy = 1.02
	world.environment = environment
	add_child(world)
	key_light = DirectionalLight3D.new()
	key_light.name = "WarmStoneKey"
	key_light.rotation_degrees = Vector3(-47.0, -32.0, 0.0)
	key_light.light_color = Color("#ffd6a6")
	key_light.light_energy = 1.62
	key_light.shadow_enabled = true
	key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key_light.directional_shadow_max_distance = 32.0
	key_light.shadow_bias = 0.14
	key_light.shadow_normal_bias = 1.35
	add_child(key_light)
	var fill := DirectionalLight3D.new()
	fill.name = "CoolSkyFill"
	fill.rotation_degrees = Vector3(-30.0, 138.0, 0.0)
	fill.light_color = Color("#789bc9")
	fill.light_energy = 0.43
	add_child(fill)
	rose_light = OmniLight3D.new()
	rose_light.name = "OriginalRoseWindowGlow"
	rose_light.position = Vector3(0.15, 5.85, 1.55)
	rose_light.light_color = Color("#efad8a")
	rose_light.light_energy = 0.50
	rose_light.omni_range = 4.3
	rose_light.omni_attenuation = 1.4
	add_child(rose_light)
	var cyan_fill := OmniLight3D.new()
	cyan_fill.name = "WaterBounce"
	cyan_fill.position = Vector3(3.4, 2.8, 2.8)
	cyan_fill.light_color = Color("#69b8bd")
	cyan_fill.light_energy = 0.30
	cyan_fill.omni_range = 5.2
	add_child(cyan_fill)


func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "ExteriorCamera"
	camera.set_script(ORBIT_CAMERA)
	camera.set("orbit_target", CAMERA_TARGET)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = CAMERA_SIZE
	camera.look_at_from_position(CAMERA_POS, CAMERA_TARGET, Vector3.UP)
	camera.current = not Engine.is_editor_hint()
	add_child(camera)


func _build_base() -> void:
	water = WATER_SURFACE_SCRIPT.new()
	water.name = "ExteriorPixelWater"
	water.water_level = WATER_LEVEL
	water.shallow_color = Color("39bfc9")
	water.deep_color = Color("1b61a2")
	# A light self-tint only; the corrected height-fog pass owns the air haze.
	water.atmosphere_strength = 0.35
	water.atmosphere_camera = CAMERA_POS
	water.atmosphere_tint = Color("#29485d")
	water.atmosphere_sun_color = Color("#ffb15a")
	water.atmosphere_density = 0.17
	water.atmosphere_falloff = 0.55
	water.atmosphere_ground = WATER_LEVEL
	add_child(water)
	# Keep the shared wave engine, buoyancy and foam trail, but paint the
	# exterior's whole surface in the temple's stepped pixel-tide palette.
	var surface := water.get("_surface_material") as ShaderMaterial
	surface.shader = FULL_SEA_SHADER
	surface.set_shader_parameter("pixel_cells", 9.0)
	surface.set_shader_parameter("tide_shift", 0.08)
	surface.set_shader_parameter("wave_noise", FULL_SEA_NOISE)
	surface.set_shader_parameter("foam_amount", 0.32)
	surface.set_shader_parameter("sparkle_amount", 0.055)
	water.call("_sync_static_uniforms")
	water.call("_sync_wave_uniforms")
	submerged_ruins = SUBMERGED_RUINS_SCRIPT.new()
	submerged_ruins.name = "DrownedRuinFoundation"
	submerged_ruins.set("water_level", WATER_LEVEL)
	add_child(submerged_ruins)
	# A translucent water column gives the endless tide a readable depth
	# around the facade: raised surface above, deep graded cut face below.
	tide_volume = TIDE_VOLUME_SCRIPT.new()
	tide_volume.set("surface_level", WATER_LEVEL)
	tide_volume.set("floor_level", TIDE_FLOOR_LEVEL)
	tide_volume.set("center_xz", TIDE_CENTER)
	tide_volume.set("tide_radii", TIDE_RADII)
	add_child(tide_volume)
	tide_volume.call("sync_from_water", water)


func _build_models() -> void:
	ruins_root = MODEL_SCENE.instantiate() as Node3D
	ruins_root.name = "ChurchExteriorAsset"
	ruins_root.position = MODEL_ROOT_POS
	ruins_root.scale = Vector3.ONE * MODEL_SCALE
	add_child(ruins_root)
	_configure_imported(ruins_root)
	facade_mesh = ruins_root.find_child("Facade", true, false) as MeshInstance3D
	if facade_mesh:
		var base := facade_mesh.get_active_material(0) as StandardMaterial3D
		if base and base.albedo_texture:
			var facade := ShaderMaterial.new()
			facade.shader = load("res://shaders/church_exterior_facade.gdshader")
			facade.set_shader_parameter("albedo_tex", base.albedo_texture)
			facade_mesh.material_override = facade
	for i in range(JELLY_NAMES.size()):
		var jelly := ruins_root.find_child(JELLY_NAMES[i], true, false) as MeshInstance3D
		if jelly == null:
			continue
		var base := jelly.get_active_material(0) as StandardMaterial3D
		if base:
			var material := base
			material.emission_enabled = true
			material.emission = Color("#65bac2")
			material.emission_texture = base.albedo_texture
			material.emission_energy_multiplier = 0.42
			jelly.set_surface_override_material(0, material)
		jelly.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jellies.append({"node": jelly, "base_pos": jelly.position, "base_rot": jelly.rotation, "phase": float(i) * 1.31 + 0.4})
	for i in range(WEED_NAMES.size()):
		var weed := ruins_root.find_child(WEED_NAMES[i], true, false) as MeshInstance3D
		if weed == null:
			continue
		var base := weed.get_active_material(0) as StandardMaterial3D
		if base == null:
			continue
		var bounds := weed.mesh.get_aabb()
		var sway := ShaderMaterial.new()
		sway.shader = load("res://shaders/church_exterior_sway.gdshader")
		sway.set_shader_parameter("albedo_tex", base.albedo_texture)
		sway.set_shader_parameter("y_min", bounds.position.y)
		sway.set_shader_parameter("y_max", bounds.end.y)
		sway.set_shader_parameter("phase", float(i) * 1.21)
		weed.set_surface_override_material(0, sway)


func _configure_imported(node: Node) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		for surface in range(instance.mesh.get_surface_count()):
			var source := instance.get_active_material(surface) as StandardMaterial3D
			if source == null:
				continue
			var material := source
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			material.roughness = 0.96
			material.metallic = 0.0
			material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			instance.set_surface_override_material(surface, material)
	for child in node.get_children():
		_configure_imported(child)


func _build_approach() -> void:
	# Small original-stone-coloured steps ground the facade without adding a
	# second building, oversized prop or replacement rose window.
	var blocks := [
		[Vector3(-0.70, 1.14, 1.40), Vector3(0.88, 0.22, 1.76)],
		[Vector3(-0.08, 1.12, 1.42), Vector3(0.70, 0.18, 1.52)],
		[Vector3(0.52, 1.10, 1.38), Vector3(0.64, 0.15, 1.28)],
		[Vector3(1.08, 1.09, 1.48), Vector3(0.52, 0.12, 1.04)],
		[Vector3(1.57, 1.08, 1.40), Vector3(0.44, 0.10, 0.80)],
	]
	for i in range(blocks.size()):
		var material := _mat(Color("#657387") if i % 2 == 0 else Color("#536276"))
		var block := _box("FacadeStep%d" % i, blocks[i][1], blocks[i][0], material)
		block.rotation.y = (float(i % 3) - 1.0) * 0.035
	_box("BrokenStepLeft", Vector3(0.28, 0.14, 0.36), Vector3(0.62, 1.13, 2.30), _mat(Color("#46566b"))).rotation.y = 0.28
	_box("BrokenStepRight", Vector3(0.20, 0.10, 0.31), Vector3(1.58, 1.11, 0.76), _mat(Color("#3e4e62"))).rotation.y = -0.19


func _build_boat() -> void:
	boat_root = CharacterBody3D.new()
	boat_root.set_script(BOAT_CONTROLLER_SCRIPT)
	boat_root.name = "ExteriorSailCat"
	boat_root.position = BOAT_SPAWN
	boat_root.rotation.y = BOAT_SPAWN_YAW
	boat_visual = BOAT_MODEL.instantiate() as Node3D
	boat_visual.name = "BoatVisual"
	boat_visual.scale = Vector3.ONE * BOAT_MODEL_SCALE
	# The imported prow points along local +Z; steering moves along -Z.
	boat_visual.rotation.y = PI
	boat_root.add_child(boat_visual)
	add_child(boat_root)
	_configure_imported(boat_visual)
	var initial_surface: float = water.call("sample_height", BOAT_SPAWN)
	boat_visual.position.y = initial_surface - boat_root.global_position.y
	water.call("register_interactor", boat_root, 0.72)
	if camera:
		camera.call("follow_body", boat_root)
	# One low-cost shoal collider protects the facade and stair apron while the
	# boat roams freely across the rest of the endless sea.
	var shoal := StaticBody3D.new()
	shoal.name = "RuinsShoalCollider"
	shoal.collision_layer = 1
	shoal.collision_mask = 0
	var shoal_shape := CollisionShape3D.new()
	var volume := CylinderShape3D.new()
	volume.radius = 2.55
	volume.height = 6.5
	shoal_shape.shape = volume
	shoal_shape.position = Vector3(0.0, 3.25, 0.20)
	shoal.add_child(shoal_shape)
	add_child(shoal)


func _update_boat(delta: float) -> void:
	if boat_root == null or boat_visual == null or water == null:
		return
	var hull: Vector3 = water.call("sample_hull_for_body", boat_root.global_position, boat_root.global_transform.basis, boat_root)
	var signed_speed := float(boat_root.get("speed"))
	var target_pitch := clampf(hull.y + signed_speed * 0.010, -0.18, 0.18)
	var target_roll := clampf(hull.z, -0.16, 0.16)
	var target_local_height := hull.x - boat_root.global_position.y
	# Spring near critical damping so the hull settles onto new water within
	# ~0.4 s instead of ringing after the wake passes.
	_bob_velocity += ((target_local_height - boat_visual.position.y) * 30.0 - _bob_velocity * 10.5) * delta
	_boat_pitch_velocity += ((target_pitch - boat_visual.rotation.x) * 24.0 - _boat_pitch_velocity * 10.0) * delta
	_boat_roll_velocity += ((target_roll - boat_visual.rotation.z) * 24.0 - _boat_roll_velocity * 10.0) * delta
	boat_visual.position.y += _bob_velocity * delta
	boat_visual.rotation.x += _boat_pitch_velocity * delta
	boat_visual.rotation.z += _boat_roll_velocity * delta


func _build_motes() -> void:
	var colors := [Color("#e8c6d9"), Color("#d9b7ed"), Color("#f1d39d"), Color("#8ac8c8")]
	for i in range(16):
		var mote := MeshInstance3D.new()
		mote.name = "GlassDust%d" % i
		var cube := BoxMesh.new()
		var size := 0.035 + float(i % 3) * 0.010
		cube.size = Vector3.ONE * size
		mote.mesh = cube
		var base_pos := Vector3(0.25 + sin(float(i) * 2.17) * 0.85, 2.05 + fmod(float(i) * 0.71, 4.80), 1.45 + cos(float(i) * 1.37) * 2.15)
		mote.position = base_pos
		mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material := _mat(colors[i % colors.size()])
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mote.material_override = material
		add_child(mote)
		motes.append({"node": mote, "base_pos": base_pos, "phase": float(i) * 0.83})


func _build_fog() -> void:
	fog = EXTERIOR_FOG_SCRIPT.new()
	fog.set("ground_height", WATER_LEVEL)
	fog.set("water_height", WATER_LEVEL)
	add_child(fog)
	fog.call("configure", camera, key_light)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ExteriorUI"
	add_child(layer)
	var control := Control.new()
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(control)
	var panel := Panel.new()
	panel.position = Vector2(18, 16)
	panel.size = Vector2(238, 39)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.055, 0.085, 0.90)
	style.border_color = Color("#344355")
	style.set_border_width_all(1)
	style.set_content_margin_all(7)
	panel.add_theme_stylebox_override("panel", style)
	control.add_child(panel)
	var title := Label.new()
	title.text = "遗迹外墙"
	title.position = Vector2(9, 2)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color("#e6ddc9"))
	panel.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "CHURCH EXTERIOR  /  PIXEL MATERIAL STUDY"
	subtitle.position = Vector2(10, 25)
	subtitle.add_theme_font_size_override("font_size", 7)
	subtitle.add_theme_color_override("font_color", Color("#a9c0cf"))
	panel.add_child(subtitle)
	var footer := Label.new()
	footer.text = "WASD 驾船  ·  Q/E 旋转  ·  滚轮缩放  ·  640 × 360 · 16:9"
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	footer.position = Vector2(18, -25)
	footer.add_theme_font_size_override("font_size", 9)
	# The bright living tide runs under the controls: give the key hints a
	# quiet ink plate so they stay readable on every crest, as the title does.
	var footer_plate := StyleBoxFlat.new()
	footer_plate.bg_color = Color(0.035, 0.055, 0.085, 0.80)
	footer_plate.border_color = Color(0.33, 0.46, 0.55, 0.60)
	footer_plate.set_border_width_all(1)
	footer_plate.set_corner_radius_all(2)
	footer_plate.content_margin_left = 8.0
	footer_plate.content_margin_right = 8.0
	footer_plate.content_margin_top = 3.0
	footer_plate.content_margin_bottom = 4.0
	footer.add_theme_stylebox_override("normal", footer_plate)
	footer.add_theme_color_override("font_color", Color("#c9d8e1"))
	control.add_child(footer)
	footer.reset_size()
	var color_controls := WATER_COLOR_CONTROLS_SCRIPT.new()
	color_controls.configure(water)
	control.add_child(color_controls)
	var switcher := SCENE_SWITCHER_SCRIPT.new()
	switcher.current_scene_id = "exterior"
	add_child(switcher)


func _mat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.96
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return material


func _cylinder(node_name: String, height: float, pos: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 1.0
	cylinder.bottom_radius = 1.0
	cylinder.height = height
	cylinder.radial_segments = 8
	instance.mesh = cylinder
	instance.position = pos
	instance.rotation.y = PI * 0.125
	instance.material_override = material
	add_child(instance)
	return instance


func _box(node_name: String, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
	add_child(instance)
	return instance
