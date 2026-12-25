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
const REFLECTION_SCRIPT := preload("res://scripts/undersea_reflection.gd")
const SUN_SHADOW_SCRIPT := preload("res://scripts/undersea_sun_shadow.gd")
## Low east-north-east sun (azimuth 10 deg, elevation 23 deg): throws long crisp
## shadows from the towers and trident across the open left lagoon.
const SUN_DIRECTION := Vector3(0.903, 0.391, -0.159)
const DEFAULT_SUN_AZIMUTH := 10.0
const DEFAULT_SUN_ELEVATION := 23.0
const SHADOW_BIAS := 0.0005
const SHADOW_NORMAL_BIAS := 0.02
const SHADOW_MAX_DISTANCE := 32.0

var temple_root: Node3D
var camera: Camera3D
var key_light: DirectionalLight3D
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
var motes: Array[Dictionary] = []
var lantern_lights: Array[OmniLight3D] = []
var time := 0.0


func _ready() -> void:
	reflection_rig = null
	sun_shadow_rig = null
	key_light = null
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
	set_sun_angles(sun_azimuth_deg, sun_elevation_deg)
	if not Engine.is_editor_hint():
		_setup_water_reflection()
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
	if sun_auto_rotate:
		set_sun_angles(sun_azimuth_deg + delta * 28.0, sun_elevation_deg)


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
	key.basis = Basis.looking_at(-SUN_DIRECTION.normalized(), Vector3.UP)
	key.light_color = Color("#ffeed4")
	key.light_energy = 1.08
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = SHADOW_MAX_DISTANCE
	key.shadow_bias = SHADOW_BIAS
	key.shadow_normal_bias = SHADOW_NORMAL_BIAS
	key.shadow_blur = 1.0
	key.shadow_opacity = 1.0
	add_child(key)
	key_light = key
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
	lower.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var side := _cylinder("AbyssStoneSide", 0.48, Vector3(0.0, -0.31, 0.0), _mat(Color("#102b39")))
	side.scale = Vector3(5.72, 1.0, 4.18)
	side.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rim := _cylinder("ThinTideRim", 0.08, Vector3(0.0, -0.08, 0.0), _mat(Color("#24505b")))
	rim.scale = Vector3(5.76, 1.0, 4.22)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	if lantern_lights.size() >= 2:
		water.set_shader_parameter("lantern_a_xz", Vector2(lantern_lights[0].position.x, lantern_lights[0].position.z))
		water.set_shader_parameter("lantern_b_xz", Vector2(lantern_lights[1].position.x, lantern_lights[1].position.z))
	water.set_shader_parameter("sun_direction", SUN_DIRECTION.normalized())
	var water_height := SEA_LEVEL - SEA_FLOOR
	var sea := _cylinder(
		"UnderseaPixelWater",
		water_height,
		Vector3(0.0, (SEA_LEVEL + SEA_FLOOR) * 0.5, 0.0),
		water
	)
	sea.scale = Vector3(SEA_RADIUS.x, 1.0, SEA_RADIUS.y)
	# Water receives shadows from the temple; it never casts onto itself.
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_model() -> void:
	temple_root = MODEL_SCENE.instantiate() as Node3D
	temple_root.name = "UnderseaTempleAsset"
	temple_root.position = MODEL_ROOT_POS
	temple_root.scale = Vector3.ONE * MODEL_SCALE
	add_child(temple_root)
	_configure_imported(temple_root)


func _setup_water_reflection() -> void:
	if camera == null or temple_root == null:
		return
	var sea := get_node_or_null("UnderseaPixelWater") as MeshInstance3D
	if sea == null or not (sea.material_override is ShaderMaterial):
		return
	var sources: Array[MeshInstance3D] = []
	_collect_above_water_meshes(temple_root, sources)
	reflection_rig = REFLECTION_SCRIPT.new()
	reflection_rig.name = "UnderseaReflection"
	add_child(reflection_rig)
	reflection_rig.setup(camera, sea.material_override as ShaderMaterial, key_light, sources, SEA_LEVEL)
	sun_shadow_rig = SUN_SHADOW_SCRIPT.new()
	sun_shadow_rig.name = "UnderseaSunShadow"
	add_child(sun_shadow_rig)
	sun_shadow_rig.setup(camera, sea.material_override as ShaderMaterial, key_light, sources, SEA_LEVEL)


