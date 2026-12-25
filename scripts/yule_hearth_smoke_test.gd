extends SceneTree
## Deterministic runtime acceptance test for the snow-hearth diorama.
## Run: godot --headless --path . --script res://scripts/yule_hearth_smoke_test.gd
## Automatic processing is paused per subsystem so physics is driven at a fixed
## 60 Hz and depth recovery is measured in virtual seconds, not wall-clock time.

var _failures := 0


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  PASS  ", message)
	else:
		_failures += 1
		push_error("YULE_SMOKE_FAIL: " + message)
		print("  FAIL  ", message)


func _step_props(scene: YuleHearth) -> void:
	for gift in scene.gifts:
		if is_instance_valid(gift):
			gift.tick(1.0 / 60.0)
	scene._solve_gift_contacts()


func _colour_energy(color: Color) -> float:
	return color.r + color.g + color.b


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# Watchdog: never leave a headless process waiting forever.
	create_timer(90.0).timeout.connect(func() -> void:
		push_error("YULE_SMOKE_TIMEOUT")
		quit(2)
	)
	var packed := load("res://scenes/yule_hearth.tscn") as PackedScene
	_check(packed != null, "new scene res://scenes/yule_hearth.tscn loads")
	if packed == null:
		quit(1)
		return
	var scene := packed.instantiate() as YuleHearth
	_check(scene != null, "root uses YuleHearth script")
	if scene == null:
		quit(1)
		return
	root.add_child(scene)
	for _i in 3:
		await process_frame

	print("[structure & shared navigation]")
	_check(scene.find_child("YuleButton", true, false) is Button, "shared navigation exposes YuleButton")
	_check(scene.gifts.size() == 11, "eleven separately imported gifts are mounted")
	_check(scene.snowman != null and scene.snow_field != null, "snowman and live snow heightfield are mounted")
	_check(scene.get_status_text() == YuleHearth.TIP_IDLE, "initial status is the idle instruction (no spawn bounce)")
	_check(scene.find_child("LiveStatus", true, false) == null and scene.find_child("HintPill", true, false) == null and scene.find_child("AlwaysBrightStarCard", true, false) == null, "instruction labels and explanatory star card are removed")
	_check(scene.find_child("ToggleObservatoryButton", true, false) is Button and scene.find_child("ToggleSceneTabsButton", true, false) is Button and scene.find_child("ToggleInterfaceButton", true, false) is Button, "dock, tab strip and master UI visibility controls exist")
	_check(not scene.toggle_observatory() and not scene._observatory_expanded and not scene._time_slider.is_visible_in_tree(), "B / dock button collapses every control row")
	_check(scene.toggle_observatory() and scene._time_slider.is_visible_in_tree(), "second dock toggle restores the controls")
	_check(not scene.toggle_scene_tabs() and not scene._switcher.get_node("SceneSwitchBar/IslandButton").visible, "Tab collapses scene destinations and pixel switch")
	_check(scene.toggle_scene_tabs() and scene._switcher.get_node("SceneSwitchBar/IslandButton").visible, "second Tab restores scene navigation")
	_check(not scene.toggle_interface() and scene._ui_hidden and not scene._observatory_dock.visible and not scene._switcher.get_node("SceneSwitchBar").visible and scene._interface_toggle_button.visible, "H hides the HUD and tabs but leaves the restore button")
	_check(scene.toggle_interface() and not scene._ui_hidden and scene._observatory_dock.visible and scene._switcher.get_node("SceneSwitchBar").visible, "second H restores the complete interface")
	var full_play_bounds := true
	for gift in scene.gifts:
		full_play_bounds = full_play_bounds and is_equal_approx(gift.play_min_x, YuleSnowField.BAKE_MIN_X) and is_equal_approx(gift.play_max_x, YuleSnowField.BAKE_MIN_X + YuleSnowField.BAKE_SPAN_X) and is_equal_approx(gift.play_min_z, YuleSnowField.BAKE_MIN_Z) and is_equal_approx(gift.play_max_z, YuleSnowField.BAKE_MIN_Z + YuleSnowField.BAKE_SPAN_Z)
	_check(full_play_bounds, "every gift can be placed across the complete diorama plinth")
	var boundary_gift := scene.gifts[0]
	boundary_gift.grab(Vector3.ZERO)
	boundary_gift.set_hold_target(Vector3(-10.0, 0.3, -10.0))
	var rear_left := boundary_gift.held_target
	boundary_gift.set_hold_target(Vector3(10.0, 0.3, 10.0))
	var front_right := boundary_gift.held_target
	_check(rear_left.x >= boundary_gift.play_min_x and rear_left.z >= boundary_gift.play_min_z and front_right.x <= boundary_gift.play_max_x and front_right.z <= boundary_gift.play_max_z and rear_left.distance_to(front_right) > 1.5, "held gifts reach distant front/rear regions without escaping the plinth")
	var outside_wall := true
	for rect in boundary_gift.solid_rects:
		var expanded := rect.grow(boundary_gift.collision_radius)
		outside_wall = outside_wall and not (rear_left.x > expanded.position.x and rear_left.x < expanded.end.x and rear_left.z > expanded.position.y and rear_left.z < expanded.end.y)
	_check(outside_wall, "rear-corner placement chooses a valid point outside cottage walls")
	boundary_gift.release()
	scene.reset_props()
	var roof_repair := scene.find_child("Yule_RoofRepair_FrontGable", true, false) as MeshInstance3D
	_check(roof_repair != null and roof_repair.mesh != null and roof_repair.mesh.get_faces().size() / 3 == 56 and roof_repair.material_override == scene._painted_material, "source-missing front gable is mounted as a closed 56-triangle local repair")

	# Take deterministic control. In the real scene _process forwards delta to all
	# of these; manual ticks below exercise the exact same production methods.
	scene.set_process(false)
	scene.snow_field.set_process(false)
	scene.snowfall.set_process(false)
	scene.snowman.set_process(false)
	for gift in scene.gifts:
		gift.set_process(false)

	print("[1 · active snowfall]")
	_check(scene.snowfall.get_flake_count() == YuleSnowfall.FLAKE_COUNT and YuleSnowfall.FLAKE_COUNT > 300, "GPU MultiMesh owns hundreds of independent flakes")
	var before := scene.snowfall.get_flake_position(7)
	scene.snowfall.tick(0.25)
	var after := scene.snowfall.get_flake_position(7)
	var fell := before.y - after.y
	if fell < -1.0:
		fell += YuleSnowfall.DOMAIN_MAX_Y - YuleSnowfall.DOMAIN_MIN_Y
	_check(fell > 0.005, "flakes actually fall and wrap vertically (dy=%.4f)" % fell)
	_check(absf(after.x - before.x) > 0.0001, "flakes also sway sideways in wind")
	var resume := scene.toggle_snowfall()
	_check(resume == false and not scene.snowfall.falling, "Space/toggle pauses falling snow (retains visible flakes)")
	scene.toggle_snowfall()
	_check(scene.snowfall.falling, "second toggle resumes snowfall")
	scene.snowfall_amount = 0.5
	_check(scene.snowfall.multimesh.visible_instance_count == 230, "snowfall_amount scales the visible flake count")
	scene.snowfall_amount = 1.0
	# v2: every billboard samples a soft circular RGBA flake, never a square card.
	var flake_image := scene.snowfall.flake_texture.get_image()
	_check(flake_image.get_size() == Vector2i(64, 64), "snowfall uses the procedural 64x64 snowflake sprite")
	var centre_alpha := flake_image.get_pixel(32, 32).a
	var corner_alpha := flake_image.get_pixel(0, 0).a
	var rim_alpha := flake_image.get_pixel(32, 3).a
	_check(centre_alpha > 0.98 and corner_alpha < 0.001 and rim_alpha > 0.02 and rim_alpha < 0.8, "snowflake is a frosted round disc with transparent corners (centre %.2f, rim %.2f, corner %.2f)" % [centre_alpha, rim_alpha, corner_alpha])
	var left_a := flake_image.get_pixel(17, 32).a
	var right_a := flake_image.get_pixel(46, 32).a
	_check(absf(left_a - right_a) < 0.04 and left_a > 0.0 and right_a > 0.0, "snowflake silhouette is circular around both horizontal radii")
	var snow_quad := scene.snowfall.multimesh.mesh as QuadMesh
	var flake_mat := snow_quad.material as StandardMaterial3D if snow_quad != null else null
	_check(flake_mat != null and flake_mat.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED and flake_mat.albedo_texture == scene.snowfall.flake_texture, "billboards keep the round texture facing the camera at every orbit angle")

	print("[2 · mouse-carved thick snow + 0.5 s recovery]")
	var field := scene.snow_field
	_check(is_equal_approx(field.RECOVERY_SECONDS, 0.5) and is_equal_approx(scene.snow_recovery_seconds, 0.5), "recovery time is exported as 0.50 s")
	_check(field.SNOWPACK_THICKNESS >= 0.06 and field.SNOWPACK_THICKNESS < 0.12, "snowpack is a conforming powder bed over lowered ground (%.3f m), never roof-high" % field.SNOWPACK_THICKNESS)
	var probe := Vector2(0.24, 0.88)
	var baseline := field.surface_height(probe.x, probe.y)
	var cam := scene.main_camera
	var start_px := cam.unproject_position(Vector3(probe.x, field.SURFACE_Y, probe.y))
	var stamps_before := field.stamp_events_total
	scene.simulate_pointer_press(start_px, true)
	_check(scene._stroke_active and scene.get_held_gift() == null, "Shift+left press on empty snow starts a carve stroke, not a prop drag")
	_check(scene.get_status_text() == YuleHearth.TIP_CARVING, "status explains the 0.5 s snow recovery")
	var route: Array[Vector2] = [probe]
	for i in range(1, 7):
		route.append(Vector2(0.24 - 0.042 * i, 0.88 - 0.006 * i))
	for p in route:
		scene.simulate_pointer_drag(cam.unproject_position(Vector3(p.x, field.SURFACE_Y, p.y)))
	_check(field.stamp_events_total > stamps_before, "pointer drag stamps the live sandbox (%d stamps)" % (field.stamp_events_total - stamps_before))
	var deepest := field.max_active_depth()
	var center_depth := field.depression_at(probe.x, probe.y)
	_check(deepest > 0.045 and center_depth > 0.02, "trail visibly collapses into snow (max %.3f m, probe %.3f m)" % [deepest, center_depth])
	_check(field.surface_height(probe.x, probe.y) < baseline - 0.02, "top surface height drops under the cursor")
	scene.simulate_pointer_release()
	_check(not scene._stroke_active, "releasing the mouse ends the trail")
	var half_depth := field.depression_at(probe.x, probe.y)
	field.tick(0.25)
	var quarter_depth := field.depression_at(probe.x, probe.y)
	_check(quarter_depth < half_depth and quarter_depth > 0.002, "at 0.25 s the trough is recovering but still visible (%.4f → %.4f m)" % [half_depth, quarter_depth])
	field.tick(0.24)
	_check(field.active_cell_count() > 0, "still active at 0.49 s (before the half-second deadline)")
	var recoveries_before := field.recovery_events_total
	field.tick(0.02)
	_check(field.active_cell_count() == 0 and field.max_active_depth() == 0.0, "by 0.51 s every carved cell is fully recovered")
	_check(field.recovery_events_total > recoveries_before, "recovery cycle event was emitted")
	_check(absf(field.surface_height(probe.x, probe.y) - baseline) < 0.00001, "surface returns exactly to its drifted baseline")
	# A second stroke proves the map is reusable after recovery.
	scene.simulate_pointer_press(start_px, true)
	_check(field.max_active_depth() > 0.01, "snow can be carved again after recovery")
	scene.simulate_pointer_release()
	field.tick(0.51)

	print("[3 · pick up a gift, drag, release, elastic fall]")
	var chosen: YuleGift = null
	var chosen_px := Vector2.ZERO
	for gift in scene.gifts:
		var px := cam.unproject_position(gift.center)
		var origin := cam.project_ray_origin(px)
		var dir := cam.project_ray_normal(px).normalized()
		var gift_depth := gift.ray_pick_distance(origin, dir)
		var tree_hit := scene._tree_ray_distance(origin, dir)
		var snowman_hit: float = scene.snowman.ray_pick_distance(origin, dir)
		var nearest := scene._pick_gift(origin, dir) == gift and (tree_hit < 0.0 or gift_depth <= tree_hit)
		nearest = nearest and (snowman_hit < 0.0 or gift_depth <= snowman_hit)
		if nearest and scene._ray_to_snow(px) != null:
			chosen = gift
			chosen_px = px
			break
	_check(chosen != null, "at least one gift wins nearest-surface picking and is clickable from the hero camera")
	if chosen != null:
		var start_center := chosen.center
		scene.simulate_pointer_press(chosen_px)
		_check(chosen.grabbed and scene.get_held_gift() == chosen, "mouse press picks up the hovered gift")
		_check(scene.get_status_text() == YuleHearth.TIP_GIFT_HOLD, "status switches to 'held' feedback")
		for _i in 24:
			chosen.tick(1.0 / 60.0)
		_check(chosen.center.y > start_center.y + 0.025, "spring lifts the parcel into the hand (+%.3f m)" % (chosen.center.y - start_center.y))
		scene.simulate_pointer_drag(chosen_px + Vector2(38, -28))
		for _i in 45:
			chosen.tick(1.0 / 60.0)
		_check(chosen.center.x > start_center.x + 0.015 and chosen.center.y > start_center.y + 0.045, "dragging moves the parcel right and higher")
		_check(scene.get_status_text() == YuleHearth.TIP_GIFT_HOLD, "status remains 'held' while dragging")
		var shadows_before := chosen.bounce_count
		scene.simulate_pointer_release()
		_check(not chosen.grabbed and scene.get_held_gift() == null, "releasing the mouse drops the gift")
		var fell_down := false
		var min_squash := 1.0
		var rebound_height := 0.0
		for _i in 240:
			chosen.tick(1.0 / 60.0)
			if chosen.velocity.y < -0.05:
				fell_down = true
			min_squash = minf(min_squash, chosen.squash)
			if chosen.bounce_count > shadows_before:
				var bottom_above_snow := chosen.center.y - field.surface_height(chosen.center.x, chosen.center.z) - chosen.base_half_height * chosen.squash
				rebound_height = maxf(rebound_height, bottom_above_snow)
		_check(fell_down, "gravity accelerates the released gift downward")
		_check(chosen.bounce_count > shadows_before, "gift makes real elastic floor contacts (%d)" % (chosen.bounce_count - shadows_before))
		_check(min_squash < 0.94 and min_squash > 0.48, "impact compresses the volume-preserving squash shape (min %.3f)" % min_squash)
		_check(rebound_height > 0.01, "restitution visibly rebounds the gift above the snow (%.3f m)" % rebound_height)
		_check(scene.get_status_text().contains("Q弹"), "bounce emits the Q-elastic feedback message")
		var rest_y := chosen.center.y
		for _i in 180:
			chosen.tick(1.0 / 60.0)
		_check(absf(chosen.center.y - rest_y) < 0.08, "damped springs settle rather than jitter forever")
		scene.reset_props()
		_check(chosen.center.distance_to(start_center) < 0.001 and absf(chosen.squash - 1.0) < 0.001, "R / reset_props restores the original parcel and rest pose")

	print("[4 · click snowman → hop, landing squash and wobble]")
	var snowman := scene.snowman
	var snowman_px := cam.unproject_position(snowman.position + Vector3.UP * snowman.base_half_height * snowman.squash)
	scene.simulate_pointer_press(snowman_px)
	scene.simulate_pointer_release()
	_check(snowman.click_count == 1, "a left click (press + release without dragging) hits the snowman hit sphere (clicks=%d)" % snowman.click_count)
	_check(scene.get_status_text().begins_with(YuleHearth.TIP_SNOWMAN_HIT), "snowman click emits its interactive feedback")
	var peak_hop := 0.0
	var min_jelly := 1.0
	var max_wobble := 0.0
	for _i in 240:
		snowman.tick(1.0 / 60.0)
		peak_hop = maxf(peak_hop, snowman.hop)
		min_jelly = minf(min_jelly, snowman.squash)
		max_wobble = maxf(max_wobble, absf(snowman.wobble))
	_check(peak_hop > 0.12, "snowman launches into a real hop (peak %.3f m)" % peak_hop)
	_check(snowman.landing_count >= 1, "snowman lands back on the snowfield (%d landing)" % snowman.landing_count)
	_check(min_jelly < 0.92 and min_jelly > 0.35, "soft body squashes on impact (min scaleY %.3f)" % min_jelly)
	_check(max_wobble > 0.06, "snowman wobbles elastically after click (peak %.1f deg)" % rad_to_deg(max_wobble))
	snowman.click()
	_check(snowman.click_count == 2 and snowman.vertical_velocity > 0.1 and not snowman.grounded, "repeated click re-launches the snowman")
	scene.reset_props()
	_check(snowman.hop == 0.0 and is_equal_approx(snowman.squash, 1.0) and absf(snowman.wobble) < 0.001, "reset restores snowman rest pose")

	print("[5 · winter lighting rig]")
	var env := scene.environment
	_check(scene.world_environment != null and env != null and env.background_mode == Environment.BG_SKY, "WorldEnvironment renders the night sky")
	_check(env.tonemap_mode == Environment.TONE_MAPPER_ACES and env.glow_enabled and env.glow_intensity > 0.0, "ACES tonemapping and bloom are enabled")
	var forward_plus := RenderingServer.get_current_rendering_method() == "forward_plus"
	_check(env.ssao_enabled == forward_plus and env.volumetric_fog_enabled == forward_plus, "SSAO and volumetric fog are enabled only on Forward+ (current renderer: %s)" % RenderingServer.get_current_rendering_method())
	_check(scene.moon_light != null and scene.moon_light.shadow_enabled and scene.moon_light.visible, "cool directional moon/key light casts shadows")
	_check(scene.window_lights.size() == 3, "three warm interior window practicals are present")
	for i in scene.window_lights.size():
		var shaft := scene.window_lights[i]
		_check(shaft is SpotLight3D and shaft.visible and shaft.light_projector != null and shaft.light_energy > 0.1, "window beam %d is an active cookie-projected spotlight (energy %.2f)" % [i, shaft.light_energy])
		_check(shaft.light_energy < scene.moon_light.light_energy * 16.0, "window %d stays a warm accent, not a flat floodlight" % i)
	var shadowed_beams := 0
	for shaft in scene.window_lights:
		if shaft.shadow_enabled:
			shadowed_beams += 1
	_check(shadowed_beams >= 2, "the main warm window shafts cast shadows (%d of 3)" % shadowed_beams)
	_check(scene.lantern_lights.size() >= 2, "foreground lanterns add local warm bounce light")
	var original_energy := scene.window_lights[0].light_energy
	scene.warm_glow = 1.5
	_check(is_equal_approx(scene.window_lights[0].light_energy, original_energy * 1.5), "warm_glow export drives real light energies")
	scene.warm_glow = 1.0
	_check(scene._tree_material != null and scene._tree_material.shader != null and scene._tree_material.shader.code.contains("wind_time") and scene._tree_material.shader.code.contains("wind_strength"), "tree uses the vertex wind shader with a shared, testable wind clock")
	scene.wind_strength = 1.8
	_check(is_equal_approx(float(scene._tree_material.get_shader_parameter("wind_strength")), 0.072), "wind_strength export drives shader displacement amplitude")
	scene.wind_strength = 1.0

	# --------------------------------------------------------------------------
	# v2 — fixed 45-degree diorama camera, aurora village sky, living tree,
	# controllable practical lights, 24-hour sun/moon theatre and parcel physics.
	# --------------------------------------------------------------------------
	print("[6 · free mouse orbit, wheel zoom, right-drag pan + Q/E]")
	var orbit_before := scene.get_orbit_degrees()
	var cam_pos_before := cam.global_position
	var orbit_radius := cam_pos_before.distance_to(YuleHearth.CAMERA_TARGET)
	_check(absf(scene.get_camera_pitch_degrees() - 45.0) < 0.02, "hero camera starts at the fixed 45-degree diorama pitch (%.3f°)" % scene.get_camera_pitch_degrees())
	var e_tap := InputEventKey.new()
	e_tap.keycode = KEY_E
	e_tap.pressed = true
	scene._unhandled_input(e_tap)
	_check(absf(wrapf(scene.get_orbit_degrees() - orbit_before, -180.0, 180.0) - 8.0) < 0.02, "E taps orbit clockwise by 8 degrees")
	var q_tap := InputEventKey.new()
	q_tap.keycode = KEY_Q
	q_tap.pressed = true
	scene._unhandled_input(q_tap)
	_check(absf(wrapf(scene.get_orbit_degrees() - orbit_before, -180.0, 180.0)) < 0.02, "Q taps orbit counter-clockwise by 8 degrees")
	var orbit_ok := true
	var seen_sectors: Dictionary = {}
	for _i in 45:
		scene._unhandled_input(e_tap)
		seen_sectors[int(floor(scene.get_orbit_degrees() / 45.0)) % 8] = true
		orbit_ok = orbit_ok and absf(scene.get_camera_pitch_degrees() - 45.0) < 0.02
		orbit_ok = orbit_ok and absf(cam.global_position.distance_to(YuleHearth.CAMERA_TARGET) - orbit_radius) < 0.001
		orbit_ok = orbit_ok and absf(cam.global_position.distance_to(YuleHearth.CAMERA_TARGET) - orbit_radius) < 0.001
		orbit_ok = orbit_ok and absf(scene._orbit_angle) <= PI + 0.0001
	_check(orbit_ok and seen_sectors.size() == 8, "45 E taps visit all 8 sectors of a full 360° orbit while pitch and radius stay locked")
	_check(absf(wrapf(scene.get_orbit_degrees() - orbit_before, -180.0, 180.0)) < 0.02, "full orbit wraps cleanly back to the starting azimuth")
	_check(absf(cam.h_offset - YuleHearth.CAMERA_H_OFFSET) < 0.001, "composition offset remains stable while orbiting")
	scene.reset_view()
	_check(cam.global_position.distance_to(cam_pos_before) < 0.001 and absf(scene.get_orbit_degrees() - orbit_before) < 0.01, "V / reset_view returns to the authored three-quarter view")
	var mouse_orbit_before := scene.get_orbit_degrees()
	scene.simulate_pointer_press(start_px)
	_check(scene._left_orbit_pending and not scene._stroke_active, "ordinary empty left press arms orbit instead of carving")
	scene.simulate_pointer_drag(start_px + Vector2(80.0, -40.0))
	_check(scene._left_orbit_active and absf(wrapf(scene.get_orbit_degrees() - mouse_orbit_before, -180.0, 180.0) + 28.8) < 0.02 and absf(scene.get_camera_pitch_degrees() - 56.2) < 0.02, "left drag rotates 360° yaw and adjusts elevation")
	scene.simulate_pointer_release()
	_check(not scene._left_orbit_active and not scene._left_orbit_pending, "left release ends the camera drag cleanly")
	scene.reset_view()
	var event_orbit_before := scene.get_orbit_degrees()
	var orbit_press := InputEventMouseButton.new()
	orbit_press.button_index = MOUSE_BUTTON_LEFT
	orbit_press.pressed = true
	orbit_press.position = start_px
	scene._unhandled_input(orbit_press)
	var orbit_motion := InputEventMouseMotion.new()
	orbit_motion.position = start_px + Vector2(120.0, -35.0)
	orbit_motion.relative = Vector2(120.0, -35.0)
	scene._unhandled_input(orbit_motion)
	var orbit_release := InputEventMouseButton.new()
	orbit_release.button_index = MOUSE_BUTTON_LEFT
	orbit_release.pressed = false
	orbit_release.position = orbit_motion.position
	scene._unhandled_input(orbit_release)
	_check(absf(wrapf(scene.get_orbit_degrees() - event_orbit_before, -180.0, 180.0) + 43.2) < 0.02 and absf(scene.get_camera_pitch_degrees() - 54.8) < 0.02 and not scene._left_orbit_pending, "real left mouse events drive free orbit and release cleanly")
	scene.reset_view()
	var distance_before := scene._camera_distance
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = start_px
	scene._unhandled_input(wheel)
	_check(scene._camera_distance < distance_before and scene._camera_distance >= YuleHearth.CAMERA_MIN_DISTANCE, "wheel-up zooms toward the diorama within safe limits")
	var pan_before := scene._camera_pan
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	right.position = start_px
	scene._unhandled_input(right)
	var pan_motion := InputEventMouseMotion.new()
	pan_motion.position = start_px + Vector2(32.0, 10.0)
	pan_motion.relative = Vector2(32.0, 10.0)
	scene._unhandled_input(pan_motion)
	right = InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = false
	right.position = pan_motion.position
	scene._unhandled_input(right)
	_check(scene._camera_pan.distance_to(pan_before) > 0.01 and not scene._right_pan_active, "right drag pans the camera and release ends panning")
	scene.pitch_by(1000.0)
	_check(is_equal_approx(scene.get_camera_pitch_degrees(), YuleHearth.CAMERA_MAX_PITCH_DEGREES), "vertical orbit clamps before crossing the ground")
	scene.reset_view()
	_check(is_equal_approx(scene._camera_distance, YuleHearth.CAMERA_DISTANCE) and scene._camera_pan == Vector3.ZERO and is_equal_approx(scene.get_camera_pitch_degrees(), 45.0), "V resets yaw, pitch, zoom and pan together")

	print("[7 · analytic aurora village backdrop + day/night controls]")
	var sky := env.sky
	_check(sky != null and sky.process_mode == Sky.PROCESS_MODE_REALTIME and sky.radiance_size == Sky.RADIANCE_SIZE_128, "procedural sky is live with a compact 128 px radiance map")
	var sky_code := scene.sky_material.shader.code if scene.sky_material != null and scene.sky_material.shader != null else ""
	_check(sky_code.contains("aurora_curtain") and sky_code.contains("ribbon") and sky_code.contains("sun_visible") and sky_code.contains("moon_visible"), "sky shader paints curtains/rays plus Sun and Moon entirely on the GPU")
	_check(not sky_code.contains("sampler2D") and not sky_code.contains("texture("), "aurora backdrop is analytic: zero painted-sky image textures or blur-chain fetches")
	var astro := scene.celestial
	_check(astro != null and absf(astro.time_of_day - 22.0) < 0.001 and astro.get_clock_text() == "22:00" and astro.get_phase_name() == "极光夜", "diorama opens at 22:00 in the aurora-night phase")
	var night_ambient := env.ambient_light_energy
	_check(astro.daylight < 0.01 and astro.night_factor > 0.98 and scene.moon_light.light_energy > 0.08, "22:00 has a real cool moon light and high night factor")
	_check(float(astro.get_sky_uniform("moon_visible")) > 0.1 and float(astro.get_sky_uniform("daylight")) < 0.01 and scene.sun_light.visible == false, "Moon is painted above the village while the daylight Sun is silent")
	scene._on_time_slider_changed(12.0)
	_check(absf(astro.time_of_day - 12.0) < 0.001 and astro.get_clock_text() == "12:00" and astro.get_phase_name() == "晴昼", "time slider moves the rig to high noon (12:00 / 晴昼)")
	_check(scene.sun_light.visible and scene.sun_light.light_energy > 1.5 and scene.moon_light.light_energy < 0.001, "the Sun becomes the dominant shadow-casting directional light at noon")
	_check(float(astro.get_sky_uniform("daylight")) > 0.98 and absf(float(astro.get_sky_uniform("sun_azimuth"))) < 0.001, "sky daylight/sun uniforms follow the clock")
	_check(env.ambient_light_energy > night_ambient + 0.2 and env.glow_intensity < 0.4, "daylight brightens ambient fill and reduces night bloom")
	scene._on_time_slider_changed(9.0)
	var morning_sun_dir := scene.sun_light.global_position.normalized()
	scene._on_time_slider_changed(15.0)
	var afternoon_sun_dir := scene.sun_light.global_position.normalized()
	_check(morning_sun_dir.dot(afternoon_sun_dir) < 0.92, "Sun direction actually travels across the sky from morning to afternoon (dot %.3f)" % morning_sun_dir.dot(afternoon_sun_dir))
	scene._on_time_slider_changed(6.0)
	_check(astro.get_phase_name() == "破晓" and astro.twilight > 0.95 and scene.sun_light.light_energy < 0.01, "06:00 paints a warm dawn horizon before direct sun energy arrives")
	scene._on_time_slider_changed(18.0)
	_check(astro.get_phase_name() == "晚霞" and astro.twilight > 0.95 and scene.sun_light.light_energy < 0.01, "18:00 returns through crimson sunset with direct sun off")
	scene._on_time_slider_changed(22.0)
	scene._on_flow_button_toggled(true)
	var before_flow := astro.time_of_day
	for _i in 10:
		astro.step(0.2)
	var after_flow := astro.time_of_day
	_check(astro.time_flow_enabled and scene._flow_button.button_pressed and is_equal_approx(after_flow - before_flow, 0.72), "Auto-flow advances the 24h clock and keeps the slider/button in sync (+%.3f h)" % (after_flow - before_flow))
	_check(scene._time_slider.value >= 22.699 and scene._clock_label.text == "22:43", "observer clock and time strip visibly follow automatic flow")
	scene._on_flow_button_toggled(false)
	var frozen_at := astro.time_of_day
	for _i in 8:
		astro.step(0.2)
	_check(not astro.time_flow_enabled and is_equal_approx(astro.time_of_day, frozen_at), "pausing automatic flow freezes the clock at its current hour")
	scene._on_time_slider_changed(22.0)
	_check(absf(float(astro.get_sky_uniform("daylight"))) < 0.001 and scene.moon_light.light_energy > 0.08, "returning to 22:00 restores the aurora theatre")

	print("[8 · windows, flashing fairy lights, ever-bright golden star]")
	var td: YuleTreeDressing = scene.tree_dressing
	var star_node := scene.find_child("Yule_TopStar_AlwaysBright", true, false) as MeshInstance3D
	var star_halo := scene.find_child("Yule_TopStar_Glow", true, false) as MeshInstance3D
	var star_light := scene.find_child("Yule_TopStar_WarmLight", true, false) as OmniLight3D
	var star_energy := float(scene._star_material.get_shader_parameter("emission_energy"))
	var star_tint: Color = scene._star_material.get_shader_parameter("gold_tint")
	_check(star_node != null and star_node.visible and star_energy > 1.0 and star_tint.r > 0.95 and star_tint.g > 0.5 and star_tint.b < 0.3, "real gold five-point star is mounted with a warm HDR emission (%.2f×)" % star_energy)
	_check(star_halo != null and star_halo.visible and star_light != null and star_light.visible and star_light.light_energy > 0.0, "star has a visible additive halo and an independent warm practical light")
	var first_window_energy := scene.window_lights[0].light_energy
	scene._on_window_button_toggled(false)
	var windows_dark := true
	for shaft in scene.window_lights:
		windows_dark = windows_dark and not shaft.visible and shaft.light_energy < 0.001
	for lamp in scene.lantern_lights:
		windows_dark = windows_dark and not lamp.visible
	_check(not scene.practical_lights_enabled and windows_dark and not scene._window_button.button_pressed, "window switch genuinely turns off all three spotlights and lanterns")
	_check(scene._painted_material.emission_energy_multiplier < 0.12 and scene._painted_material.emission_energy_multiplier > 0.05, "switching windows off suppresses painted window emission without blacking out the model")
	td.advance(0.05)
	var fairy_glow_when_windows_off := 0.0
	for i in td.LIGHT_COUNT:
		fairy_glow_when_windows_off += _colour_energy(td.get_halo_color(i))
	_check(fairy_glow_when_windows_off > 5.0 and td.fairy_enabled, "fairy lights remain lit independently while windows are off")
	_check(is_equal_approx(float(scene._star_material.get_shader_parameter("emission_energy")), star_energy) and star_node.visible, "top star stays at constant emission when the windows go dark")
	scene._on_fairy_button_toggled(false)
	var fairy_energy_off := 0.0
	for i in td.LIGHT_COUNT:
		fairy_energy_off += _colour_energy(td.get_halo_color(i))
	_check(not td.fairy_enabled and not scene._fairy_button.button_pressed and fairy_energy_off < 0.0001, "fairy switch turns off all 36 living-bulb halos independently of the windows")
	_check(is_equal_approx(float(scene._star_material.get_shader_parameter("emission_energy")), star_energy) and star_node.visible, "star remains constant and visible with both practical-light banks switched off")
	scene._on_window_button_toggled(true)
	_check(scene.practical_lights_enabled and scene.window_lights[0].visible and absf(scene.window_lights[0].light_energy - first_window_energy) < 0.001, "window switch restores the authored warm practical-light energies")
	_check(scene._glow_label.text == "100%", "warm-glow readout stays synchronised after toggling the banks")
	scene._on_fairy_button_toggled(true)
	_check(td.fairy_enabled and scene._fairy_button.button_pressed and _colour_energy(td.get_halo_color(0)) > 0.02, "fairy switch restores the coloured bulbs immediately")
	var bulb_min: Array[float] = []
	var bulb_max: Array[float] = []
	for _i in td.LIGHT_COUNT:
		bulb_min.append(INF)
		bulb_max.append(0.0)
	for _f in 240:
		td.advance(1.0 / 60.0)
		for i in td.LIGHT_COUNT:
			var halo := td.get_halo_color(i)
			var luma := maxf(halo.r, maxf(halo.g, halo.b))
			bulb_min[i] = minf(bulb_min[i], luma)
			bulb_max[i] = maxf(bulb_max[i], luma)
	var twinkling_bulbs := 0
	var deepest_swing := 0.0
	for i in td.LIGHT_COUNT:
		if bulb_min[i] > 0.02 and bulb_max[i] > 0.05:
			var swing := (bulb_max[i] - bulb_min[i]) / bulb_max[i]
			deepest_swing = maxf(deepest_swing, swing)
			if swing > 0.25:
				twinkling_bulbs += 1
	_check(twinkling_bulbs >= 24 and deepest_swing > 0.55, "fairy bulbs independently brighten and dim over time (%d/36 swing >25%%, deepest %.0f%%)" % [twinkling_bulbs, deepest_swing * 100.0])
	_check(is_equal_approx(float(scene._star_material.get_shader_parameter("emission_energy")), star_energy), "star emission is unaffected by fairy blinking")

	print("[9 · gradual canopy snow + click-to-shake Q-elastic tree]")
	td.reset_snow(0.18, true)
	td.accumulation_enabled = true
	var caps_start := td.get_visible_cap_count()
	var emitted_before := td.shed_particles_emitted
	for _i in 50:
		td.advance(0.1)
	var accum_mid := td.accumulation
	var caps_mid := td.get_visible_cap_count()
	_check(absf(accum_mid - 0.3466667) < 0.002 and accum_mid > 0.345, "tree snow accumulates gradually by the clock (5 s virtual: 0.180 → %.3f)" % accum_mid)
	_check(caps_start >= 1 and caps_mid > caps_start and caps_mid < td.CAP_COUNT, "more snow pillows appear as accumulation crosses their thresholds (%d → %d of %d)" % [caps_start, caps_mid, td.CAP_COUNT])
	for _i in 250:
		td.advance(0.1)
	_check(td.accumulation > 0.99 and td.get_visible_cap_count() == td.CAP_COUNT, "after about half a minute the crown reaches its full set of %d pillowy snow caps" % td.CAP_COUNT)
	td.reset_snow(0.18, true)
	var tree_px := cam.unproject_position(scene.tree_rig.global_transform * Vector3(0.0, 0.31, 0.0))
	var tree_origin := cam.project_ray_origin(tree_px)
	var tree_dir := cam.project_ray_normal(tree_px).normalized()
	var tree_depth := scene._tree_ray_distance(tree_origin, tree_dir)
	var occluding_gift := scene._pick_gift(tree_origin, tree_dir)
	_check(tree_depth > 0.0 and (occluding_gift == null or tree_depth < occluding_gift.ray_pick_distance(tree_origin, tree_dir)), "visible canopy wins depth arbitration against an oversized nearby gift pick sphere")
	var shakes_before := td.shake_count
	scene.simulate_pointer_press(tree_px)
	scene.simulate_pointer_release()
	_check(td.shake_count == shakes_before + 1 and not scene._stroke_active and scene.get_held_gift() == null, "a real left click on the tree clicks the tree, not a snow stroke or gift drag")
	_check(td.shed_particles_emitted > emitted_before and td.get_active_shed_count() >= 10, "tap releases a finite flurry of snow flakes (%d active)" % td.get_active_shed_count())
	var accum_shaken := td.accumulation
	_check(accum_shaken < 0.18 * 0.30 and scene.get_status_text().contains("抖落"), "visible canopy snow is knocked down while a thin dusting remains (%.3f → %.3f)" % [0.18, accum_shaken])
	var first_shed := -1
	for i in td.SHED_COUNT:
		if td._shed_active[i]:
			first_shed = i
			break
	var shed_start_y := td._shed_pos[first_shed].y if first_shed >= 0 else 0.0
	var shed_did_fall := false
	var peak_wobble_deg := 0.0
	var peak_pulse := 0.0
	var peak_rotation := 0.0
	for _i in 360:
		td.advance(1.0 / 60.0)
		peak_wobble_deg = maxf(peak_wobble_deg, td.get_wobble_degrees())
		peak_pulse = maxf(peak_pulse, absf(td.pulse))
		peak_rotation = maxf(peak_rotation, scene.tree_rig.rotation.length())
		if first_shed >= 0 and td._shed_active[first_shed] and td._shed_pos[first_shed].y < shed_start_y - 0.012:
			shed_did_fall = true
	_check(first_shed >= 0 and shed_did_fall, "loosened snow specks accelerate downward and fall off the branches")
	_check(peak_wobble_deg > 1.0 and peak_wobble_deg < 15.0 and peak_rotation > 0.017, "clicked tree gives a gentle elastic wobble around its trunk (peak %.2f°)" % peak_wobble_deg)
	_check(peak_pulse > 0.025 and peak_pulse < 0.22, "whole crown compresses and rebounds like a soft spring (peak %.1f%%)" % (peak_pulse * 100.0))
	_check(td.get_wobble_degrees() < 0.05 and absf(td.pulse) < 0.001 and td.get_active_shed_count() == 0, "wobble damps back to rest and the shed pool empties within six virtual seconds")
	_check(td.accumulation > accum_shaken + 0.15, "after shaking, fresh snow begins accumulating again (%.3f → %.3f)" % [accum_shaken, td.accumulation])

	print("[10 · parcel-to-parcel collisions and a three-gift stack]")
	scene.reset_props()
	var lower := scene.gifts[3]
	var middle := scene.gifts[0]
	var top := scene.gifts[4]
	var pile_x := 0.24
	var pile_z := 1.00
	lower.reset_to_home()
	lower.center = Vector3(pile_x, field.support_height(pile_x, pile_z, lower.get_half_width_x(), lower.get_half_width_z()) + lower.base_half_height, pile_z)
	lower.velocity = Vector3.ZERO
	lower.grabbed = false
	for _i in 24:
		_step_props(scene)
	_check(lower.is_visually_grounded() and absf(lower.center.x - pile_x) < 0.03, "base parcel settles squarely on the open foreground snow (%.3f, %.3f)" % [lower.center.x, lower.center.z])
	middle.reset_to_home()
	middle.center = Vector3(lower.center.x + 0.005, lower.get_top_y() + middle.base_half_height + 0.24, lower.center.z - 0.004)
	middle.velocity = Vector3.ZERO
	middle.squash = 1.0
	middle.supported_by = null
	var stack_hits_before := middle.stack_bounce_count
	var lower_jiggle_min := 1.0
	var middle_squash_min := 1.0
	var first_contact_y := 0.0
	var stack_rebound_peak := 0.0
	var stack_peak_impact := 0.0
	for _i in 300:
		_step_props(scene)
		stack_peak_impact = maxf(stack_peak_impact, middle.last_impact_speed)
		if middle.stack_bounce_count > stack_hits_before:
			if first_contact_y == 0.0:
				first_contact_y = middle.center.y
			stack_rebound_peak = maxf(stack_rebound_peak, middle.center.y - first_contact_y)
			lower_jiggle_min = minf(lower_jiggle_min, lower.squash)
			middle_squash_min = minf(middle_squash_min, middle.squash)
	_check(middle.stack_bounce_count > stack_hits_before and stack_peak_impact > 0.8, "falling upper parcel strikes the support with a real solved contact (peak %.2f m/s)" % stack_peak_impact)
	_check(middle.supported_by == lower and middle.center.y > lower.center.y + lower.get_half_height() + middle.get_half_height() * 0.30, "second parcel is physically supported by the first, not hovering or passing through")
	var stack_gap := middle.get_bottom_y() - lower.get_top_y()
	_check(absf(stack_gap) < 0.012 and absf(middle.center.x - lower.center.x) < 0.035 and absf(middle.center.z - lower.center.z) < 0.035, "stacked footprints remain aligned with negligible contact penetration (gap %.4f m)" % stack_gap)
	_check(stack_rebound_peak > 0.012 and middle_squash_min < 0.93, "support impact rebounds and squashes the upper soft parcel (rebound +%.3f m, min squash %.3f)" % [stack_rebound_peak, middle_squash_min])
	_check(lower_jiggle_min < 0.985 and lower.is_visually_grounded() and middle.is_visually_grounded(), "reaction impulse makes the lower parcel jiggle and both settle under gravity")
	_check(scene.get_status_text().contains("礼物堆"), "stack contact reports the elastic stacking feedback")
	# A third parcel lands on the two-high pile; both lower layers must stay put.
	top.reset_to_home()
	var top_offset_x := 0.004
	var top_offset_z := 0.003
	top.center = Vector3(middle.center.x + top_offset_x, middle.get_top_y() + top.base_half_height + 0.15, middle.center.z + top_offset_z)
	top.velocity = Vector3.ZERO
	top.squash = 1.0
	top.supported_by = null
	var top_hits_before := top.stack_bounce_count
	var lower_pos_before := lower.center
	var middle_pos_before := middle.center
	var top_rebound_peak := 0.0
	var top_first_y := 0.0
	for _i in 360:
		_step_props(scene)
		if top.stack_bounce_count > top_hits_before:
			if top_first_y == 0.0:
				top_first_y = top.center.y
			top_rebound_peak = maxf(top_rebound_peak, top.center.y - top_first_y)
	_check(top.stack_bounce_count > top_hits_before and top_rebound_peak > 0.006, "third gift also bounces softly on the pile (rebound +%.3f m)" % top_rebound_peak)
	_check(top.supported_by == middle and middle.supported_by == lower, "three-body support chain is lower ← middle ← top")
	_check(top.get_bottom_y() >= middle.get_top_y() - 0.006 and middle.get_bottom_y() >= lower.get_top_y() - 0.006 and top.center.y > middle.center.y + 0.05, "all three rounded boxes remain stacked at distinct heights without sinking through each other")
	_check(lower.center.distance_to(lower_pos_before) < 0.025 and middle.center.distance_to(middle_pos_before) < 0.025 and top.center.x > pile_x - 0.06 and top.center.x < pile_x + 0.06, "the settled three-high pile is stable and stays on its snow patch")

	print("[11 · side-by-side elastic gift collision]")
	scene.reset_props()
	var left_gift := scene.gifts[1]
	var right_gift := scene.gifts[2]
	left_gift.reset_to_home()
	right_gift.reset_to_home()
	var lane_z := 1.00
	var left_x := 0.02
	# Start just short of contact: resting snow friction quickly damps a slide,
	# so both parcels are already closing gently on each other when they meet.
	var right_x := left_x + left_gift.get_half_width_x() + right_gift.get_half_width_x() + 0.015
	left_gift.center = Vector3(left_x, field.support_height(left_x, lane_z, left_gift.get_half_width_x(), left_gift.get_half_width_z()) + left_gift.base_half_height, lane_z)
	right_gift.center = Vector3(right_x, field.support_height(right_x, lane_z, right_gift.get_half_width_x(), right_gift.get_half_width_z()) + right_gift.base_half_height, lane_z)
	left_gift.velocity = Vector3(0.55, 0.0, 0.0)
	right_gift.velocity = Vector3(-0.55, 0.0, 0.0)
	var left_hits_before := left_gift.collision_count
	var right_hits_before := right_gift.collision_count
	var max_side_impact := 0.0
	var left_recoil_vx := INF
	var right_recoil_vx := -INF
	for _i in 60:
		_step_props(scene)
		max_side_impact = maxf(max_side_impact, left_gift.last_collision_speed)
		left_recoil_vx = minf(left_recoil_vx, left_gift.velocity.x)
		right_recoil_vx = maxf(right_recoil_vx, right_gift.velocity.x)
	_check(left_gift.collision_count > left_hits_before and right_gift.collision_count > right_hits_before, "two moving parcels detect each other and both register the bump")
	_check(max_side_impact > 0.25, "horizontal collision carries real relative momentum (peak %.2f m/s)" % max_side_impact)
	_check(left_recoil_vx < -0.05 and right_recoil_vx > 0.05 and left_gift.center.x < right_gift.center.x, "soft restitution sends both parcels recoiling apart without overlap (left %.2f, right %+.2f m/s)" % [left_recoil_vx, right_recoil_vx])
	_check(left_gift.get_bottom_y() >= field.surface_height(left_gift.center.x, left_gift.center.z) - 0.002 and right_gift.get_bottom_y() >= field.surface_height(right_gift.center.x, right_gift.center.z) - 0.002, "side collision does not push either parcel through the snow")
	scene.reset_props()
	td.reset_snow(0.18, true)

	print("[12 · looping Christmas background music]")
	var music := scene.background_music as AudioStreamPlayer
	_check(music != null and music.playing and music.stream is AudioStreamWAV, "scene starts its imported background music automatically")
	if music != null and music.stream is AudioStreamWAV:
		var song := music.stream as AudioStreamWAV
		_check(absf(song.get_length() - 97.0) < 0.02 and song.stereo and song.mix_rate == 44100, "original three-carol medley is a 97-second stereo 44.1 kHz asset")
		_check(song.loop_mode == AudioStreamWAV.LOOP_FORWARD and song.loop_begin == 0 and song.loop_end == int(round(song.get_length() * song.mix_rate)), "WAV loops the complete medley sample-accurately without a silent tail or gap")
		_check(is_equal_approx(music.volume_db, YuleHearth.MUSIC_VOLUME_DB) and music.volume_db < 0.0, "background bus sits below the diorama's foreground effects")
		_check(music.process_mode == Node.PROCESS_MODE_ALWAYS, "music keeps playing when the interface is hidden or gameplay processing is paused")
		music.seek(song.get_length() - 0.16)
		await create_timer(0.38).timeout
		var wrapped_position := music.get_playback_position()
		_check(music.playing and wrapped_position >= 0.0 and wrapped_position < 1.5, "playback crosses the end of We Wish You a Merry Christmas and returns to Jingle Bells (position %.3f s)" % wrapped_position)
	if music != null:
		music.stop()
	scene.queue_free()
	await process_frame
	await process_frame

	print("YULE_HEARTH_SMOKE_%s failures=%d" % ["OK" if _failures == 0 else "FAILED", _failures])
	quit(0 if _failures == 0 else 1)
