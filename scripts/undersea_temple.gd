@tool
extends Node3D

## Fourth independent diorama, optimized from the original scene_c.glb.
## The source statue, altar, lanterns, plants and debris remain separate meshes.

const MODEL_SCENE := preload("res://assets/undersea_temple/undersea_temple_pixel.glb")
const ORBIT_CAMERA := preload("res://scripts/orbit_camera.gd")
const SCENE_SWITCHER_SCRIPT := preload("res://scripts/scene_switcher.gd")
const MODEL_SCALE := 8.0
const MODEL_ROOT_POS := Vector3(0.0, 1.68, 0.0)
const CAMERA_POS := Vector3(7.4, 7.0, 10.2)
const CAMERA_TARGET := Vector3(0.0, 1.75, 0.0)
const CAMERA_SIZE := 9.0
const INK := Color("#071520")
## The temple now floods beneath one continuous sunlit lagoon. At this datum
## the tide swallows the god's shoulders and the whole temple undercroft,
## leaving the trident fork, the crown tips and the upper towers above water.
const SEA_LEVEL := 2.02
const SEA_FLOOR := -0.06
const SEA_RADIUS := Vector2(5.68, 4.14)
const SEA_SHADER := preload("res://shaders/undersea_full_sea.gdshader")

var temple_root: Node3D
var camera: Camera3D
var motes: Array[Dictionary] = []
var lantern_lights: Array[OmniLight3D] = []
var time := 0.0


func _ready() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	motes.clear()
	lantern_lights.clear()
	time = 0.0
	_setup_input()
	_setup_environment()
	_setup_camera()
	_build_base()
	_build_model()
	_build_motes()
	if not Engine.is_editor_hint():
		_build_ui()
	set_process(not Engine.is_editor_hint())


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	time += delta
	for data in motes:
		var mote := data["node"] as MeshInstance3D
		var base_pos: Vector3 = data["base_pos"]
		var phase: float = data["phase"]
		var speed: float = data["speed"]
		mote.position = Vector3(
			base_pos.x + sin(time * 0.42 + phase) * 0.11,
			0.15 + fmod(base_pos.y + time * speed, 4.35),
			base_pos.z + cos(time * 0.31 + phase) * 0.08
		)
		mote.visible = sin(time * 1.25 + phase) > -0.76
	for i in range(lantern_lights.size()):
		lantern_lights[i].light_energy = 0.34 + sin(time * 1.35 + float(i) * 1.7) * 0.035


func _setup_input() -> void:
	for pair in [["view_rotate_left", KEY_Q], ["view_rotate_right", KEY_E]]:
		if not InputMap.has_action(pair[0]):
			InputMap.add_action(pair[0])
			var event := InputEventKey.new()
			event.physical_keycode = pair[1]
			InputMap.action_add_event(pair[0], event)


func _setup_environment() -> void:
	RenderingServer.set_default_clear_color(INK)
	var world := WorldEnvironment.new()
	world.name = "UnderseaEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = INK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#a3afb8")
	environment.ambient_light_energy = 0.78
	world.environment = environment
	add_child(world)
	var key := DirectionalLight3D.new()
	key.name = "FilteredSurfaceKey"
	key.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	key.light_color = Color("#e3dfd2")
	key.light_energy = 1.02
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 26.0
	key.shadow_bias = 0.15
	key.shadow_normal_bias = 1.30
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.name = "TealWaterFill"
	fill.rotation_degrees = Vector3(-28.0, 132.0, 0.0)
	fill.light_color = Color("#789bb0")
	fill.light_energy = 0.40
	add_child(fill)
	var rim := DirectionalLight3D.new()
	rim.name = "AbyssRim"
	rim.rotation_degrees = Vector3(-35.0, 215.0, 0.0)
	rim.light_color = Color("#8093aa")
	rim.light_energy = 0.28
	add_child(rim)
	var altar := OmniLight3D.new()
	altar.name = "AltarCyanGlow"
	altar.position = Vector3(-1.65, 1.95, 1.10)
	altar.light_color = Color("#55d2c2")
	altar.light_energy = 0.30
	altar.omni_range = 3.1
	add_child(altar)
	for i in range(2):
		var lamp := OmniLight3D.new()
		lamp.name = "LanternGoldGlow%d" % i
		lamp.position = Vector3(-3.0 + float(i) * 2.05, 2.70 - float(i) * 0.35, 1.05)
		lamp.light_color = Color("#e8bd75")
		lamp.light_energy = 0.34
		lamp.omni_range = 2.25
		add_child(lamp)
		lantern_lights.append(lamp)


func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "UnderseaCamera"
	camera.set_script(ORBIT_CAMERA)
	camera.set("orbit_target", CAMERA_TARGET)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = CAMERA_SIZE
	camera.look_at_from_position(CAMERA_POS, CAMERA_TARGET, Vector3.UP)
	camera.current = not Engine.is_editor_hint()
	add_child(camera)