func _collect_above_water_meshes(node: Node, output: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		if instance.mesh != null and instance.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			var world_aabb := instance.global_transform * instance.get_aabb()
			if world_aabb.end.y > SEA_LEVEL + 0.04:
				output.append(instance)
	for child in node.get_children():
		_collect_above_water_meshes(child, output)


func _configure_imported(node: Node) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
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
	footer.text = "Q / E 旋转视角  ·  点击右上角切换场景  ·  左下滑块调节太阳方向"
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	footer.position = Vector2(18, -25)
	footer.add_theme_font_size_override("font_size", 9)
	footer.add_theme_color_override("font_color", Color("#608d98"))
	control.add_child(footer)
	_build_sun_panel(control)
	var switcher := SCENE_SWITCHER_SCRIPT.new()
	switcher.current_scene_id = "temple"
	add_child(switcher)


func set_sun_angles(azimuth_deg: float, elevation_deg: float) -> void:
	sun_azimuth_deg = fposmod(azimuth_deg, 360.0)
	sun_elevation_deg = clampf(elevation_deg, 8.0, 86.0)
	var az := deg_to_rad(sun_azimuth_deg)
	var el := deg_to_rad(sun_elevation_deg)
	var dir_to_sun := Vector3(cos(az) * cos(el), sin(el), -sin(az) * cos(el)).normalized()
	if key_light != null and is_instance_valid(key_light):
		key_light.basis = Basis.looking_at(-dir_to_sun, Vector3.UP)
		# Lower sun warms toward golden-hour amber, noon sun stays crisp cream.
		var low_warm := clampf(1.0 - (sun_elevation_deg - 10.0) / 45.0, 0.0, 1.0)
		key_light.light_color = Color("#ffeed4").lerp(Color("#ffca85"), low_warm * 0.7)
	if sea_water_material() != null:
		sea_water_material().set_shader_parameter("sun_direction", dir_to_sun)
		if camera != null and is_instance_valid(camera):
			sea_water_material().set_shader_parameter("sun_direction_view", (camera.global_transform.basis.inverse() * dir_to_sun).normalized())
	if sun_shadow_rig != null and is_instance_valid(sun_shadow_rig):
		sun_shadow_rig.update_sun_direction(dir_to_sun)
	if sun_azimuth_slider != null:
		sun_azimuth_slider.set_value_no_signal(sun_azimuth_deg)
		sun_azimuth_value.text = "%d°" % (int(round(sun_azimuth_deg)) % 360)
		sun_elevation_slider.set_value_no_signal(sun_elevation_deg)
		sun_elevation_value.text = "%d°" % int(round(sun_elevation_deg))
		if key_light != null:
			var pct := int(round(key_light.shadow_opacity * 100.0))
			sun_strength_slider.set_value_no_signal(float(pct))
			sun_strength_value.text = "%d%%" % pct


func set_sun_shadow_strength(percent: float) -> void:
	var opacity := clampf(percent / 100.0, 0.0, 1.0)
	if key_light != null and is_instance_valid(key_light):
		key_light.shadow_opacity = opacity
	if sea_water_material() != null:
		sea_water_material().set_shader_parameter("cast_shadow_strength", opacity)
	if sun_strength_value != null:
		sun_strength_value.text = "%d%%" % int(round(clampf(percent, 0.0, 100.0)))


func sea_water_material() -> ShaderMaterial:
	var sea := get_node_or_null("UnderseaPixelWater") as MeshInstance3D
	if sea != null and sea.material_override is ShaderMaterial:
		return sea.material_override as ShaderMaterial
	return null


func _build_sun_panel(parent: Control) -> void:
	sun_panel = Panel.new()
	sun_panel.name = "SunControlPanel"
	sun_panel.position = Vector2(12, 234)
	sun_panel.size = Vector2(204, 94)
	sun_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.025, 0.065, 0.090, 0.90)
	panel_style.border_color = Color("#356472")
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(2)
	panel_style.content_margin_left = 4
	panel_style.content_margin_right = 4
	panel_style.content_margin_top = 3
	panel_style.content_margin_bottom = 3
	sun_panel.add_theme_stylebox_override("panel", panel_style)
	parent.add_child(sun_panel)

	var btn_normal := _sun_button_style(Color(0.07, 0.19, 0.24, 0.95), Color("#356472"))
	var btn_hover := _sun_button_style(Color(0.12, 0.29, 0.34, 0.98), Color("#5b96a6"))
	var btn_pressed := _sun_button_style(Color(0.42, 0.34, 0.16, 0.98), Color("#f0cf8b"))

	sun_toggle_button = Button.new()
	sun_toggle_button.name = "SunToggleButton"
	sun_toggle_button.position = Vector2(5, 4)
	sun_toggle_button.size = Vector2(92, 20)
	sun_toggle_button.text = "太阳方向 ▾"
	sun_toggle_button.add_theme_font_size_override("font_size", 10)
	sun_toggle_button.add_theme_color_override("font_color", Color("#f0cf8b"))
	sun_toggle_button.add_theme_stylebox_override("normal", btn_normal)
	sun_toggle_button.add_theme_stylebox_override("hover", btn_hover)
	sun_toggle_button.add_theme_stylebox_override("pressed", btn_pressed)
	sun_toggle_button.add_theme_stylebox_override("focus", btn_hover)
	sun_toggle_button.pressed.connect(_on_sun_toggle_pressed)
	sun_panel.add_child(sun_toggle_button)

	sun_auto_button = Button.new()
	sun_auto_button.name = "SunAutoButton"
	sun_auto_button.toggle_mode = true
	sun_auto_button.position = Vector2(101, 4)
	sun_auto_button.size = Vector2(46, 20)
	sun_auto_button.text = "自动"
	sun_auto_button.tooltip_text = "自动旋转太阳方位，观察影子实时扫动"
	sun_auto_button.add_theme_font_size_override("font_size", 9)
	sun_auto_button.add_theme_color_override("font_color", Color("#cbe3e6"))
	sun_auto_button.add_theme_color_override("font_pressed_color", Color("#ffe2a1"))
	sun_auto_button.add_theme_stylebox_override("normal", btn_normal)
	sun_auto_button.add_theme_stylebox_override("hover", btn_hover)
	sun_auto_button.add_theme_stylebox_override("pressed", btn_pressed)
	sun_auto_button.add_theme_stylebox_override("focus", btn_hover)
	sun_auto_button.toggled.connect(func(on: bool) -> void:
		sun_auto_rotate = on
	)
	sun_panel.add_child(sun_auto_button)

	var reset_btn := Button.new()
	reset_btn.name = "SunResetButton"
	reset_btn.position = Vector2(151, 4)
	reset_btn.size = Vector2(46, 20)
	reset_btn.text = "重置"
	reset_btn.add_theme_font_size_override("font_size", 9)
	reset_btn.add_theme_color_override("font_color", Color("#cbe3e6"))
	reset_btn.add_theme_stylebox_override("normal", btn_normal)
	reset_btn.add_theme_stylebox_override("hover", btn_hover)
	reset_btn.add_theme_stylebox_override("pressed", btn_pressed)
	reset_btn.add_theme_stylebox_override("focus", btn_hover)
	reset_btn.pressed.connect(func() -> void:
		if sun_auto_button != null:
			sun_auto_button.button_pressed = false
		sun_auto_rotate = false
		set_sun_angles(DEFAULT_SUN_AZIMUTH, DEFAULT_SUN_ELEVATION)
		set_sun_shadow_strength(100.0)
	)
	sun_panel.add_child(reset_btn)

	sun_panel_body = Control.new()
	sun_panel_body.name = "SunSlidersBody"
	sun_panel_body.position = Vector2.ZERO
	sun_panel_body.size = Vector2(204, 94)
	sun_panel_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sun_panel.add_child(sun_panel_body)

	var track_style := StyleBoxFlat.new()
	track_style.bg_color = Color("#163845")
	track_style.set_corner_radius_all(2)
	track_style.content_margin_top = 3
	track_style.content_margin_bottom = 3
	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = Color("#c89f52")
	fill_style.set_corner_radius_all(2)
	fill_style.content_margin_top = 3
	fill_style.content_margin_bottom = 3

	sun_azimuth_slider = _make_sun_slider(sun_panel_body, "SunAzimuthSlider", 28, 0.0, 360.0, sun_azimuth_deg, track_style, fill_style)
	sun_azimuth_value = _make_sun_row(sun_panel_body, "SunAzimuthLabel", "方位", 28)
	sun_elevation_slider = _make_sun_slider(sun_panel_body, "SunElevationSlider", 49, 8.0, 85.0, sun_elevation_deg, track_style, fill_style)
	sun_elevation_value = _make_sun_row(sun_panel_body, "SunElevationLabel", "高度", 49)
	sun_strength_slider = _make_sun_slider(sun_panel_body, "SunShadowSlider", 70, 0.0, 100.0, key_light.shadow_opacity * 100.0 if key_light != null else 100.0, track_style, fill_style)
	sun_strength_value = _make_sun_row(sun_panel_body, "SunShadowLabel", "影子", 70)

	sun_azimuth_slider.value_changed.connect(func(v: float) -> void:
		set_sun_angles(v, sun_elevation_deg)
	)
	sun_elevation_slider.value_changed.connect(func(v: float) -> void:
		set_sun_angles(sun_azimuth_deg, v)
	)
	sun_strength_slider.value_changed.connect(func(v: float) -> void:
		set_sun_shadow_strength(v)
	)
	set_sun_angles(sun_azimuth_deg, sun_elevation_deg)


