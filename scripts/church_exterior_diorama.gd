extends "res://scripts/church_exterior.gd"

## Ruins exterior, recomposed as a tidal diorama in the visual language of the
## abyssal temple: one closed square sea-glass block over the drowned masonry,
## a real planar mirror and a true
## projected cast-shadow mask under a movable sun, plus the shared height-fog /
## god-ray stack with its live controls. The legacy endless-ocean implementation
## stays intact in church_exterior.gd; this subclass replaces the water block,
## light rig and framing while inheriting ruins, boat, fog and control wiring.

const DIORAMA_SEA_SHADER := preload("res://shaders/exterior_diorama_sea.gdshader")

# Same viewing direction and orthographic pitch as the shared exterior camera,
# slid along its own screen-right axis so the diorama sits clear of the open
# light/fog controls on the left.
const DIORAMA_CAMERA_POS := Vector3(18.45, 16.72, 21.75)
const DIORAMA_CAMERA_TARGET := Vector3(-0.15, 1.25, 0.55)
const DIORAMA_CAMERA_SIZE := 20.0

const SLAB_CENTER := Vector2(-0.25, -0.15)
const SLAB_SIDE := 20.2
const SLAB_BOTTOM := -1.28
const SLAB_PIXEL_CELLS := 16.0
const DIORAMA_FOAM_GAIN := 0.82
const WATER_TRANSPARENCY_DEFAULT := 100.0
const WATER_TURBIDITY_DEFAULT := 0.0
const WATER_PANEL_WIDTH := 204.0
# Mirrored bodies lose weight with the height of their real geometry above
# the waterline; the tide silt shortens that falloff and softens what remains.
const REFLECTION_FADE_START := 0.16
const REFLECTION_FADE_LENGTH := 2.70
const REFLECTION_FADE_TURBIDITY_SCALE := 3.80
const REFLECTION_FADE_TURBIDITY_LOSS := 0.58
# Unified left column: water palette/clarity/silt, fog, then sun. Only one
# card is expanded at a time so the 360px-high canvas stays unobstructed.
const UI_COLUMN_LEFT := 12.0
const UI_COLUMN_TOP := 60.0
const UI_CARD_WIDTH := 204.0
const UI_CARD_GAP := 5.0

# Day/moon system: one 24-hour clock replaces the fixed afternoon sun. The sun
# sweeps a 210° azimuth arc (sunrise 103° → 15:00 lands on the legacy 238°)
# with a sine elevation path; its horizon is forced through the shared rig's
# 8° elevation floor, so the light fades out exactly where it sets and the
# moon rises on the same screen arc into the vacated key-light slot.
const SUN_MAX_ELEVATION := 66.47   # sin(45°)·66.47 = 47.0 → t=15 matches the old sun
const MOON_MAX_ELEVATION := 55.0   # a lower, cooler lunar arc
const SUN_AZIMUTH_AT_SUNRISE := 103.0
const CELESTIAL_RAMP_DEGREES := 8.0  # == SUN_ELEVATION_MIN: the horizon fade band
const CELESTIAL_AUTO_SPEED := 0.5    # in-game hours per second → a day in 48 s
const DEFAULT_TIME := 15.0           # opens on the late-afternoon sun
const SUN_DISC_SIZE := 3.4
const MOON_DISC_SIZE := 3.0
const DISC_ARC_RADIUS := 6.0
const DISC_ARC_CENTER := Vector2(2.0, 2.0)
# FIXED metres behind the orbit target — NOT scaled by zoom (a ratio breaks on
# dolly: camera-distance = orbit distance + depth, and both the facade crossing
# and the far hit advance additively). Empirically the noon top-ray's first
# opaque hit sits at ~65 m while a horizon ray crosses the facade at ~30 m, so
# 13 m keeps the disc inside that window at every zoom: the sun still sets
# behind the ruin, but the disc always draws in open sky. Orthographic
# projection keeps screen size and position independent of this depth.
const DISC_TARGET_DEPTH := 13.0
const CELESTIAL_DISC_SHADER := preload("res://shaders/exterior_celestial_disc.gdshader")

