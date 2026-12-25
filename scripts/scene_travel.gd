extends CanvasLayer

## Global scene ferry for the pixel dioramas.
## request_travel("island" / "church" / "exterior" / "temple" / "atoll" / "village" / "yule") plays a dissolve,
## swaps the scene at the midpoint and hands the destination an arrival pose.
## It never moves the boat by itself: each diorama consumes its arrival pose
## when it builds its own CharacterBody3D.

signal travel_started(destination_id: String)
signal travel_finished(destination_id: String)

const SCENES := {
	"island": "res://scenes/main.tscn",
	"church": "res://scenes/church.tscn",
	"exterior": "res://scenes/church_exterior.tscn",
	"temple": "res://scenes/undersea_temple.tscn",
	"atoll": "res://scenes/atoll.tscn",
	"village": "res://scenes/christmas_village.tscn",
	"yule": "res://scenes/yule_hearth.tscn",
}
const TRANSITION_DURATION := 1.15
const ARRIVALS := {
	# Return through the arch: emerge on open water facing the island portal.
	"island": {"spawn": Vector3(6.00, 1.23, 0.20), "yaw": PI * 0.5},
	# First arrival at the chapel: open water just off the rocks, bow toward the ruins.
	"church": {"spawn": Vector3(4.70, 1.23, 5.15), "yaw": 1.02},
}

var is_traveling := false
var _elapsed := 0.0
var _switched := false
var _target_id := ""
var _target_scene := ""
var _overlay: ColorRect
var _material: ShaderMaterial
var _pending_arrivals: Dictionary = {}


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_overlay = ColorRect.new()
	_overlay.name = "PixelDissolveOverlay"
	_overlay.color = Color.WHITE
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.visible = false
	_material = ShaderMaterial.new()
	_material.shader = load("res://shaders/pixel_travel.gdshader")
	_material.set_shader_parameter("progress", 0.0)
	_overlay.material = _material
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	if not is_traveling:
		return
	_elapsed += delta
	var progress := clampf(_elapsed / TRANSITION_DURATION, 0.0, 1.0)
	if _material:
		_material.set_shader_parameter("progress", progress)
	if not _switched and progress >= 0.5:
		_switched = true
		if ARRIVALS.has(_target_id):
			_pending_arrivals[_target_id] = ARRIVALS[_target_id].duplicate()
		var error := get_tree().change_scene_to_file(_target_scene)
		if error != OK:
			push_error("SceneTravel could not open %s (error %d)" % [_target_scene, error])
	if progress >= 1.0:
		is_traveling = false
		if _overlay:
			_overlay.visible = false
		travel_finished.emit(_target_id)


func request_travel(destination_id: String) -> bool:
	if is_traveling:
		return false
	if not SCENES.has(destination_id):
		push_warning("SceneTravel: unknown destination '%s'" % destination_id)
		return false
	_target_scene = SCENES[destination_id]
	if not ResourceLoader.exists(_target_scene):
		push_error("SceneTravel: missing scene %s" % _target_scene)
		return false
	_target_id = destination_id
	_elapsed = 0.0
	_switched = false
	is_traveling = true
	if _material:
		_material.set_shader_parameter("progress", 0.0)
	if _overlay:
		_overlay.visible = true
	travel_started.emit(destination_id)
	return true


func consume_arrival(destination_id: String, fallback_spawn: Vector3, fallback_yaw: float) -> Dictionary:
	if _pending_arrivals.has(destination_id):
		var arrival: Dictionary = _pending_arrivals[destination_id]
		_pending_arrivals.erase(destination_id)
		return arrival
	return {"spawn": fallback_spawn, "yaw": fallback_yaw}


func get_transition_progress() -> float:
	if not is_traveling:
		return 0.0
	return clampf(_elapsed / TRANSITION_DURATION, 0.0, 1.0)
