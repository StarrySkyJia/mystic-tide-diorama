extends SceneTree

## Real GUI hit-testing: click all five scenes in sequence and verify the
## destination script, selected state, transition lock and restored controls.

const ROUTE := [
	{"id": "church", "button": "ChurchButton", "script": "church_diorama.gd"},
	{"id": "exterior", "button": "ExteriorButton", "script": "church_exterior.gd"},
	{"id": "temple", "button": "TempleButton", "script": "undersea_temple.gd"},
	{"id": "atoll", "button": "AtollButton", "script": "atoll_diorama.gd"},
	{"id": "island", "button": "IslandButton", "script": "mystic_island.gd"},
]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(45.0).timeout.connect(func():
		push_error("SCENE_SWITCH_UI_SMOKE_TIMEOUT")
		quit(1)
	)
	var travel := root.get_node_or_null("SceneTravel")
	assert(travel != null and travel.has_method("request_travel"), "SceneTravel autoload exists")
	assert(ResourceLoader.exists("res://scenes/undersea_temple.tscn"), "fourth scene is registered")
	var island := (load("res://scenes/main.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(island)
	current_scene = island
	await process_frame
	await physics_frame
	_check_switcher(island, "island", false)
	DirAccess.make_dir_recursive_absolute("res://render/scene_switch_ui")
	await _capture("island")
	for step in ROUTE:
		var button := current_scene.find_child(step["button"], true, false) as Button
		assert(button != null and button.is_visible_in_tree(), "destination button is visible")
		assert(not button.disabled, "destination button is clickable")
		await _click(button)
		assert(bool(travel.get("is_traveling")), "mouse click starts pixel travel")
		_check_busy(current_scene)
		var destination := await _wait_for_scene(step["script"], 6000)
		assert(destination != null, "mouse click opens " + step["id"])
		var finished := await _wait_until_idle(travel, 6000)
		assert(finished, "transition finishes for " + step["id"])
		current_scene = destination
		_check_switcher(destination, step["id"], false)
		assert(not (travel.get("_overlay") as ColorRect).visible, "overlay hides after arrival")
		if step["id"] == "temple":
			assert(destination.get_node_or_null("OptimizedMysticBoat") == null, "model study has no boat controller")
		elif step["id"] == "exterior":
			assert(destination.get("boat_root") is CharacterBody3D, "exterior fog scene builds its driving boat")
			assert(destination.find_child("ExteriorHeightFog", true, false) is MeshInstance3D, "exterior fog is active")
		elif step["id"] == "atoll":
			assert(destination.get_node_or_null("OptimizedMysticBoat") == null, "atoll is a non-driving pixel diorama")
			assert(destination.get_node_or_null("SunlitAtollModel") is Node3D, "atoll authored GLB is mounted")
			assert(destination.find_child("AtollTitle", true, false) is Label, "atoll HUD is active")
		else:
			assert(destination.get_node_or_null("OptimizedMysticBoat") is CharacterBody3D, "boat scene still builds its controller")
		await _capture(step["id"])
	print("SCENE_SWITCH_UI_SMOKE_OK route=island→church→exterior→temple→atoll→island clicks=5 selected_states=true transition_lock=true")
	quit(0)


func _click(button: Button) -> void:
	var center := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	root.push_input(motion, true)
	await process_frame
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = center
	down.global_position = center
	root.push_input(down, true)
	await process_frame
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = center
	up.global_position = center
	root.push_input(up, true)
	await process_frame


func _check_switcher(scene: Node, selected_id: String, busy: bool) -> void:
	var switcher := scene.get_node_or_null("SceneSwitcher")
	assert(switcher != null, "shared switcher exists in " + selected_id)
	assert(switcher.get("current_scene_id") == selected_id, "switcher identity matches scene")
	var buttons := {"island": "IslandButton", "church": "ChurchButton", "exterior": "ExteriorButton", "temple": "TempleButton", "atoll": "AtollButton"}
	for destination_id in buttons:
		var button := scene.find_child(buttons[destination_id], true, false) as Button
		assert(button != null, "five destination buttons exist")
		assert(button.disabled == (busy or destination_id == selected_id), "selected/busy disabled state is correct")


func _check_busy(scene: Node) -> void:
	for button_name in ["IslandButton", "ChurchButton", "ExteriorButton", "TempleButton", "AtollButton"]:
		var button := scene.find_child(button_name, true, false) as Button
		assert(button != null and button.disabled, "all buttons lock during transition")


func _wait_for_scene(script_name: String, timeout_ms: int) -> Node:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene != null and is_instance_valid(current_scene):
			var script := current_scene.get_script() as Script
			if script != null and script.resource_path.ends_with(script_name):
				return current_scene
	return null


func _wait_until_idle(travel: Node, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if not bool(travel.get("is_traveling")):
			return true
		await process_frame
	return false


func _capture(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	assert(image.get_size() == Vector2i(640, 360), "16:9 native pixel viewport is preserved")
	image.save_png("res://render/scene_switch_ui/%s.png" % label)