var diorama_slab: MeshInstance3D
var _sea_rim_light: DirectionalLight3D
var _tide_fill: DirectionalLight3D
var water_transparency_percent := WATER_TRANSPARENCY_DEFAULT
var water_turbidity_percent := WATER_TURBIDITY_DEFAULT
var water_controls: PanelContainer
var water_panel_body: Control
var water_toggle_button: Button
var water_transparency_slider: HSlider
var water_transparency_value: Label
var water_turbidity_slider: HSlider
var water_turbidity_value: Label
var master_ui_toggle_button: Button
var ui_controls_hidden := false
var active_ui_card := "water"
var _last_expanded_ui_card := "water"
var time_of_day := DEFAULT_TIME
var celestial_auto := false
var celestial_body := "sun"
var _celestial_phase := 1.0
var shadow_strength_percent := 100.0
var _shadow_ramp := 1.0
var sun_time_slider: HSlider
var sun_time_value: Label
var sun_daynight_value: Label
var sun_disc: MeshInstance3D
var moon_disc: MeshInstance3D


func _setup_environment() -> void:
	super._setup_environment()
	var world := get_node_or_null("ExteriorEnvironment") as WorldEnvironment
	if world != null and world.environment != null:
		var environment := world.environment
		environment.background_color = Color("#07131e")
		environment.ambient_light_color = Color("#93b4c8")
		environment.ambient_light_energy = 0.78
	if key_light != null:
		key_light.light_color = Color("#ffedc9")
		key_light.light_energy = 1.50
		key_light.directional_shadow_max_distance = 30.0
		key_light.shadow_bias = 0.045
		key_light.shadow_normal_bias = 0.55
		key_light.shadow_blur = 1.1
	var fill := get_node_or_null("CoolSkyFill") as DirectionalLight3D
	if fill != null:
		fill.rotation_degrees = Vector3(-25.0, 132.0, 0.0)
		fill.light_color = Color("#6fa9d6")
		fill.light_energy = 0.46
	if rose_light != null:
		rose_light.light_color = Color("#ffb98f")
		rose_light.light_energy = 0.62
		rose_light.omni_range = 4.8
	var cyan_fill := get_node_or_null("WaterBounce") as OmniLight3D
	if cyan_fill != null:
		cyan_fill.light_color = Color("#4fd4d2")
		cyan_fill.light_energy = 0.42
		cyan_fill.omni_range = 6.2
	# Cool abyssal counter-light from the far left keeps the shaded flank of
	# the facade readable and separates it from the ink backdrop.
	_sea_rim_light = DirectionalLight3D.new()
	_sea_rim_light.name = "SeaGlassRim"
	_sea_rim_light.rotation_degrees = Vector3(-34.0, 212.0, 0.0)
	_sea_rim_light.light_color = Color("#82b6e0")
	_sea_rim_light.light_energy = 0.34
	add_child(_sea_rim_light)
	# Low bounce from the luminous lagoon onto undersides of arches and wrecks.
	_tide_fill = DirectionalLight3D.new()
	_tide_fill.name = "LagoonUnderBounce"
	_tide_fill.rotation_degrees = Vector3(16.0, 48.0, 0.0)
	_tide_fill.light_color = Color("#4fd3c2")
	_tide_fill.light_energy = 0.20
	add_child(_tide_fill)


func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "ExteriorCamera"
	camera.set_script(ORBIT_CAMERA)
	camera.set("orbit_target", DIORAMA_CAMERA_TARGET)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = DIORAMA_CAMERA_SIZE
	camera.look_at_from_position(DIORAMA_CAMERA_POS, DIORAMA_CAMERA_TARGET, Vector3.UP)
	camera.current = not Engine.is_editor_hint()
	add_child(camera)


