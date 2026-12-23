extends "res://scripts/mystic_island.gd"

## Render-only helper: saves lossless viewport frames for visual review/GIF export.
@export var frame_count := 60


func _ready() -> void:
	super._ready()
	DirAccess.make_dir_recursive_absolute("res://render/mystic_frames")
	call_deferred("_capture_frames")


func _capture_frames() -> void:
	await get_tree().process_frame
	for i in range(frame_count):
		if i == 5:
			Input.action_press("boat_forward")
		if i == 46:
			Input.action_release("boat_forward")
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_png("res://render/mystic_frames/frame_%03d.png" % i)
	print("ISLAND_PREVIEW_FRAMES_OK ", frame_count)
	get_tree().quit()
