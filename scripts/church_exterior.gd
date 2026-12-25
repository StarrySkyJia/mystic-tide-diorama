@tool
extends Node3D

## Independent comparison scene. It loads only church_exterior_pixel.glb;
## church.tscn, church_ruins_pixel.glb and the island remain untouched.

const MODEL_SCENE := preload("res://assets/church_exterior/church_exterior_pixel.glb")
const WATER_SURFACE_SCRIPT := preload("res://scripts/ocean_water.gd")
const FULL_SEA_SHADER := preload("res://shaders/exterior_full_sea.gdshader")
const FULL_SEA_NOISE := preload("res://assets/church_exterior/tide_noise_map.png")
const ORBIT_CAMERA := preload("res://scripts/orbit_camera.gd")
const SCENE_SWITCHER_SCRIPT := preload("res://scripts/scene_switcher.gd")
const WATER_COLOR_CONTROLS_SCRIPT := preload("res://scripts/water_color_controls.gd")
const EXTERIOR_FOG_SCRIPT := preload("res://scripts/exterior_fog.gd")
const SUBMERGED_RUINS_SCRIPT := preload("res://scripts/submerged_ruins.gd")
const CONTACT_FOAM_SCRIPT := preload("res://scripts/church_exterior_contact_foam.gd")
const BOAT_CONTROLLER_SCRIPT := preload("res://scripts/boat_controller.gd")
const BOAT_MODEL := preload("res://assets/mystic_boat_pixel.glb")
const REFLECTION_SCRIPT := preload("res://scripts/exterior_reflection.gd")
const SUN_SHADOW_SCRIPT := preload("res://scripts/exterior_sun_shadow.gd")
const MODEL_SCALE := 11.0
const MODEL_ROOT_POS := Vector3(0.0, 4.34, 0.0)
const WATER_LEVEL := 1.72
const CAMERA_POS := Vector3(18.6, 17.82, 21.2)
const CAMERA_TARGET := Vector3(0.0, 2.35, 0.0)
const CAMERA_SIZE := 16.5
const BOAT_SPAWN := Vector3(-5.20, 1.85, 3.60)
const BOAT_SPAWN_YAW := PI + 0.42
const BOAT_MODEL_SCALE := 0.29
const INK := Color("#0c1420")
const CREST_EDGE := Color("#2d9fc0")
const CREST_BODY := Color("#56c4d8")
const CREST_LIGHT := Color("#9be3dd")
const CREST_LIGHT_GAIN := 0.74
const FROTH_FEATHER := 0.95
const FROTH_ENERGY := 0.16
const JELLY_NAMES := ["Jelly0", "Jelly1", "Jelly2", "Jelly3", "Jelly4"]
const WEED_NAMES := ["Weed0", "Weed1", "Weed2", "Weed3", "Weed4"]
## Baseline warm key: Euler (-47, -32, 0) points along azimuth 238 deg / elevation 47 deg.
const DEFAULT_SUN_AZIMUTH := 238.0
const DEFAULT_SUN_ELEVATION := 47.0
const SUN_ELEVATION_MIN := 8.0
const SUN_ELEVATION_MAX := 85.0
const CAST_SHADOW_PEAK := 0.84

var ruins_root: Node3D
var camera: Camera3D
var facade_mesh: MeshInstance3D
var water
var boat_root: CharacterBody3D
var boat_visual: Node3D
var jellies: Array[Dictionary] = []
var motes: Array[Dictionary] = []
var time := 0.0
var rose_light: OmniLight3D
var key_light: DirectionalLight3D
var fog: MeshInstance3D
var submerged_ruins: Node3D
var shore_froth: Node3D
var _bob_velocity := 0.0
var _boat_pitch_velocity := 0.0
var _boat_roll_velocity := 0.0
var reflection_rig
var sun_shadow_rig
var sun_azimuth_deg := DEFAULT_SUN_AZIMUTH
var sun_elevation_deg := DEFAULT_SUN_ELEVATION
var sun_auto_rotate := false
var sun_panel: Panel
var sun_panel_body: Control
var sun_toggle_button: Button
var sun_auto_button: Button
var sun_azimuth_slider: HSlider
var sun_elevation_slider: HSlider
var sun_strength_slider: HSlider
var sun_azimuth_value: Label
var sun_elevation_value: Label
var sun_strength_value: Label
var fog_panel: Panel
var fog_panel_body: Control
var fog_toggle_button: Button
var fog_density_slider: HSlider
var fog_opacity_slider: HSlider
var fog_scatter_slider: HSlider
var fog_shaft_slider: HSlider
var fog_falloff_slider: HSlider
var fog_density_value: Label
var fog_opacity_value: Label
var fog_scatter_value: Label
var fog_shaft_value: Label
var fog_falloff_value: Label
var _fog_defaults: Dictionary = {}


