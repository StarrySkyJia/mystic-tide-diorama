extends Node3D

## Christmas Village / 圣诞村落 — a twilight diorama built around the supplied
## 3D model. The original OBJ/MTL/JPG stay intact in assets/christmas_village.
## This scene corrects the imported PBR surface for snow, mounts the reusable
## `ChristmasLightingModule` (blue-hour sky, shadowed moon key, warm bounce,
## lantern/window practicals and soft glows), adds drifting lit snow and
## the shared switcher. Q/E (or ←/→) or a horizontal mouse drag orbit a full
## 360°; the mouse wheel zooms. The on-screen light panel switches the rig on
## or off and dims/boosts it from 0% to 200%. No boat is spawned: this is a
## pure viewing diorama.

const MODEL_PATH := "res://assets/christmas_village/圣诞村落3d模型.obj"
const BASE_TEXTURE_PATH := "res://assets/christmas_village/圣诞村落3d模型_basecolor.jpg"
const LIT_TEXTURE_PATH := "res://assets/christmas_village/christmas_village_lit.png"
const LIGHTING_MODULE := preload("res://scripts/christmas_lighting_module.gd")
const SWITCHER_SCRIPT := preload("res://scripts/scene_switcher.gd")

const LOOP_SECONDS := 12.0
const TAU := PI * 2.0
const BACKGROUND_FALLBACK := Color("#091327")

# Hero framing: the complete plinth, star and lane lantern fit inside the
# 640×360 pixel plate with clearance for the top navigation and footer.
const CAMERA_TARGET := Vector3(0.045, 0.283, 0.012)
const CAMERA_BASE_OFFSET := Vector3(1.415, 0.865, 1.415)
const CAMERA_BASE_FOV := 36.0
const CAMERA_MIN_FOV := 29.0
const CAMERA_MAX_FOV := 44.0
const ORBIT_RADIANS_PER_SECOND := 0.95
## One horizontal drag across the viewport width turns exactly one full circle.
const ORBIT_DRAG_TURNS_PER_WIDTH := 1.0

const SNOW_COUNT := 156
const SNOW_MIN_Y := 0.012
const SNOW_HEIGHT := 1.085
const SNOW_COOL := Color("#d6e6ff")
const SNOW_WARM := Color("#ffd797")

var model_instance: MeshInstance3D
var lighting_module: ChristmasLightingModule
var camera: Camera3D
var snowfall: MultiMeshInstance3D
var snow_multimesh: MultiMesh
var snow_flakes: Array[Dictionary] = []
var snow_count := 0
var triangles_drawn := 0
var _hud_layer: CanvasLayer
var _switcher: CanvasLayer
var _orbit_yaw := 0.0
var _target_orbit_yaw := 0.0
var _target_fov := CAMERA_BASE_FOV
var _time := 0.0
var _input_ready := false
var _dragging_orbit := false
var _last_drag_x := 0.0
var _power_button: Button
var _brightness_slider: HSlider
var _brightness_label: Label
var _lighting_title: Label
var _lighting_accent: ColorRect
## Preview helper: freezes real-time processing so frames sample `_animate_at`.
var capture_mode := false


func _ready() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	snow_flakes.clear()
	triangles_drawn = 0
	snow_count = 0
	_time = 0.0
	_orbit_yaw = 0.0
	_target_orbit_yaw = 0.0
	_target_fov = CAMERA_BASE_FOV
	_dragging_orbit = false
	_last_drag_x = 0.0
	RenderingServer.set_default_clear_color(BACKGROUND_FALLBACK)
	_setup_camera()
	_build_lighting()
	_load_model()
	_build_snow()
	_build_hud()
	if not capture_mode:
		_add_switcher()
	_animate_at(0.0)


func _process(delta: float) -> void:
	if capture_mode:
		return
	_time = fmod(_time + delta, LOOP_SECONDS)
	_animate_at(_time)
	_update_camera(delta)


