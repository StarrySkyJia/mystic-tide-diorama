extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := load("res://scenes/main.tscn").instantiate() as Node3D
	root.add_child(scene)
	await process_frame
	var island := scene.get_node("OptimizedMysticIsland") as Node3D
	var boat := scene.get_node("OptimizedMysticBoat") as Node3D
	print("=== ISLAND MESH BOUNDS ===")
	_print_meshes(island)
	print("=== BOAT MESH BOUNDS ===")
	_print_meshes(boat)
	var portal := scene.get_node("PixelPortalCore") as MeshInstance3D
	print("PORTAL position=", portal.position, " rotation=", portal.rotation_degrees, " size=", (portal.mesh as QuadMesh).size)
	quit()


func _print_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		var local_box := instance.mesh.get_aabb()
		var global_box := instance.global_transform * local_box
		print(instance.name,
			" local_pos=", local_box.position,
			" local_size=", local_box.size,
			" global_pos=", global_box.position,
			" global_size=", global_box.size,
			" rotation=", instance.global_rotation_degrees,
			" scale=", instance.global_scale)
	for child in node.get_children():
		_print_meshes(child)