func _ready() -> void:
	reflection_rig = null
	sun_shadow_rig = null
	sun_panel = null
	sun_panel_body = null
	sun_toggle_button = null
	sun_auto_button = null
	sun_azimuth_slider = null
	sun_elevation_slider = null
	sun_strength_slider = null
	sun_azimuth_value = null
	sun_elevation_value = null
	sun_strength_value = null
	fog_panel = null
	fog_panel_body = null
	fog_toggle_button = null
	fog_density_slider = null
	fog_opacity_slider = null
	fog_scatter_slider = null
	fog_shaft_slider = null
	fog_falloff_slider = null
	fog_density_value = null
	fog_opacity_value = null
	fog_scatter_value = null
	fog_shaft_value = null
	fog_falloff_value = null
	sun_azimuth_deg = DEFAULT_SUN_AZIMUTH
	sun_elevation_deg = DEFAULT_SUN_ELEVATION
	sun_auto_rotate = false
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
	_build_shore_froth()
	set_sun_angles(sun_azimuth_deg, sun_elevation_deg)
	if not Engine.is_editor_hint():
		_setup_water_lighting()
		_build_ui()
	set_process(not Engine.is_editor_hint())


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	time += delta
	if submerged_ruins:
		submerged_ruins.call("set_ocean_time", time)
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
	if sun_auto_rotate:
		set_sun_angles(sun_azimuth_deg + delta * 28.0, sun_elevation_deg)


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
	# Exact art-mesh intersections replace both the old circular collars and
	# a foam outline around the invisible cylinder used to stop the boat.
	water.scan_static_shore = false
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
	# The shared ocean script owns a legacy mirror built for its first palette.
	# Retire that offscreen pass; the exterior now uses its own water-level mirror
	# and sun-projection rigs against this FullSea surface.
	reflection_rig = null
	sun_shadow_rig = null
	var legacy_rig := water.get("_reflection_rig") as Node
	if legacy_rig != null:
		water.set("_reflection_rig", null)
		legacy_rig.queue_free()
	water.water_palette_changed.connect(_on_water_palette_changed)
	# Keep the shared wave engine, buoyancy and foam trail, but paint the
	# exterior's whole surface in the temple's stepped pixel-tide palette.
	var surface := water.get("_surface_material") as ShaderMaterial
	surface.shader = FULL_SEA_SHADER
	surface.set_shader_parameter("pixel_cells", 9.0)
	surface.set_shader_parameter("tide_shift", 0.08)
	surface.set_shader_parameter("water_level", WATER_LEVEL)
	surface.set_shader_parameter("wave_noise", FULL_SEA_NOISE)
	surface.set_shader_parameter("foam_amount", 0.32)
	surface.set_shader_parameter("sparkle_amount", 0.055)
	surface.set_shader_parameter("crest_glow", CREST_LIGHT_GAIN)
	water.call("_sync_static_uniforms")
	water.call("_sync_wave_uniforms")
	submerged_ruins = SUBMERGED_RUINS_SCRIPT.new()
	submerged_ruins.name = "DrownedRuinFoundation"
	submerged_ruins.set("water_level", WATER_LEVEL)
	add_child(submerged_ruins)
	_apply_ocean_palette(water.shallow_color, water.deep_color)
	# The endless surface surrounds the masonry directly.  The drowned courses
	# below carry their own water-filtered palette, so no cut-water cylinder
	# needs to be drawn over the sea around the ruin.