# ---------------------------------------------------------------------------
# Lighting module + imported geometry.
# ---------------------------------------------------------------------------
func _build_lighting() -> void:
	var base_texture := load(BASE_TEXTURE_PATH) as Texture2D
	var lit_texture := load(LIT_TEXTURE_PATH) as Texture2D
	if base_texture == null:
		push_error("Christmas Village: missing base texture %s" % BASE_TEXTURE_PATH)
	if lit_texture == null:
		push_warning("Christmas Village: missing lit-window mask %s — run tools/build_christmas_emissive.py" % LIT_TEXTURE_PATH)
	lighting_module = LIGHTING_MODULE.new()
	lighting_module.name = "ChristmasLightingModule"
	lighting_module.auto_animate = false
	add_child(lighting_module)
	lighting_module.build(base_texture, lit_texture)


func _load_model() -> void:
	var mesh := load(MODEL_PATH) as Mesh
	if mesh == null:
		push_error("Christmas Village: missing imported mesh %s" % MODEL_PATH)
		return
	model_instance = MeshInstance3D.new()
	model_instance.name = "ChristmasVillageModel"
	model_instance.mesh = mesh
	model_instance.material_override = lighting_module.surface_material
	model_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(model_instance)
	triangles_drawn = mesh.get_faces().size() / 3


# ---------------------------------------------------------------------------
# Camera — gentle Q/E orbit plus direct horizontal drag, both unlimited and
# wrapped to one turn. Wheel zoom uses the same eased FOV grammar as Atoll.
# ---------------------------------------------------------------------------
func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "ChristmasCamera"
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = CAMERA_BASE_FOV
	camera.near = 0.06
	camera.far = 60.0
	camera.current = true
	add_child(camera)
	_apply_camera()


func _apply_camera() -> void:
	if camera == null:
		return
	var rotated := Basis(Vector3.UP, _orbit_yaw) * CAMERA_BASE_OFFSET
	camera.position = CAMERA_TARGET + rotated
	camera.look_at(CAMERA_TARGET, Vector3.UP)


func _update_camera(delta: float) -> void:
	if _input_ready:
		var turn := Input.get_axis("christmas_view_left", "christmas_view_right")
		if not is_zero_approx(turn):
			_target_orbit_yaw = wrapf(_target_orbit_yaw - turn * ORBIT_RADIANS_PER_SECOND * delta, -PI, PI)
	# Interpolate along the shortest arc, so crossing ±180° never snaps or
	# doubles back while the target itself may pass through any number of turns.
	var yaw_delta := wrapf(_target_orbit_yaw - _orbit_yaw, -PI, PI)
	_orbit_yaw = wrapf(_orbit_yaw + yaw_delta * (1.0 - exp(-9.0 * delta)), -PI, PI)
	camera.fov = lerpf(camera.fov, _target_fov, 1.0 - exp(-11.0 * delta))
	_apply_camera()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or capture_mode:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT:
			# GUI controls consume their own clicks before this handler, so a
			# drag only starts on the unobstructed 3D view.
			_dragging_orbit = mouse.pressed
			if _dragging_orbit:
				_last_drag_x = mouse.position.x
			return
		if not mouse.pressed:
			return
		if mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_fov = clampf(_target_fov - 1.25, CAMERA_MIN_FOV, CAMERA_MAX_FOV)
		elif mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_fov = clampf(_target_fov + 1.25, CAMERA_MIN_FOV, CAMERA_MAX_FOV)
	elif event is InputEventMouseMotion and _dragging_orbit:
		var motion := event as InputEventMouseMotion
		if (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_dragging_orbit = false
			return
		var dx := motion.position.x - _last_drag_x
		_last_drag_x = motion.position.x
		var viewport_width := maxf(get_viewport().get_visible_rect().size.x, 1.0)
		_target_orbit_yaw = wrapf(_target_orbit_yaw - dx * TAU / viewport_width * ORBIT_DRAG_TURNS_PER_WIDTH, -PI, PI)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_dragging_orbit = false


func _ensure_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.25)
	for key in keys:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = key
		InputMap.action_add_event(action, key_event)