func _build_base() -> void:
	super._build_base()
	# Keep the real drowned masonry (nave, buttresses, gallery, lancets, fallen
	# courses) under the tide. The endless surface meshes are replaced by one
	# square translucent water-column block that samples the submerged geometry.
	var hidden_grid := water.get("_surface_mesh") as Node3D
	if hidden_grid != null:
		hidden_grid.visible = false
	var hidden_floor := water.get("_seabed_floor") as Node3D
	if hidden_floor != null:
		hidden_floor.visible = false
	var surface := _water_surface()
	surface.shader = DIORAMA_SEA_SHADER
	surface.set_shader_parameter("wave_noise", FULL_SEA_NOISE)
	surface.set_shader_parameter("pixel_cells", SLAB_PIXEL_CELLS)
	surface.set_shader_parameter("swell_strength", 1.0)
	surface.set_shader_parameter("foam_amount", 0.32)
	surface.set_shader_parameter("sparkle_amount", 0.34)
	surface.set_shader_parameter("tide_shift", 0.08)
	surface.set_shader_parameter("water_level", WATER_LEVEL)
	surface.set_shader_parameter("river_bottom", SLAB_BOTTOM)
	surface.set_shader_parameter("slab_center", SLAB_CENTER)
	surface.set_shader_parameter("slab_half_extent", SLAB_SIDE * 0.5)
	# Thin surface film over the drowned stonework so the square tide stays
	# legible as water while the nave, buttresses and masonry remain in view.
	surface.set_shader_parameter("veil_strength", 0.08)
	surface.set_shader_parameter("water_transparency", water_transparency_percent / 100.0)
	surface.set_shader_parameter("water_turbidity", water_turbidity_percent / 100.0)
	surface.set_shader_parameter("murk_color", _murk_color_for(water.shallow_color, water.deep_color))
	surface.set_shader_parameter("ext_reflection_strength", 1.06)
	surface.set_shader_parameter("ext_reflection_ripple", 0.24)
	surface.set_shader_parameter("ext_reflection_tint_amount", 0.16)
	surface.set_shader_parameter("ext_reflection_scanline", 0.10)
	surface.set_shader_parameter("ext_reflection_fade_start", REFLECTION_FADE_START)
	surface.set_shader_parameter("ext_reflection_fade_length", REFLECTION_FADE_LENGTH)
	surface.set_shader_parameter("ext_reflection_turbidity_scale", REFLECTION_FADE_TURBIDITY_SCALE)
	surface.set_shader_parameter("ext_reflection_turbidity_loss", REFLECTION_FADE_TURBIDITY_LOSS)
	surface.set_shader_parameter("cast_shadow_strength", CAST_SHADOW_PEAK)
	surface.set_shader_parameter("sunlit_tint", Color(1.045, 1.035, 0.975, 1.0))
	surface.set_shader_parameter("shadow_tint", Color(0.42, 0.58, 0.82, 1.0))

	var slab_height := WATER_LEVEL - SLAB_BOTTOM
	var slab_mesh := BoxMesh.new()
	slab_mesh.size = Vector3(SLAB_SIDE, slab_height, SLAB_SIDE)
	diorama_slab = MeshInstance3D.new()
	diorama_slab.name = "DioramaTideBlock"
	diorama_slab.mesh = slab_mesh
	diorama_slab.material_override = surface
	diorama_slab.layers = 2
	diorama_slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	diorama_slab.position = Vector3(SLAB_CENTER.x, (WATER_LEVEL + SLAB_BOTTOM) * 0.5, SLAB_CENTER.y)
	add_child(diorama_slab)
	water.call("_sync_static_uniforms")
	water.call("_sync_wave_uniforms")
	_apply_ocean_palette(water.shallow_color, water.deep_color)
	_build_celestial_discs()


func _apply_ocean_palette(shallow: Color, deep: Color) -> void:
	super._apply_ocean_palette(shallow, deep)
	if water == null:
		return
	var surface := _water_surface()
	if surface == null:
		return
	# The crystal crests follow the chosen hues while keeping a soft paper-white
	# foam so shadow silhouettes and reflected warm stone stay readable.
	var foam := shallow.lerp(Color.WHITE, 0.86)
	var glint := shallow.lerp(Color.WHITE, 0.44)
	surface.set_shader_parameter("foam_color", foam)
	surface.set_shader_parameter("glint_color", glint)
	surface.set_shader_parameter("crest_glow", DIORAMA_FOAM_GAIN)
	surface.set_shader_parameter("murk_color", _murk_color_for(shallow, deep))


## Suspended silt reads as a pale mineral green-grey lifted from the chosen
## lagoon palette, so recolouring the tide keeps the turbid water coherent.
func _murk_color_for(shallow: Color, deep: Color) -> Color:
	var mineral := Color("#a9b99a")
	var silt := shallow.lerp(mineral, 0.52).lerp(deep, 0.12)
	silt.a = 1.0
	return silt


func _build_approach() -> void:
	# The old endless-ocean stair apron belongs to the drowned sea floor; the
	# sunken masonry beneath the translucent tide already carries the approach.
	pass


func _build_boat() -> void:
	super._build_boat()
	if camera != null:
		camera.set("_follow_target", null)
	if boat_root != null:
		# Keep the drivable boat inside the closed lagoon bowl instead of letting
		# it sail over the cut rim into the ink void.
		boat_root.set("navigate_unbounded", false)
		boat_root.set("sea_radius_x", SLAB_SIDE * 0.5 - 1.05 - absf(SLAB_CENTER.x))
		boat_root.set("sea_radius_z", SLAB_SIDE * 0.5 - 1.05 - absf(SLAB_CENTER.y))


