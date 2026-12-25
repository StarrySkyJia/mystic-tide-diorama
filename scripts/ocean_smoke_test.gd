extends SceneTree

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures.append(label)


func _run() -> void:
	var scene := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for frame in range(35):
		await process_frame
	var water := scene.get("water") as Node3D
	var surface := water as MeshInstance3D
	var lattice := water.get_node_or_null("WaveLattice") as MeshInstance3D
	_check(surface != null and lattice != null and lattice.mesh is PlaneMesh, "continuous world-space wave lattice")
	var bounds := lattice.mesh.get_aabb()
	_check(bounds.size.x >= 72.0 and bounds.size.z >= 72.0, "dense wave tile covers the full orthographic frustum at every zoom")
	var shader := (surface.material_override as ShaderMaterial).shader
	_check(shader.get_code().contains("VERTEX.y = wave.x"), "GPU vertex displacement")
	var surface_code := shader.get_code()
	var seabed_code := ((water.get_node("EndlessSeabed") as MeshInstance3D).material_override as ShaderMaterial).shader.get_code()
	_check(surface_code.contains("organic_field") and seabed_code.contains("organic_field"), "both surface shading and caustics come from warped procedural noise")
	_check(not surface_code.contains("crest_band") and not seabed_code.contains("sin(p.x * 1.25)"), "no periodic stripe or grid patterns remain")
	_check(not surface_code.contains("render_mode unshaded") and surface_code.contains("specular_schlick_ggx"), "water uses lit dielectric shading instead of unlit pigment")
	_check(surface_code.contains("EMISSION = reflection_emission") and surface_code.contains("ROUGHNESS = roughness") and surface_code.contains("body_emission"), "filtered body light, roughness and reflections are separate controls")
	_check(surface_code.contains("v_elevation = wave.x") and surface_code.contains("mix(1.0, 0.75 + 0.43 * swell_light, geometry_sheen)"), "lit swell shoulders and troughs come from displaced vertex height")
	_check(float((surface.material_override as ShaderMaterial).get_shader_parameter("geometry_sheen")) > 0.1, "main scene enables geometric swell shading")
	_check(surface_code.contains("reflected_eye") and surface_code.contains("distribution") and surface_code.contains("micro_wave_slope") and surface_code.contains("sky_reflection_strength"), "reflections, GGX highlights and sky light are driven by the wave normal")
	_check(float((surface.material_override as ShaderMaterial).get_shader_parameter("roughness")) <= 0.3 and float((surface.material_override as ShaderMaterial).get_shader_parameter("glint_strength")) > 0.0 and float((surface.material_override as ShaderMaterial).get_shader_parameter("sky_reflection_strength")) > 0.1, "main water uses the tuned polished dielectric response")
	_check(seabed_code.contains("ALBEDO = sand") and seabed_code.contains("bed_height") and surface_code.contains("mix(clarity_shallow, clarity_deep"), "procedural seabed stays visible through filtered transparent water")
	var point := Vector3(11.0, 0.0, 5.0)
	var probes: Array[Vector3] = [point, Vector3(6.0, 0.0, 5.0), Vector3(0.0, 0.0, 8.0), Vector3(-8.0, 0.0, 4.0), Vector3(3.0, 0.0, -4.0)]
	var start_time := float(water.get("_time"))
	var initial_heights: Array[float] = []
	for probe in probes:
		initial_heights.append(float(water.call("sample_height", probe)))
	var normal_0 := water.call("sample_normal", point) as Vector3
	water.set("_time", start_time + 1.0)
	var max_height_delta := 0.0
	for index in range(probes.size()):
		var height_delta := absf(float(water.call("sample_height", probes[index])) - initial_heights[index])
		max_height_delta = maxf(max_height_delta, height_delta)
	var normal_1 := water.call("sample_normal", point) as Vector3
	_check(max_height_delta > 0.04, "ocean height animates")
	_check(normal_0.distance_to(normal_1) > 0.015, "ocean normals animate")
	water.set("_time", start_time)
	var boat := scene.get("boat_root") as CharacterBody3D
	var boat_visual := boat.get_node("BoatVisual") as Node3D
	var resting_hull: Vector3 = water.call("sample_hull", boat.global_position, boat.global_transform.basis)
	var resting_surface := resting_hull.x
	var resting_gap := boat_visual.global_position.y - resting_surface
	_check(absf(resting_gap) < 0.04, "boat visual sits on the sampled ocean surface")
	var contact := water.get("_contact_fx") as Node3D
	var foam := water.get("_foam") as MultiMeshInstance3D
	var rest_contact: Dictionary = contact.call("get_contact_summary")
	_check(bool(rest_contact["scanned"]) and int(rest_contact["shore_sites"]) >= 100 and int(rest_contact["crest_lifted_sites"]) > 0 and int(rest_contact["spray_capacity"]) == 224, "real collision contours feed moving shoreline surf while the hull is moored")
	_check(int(rest_contact["vessel_sites"]) >= 12 and int(rest_contact["vessel_contour_points"]) >= 6, "the moving boat has a real convex-hull waterline contact section")
	var lattice_before_follow := lattice.global_position
	var start := boat.global_position
	Input.action_press("boat_forward")
	for frame in range(90):
		await process_frame
	Input.action_release("boat_forward")
	_check(boat.global_position.distance_to(start) > 0.5, "boat sailing")
	_check(lattice.global_position.x != lattice_before_follow.x or lattice.global_position.z != lattice_before_follow.z, "wave lattice follows the moving boat")
	# The hull physically couples to the water: a crest rides ahead of the
	# stem, the planking drags the flanks down, and the wash digs behind the
	# transom. CPU probes and the rendered surface must share one field.
	var hull_basis := boat.global_transform.basis
	var hull_forward := -hull_basis.z.normalized()
	var hull_right := hull_basis.x.normalized()
	var hull_center: Variant = boat.get("hull_center_local")
	var hull_center_local := (hull_center as Vector2) if hull_center is Vector2 else Vector2.ZERO
	var hull_world: Vector3 = boat.global_position + hull_right * hull_center_local.x - hull_forward * hull_center_local.y
	var bow_distance := maxf(float(boat.get("hull_bow_distance")), 0.05)
	var beam_half := maxf(float(boat.get("hull_half_beam")), 0.05)
	var stern_distance := maxf(float(boat.get("hull_stern_distance")), 0.05)
	var crest_point: Vector3 = hull_world + hull_forward * (bow_distance + 0.25)
	var flank_point: Vector3 = hull_world + hull_right * (beam_half + 0.28)
	var wash_point: Vector3 = hull_world - hull_forward * (stern_distance + 0.5)
	var crest_height: float = water.call("sample_hull_field", crest_point)
	var flank_height: float = water.call("sample_hull_field", flank_point)
	var wash_height: float = water.call("sample_hull_field", wash_point)
	_check(crest_height > 0.02, "sailing bow lifts a crest ahead of the stem")
	_check(flank_height < -0.008, "sailing hull drags the flanking water down")
	_check(wash_height < -0.008, "sailing stern digs a wash trough")
	var coupling_base: float = water.global_position.y + float(water.call("sample_base_displacement", Vector2(crest_point.x, crest_point.z)))
	var coupling_interaction: float = water.call("sample_interaction_displacement", crest_point)
	var coupling_hull: float = water.call("sample_hull_field", crest_point)
	var coupling_total: float = water.call("sample_height", crest_point)
	_check(absf(coupling_total - coupling_base - coupling_interaction - coupling_hull) < 0.0002, "buoyancy height equals swell plus ripples plus the hull field")
	_check((surface.material_override as ShaderMaterial).shader.get_code().contains("hull_height"), "rendered surface displaces through the same hull field")
	var wake_now: Dictionary = foam.call("get_wake_summary")
	var left_quads := int(wake_now["left_quads"])
	var right_quads := int(wake_now["right_quads"])
	var ribbon_quads := int(wake_now["ribbon_quads"])
	var inward_quads := int(wake_now["inward_quads"])
	var minimum_lane_offset := float(wake_now["minimum_lane_offset"])
	var stern_quads := int(wake_now["stern_quads"])
	var stern_center_error := float(wake_now["stern_center_error"])
	var sailing_contact: Dictionary = contact.call("get_contact_summary")
	_check(left_quads >= 4 and right_quads >= 4 and absi(left_quads - right_quads) <= 2 and ribbon_quads == left_quads + right_quads, "one continuous stern ribbon per quarter, emitted in matched pairs")
	_check(inward_quads == 0 and minimum_lane_offset > 0.05, "each stern ribbon starts on its own quarter and diverges outward without crossing the other lane")
	_check(stern_quads >= 4 and stern_center_error < 0.06, "short aerated froth is emitted on the centerline immediately behind the transom")
	_check(int(sailing_contact["spray_active"]) >= 4, "sailing hull throws real bow spray")
	# The deeper stern wash recovers for a moment after the propeller stops,
	# so give the near-critically damped spring a full second to settle.
	await create_timer(1.05).timeout
	var sailing_hull: Vector3 = water.call("sample_hull", boat.global_position, boat.global_transform.basis)
	var sailing_surface := sailing_hull.x
	var sailing_gap := boat_visual.global_position.y - sailing_surface
	_check(absf(sailing_gap) < 0.04, "moored boat hull follows the surface after sailing")
	await create_timer(0.9).timeout
	var moored_crest: float = water.call("sample_hull_field", crest_point)
	_check(absf(moored_crest) < 0.004, "moored hull leaves the surrounding water still")
	var foam_code := (foam.material_override as ShaderMaterial).shader.get_code()
	_check(foam.multimesh.use_custom_data and foam.multimesh.mesh.get_surface_count() == 1 and foam_code.contains("foam_fbm") and foam_code.contains("solid_core") and foam_code.contains("shoulder_alpha"), "wake uses shader-eroded ribbons with a crisp core and translucent shoulder, not sprite dots")
	_check(foam_code.contains("stern_froth(") and foam_code.contains("foam_state.z > 0.5") and foam_code.contains("mix(0.355, 0.620, age)"), "stern froth has its own world-anchored, age-eroded shader branch without replacing either ribbon")
	water.call("emit_ripple", point, 1.35, 1.3)
	await create_timer(0.22).timeout
	var interaction_height: float = water.call("sample_interaction_displacement", point)
	var total_height: float = water.call("sample_height", point)
	var base_height: float = water.global_position.y + float(water.call("sample_base_displacement", Vector2(point.x, point.z)))
	_check(absf(interaction_height) > 0.02, "interactive height displacement")
	var interaction_residual := total_height - base_height - interaction_height - float(water.call("sample_hull_field", point))
	_check(absf(interaction_residual) < 0.0002, "ripple contributes to rendered height")

	# Teleporting the traveler must translate only the sampling window. The
	# analytic swell at fixed world positions is invariant, so there is no seam
	# or wave that jumps when the lattice re-centers on another cell.
	var invariant_probes: Array[Vector2] = [Vector2(4.1, -2.3), Vector2(35.9, 0.4), Vector2(37.0, -0.1), Vector2(0.0, 36.0)]
	var before_move: Array[float] = []
	for probe in invariant_probes:
		before_move.append(float(water.call("sample_base_displacement", probe)))
	boat.global_position = Vector3(33.10, boat.global_position.y, -7.20)
	water.call("_follow_traveler", true)
	var center := water.get("_surface_center") as Vector2
	_check(absf(center.x - 33.0) < 0.001 and absf(center.y + 7.125) < 0.001, "traveler re-centers the lattice on a whole world-space cell")
	_check((lattice.position - Vector3(center.x, 0.0, center.y)).length() < 0.00001, "rendered mesh and physics share the same lattice transform")
	var max_boundary_error := 0.0
	for index in range(invariant_probes.size()):
		max_boundary_error = maxf(max_boundary_error, absf(float(water.call("sample_base_displacement", invariant_probes[index])) - before_move[index]))
	_check(max_boundary_error < 0.000001, "swell stays stationary in world space across lattice updates")
	print("OCEAN_SMOKE_TEST ", "PASS" if _failures.is_empty() else "FAIL",
		" tile=", bounds.size, " lattice_shift=", center,
		" max_height_delta=", snappedf(max_height_delta, 0.0001),
		" normal_delta=", snappedf(normal_0.distance_to(normal_1), 0.0001),
		" wake_ribbons=", ribbon_quads, " left=", left_quads, " right=", right_quads,
		" inward_quads=", inward_quads, " wake_lane_min=", snappedf(minimum_lane_offset, 0.0001),
		" stern_quads=", stern_quads, " stern_center_error=", snappedf(stern_center_error, 0.000001),
		" shore_sites=", rest_contact["shore_sites"],
		" crest_lifted_sites=", rest_contact["crest_lifted_sites"],
		" sailing_spray=", sailing_contact["spray_active"],
		" resting_gap=", snappedf(resting_gap, 0.0001),
		" sailing_gap=", snappedf(sailing_gap, 0.0001),
		" interaction_height=", snappedf(interaction_height, 0.0001),
		" hull_crest=", snappedf(crest_height, 0.0001),
		" hull_flank=", snappedf(flank_height, 0.0001),
		" hull_wash=", snappedf(wash_height, 0.0001),
		" moored_crest=", snappedf(moored_crest, 0.0001),
		" interaction_residual=", snappedf(interaction_residual, 0.00001),
		" world_anchor_error=", snappedf(max_boundary_error, 0.000001),
		" failures=", _failures)
	quit(0 if _failures.is_empty() else 1)