func _setup_input() -> void:
	_ensure_action("christmas_view_left", [KEY_Q, KEY_LEFT])
	_ensure_action("christmas_view_right", [KEY_E, KEY_RIGHT])
	_input_ready = true


# ---------------------------------------------------------------------------
# Looping 3D snowfall. Each flake travels an integer number of full height
# spans per 12 s; multi-scale billboards catch cool sky and warm lantern light.
# ---------------------------------------------------------------------------
func _build_snow() -> void:
	var texture := _make_snow_texture()
	var material := StandardMaterial3D.new()
	material.resource_name = "ChristmasSnowflake"
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.albedo_texture = texture
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.disable_receive_shadows = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var quad := QuadMesh.new()
	quad.resource_name = "SnowflakeQuad"
	quad.size = Vector2(1.0, 1.0)
	quad.material = material
	snow_multimesh = MultiMesh.new()
	snow_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	snow_multimesh.use_colors = true
	snow_multimesh.mesh = quad
	snow_multimesh.instance_count = SNOW_COUNT
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x0C4154A
	for i in range(SNOW_COUNT):
		# Three interleaved depth/speed bands: fine distant dust, medium snow,
		# and a few nearer drifting flakes. No flake is larger than ~5 px.
		var band := i % 3
		var is_near := band == 0
		var is_fine := band == 2
		var extent := 0.61 if is_near else (0.66 if is_fine else 0.585)
		var diameter := rng.randf_range(0.0055, 0.0095) if is_fine else (rng.randf_range(0.0105, 0.0165) if is_near else rng.randf_range(0.0076, 0.0122))
		snow_flakes.append({
			"x": rng.randf_range(-extent, extent),
			"z": rng.randf_range(-extent, extent),
			"y": rng.randf_range(SNOW_MIN_Y, SNOW_MIN_Y + SNOW_HEIGHT),
			"size": diameter,
			"alpha": rng.randf_range(0.62, 0.94) if is_near else (rng.randf_range(0.30, 0.56) if is_fine else rng.randf_range(0.46, 0.80)),
			"cycles": 2 if is_near else 1,
			"sway": rng.randf_range(0.018, 0.060) if is_near else rng.randf_range(0.009, 0.039),
			"sway_rate": rng.randi_range(1, 4),
			"phase": rng.randf_range(0.0, TAU),
		})
		var flake: Dictionary = snow_flakes[i]
		# Correct the cycle count explicitly after choosing the depth band.
		if is_fine:
			flake["cycles"] = 1
		elif not is_near:
			flake["cycles"] = 1 + (i % 5) % 2
	snowfall = MultiMeshInstance3D.new()
	snowfall.name = "ChristmasSnowfall"
	snowfall.multimesh = snow_multimesh
	snowfall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	snowfall.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	snowfall.custom_aabb = AABB(Vector3(-0.8, -0.05, -0.8), Vector3(1.6, 1.35, 1.6))
	add_child(snowfall)
	snow_count = snow_flakes.size()


func _make_snow_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.24, 0.52, 0.78, 1.0])
	gradient.colors = PackedColorArray([
		Color(1, 1, 1, 1.0),
		Color(1, 1, 1, 0.94),
		Color(1, 1, 1, 0.52),
		Color(1, 1, 1, 0.14),
		Color(1, 1, 1, 0.0),
	])
	var texture := GradientTexture2D.new()
	texture.width = 48
	texture.height = 48
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	return texture


func _animate_at(t: float) -> void:
	_time = fmod(t, LOOP_SECONDS)
	if lighting_module != null:
		lighting_module.animate_at(_time)
	_update_snow(_time)