func _build_fog() -> void:
	super._build_fog()
	# A luminous sea-mist volume: clearly readable shafts and depth wash at the
	# opening view, but lighter than the old endless-sea soup so every mirrored
	# lantern, lit arch and projected shadow still reads through it.
	set_fog_controls(0.120, 0.78, 0.34, 0.46, 0.55)
	if fog != null:
		_fog_defaults = {
			"fog_density": 0.120,
			"maximum_opacity": 0.78,
			"sun_scatter": 0.34,
			"shaft_distance": 0.46,
			"height_falloff": 0.55,
		}


func _create_water_color_controls() -> PanelContainer:
	# The diorama uses the foldable palette card with live clarity and silt
	# sliders; compact scenes keep the original fixed swatch card untouched.
	var controls := WATER_COLOR_CONTROLS_SCRIPT.new()
	controls.configure(water)
	controls.enable_panel_mode(water_transparency_percent, Color("#62b0c4"), water_turbidity_percent)
	controls.transparency_changed.connect(_on_water_transparency_changed)
	controls.turbidity_changed.connect(_on_water_turbidity_changed)
	water_controls = controls
	return controls


func _on_water_transparency_changed(percent: float) -> void:
	set_water_transparency(percent)


## 0% = opaque lagoon colours, 100% = the tuned clear film over the drowned stone.
func set_water_transparency(percent: float) -> void:
	water_transparency_percent = clampf(percent, 0.0, 100.0)
	var surface := _water_surface()
	if surface != null and surface.shader == DIORAMA_SEA_SHADER:
		surface.set_shader_parameter("water_transparency", water_transparency_percent / 100.0)
	if water_controls != null and is_instance_valid(water_controls):
		water_controls.call("set_transparency", water_transparency_percent)


func _on_water_turbidity_changed(percent: float) -> void:
	set_water_turbidity(percent)


## 0% = clear polarised lagoon, 100% = dense suspended silt that blankets the
## drowned masonry in drifting milky haze and softens the mirror further.
func set_water_turbidity(percent: float) -> void:
	water_turbidity_percent = clampf(percent, 0.0, 100.0)
	var surface := _water_surface()
	if surface != null and surface.shader == DIORAMA_SEA_SHADER:
		surface.set_shader_parameter("water_turbidity", water_turbidity_percent / 100.0)
	if water_controls != null and is_instance_valid(water_controls):
		water_controls.call("set_turbidity", water_turbidity_percent)


func _build_ui() -> void:
	super._build_ui()
	var layer := get_node_or_null("ExteriorUI") as CanvasLayer
	if layer != null:
		var control := layer.get_child(0) as Control
		if control != null:
			var plate := control.get_child(0) as Panel
			if plate != null:
				for child in plate.get_children():
					if child is Label:
						var label := child as Label
						if label.text.begins_with("CHURCH EXTERIOR"):
							label.text = "RUINS EXTERIOR  /  TIDAL LIGHT STUDY"
			for child in control.get_children():
				if child is Label:
					var footer := child as Label
					if footer.text.begins_with("WASD"):
						footer.text = "WASD 驾船 · Q/E 旋转 · 滚轮缩放 · 右键拖动"
						footer.reset_size()
				# The water card joins fog and sun in one left-hand accordion
				# column. Its live rows cover palette, clarity and turbidity.
			var swatches := control.get_node_or_null("WaterColorControls") as PanelContainer
			water_controls = swatches
			if swatches != null:
				water_panel_body = swatches.get("panel_body") as Control
				water_toggle_button = swatches.get("toggle_button") as Button
				water_transparency_slider = swatches.get("transparency_slider") as HSlider
				water_transparency_value = swatches.get("transparency_value") as Label
				water_turbidity_slider = swatches.get("turbidity_slider") as HSlider
				water_turbidity_value = swatches.get("turbidity_value") as Label
				if water_toggle_button != null:
					water_toggle_button.toggled.connect(_on_water_toggled)
			# One compact master switch hides every tuning card for an unobstructed
			# view; individual cards still fold independently. H toggles the same.
			master_ui_toggle_button = _make_fx_button(control, "HideControlsButton", "隐藏控件", 266.0, 17.0, 72.0, Color("#62b0c4"), true)
			master_ui_toggle_button.tooltip_text = "隐藏 / 显示全部控制面板（H）"
			master_ui_toggle_button.button_pressed = true
			master_ui_toggle_button.toggled.connect(_on_controls_visibility_toggled)
	# The shared tab strip stays untouched in function but docks along the lower
	# right edge here, leaving the upper canvas clear for the tall facade and
	# its reflections.
	var switcher := get_node_or_null("SceneSwitcher") as CanvasLayer
	if switcher != null:
		var bar := switcher.get_node_or_null("SceneSwitchBar") as Control
		if bar != null:
			var viewport_size := get_viewport().get_visible_rect().size
			bar.position = Vector2(viewport_size.x - 12.0 - bar.size.x, viewport_size.y - 29.0)
	# One card opens at a time along the left edge; water (with the new
	# transparency and turbidity controls) is open first, fog and sun wait as
	# compact title bars beneath it.
	_set_active_ui_card(active_ui_card)
	# Push the clock through the light rig once the card exists so the slider,
	# readouts and sky palette all open on the same 15:00 sun.
	_apply_time()


