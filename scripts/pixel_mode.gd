extends Node

## Process-wide display mode shared by every diorama.
## Pixel mode renders the 3D world at 640 × 360 and upscales with nearest
## sampling. Smooth mode keeps the same 640 × 360 UI layout, but renders 3D
## at the native window size with 2× MSAA and linear CanvasItem filtering.
signal pixel_mode_changed(enabled: bool)

var pixel_enabled := true
var _window: Window
var _applying := false


func _ready() -> void:
	name = "PixelMode"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_window = get_tree().root
	if not _window.size_changed.is_connected(_apply_mode):
		_window.size_changed.connect(_apply_mode)
	_apply_mode()


func set_pixel_enabled(enabled: bool) -> void:
	if pixel_enabled == enabled:
		_apply_mode()
		return
	pixel_enabled = enabled
	_apply_mode()
	pixel_mode_changed.emit(enabled)


func toggle_pixel() -> void:
	set_pixel_enabled(not pixel_enabled)


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.physical_keycode != KEY_P:
		return
	var travel := get_node_or_null("/root/SceneTravel")
	if travel != null and bool(travel.get("is_traveling")):
		return
	toggle_pixel()
	get_viewport().set_input_as_handled()


func _apply_mode() -> void:
	if _window == null or not is_instance_valid(_window) or _applying:
		return
	_applying = true
	_window.scaling_3d_scale = 1.0
	if pixel_enabled:
		_window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		_window.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
		_window.msaa_3d = Viewport.MSAA_DISABLED
	else:
		_window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		_window.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
		_window.msaa_3d = Viewport.MSAA_2X
	_applying = false
