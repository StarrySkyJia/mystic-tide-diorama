extends SceneTree

## Captures real-window frames of the island scene while the boat sails and
## then settles, for reviewing the hull-coupled water displacement.
const TOTAL_FRAMES := 90
const PRESS_AT := 10
const RELEASE_AT := 58

var _scene: Node = null
var _frame := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_scene = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_scene)
	# Match the user's screenshot heading: bow toward the bottom of the screen
	# (toward the camera side), so the bow glow reads exactly as they saw it.
	var boat := _scene.get_node_or_null("OptimizedMysticBoat") as CharacterBody3D
	if boat:
		boat.rotation = Vector3(0.0, PI, 0.0)
	for frame in range(30):
		await process_frame
	DirAccess.make_dir_recursive_absolute("res://render/hull_frames")
	while _frame < TOTAL_FRAMES:
		if _frame == PRESS_AT:
			Input.action_press("boat_forward")
		if _frame == RELEASE_AT:
			Input.action_release("boat_forward")
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		image.save_png("res://render/hull_frames/hull_%03d.png" % _frame)
		_frame += 1
	print("HULL_PREVIEW_FRAMES_OK ", _frame)
	quit(0)