func _make_sun_row(parent: Control, node_name: String, caption: String, y: float) -> Label:
	var caption_label := Label.new()
	caption_label.text = caption
	caption_label.position = Vector2(8, y)
	caption_label.size = Vector2(26, 18)
	caption_label.add_theme_font_size_override("font_size", 10)
	caption_label.add_theme_color_override("font_color", Color("#b8d8dc"))
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(caption_label)

	var value_label := Label.new()
	value_label.name = node_name
	value_label.position = Vector2(150, y)
	value_label.size = Vector2(46, 18)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_font_size_override("font_size", 10)
	value_label.add_theme_color_override("font_color", Color("#f0cf8b"))
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(value_label)
	return value_label


func _make_sun_slider(parent: Control, node_name: String, y: float, min_v: float, max_v: float, init_v: float, track: StyleBoxFlat, fill: StyleBoxFlat) -> HSlider:
	var slider := HSlider.new()
	slider.name = node_name
	slider.position = Vector2(36, y + 1)
	slider.size = Vector2(110, 16)
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = 1.0
	slider.value = init_v
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	parent.add_child(slider)
	return slider


func _sun_button_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.content_margin_left = 2
	s.content_margin_right = 2
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	return s


func _on_sun_toggle_pressed() -> void:
	if sun_panel_body == null:
		return
	sun_panel_body.visible = not sun_panel_body.visible
	sun_panel.size.y = 94.0 if sun_panel_body.visible else 28.0
	sun_toggle_button.text = "太阳方向 ▾" if sun_panel_body.visible else "太阳方向 ▸"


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