func _on_water_palette_changed(shallow: Color, deep: Color) -> void:
	_apply_ocean_palette(shallow, deep)


func _apply_ocean_palette(shallow: Color, deep: Color) -> void:
	if water == null:
		return
	var edge: Color
	var body: Color
	var light: Color
	if shallow.is_equal_approx(Color("39bfc9")) and deep.is_equal_approx(Color("1b61a2")):
		# Preserve the hand-tuned sea-glass default swatches to the byte.
		edge = CREST_EDGE
		body = CREST_BODY
		light = CREST_LIGHT
	else:
		# All luminous water accents are derived from the selected shallow hue:
		# a muted edge pulled toward the deep color, a saturated body, and a
		# pale but still recognisably coloured crest light.
		edge = deep.lerp(shallow, 0.58)
		body = shallow.lightened(0.13)
		light = shallow.lerp(Color.WHITE, 0.52)
	var surface := water.get("_surface_material") as ShaderMaterial
	if surface:
		surface.set_shader_parameter("foam_color", light)
		surface.set_shader_parameter("glint_color", body)
		surface.set_shader_parameter("crest_glow", CREST_LIGHT_GAIN)
	# Boat froth and ballistic droplets follow the coloured sea-glass ramp.
	# Feathering the transom froth lets it break into lace rather than pooling.
	water.call("set_wake_light_palette", edge, body, light, CREST_LIGHT_GAIN, FROTH_FEATHER, FROTH_ENERGY)
	# Contact lace is the exception: its solid heart stays warm paper-white,
	# while the translucent shoulder takes the faint tint of the sea around it.
	var contact_sugar := light.lerp(Color.WHITE, 0.58)
	water.call("set_contact_light_palette", light, contact_sugar, Color("#fffdf7"), 0.98)
	if submerged_ruins:
		submerged_ruins.call("set_sea_palette", shallow, deep)
	# Shared contact lace is graded through set_contact_light_palette above.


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
	_fog_defaults = {
		"fog_density": float(fog.get("fog_density")),
		"maximum_opacity": float(fog.get("maximum_opacity")),
		"sun_scatter": float(fog.get("sun_scatter")),
		"shaft_distance": float(fog.get("shaft_distance")),
		"height_falloff": float(fog.get("height_falloff")),
	}


func _build_shore_froth() -> void:
	shore_froth = CONTACT_FOAM_SCRIPT.new()
	shore_froth.name = "WaterlineContactGeometry"
	shore_froth.set("source_root", ruins_root)
	shore_froth.set("ocean", water)
	shore_froth.set("water_level", WATER_LEVEL)
	add_child(shore_froth)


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
	footer.text = "WASD 驾船  ·  Q/E 旋转  ·  滚轮缩放  ·  16:9"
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
	var color_controls: PanelContainer = _create_water_color_controls()
	control.add_child(color_controls)
	_build_sun_panel(control)
	_build_fog_panel(control)
	_layout_fx_panels()
	var switcher := SCENE_SWITCHER_SCRIPT.new()
	switcher.current_scene_id = "exterior"
	add_child(switcher)


func _create_water_color_controls() -> PanelContainer:
	# Subclasses may return the shared swatch card in its compact or foldable
	# form without touching the panel/navigation wiring above.
	var color_controls := WATER_COLOR_CONTROLS_SCRIPT.new()
	color_controls.configure(water)
	return color_controls


func _setup_water_lighting() -> void:
	if camera == null or water == null or key_light == null:
		return
	var surface := _water_surface()
	if surface == null:
		return
	var cast_sources: Array[MeshInstance3D] = []
	var reflect_sources: Array[MeshInstance3D] = []
	_collect_water_sources(ruins_root, cast_sources, reflect_sources)
	_collect_water_sources(boat_visual, cast_sources, reflect_sources)
	reflection_rig = REFLECTION_SCRIPT.new()
	reflection_rig.name = "ExteriorReflection"
	add_child(reflection_rig)
	reflection_rig.setup(camera, surface, key_light, reflect_sources, WATER_LEVEL)
	sun_shadow_rig = SUN_SHADOW_SCRIPT.new()
	sun_shadow_rig.name = "ExteriorSunShadow"
	add_child(sun_shadow_rig)
	sun_shadow_rig.setup(camera, surface, key_light, cast_sources, WATER_LEVEL)
	set_sun_shadow_strength(100.0)


