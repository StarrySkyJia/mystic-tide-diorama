extends SceneTree

## Functional and resource regression test for the independent exterior scene.


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(20.0).timeout.connect(func():
		push_error("CHURCH_EXTERIOR_SMOKE_TIMEOUT")
		quit(1)
	)
	var packed := load("res://scenes/church_exterior.tscn") as PackedScene
	assert(packed != null, "independent exterior scene loads")
	var scene := packed.instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	await process_frame
	await physics_frame
	var asset := scene.get_node_or_null("ChurchExteriorAsset") as Node3D
	var camera := scene.get_node_or_null("ExteriorCamera") as Camera3D
	var facade := scene.find_child("Facade", true, false) as MeshInstance3D
	var sea := scene.get_node_or_null("ExteriorPixelWater") as MeshInstance3D
	var tide := scene.get_node_or_null("ExteriorTideVolume") as MeshInstance3D
	var fog := scene.find_child("ExteriorHeightFog", true, false) as MeshInstance3D
	var boat := scene.get("boat_root") as CharacterBody3D
	assert(asset != null and camera != null and facade != null and sea != null, "asset, camera, facade and water exist")
	assert(boat != null and fog != null, "drivable boat and atmospheric fog exist")
	assert(scene.get("mist_banks") == null, "old billboard mist banks have been removed")
	assert(scene.find_child("RoseWindowGlass", true, false) == null, "no procedural replacement rose window")
	assert(facade.material_override is ShaderMaterial, "source stained glass uses semantic glow")
	assert(sea.material_override is ShaderMaterial, "pixel water shader active")
	assert(tide != null and tide.material_override is ShaderMaterial, "translucent tide volume is present")
	assert(absf(float(tide.call("get_depth")) - 3.40) < 0.001, "tide column extends from raised surface to deep floor")
	var tide_material := tide.material_override as ShaderMaterial
	assert(tide_material.shader.resource_path == "res://shaders/exterior_tide_volume.gdshader", "depth column uses its own noise-tide shader")
	assert(float(tide_material.get_shader_parameter("top_opacity")) < 0.8, "surface lets the drowned masonry show through")
	assert(sea.water_level > 1.5 and boat.global_position.y > sea.water_level, "boat spawn follows the raised tide")
	var mesh_count := _count_meshes(asset)
	var triangle_count := _count_triangles(asset)
	var null_materials := _null_material_paths(scene)
	assert(mesh_count == 19, "exactly 19 independently optimized source parts")
	assert(triangle_count == 10247, "geometry report matches runtime mesh data")
	assert(null_materials.is_empty(), "every rendered surface has a material: " + str(null_materials))
	assert(scene.get("jellies").size() == 5, "five source jellyfish retained")
	assert(scene.get("motes").size() == 16, "sparse glass dust")
	var jelly := scene.get("jellies")[0]["node"] as MeshInstance3D
	var original_y := jelly.position.y
	await create_timer(0.30).timeout
	assert(absf(jelly.position.y - original_y) > 0.0005, "jellyfish animation runs")
	var camera_start := camera.global_position
	Input.action_press("view_rotate_right")
	await create_timer(0.30).timeout
	Input.action_release("view_rotate_right")
	assert(camera.global_position.distance_to(camera_start) > 0.5, "Q/E orbit input works")
	var boat_start := boat.global_position
	Input.action_press("boat_forward")
	await create_timer(0.35).timeout
	Input.action_release("boat_forward")
	assert(boat.global_position.distance_to(boat_start) > 0.12, "WASD moves the exterior sailboat")
	assert(float(boat.get("speed")) > 0.2, "exterior steering runs the shared boat controller")
	print("CHURCH_EXTERIOR_SMOKE_OK meshes=", mesh_count, " triangles=", triangle_count,
		" materials_complete=true source_rose_window=true jellies=5 orbit=true boat=true fog=true")
	current_scene = null
	scene.queue_free()
	await process_frame
	await process_frame
	quit(0)


func _count_meshes(node: Node) -> int:
	var count := 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		count += _count_meshes(child)
	return count


func _count_triangles(node: Node) -> int:
	var count := 0
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		if instance.mesh:
			count += instance.mesh.get_faces().size() / 3
	for child in node.get_children():
		count += _count_triangles(child)
	return count


func _null_material_paths(node: Node) -> Array[String]:
	var missing: Array[String] = []
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		if instance.mesh:
			for surface in range(instance.mesh.get_surface_count()):
				if instance.get_active_material(surface) == null:
					missing.append(str(instance.get_path()) + ":" + str(surface))
	for child in node.get_children():
		missing.append_array(_null_material_paths(child))
	return missing
