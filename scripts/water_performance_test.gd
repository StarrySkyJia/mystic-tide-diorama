extends SceneTree

## Real-render frame pacing check. Run without --headless to include GPU cost.


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if "--no-vsync" in OS.get_cmdline_user_args():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var scene := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	var frame_times: Array[float] = []
	var previous := Time.get_ticks_usec()
	for frame in range(170):
		await process_frame
		var now := Time.get_ticks_usec()
		var milliseconds := float(now - previous) / 1000.0
		previous = now
		if frame >= 10:
			frame_times.append(milliseconds)
		if frame == 15:
			Input.action_press("boat_forward")
		if frame == 125:
			Input.action_release("boat_forward")
	Input.action_release("boat_forward")
	var sorted_times := frame_times.duplicate()
	sorted_times.sort()
	var total := 0.0
	var slow_frames := 0
	var slow_frame_ids: Array[int] = []
	for index in range(frame_times.size()):
		var milliseconds := frame_times[index]
		total += milliseconds
		if milliseconds > 33.4:
			slow_frames += 1
			slow_frame_ids.append(index + 10)
	var average := total / float(frame_times.size())
	var p95: float = sorted_times[int(float(sorted_times.size() - 1) * 0.95)]
	var worst: float = sorted_times.back()
	print("WATER_FRAME_PACING average_ms=", snappedf(average, 0.01),
		" p95_ms=", snappedf(p95, 0.01), " worst_ms=", snappedf(worst, 0.01),
		" slow_frames=", slow_frames, "/", frame_times.size(),
		" slow_frame_ids=", slow_frame_ids,
		" average_fps=", snappedf(1000.0 / maxf(average, 0.001), 0.1))
	current_scene = null
	scene.queue_free()
	await process_frame
	await process_frame
	quit(0)