func _collect_water_sources(node: Node, cast_sources: Array[MeshInstance3D], reflect_sources: Array[MeshInstance3D]) -> void:
	if node == null:
		return
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		if instance.mesh != null:
			var world_aabb: AABB = instance.global_transform * instance.get_aabb()
			if world_aabb.end.y > WATER_LEVEL + 0.03:
				reflect_sources.append(instance)
				if instance.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					cast_sources.append(instance)
	for child in node.get_children():
		_collect_water_sources(child, cast_sources, reflect_sources)


func _water_surface() -> ShaderMaterial:
	if water == null:
		return null
	return water.get("_surface_material") as ShaderMaterial


func set_sun_angles(azimuth_deg: float, elevation_deg: float) -> void:
	sun_azimuth_deg = fposmod(azimuth_deg, 360.0)
	sun_elevation_deg = clampf(elevation_deg, SUN_ELEVATION_MIN, SUN_ELEVATION_MAX)
	var az := deg_to_rad(sun_azimuth_deg)
	var el := deg_to_rad(sun_elevation_deg)
	var direction := Vector3(cos(az) * cos(el), sin(el), -sin(az) * cos(el)).normalized()
	if key_light != null:
		# looking_at points the light's -Z axis along the travel direction, so
		# +Z (light_from) faces the sun and projectors flatten along basis.z.
		key_light.basis = Basis.looking_at(-direction, Vector3.UP)
		var low_warm := clampf(1.0 - (sun_elevation_deg - 10.0) / 40.0, 0.0, 1.0) * 0.85
		key_light.light_color = Color("#ffd6a6").lerp(Color("#ffb26a"), low_warm)
		key_light.light_energy = lerpf(1.62, 1.46, low_warm)
	var surface := _water_surface()
	if surface != null:
		surface.set_shader_parameter("sun_direction", direction)
		surface.set_shader_parameter("ext_reflection_sun_direction", direction)
	if sun_shadow_rig != null and is_instance_valid(sun_shadow_rig):
		sun_shadow_rig.update_sun_direction(direction)
	_sync_sun_controls()


func set_sun_shadow_strength(percent: float) -> void:
	var opacity := clampf(percent / 100.0, 0.0, 1.0)
	if key_light != null:
		key_light.shadow_opacity = opacity
	var surface := _water_surface()
	if surface != null:
		surface.set_shader_parameter("cast_shadow_strength", opacity * CAST_SHADOW_PEAK)
	if sun_strength_slider != null and is_instance_valid(sun_strength_slider):
		sun_strength_slider.set_value_no_signal(percent)
	if sun_strength_value != null and is_instance_valid(sun_strength_value):
		sun_strength_value.text = "%d%%" % int(round(percent))


func set_sun_auto(enabled: bool) -> void:
	sun_auto_rotate = enabled
	if sun_auto_button != null and is_instance_valid(sun_auto_button):
		sun_auto_button.set_pressed_no_signal(enabled)


func _sync_sun_controls() -> void:
	if sun_azimuth_slider != null and is_instance_valid(sun_azimuth_slider):
		sun_azimuth_slider.set_value_no_signal(sun_azimuth_deg)
	if sun_elevation_slider != null and is_instance_valid(sun_elevation_slider):
		sun_elevation_slider.set_value_no_signal(sun_elevation_deg)
	if sun_azimuth_value != null and is_instance_valid(sun_azimuth_value):
		sun_azimuth_value.text = "%d°" % (int(round(sun_azimuth_deg)) % 360)
	if sun_elevation_value != null and is_instance_valid(sun_elevation_value):
		sun_elevation_value.text = "%d°" % int(round(sun_elevation_deg))


