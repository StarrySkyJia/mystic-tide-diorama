extends SceneTree

## Real GUI hit-testing: click all seven scenes in sequence and verify the
## destination script, selected state, transition lock and restored controls.
## Every leg also travels with smooth rendering enabled, checks that the
## PixelMode autoload preserves it, captures native resolution, then restores
## the 640 × 360 pixel viewport through the shared button.

const ROUTE := [
	{"id": "church", "button": "ChurchButton", "script": "church_diorama.gd"},
	{"id": "exterior", "button": "ExteriorButton", "script": "church_exterior_diorama.gd"},
	{"id": "temple", "button": "TempleButton", "script": "undersea_temple.gd"},
	{"id": "atoll", "button": "AtollButton", "script": "atoll_diorama.gd"},
	{"id": "village", "button": "VillageButton", "script": "christmas_village.gd"},
	{"id": "yule", "button": "YuleButton", "script": "yule_hearth.gd"},
	{"id": "island", "button": "IslandButton", "script": "mystic_island.gd"},
]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(60.0).timeout.connect(func():
		push_error("SCENE_SWITCH_UI_SMOKE_TIMEOUT")
		quit(1)
	)
	var travel := root.get_node_or_null("SceneTravel")
	assert(travel != null and travel.has_method("request_travel"), "SceneTravel autoload exists")
	var pixel_mode := root.get_node_or_null("PixelMode")
	assert(pixel_mode != null and pixel_mode.has_method("toggle_pixel"), "PixelMode autoload exists")
	assert(ResourceLoader.exists("res://scenes/undersea_temple.tscn"), "fourth scene is registered")
	var island := (load("res://scenes/main.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(island)
	current_scene = island
	await process_frame
	await physics_frame
	_check_switcher(island, "island", false)
	DirAccess.make_dir_recursive_absolute("res://render/scene_switch_ui")
	await _capture("island")
	await _exercise_pixel_shortcut(pixel_mode, island)
	for step in ROUTE:
		var pixel_toggle := current_scene.find_child("PixelModeButton", true, false) as Button
		assert(pixel_toggle != null and not pixel_toggle.disabled, "shared pixel toggle is clickable before travel")
		await _click(pixel_toggle)
		_check_pixel_mode(pixel_mode, false)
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
		_check_pixel_mode(pixel_mode, false)
		assert(not (travel.get("_overlay") as ColorRect).visible, "overlay hides after arrival")
		if step["id"] == "temple":
			assert(destination.get_node_or_null("OptimizedMysticBoat") == null, "model study has no boat controller")
		elif step["id"] == "exterior":
			assert(destination.get("boat_root") is CharacterBody3D, "exterior fog scene builds its driving boat")
			assert(destination.find_child("ExteriorHeightFog", true, false) is MeshInstance3D, "exterior fog is active")
			assert(destination.get("diorama_slab") is MeshInstance3D, "exterior is rebuilt as the tidal light diorama")
			var tide_surface := destination.call("_water_surface") as ShaderMaterial
			assert(tide_surface != null and bool(tide_surface.get_shader_parameter("ext_reflection_enabled")), "exterior diorama reflection rig is live")
			assert(tide_surface != null and bool(tide_surface.get_shader_parameter("sun_shadow_enabled")), "exterior diorama cast shadows are live")
		elif step["id"] == "atoll":
			assert(destination.get_node_or_null("OptimizedMysticBoat") == null, "atoll is a non-driving pixel diorama")
			assert(destination.get_node_or_null("SunlitAtollModel") is Node3D, "atoll authored GLB is mounted")
			assert(destination.find_child("AtollTitle", true, false) is Label, "atoll HUD is active")
		elif step["id"] == "village":
			assert(destination.get_node_or_null("OptimizedMysticBoat") == null, "village is a non-driving pixel diorama")
			assert(destination.find_child("ChristmasVillageModel", true, false) is MeshInstance3D, "village imported OBJ is mounted")
			assert(destination.find_child("ChristmasLightingModule", true, false) is Node3D, "village lighting module is live")
			assert(destination.find_child("ChristmasTitle", true, false) is Label, "village HUD is active")
		elif step["id"] == "yule":
			assert(destination is YuleHearth, "yule is the interactive winter hearth diorama")
			assert(destination.snow_field is YuleSnowField, "yule builds the live snow heightfield")
			assert(destination.gifts.size() == 11 and destination.snowman is YuleSnowman, "yule props are mounted")
		else:
			assert(destination.get_node_or_null("OptimizedMysticBoat") is CharacterBody3D, "boat scene still builds its controller")
		await _capture(step["id"] + "_smooth")
		var destination_pixel_toggle := destination.find_child("PixelModeButton", true, false) as Button
		assert(destination_pixel_toggle != null and not destination_pixel_toggle.disabled, "pixel toggle is restored after travel")
		await _click(destination_pixel_toggle)
		_check_pixel_mode(pixel_mode, true)
		await _capture(step["id"])
	print("SCENE_SWITCH_UI_SMOKE_OK route=island→church→exterior→temple→atoll→village→yule→island clicks=7 selected_states=true transition_lock=true pixel_shortcut=true native_1280x720=true persistent_smooth_mode=true")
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
	var buttons := {"island": "IslandButton", "church": "ChurchButton", "exterior": "ExteriorButton", "temple": "TempleButton", "atoll": "AtollButton", "village": "VillageButton", "yule": "YuleButton"}
	for destination_id in buttons:
		var button := scene.find_child(buttons[destination_id], true, false) as Button
		assert(button != null, "seven destination buttons exist")
		assert(button.disabled == (busy or destination_id == selected_id), "selected/busy disabled state is correct")
	var pixel_mode := root.get_node_or_null("PixelMode")
	var pixel_button := scene.find_child("PixelModeButton", true, false) as Button
	var tab_toggle := scene.find_child("ToggleSceneTabsButton", true, false) as Button
	assert(tab_toggle != null and tab_toggle.visible, "scene tab collapse control exists in " + selected_id)
	assert(switcher.call("toggle_tabs") == false and not pixel_button.visible and tab_toggle.visible, "tab strip collapses while keeping its restore control")
	assert(switcher.call("toggle_tabs") == true and pixel_button.visible, "tab strip expands with every destination intact")
	assert(pixel_mode != null and pixel_button != null, "shared pixel switch exists in " + selected_id)
	assert(pixel_button.button_pressed == bool(pixel_mode.get("pixel_enabled")), "pixel switch and autoload state agree")
	assert(pixel_button.disabled == busy, "pixel switch only locks during scene travel")
	_check_pixel_mode(pixel_mode, bool(pixel_mode.get("pixel_enabled")))


func _check_busy(scene: Node) -> void:
	for button_name in ["IslandButton", "ChurchButton", "ExteriorButton", "TempleButton", "AtollButton", "VillageButton", "YuleButton"]:
		var button := scene.find_child(button_name, true, false) as Button
		assert(button != null and button.disabled, "all buttons lock during transition")
	var pixel_button := scene.find_child("PixelModeButton", true, false) as Button
	assert(pixel_button != null and pixel_button.disabled, "display mode also locks during transition")


func _check_pixel_mode(pixel_mode: Node, enabled: bool) -> void:
	assert(bool(pixel_mode.get("pixel_enabled")) == enabled, "global pixel state matches the requested mode")
	var expected_mode := Window.CONTENT_SCALE_MODE_VIEWPORT if enabled else Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	assert(root.content_scale_mode == expected_mode, "root viewport uses the selected rendering mode")
	assert(is_equal_approx(root.scaling_3d_scale, 1.0), "native mode is not a hidden reduced 3D render scale")
	assert(root.msaa_3d == (Viewport.MSAA_DISABLED if enabled else Viewport.MSAA_2X), "smooth mode enables 2x MSAA")


func _exercise_pixel_shortcut(pixel_mode: Node, scene: Node) -> void:
	var button := scene.find_child("PixelModeButton", true, false) as Button
	assert(button != null and bool(pixel_mode.get("pixel_enabled")), "pixel mode starts enabled")
	await _click(button)
	_check_pixel_mode(pixel_mode, false)
	await _capture("island_smooth")
	var down := InputEventKey.new()
	down.physical_keycode = KEY_P
	down.keycode = KEY_P
	down.pressed = true
	root.push_input(down, true)
	await process_frame
	var up := InputEventKey.new()
	up.physical_keycode = KEY_P
	up.keycode = KEY_P
	up.pressed = false
	root.push_input(up, true)
	await process_frame
	_check_pixel_mode(pixel_mode, true)
	assert(button.button_pressed and button.text == "像素 开", "P shortcut updates the shared button")
	await _capture("island")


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
	var pixel_mode := root.get_node_or_null("PixelMode")
	var expected_size := Vector2i(640, 360) if bool(pixel_mode.get("pixel_enabled")) else root.size
	assert(image.get_size() == expected_size, "capture uses low-resolution pixels or the full native window as selected")
	image.save_png("res://render/scene_switch_ui/%s.png" % label)
