extends "res://scripts/church_exterior.gd"

## Lossless native-viewport frames; no editor/GUI dependency.
@export var frame_count := 72


func _ready() -> void:
	super._ready()
	DirAccess.make_dir_recursive_absolute("res://render/church_exterior_frames")
	call_deferred("_capture_frames")


func _capture_frames() -> void:
	await get_tree().process_frame
	for i in range(frame_count):
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_png("res://render/church_exterior_frames/frame_%03d.png" % i)
	print("CHURCH_EXTERIOR_PREVIEW_FRAMES_OK ", frame_count)
	# Free geometry/materials while the rendering server is still active.
	var tree := get_tree()
	tree.current_scene = null
	tree.root.remove_child(self)
	queue_free()
	tree.quit()