func set_fog_controls(density: float, opacity_cap: float, scatter: float, shaft_distance: float, falloff: float) -> void:
	if fog == null:
		return
	var d := clampf(density, 0.0, 0.30)
	var o := clampf(opacity_cap, 0.0, 0.95)
	var s := clampf(scatter, 0.0, 3.0)
	var sh := clampf(shaft_distance, 0.05, 1.0)
	var f := clampf(falloff, 0.1, 2.5)
	fog.set("fog_density", d)
	fog.set("maximum_opacity", o)
	fog.set("sun_scatter", s)
	fog.set("shaft_distance", sh)
	fog.set("height_falloff", f)
	fog.call("_push_static_parameters")
	if fog_density_slider != null and is_instance_valid(fog_density_slider):
		fog_density_slider.set_value_no_signal(d * 100.0)
	if fog_opacity_slider != null and is_instance_valid(fog_opacity_slider):
		fog_opacity_slider.set_value_no_signal(o * 100.0)
	if fog_scatter_slider != null and is_instance_valid(fog_scatter_slider):
		fog_scatter_slider.set_value_no_signal(s * 100.0)
	if fog_shaft_slider != null and is_instance_valid(fog_shaft_slider):
		fog_shaft_slider.set_value_no_signal(sh * 100.0)
	if fog_falloff_slider != null and is_instance_valid(fog_falloff_slider):
		fog_falloff_slider.set_value_no_signal(f * 100.0)
	if fog_density_value != null and is_instance_valid(fog_density_value):
		fog_density_value.text = "%d%%" % int(round(d * 100.0))
	if fog_opacity_value != null and is_instance_valid(fog_opacity_value):
		fog_opacity_value.text = "%d%%" % int(round(o * 100.0))
	if fog_scatter_value != null and is_instance_valid(fog_scatter_value):
		fog_scatter_value.text = "%.2f" % s
	if fog_shaft_value != null and is_instance_valid(fog_shaft_value):
		fog_shaft_value.text = "%.2f" % sh
	if fog_falloff_value != null and is_instance_valid(fog_falloff_value):
		fog_falloff_value.text = "%.2f" % f


func reset_fog_controls() -> void:
	if _fog_defaults.is_empty():
		return
	set_fog_controls(
		float(_fog_defaults["fog_density"]),
		float(_fog_defaults["maximum_opacity"]),
		float(_fog_defaults["sun_scatter"]),
		float(_fog_defaults["shaft_distance"]),
		float(_fog_defaults["height_falloff"])
	)


func set_ui_collapsed(collapsed: bool) -> void:
	if sun_panel_body != null and is_instance_valid(sun_panel_body):
		sun_panel_body.visible = not collapsed
	if sun_toggle_button != null and is_instance_valid(sun_toggle_button):
		sun_toggle_button.set_pressed_no_signal(not collapsed)
		sun_toggle_button.text = "太阳方向 ▾" if not collapsed else "太阳方向 ▸"
	if fog_panel_body != null and is_instance_valid(fog_panel_body):
		fog_panel_body.visible = not collapsed
	if fog_toggle_button != null and is_instance_valid(fog_toggle_button):
		fog_toggle_button.set_pressed_no_signal(not collapsed)
		fog_toggle_button.text = "雾气 ▾" if not collapsed else "雾气 ▸"
	_layout_fx_panels()


func _layout_fx_panels() -> void:
	var bottom := -32.0
	if sun_panel != null and is_instance_valid(sun_panel):
		var sun_h := 94.0
		if sun_panel_body != null and is_instance_valid(sun_panel_body) and not sun_panel_body.visible:
			sun_h = 28.0
		sun_panel.offset_left = 12.0
		sun_panel.offset_right = 216.0
		sun_panel.offset_bottom = bottom
		sun_panel.offset_top = bottom - sun_h
		bottom = sun_panel.offset_top - 4.0
	if fog_panel != null and is_instance_valid(fog_panel):
		var fog_h := 136.0
		if fog_panel_body != null and is_instance_valid(fog_panel_body) and not fog_panel_body.visible:
			fog_h = 28.0
		fog_panel.offset_left = 12.0
		fog_panel.offset_right = 216.0
		fog_panel.offset_bottom = bottom
		fog_panel.offset_top = bottom - fog_h


func _fx_style(bg: Color, border: Color, radius: int = 2) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	return style


func _fx_button_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := _fx_style(bg, border)
	style.content_margin_left = 2.0
	style.content_margin_right = 2.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style


