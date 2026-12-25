extends PanelContainer

## Live water palette card shared by every scene with interactive water.
## The compact layout is unchanged for islets/chapels; the foldable variant adds
## a panel header plus transparency and turbidity sliders for the exterior
## diorama's unified left-hand control column.

signal transparency_changed(percent: float)
signal turbidity_changed(percent: float)

const ENHANCED_WIDTH := 204.0

var _water
var _shallow_picker: ColorPickerButton
var _deep_picker: ColorPickerButton
var _enhanced_mode := false
var _initial_transparency := 100.0
var _initial_turbidity := 0.0
var _accent := Color("#62b0c4")
var _content: VBoxContainer
var _grid: GridContainer

# Foldable-card handles (populated when enable_panel_mode() is requested).
var panel_body: VBoxContainer
var toggle_button: Button
var transparency_slider: HSlider
var transparency_value: Label
var turbidity_slider: HSlider
var turbidity_value: Label
var collapsed := false


func configure(water) -> void:
	_water = water


## Opt into the diorama card: a clickable header that folds the swatches and
## the clarity/turbidity rows. Call this before add_child().
func enable_panel_mode(initial_percent: float, accent: Color, initial_turbidity_percent: float = 0.0) -> void:
	_enhanced_mode = true
	_initial_transparency = clampf(initial_percent, 0.0, 100.0)
	_initial_turbidity = clampf(initial_turbidity_percent, 0.0, 100.0)
	_accent = accent


func _ready() -> void:
	name = "WaterColorControls"
	if not _enhanced_mode:
		set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		offset_left = -150.0
		offset_top = -96.0
		offset_right = -12.0
		offset_bottom = -32.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.055, 0.095, 0.90 if not _enhanced_mode else 0.92)
	style.border_color = Color("#668b9f") if not _enhanced_mode else Color("#344355")
	style.set_border_width_all(1)
	style.set_corner_radius_all(0 if not _enhanced_mode else 2)
	style.set_content_margin_all(6)
	add_theme_stylebox_override("panel", style)
	_content = VBoxContainer.new()
	_content.name = "WaterColorContent"
	_content.add_theme_constant_override("separation", 3)
	add_child(_content)
	if _enhanced_mode:
		_build_foldable_card()
	else:
		_build_compact_card()


func _build_compact_card() -> void:
	var title := Label.new()
	title.name = "WaterColorTitle"
	title.text = "水色 · 点击色块调节"
	title.add_theme_font_size_override("font_size", 9)
	title.add_theme_color_override("font_color", Color("#d9f3ef"))
	_content.add_child(title)
	_build_swatches(_content)


