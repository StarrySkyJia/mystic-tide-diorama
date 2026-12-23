extends "res://scripts/church_diorama.gd"

## Render-only helper: saves lossless 640x360 viewport frames for review/GIF.
@export var frame_count := 72


func _ready() -> void:
	super._ready()
	DirAccess.make_dir_recursive_absolute("res://render/church_frames")
	call_deferred("_capture_frames")


func _capture_frames() -> void:
	await get_tree().process_frame
	for i in range(frame_count):
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_png("res://render/church_frames/frame_%03d.png" % i)
	print("CHURCH_PREVIEW_FRAMES_OK ", frame_count)
	get_tree().quit()