func _make_fx_button(parent: Control, node_name: String, caption: String, x: float, y: float, w: float, accent: Color, toggle: bool = false) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = caption
	button.position = Vector2(x, y)
	button.size = Vector2(w, 20)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.toggle_mode = toggle
	button.add_theme_stylebox_override("normal", _fx_button_style(Color(0.07, 0.13, 0.18, 0.96), Color("#3c5968")))
	button.add_theme_stylebox_override("hover", _fx_button_style(Color(0.10, 0.20, 0.26, 0.98), Color("#6ea4b3")))
	var pressed_bg := Color(accent.r * 0.24 + 0.02, accent.g * 0.24 + 0.015, accent.b * 0.24 + 0.015, 0.98)
	button.add_theme_stylebox_override("pressed", _fx_button_style(pressed_bg, accent))
	button.add_theme_stylebox_override("hover_pressed", _fx_button_style(pressed_bg.lightened(0.08), accent))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_font_size_override("font_size", 10)
	button.add_theme_color_override("font_color", Color("#d8e6ec"))
	button.add_theme_color_override("font_hover_color", Color("#ffffff"))
	button.add_theme_color_override("font_pressed_color", accent)
	button.add_theme_color_override("font_hover_pressed_color", accent)
	parent.add_child(button)
	# Buttons adopt the default theme's 31 px height while entering the tree;
	# pin the compact toolbar height again after they are parented and themed.
	button.position = Vector2(x, y)
	button.size = Vector2(w, 20.0)
	return button


func _make_fx_row(parent: Control, caption: String, y: float, value_color: Color) -> Label:
	var caption_label := Label.new()
	caption_label.text = caption
	caption_label.position = Vector2(8, y)
	caption_label.size = Vector2(28, 18)
	caption_label.add_theme_font_size_override("font_size", 10)
	caption_label.add_theme_color_override("font_color", Color("#b8d8dc"))
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(caption_label)
	var value_label := Label.new()
	value_label.position = Vector2(150, y)
	value_label.size = Vector2(46, 18)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_font_size_override("font_size", 10)
	value_label.add_theme_color_override("font_color", value_color)
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(value_label)
	return value_label


func _make_fx_slider(parent: Control, node_name: String, y: float, min_v: float, max_v: float, init_v: float, track: StyleBoxFlat, fill: StyleBoxFlat) -> HSlider:
	var slider := HSlider.new()
	slider.name = node_name
	slider.position = Vector2(38, y + 1)
	slider.size = Vector2(108, 16)
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = 1.0
	slider.value = init_v
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	parent.add_child(slider)
	return slider