func _update_snow(t: float) -> void:
	if snow_multimesh == null:
		return
	var w := TAU * t / LOOP_SECONDS
	var warm_gain := clampf(lighting_module.get_light_gain(), 0.0, 1.0) if lighting_module != null else 0.0
	var lights_available := warm_gain > 0.0 and lighting_module.practical_lights.size() > 0
	for i in range(snow_flakes.size()):
		var flake: Dictionary = snow_flakes[i]
		var cycles := float(flake["cycles"])
		var phase := float(flake["phase"])
		var x := float(flake["x"]) + sin(w * float(flake["sway_rate"]) + phase) * float(flake["sway"])
		var z := float(flake["z"]) + cos(w * (float(flake["sway_rate"]) + 1.0) + phase * 1.37) * float(flake["sway"]) * 0.55
		var fallen := fposmod(float(flake["y"]) - SNOW_MIN_Y - cycles * SNOW_HEIGHT * t / LOOP_SECONDS, SNOW_HEIGHT)
		var y := SNOW_MIN_Y + fallen
		var pos := Vector3(x, y, z)
		var edge := smoothstep(0.0, 0.055, fallen) * (1.0 - smoothstep(SNOW_HEIGHT - 0.13, SNOW_HEIGHT, fallen))
		var warm := 0.0
		if lights_available:
			for light in lighting_module.practical_lights:
				var reach := light.omni_range * 1.32
				var d := pos.distance_to(light.position)
				if d < reach:
					var bloom := 1.0 - d / reach
					warm = maxf(warm, bloom * bloom * warm_gain)
		var tint := SNOW_COOL.lerp(SNOW_WARM, clampf(warm * 0.88, 0.0, 0.88))
		var alpha := float(flake["alpha"]) * edge * (1.0 + warm * 0.12)
		var size := float(flake["size"])
		snow_multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * size), pos))
		snow_multimesh.set_instance_color(i, Color(tint.r, tint.g, tint.b, clampf(alpha, 0.0, 1.0)))


# ---------------------------------------------------------------------------
# HUD + shared switcher.
# ---------------------------------------------------------------------------
func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "ChristmasHud"
	_hud_layer.layer = 10
	add_child(_hud_layer)

	var panel := ColorRect.new()
	panel.name = "TitlePlate"
	panel.position = Vector2(12, 10)
	panel.size = Vector2(232, 36)
	panel.color = Color(0.035, 0.058, 0.115, 0.88)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(panel)
	var candle_accent := ColorRect.new()
	candle_accent.name = "CandleAccent"
	candle_accent.position = Vector2(12, 10)
	candle_accent.size = Vector2(2, 36)
	candle_accent.color = Color("#ffcb7a")
	candle_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(candle_accent)
	var frost_accent := ColorRect.new()
	frost_accent.name = "FrostAccent"
	frost_accent.position = Vector2(232, 10)
	frost_accent.size = Vector2(1, 36)
	frost_accent.color = Color(0.50, 0.72, 0.93, 0.32)
	frost_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(frost_accent)

	var title := Label.new()
	title.name = "ChristmasTitle"
	title.position = Vector2(22, 11)
	title.text = "圣诞村落"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color("#fff1d4"))
	_hud_layer.add_child(title)
	var subtitle := Label.new()
	subtitle.name = "ChristmasSubtitle"
	subtitle.position = Vector2(23, 31)
	subtitle.text = "CHRISTMAS VILLAGE  /  BLUE HOUR"
	subtitle.add_theme_font_size_override("font_size", 7)
	subtitle.add_theme_color_override("font_color", Color("#9fc1df"))
	_hud_layer.add_child(subtitle)

	var footer := Label.new()
	footer.name = "ChristmasFooter"
	footer.position = Vector2(14, 340)
	footer.text = "Q / E / 鼠标拖动 360° 环绕 · 滚轮缩放"
	footer.add_theme_font_size_override("font_size", 8)
	footer.add_theme_color_override("font_color", Color("#9bb6d8"))
	_hud_layer.add_child(footer)
	_build_lighting_controls()


