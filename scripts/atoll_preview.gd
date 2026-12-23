extends "res://scripts/atoll_diorama.gd"

## Lossless native-viewport capture for the Sunlit Atoll preview.
## Run: godot --path . --resolution 480x360 res://scenes/atoll_preview.tscn
## Optional user args after "--": --frames=72 --dir=atoll_frames

@export var frame_count := 72
const FRAME_DIR := "res://render/atoll_frames"


func _ready() -> void:
	# Set before super so no mouse-driven switcher is built into the art plate.
	capture_mode = true
	frame_count = 72
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames="):
			frame_count = max(1, int(arg.trim_prefix("--frames=")))
	super._ready()
	set_process(false)
	DirAccess.make_dir_recursive_absolute(FRAME_DIR)
	call_deferred("_capture_frames")


func _capture_frames() -> void:
	await get_tree().process_frame
	for i in range(frame_count):
		# Sample a perfect loop rather than real wall-clock time.
		_animate_at(float(i) / float(frame_count) * LOOP_SECONDS)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		active_frames += 1
		var image := get_viewport().get_texture().get_image()
		image.save_png("%s/frame_%03d.png" % [FRAME_DIR, i])
	print("ATOLL_PREVIEW_FRAMES_OK frames=", frame_count, " triangles=", triangles_drawn, " mesh_instances=", mesh_instances)
	# Release geometry/materials while the rendering server is still alive.
	var tree := get_tree()
	tree.current_scene = null
	tree.root.remove_child(self)
	queue_free()
	tree.quit()
