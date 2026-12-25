extends CanvasLayer

## Shared mouse-driven navigation and display mode for the seven dioramas.
## The autoload owns the actual transition so portal and button travel use
## exactly the same pixel dissolve, arrival poses and re-entry protection.
## PixelMode owns the viewport setting, so the display choice survives travel.

@export var current_scene_id := "island"

const DESTINATIONS := [
	{"id": "island", "label": "秘境之海", "button": "IslandButton"},
	{"id": "church", "label": "晨雾圣堂", "button": "ChurchButton"},
	{"id": "exterior", "label": "遗迹外墙", "button": "ExteriorButton"},
	{"id": "temple", "label": "海底神庙", "button": "TempleButton"},
	{"id": "atoll", "label": "晴夏环礁", "button": "AtollButton"},
	{"id": "village", "label": "圣诞村落", "button": "VillageButton"},
	{"id": "yule", "label": "雪夜小栈", "button": "YuleButton"},
]
const PIXEL_BUTTON_WIDTH := 48.0
const TAB_TOGGLE_WIDTH := 23.0
const BAR_HEIGHT := 23.0
const BAR_TOP := 14.0

var _buttons: Dictionary = {}
var _travel: Node
var _pixel_mode: Node
var _pixel_button: Button
var _bar: HBoxContainer
var _tab_toggle_button: Button
var _bar_full_width := 0.0
var _tabs_expanded := true
var _ui_hidden := false


func _ready() -> void:
	name = "SceneSwitcher"
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	var compact := DESTINATIONS.size() >= 4
	var button_width := 44.0 if compact else 60.0
	var bar_width := float(DESTINATIONS.size()) * button_width + float(DESTINATIONS.size() + 1) * 2.0 + PIXEL_BUTTON_WIDTH + TAB_TOGGLE_WIDTH
	_bar_full_width = bar_width
	var bar := HBoxContainer.new()
	bar.name = "SceneSwitchBar"
	var viewport_width := get_viewport().get_visible_rect().size.x
	bar.position = Vector2(viewport_width - 12.0 - bar_width, BAR_TOP)
	bar.size = Vector2(bar_width, BAR_HEIGHT)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_constant_override("separation", 2)
	add_child(bar)
	_bar = bar
	for destination in DESTINATIONS:
		var destination_id: String = destination["id"]
		var button := Button.new()
		button.name = destination["button"]
		button.text = destination["label"]
		button.custom_minimum_size = Vector2(button_width, BAR_HEIGHT)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_font_size_override("font_size", 8 if compact else 9)
		_style_button(button)
		button.pressed.connect(_on_scene_button_pressed.bind(destination_id))
		bar.add_child(button)
		_buttons[destination_id] = button
	_pixel_button = Button.new()
	_pixel_button.name = "PixelModeButton"
	_pixel_button.custom_minimum_size = Vector2(PIXEL_BUTTON_WIDTH, BAR_HEIGHT)
	_pixel_button.toggle_mode = true
	_pixel_button.focus_mode = Control.FOCUS_NONE
	_pixel_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_pixel_button.add_theme_font_size_override("font_size", 8)
	_pixel_button.pressed.connect(_on_pixel_button_pressed)
	bar.add_child(_pixel_button)
	_tab_toggle_button = Button.new()
	_tab_toggle_button.name = "ToggleSceneTabsButton"
	_tab_toggle_button.custom_minimum_size = Vector2(TAB_TOGGLE_WIDTH, BAR_HEIGHT)
	_tab_toggle_button.focus_mode = Control.FOCUS_NONE
	_tab_toggle_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_tab_toggle_button.add_theme_font_size_override("font_size", 11)
	_tab_toggle_button.pressed.connect(toggle_tabs)
	_style_button(_tab_toggle_button)
	bar.add_child(_tab_toggle_button)
	_pixel_mode = get_node_or_null("/root/PixelMode")
	if _pixel_mode:
		if not _pixel_mode.pixel_mode_changed.is_connected(_on_pixel_mode_changed):
			_pixel_mode.pixel_mode_changed.connect(_on_pixel_mode_changed)
	_travel = get_node_or_null("/root/SceneTravel")
	if _travel:
		if not _travel.travel_started.is_connected(_on_travel_changed):
			_travel.travel_started.connect(_on_travel_changed)
		if not _travel.travel_finished.is_connected(_on_travel_changed):
			_travel.travel_finished.connect(_on_travel_changed)
	_refresh()
	set_tabs_expanded(true)
	get_viewport().size_changed.connect(_layout_bar)


