extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(15.0).timeout.connect(func():
		push_error("MYSTIC_SCENE_TEST_TIMEOUT")
		quit(1)
	)
	var packed := load("res://scenes/main.tscn") as PackedScene
	assert(packed != null)
	var scene := packed.instantiate() as Node3D
	root.add_child(scene)
	await process_frame
	await physics_frame
	var island := scene.get_node_or_null("OptimizedMysticIsland") as Node3D
	var boat := scene.get_node_or_null("OptimizedMysticBoat") as CharacterBody3D
	var portal := scene.get_node_or_null("PixelPortalCore") as MeshInstance3D
	var sea := scene.get_node_or_null("PixelSea") as MeshInstance3D
	var camera := scene.get_node_or_null("DioramaCamera45") as Camera3D
	assert(island != null and boat != null and portal != null and sea != null)
	assert(camera != null and camera.projection == Camera3D.PROJECTION_ORTHOGONAL)
	assert(int(ProjectSettings.get_setting("display/window/size/viewport_width")) == 640)
	assert(int(ProjectSettings.get_setting("display/window/size/viewport_height")) == 360)
	assert(_count_meshes(island) == 12)
	assert(_count_meshes(boat) == 2)
	assert(_count_static_bodies(island) == 12)
	assert(_count_collision_shapes(boat) >= 1)
	assert(portal.material_override is ShaderMaterial)
	assert(sea.material_override is ShaderMaterial)
	assert(sea.get_node_or_null("EndlessSeabed") is MeshInstance3D)
	var wave_lattice := sea.get_node_or_null("WaveLattice") as MeshInstance3D
	assert(wave_lattice != null and wave_lattice.mesh is PlaneMesh, "waves live on the endless world-space lattice")
	assert(int((wave_lattice.mesh as PlaneMesh).subdivide_width) == 191)
	assert(sea.get_node_or_null("OceanFoamTrail") is MultiMeshInstance3D)
	assert(sea.get_node_or_null("BoatHydrodynamicWake") == null, "boat waves belong to the water surface")
	var ripple_data: PackedVector4Array = sea.get("_ripple_data")
	# The pool size is read from the script constant so the assertion cannot
	# drift when the ripple budget changes.
	var expected_ripples: int = (sea.get_script() as Script).get_script_constant_map()["MAX_RIPPLES"]
	assert(ripple_data.size() == expected_ripples, "water exposes a fixed wave-source pool")
	var ripple_point := Vector3(6.45, 1.12, 0.20)
	var calm_height: float = sea.call("sample_height", ripple_point)
	sea.call("emit_ripple", Vector3(6.10, 1.12, 0.20), 1.0, 0.80)
	await create_timer(0.20).timeout
	var disturbed_height: float = sea.call("sample_height", ripple_point)
	assert(absf(disturbed_height - calm_height) > 0.00001, "ripples displace the sampled water surface")
	assert(is_equal_approx((sea.call("sample_normal", ripple_point) as Vector3).length(), 1.0))
	var click_slot_before := int(sea.get("_next_ripple"))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = camera.unproject_position(Vector3(7.50, 1.12, 2.50))
	sea.call("_unhandled_input", click)
	assert(int(sea.get("_next_ripple")) != click_slot_before, "clicking open water creates a ripple")

	# Portal plane must follow the arch's YZ opening and sit on its computed base.
	var quad := portal.mesh as QuadMesh
	var arch_bounds: AABB = portal.get_meta("arch_bounds")
	var opening_bottom := float(portal.get_meta("opening_bottom"))
	assert(portal.global_transform.basis.z.normalized().dot(Vector3.RIGHT) > 0.99)
	assert(absf(portal.position.y - quad.size.y * 0.5 - opening_bottom) < 0.001)
	assert(portal.position.y + quad.size.y * 0.5 < arch_bounds.position.y + arch_bounds.size.y)

	# Boat bobbing belongs to the visual child, not the CharacterBody3D.
	var visual := boat.get_node("BoatVisual") as Node3D
	assert(is_equal_approx(absf(wrapf(visual.rotation.y, -PI, PI)), PI), "visual boat is turned end-for-end")
	assert(visual.global_transform.basis.z.normalized().dot(-boat.global_transform.basis.z.normalized()) > 0.85, "imported prow faces steering forward direction")
	assert(bool(boat.get("navigate_unbounded")), "sailing is not clipped to a finite ellipse")
	var original_visual_y := visual.position.y
	var original_body_y := boat.position.y
	var max_bob := 0.0
	for sample in range(20):
		await create_timer(0.025).timeout
		max_bob = maxf(max_bob, absf(visual.position.y - original_visual_y))
	assert(max_bob > 0.001, "boat visual rides the continuous swell instead of sitting flat")
	assert(is_equal_approx(boat.position.y, original_body_y))

	# Put a controlled wall ahead of the real convex hull and verify that
	# move_and_slide stops the boat instead of allowing it to pass through.
	boat.position = Vector3(6.10, 1.23, 0.20)
	boat.rotation = Vector3(0.0, PI + 0.35, 0.0)
	boat.call("reset_motion")
	await physics_frame
	var wall := StaticBody3D.new()
	wall.name = "BoatCollisionTestWall"
	wall.collision_layer = 1
	wall.collision_mask = 0
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(5.0, 4.0, 0.35)
	wall_shape.shape = wall_box
	wall.add_child(wall_shape)
	scene.add_child(wall)
	wall.global_position = boat.global_position - boat.global_transform.basis.z * 2.0
	wall.global_rotation = Vector3(0.0, boat.rotation.y, 0.0)
	await physics_frame
	Input.action_press("boat_forward")
	await create_timer(0.90).timeout
	Input.action_release("boat_forward")
	var boat_in_wall_space := wall.to_local(boat.global_position)
	assert(boat_in_wall_space.z > 0.40)
	assert(boat.get_slide_collision_count() > 0)
	wall.queue_free()
	await process_frame

	# Drive into the actual island mesh as an end-to-end collision check.
	boat.position = Vector3(6.10, 1.23, 1.50)
	boat.rotation = Vector3(0.0, PI * 0.5, 0.0)
	boat.call("reset_motion")
	await physics_frame
	Input.action_press("boat_forward")
	var island_contact := false
	for frame in range(120):
		await physics_frame
		if boat.get_slide_collision_count() > 0:
			island_contact = true
	Input.action_release("boat_forward")
	assert(boat.position.x > 0.75)
	assert(island_contact)
	var island_stop_x := boat.position.x

	# Verify ordinary forward travel after removing the test wall.
	boat.position = Vector3(6.10, 1.23, 0.20)
	boat.rotation = Vector3(0.0, PI + 0.35, 0.0)
	boat.call("reset_motion")
	await physics_frame
	var boat_start := boat.position
	var wake_slot_before := int(sea.get("_next_ripple"))
	Input.action_press("boat_forward")
	await create_timer(0.45).timeout
	Input.action_release("boat_forward")
	var distance := Vector2(boat.position.x - boat_start.x, boat.position.z - boat_start.z).length()
	assert(distance > 0.20)
	assert(int(sea.get("_next_ripple")) != wake_slot_before, "ordinary sailing injects persistent wave sources")
	var active_sources := 0
	for source in ripple_data:
		if source.z >= 0.0 and source.w > 0.0:
			active_sources += 1
	assert(active_sources >= 1, "sailing injects live wave sources")
	# The trail emits matched ribbon quads per 0.055 m of travel (trailing
	# _cursor is an implementation detail), so assert the live summary instead:
	# the distance assertion above guarantees at least three pairs on both sides.
	var wake: Dictionary = (sea.get("_foam") as MultiMeshInstance3D).call("get_wake_summary")
	assert(int(wake["left_quads"]) >= 2 and int(wake["right_quads"]) >= 2, "sailing emits geometric foam flecks")
	var hull: Vector3 = sea.call("sample_hull", boat.global_position, boat.global_transform.basis)
	assert(absf(hull.y) + absf(hull.z) > 0.00001, "wave field drives hull pitch and roll")

	# Q/E actions rotate the actual camera around the fixed diorama target.
	var camera_start := camera.global_position
	Input.action_press("view_rotate_right")
	await create_timer(0.35).timeout
	Input.action_release("view_rotate_right")
	assert(camera.global_position.distance_to(camera_start) > 1.0)
	var size_before_zoom := camera.size
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	camera.call("_unhandled_input", wheel)
	await create_timer(0.25).timeout
	assert(camera.size < size_before_zoom - 0.25, "wheel up zooms into the diorama")

	var controls := scene.find_child("WaterColorControls", true, false) as PanelContainer
	assert(controls != null, "live water color controls exist")
	var shallow_picker := controls.find_child("ShallowColorPicker", true, false) as ColorPickerButton
	var deep_picker := controls.find_child("DeepColorPicker", true, false) as ColorPickerButton
	var test_shallow := Color("63ddec")
	var test_deep := Color("334f9c")
	shallow_picker.color_changed.emit(test_shallow)
	deep_picker.color_changed.emit(test_deep)
	assert(sea.get("shallow_color") == test_shallow and sea.get("deep_color") == test_deep)
	var sea_material := sea.material_override as ShaderMaterial
	assert(sea_material.get_shader_parameter("shallow_color") == test_shallow)
	assert(sea_material.get_shader_parameter("deep_color") == test_deep)

	# Sail well beyond every former boundary and confirm that both the floating
	# lattice and its soft-leash camera continue to accompany the boat.
	var camera_target_before := camera.get("orbit_target") as Vector3
	boat.position = Vector3(30.40, 1.23, -7.20)
	boat.rotation = Vector3(0.0, -PI * 0.5, 0.0)
	boat.call("reset_motion")
	await physics_frame
	Input.action_press("boat_forward")
	await create_timer(1.20).timeout
	Input.action_release("boat_forward")
	var far_sail_x := boat.position.x
	assert(far_sail_x > 31.70, "boat continues under power far beyond the former boundary")
	var camera_target_after := camera.get("orbit_target") as Vector3
	assert(camera_target_after.x > camera_target_before.x + 4.0, "camera gently follows the boat into open water")
	var lattice_center := sea.get("_surface_center") as Vector2
	assert(absf(lattice_center.x - boat.position.x) <= 0.375 and absf(lattice_center.y - boat.position.z) <= 0.375, "wave lattice follows on a whole-cell world grid")
	boat.call("reset_motion")

	var total := _count_meshes(scene)
	print("MYSTIC_SCENE_TEST_OK meshes=", total,
		" island=12 boat=2 static_colliders=12 boat_hull_collision=true",
		" boat_distance=", snappedf(distance, 0.001),
		" collision_stop_z=", snappedf(boat_in_wall_space.z, 0.001),
		" island_stop_x=", snappedf(island_stop_x, 0.001),
		" camera_orbit=true camera_follow=true wheel_zoom=true water_color_ui=true portal_aligned=true continuous_water=true active_sources=", active_sources, " buoyancy=true click_ripple=true facing_forward=true far_sail_x=", snappedf(far_sail_x, 0.01), " lattice_center=", lattice_center, " aspect=16:9")
	quit(0)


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