func _build_sun_panel(control: Control) -> void:
	sun_panel = Panel.new()
	sun_panel.name = "SunControlPanel"
	sun_panel.anchor_left = 0.0
	sun_panel.anchor_top = 1.0
	sun_panel.anchor_right = 0.0
	sun_panel.anchor_bottom = 1.0
	sun_panel.offset_left = 12.0
	sun_panel.offset_right = 216.0
	sun_panel.offset_top = -126.0
	sun_panel.offset_bottom = -32.0
	sun_panel.add_theme_stylebox_override("panel", _fx_style(Color(0.035, 0.055, 0.085, 0.92), Color("#344355"), 3))
	control.add_child(sun_panel)
	sun_panel_body = Control.new()
	sun_panel_body.name = "SunPanelBody"
	sun_panel_body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sun_panel_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sun_panel.add_child(sun_panel_body)
	var accent := Color("#f0cf8b")
	sun_toggle_button = _make_fx_button(sun_panel, "SunToggleButton", "太阳方向 ▾", 5.0, 4.0, 92.0, accent, true)
	sun_toggle_button.button_pressed = true
	sun_toggle_button.toggled.connect(_on_sun_toggled)
	sun_auto_button = _make_fx_button(sun_panel, "SunAutoButton", "自动", 101.0, 4.0, 46.0, accent, true)
	sun_auto_button.toggled.connect(_on_sun_auto_toggled)
	var reset_button := _make_fx_button(sun_panel, "SunResetButton", "重置", 151.0, 4.0, 46.0, accent)
	reset_button.pressed.connect(_on_sun_reset_pressed)
	var track := _fx_style(Color(0.08, 0.12, 0.16, 0.96), Color(0.16, 0.23, 0.29, 0.9))
	track.set_border_width_all(0)
	track.set_content_margin_all(1.0)
	var fill := _fx_style(Color("#c89f52"), Color("#e8c988"))
	fill.set_border_width_all(0)
	fill.set_content_margin_all(1.0)
	sun_azimuth_slider = _make_fx_slider(sun_panel_body, "SunAzimuthSlider", 28.0, 0.0, 360.0, sun_azimuth_deg, track, fill)
	sun_azimuth_slider.value_changed.connect(_on_sun_azimuth_changed)
	sun_azimuth_value = _make_fx_row(sun_panel_body, "方位", 28.0, accent)
	sun_elevation_slider = _make_fx_slider(sun_panel_body, "SunElevationSlider", 49.0, SUN_ELEVATION_MIN, SUN_ELEVATION_MAX, sun_elevation_deg, track, fill)
	sun_elevation_slider.value_changed.connect(_on_sun_elevation_changed)
	sun_elevation_value = _make_fx_row(sun_panel_body, "高度", 49.0, accent)
	sun_strength_slider = _make_fx_slider(sun_panel_body, "SunShadowStrengthSlider", 70.0, 0.0, 100.0, 100.0, track, fill)
	sun_strength_slider.value_changed.connect(_on_sun_strength_changed)
	sun_strength_value = _make_fx_row(sun_panel_body, "影子", 70.0, accent)
	_sync_sun_controls()
	set_sun_shadow_strength(100.0)


func _build_fog_panel(control: Control) -> void:
	fog_panel = Panel.new()
	fog_panel.name = "FogControlPanel"
	fog_panel.anchor_left = 0.0
	fog_panel.anchor_top = 1.0
	fog_panel.anchor_right = 0.0
	fog_panel.anchor_bottom = 1.0
	fog_panel.offset_left = 12.0
	fog_panel.offset_right = 216.0
	fog_panel.offset_top = -168.0
	fog_panel.offset_bottom = -32.0
	fog_panel.add_theme_stylebox_override("panel", _fx_style(Color(0.035, 0.055, 0.085, 0.92), Color("#344355"), 3))
	control.add_child(fog_panel)
	fog_panel_body = Control.new()
	fog_panel_body.name = "FogPanelBody"
	fog_panel_body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fog_panel_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fog_panel.add_child(fog_panel_body)
	var accent := Color("#a8dce6")
	fog_toggle_button = _make_fx_button(fog_panel, "FogToggleButton", "雾气 ▾", 5.0, 4.0, 92.0, accent, true)
	fog_toggle_button.button_pressed = true
	fog_toggle_button.toggled.connect(_on_fog_toggled)
	var reset_button := _make_fx_button(fog_panel, "FogResetButton", "重置", 151.0, 4.0, 46.0, accent)
	reset_button.pressed.connect(_on_fog_reset_pressed)
	var track := _fx_style(Color(0.08, 0.12, 0.16, 0.96), Color(0.16, 0.23, 0.29, 0.9))
	track.set_border_width_all(0)
	track.set_content_margin_all(1.0)
	var fill := _fx_style(Color("#62b0c4"), Color("#a8dce6"))
	fill.set_border_width_all(0)
	fill.set_content_margin_all(1.0)
	var d0 := float(_fog_defaults.get("fog_density", 0.10))
	var o0 := float(_fog_defaults.get("maximum_opacity", 0.72))
	var s0 := float(_fog_defaults.get("sun_scatter", 0.19))
	var sh0 := float(_fog_defaults.get("shaft_distance", 0.40))
	var f0 := float(_fog_defaults.get("height_falloff", 0.55))
	fog_density_slider = _make_fx_slider(fog_panel_body, "FogDensitySlider", 28.0, 0.0, 30.0, d0 * 100.0, track, fill)
	fog_density_slider.value_changed.connect(_on_fog_density_changed)
	fog_density_value = _make_fx_row(fog_panel_body, "浓度", 28.0, accent)
	fog_opacity_slider = _make_fx_slider(fog_panel_body, "FogOpacitySlider", 49.0, 0.0, 95.0, o0 * 100.0, track, fill)
	fog_opacity_slider.value_changed.connect(_on_fog_opacity_changed)
	fog_opacity_value = _make_fx_row(fog_panel_body, "遮罩", 49.0, accent)
	fog_scatter_slider = _make_fx_slider(fog_panel_body, "FogScatterSlider", 70.0, 0.0, 150.0, s0 * 100.0, track, fill)
	fog_scatter_slider.value_changed.connect(_on_fog_scatter_changed)
	fog_scatter_value = _make_fx_row(fog_panel_body, "散射", 70.0, accent)
	fog_shaft_slider = _make_fx_slider(fog_panel_body, "FogShaftSlider", 91.0, 5.0, 100.0, sh0 * 100.0, track, fill)
	fog_shaft_slider.value_changed.connect(_on_fog_shaft_changed)
	fog_shaft_value = _make_fx_row(fog_panel_body, "光柱", 91.0, accent)
	fog_falloff_slider = _make_fx_slider(fog_panel_body, "FogFalloffSlider", 112.0, 10.0, 250.0, f0 * 100.0, track, fill)
	fog_falloff_slider.value_changed.connect(_on_fog_falloff_changed)
	fog_falloff_value = _make_fx_row(fog_panel_body, "衰减", 112.0, accent)
	set_fog_controls(d0, o0, s0, sh0, f0)


