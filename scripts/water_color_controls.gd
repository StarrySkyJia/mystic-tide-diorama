extends PanelContainer

## Compact live color controls shared by every scene with interactive water.

var _water
var _shallow_picker: ColorPickerButton
var _deep_picker: ColorPickerButton


func configure(water) -> void:
	_water = water


func _ready() -> void:
	name = "WaterColorControls"
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -150.0
	offset_top = -96.0
	offset_right = -12.0
	offset_bottom = -32.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.055, 0.095, 0.90)
	style.border_color = Color("#668b9f")
	style.set_border_width_all(1)
	style.set_content_margin_all(6)
	add_theme_stylebox_override("panel", style)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 3)
	add_child(content)
	var title := Label.new()
	title.text = "水色 · 点击色块调节"
	title.add_theme_font_size_override("font_size", 9)
	title.add_theme_color_override("font_color", Color("#d9f3ef"))
	content.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 7)
	grid.add_theme_constant_override("v_separation", 2)
	content.add_child(grid)
	_shallow_picker = _add_color_row(grid, "浅水", "ShallowColorPicker", _water.shallow_color)
	_deep_picker = _add_color_row(grid, "深水", "DeepColorPicker", _water.deep_color)
	_shallow_picker.color_changed.connect(_on_shallow_changed)
	_deep_picker.color_changed.connect(_on_deep_changed)


func _add_color_row(grid: GridContainer, label_text: String, picker_name: String, initial: Color) -> ColorPickerButton:
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 8)
	label.add_theme_color_override("font_color", Color("#a9c5cf"))
	grid.add_child(label)
	var picker := ColorPickerButton.new()
	picker.name = picker_name
	picker.text = "调色"
	picker.color = initial
	picker.edit_alpha = false
	picker.custom_minimum_size = Vector2(82, 17)
	picker.add_theme_font_size_override("font_size", 8)
	picker.tooltip_text = "实时调节%s颜色" % label_text
	grid.add_child(picker)
	return picker


func _on_shallow_changed(color: Color) -> void:
	if _water:
		_water.set_water_colors(color, _water.deep_color)


func _on_deep_changed(color: Color) -> void:
	if _water:
		_water.set_water_colors(_water.shallow_color, color)
