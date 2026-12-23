extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := load("res://scenes/church.tscn").instantiate() as Node3D
	root.add_child(scene)
	await process_frame
	await process_frame
	var facade := scene.get_node("OptimizedChurchRuins/GothicFacade") as MeshInstance3D
	var box := facade.global_transform * facade.mesh.get_aabb()
	print("FACADE global_pos=", box.position, " size=", box.size, " end=", box.end)
	print("FACADE local_aabb=", facade.mesh.get_aabb())
	print("FACADE global_basis=", facade.global_transform.basis)
	var cam := scene.get_node("DioramaCamera45") as Camera3D
	print("CAMERA pos=", cam.global_position, " basis_z=", cam.global_basis.z)
	for pixel in [Vector2(200.8, 128.2), Vector2(200.0, 128.0), Vector2(201.0, 128.5)]:
		var ray_origin := cam.project_ray_origin(pixel)
		var ray_dir := cam.project_ray_normal(pixel)
		var plane_x := -0.965
		var hit := ray_origin + ray_dir * ((plane_x - ray_origin.x) / ray_dir.x)
		print("ROSE_RAY pixel=", pixel, " origin=", ray_origin, " dir=", ray_dir, " hit_x_plane=", hit, " reproject=", cam.unproject_position(hit))
	for label in ["center", "min", "max"]:
		var p := box.get_center()
		if label == "min":
			p = box.position
		elif label == "max":
			p = box.end
		print("PROJECT ", label, " world=", p, " screen=", cam.unproject_position(p))
	# Candidate points on the front of the facade for locating the rose window.
	for y in [5.0, 5.5, 6.0, 6.5, 7.0, 7.5]:
		for x in [-2.9, -2.6, -2.3, -2.0, -1.7]:
			var p := Vector3(x, y, 0.0)
			print("P ", p, " -> ", cam.unproject_position(p))
	var rootnode := scene.get_node("OptimizedChurchRuins")
	for name in ["AngelStatue", "SeaweedA", "SeaweedB", "SeaweedC", "SeaweedD", "SeaweedE", "JellyfishA", "JellyfishB", "JellyfishC", "JellyfishD", "JellyfishE"]:
		var m := rootnode.find_child(name, true, false) as MeshInstance3D
		if m:
			var gb := m.global_transform * m.mesh.get_aabb()
			print("PART ", name, " pos=", gb.position, " size=", gb.size, " screen_center=", cam.unproject_position(gb.get_center()))
	var boat := scene.get_node("OptimizedMysticBoat") as Node3D
	print("BOAT pos=", boat.global_position, " screen=", cam.unproject_position(boat.global_position))
	quit()
