extends SceneTree

## Functional smoke test for 晴夏环礁 / Sunlit Atoll. Run with:
##   godot --headless --path . --script res://scripts/atoll_smoke_test.gd
## Verifies the authored GLB, textured runtime materials, banded sea shader,
## seamless breeze loop, Q/E + wheel camera and shared six-scene navigation.

const EXPECTED_MESH_INSTANCES := 68
const EXPECTED_TRIANGLES := 7642
const TEXTURE_KEYS := ["limestone", "moss", "palm_leaf", "teal_blade", "trunk", "basin"]
const DESTINATION_BUTTONS := {
	"island": "IslandButton",
	"church": "ChurchButton",
	"exterior": "ExteriorButton",
	"temple": "TempleButton",
	"atoll": "AtollButton",
	"village": "VillageButton",
}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(25.0).timeout.connect(func():
		push_error("ATOLL_SMOKE_TEST_TIMEOUT")
		quit(1)
	)
	var packed := load("res://scenes/atoll.tscn") as PackedScene
	assert(packed != null, "atoll scene loads")
	var scene := packed.instantiate() as Node3D
	assert(scene != null, "atoll instantiates as Node3D")
	root.add_child(scene)
	current_scene = scene
	await process_frame
	await physics_frame
	scene.set_process(false)

	# Authored GLB and its per-part runtime material assignment.
	var model := scene.get_node_or_null("SunlitAtollModel") as Node3D
	assert(model != null, "authored GLB instantiated")
	assert(int(scene.get("mesh_instances")) == EXPECTED_MESH_INSTANCES, "68 authored mesh instances")
	assert(int(scene.get("triangles_drawn")) == EXPECTED_TRIANGLES, "7642 runtime triangles within the 12000 budget")
	# The reference's gulls/crab/turtle/starfish/fish are deliberately absent:
	# only rock, flora, water and the cutaway basin may be present.
	var model_meshes := model.find_children("*", "MeshInstance3D", true, false)
	assert(model_meshes.size() == EXPECTED_MESH_INSTANCES, "GLB contains exactly the 68 audited mesh nodes")
	for node in model_meshes:
		var lower_name := String(node.name).to_lower()
		for forbidden in ["bird", "gull", "seagull", "crab", "turtle", "starfish", "fish", "dolphin", "whale", "animal", "boat", "ship", "tentacle"]:
			assert(not lower_name.contains(forbidden), "no fauna/boat/tentacle geometry: " + String(node.name))
	var materials := scene.get("materials") as Dictionary
	for key in TEXTURE_KEYS:
		assert(materials.has(key), "textured material exists: " + key)
		var material := materials[key] as StandardMaterial3D
		assert(material != null and material.albedo_texture != null, "palette texture bound: " + key)
		var tex_size := material.albedo_texture.get_size()
		assert(tex_size.x > 0 and tex_size.y > 0, "palette texture imported: " + key)
		assert(material.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST, "nearest filtering: " + key)
	assert(materials.has("coconut") and materials.has("petal_white") and materials.has("petal_coral") and materials.has("gold"), "flat accent materials built")

	# The tide surface really uses the authored spatial shader and environment.
	var tide := model.find_child("TideSurface", true, false) as MeshInstance3D
	var sea := scene.get("sea_material") as ShaderMaterial
	assert(tide != null and tide.mesh != null and sea != null, "tide surface mesh + shader material exist")
	assert(tide.mesh.get_surface_count() == 1, "water is a single continuous mesh surface, never tiled water cards")
	assert(tide.mesh.get_faces().size() / 3 == 484, "water covers its full polar-grid disc with 484 triangles")
	assert(tide.mesh.get_aabb().size.y < 0.0001, "water surface is a single planar level")
	assert(tide.material_override == sea and sea.shader != null, "TideSurface uses AtollSea shader")
	assert(sea.shader.code.contains("shoreline_field") and sea.shader.code.contains("cave_pool"), "procedural shoreline and sheltered arch pool present")
	assert(tide.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "unshaded water casts no rock shadow")
	assert(scene.get_node_or_null("AtollEnvironment") is WorldEnvironment, "atmosphere built")
	assert(scene.get_node_or_null("TropicalSun") is DirectionalLight3D, "warm sun built")
	assert(scene.get_node_or_null("LagoonBounce") is DirectionalLight3D, "cool bounce light built")
	var camera := scene.get("camera") as Camera3D
	assert(camera != null and camera.current and camera.projection == Camera3D.PROJECTION_PERSPECTIVE, "hero camera is perspective and current")

	# HUD copy + the shared navigation bar with seven destinations.
	var title := scene.find_child("AtollTitle", true, false) as Label
	var subtitle := scene.find_child("AtollSubtitle", true, false) as Label
	var footer := scene.find_child("AtollFooter", true, false) as Label
	assert(title != null and title.text == "晴夏环礁", "Chinese title rendered")
	assert(subtitle != null and subtitle.text.contains("SUNLIT ATOLL"), "English subtitle rendered")
	assert(footer != null and footer.text.contains("Q / E") and footer.text.contains("滚轮缩放"), "camera controls hint rendered")
	var switcher := scene.get_node_or_null("SceneSwitcher") as CanvasLayer
	assert(switcher != null and switcher.get("current_scene_id") == "atoll", "shared switcher marks atoll selected")
	var destinations := switcher.get("DESTINATIONS") as Array
	assert(destinations.size() == 7, "switcher lists seven dioramas")
	for destination_id in DESTINATION_BUTTONS:
		var button := scene.find_child(DESTINATION_BUTTONS[destination_id], true, false) as Button
		assert(button != null and button.is_visible_in_tree(), "switcher button exists: " + destination_id)
		assert(button.disabled == (destination_id == "atoll"), "selected-only disabled state: " + destination_id)
	var travel := root.get_node_or_null("SceneTravel")
	assert(travel != null and (travel.get("SCENES") as Dictionary).has("atoll"), "SceneTravel registers atoll")
	assert((travel.get("SCENES") as Dictionary)["atoll"] == "res://scenes/atoll.tscn", "travel target resolves to the atoll scene")

	# Seamless six-second breeze loop: fronds move mid-cycle and return exactly.
	var fronds := scene.get("_fronds") as Array
	assert(fronds.size() >= 20, "both palms and understorey fronds are animated")
	scene.call("_animate_at", 0.0)
	var rest: Array[Transform3D] = []
	for entry in fronds:
		rest.append((entry["node"] as MeshInstance3D).transform)
	scene.call("_animate_at", 0.75)
	var max_sway := 0.0
	for i in range(fronds.size()):
		var moved := (fronds[i]["node"] as MeshInstance3D).transform
		assert((fronds[i]["origin"] as Vector3).distance_to(moved.origin) < 0.000001, "frond pivots around planted origin")
		max_sway = maxf(max_sway, rest[i].basis.z.distance_to(moved.basis.z))
	assert(max_sway > 0.0005, "fronds visibly sway mid-cycle")
	scene.call("_animate_at", float(scene.get("LOOP_SECONDS")))
	for i in range(fronds.size()):
		var wrapped := (fronds[i]["node"] as MeshInstance3D).transform
		assert(rest[i].basis.x.distance_to(wrapped.basis.x) < 0.00002, "breeze basis loops in X")
		assert(rest[i].basis.y.distance_to(wrapped.basis.y) < 0.00002, "breeze basis loops in Y")
		assert(rest[i].basis.z.distance_to(wrapped.basis.z) < 0.00002, "breeze basis loops in Z")
	# The shader folds the clock itself (TAU * t / loop_seconds); the runtime
	# deliberately forwards the unmodified frame time 6.0 to keep it phase-exact.
	assert(is_equal_approx(float(sea.get_shader_parameter("time_override")), float(scene.get("LOOP_SECONDS"))), "sea shader receives the same loop clock")
	scene.call("_animate_at", 0.0)
	assert(scene.call("_stage", Vector3(1.0, 0.0, 0.0)).x > 0.7, "stage axes map to the rendered world")

	# Live clock advances only when capture mode is off.
	scene.set("capture_mode", true)
	scene.call("_process", 1.25)
	assert(is_zero_approx(float(scene.get("_time"))), "capture mode freezes the real-time clock")
	scene.set("capture_mode", false)
	scene.call("_process", 0.5)
	assert(is_equal_approx(float(scene.get("_time")), 0.5), "runtime clock advances in normal play")
	scene.call("_animate_at", 0.0)

	# Physical Q/E/arrow bindings exist and drive the actual orbit camera.
	for action in ["atoll_view_left", "atoll_view_right"]:
		assert(InputMap.has_action(action), "camera action registered: " + action)
		assert(InputMap.action_get_events(action).size() >= 2, "letter + arrow bound: " + action)
	var start_position := camera.position
	Input.action_press("atoll_view_right")
	for _i in range(24):
		scene.call("_update_camera", 1.0 / 60.0)
	Input.action_release("atoll_view_right")
	assert(float(scene.get("_target_orbit_yaw")) < -0.2, "E / Right rotates target yaw to the right")
	assert(camera.position.distance_to(start_position) > 0.3, "camera physically orbits the atoll")
	assert(camera.position.distance_to((scene.get("_camera_target") as Vector3)) > 10.0, "orbit keeps its hero distance")
	Input.action_press("atoll_view_right")
	for _i in range(300):
		scene.call("_update_camera", 1.0 / 30.0)
	Input.action_release("atoll_view_right")
	assert(is_equal_approx(float(scene.get("_target_orbit_yaw")), -float(scene.get("CAMERA_ORBIT_LIMIT"))), "orbit clamps at the designed limit")
	Input.action_press("atoll_view_left")
	for _i in range(500):
		scene.call("_update_camera", 1.0 / 30.0)
	Input.action_release("atoll_view_left")
	assert(is_equal_approx(float(scene.get("_target_orbit_yaw")), float(scene.get("CAMERA_ORBIT_LIMIT"))), "left orbit clamps symmetrically")
	assert(camera.position.distance_to((scene.get("_camera_target") as Vector3)) > 24.0, "base camera distance leaves room for HUD at 640x360")

	# Mouse wheel adjusts FOV within the documented zoom range.
	scene.set("_target_fov", float(scene.get("CAMERA_BASE_FOV")))
	scene.set("_orbit_yaw", 0.0)
	scene.set("_target_orbit_yaw", 0.0)
	camera.fov = float(scene.get("CAMERA_BASE_FOV"))
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	scene.call("_unhandled_input", wheel_up)
	assert(is_equal_approx(float(scene.get("_target_fov")), 25.75), "wheel up steps FOV inward")
	for _i in range(36):
		scene.call("_update_camera", 1.0 / 60.0)
	assert(camera.fov < 26.5 and camera.fov >= float(scene.get("CAMERA_MIN_FOV")), "zoom eases smoothly toward the closer target")
	var wheel_down := InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down.pressed = true
	for _i in range(24):
		scene.call("_unhandled_input", wheel_down)
	assert(is_equal_approx(float(scene.get("_target_fov")), float(scene.get("CAMERA_MAX_FOV"))), "wheel down clamps at max FOV")
	for _i in range(180):
		scene.call("_update_camera", 1.0 / 60.0)
	assert(camera.fov > 33.0 and camera.fov <= float(scene.get("CAMERA_MAX_FOV")) + 0.001, "zoom-back eases within limits")
	# Released wheel events and capture mode are ignored.
	wheel_down.pressed = false
	scene.call("_unhandled_input", wheel_down)
	assert(is_equal_approx(float(scene.get("_target_fov")), float(scene.get("CAMERA_MAX_FOV"))), "released wheel does nothing")

	print("ATOLL_SMOKE_TEST_OK meshes=", scene.get("mesh_instances"),
		" triangles=", scene.get("triangles_drawn"),
		" fronds=", fronds.size(), " max_sway=", snappedf(max_sway, 0.000001),
		" materials=", materials.size(), " destinations=", destinations.size(),
		" orbit_clamp=true wheel_zoom=true loop_seamless=true")
	quit(0)