func _on_water_toggled(pressed: bool) -> void:
	_set_active_ui_card("water" if pressed else "none")


func _on_fog_toggled(pressed: bool) -> void:
	_set_active_ui_card("fog" if pressed else "none")


func _on_sun_toggled(pressed: bool) -> void:
	_set_active_ui_card("sun" if pressed else "none")


func _set_active_ui_card(card_id: String) -> void:
	var next := card_id if card_id == "water" or card_id == "fog" or card_id == "sun" else "none"
	active_ui_card = next
	if next != "none":
		_last_expanded_ui_card = next
	var water_open := next == "water"
	var fog_open := next == "fog"
	var sun_open := next == "sun"
	if water_controls != null and is_instance_valid(water_controls):
		water_controls.call("set_collapsed", not water_open)
	if fog_panel_body != null and is_instance_valid(fog_panel_body):
		fog_panel_body.visible = fog_open
	if fog_toggle_button != null and is_instance_valid(fog_toggle_button):
		fog_toggle_button.set_pressed_no_signal(fog_open)
		fog_toggle_button.text = "雾气 ▾" if fog_open else "雾气 ▸"
	if sun_panel_body != null and is_instance_valid(sun_panel_body):
		sun_panel_body.visible = sun_open
	if sun_toggle_button != null and is_instance_valid(sun_toggle_button):
		sun_toggle_button.set_pressed_no_signal(sun_open)
		sun_toggle_button.text = "日月 ▾" if sun_open else "日月 ▸"
	_layout_fx_panels()


func set_ui_collapsed(collapsed: bool) -> void:
	_set_active_ui_card("none" if collapsed else _last_expanded_ui_card)


## Lay the three tuning cards along the left edge. The active card expands in
## place and pushes the collapsed headers below it; nothing jumps sideways or
## overlaps the bottom footer / scene-switch bar.
func _layout_fx_panels() -> void:
	var cursor_y := UI_COLUMN_TOP
	if water_controls != null and is_instance_valid(water_controls):
		water_controls.set_anchors_preset(Control.PRESET_TOP_LEFT)
		water_controls.offset_left = UI_COLUMN_LEFT
		water_controls.offset_top = cursor_y
		water_controls.call("refresh_layout")
		var water_size := water_controls.size
		water_size.x = UI_CARD_WIDTH
		water_controls.size = water_size
		cursor_y += water_controls.size.y + UI_CARD_GAP
	if fog_panel != null and is_instance_valid(fog_panel):
		var fog_h := 136.0
		if fog_panel_body != null and is_instance_valid(fog_panel_body) and not fog_panel_body.visible:
			fog_h = 28.0
		fog_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		fog_panel.offset_left = UI_COLUMN_LEFT
		fog_panel.offset_right = UI_COLUMN_LEFT + UI_CARD_WIDTH
		fog_panel.offset_top = cursor_y
		fog_panel.offset_bottom = cursor_y + fog_h
		cursor_y += fog_h + UI_CARD_GAP
	if sun_panel != null and is_instance_valid(sun_panel):
		var sun_h := 94.0
		if sun_panel_body != null and is_instance_valid(sun_panel_body) and not sun_panel_body.visible:
			sun_h = 28.0
		sun_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		sun_panel.offset_left = UI_COLUMN_LEFT
		sun_panel.offset_right = UI_COLUMN_LEFT + UI_CARD_WIDTH
		sun_panel.offset_top = cursor_y
		sun_panel.offset_bottom = cursor_y + sun_h


func _on_controls_visibility_toggled(pressed: bool) -> void:
	set_ui_controls_hidden(not pressed)