func _build_foldable_card() -> void:
	toggle_button = Button.new()
	toggle_button.name = "WaterPanelToggleButton"
	toggle_button.text = "水色 ▾"
	toggle_button.toggle_mode = true
	toggle_button.button_pressed = true
	toggle_button.focus_mode = Control.FOCUS_NONE
	toggle_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toggle_button.mouse_filter = Control.MOUSE_FILTER_STOP
	toggle_button.custom_minimum_size = Vector2(0.0, 20.0)
	toggle_button.tooltip_text = "折叠 / 展开水色、透明度与浑浊度控件"
	toggle_button.add_theme_stylebox_override("normal", _button_style(Color(0.07, 0.13, 0.18, 0.96), Color("#3c5968")))
	toggle_button.add_theme_stylebox_override("hover", _button_style(Color(0.10, 0.20, 0.26, 0.98), Color("#6ea4b3")))
	var pressed_bg := Color(_accent.r * 0.24 + 0.02, _accent.g * 0.24 + 0.015, _accent.b * 0.24 + 0.015, 0.98)
	toggle_button.add_theme_stylebox_override("pressed", _button_style(pressed_bg, _accent))
	toggle_button.add_theme_stylebox_override("hover_pressed", _button_style(pressed_bg.lightened(0.08), _accent))
	toggle_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	toggle_button.add_theme_font_size_override("font_size", 10)
	toggle_button.add_theme_color_override("font_color", Color("#d8e6ec"))
	toggle_button.add_theme_color_override("font_hover_color", Color("#ffffff"))
	toggle_button.add_theme_color_override("font_pressed_color", _accent)
	toggle_button.add_theme_color_override("font_hover_pressed_color", _accent)
	_content.add_child(toggle_button)
	toggle_button.toggled.connect(_on_toggle_toggled)

	panel_body = VBoxContainer.new()
	panel_body.name = "WaterPanelBody"
	panel_body.add_theme_constant_override("separation", 3)
	panel_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(panel_body)
	_grid = _build_swatches(panel_body)

	var transparency_row := _add_slider_row(
		"透明度", "WaterTransparencyCaption", "WaterTransparencyRow", "WaterTransparencySlider", "WaterTransparencyValue",
		_initial_transparency, "海水透明度：0% 浓色遮罩，100% 清澈见底"
	)
	transparency_slider = transparency_row["slider"] as HSlider
	transparency_value = transparency_row["value"] as Label
	transparency_slider.value_changed.connect(_on_transparency_value_changed)
	var turbidity_row := _add_slider_row(
		"浑浊度", "WaterTurbidityCaption", "WaterTurbidityRow", "WaterTurbiditySlider", "WaterTurbidityValue",
		_initial_turbidity, "海水浑浊度：0% 清澈，100% 乳浊悬浮泥沙"
	)
	turbidity_slider = turbidity_row["slider"] as HSlider
	turbidity_value = turbidity_row["value"] as Label
	turbidity_slider.value_changed.connect(_on_turbidity_value_changed)


func _add_slider_row(
	caption_text: String,
	caption_name: String,
	row_name: String,
	slider_name: String,
	value_name: String,
	initial_value: float,
	tooltip: String
) -> Dictionary:
	var caption := Label.new()
	caption.name = caption_name
	caption.text = caption_text
	caption.add_theme_font_size_override("font_size", 9)
	caption.add_theme_color_override("font_color", Color("#b8d8dc"))
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.add_child(caption)

	var row := HBoxContainer.new()
	row.name = row_name
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.add_child(row)

	var slider := HSlider.new()
	slider.name = slider_name
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = clampf(initial_value, 0.0, 100.0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(0.0, 16.0)
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	slider.focus_mode = Control.FOCUS_NONE
	slider.tooltip_text = tooltip
	slider.add_theme_stylebox_override("slider", _track_style())
	slider.add_theme_stylebox_override("grabber_area", _fill_style())
	slider.add_theme_stylebox_override("grabber_area_highlight", _fill_style())
	row.add_child(slider)

	var value_label := Label.new()
	value_label.name = value_name
	value_label.custom_minimum_size = Vector2(34.0, 0.0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value_label.add_theme_font_size_override("font_size", 9)
	value_label.add_theme_color_override("font_color", _accent)
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value_label.text = "%d%%" % roundi(clampf(initial_value, 0.0, 100.0))
	row.add_child(value_label)
	return {"slider": slider, "value": value_label}


func _build_swatches(parent: Control) -> GridContainer:
	var grid := GridContainer.new()
	grid.name = "WaterSwatchGrid"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 7)
	grid.add_theme_constant_override("v_separation", 2)
	parent.add_child(grid)
	_shallow_picker = _add_color_row(grid, "浅水", "ShallowColorPicker", _water.shallow_color)
	_deep_picker = _add_color_row(grid, "深水", "DeepColorPicker", _water.deep_color)
	_shallow_picker.color_changed.connect(_on_shallow_changed)
	_deep_picker.color_changed.connect(_on_deep_changed)
	return grid


func _add_color_row(grid: GridContainer, label_text: String, picker_name: String, initial: Color) -> ColorPickerButton:
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 8 if not _enhanced_mode else 9)
	label.add_theme_color_override("font_color", Color("#a9c5cf") if not _enhanced_mode else Color("#b8d8dc"))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_child(label)
	var picker := ColorPickerButton.new()
	picker.name = picker_name
	picker.text = "调色"
	picker.color = initial
	picker.edit_alpha = false
	picker.custom_minimum_size = Vector2(82, 17)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.focus_mode = Control.FOCUS_NONE
	picker.add_theme_font_size_override("font_size", 8 if not _enhanced_mode else 9)
	picker.tooltip_text = "实时调节%s颜色" % label_text
	grid.add_child(picker)
	return picker


