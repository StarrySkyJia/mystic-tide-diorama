extends SceneTree

## End-to-end input test for the portal round trip:
##   main island → F near portal → church arrival → F near tide gate → island.
## Run with: godot --headless --path . --script res://scripts/travel_smoke_test.gd

const ISLAND_RETURN_SPAWN := Vector3(6.00, 1.23, 0.20)
const ISLAND_RETURN_YAW := PI * 0.5
const CHURCH_ARRIVAL_SPAWN := Vector3(4.70, 1.23, 5.15)
const CHURCH_ARRIVAL_YAW := 1.02


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(30.0).timeout.connect(func():
		push_error("TRAVEL_SMOKE_TEST_TIMEOUT")
		quit(1)
	)
	var travel := root.get_node_or_null("SceneTravel")
	assert(travel != null and travel.has_method("request_travel"), "SceneTravel autoload present")
	var overlay := travel.get("_overlay") as ColorRect
	assert(overlay != null and not overlay.visible, "pixel dissolve overlay starts hidden")

	var island := (load("res://scenes/main.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(island)
	current_scene = island
	await process_frame
	await physics_frame
	var boat := island.get_node_or_null("OptimizedMysticBoat") as CharacterBody3D
	var portal := island.get_node_or_null("PixelPortalCore") as MeshInstance3D
	var prompt := island.find_child("PortalPrompt", true, false) as Panel
	assert(boat != null and portal != null and prompt != null, "island runtime nodes built")
	assert(not prompt.visible, "island prompt hidden at default spawn")
	var island_label := prompt.find_child("PromptText", true, false) as Label
	assert(island_label != null and island_label.text.contains("晨雾圣堂"), "island prompt names the chapel")

	# Steer the real boat from its default spawn into the portal trigger with W/A/D.
	var island_target := Vector3(portal.global_position.x, 0.0, portal.global_position.z)
	var reached_portal := await _drive_until_prompt(boat, prompt, island_target, 0.5)
	assert(reached_portal and bool(island.get("_in_portal_range")), "island prompt reachable by steering from spawn")

	await _tap_interact()
	assert(bool(travel.get("is_traveling")), "F near island portal starts the ferry")
	assert(overlay.visible, "dissolve overlay visible during ferry")
	var church := await _wait_for_scene_path("church_diorama.gd", 5000)
	assert(church != null, "ferry swaps to church scene")
	var finished := await _wait_until_idle(travel, 5000)
	assert(finished and not overlay.visible, "church arrival finishes and overlay hides")
	church = current_scene
	var church_boat := church.get_node_or_null("OptimizedMysticBoat") as CharacterBody3D
	assert(church_boat != null, "church boat exists")
	assert(church_boat.position.distance_to(CHURCH_ARRIVAL_SPAWN) < 0.001, "church arrival pose applied")
	assert(absf(church_boat.rotation.y - CHURCH_ARRIVAL_YAW) < 0.001, "church arrival yaw applied")
	var church_arrived_at := church_boat.position
	var chapel_prompt := church.find_child("TideGatePrompt", true, false) as Panel
	assert(chapel_prompt != null and not chapel_prompt.visible, "tide gate prompt hidden at arrival berth")

	# Steer the real boat from its berth into the tide-gate trigger with W/A/D.
	var reached_gate := await _drive_until_prompt(church_boat, chapel_prompt, Vector3(5.85, 0.0, 3.30), 0.18)
	assert(reached_gate, "boat can be steered from arrival berth into tide-gate trigger")
	# Return through the rose-gold tide gate.
	await _tap_interact()
	assert(bool(travel.get("is_traveling")), "F near tide gate starts the return ferry")
	var island_again := await _wait_for_scene_path("mystic_island.gd", 5000)
	assert(island_again != null, "ferry swaps back to island scene")
	finished = await _wait_until_idle(travel, 5000)
	assert(finished and not overlay.visible, "island arrival finishes and overlay hides")
	island_again = current_scene
	var boat_again := island_again.get_node_or_null("OptimizedMysticBoat") as CharacterBody3D
	assert(boat_again != null, "rebuilt island boat exists")
	assert(boat_again.position.distance_to(ISLAND_RETURN_SPAWN) < 0.001, "island arrival spawn applied")
	assert(absf(boat_again.rotation.y - ISLAND_RETURN_YAW) < 0.001, "island arrival yaw applied")
	var prompt_again := island_again.find_child("PortalPrompt", true, false) as Panel
	assert(prompt_again != null and not prompt_again.visible, "rebuilt island prompt hidden at arrival berth")

	print("TRAVEL_SMOKE_TEST_OK route=island→church→island input=F",
		" church_spawn=", church_arrived_at,
		" island_spawn=", boat_again.position,
		" overlay_hidden=true arrivals_consumed=true")
	quit(0)


func _tap_interact() -> void:
	Input.action_press("travel_interact")
	await create_timer(0.08).timeout
	Input.action_release("travel_interact")


func _wait_for_scene_path(fragment: String, timeout_ms: int) -> Node:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var scene := current_scene
		if scene != null and is_instance_valid(scene):
			var script := scene.get_script() as Script
			if script != null and script.resource_path.ends_with(fragment):
				return scene
	return null


func _wait_until_idle(travel: Node, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if not bool(travel.get("is_traveling")):
			return true
		await process_frame
	return false


func _drive_until_prompt(boat: CharacterBody3D, prompt: Panel, target: Vector3, stop_distance: float) -> bool:
	# Small autopilot that only presses the same W/A/D actions a player uses.
	var deadline := Time.get_ticks_msec() + 12000
	var reached := false
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		var pos := boat.position
		var to := target - Vector3(pos.x, 0.0, pos.z)
		var distance := Vector2(to.x, to.z).length()
		var desired_yaw := atan2(-to.x, -to.z)
		var heading_error := wrapf(desired_yaw - boat.rotation.y, -PI, PI)
		Input.action_release("boat_left")
		Input.action_release("boat_right")
		Input.action_release("boat_forward")
		if absf(heading_error) > 0.05:
			if heading_error > 0.0:
				Input.action_press("boat_left")
			else:
				Input.action_press("boat_right")
		if absf(heading_error) < 0.62 and distance > stop_distance:
			Input.action_press("boat_forward")
		if prompt.visible:
			reached = true
			break
	for action in ["boat_left", "boat_right", "boat_forward", "boat_reverse"]:
		Input.action_release(action)
	await physics_frame
	return reached