func _layout_bar() -> void:
	if not is_instance_valid(_bar):
		return
	var viewport_width := get_viewport().get_visible_rect().size.x
	var width := _bar_full_width if _tabs_expanded else TAB_TOGGLE_WIDTH
	_bar.position = Vector2(viewport_width - 12.0 - width, BAR_TOP)
	_bar.size = Vector2(width, BAR_HEIGHT)


func set_tabs_expanded(expanded: bool) -> void:
	_tabs_expanded = expanded
	if is_instance_valid(_bar):
		for child in _bar.get_children():
			if child != _tab_toggle_button:
				(child as Control).visible = expanded
	if is_instance_valid(_tab_toggle_button):
		_tab_toggle_button.text = "‹" if expanded else "☰"
		_tab_toggle_button.tooltip_text = "收起场景 Tab（Tab）" if expanded else "展开场景 Tab（Tab）"
	_layout_bar()


func toggle_tabs() -> bool:
	set_tabs_expanded(not _tabs_expanded)
	return _tabs_expanded


func set_ui_hidden(hidden: bool) -> void:
	_ui_hidden = hidden
	if is_instance_valid(_bar):
		_bar.visible = not hidden


func _on_scene_button_pressed(destination_id: String) -> void:
	if destination_id == current_scene_id or not _buttons.has(destination_id):
		return
	if _travel and _travel.has_method("request_travel"):
		_travel.request_travel(destination_id)


func _on_travel_changed(_destination_id: String) -> void:
	_refresh()


func _on_pixel_button_pressed() -> void:
	if _pixel_mode == null:
		return
	var busy := _travel != null and bool(_travel.get("is_traveling"))
	if not busy:
		_pixel_mode.toggle_pixel()
	_refresh()


func _on_pixel_mode_changed(_enabled: bool) -> void:
	_refresh()


func _refresh() -> void:
	var busy := _travel != null and bool(_travel.get("is_traveling"))
	for destination_id in _buttons:
		var button := _buttons[destination_id] as Button
		var selected: bool = destination_id == current_scene_id
		button.disabled = busy or selected
		button.tooltip_text = "当前场景" if selected else "切换到" + str(_label_for(destination_id))
		_style_button(button, selected, busy)
	_refresh_pixel_button(busy)


func _refresh_pixel_button(busy: bool = false) -> void:
	if _pixel_button == null:
		return
	var enabled := _pixel_mode != null and bool(_pixel_mode.get("pixel_enabled"))
	_pixel_button.disabled = busy or _pixel_mode == null
	_pixel_button.button_pressed = enabled
	_pixel_button.text = "像素 开" if enabled else "像素 关"
	_pixel_button.tooltip_text = "切换到原生分辨率（P）" if enabled else "切换到 640×360 像素渲染（P）"
	_style_button(_pixel_button, enabled, busy)


func _label_for(destination_id: String) -> String:
	for destination in DESTINATIONS:
		if destination["id"] == destination_id:
			return destination["label"]
	return destination_id


func _style_button(button: Button, selected: bool = false, busy: bool = false) -> void:
	var normal := _style(Color("#111d2c"), Color("#3b4b60"))
	var hover := _style(Color("#26344a"), Color("#c6a7c8"))
	var pressed := _style(Color("#493b5c"), Color("#edc4d9"))
	var disabled := _style(Color("#5b456c") if selected else Color("#111923"), Color("#e2b5d2") if selected else Color("#293544"))
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_color_override("font_color", Color("#b7c5d2"))
	button.add_theme_color_override("font_hover_color", Color("#fff0d2"))
	button.add_theme_color_override("font_pressed_color", Color("#fff0d2"))
	button.add_theme_color_override("font_disabled_color", Color("#fff0d2") if selected else Color("#657588"))
	button.modulate = Color(1.0, 1.0, 1.0, 0.78) if busy and not selected else Color.WHITE


func _style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.set_content_margin_all(2)
	return style