func _build_base() -> void:
	var lower := _cylinder("AbyssLowerBase", 0.32, Vector3(0.0, -0.55, 0.0), _mat(Color("#081724")))
	lower.scale = Vector3(5.85, 1.0, 4.30)
	var side := _cylinder("AbyssStoneSide", 0.48, Vector3(0.0, -0.31, 0.0), _mat(Color("#102b39")))
	side.scale = Vector3(5.72, 1.0, 4.18)
	var rim := _cylinder("ThinTideRim", 0.08, Vector3(0.0, -0.08, 0.0), _mat(Color("#24505b")))
	rim.scale = Vector3(5.76, 1.0, 4.22)
	# A single closed tide block replaces the old shallow, dark tray. Its top
	# spans the entire footprint; its cut face carries the same sea palette
	# into the water column. One shader draws both faces so the foreground stop
	# never exposes an open gap or a floating sheet while orbiting.
	var water := ShaderMaterial.new()
	water.shader = SEA_SHADER
	water.set_shader_parameter("river_level", SEA_LEVEL)
	water.set_shader_parameter("river_bottom", SEA_FLOOR)
	water.set_shader_parameter("ellipse_radius_x", SEA_RADIUS.x)
	water.set_shader_parameter("ellipse_radius_z", SEA_RADIUS.y)
	var water_height := SEA_LEVEL - SEA_FLOOR
	var sea := _cylinder(
		"UnderseaPixelWater",
		water_height,
		Vector3(0.0, (SEA_LEVEL + SEA_FLOOR) * 0.5, 0.0),
		water
	)
	sea.scale = Vector3(SEA_RADIUS.x, 1.0, SEA_RADIUS.y)


func _build_model() -> void:
	temple_root = MODEL_SCENE.instantiate() as Node3D
	temple_root.name = "UnderseaTempleAsset"
	temple_root.position = MODEL_ROOT_POS
	temple_root.scale = Vector3.ONE * MODEL_SCALE
	add_child(temple_root)
	_configure_imported(temple_root)


func _configure_imported(node: Node) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		for surface in range(instance.mesh.get_surface_count()):
			var material := instance.get_active_material(surface) as StandardMaterial3D
			if material == null:
				continue
			# Configure the imported material directly. Duplicating imported
			# materials previously caused null lifecycle errors on scene exit.
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			material.roughness = 0.96
			material.metallic = 0.0
			material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			if instance.name in ["AltarFlame", "TempleRelic"]:
				material.emission_enabled = true
				material.emission = Color("#56bdb2")
				material.emission_texture = material.albedo_texture
				material.emission_energy_multiplier = 0.34
			elif instance.name in ["LanternA", "LanternB", "LanternC"]:
				material.emission_enabled = true
				material.emission = Color("#d7a662")
				material.emission_texture = material.albedo_texture
				material.emission_energy_multiplier = 0.38
			instance.set_surface_override_material(surface, material)
	for child in node.get_children():
		_configure_imported(child)


func _build_motes() -> void:
	var colors := [Color("#68c4bd"), Color("#a0d8c7"), Color("#d8bc7e")]
	for i in range(28):
		var mote := MeshInstance3D.new()
		mote.name = "UnderseaMote%02d" % i
		var mesh := BoxMesh.new()
		var pixel_size := 0.026 + float(i % 3) * 0.010
		mesh.size = Vector3.ONE * pixel_size
		mote.mesh = mesh
		var base_pos := Vector3(sin(float(i) * 2.17) * 4.15, 0.20 + fmod(float(i) * 0.61, 4.10), cos(float(i) * 1.37) * 2.70)
		mote.position = base_pos
		mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material := _mat(colors[i % colors.size()])
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mote.material_override = material
		add_child(mote)
		motes.append({"node": mote, "base_pos": base_pos, "phase": float(i) * 0.83, "speed": 0.08 + float(i % 4) * 0.018})


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UnderseaUI"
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
	style.bg_color = Color(0.025, 0.065, 0.090, 0.84)
	style.border_color = Color("#294c59")
	style.set_border_width_all(1)
	style.set_content_margin_all(7)
	panel.add_theme_stylebox_override("panel", style)
	control.add_child(panel)
	var title := Label.new()
	title.text = "海底神庙"
	title.position = Vector2(9, 2)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color("#d4e4d8"))
	panel.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "ABYSSAL TEMPLE  /  LOW-POLY DIORAMA"
	subtitle.position = Vector2(10, 25)
	subtitle.add_theme_font_size_override("font_size", 7)
	subtitle.add_theme_color_override("font_color", Color("#83abb2"))
	panel.add_child(subtitle)
	var footer := Label.new()
	footer.text = "Q / E 旋转视角  ·  点击右上角切换场景"
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	footer.position = Vector2(18, -25)
	footer.add_theme_font_size_override("font_size", 9)
	footer.add_theme_color_override("font_color", Color("#608d98"))
	control.add_child(footer)
	var switcher := SCENE_SWITCHER_SCRIPT.new()
	switcher.current_scene_id = "temple"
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
	cylinder.radial_segments = 48
	instance.mesh = cylinder
	instance.position = pos
	instance.rotation.y = PI * 0.125
	instance.material_override = material
	add_child(instance)
	return instance