func set_ui_controls_hidden(hidden: bool) -> void:
	ui_controls_hidden = hidden
	if master_ui_toggle_button != null and is_instance_valid(master_ui_toggle_button):
		master_ui_toggle_button.set_pressed_no_signal(not hidden)
		master_ui_toggle_button.text = "显示控件" if hidden else "隐藏控件"
	if water_controls != null and is_instance_valid(water_controls):
		water_controls.visible = not hidden
	if sun_panel != null and is_instance_valid(sun_panel):
		sun_panel.visible = not hidden
	if fog_panel != null and is_instance_valid(fog_panel):
		fog_panel.visible = not hidden


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and (key_event.keycode == KEY_H or key_event.physical_keycode == KEY_H):
			set_ui_controls_hidden(not ui_controls_hidden)
			get_viewport().set_input_as_handled()


func set_sun_angles(azimuth_deg: float, elevation_deg: float) -> void:
	super.set_sun_angles(azimuth_deg, elevation_deg)
	# Elevation arrives before the shared rig floors it at 8°, so this raw
	# value still carries the horizon: the fade below the floor is what hands
	# the key light from the sinking sun to the rising moon inside the dusk.
	var ramp := clampf(elevation_deg / CELESTIAL_RAMP_DEGREES, 0.0, 1.0)
	_shadow_ramp = ramp
	_celestial_phase = elevation_deg / SUN_MAX_ELEVATION if celestial_body == "sun" else -elevation_deg / MOON_MAX_ELEVATION
	var twilight := exp(-pow(_celestial_phase / 0.28, 2.0))
	var moon_low := clampf(1.0 - (sun_elevation_deg - 8.0) / 40.0, 0.0, 1.0)
	var low_warm := clampf(1.0 - (sun_elevation_deg - 10.0) / 45.0, 0.0, 1.0)
	if key_light != null:
		if celestial_body == "moon":
			key_light.light_color = Color("#dbe7ff").lerp(Color("#a9c2f2"), moon_low)
			key_light.light_energy = lerpf(0.68, 0.50, moon_low) * ramp
		else:
			key_light.light_color = Color("#fff0d2").lerp(Color("#ffc07a"), low_warm * 0.78)
			key_light.light_energy = lerpf(1.52, 1.36, low_warm) * ramp
		key_light.shadow_opacity = (shadow_strength_percent / 100.0) * ramp
	if _sea_rim_light != null:
		# The cool counter-light follows the sun's warmth, then lifts at night
		# so the shaded flank of the facade never sinks into the ink.
		_sea_rim_light.light_energy = lerpf(0.32, 0.46, low_warm) + _night_amount() * 0.14
	_apply_sky_palette()
	var surface := _water_surface()
	if surface != null and surface.shader == DIORAMA_SEA_SHADER:
		var tint: Vector4
		var shadow_tint: Color
		if celestial_body == "moon":
			# Cold blue-green moonlight with deep indigo cast shadows.
			tint = Vector4(0.93, 1.0, 1.1, 1.0).lerp(Vector4(0.86, 0.95, 1.09, 1.0), moon_low)
			shadow_tint = Color(0.30, 0.42, 0.66)
		else:
			var warm_tint := Vector4(1.045, 1.035, 0.975, 1.0).lerp(Vector4(1.095, 1.035, 0.91, 1.0), clampf(1.0 - (sun_elevation_deg - 18.0) / 52.0, 0.0, 1.0))
			tint = warm_tint
			shadow_tint = Color(0.42, 0.58, 0.82).lerp(Color(0.52, 0.47, 0.64), twilight)
		surface.set_shader_parameter("sunlit_tint", tint)
		surface.set_shader_parameter("shadow_tint", shadow_tint)
		surface.set_shader_parameter("cast_shadow_strength", clampf(key_light.shadow_opacity, 0.0, 1.0) * CAST_SHADOW_PEAK)


func set_sun_shadow_strength(percent: float) -> void:
	shadow_strength_percent = clampf(percent, 0.0, 100.0)
	super.set_sun_shadow_strength(percent)
	# The horizon fade rides on top of the chosen strength, so dusk and night
	# dissolve the projected silhouettes instead of snapping them off.
	var opacity := (shadow_strength_percent / 100.0) * _shadow_ramp
	if key_light != null:
		key_light.shadow_opacity = opacity
	var surface := _water_surface()
	if surface != null:
		surface.set_shader_parameter("cast_shadow_strength", opacity * CAST_SHADOW_PEAK)


func set_sun_time(value: float) -> void:
	time_of_day = fposmod(value, 24.0)
	_apply_time()