# ---------------------------------------------------------------------------
# Lighting control strip — bottom-right glass plate matching the title plate.
# It only calls the reusable module's public controls; snow reacts through
# `lighting_changed`, and the sky stays visible as the lights go dark.
# ---------------------------------------------------------------------------
func _build_lighting_controls() -> void:
	var panel := Control.new()
	panel.name = "LightingControlPanel"
	panel.position = Vector2(384, 298)
	panel.size = Vector2(244, 50)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_hud_layer.add_child(panel)

	var backdrop := ColorRect.new()
	backdrop.name = "LightingPanelBackdrop"
	backdrop.position = Vector2.ZERO
	backdrop.size = panel.size
	backdrop.color = Color(0.035, 0.058, 0.115, 0.90)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(backdrop)
	_lighting_accent = ColorRect.new()
	_lighting_accent.name = "LightingPanelAccent"
	_lighting_accent.position = Vector2.ZERO
	_lighting_accent.size = Vector2(2, 50)
	_lighting_accent.color = Color("#ffcb7a")
	_lighting_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_lighting_accent)
	var frost_edge := ColorRect.new()
	frost_edge.name = "LightingPanelFrostEdge"
	frost_edge.position = Vector2(243, 0)
	frost_edge.size = Vector2(1, 50)
	frost_edge.color = Color(0.50, 0.72, 0.93, 0.26)
	frost_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(frost_edge)

	_lighting_title = Label.new()
	_lighting_title.name = "LightingPanelTitle"
	_lighting_title.position = Vector2(11, 17)
	_lighting_title.text = "灯光"
	_lighting_title.add_theme_font_size_override("font_size", 10)
	_lighting_title.add_theme_color_override("font_color", Color("#ffe6bd"))
	_lighting_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_lighting_title)

	_power_button = Button.new()
	_power_button.name = "LightingPowerButton"
	_power_button.position = Vector2(46, 12)
	_power_button.size = Vector2(66, 26)
	_power_button.text = "灯光 开"
	_power_button.toggle_mode = true
	_power_button.button_pressed = true
	_power_button.focus_mode = Control.FOCUS_NONE
	_power_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_power_button.add_theme_font_size_override("font_size", 9)
	_style_lighting_power_button(true)
	_power_button.pressed.connect(_on_lighting_power_pressed)
	panel.add_child(_power_button)

	_brightness_label = Label.new()
	_brightness_label.name = "LightingBrightnessLabel"
	_brightness_label.position = Vector2(122, 6)
	_brightness_label.size = Vector2(110, 12)
	_brightness_label.text = "亮度 100%"
	_brightness_label.add_theme_font_size_override("font_size", 8)
	_brightness_label.add_theme_color_override("font_color", Color("#cfe1f2"))
	_brightness_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_brightness_label)

	_brightness_slider = HSlider.new()
	_brightness_slider.name = "LightingBrightnessSlider"
	_brightness_slider.position = Vector2(121, 23)
	_brightness_slider.size = Vector2(111, 18)
	_brightness_slider.min_value = 0.0
	_brightness_slider.max_value = 200.0
	_brightness_slider.step = 1.0
	_brightness_slider.value = 100.0
	_brightness_slider.editable = true
	_brightness_slider.focus_mode = Control.FOCUS_NONE
	_brightness_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_brightness_slider.tooltip_text = "拖动调节灯光亮度（0–200%）"
	_brightness_slider.add_theme_stylebox_override("slider", _make_lighting_track_style(Color("#17263a"), Color("#425872")))
	_brightness_slider.add_theme_stylebox_override("grabber_area", _make_lighting_track_style(Color("#ffcb7a"), Color("#ffe3a8")))
	_brightness_slider.add_theme_stylebox_override("grabber_area_highlight", _make_lighting_track_style(Color("#ffd993"), Color("#fff0c9")))
	_brightness_slider.add_theme_icon_override("grabber", _make_lighting_grabber(Color("#fff7e3"), Color("#ffc76e")))
	_brightness_slider.add_theme_icon_override("grabber_highlight", _make_lighting_grabber(Color("#fffdf4"), Color("#ffe3a0")))
	_brightness_slider.value_changed.connect(_on_lighting_brightness_changed)
	panel.add_child(_brightness_slider)

	if lighting_module != null:
		lighting_module.lighting_changed.connect(_on_lighting_changed)
	_refresh_lighting_controls(lighting_module.lights_enabled, lighting_module.brightness)