func _button_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.content_margin_left = 2.0
	style.content_margin_right = 2.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style


func _track_style() -> StyleBoxFlat:
	var track := _button_style(Color(0.08, 0.12, 0.16, 0.96), Color(0.16, 0.23, 0.29, 0.9))
	track.set_border_width_all(0)
	track.set_content_margin_all(1.0)
	return track


func _fill_style() -> StyleBoxFlat:
	var fill := _button_style(Color("#62b0c4"), Color("#a8dce6"))
	fill.set_border_width_all(0)
	fill.set_content_margin_all(1.0)
	return fill


func _on_toggle_toggled(pressed: bool) -> void:
	collapsed = not pressed
	if panel_body != null and is_instance_valid(panel_body):
		panel_body.visible = pressed
	if toggle_button != null and is_instance_valid(toggle_button):
		toggle_button.text = "水色 ▾" if pressed else "水色 ▸"
	refresh_layout()
	call_deferred("refresh_layout")


func set_collapsed(value: bool) -> void:
	collapsed = value
	if panel_body != null and is_instance_valid(panel_body):
		panel_body.visible = not value
	if toggle_button != null and is_instance_valid(toggle_button):
		toggle_button.set_pressed_no_signal(not value)
		toggle_button.text = "水色 ▸" if value else "水色 ▾"
	refresh_layout()
	call_deferred("refresh_layout")


## Keep a docked edge anchored while the foldable card shrinks to its header.
## The diorama docks it to the left column (anchor_left = 0); the right-dock
## branch remains available for callers that mirror the card to the far right.
func refresh_layout() -> void:
	if not _enhanced_mode or not is_inside_tree():
		return
	var content_size := get_combined_minimum_size()
	var height := maxf(content_size.y, 28.0)
	if anchor_left > 0.5:
		var right_edge := offset_right
		var top_edge := offset_top
		offset_left = right_edge - ENHANCED_WIDTH
		offset_right = right_edge
		offset_top = top_edge
		offset_bottom = top_edge + height
	else:
		size = Vector2(ENHANCED_WIDTH, height)


func set_transparency(percent: float) -> void:
	var clamped := clampf(percent, 0.0, 100.0)
	if transparency_slider != null and is_instance_valid(transparency_slider):
		transparency_slider.set_value_no_signal(clamped)
	if transparency_value != null and is_instance_valid(transparency_value):
		transparency_value.text = "%d%%" % roundi(clamped)


func get_transparency() -> float:
	if transparency_slider != null and is_instance_valid(transparency_slider):
		return transparency_slider.value
	return _initial_transparency


func set_turbidity(percent: float) -> void:
	var clamped := clampf(percent, 0.0, 100.0)
	if turbidity_slider != null and is_instance_valid(turbidity_slider):
		turbidity_slider.set_value_no_signal(clamped)
	if turbidity_value != null and is_instance_valid(turbidity_value):
		turbidity_value.text = "%d%%" % roundi(clamped)


func get_turbidity() -> float:
	if turbidity_slider != null and is_instance_valid(turbidity_slider):
		return turbidity_slider.value
	return _initial_turbidity


func _on_transparency_value_changed(value: float) -> void:
	if transparency_value != null and is_instance_valid(transparency_value):
		transparency_value.text = "%d%%" % roundi(value)
	transparency_changed.emit(value)


func _on_turbidity_value_changed(value: float) -> void:
	if turbidity_value != null and is_instance_valid(turbidity_value):
		turbidity_value.text = "%d%%" % roundi(value)
	turbidity_changed.emit(value)


func _on_shallow_changed(color: Color) -> void:
	if _water:
		_water.set_water_colors(color, _water.deep_color)


func _on_deep_changed(color: Color) -> void:
	if _water:
		_water.set_water_colors(_water.shallow_color, color)