## Drive the whole exterior from one clock: the sun by day, the moon by night.
func _apply_time() -> void:
	var t := fposmod(time_of_day, 24.0)
	var phase := _solar_phase(t)
	var sun_azimuth := fposmod(SUN_AZIMUTH_AT_SUNRISE + (t - 6.0) * 15.0, 360.0)
	if phase >= 0.0:
		celestial_body = "sun"
		set_sun_angles(sun_azimuth, phase * SUN_MAX_ELEVATION)
	else:
		celestial_body = "moon"
		set_sun_angles(fposmod(sun_azimuth + 180.0, 360.0), -phase * MOON_MAX_ELEVATION)
	_sync_time_controls()


func _solar_phase(t: float) -> float:
	if t >= 6.0 and t <= 18.0:
		return sin(deg_to_rad((t - 6.0) * 15.0))
	return -sin(deg_to_rad((t - 18.0) * 15.0))


func _night_amount() -> float:
	return clampf(-_celestial_phase, 0.0, 1.0)


func _on_sun_time_changed(value: float) -> void:
	set_sun_time(value)


func _on_sun_auto_toggled(pressed: bool) -> void:
	celestial_auto = pressed
	sun_auto_rotate = false  # the clock owns the motion, not the raw azimuth


func set_sun_auto(enabled: bool) -> void:
	celestial_auto = enabled
	sun_auto_rotate = false
	if sun_auto_button != null and is_instance_valid(sun_auto_button):
		sun_auto_button.set_pressed_no_signal(enabled)


func _on_sun_reset_pressed() -> void:
	set_sun_auto(false)
	set_sun_time(DEFAULT_TIME)
	set_sun_shadow_strength(100.0)


func _sync_time_controls() -> void:
	var t := fposmod(time_of_day, 24.0)
	if sun_time_slider != null and is_instance_valid(sun_time_slider):
		sun_time_slider.set_value_no_signal(t)
	if sun_time_value != null and is_instance_valid(sun_time_value):
		var hours := int(t)
		var minutes := int(round((t - float(hours)) * 60.0))
		if minutes >= 60:
			hours = (hours + 1) % 24
			minutes = 0
		sun_time_value.text = "%02d:%02d" % [hours, minutes]
	if sun_daynight_value != null and is_instance_valid(sun_daynight_value):
		var phase := _solar_phase(t)
		sun_daynight_value.text = "白昼" if phase > 0.15 else ("夜晚" if phase < -0.15 else "晨昏")


## Sky and practicals follow the clock: ink-blue day, rose-tinted dusk, deep
## night where the lagoon bounce and fill lights carry the geometry.
func _apply_sky_palette() -> void:
	var phase := _celestial_phase
	var day := smoothstep(-0.2, 0.35, phase)
	var night := 1.0 - day
	var twilight := exp(-pow(phase / 0.28, 2.0))
	var world := get_node_or_null("ExteriorEnvironment") as WorldEnvironment
	if world != null and world.environment != null:
		var environment := world.environment
		var sky_base := Color("#04070f").lerp(Color("#07131e"), day)
		environment.background_color = sky_base.lerp(Color("#2a1a26"), twilight * 0.55)
		var ambient := Color("#6f86b8").lerp(Color("#93b4c8"), day)
		environment.ambient_light_color = ambient.lerp(Color("#b89aa8"), twilight * 0.40)
		environment.ambient_light_energy = lerpf(0.60, 0.78, day) + twilight * 0.06
	var fill := get_node_or_null("CoolSkyFill") as DirectionalLight3D
	if fill != null:
		fill.light_energy = lerpf(0.46, 0.34, night)
	var cyan_fill := get_node_or_null("WaterBounce") as OmniLight3D
	if cyan_fill != null:
		cyan_fill.light_energy = 0.42 + night * 0.20
	if _tide_fill != null:
		_tide_fill.light_energy = 0.20 + night * 0.12


func _process(delta: float) -> void:
	super._process(delta)
	if celestial_auto:
		set_sun_time(time_of_day + delta * CELESTIAL_AUTO_SPEED)
	# The shared base re-arms the rose window every frame; keep its night lift.
	if rose_light != null:
		rose_light.light_energy = lerpf(0.50, 1.15, _night_amount()) + sin(time * 1.1) * 0.035
	_update_celestial_discs()


