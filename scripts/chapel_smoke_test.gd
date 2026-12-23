extends SceneTree

## Functional smoke test for the 晨雾圣堂 diorama. Run with:
##   godot --headless --path . --script res://scripts/chapel_smoke_test.gd


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(20.0).timeout.connect(func():
		push_error("CHAPEL_SMOKE_TEST_TIMEOUT")
		quit(1)
	)
	var packed := load("res://scenes/church.tscn") as PackedScene
	assert(packed != null, "church scene loads")
	var scene := packed.instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	await process_frame
	await physics_frame

	var camera := scene.get_node_or_null("DioramaCamera45") as Camera3D
	var ruins := scene.get_node_or_null("OptimizedChurchRuins") as Node3D
	var boat := scene.get_node_or_null("OptimizedMysticBoat") as CharacterBody3D
	var sea := scene.get_node_or_null("PixelSea") as MeshInstance3D
	var glass := scene.get_node_or_null("RoseWindowGlass") as MeshInstance3D
	var halo := scene.get_node_or_null("RoseWindowHalo") as MeshInstance3D
	var gate := scene.get_node_or_null("TideGatePortal") as MeshInstance3D
	var rose_light := scene.get_node_or_null("RoseWindowGlow") as OmniLight3D
	var tide_light := scene.get_node_or_null("TideGateGlow") as OmniLight3D
	var jelly_light := scene.get_node_or_null("JellyBioluminescence") as OmniLight3D
	assert(camera != null and camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "orthographic diorama camera")
	assert(ruins != null and boat != null and sea != null, "ruins, boat and sea built")
	assert(glass != null and halo != null and gate != null, "rose window, halo and tide gate built")
	assert(glass.material_override is ShaderMaterial, "rose window uses art shader")
	assert(halo.material_override is ShaderMaterial, "rose halo uses additive shader")
	assert(gate.material_override is ShaderMaterial, "tide gate uses swirl shader")
	assert(sea.material_override is ShaderMaterial, "dawn sea uses stepped shader")
	assert(rose_light != null and tide_light != null and jelly_light != null, "three atmosphere lights")
	assert(ruins.get_child_count() > 0 and _count_meshes(ruins) >= 14, "optimized chapel parts present")
	assert(_count_static_bodies(ruins) >= 5, "chapel colliders generated")
	assert(_count_collision_shapes(boat) >= 1, "boat has convex hull collision")
	assert(sea.get_node_or_null("OceanFoamTrail") != null, "chapel uses the shared ocean foam trail")
	# The pool size is read from the script constant so the assertion cannot
	# drift when the ripple budget changes.
	var expected_ripples: int = (sea.get_script() as Script).get_script_constant_map()["MAX_RIPPLES"]
	assert(sea.get("_ripple_data").size() == expected_ripples, "chapel has analytic interaction wave sources")
	assert(scene.find_child("WaterColorControls", true, false) is PanelContainer, "chapel has water color controls")
	assert(scene.get("jellies").size() == 5, "five drifting jellyfish")
	assert(scene.get("mist_banks").size() == 6, "six morning mist banks")
	assert(scene.get("motes").size() == 36, "rose dust and gate embers")

	# Prompt is dormant at the arrival berth and shows near the tide gate.
	var prompt := scene.find_child("TideGatePrompt", true, false) as Panel
	assert(prompt != null and not prompt.visible, "tide gate prompt hidden at arrival")
	var prompt_label := prompt.find_child("PromptText", true, false) as Label
	assert(prompt_label != null and prompt_label.text.contains("返回秘境之海"), "return prompt text")
	boat.position = Vector3(5.80, 1.23, 3.40)
	boat.call("reset_motion")
	await process_frame
	await process_frame
	assert(prompt.visible, "tide gate prompt appears inside trigger radius")
	assert(bool(scene.get("_in_portal_range")), "near-gate state tracked")
	boat.position = Vector3(4.70, 1.23, 5.15)
	boat.call("reset_motion")
	await process_frame
	await process_frame
	assert(not prompt.visible, "tide gate prompt hides outside trigger radius")

	# Bobbing belongs to the visual child, not the CharacterBody3D.
	var visual := boat.get_node("BoatVisual") as Node3D
	var original_visual_y := visual.position.y
	var original_body_y := boat.position.y
	var jelly := scene.get("jellies")[0]["node"] as MeshInstance3D
	var jelly_y := jelly.position.y
	var max_bob := 0.0
	for sample in range(20):
		await create_timer(0.025).timeout
		max_bob = maxf(max_bob, absf(visual.position.y - original_visual_y))
	assert(max_bob > 0.001, "boat visual bobs")
	assert(is_equal_approx(boat.position.y, original_body_y), "collision body stays level")
	var chapel_hull: Vector3 = sea.call("sample_hull", boat.global_position, boat.global_transform.basis)
	var chapel_surface := chapel_hull.x
	assert(absf(visual.global_position.y - chapel_surface) < 0.04, "chapel boat visual follows actual water height")
	assert(absf(jelly.position.y - jelly_y) > 0.0005, "jellyfish drift animates")
	assert(is_equal_approx(absf(wrapf(visual.rotation.y, -PI, PI)), PI), "chapel boat is turned end-for-end")
	assert(visual.global_transform.basis.z.normalized().dot(-boat.global_transform.basis.z.normalized()) > 0.85, "chapel prow leads the wake")
	assert(bool(boat.get("navigate_unbounded")), "chapel uses the shared boundary-free sailing model")
	var chapel_target_before := camera.get("orbit_target") as Vector3
	boat.position = Vector3(28.0, 1.23, -14.0)
	await create_timer(0.35).timeout
	assert(boat.position.distance_to(Vector3(28.0, 1.23, -14.0)) < 0.001, "chapel boat is not clamped to a finite ellipse")
	assert((camera.get("orbit_target") as Vector3).x > chapel_target_before.x + 4.0, "chapel camera gently follows beyond the old water disk")
	boat.position = Vector3(4.70, 1.23, 5.15)
	boat.call("reset_motion")
	camera.set("orbit_target", Vector3(0.0, 2.95, 0.0))

	# Q/E orbit the real camera around the chapel.
	var camera_start := camera.global_position
	Input.action_press("view_rotate_right")
	await create_timer(0.32).timeout
	Input.action_release("view_rotate_right")
	assert(camera.global_position.distance_to(camera_start) > 1.0, "camera orbit responds")

	# Drive the real CharacterBody3D into the imported statue collider.
	var impact := await _drive_into_angel_statue(scene, boat)
	assert(impact["hit_frames"] > 0, "boat reports slide contacts against chapel geometry")
	assert(impact["colliders"].has("Collision_AngelStatue"), "real statue mesh blocks the boat")
	assert(impact["traveled"] > 1.0, "boat sails freely before touching the statue")
	# With the hull art turned around, its matching convex hull now deflects
	# along the statue's side instead of remaining hooked on the old orientation.
	assert(impact["traveled"] < 9.0, "statue deflection keeps travel below the unconstrained distance")
	assert(impact["hit_frames"] >= 20, "hull remains in sustained contact while sliding around the statue")

	print("CHAPEL_SMOKE_TEST_OK ruins_meshes=", _count_meshes(ruins),
		" static_colliders=", _count_static_bodies(ruins),
		" jellies=", scene.get("jellies").size(),
		" mist_banks=", scene.get("mist_banks").size(),
		" motes=", scene.get("motes").size(),
		" prompt_toggle=true bob=true orbit=true",
		" collision_static=", impact["colliders"].keys(),
		" collision_hit_frames=", impact["hit_frames"],
		" collision_first_hit=", impact["first_hit_frame"],
		" collision_travel=", "%.3f" % impact["traveled"],
		" collision_slide_after_frame130=", "%.5f" % impact["late_slide_travel"])
	quit(0)