func _on_lighting_power_pressed() -> void:
	if lighting_module != null:
		lighting_module.set_lights_enabled(_power_button.button_pressed)


func _on_lighting_brightness_changed(value: float) -> void:
	if lighting_module != null:
		lighting_module.set_brightness(value / 100.0)


func _on_lighting_changed(enabled: bool, brightness: float) -> void:
	_refresh_lighting_controls(enabled, brightness)
	if snow_multimesh != null:
		_update_snow(_time)


func _refresh_lighting_controls(enabled: bool, brightness: float) -> void:
	if _power_button == null or _brightness_slider == null:
		return
	_power_button.set_pressed_no_signal(enabled)
	_power_button.text = "灯光 开" if enabled else "灯光 关"
	_power_button.tooltip_text = "关闭全部灯光" if enabled else "打开全部灯光"
	_style_lighting_power_button(enabled)
	_brightness_slider.editable = enabled
	_brightness_slider.set_value_no_signal(roundf(brightness * 100.0))
	_brightness_slider.modulate = Color(1.0, 1.0, 1.0, 1.0 if enabled else 0.38)
	_brightness_slider.tooltip_text = "拖动调节灯光亮度（0–200%）" if enabled else "先打开灯光，再调节亮度"
	_brightness_label.text = "亮度 %d%%" % roundi(brightness * 100.0)
	_brightness_label.add_theme_color_override("font_color", Color("#cfe1f2") if enabled else Color("#8197ae"))
	_lighting_title.add_theme_color_override("font_color", Color("#ffe6bd") if enabled else Color("#93a9bf"))
	_lighting_accent.color = Color("#ffcb7a") if enabled else Color("#657b93")


func _style_lighting_power_button(enabled: bool) -> void:
	if _power_button == null:
		return
	var warm := _make_lighting_button_style(Color("#6f4d25"), Color("#ffd58d"))
	var warm_hover := _make_lighting_button_style(Color("#805b30"), Color("#ffe6b5"))
	var cool := _make_lighting_button_style(Color("#142234"), Color("#3f536b"))
	var cool_hover := _make_lighting_button_style(Color("#20344a"), Color("#9cbddb"))
	_power_button.add_theme_stylebox_override("normal", warm if enabled else cool)
	_power_button.add_theme_stylebox_override("pressed", warm)
	_power_button.add_theme_stylebox_override("hover", warm_hover if enabled else cool_hover)
	_power_button.add_theme_stylebox_override("hover_pressed", warm_hover)
	_power_button.add_theme_stylebox_override("disabled", cool)
	_power_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_power_button.add_theme_color_override("font_color", Color("#fff4dd") if enabled else Color("#b9cadd"))
	_power_button.add_theme_color_override("font_hover_color", Color("#fff8e9") if enabled else Color("#fff1d4"))
	_power_button.add_theme_color_override("font_pressed_color", Color("#fff4dd"))
	_power_button.add_theme_color_override("font_hover_pressed_color", Color("#fff8e9"))
	_power_button.add_theme_color_override("font_disabled_color", Color("#8197ae"))


func _make_lighting_button_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.set_content_margin_all(3)
	return style


func _make_lighting_track_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	style.content_margin_left = 2.0
	style.content_margin_right = 2.0
	return style


func _make_lighting_grabber(core: Color, edge: Color) -> ImageTexture:
	var icon_size := 16
	var image := Image.create(icon_size, icon_size, false, Image.FORMAT_RGBA8)
	for y in range(icon_size):
		for x in range(icon_size):
			var offset := Vector2(float(x) + 0.5 - 8.0, float(y) + 0.5 - 8.0)
			var distance := offset.length()
			var coverage := clampf(6.25 - distance, 0.0, 1.0)
			if coverage <= 0.0:
				continue
			var color := core.lerp(edge, smoothstep(0.0, 6.0, distance))
			color.a = coverage
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


func _add_switcher() -> void:
	_setup_input()
	_switcher = SWITCHER_SCRIPT.new()
	_switcher.current_scene_id = "village"
	add_child(_switcher)