## The sun card becomes a day/moon clock: a 24-hour slider with its readout, a
## 昼夜 phase row and the shadow-strength fader on the shared card chrome.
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
	sun_toggle_button = _make_fx_button(sun_panel, "SunToggleButton", "日月 ▾", 5.0, 4.0, 92.0, accent, true)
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
	sun_time_slider = _make_fx_slider(sun_panel_body, "SunTimeSlider", 28.0, 0.0, 24.0, time_of_day, track, fill)
	sun_time_slider.step = 0.25
	sun_time_slider.value_changed.connect(_on_sun_time_changed)
	sun_time_value = _make_fx_row(sun_panel_body, "时间", 28.0, accent)
	sun_daynight_value = _make_fx_row(sun_panel_body, "昼夜", 49.0, Color("#9fd4e8"))
	sun_strength_slider = _make_fx_slider(sun_panel_body, "SunShadowStrengthSlider", 70.0, 0.0, 100.0, shadow_strength_percent, track, fill)
	sun_strength_slider.value_changed.connect(_on_sun_strength_changed)
	sun_strength_value = _make_fx_row(sun_panel_body, "影子", 70.0, accent)
	_sync_sun_controls()
	_sync_time_controls()
	set_sun_shadow_strength(100.0)


func _build_celestial_discs() -> void:
	sun_disc = _make_celestial_disc("SunDisc", SUN_DISC_SIZE, Color("#fff3c4"), Color("#ffd98a"), 0.34, 0.52)
	moon_disc = _make_celestial_disc("MoonDisc", MOON_DISC_SIZE, Color("#eef2ff"), Color("#c3d2f4"), 0.36, 0.52)
	add_child(sun_disc)
	add_child(moon_disc)


func _make_celestial_disc(disc_name: String, disc_size: float, core: Color, halo: Color, core_radius: float, glow_radius: float) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(disc_size, disc_size)
	var material := ShaderMaterial.new()
	material.shader = CELESTIAL_DISC_SHADER
	# The height-fog pass is a camera-space full-screen quad at transparent
	# priority 8; the ocean sits at 10. A disc at default priority 0 is drawn
	# before both and gets painted over completely, so slot the celestial bodies
	# between the fog and the water: still depth-tested against the facade, but
	# painted on top of the atmosphere and dipped beneath the water surface.
	material.render_priority = 9
	material.set_shader_parameter("core_color", Color(core.r, core.g, core.b, 1.0))
	material.set_shader_parameter("halo_color", Color(halo.r, halo.g, halo.b, 1.0))
	material.set_shader_parameter("core_radius", core_radius)
	material.set_shader_parameter("glow_radius", glow_radius)
	var disc := MeshInstance3D.new()
	disc.name = disc_name
	disc.mesh = quad
	disc.material_override = material
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.extra_cull_margin = 2.0
	return disc


## The sun and moon ride one camera-facing screen arc behind the facade: rise
## on the right at 06:00, crest above the diorama at noon/midnight, set on the
## left at 18:00 — the moon travels the same arc twelve hours out of phase.
func _update_celestial_discs() -> void:
	if camera == null or sun_disc == null or moon_disc == null:
		return
	var basis := camera.global_transform.basis
	var forward := -basis.z.normalized()
	var right := basis.x.normalized()
	var up := basis.y.normalized()
	var target := camera.get("orbit_target") as Vector3
	var depth := DISC_TARGET_DEPTH
	var t := fposmod(time_of_day, 24.0)
	var phase := _solar_phase(t)
	_place_celestial_disc(sun_disc, target, forward, right, up, depth, deg_to_rad((t - 6.0) * 15.0), smoothstep(0.0, 0.06, phase))
	_place_celestial_disc(moon_disc, target, forward, right, up, depth, deg_to_rad((t - 18.0) * 15.0), smoothstep(0.0, 0.06, -phase))


func _place_celestial_disc(disc: MeshInstance3D, target: Vector3, forward: Vector3, right: Vector3, up: Vector3, depth: float, phi: float, alpha: float) -> void:
	disc.visible = alpha > 0.015
	if not disc.visible:
		return
	var lateral := right * (DISC_ARC_CENTER.x + DISC_ARC_RADIUS * cos(phi)) + up * (DISC_ARC_CENTER.y + DISC_ARC_RADIUS * sin(phi))
	# A billboard render mode is rejected by this renderer, so face the quad at
	# the camera by hand — the disc stays screen-aligned as the orbit moves.
	var xform := disc.global_transform
	xform.basis = camera.global_transform.basis
	xform.origin = target + forward * depth + lateral
	disc.global_transform = xform
	var material := disc.material_override as ShaderMaterial
	if material != null:
		material.set_shader_parameter("fade", alpha)
