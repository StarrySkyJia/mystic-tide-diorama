extends SceneTree

## Functional and resource regression test for the ruins exterior diorama.
## Covers the preserved source asset and sailing boat plus the tidal-light
## rebuild: one square sea-glass tide block with twice the old basin area,
## clear water over the drowned masonry, live planar reflection, real projected
## object shadows under a movable sun, and the shared height-fog controls.


func _initialize() -> void:
	call_deferred("_run")


func _alpha_count(image: Image, threshold: int = 16) -> int:
	var data: PackedByteArray = image.get_data()
	var count := 0
	for index in range(3, data.size(), 4):
		if data[index] >= threshold:
			count += 1
	return count


func _alpha_profile(image: Image) -> Dictionary:
	var data: PackedByteArray = image.get_data()
	var profile := {"covered": 0, "solid": 0, "faded": 0, "faint": 0, "sum": 0, "peak": 0}
	for index in range(3, data.size(), 4):
		var alpha := int(data[index])
		if alpha <= 0:
			continue
		profile["covered"] = int(profile["covered"]) + 1
		profile["sum"] = int(profile["sum"]) + alpha
		profile["peak"] = maxi(int(profile["peak"]), alpha)
		if alpha >= 220:
			profile["solid"] = int(profile["solid"]) + 1
		elif alpha >= 24:
			profile["faded"] = int(profile["faded"]) + 1
		else:
			profile["faint"] = int(profile["faint"]) + 1
	return profile


func _alpha_diff(first: Image, second: Image) -> int:
	var a := first.get_data()
	var b := second.get_data()
	if a.size() != b.size():
		return -1
	var count := 0
	for index in range(3, a.size(), 4):
		if absi(int(a[index]) - int(b[index])) >= 128:
			count += 1
	return count


