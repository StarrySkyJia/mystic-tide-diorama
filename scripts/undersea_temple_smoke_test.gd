extends SceneTree

## Asset, material, camera and shared-navigation regression for scene_c.


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(35.0).timeout.connect(func():
		push_error("UNDERSEA_TEMPLE_SMOKE_TIMEOUT")
		quit(1)
	)
	var packed := load("res://scenes/undersea_temple.tscn") as PackedScene
	assert(packed != null, "fourth scene loads")
	var scene := packed.instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	for i in range(12):
		await process_frame
	var temple := scene.get("temple_root") as Node3D
	assert(temple != null, "optimized scene_c root is instantiated")
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(temple, meshes)
	assert(meshes.size() == 21, "all authored statue/altar/prop parts are preserved")
	var triangles := 0
	var materials_complete := true
	var textures_within_budget := true
	for instance in meshes:
		triangles += instance.mesh.get_faces().size() / 3
		for surface in range(instance.mesh.get_surface_count()):
			var material := instance.get_active_material(surface) as StandardMaterial3D
			materials_complete = materials_complete and material != null and material.albedo_texture != null
			if material and material.albedo_texture:
				textures_within_budget = textures_within_budget and material.albedo_texture.get_width() <= 256
	assert(materials_complete, "every optimized surface has its limited BaseColor")
	assert(textures_within_budget, "all imported BaseColor maps are at most 256px")
	assert(triangles > 5000 and triangles < 60000, "low-poly budget is respected")
	var switcher := scene.get_node_or_null("SceneSwitcher")
	assert(switcher != null and switcher.get("current_scene_id") == "temple", "fourth scene owns its navigation state")
	for button_name in ["IslandButton", "ChurchButton", "ExteriorButton", "TempleButton"]:
		assert(scene.find_child(button_name, true, false) is Button, button_name + " exists")
	assert((scene.find_child("TempleButton", true, false) as Button).disabled, "current temple button is highlighted")
	var travel := root.get_node_or_null("SceneTravel")
	assert(travel != null and travel.get("SCENES").has("temple"), "global ferry registers scene_c")
	var camera := scene.get("camera") as Camera3D
	assert(camera != null, "orbit camera exists")
	var sea := scene.get_node_or_null("UnderseaPixelWater") as MeshInstance3D
	assert(sea != null and sea.material_override is ShaderMaterial, "full-height sea block exists")
	var sea_material := sea.material_override as ShaderMaterial
	assert(sea_material.shader == load("res://shaders/undersea_full_sea.gdshader"), "the flooded temple uses the full-sea shader")
	var sea_geometry := sea.mesh as CylinderMesh
	var sea_level := 2.02
	var sea_floor := -0.06
	assert(is_equal_approx(sea.position.y + sea_geometry.height * 0.5, sea_level), "water surface reaches the authored tide line")
	assert(is_equal_approx(sea.position.y - sea_geometry.height * 0.5, sea_floor), "tide block closes at the temple floor")
	assert(is_equal_approx(float(sea_material.get_shader_parameter("river_level")), sea_level), "shader echo matches the closed sea top")
	var trident := temple.find_child("Trident", true, false) as MeshInstance3D
	var trident_bounds := trident.global_transform * trident.get_aabb()
	assert(trident_bounds.position.y < sea_level and trident_bounds.end.y > sea_level, "the sea covers the shaft below and leaves its fork above water")
	var yaw: float = camera.get("target_yaw")
	Input.action_press("view_rotate_right")
	for i in range(20):
		await process_frame
	Input.action_release("view_rotate_right")
	assert(absf(float(camera.get("target_yaw")) - yaw) > 0.1, "Q/E orbit still works")
	DirAccess.make_dir_recursive_absolute("res://render")
	if DisplayServer.get_name() != "headless":
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		assert(image.get_size() == Vector2i(640, 360), "16:9 native pixel resolution is preserved")
		image.save_png("res://render/undersea_temple_preview.png")
	print("UNDERSEA_TEMPLE_SMOKE_OK meshes=%d triangles=%d materials_complete=%s textures<=256=true full_sea_level=%.2f orbit=true ui=4" % [meshes.size(), triangles, str(materials_complete), sea_level])
	quit(0)


func _collect_meshes(node: Node, output: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		output.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child, output)
