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
	# Sun-direction control panel: sliders drive light basis + shader uniforms live.
	var az_slider := scene.get("sun_azimuth_slider") as HSlider
	var strength_slider := scene.get("sun_strength_slider") as HSlider
	var sun_toggle := scene.get("sun_toggle_button") as Button
	var sun_body := scene.get("sun_panel_body") as Control
	var reset_btn := scene.find_child("SunResetButton", true, false) as Button
	assert(az_slider != null and strength_slider != null and sun_toggle != null, "sun direction sliders and toggle exist")
	az_slider.value = 140.0
	assert(is_equal_approx(float(scene.get("sun_azimuth_deg")), 140.0), "dragging azimuth slider updates sun azimuth state")
	var sun := scene.get_node_or_null("FilteredSurfaceKey") as DirectionalLight3D
	assert(sun != null and sun.shadow_enabled, "surface sun casts real-time shadows")
	var az_rad := deg_to_rad(140.0)
	var el_rad := deg_to_rad(float(scene.get("sun_elevation_deg")))
	var expected_to_sun := Vector3(cos(az_rad) * cos(el_rad), sin(el_rad), -sin(az_rad) * cos(el_rad)).normalized()
	assert(sun.basis.z.normalized().dot(expected_to_sun) > 0.999, "sun light basis tracks azimuth slider")
	# Projected water shadows follow the same live sun vector as the 3D light.
	var shadow_rig: Variant = scene.get("sun_shadow_rig")
	assert(shadow_rig != null and (shadow_rig.casters_root as Node3D).get_child_count() == (scene.get("reflection_rig").proxies as Array).size(), "sun shadow rig mirrors every above-water temple prop")
	assert((camera.cull_mask & 64) == 0, "shadow-caster-only layer 7 is masked out of main camera")
	assert(bool(sea_material.get_shader_parameter("sun_shadow_enabled")), "projected sun shadow map drives the lagoon shader")
	var sun_shadow_tex: Texture2D = sea_material.get_shader_parameter("sun_shadow_texture") as Texture2D
	assert(sun_shadow_tex != null and sun_shadow_tex.get_size() == Vector2(1024, 1024), "1024px projected shadow map is bound to the water")
	var caster_mat: ShaderMaterial = shadow_rig.caster_material as ShaderMaterial
	assert(caster_mat != null and caster_mat.shader == load("res://shaders/undersea_sun_shadow_caster.gdshader"), "temple silhouette caster shader is active")
	var casters: Node3D = shadow_rig.casters_root as Node3D
	for caster in casters.get_children():
		assert((caster as MeshInstance3D).layers == 64 and (caster as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "shadow duplicates live only on the projection layer")
	var slope_at_140: Vector2 = caster_mat.get_shader_parameter("sun_slope")
	assert(slope_at_140.is_equal_approx(Vector2(expected_to_sun.x, expected_to_sun.z) / expected_to_sun.y), "projected shadow direction tracks azimuth slider")
	strength_slider.value = 40.0
	assert(absf(sun.shadow_opacity - 0.4) < 0.01, "shadow strength slider adjusts shadow opacity")
	assert(absf(float(sea_material.get_shader_parameter("cast_shadow_strength")) - 0.4) < 0.01, "shadow strength slider also fades the water cast shadow")
	sun_toggle.pressed.emit()
	assert(not sun_body.visible, "sun toggle button collapses sliders")
	sun_toggle.pressed.emit()
	assert(sun_body.visible, "sun toggle button expands sliders again")
	reset_btn.pressed.emit()
	assert(is_equal_approx(float(scene.get("sun_azimuth_deg")), float(scene.get("DEFAULT_SUN_AZIMUTH"))), "reset button restores default azimuth")
	assert(absf(sun.shadow_opacity - 1.0) < 0.01, "reset button restores full shadow opacity")
	assert(absf(float(sea_material.get_shader_parameter("cast_shadow_strength")) - 1.0) < 0.01, "reset button restores full water cast shadow")
	var slope_after_reset: Vector2 = caster_mat.get_shader_parameter("sun_slope")
	assert(not slope_after_reset.is_equal_approx(slope_at_140), "reset button re-aims the projected shadow map")
	var yaw: float = camera.get("target_yaw")
	assert(sun != null and sun.shadow_enabled, "surface sun casts real-time shadows")
	assert(sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL, "orthographic shadow frustum keeps pixel shadows crisp")
	assert(sea.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "water receives shadows without casting on itself")
	assert(trident.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "temple props cast shadows")
	assert(bool(sea_material.get_shader_parameter("reflection_enabled")), "planar water reflection is enabled")
	var rig: Variant = scene.get("reflection_rig")
	assert(rig != null and (rig.proxies as Array).size() > 0, "reflection rig tracks above-water props")
	assert((camera.cull_mask & 32768) == 0, "reflection-only layer 16 is masked out of main camera")
	var matrix_before: Transform3D = sea_material.get_shader_parameter("reflection_matrix")
	Input.action_press("view_rotate_right")
	for i in range(20):
		await process_frame
	Input.action_release("view_rotate_right")
	assert(absf(float(camera.get("target_yaw")) - yaw) > 0.1, "Q/E orbit still works")
	var matrix_after: Transform3D = sea_material.get_shader_parameter("reflection_matrix")
	assert(not matrix_before.is_equal_approx(matrix_after), "reflection projection tracks orbiting camera")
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
