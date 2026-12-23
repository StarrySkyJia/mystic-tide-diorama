extends CanvasLayer

## Shared mouse-driven navigation for the five independent dioramas.
## The autoload owns the actual transition so portal and button travel use
## exactly the same pixel dissolve, arrival poses and re-entry protection.

@export var current_scene_id := "island"

const DESTINATIONS := [
	{"id": "island", "label": "秘境之海", "button": "IslandButton"},
	{"id": "church", "label": "晨雾圣堂", "button": "ChurchButton"},
	{"id": "exterior", "label": "遗迹外墙", "button": "ExteriorButton"},
	{"id": "temple", "label": "海底神庙", "button": "TempleButton"},
	{"id": "atoll", "label": "晴夏环礁", "button": "AtollButton"},
]

var _buttons: Dictionary = {}
var _travel: Node


func _ready() -> void:
	name = "SceneSwitcher"
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	var compact := DESTINATIONS.size() >= 4
	var button_width := 50.0 if compact else 68.0
	var bar_width := float(DESTINATIONS.size()) * button_width + float(DESTINATIONS.size() - 1) * 2.0
	var bar := HBoxContainer.new()
	bar.name = "SceneSwitchBar"
	var viewport_width := get_viewport().get_visible_rect().size.x
	bar.position = Vector2(viewport_width - 12.0 - bar_width, 16)
	bar.size = Vector2(bar_width, 26)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_constant_override("separation", 2)
	add_child(bar)
	for destination in DESTINATIONS:
		var destination_id: String = destination["id"]
		var button := Button.new()
		button.name = destination["button"]
		button.text = destination["label"]
		button.custom_minimum_size = Vector2(button_width, 26)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_font_size_override("font_size", 9 if compact else 10)
		_style_button(button)
		button.pressed.connect(_on_scene_button_pressed.bind(destination_id))
		bar.add_child(button)
		_buttons[destination_id] = button
	_travel = get_node_or_null("/root/SceneTravel")
	if _travel:
		if not _travel.travel_started.is_connected(_on_travel_changed):
			_travel.travel_started.connect(_on_travel_changed)
		if not _travel.travel_finished.is_connected(_on_travel_changed):
			_travel.travel_finished.connect(_on_travel_changed)
	_refresh()


func _on_scene_button_pressed(destination_id: String) -> void:
	if destination_id == current_scene_id or not _buttons.has(destination_id):
		return
	if _travel and _travel.has_method("request_travel"):
		_travel.request_travel(destination_id)


func _on_travel_changed(_destination_id: String) -> void:
	_refresh()


func _refresh() -> void:
	var busy := _travel != null and bool(_travel.get("is_traveling"))
	for destination_id in _buttons:
		var button := _buttons[destination_id] as Button
		var selected: bool = destination_id == current_scene_id
		button.disabled = busy or selected
		button.tooltip_text = "当前场景" if selected else "切换到" + str(_label_for(destination_id))
		_style_button(button, selected, busy)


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
	style.set_content_margin_all(3)
	return style