func _drive_into_angel_statue(_scene: Node, boat: CharacterBody3D) -> Dictionary:
	Input.action_release("boat_forward")
	boat.position = Vector3(1.05, 1.23, 5.30)
	boat.rotation = Vector3.ZERO
	boat.call("reset_motion")
	await physics_frame
	await physics_frame
	var start := boat.position
	var colliders := {}
	var first_hit_frame := -1
	var hit_frames := 0
	var contact_snapshot := start
	var last := start
	Input.action_press("boat_forward")
	for frame in range(200):
		await physics_frame
		if boat.get_slide_collision_count() > 0:
			hit_frames += 1
			if first_hit_frame < 0:
				first_hit_frame = frame
			for index in range(boat.get_slide_collision_count()):
				var hit := boat.get_slide_collision(index)
				var collider := hit.get_collider()
				if collider is StaticBody3D:
					colliders[String((collider as StaticBody3D).name)] = true
		last = boat.position
		if frame == 130:
			contact_snapshot = last
	Input.action_release("boat_forward")
	boat.call("reset_motion")
	return {
		"traveled": start.distance_to(last),
		"late_slide_travel": contact_snapshot.distance_to(last),
		"hit_frames": hit_frames,
		"first_hit_frame": first_hit_frame,
		"colliders": colliders,
	}


func _count_meshes(node: Node) -> int:
	var count := 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		count += _count_meshes(child)
	return count


func _count_static_bodies(node: Node) -> int:
	var count := 1 if node is StaticBody3D else 0
	for child in node.get_children():
		count += _count_static_bodies(child)
	return count


func _count_collision_shapes(node: Node) -> int:
	var count := 1 if node is CollisionShape3D else 0
	for child in node.get_children():
		count += _count_collision_shapes(child)
	return count
