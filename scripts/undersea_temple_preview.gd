extends "res://scripts/undersea_temple.gd"

## Native 640x360 lossless frames with a restrained camera drift.
@export var frame_count := 72


func _ready() -> void:
	super._ready()
	DirAccess.make_dir_recursive_absolute("res://render/undersea_temple_frames")
	call_deferred("_capture_frames")


func _capture_frames() -> void:
	await get_tree().process_frame
	var base_yaw: float = camera.get("target_yaw")
	for i in range(frame_count):
		camera.set("target_yaw", base_yaw + sin(float(i) / float(frame_count) * TAU) * 0.18)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_png("res://render/undersea_temple_frames/frame_%03d.png" % i)
	print("UNDERSEA_TEMPLE_PREVIEW_FRAMES_OK ", frame_count)
	var tree := get_tree()
	tree.current_scene = null
	tree.root.remove_child(self)
	queue_free()
	tree.quit()
