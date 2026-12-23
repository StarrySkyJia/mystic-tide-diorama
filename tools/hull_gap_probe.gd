extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var scene := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for frame in range(35):
		await process_frame
	var water := scene.get("water") as Node3D
	var boat := scene.get("boat_root") as CharacterBody3D
	var boat_visual := boat.get_node("BoatVisual") as Node3D
	var start := boat.global_position
	Input.action_press("boat_forward")
	for frame in range(90):
		await process_frame
	Input.action_release("boat_forward")
	for wait_s in [0.1, 0.4, 0.75, 1.2, 2.0]:
		await create_timer(wait_s).timeout
		var hull: Vector3 = water.call("sample_hull", boat.global_position, boat.global_transform.basis)
		var speed := absf(float(boat.get("speed")))
		var basis := boat.global_transform.basis
		var forward := -basis.z.normalized()
		var right := basis.x.normalized()
		var center_local: Variant = boat.get("hull_center_local")
		var center := (center_local as Vector2) if center_local is Vector2 else Vector2.ZERO
		var hull_world: Vector3 = boat.global_position + right * center.x - forward * center.y
		var long_probe := 1.41 * 0.86
		var beam_probe := 0.535 * 0.68
		var line := "t=%.2f speed=%.3f visual_y=%.4f avg=%.4f gap=%.4f" % [
			wait_s, speed, boat_visual.global_position.y, hull.x,
			boat_visual.global_position.y - hull.x]
		for label_probe in [["front", hull_world + forward * long_probe], ["back", hull_world - forward * long_probe], ["left", hull_world - right * beam_probe], ["right", hull_world + right * beam_probe]]:
			var probe: Vector3 = label_probe[1]
			var base := water.global_position.y + float(water.call("sample_base_displacement", Vector2(probe.x, probe.z)))
			var inter := float(water.call("sample_interaction_displacement", probe))
			var hull_field := float(water.call("sample_hull_field", probe))
			line += " %s(b%.3f i%.3f h%.3f)" % [label_probe[0], base, inter, hull_field]
		print(line)
	quit(0)
