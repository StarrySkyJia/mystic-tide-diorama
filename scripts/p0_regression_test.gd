extends SceneTree

## Regression coverage for the four P0 repairs: editor-safe tool scripts,
## one world-space ocean, stable orthographic atmosphere and lit transparency.

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures.append(label)


func _run() -> void:
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	for frame in range(24):
		await process_frame
	var water := main.get("water") as MeshInstance3D
	var boat := main.get("boat_root") as CharacterBody3D
	var camera := root.get_viewport().get_camera_3d()
	var material := water.material_override as ShaderMaterial
	var surface_code := material.shader.get_code()
	var surface_priority := material.render_priority

	_check(camera.get_script().is_tool(), "orbit camera is a tool script in the editor")
	_check(boat.get_script().is_tool(), "boat controller is a tool script in the editor")
	_check(camera.get("_follow_target") == boat, "camera is attached to the live sailboat")
	_check(absf(float(boat.get("hull_half_length")) - 1.421) < 0.01, "hull probe uses the measured half length")
	_check(absf(float(boat.get("hull_half_beam")) - 0.567) < 0.01, "hull probe uses the measured half beam")
	_check(absf(float(boat.get("hull_bow_distance")) - 1.421) < 0.01, "bow foam clears the bow")
	_check(absf(float(boat.get("hull_stern_distance")) - 1.421) < 0.01, "wake sources clear the stern")
	_check(surface_code.contains("MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)") and not surface_code.contains("vec2 point = VERTEX.xz"), "swell and ripples evaluate at undisplaced world coordinates")
	_check(surface_code.contains("base_waves(point)") and surface_code.contains("interaction_waves(point)"), "swell and interaction share the same world position")
	_check(surface_code.contains("dot(normalize(NORMAL), normalize(VIEW))"), "reflection Fresnel uses the surface-view angle")
	_check(surface_code.contains("ALBEDO = color * light_gain") and surface_code.contains("EMISSION = reflection_emission"), "lit translucent body is separated from filtered self-light")
	_check(float(material.get_shader_parameter("body_emission")) < 0.5 and float(material.get_shader_parameter("light_gain")) > 0.5, "shadows can modulate a meaningful part of water colour")
	_check(float(material.get_shader_parameter("color_variation")) <= 0.10, "optical depth stays anchored to real geometry")
	_check(float(material.get_shader_parameter("reflection_strength")) >= 0.8, "planar object reflections are readable")
	var rig := water.get("_reflection_rig") as Node
	var mirror_viewport := rig.get("_viewport") as SubViewport
	_check(mirror_viewport != null and mirror_viewport.size.x > 0 and (mirror_viewport.get_texture() as Texture2D) != null, "mirror target is live")

	# Sample the analytic field at distant positions before and after the
	# floating lattice recenters. A fixed world point must keep identical XZ.
	var probes: Array[Vector2] = [Vector2(31.2, -17.4), Vector2(-42.3, 27.9), Vector2(65.1, 54.2)]
	var before: Array[float] = []
	for probe in probes:
		before.append(float(water.call("sample_base_displacement", probe)))
	boat.global_position = Vector3(47.0, 1.23, -38.0)
	water.call("_follow_traveler", true)
	var lattice := water.get_node("WaveLattice") as MeshInstance3D
	var center := lattice.global_position
	_check(absf(center.x - 46.875) < 0.001 and absf(center.z + 37.875) < 0.001, "traveller recenters the wave lattice at a distant cell")
	for index in range(probes.size()):
		var after: float = float(water.call("sample_base_displacement", probes[index]))
		_check(absf(after - before[index]) < 0.00001, "fixed world sample is invariant under lattice translation")
	# The far click center is expressed in world space, never in lattice-local space.
	var click_world := Vector3(65.1, 1.12, 54.2)
	water.call("emit_ripple", click_world, 1.35, 1.0)
	var ripple: Vector4 = (water.get("_ripple_data") as PackedVector4Array)[int(water.get("_next_ripple")) - 1]
	_check(absf(ripple.x - click_world.x) < 0.001 and absf(ripple.y - click_world.z) < 0.001, "distant ripple centre stays in world coordinates")

	main.queue_free()
	for frame in range(3):
		await process_frame
	var exterior := (load("res://scenes/church_exterior.tscn") as PackedScene).instantiate()
	root.add_child(exterior)
	current_scene = exterior
	for frame in range(24):
		await process_frame
	var fog := exterior.get("fog") as MeshInstance3D
	var fog_material := fog.material_override as ShaderMaterial
	var scatter := fog.get_node("DirectionalSunScatter") as MeshInstance3D
	var scatter_material := scatter.material_override as ShaderMaterial
	var fog_code := fog_material.shader.get_code()
	var scatter_code := scatter_material.shader.get_code()
	var ext_camera := exterior.get("camera") as Camera3D
	_check(fog_material.render_priority == 8 and (ext_camera.get_script().is_tool()), "atmosphere stays below the water pass")
	var ext_water := exterior.get("water") as MeshInstance3D
	var ext_material := ext_water.material_override as ShaderMaterial
	var ext_code := ext_material.shader.get_code()
	var slab := exterior.get("diorama_slab") as MeshInstance3D
	var slab_mesh := slab.mesh as BoxMesh
	_check(ext_material.shader.resource_path == "res://shaders/exterior_diorama_sea.gdshader", "exterior uses the unified tidal diorama sea shader")
	_check(slab.get_parent() == exterior and slab.material_override == ext_material and slab.layers == 2, "the closed tide block shares the single diorama water material")
	_check(slab_mesh != null and slab_mesh.size.is_equal_approx(Vector3(20.2, 3.0, 20.2)) and slab.scale.is_equal_approx(Vector3.ONE), "tide block is one closed square basin with twice the former elliptical area")
	_check(absf((slab_mesh.size.x * slab_mesh.size.z) / (PI * 8.65 * 7.45) - 2.0) < 0.05, "square surface doubles the previous basin area")
	_check(slab.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "the water block never shadows itself or blocks the key light")
	var drowned := exterior.get("submerged_ruins") as Node3D
	_check(drowned != null and drowned.name == "DrownedRuinFoundation" and drowned.is_visible_in_tree() and not drowned.find_children("*", "MeshInstance3D", true, false).is_empty(), "the drowned foundation stays present and visible under the clear tide")
	_check(ext_code.contains("slab_half_extent") and ext_code.contains("solid_hint") and float(ext_material.get_shader_parameter("veil_strength")) < 0.15, "square sea rings and clear-water veil expose the sunken masonry")
	_check(not (ext_water.get("_surface_mesh") as Node3D).visible and not (ext_water.get("_seabed_floor") as Node3D).visible, "the legacy endless surface and seabed are hidden under the closed block")
	_check((ext_camera.get("_follow_target") as Node) == null, "the diorama keeps its composed fixed framing while the boat sails and the camera orbits")
	var ext_rigs_ok := exterior.get("reflection_rig") != null and exterior.get("sun_shadow_rig") != null
	_check(ext_rigs_ok and bool(ext_material.get_shader_parameter("ext_reflection_enabled")) and bool(ext_material.get_shader_parameter("sun_shadow_enabled")), "planar reflection and projected sun-shadow rigs are wired into the water material")
	_check(ext_code.contains("texture(ext_reflection_texture") and ext_code.contains("texture(sun_shadow_texture") and ext_code.contains("render_mode unshaded"), "water samples real live reflection and shadow coverage maps in the shared unshaded pixel style")
	_check(float(ext_material.get_shader_parameter("ext_reflection_strength")) >= 1.0 and float(ext_material.get_shader_parameter("cast_shadow_strength")) > 0.6, "reflections and projected object shadows keep meaningful live strength")
	_check(not fog_code.contains("inverse_view") and not fog_code.contains("inverse_projection"), "fog uses explicit orthographic rays, not the old inverse matrices")
	_check(fog_code.contains("mix(camera_far, camera_near, clamp(raw_depth, 0.0, 1.0))"), "fog converts reversed depth to linear orthographic distance")
	_check(not scatter_code.contains("inverse_view") and not scatter_code.contains("inverse_projection"), "scatter uses explicit orthographic rays")
	_check(fog_code.contains("render_mode unshaded") and fog_code.contains("ALPHA = 1.0"), "fog remains a stable screen-space underlay")
	_check(fog_material.render_priority < surface_priority, "height fog is drawn before the transparent ocean")
	var expected_density := 0.10 * exp(-0.55 * maxf(ext_camera.global_position.y - 1.72, -2.0))
	_check(expected_density > 0.0 and expected_density < 0.5, "camera sits in a finite physical air density")
	for azimuth in [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]:
		ext_camera.set("orbit_yaw", deg_to_rad(azimuth))
		ext_camera.set("target_yaw", deg_to_rad(azimuth))
		for frame in range(2):
			await process_frame
		var origin: Vector3 = fog_material.get_shader_parameter("camera_origin")
		var forward: Vector3 = fog_material.get_shader_parameter("camera_forward")
		_check(origin.distance_to(ext_camera.global_position) < 0.01, "camera origin updates at %d degrees" % int(azimuth))
		_check(forward.dot(-ext_camera.global_transform.basis.z) > 0.9999, "camera forward updates at %d degrees" % int(azimuth))
		_check(absf(origin.y - ext_camera.global_position.y) < 0.01, "camera altitude remains physical at %d degrees" % int(azimuth))
		_check(fog_material.get_shader_parameter("volume_time") != null, "fog animated parameters remain active")
		var state := fog.call("get_debug_state") as Dictionary
		_check(float(state["opacity_cap"]) <= 0.9 and float(state["density"]) > 0.0, "fog opacity cap and density remain bounded")
	ext_camera.set("orbit_yaw", deg_to_rad(180.0))
	ext_camera.set("target_yaw", deg_to_rad(180.0))
	for frame in range(2):
		await process_frame
	_check(float(fog.get("fog_density")) > 0.0 and float(fog.get("maximum_opacity")) <= 0.90 and exterior.get("fog_panel") != null and exterior.get("sun_panel") != null, "the live fog volume and both control cards are mounted on the diorama")
	_check(float(ext_material.get_shader_parameter("river_bottom")) < float(ext_material.get_shader_parameter("water_level")) and float(ext_material.get_shader_parameter("veil_strength")) < 0.5, "the cut-water strata and translucent veil stay anchored to the closed basin")
	exterior.queue_free()
	for frame in range(3):
		await process_frame
	print("P0_REGRESSION_TEST ", "PASS" if _failures.is_empty() else "FAIL", " failures=", _failures)
	quit(0 if _failures.is_empty() else 1)