func _on_sun_toggled(pressed: bool) -> void:
	if sun_panel_body != null:
		sun_panel_body.visible = pressed
	if sun_toggle_button != null:
		sun_toggle_button.text = "太阳方向 ▾" if pressed else "太阳方向 ▸"
	_layout_fx_panels()


func _on_sun_auto_toggled(pressed: bool) -> void:
	sun_auto_rotate = pressed


func _on_sun_reset_pressed() -> void:
	set_sun_auto(false)
	set_sun_angles(DEFAULT_SUN_AZIMUTH, DEFAULT_SUN_ELEVATION)
	set_sun_shadow_strength(100.0)


func _on_sun_azimuth_changed(value: float) -> void:
	set_sun_angles(value, sun_elevation_deg)


func _on_sun_elevation_changed(value: float) -> void:
	set_sun_angles(sun_azimuth_deg, value)


func _on_sun_strength_changed(value: float) -> void:
	set_sun_shadow_strength(value)


func _on_fog_toggled(pressed: bool) -> void:
	if fog_panel_body != null:
		fog_panel_body.visible = pressed
	if fog_toggle_button != null:
		fog_toggle_button.text = "雾气 ▾" if pressed else "雾气 ▸"
	_layout_fx_panels()


func _on_fog_reset_pressed() -> void:
	reset_fog_controls()


func _on_fog_density_changed(value: float) -> void:
	if fog == null:
		return
	set_fog_controls(value / 100.0, float(fog.get("maximum_opacity")), float(fog.get("sun_scatter")), float(fog.get("shaft_distance")), float(fog.get("height_falloff")))


func _on_fog_opacity_changed(value: float) -> void:
	if fog == null:
		return
	set_fog_controls(float(fog.get("fog_density")), value / 100.0, float(fog.get("sun_scatter")), float(fog.get("shaft_distance")), float(fog.get("height_falloff")))


func _on_fog_scatter_changed(value: float) -> void:
	if fog == null:
		return
	set_fog_controls(float(fog.get("fog_density")), float(fog.get("maximum_opacity")), value / 100.0, float(fog.get("shaft_distance")), float(fog.get("height_falloff")))


func _on_fog_shaft_changed(value: float) -> void:
	if fog == null:
		return
	set_fog_controls(float(fog.get("fog_density")), float(fog.get("maximum_opacity")), float(fog.get("sun_scatter")), value / 100.0, float(fog.get("height_falloff")))


func _on_fog_falloff_changed(value: float) -> void:
	if fog == null:
		return
	set_fog_controls(float(fog.get("fog_density")), float(fog.get("maximum_opacity")), float(fog.get("sun_scatter")), float(fog.get("shaft_distance")), value / 100.0)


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