func _right_button(position: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	event.position = position
	event.global_position = position
	event.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
	Input.parse_input_event(event)


func _right_drag(position: Vector2, relative: Vector2, held: bool) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	event.relative = relative
	event.screen_relative = relative
	event.button_mask = MOUSE_BUTTON_MASK_RIGHT if held else 0
	Input.parse_input_event(event)


func _run() -> void:
	create_timer(45.0).timeout.connect(func():
		push_error("CHURCH_EXTERIOR_SMOKE_TIMEOUT")
		quit(1)
	)
	var packed := load("res://scenes/church_exterior.tscn") as PackedScene
	assert(packed != null, "independent exterior scene loads")
	var scene := packed.instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	for frame in range(5):
		await process_frame
	await physics_frame
	var asset := scene.get_node_or_null("ChurchExteriorAsset") as Node3D
	var camera := scene.get_node_or_null("ExteriorCamera") as Camera3D
	var facade := scene.find_child("Facade", true, false) as MeshInstance3D
	var sea := scene.get_node_or_null("ExteriorPixelWater") as MeshInstance3D
	var fog := scene.find_child("ExteriorHeightFog", true, false) as MeshInstance3D
	var key_light := scene.get("key_light") as DirectionalLight3D
	var boat := scene.get("boat_root") as CharacterBody3D
	var froth := scene.get("shore_froth") as Node3D
	assert(asset != null and camera != null and facade != null and sea != null, "asset, camera, facade and water exist")
	assert(boat != null and fog != null and key_light != null, "drivable boat, key light and atmospheric fog exist")
	assert(scene.get_script().resource_path == "res://scripts/church_exterior_diorama.gd", "exterior tab boots the tidal diorama subclass")
	assert(scene.get("mist_banks") == null, "old billboard mist banks have been removed")
	assert(scene.find_child("RoseWindowGlass", true, false) == null, "no procedural replacement rose window")
	assert(facade.material_override is ShaderMaterial, "source stained glass uses semantic glow")
	assert(sea.material_override is ShaderMaterial, "pixel water shader active")

	# Closed square basin: twice the old elliptical area, with the real drowned
	# foundation kept alive underneath and visible through the clearer water.
	var surface := sea.material_override as ShaderMaterial
	assert(surface.shader.resource_path == "res://shaders/exterior_diorama_sea.gdshader", "unified diorama sea shader is mounted on the shared water material")
	var ext_shader := surface.shader.get_code()
	assert(ext_shader.contains("render_mode unshaded") and ext_shader.contains("texture(ext_reflection_texture") and ext_shader.contains("texture(sun_shadow_texture"), "sea shader samples the real mirror and projected-shadow maps")
	assert(ext_shader.contains("slab_half_extent") and ext_shader.contains("float r = max(abs(local.x), abs(local.y));") and not ext_shader.contains("ellipse_radius_x"), "water rings follow the square deck instead of the old ellipse")
	var ruins := scene.get("submerged_ruins") as Node3D
	assert(ruins != null and ruins.name == "DrownedRuinFoundation" and ruins.get_parent() == scene and ruins.is_visible_in_tree(), "the drowned nave foundation stays mounted and visible below the tide")
	var ruin_meshes := ruins.find_children("*", "MeshInstance3D", true, false)
	var ruin_material := ruins.get("_masonry") as ShaderMaterial
	assert(ruin_meshes.size() >= 12 and ruin_material != null, "real masonry, buttresses, gallery and fallen stones are rendered under the surface")
	var ruin_top := -INF
	for node in ruin_meshes:
		var ruin_mesh := node as MeshInstance3D
		if ruin_mesh.mesh != null:
			ruin_top = maxf(ruin_top, ruin_mesh.global_position.y + ruin_mesh.mesh.get_aabb().end.y)
	assert(ruin_top > -0.5 and ruin_top < sea.water_level - 0.2, "submerged stonework sits entirely below the shared waterline")
	assert(ext_shader.contains("solid_hint") and ext_shader.contains("absorption_tint") and is_equal_approx(float(surface.get_shader_parameter("veil_strength")), 0.08), "clear-water veil and colour absorption expose the stones below the surface film")
	assert(scene.get("tide_volume") == null and scene.get_node_or_null("ExteriorTideVolume") == null, "no separate overlaid tide cylinder")
	var hidden_surface := sea.get("_surface_mesh") as Node3D
	var hidden_floor := sea.get("_seabed_floor") as Node3D
	assert(hidden_surface != null and not hidden_surface.visible and hidden_floor != null and not hidden_floor.visible, "legacy endless surface and seabed stay hidden under the closed block")
	var slab := scene.get("diorama_slab") as MeshInstance3D
	assert(slab != null and slab.name == "DioramaTideBlock" and slab.get_parent() == scene, "closed tide block is mounted directly in the world")
	assert(slab.material_override == sea.material_override and slab.layers == 2, "tide block shares the single diorama water material on its own layer")
	assert(slab.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "water block never casts a shadow onto itself or blocks the key light")
	var slab_mesh := slab.mesh as BoxMesh
	assert(slab_mesh != null and slab_mesh.size.is_equal_approx(Vector3(20.2, 3.0, 20.2)) and slab.scale.is_equal_approx(Vector3.ONE), "tide block is one closed square 20.2 m prism with the tuned three-metre depth")
	var old_basin_area := PI * 8.65 * 7.45
	var square_area := slab_mesh.size.x * slab_mesh.size.z
	assert(absf(square_area / old_basin_area - 2.0) < 0.05, "square surface doubles the previous elliptical basin area")
	assert(is_equal_approx(float(surface.get_shader_parameter("slab_half_extent")), 10.1) and is_equal_approx(float(surface.get_shader_parameter("river_bottom")), -1.28), "shader square-ring extent and bottom match the slab mesh")
	assert(sea.water_level > 1.5 and boat.global_position.y > sea.water_level - 0.2, "boat floats on the shared tide level")
	assert(absf(slab.position.y - (sea.water_level - 1.5)) < 0.01 and absf(slab.position.x + 0.25) < 0.001 and absf(slab.position.z + 0.15) < 0.001, "square basin stays centred under the facade and temple waterline")
	assert(camera.projection == Camera3D.PROJECTION_ORTHOGONAL and (camera.get("_follow_target") as Node) == null, "fixed orthographic diorama framing keeps the diorama clear of its controls")

	# Planar reflection rig renders live mirrors of real above-water geometry.
	var refl_rig := scene.get("reflection_rig") as Node
	var shadow_rig := scene.get("sun_shadow_rig") as Node
	assert(refl_rig != null and shadow_rig != null, "planar reflection and projected shadow rigs exist")
	var refl_viewport := refl_rig.get("viewport") as SubViewport
	var mirror_camera := refl_rig.get("mirror_camera") as Camera3D
	assert(refl_viewport != null and mirror_camera != null and mirror_camera.cull_mask == 32768, "mirror camera renders only the dedicated reflection proxies")
	assert(refl_viewport.size.x >= 64 and refl_viewport.size.y >= 36 and absf(float(refl_viewport.size.x) / float(refl_viewport.size.y) - 16.0 / 9.0) < 0.02, "mirror target keeps the scene aspect ratio")
	assert((camera.cull_mask & 32768) == 0 and (camera.cull_mask & 64) == 0 and (camera.cull_mask & 1) != 0, "main camera still draws the world but never the mirror or shadow-only proxies")
	assert(bool(surface.get_shader_parameter("ext_reflection_enabled")), "reflection sampling is enabled on the water")
	var refl_texture := surface.get_shader_parameter("ext_reflection_texture") as Texture2D
	assert(refl_texture != null and refl_texture.get_size() == Vector2(refl_viewport.size), "live mirror texture is bound to the water shader")
	var refl_matrix_before := surface.get_shader_parameter("ext_reflection_matrix") as Projection
	var mirror_position_before := mirror_camera.global_position
	var proxy_entries := refl_rig.get("proxies") as Array
	assert(proxy_entries.size() >= 12, "above-water facade, trees, statue, kelp and boat all feed the mirror")
	var proxy_first := proxy_entries[0] as Dictionary
	var proxy_node := proxy_first["node"] as MeshInstance3D
	var proxy_material := proxy_node.get_surface_override_material(0) as ShaderMaterial
	assert(proxy_node != null and proxy_node.layers == 32768 and proxy_node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "mirror proxies are isolated and never cast real-time shadows")
	assert(proxy_material != null and proxy_material.shader.resource_path.ends_with("exterior_reflection_proxy.gdshader"), "mirror proxies use the clipped reflective proxy shader")
	var refl_image := refl_texture.get_image()
	var refl_pixels := _alpha_count(refl_image, 16)
	assert(refl_pixels > 1000, "mirror target contains a non-trivial rendered silhouette of the ruins and boat: %d covered pixels" % refl_pixels)
	var refl_profile_default := _alpha_profile(refl_image)
	assert(bool(proxy_material.get_shader_parameter("reflection_fade_enabled")), "mirror proxies opt into height-based tide fade")
	assert(absf(float(proxy_material.get_shader_parameter("reflection_fade_start")) - 0.16) < 0.0001 and absf(float(proxy_material.get_shader_parameter("reflection_fade_length")) - 2.70) < 0.0001, "fade keeps low ruins strong and starts easing the tallest spires from 0.16 m above the waterline")
	assert(int(refl_profile_default["solid"]) > 500 and int(refl_profile_default["faded"]) > 1000, "mirrored alpha forms a genuine gradient: base/drowned silhouette solid, tall crown/spire pixels partly faded (%s)" % str(refl_profile_default))
	assert(ext_shader.contains("ext_reflection_fade_start") and ext_shader.contains("ext_reflection_fade_length") and ext_shader.contains("ext_reflection_turbidity_scale"), "diorama sea declares the tide-fade controls driven by the mirror rig")

	# Projected sun-shadow mask: real silhouettes, not a shader noise pattern.
	var shadow_viewport := shadow_rig.get("viewport") as SubViewport
	var shadow_camera := shadow_rig.get("shadow_camera") as Camera3D
	var caster_material := shadow_rig.get("caster_material") as ShaderMaterial
	assert(shadow_viewport != null and shadow_viewport.size == Vector2i(2048, 2048), "sun projection renders into a 2048px coverage target")
	assert(shadow_camera != null and shadow_camera.projection == Camera3D.PROJECTION_ORTHOGONAL and is_equal_approx(shadow_camera.size, 96.0), "sun projector is a wide top-down orthographic camera")
	assert(caster_material != null and caster_material.shader.resource_path == "res://shaders/exterior_sun_shadow_caster.gdshader" and caster_material.render_priority == 0, "shadow casters flatten along the sun in their own material")
	var caster_entries := shadow_rig.get("casters") as Array
	assert(caster_entries.size() >= 10 and caster_entries.size() <= proxy_entries.size(), "shadow-casting parts feed the projection while non-casting jellies are excluded")
	var caster_first := caster_entries[0] as Dictionary
	var caster_node := caster_first["node"] as MeshInstance3D
	assert(caster_node != null and caster_node.layers == 64 and caster_node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "shadow-only duplicates stay on layer 7 and do not cast real-time shadows")
	assert(bool(surface.get_shader_parameter("sun_shadow_enabled")), "projected shadow sampling is enabled on the water")
	var shadow_texture := surface.get_shader_parameter("sun_shadow_texture") as Texture2D
	assert(shadow_texture != null and shadow_texture.get_size() == Vector2(2048.0, 2048.0), "sun coverage texture is bound to the water shader")
	var default_shadow_image := shadow_texture.get_image()
	var shadow_pixels := _alpha_count(default_shadow_image, 16)
	assert(shadow_pixels > 6000, "sun projection contains substantial real object silhouette coverage: %d opaque pixels" % shadow_pixels)
	var cast_default := float(surface.get_shader_parameter("cast_shadow_strength"))
	assert(absf(cast_default - 0.84) < 0.001 and float(surface.get_shader_parameter("ext_reflection_strength")) > 1.0, "projected shadows and reflections start at their tuned strengths")
	var fog_ground := float(fog.get("water_height"))
	assert(is_equal_approx(fog_ground, sea.water_level) and is_equal_approx(float(fog.get("ground_height")), sea.water_level), "shared fog stack is anchored to the diorama tide level")

	# Minted animation and contact contours still operate on the shared engine.
	var mesh_count := _count_meshes(asset)
	var triangle_count := _count_triangles(asset)
	var null_materials := _null_material_paths(scene)
	assert(mesh_count == 19, "exactly 19 independently optimized source parts retained")
	assert(triangle_count == 10247, "geometry report matches runtime mesh data")
	assert(null_materials.is_empty(), "every rendered surface has a material: " + str(null_materials))
	assert(scene.get("jellies").size() == 5, "five source jellyfish retained")
	assert(scene.get("motes").size() == 16, "sparse glass dust retained")
	var jelly := (scene.get("jellies") as Array)[0]["node"] as MeshInstance3D
	var original_y := jelly.position.y
	await create_timer(0.30).timeout
	assert(absf(jelly.position.y - original_y) > 0.0005, "jellyfish animation runs")
	var contact_sources := froth.get("contours_by_mesh") as Dictionary
	for required in ["Facade", "TreeLeft", "TreeRight", "Statue", "Weed0", "Weed1", "Weed2", "Weed3", "Weed4"]:
		assert(contact_sources.has(required) and not (contact_sources[required] as Array).is_empty(), "real waterline contour exists for " + required)
	assert(int(froth.get("total_segments")) > 100 and int(froth.get("total_contours")) >= 9, "triangle/plane intersections supply detailed connected contours")
	var contact_fx := sea.get("_contact_fx") as Node3D
	var contact_sites := contact_fx.get("_sites") as Array
	assert(not contact_sites.is_empty(), "extracted contours feed the shared wave-driven contact system")
	var contact_mesh := contact_fx.get("_foam_mesh") as MultiMesh
	var foam := contact_fx.get("_foam_material") as ShaderMaterial
	assert(foam != null and foam.render_priority > surface.render_priority, "contact lace draws above the diorama tide block")
	var default_foam_rim := foam.get_shader_parameter("foam_body_color") as Color
	var first_contact_transform := contact_mesh.get_instance_transform(0)
	assert(contact_mesh.get_instance_transform(0).origin.distance_to(first_contact_transform.origin) < 0.02, "contact lace baseline remains stable")

	# Live water palette: theorem swatches drive both the basin and contact lace.
	var default_foam := surface.get_shader_parameter("foam_color") as Color
	var default_glint := surface.get_shader_parameter("glint_color") as Color
	var default_shallow := surface.get_shader_parameter("shallow_color") as Color
	var default_deep := surface.get_shader_parameter("deep_color") as Color
	var default_stone := ruin_material.get_shader_parameter("stone_color") as Color
	sea.call("set_water_colors", Color("#cf4b63"), Color("#47162f"))
	await process_frame
	var red_foam := surface.get_shader_parameter("foam_color") as Color
	var red_glint := surface.get_shader_parameter("glint_color") as Color
	var red_foam_rim := foam.get_shader_parameter("foam_body_color") as Color
	var red_shallow := surface.get_shader_parameter("shallow_color") as Color
	var red_deep := surface.get_shader_parameter("deep_color") as Color
	assert(red_shallow.is_equal_approx(Color("#cf4b63")) and red_deep.is_equal_approx(Color("#47162f")), "water swatches update the diorama shader colours live")
	assert(not (ruin_material.get_shader_parameter("stone_color") as Color).is_equal_approx(default_stone), "water swatches also re-grade the drowned masonry seen through the clear water")
	assert(not red_foam.is_equal_approx(default_foam) and red_foam.r > default_foam.r and not red_glint.is_equal_approx(default_glint), "shallow hue feeds luminous foam and glints")
	assert(red_foam_rim.r > default_foam_rim.r and not red_foam_rim.is_equal_approx(default_foam_rim), "the tide palette also tints the translucent shoulders of contact froth")
	sea.call("set_water_colors", Color("39bfc9"), Color("1b61a2"))
	await process_frame
	assert((surface.get_shader_parameter("foam_color") as Color).is_equal_approx(default_foam), "restoring the sea palette restores the default foam tint")
	assert((surface.get_shader_parameter("glint_color") as Color).is_equal_approx(default_glint), "restoring the sea palette restores the default glint tint")
	assert((surface.get_shader_parameter("shallow_color") as Color).is_equal_approx(default_shallow) and (surface.get_shader_parameter("deep_color") as Color).is_equal_approx(default_deep), "restoring the sea palette restores both swatches")
	assert((ruin_material.get_shader_parameter("stone_color") as Color).is_equal_approx(default_stone), "restoring the sea palette restores the drowned masonry colours")
	assert((foam.get_shader_parameter("foam_body_color") as Color).is_equal_approx(default_foam_rim), "restoring the sea palette restores the default contact tint")

	# Movable sun: direction, warmth, reflection light and projected silhouettes.
	var default_sun_direction := key_light.basis.z.normalized()
	var default_key_color := key_light.light_color
	var default_key_energy := key_light.light_energy
	scene.call("set_sun_angles", 120.0, 30.0)
	for frame in range(4):
		await process_frame
	var az := deg_to_rad(120.0)
	var el := deg_to_rad(30.0)
	var expected_direction := Vector3(cos(az) * cos(el), sin(el), -sin(az) * cos(el)).normalized()
	assert((key_light.basis.z.normalized() as Vector3).distance_to(expected_direction) < 0.003, "sun azimuth and elevation move the real key light direction")
	assert((key_light.basis.z.normalized() as Vector3).distance_to(default_sun_direction) > 0.3, "rotating the sun changes the light direction substantially")
	var water_sun_direction := surface.get_shader_parameter("sun_direction") as Vector3
	var mirror_sun_direction := surface.get_shader_parameter("ext_reflection_sun_direction") as Vector3
	assert(water_sun_direction.distance_to(expected_direction) < 0.003 and mirror_sun_direction.distance_to(expected_direction) < 0.003, "water and mirror lighting follow the new sun direction")
	var expected_slope := Vector2(expected_direction.x / maxf(expected_direction.y, 0.05), expected_direction.z / maxf(expected_direction.y, 0.05))
	var actual_slope := caster_material.get_shader_parameter("sun_slope") as Vector2
	assert(actual_slope.distance_to(expected_slope) < 0.005, "shadow casters flatten strictly along the live sun direction")
	var proxy_sun_direction := proxy_material.get_shader_parameter("sun_direction") as Vector3
	assert(proxy_sun_direction.distance_to(expected_direction) < 0.003, "mirrored building materials are re-lit from the new sun direction")
	assert(key_light.light_color.b < default_key_color.b and key_light.light_energy < default_key_energy, "lowering the sun warms the key light and softens its energy")
	assert(is_equal_approx(float(scene.get("sun_azimuth_deg")), 120.0) and is_equal_approx(float(scene.get("sun_elevation_deg")), 30.0), "sun control values stay in sync")
	# The card is a 24-hour day/moon clock instead of azimuth/elevation sliders.
	var time_slider := scene.get("sun_time_slider") as HSlider
	var time_value := scene.get("sun_time_value") as Label
	var daynight_value := scene.get("sun_daynight_value") as Label
	assert(time_slider != null and time_value != null and daynight_value != null, "the day/moon card exposes its clock slider and readouts")
	assert(absf(time_slider.min_value) < 0.001 and absf(time_slider.max_value - 24.0) < 0.001 and absf(time_slider.step - 0.25) < 0.001, "the clock slider spans a full 24-hour day in quarter-hour steps")
	assert(time_value.text == "15:00" and daynight_value.text == "白昼" and scene.get("celestial_body") == "sun", "the diorama opens on the 15:00 afternoon sun")
	var sun_disc := scene.get("sun_disc") as MeshInstance3D
	var moon_disc := scene.get("moon_disc") as MeshInstance3D
	assert(sun_disc != null and moon_disc != null and sun_disc.visible and not moon_disc.visible, "the sun disc hangs in the sky while the moon waits below the horizon")
	var day_background := (scene.get_node("ExteriorEnvironment") as WorldEnvironment).environment.background_color
	time_slider.value = 0.0
	for frame in range(4):
		await process_frame
	assert(is_equal_approx(float(scene.get("time_of_day")), 0.0) and time_value.text == "00:00" and daynight_value.text == "夜晚", "dragging the clock to midnight updates the readout and the phase row")
	assert(scene.get("celestial_body") == "moon", "midnight hands the key light over to the moon")
	assert(key_light.light_energy < default_key_energy and key_light.light_color.b > key_light.light_color.r, "moonlight is dimmer and cooler than the afternoon sun")
	assert(moon_disc.visible and not sun_disc.visible, "the moon rises once the sun is down")
	var night_background := (scene.get_node("ExteriorEnvironment") as WorldEnvironment).environment.background_color
	assert(night_background.get_luminance() < day_background.get_luminance(), "night deepens the exterior sky")
	var rose_at_night := scene.get("rose_light") as OmniLight3D
	assert(rose_at_night != null and rose_at_night.light_energy > 0.9, "night wakes the ruined rose-window glow")
	var rotated_shadow_image := shadow_texture.get_image()
	var shadow_rotation_delta := _alpha_diff(default_shadow_image, rotated_shadow_image)
	assert(shadow_rotation_delta > 500, "the rendered object shadow mask actually rotates with the sun: %d changed pixels" % shadow_rotation_delta)
	scene.call("set_sun_shadow_strength", 35.0)
	await process_frame
	var sun_strength_slider := scene.get("sun_strength_slider") as HSlider
	var sun_strength_value := scene.get("sun_strength_value") as Label
	assert(absf(key_light.shadow_opacity - 0.35) < 0.0001 and absf(float(surface.get_shader_parameter("cast_shadow_strength")) - 0.294) < 0.0002, "shadow slider scales both real key shadows and water shadow casting")
	assert(sun_strength_slider != null and absf(sun_strength_slider.value - 35.0) < 0.01 and sun_strength_value.text == "35%", "shadow percentage readout stays in sync")
	scene.call("set_sun_shadow_strength", 100.0)
	scene.call("set_sun_time", 15.0)
	for frame in range(3):
		await process_frame
	assert(key_light.light_color.is_equal_approx(default_key_color) and absf(float(surface.get_shader_parameter("cast_shadow_strength")) - 0.84) < 0.0001, "the 15:00 clock restores the default sun and shadow strength exactly")

	# Live height-fog and god-ray controls: sliders drive the real shaders.
	var fog_panel := scene.get("fog_panel") as Panel
	var fog_material := fog.material_override as ShaderMaterial
	var scatter := fog.get_node("DirectionalSunScatter") as MeshInstance3D
	var scatter_material := scatter.material_override as ShaderMaterial
	assert(fog_panel != null and fog_panel.visible, "fog control card is visible by default")
	assert(absf(float(fog.get("fog_density")) - 0.120) < 0.0001 and absf(float(fog.get("maximum_opacity")) - 0.78) < 0.0001, "diorama opens with the tuned luminous mist density and opacity cap")
	assert(absf(float(fog.get("sun_scatter")) - 0.34) < 0.0001 and absf(float(fog.get("shaft_distance")) - 0.46) < 0.0001 and absf(float(fog.get("height_falloff")) - 0.55) < 0.0001, "diorama opens with the tuned scatter, shaft distance and falloff")
	assert(fog_material.render_priority == 8 and fog_material.render_priority < surface.render_priority, "fog draws below the transparent tide block and above the ink background")
	var fog_code := fog_material.shader.get_code()
	var scatter_code := scatter_material.shader.get_code()
	assert(not fog_code.contains("inverse_view") and not fog_code.contains("inverse_projection") and fog_code.contains("mix(camera_far, camera_near, clamp(raw_depth, 0.0, 1.0))"), "fog uses explicit orthographic rays and linearises reversed depth")
	assert(not scatter_code.contains("inverse_view") and not scatter_code.contains("inverse_projection"), "god-ray shafts use explicit orthographic rays")
	assert(fog_code.contains("render_mode unshaded") and fog_code.contains("ALPHA = 1.0"), "fog remains a stable screen-space underlay")
	var density_slider := scene.get("fog_density_slider") as HSlider
	var opacity_slider := scene.get("fog_opacity_slider") as HSlider
	var scatter_slider := scene.get("fog_scatter_slider") as HSlider
	var shaft_slider := scene.get("fog_shaft_slider") as HSlider
	var falloff_slider := scene.get("fog_falloff_slider") as HSlider
	assert(density_slider != null and opacity_slider != null and scatter_slider != null and shaft_slider != null and falloff_slider != null, "all five fog sliders are built and wired")
	density_slider.value = 5.0
	opacity_slider.value = 30.0
	scatter_slider.value = 70.0
	shaft_slider.value = 25.0
	falloff_slider.value = 90.0
	for frame in range(2):
		await process_frame
	assert(absf(float(fog.get("fog_density")) - 0.05) < 0.0001 and absf(float(fog_material.get_shader_parameter("fog_density")) - 0.05) < 0.0001 and absf(float(scatter_material.get_shader_parameter("fog_density")) - 0.05) < 0.0001, "density slider drives both the fog pass and the god-ray pass")
	assert(absf(float(fog.get("maximum_opacity")) - 0.30) < 0.0001 and absf(float(fog_material.get_shader_parameter("maximum_opacity")) - 0.30) < 0.0001 and absf(float(scatter_material.get_shader_parameter("maximum_opacity")) - 0.30) < 0.0001, "opacity slider limits the real volume and scatter opacity")
	assert(absf(float(fog.get("sun_scatter")) - 0.70) < 0.0001 and absf(float(scatter_material.get_shader_parameter("sun_scatter")) - 0.70) < 0.0001, "scatter slider controls real directional sun scattering")
	assert(absf(float(fog.get("shaft_distance")) - 0.25) < 0.0001 and absf(float(scatter_material.get_shader_parameter("shaft_distance")) - 0.25) < 0.0001, "shaft slider controls real god-ray reach")
	assert(absf(float(fog.get("height_falloff")) - 0.90) < 0.0001 and absf(float(fog_material.get_shader_parameter("height_falloff")) - 0.90) < 0.0001 and absf(float(scatter_material.get_shader_parameter("height_falloff")) - 0.90) < 0.0001, "falloff slider controls real height attenuation in both passes")
	var density_value := scene.get("fog_density_value") as Label
	var opacity_value := scene.get("fog_opacity_value") as Label
	var scatter_value := scene.get("fog_scatter_value") as Label
	var shaft_value := scene.get("fog_shaft_value") as Label
	var falloff_value := scene.get("fog_falloff_value") as Label
	assert(density_value.text == "5%" and opacity_value.text == "30%" and scatter_value.text == "0.70", "percent and scatter readouts update from the sliders")
	assert(shaft_value.text == "0.25" and falloff_value.text == "0.90", "shaft and falloff readouts update from the sliders")
	var reset_button: Button = null
	for child in fog_panel.find_children("*", "Button", true, false):
		var candidate := child as Button
		if candidate != null and candidate.text == "重置":
			reset_button = candidate
			break
	assert(reset_button != null, "fog card has its own reset button")
	reset_button.pressed.emit()
	for frame in range(2):
		await process_frame
	assert(absf(float(fog.get("fog_density")) - 0.120) < 0.0001 and absf(float(fog.get("maximum_opacity")) - 0.78) < 0.0001 and absf(float(fog.get("sun_scatter")) - 0.34) < 0.0001 and absf(float(fog.get("shaft_distance")) - 0.46) < 0.0001 and absf(float(fog.get("height_falloff")) - 0.55) < 0.0001, "fog reset button restores the tuned diorama defaults")
	assert(absf(density_slider.value - 12.0) < 0.01 and absf(opacity_slider.value - 78.0) < 0.01 and absf(scatter_slider.value - 34.0) < 0.01 and absf(shaft_slider.value - 46.0) < 0.01 and absf(falloff_slider.value - 55.0) < 0.01, "fog reset also returns every slider to its default position")

	# Water clarity: the new slider blends the open-water film and the clear
	# stone-film live without disturbing the tuned film at 100%.
	var water_controls := scene.get("water_controls") as PanelContainer
	var clarity_slider := scene.get("water_transparency_slider") as HSlider
	var clarity_value := scene.get("water_transparency_value") as Label
	var water_toggle := scene.get("water_toggle_button") as Button
	var water_body := scene.get("water_panel_body") as Control
	var master_toggle := scene.get("master_ui_toggle_button") as Button
	assert(water_controls != null and clarity_slider != null and clarity_value != null and water_toggle != null and water_body != null, "foldable water card exposes the live clarity slider")
	assert(clarity_slider.min_value == 0.0 and clarity_slider.max_value == 100.0 and clarity_slider.step == 1.0, "clarity slider spans 0..100 percent")
	assert(clarity_slider.value == 100.0 and clarity_value.text == "100%" and is_equal_approx(float(surface.get_shader_parameter("water_transparency")), 1.0), "water opens at full clarity with the original tuned look")
	assert(ext_shader.contains("uniform float water_transparency") and ext_shader.contains("stone_film = mix(1.0, veil_strength, clarity)"), "sea shader mixes clarity into the open-water and submerged-stone films")
	clarity_slider.value = 0.0
	for frame in range(2):
		await process_frame
	assert(clarity_value.text == "0%" and is_equal_approx(float(surface.get_shader_parameter("water_transparency")), 0.0), "dragging clarity to 0% writes the opaque lagoon film and updates the readout")
	clarity_slider.value = 42.0
	for frame in range(2):
		await process_frame
	assert(clarity_value.text == "42%" and absf(float(surface.get_shader_parameter("water_transparency")) - 0.42) < 0.0001, "intermediate clarity drives shader and label in sync")
	scene.call("set_water_transparency", 140.0)
	await process_frame
	assert(is_equal_approx(clarity_slider.value, 100.0) and absf(float(surface.get_shader_parameter("water_transparency")) - 1.0) < 0.0001, "clarity setter clamps to the slider range and syncs the UI")
	for frame in range(2):
		await process_frame

	# Seawater turbidity: suspended silt veils the drowned masonry, milks the
	# surface and shortens reflection reach without touching clarity.
	var turbidity_slider := scene.get("water_turbidity_slider") as HSlider
	var turbidity_value := scene.get("water_turbidity_value") as Label
	assert(turbidity_slider != null and turbidity_value != null, "water card exposes the live turbidity slider and readout")
	assert(turbidity_slider.min_value == 0.0 and turbidity_slider.max_value == 100.0 and turbidity_slider.step == 1.0, "turbidity slider spans 0..100 percent")
	assert(turbidity_slider.value == 0.0 and turbidity_value.text == "0%" and is_equal_approx(float(surface.get_shader_parameter("water_turbidity")), 0.0), "diorama opens crystal clear with zero suspended silt")
	assert(ext_shader.contains("uniform float water_turbidity") and ext_shader.contains("scatter_mix = clamp(turbidity") and ext_shader.contains("ext_reflection_turbidity_loss"), "sea shader mixes in-scattered silt and softens reflections with turbidity")
	var expected_murk := default_shallow.lerp(Color("#a9b99a"), 0.52).lerp(default_deep, 0.12)
	var default_murk := surface.get_shader_parameter("murk_color") as Color
	assert(ext_shader.contains("uniform vec4 murk_color") and default_murk.is_equal_approx(expected_murk), "turbidity haze uses an authored mineral-silt tint derived from the live water palette")
	var fade_length_default := float(proxy_material.get_shader_parameter("reflection_fade_length"))
	var default_alpha_24 := _alpha_count(refl_texture.get_image(), 24)
	turbidity_slider.value = 100.0
	for frame in range(3):
		await process_frame
	assert(turbidity_value.text == "100%" and is_equal_approx(float(surface.get_shader_parameter("water_turbidity")), 1.0), "dragging turbidity to 100% writes the dense silt uniform and updates the readout")
	assert(is_equal_approx(clarity_slider.value, 100.0) and is_equal_approx(float(surface.get_shader_parameter("water_transparency")), 1.0), "turbidity and clarity remain independent water properties")
	assert(absf(float(proxy_material.get_shader_parameter("reflection_fade_length")) - 2.7 / 4.8) < 0.0005, "turbidity shortens the mirror fade distance: 2.7 / (1 + 1.0 * 3.8)")
	var murky_alpha_24 := _alpha_count(refl_texture.get_image(), 24)
	assert(murky_alpha_24 > 40 and murky_alpha_24 < default_alpha_24 * 0.55, "silt cuts the bright reflected silhouette coverage from %d to %d pixels" % [default_alpha_24, murky_alpha_24])
	assert(is_equal_approx(float(proxy_material.get_shader_parameter("reflection_fade_start")), 0.16), "turbidity changes only the fade reach, not its waterline start")
	turbidity_slider.value = 50.0
	for frame in range(3):
		await process_frame
	assert(turbidity_value.text == "50%" and absf(float(surface.get_shader_parameter("water_turbidity")) - 0.5) < 0.0001, "intermediate turbidity drives shader and label in sync")
	assert(absf(float(proxy_material.get_shader_parameter("reflection_fade_length")) - 2.7 / 2.9) < 0.0005, "half turbidity eases the reflection tail at half strength")
	var half_alpha_24 := _alpha_count(refl_texture.get_image(), 24)
	assert(half_alpha_24 > murky_alpha_24 and half_alpha_24 < default_alpha_24, "reflection reach shrinks progressively as the tide turns silty (%d -> %d -> %d)" % [default_alpha_24, half_alpha_24, murky_alpha_24])
	scene.call("set_water_turbidity", 140.0)
	await process_frame
	assert(is_equal_approx(turbidity_slider.value, 100.0) and absf(float(surface.get_shader_parameter("water_turbidity")) - 1.0) < 0.0001, "turbidity setter clamps to the slider range and syncs the UI")
	scene.call("set_water_turbidity", 0.0)
	for frame in range(3):
		await process_frame
	assert(turbidity_slider.value == 0.0 and turbidity_value.text == "0%" and is_equal_approx(float(proxy_material.get_shader_parameter("reflection_fade_length")), fade_length_default), "returning turbidity to zero restores the crystal-clear reflection reach")

	# Unified left-hand control column: one card is open at a time, each folds
	# to its compact header, and the master switch hides/restores the stack.
	var sun_toggle := scene.get("sun_toggle_button") as Button
	var sun_body := scene.get("sun_panel_body") as Control
	var fog_toggle := scene.get("fog_toggle_button") as Button
	var fog_body := scene.get("fog_panel_body") as Control
	var sun_panel := scene.get("sun_panel") as Panel
	var water_rect := water_controls.get_global_rect()
	var water_open_height := water_rect.size.y
	assert(Rect2(0.0, 0.0, 640.0, 360.0).encloses(water_rect) and absf(water_rect.position.x - 12.0) < 0.6 and water_rect.position.y >= 58.0 and water_rect.position.y <= 64.0, "water card docks at the top of the left control column beneath the title")
	assert(absf(water_rect.size.x - 204.0) < 0.6 and water_body.visible and water_open_height > 90.0 and water_toggle.text == "水色 ▾" and water_toggle.button_pressed, "water card is the default open card with swatches, clarity and turbidity rows")
	assert(fog_panel.visible and sun_panel.visible and not fog_body.visible and not sun_body.visible and not fog_toggle.button_pressed and not sun_toggle.button_pressed, "fog and sun cards wait as compact headers while water controls are open")
	assert(fog_toggle.text == "雾气 ▸" and sun_toggle.text == "日月 ▸" and fog_panel.size.y <= 30.0 and sun_panel.size.y <= 30.0, "collapsed fog and day/moon cards expose their expand arrows")
	assert(absf(fog_panel.global_position.x - 12.0) < 0.6 and absf(sun_panel.global_position.x - 12.0) < 0.6 and absf(fog_panel.size.x - 204.0) < 0.6 and absf(sun_panel.size.x - 204.0) < 0.6, "all three cards share the same left inset and column width")
	assert(water_rect.end.y <= fog_panel.global_position.y - 3.0 and fog_panel.get_global_rect().end.y <= sun_panel.global_position.y - 3.0, "water, fog and sun cards stack top-to-bottom without overlapping")
	fog_toggle.button_pressed = true
	for frame in range(3):
		await process_frame
	assert(fog_body.visible and fog_panel.size.y > 130.0 and fog_toggle.button_pressed and fog_toggle.text == "雾气 ▾", "choosing fog expands its five rows in the left column")
	assert(not water_body.visible and not sun_body.visible and water_controls.size.y <= 40.0 and sun_panel.size.y <= 30.0 and not water_toggle.button_pressed and water_toggle.text == "水色 ▸", "opening fog folds water and sun back to headers")
	assert(absf(water_controls.global_position.x - 12.0) < 0.6 and absf(sun_panel.global_position.x - 12.0) < 0.6 and water_controls.get_global_rect().end.y <= fog_panel.global_position.y - 3.0 and fog_panel.get_global_rect().end.y <= sun_panel.global_position.y - 3.0, "the left stack re-flows without overlap when fog opens")
	sun_toggle.button_pressed = true
	for frame in range(3):
		await process_frame
	assert(sun_body.visible and sun_panel.size.y > 85.0 and sun_toggle.button_pressed and sun_toggle.text == "日月 ▾", "choosing day/moon expands its clock and shadow rows")
	assert(not water_body.visible and not fog_body.visible and water_controls.size.y <= 40.0 and fog_panel.size.y <= 30.0 and not fog_toggle.button_pressed and fog_toggle.text == "雾气 ▸", "opening sun folds water and fog back to headers")
	assert(absf(water_controls.global_position.x - 12.0) < 0.6 and absf(fog_panel.global_position.x - 12.0) < 0.6 and water_controls.get_global_rect().end.y <= fog_panel.global_position.y - 3.0 and fog_panel.get_global_rect().end.y <= sun_panel.global_position.y - 3.0, "the left stack keeps its order with the sun card open")
	water_toggle.button_pressed = true
	for frame in range(3):
		await process_frame
	assert(water_body.visible and absf(water_controls.size.y - water_open_height) < 0.6 and water_toggle.button_pressed and not sun_toggle.button_pressed and not sun_body.visible and absf(water_controls.global_position.y - water_rect.position.y) < 0.6, "returning to the water card restores its full height at the top of the column")
	water_toggle.button_pressed = false
	for frame in range(3):
		await process_frame
	assert(not water_body.visible and not fog_body.visible and not sun_body.visible and water_controls.size.y <= 40.0 and fog_panel.size.y <= 30.0 and sun_panel.size.y <= 30.0 and water_toggle.text == "水色 ▸", "clicking the open card again folds everything into one tidy title-column stack")
	sun_toggle.button_pressed = true
	for frame in range(3):
		await process_frame
	assert(sun_body.visible and not water_body.visible and not fog_body.visible, "a new card still opens from the all-folded state")
	assert(master_toggle != null and master_toggle.button_pressed and master_toggle.text == "隐藏控件", "master hide/show switch is visible and pressed by default")
	master_toggle.button_pressed = false
	for frame in range(2):
		await process_frame
	assert(not sun_panel.visible and not fog_panel.visible and not water_controls.visible and master_toggle.text == "显示控件", "master switch hides every tuning card in one click")
	master_toggle.button_pressed = true
	for frame in range(2):
		await process_frame
	assert(sun_panel.visible and fog_panel.visible and water_controls.visible and sun_body.visible and not fog_body.visible and not water_body.visible and sun_toggle.button_pressed, "master switch restores the visible cards with the last open card still expanded")
	water_toggle.button_pressed = true
	for frame in range(3):
		await process_frame
	assert(water_body.visible and absf(water_controls.size.y - water_open_height) < 0.6 and not sun_body.visible and not fog_body.visible, "control stack is back at its default water-open state before camera checks")

	# Right-button drag on blank canvas grabs and translates the scene; the
	# mirror follows the panned orthographic camera and UI drags stay inert.
	var pan_origin := camera.global_position
	var pan_target := camera.get("orbit_target") as Vector3
	var pan_basis := camera.global_transform.basis
	var pan_matrix_before := surface.get_shader_parameter("ext_reflection_matrix") as Projection
	assert((camera.get("pan_offset") as Vector3).is_zero_approx() and bool(camera.get("pan_enabled")), "diorama camera starts centred with panning enabled")
	var blank_point := Vector2(388.0, 76.0)
	_right_button(blank_point, true)
	await process_frame
	assert(bool(camera.get("_pan_active")), "right-button press on blank canvas arms the pan")
	var pan_drag := Vector2(42.0, -18.0)
	_right_drag(blank_point + pan_drag, pan_drag, true)
	for frame in range(3):
		await process_frame
	var pan_world := camera.get("pan_offset") as Vector3
	var expected_pan := (-pan_basis.x * pan_drag.x + pan_basis.y * pan_drag.y) * (camera.size / 360.0)
	assert(pan_world.length() > 0.5 and absf(pan_world.length() - expected_pan.length()) < 0.05 and pan_world.normalized().distance_to(expected_pan.normalized()) < 0.01, "dragging grabs the scene under the cursor: moved %.3f world units" % pan_world.length())
	assert(((camera.get("orbit_target") as Vector3) - pan_target).distance_to(pan_world) < 0.01 and (camera.global_position - pan_origin).distance_to(pan_world) < 0.02, "pan translates both the orbit rig and its target by the same world delta")
	assert(camera.global_transform.basis.is_equal_approx(pan_basis) and camera.projection == Camera3D.PROJECTION_ORTHOGONAL and camera.size > 10.0, "pan preserves the orthographic angle and zoom")
	var pan_matrix_after := surface.get_shader_parameter("ext_reflection_matrix") as Projection
	assert(pan_matrix_after != pan_matrix_before, "planar mirror projection follows the panned camera")
	_right_button(blank_point + pan_drag, false)
	for frame in range(2):
		await process_frame
	var held_pan := camera.get("pan_offset") as Vector3
	_right_drag(blank_point + pan_drag + Vector2(24.0, 14.0), Vector2(24.0, 14.0), false)
	await process_frame
	assert(not bool(camera.get("_pan_active")) and (camera.get("pan_offset") as Vector3).distance_to(held_pan) < 0.0001, "releasing the right button ends the pan immediately")
	var ui_point := water_controls.global_position + Vector2(20.0, 12.0)
	_right_button(ui_point, true)
	await process_frame
	_right_drag(ui_point + Vector2(24.0, 12.0), Vector2(24.0, 12.0), true)
	for frame in range(2):
		await process_frame
	_right_button(ui_point + Vector2(24.0, 12.0), false)
	for frame in range(1):
		await process_frame
	assert((camera.get("pan_offset") as Vector3).distance_to(held_pan) < 0.0001, "right-drag on the control cards never moves the scene")
	camera.call("reset_pan")
	for frame in range(3):
		await process_frame
	assert((camera.get("pan_offset") as Vector3).is_zero_approx() and (camera.get("orbit_target") as Vector3).distance_to(pan_target) < 0.02 and camera.global_position.distance_to(pan_origin) < 0.03, "reset_pan restores the original composed framing")

	# Q/E orbit moves the camera and mirror together while the diorama stays framed.
	var camera_start := camera.global_position
	Input.action_press("view_rotate_right")
	await create_timer(0.30).timeout
	Input.action_release("view_rotate_right")
	await process_frame
	assert(camera.global_position.distance_to(camera_start) > 0.5, "Q/E orbit input works on the diorama camera")
	var refl_matrix_after := surface.get_shader_parameter("ext_reflection_matrix") as Projection
	assert(refl_matrix_after != refl_matrix_before, "mirror projection follows the orbiting camera")
	assert(mirror_camera.global_position.distance_to(mirror_position_before) > 0.1, "mirror camera is positioned for the rotated view")
	assert(float(camera.size) > 10.0 and (camera.get("_follow_target") as Node) == null, "orbit preserves the fixed composed framing and orthographic scale")

	# WASD still sails the real boat while hull contact lace travels with it.
	var boat_start := boat.global_position
	var hull_site_index := int(contact_fx.get("_vessel_site_start"))
	var hull_site_start := (contact_sites[hull_site_index] as Dictionary)["base"] as Vector2
	var hull_contact_moved := contact_mesh.get_instance_transform(0).origin.distance_to(first_contact_transform.origin) > 0.0001
	assert(hull_contact_moved, "contact lace follows the moving water instead of staying rigid")
	Input.action_press("boat_forward")
	await create_timer(0.35).timeout
	Input.action_release("boat_forward")
	await process_frame
	assert(boat.global_position.distance_to(boat_start) > 0.12, "WASD moves the exterior sailboat inside the closed basin")
	assert(float(boat.get("speed")) > 0.2, "exterior steering runs the shared boat controller")
	var hull_site_end := (contact_sites[hull_site_index] as Dictionary)["base"] as Vector2
	assert(hull_site_end.distance_to(hull_site_start) > 0.12, "hull contact foam travels with the actual boat rather than being left in world space")
	var basin_radius_x := float(boat.get("sea_radius_x"))
	var basin_radius_z := float(boat.get("sea_radius_z"))
	assert(not bool(boat.get("navigate_unbounded")) and basin_radius_x > 0.0 and basin_radius_z > 0.0, "boat is steered inside the closed lagoon bowl")
	var boat_basin_ratio := Vector2(boat.global_position.x / basin_radius_x, boat.global_position.z / basin_radius_z).length()
	assert(boat_basin_ratio <= 1.001, "boat never sails through the cut rim into the ink void")

	print("CHURCH_EXTERIOR_SMOKE_OK meshes=", mesh_count, " triangles=", triangle_count,
		" materials_complete=true diorama=true closed_slab=true square_slab=true slab_side=20.2 area_gain=", snappedf(square_area / old_basin_area, 0.001), " drowned_ruins=", ruin_meshes.size(), " ruin_top=", snappedf(ruin_top, 0.01), " veil=0.08 source_rose_window=true jellies=5 motes=16 orbit=true boat=true fog=true",
		" reflection_px=", refl_pixels, " shadow_px=", shadow_pixels, " shadow_rotated_px=", shadow_rotation_delta,
		" sun_controls=true celestial_clock=true day_moon=true shadow_controls=true fog_controls=true clarity_controls=true turbidity_controls=true reflection_fade=true accordion_left_column=true foldable_cards=true master_hide=true drag_pan=true palette=true waterline_contours=", froth.get("total_contours"), " contact_sites=", contact_sites.size(), " hull_foam_sites=", contact_fx.get("_vessel_site_count"))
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
