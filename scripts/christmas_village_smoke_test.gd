extends SceneTree

## Functional smoke test for 圣诞村落 / Christmas Village. Run with a real GL renderer
## (the dummy headless renderer cannot read back MultiMesh GPU transforms):
##   godot --path . --audio-driver Dummy --rendering-method gl_compatibility --script res://scripts/christmas_village_smoke_test.gd
## Verifies the imported OBJ, corrected PBR/emissive material, live lighting
## module, deterministic glow/snow loop, HUD, the real master switch and
## 0..200% brightness control (including cool snow when lights are off), plus
## unlimited Q/E, full-width mouse-drag orbit and wheel camera.

const EXPECTED_TRIANGLES := 9022
const EXPECTED_SNOWFLAKES := 156
const PRACTICAL_NAMES := [
	"LaneLanternLight", "CourtyardLanternLight", "AtelierWindowSpill",
	"PatisserieWindowSpill", "TreeStarLight",
]
const GLOW_NAMES := ["LaneLanternGlow", "CourtyardLanternGlow", "TreeStarGlow"]


func _initialize() -> void:
	call_deferred("_run")


func _practical_energies(module: Node3D) -> Dictionary:
	var result := {}
	for light in module.get("practical_lights"):
		result[String(light.name)] = light.light_energy
	return result


func _glow_alpha(module: Node3D, index: int) -> float:
	var glow := module.glow_sprites[index] as MeshInstance3D
	var halo := glow.material_override as StandardMaterial3D
	return halo.albedo_color.a


func _run() -> void:
	create_timer(25.0).timeout.connect(func():
		push_error("CHRISTMAS_VILLAGE_SMOKE_TEST_TIMEOUT")
		quit(1)
	)
	for path in [
		"res://scenes/christmas_village.tscn",
		"res://scripts/christmas_village.gd",
		"res://scripts/christmas_lighting_module.gd",
		"res://shaders/christmas_night_sky.gdshader",
		"res://assets/christmas_village/圣诞村落3d模型.obj",
		"res://assets/christmas_village/圣诞村落3d模型.mtl",
		"res://assets/christmas_village/圣诞村落3d模型_basecolor.jpg",
		"res://assets/christmas_village/christmas_village_lit.png",
	]:
		assert(FileAccess.file_exists(path), "required asset exists: " + path)

	var packed := load("res://scenes/christmas_village.tscn") as PackedScene
	assert(packed != null, "village scene loads")
	var scene := packed.instantiate() as Node3D
	assert(scene != null, "village instantiates as Node3D")
	root.add_child(scene)
	current_scene = scene
	await process_frame
	scene.set_process(false)

	# Authored OBJ imported by Godot and mounted as a single 9,022-triangle mesh.
	assert(scene.get_node_or_null("OptimizedMysticBoat") == null, "village is a pure viewing diorama")
	var model := scene.get_node_or_null("ChristmasVillageModel") as MeshInstance3D
	assert(model != null and model.mesh != null, "imported OBJ is mounted")
	assert(model.visible and model.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "imported mesh renders and casts shadows")
	var surface_count := model.mesh.get_surface_count()
	assert(surface_count == 2, "Godot's OBJ importer preserves both geometry chunks")
	assert(model.mesh.get_faces().size() / 3 == EXPECTED_TRIANGLES, "imported mesh keeps all 9,022 triangles")
	assert(int(scene.get("triangles_drawn")) == EXPECTED_TRIANGLES, "runtime triangle counter matches the imported model")

	# Reusable lighting module: sky environment, three-point rig, five practicals.
	var module = scene.get_node_or_null("ChristmasLightingModule")
	assert(module != null and module == scene.get("lighting_module"), "lighting module is mounted as a real child node")
	assert(module.get_script() == load("res://scripts/christmas_lighting_module.gd"), "module uses its reusable script")
	assert(module.world_environment != null and module.world_environment.get_parent() == module, "module owns the WorldEnvironment")
	var environment := module.environment as Environment
	assert(environment != null and environment.background_mode == Environment.BG_SKY, "blue-hour sky is the live background")
	assert(module.sky_material is ShaderMaterial and module.sky_material.shader.resource_path.ends_with("shaders/christmas_night_sky.gdshader"), "module binds the procedural aurora sky shader")
	assert(module.moon_key is DirectionalLight3D and module.moon_key.shadow_enabled, "cool moon key casts shadows")
	assert(is_equal_approx(module.moon_key.light_energy, 0.60), "moon key energy")
	assert(module.moon_key.light_color.b > module.moon_key.light_color.r, "moon key is cool")
	assert(module.fireside_bounce is DirectionalLight3D and not module.fireside_bounce.shadow_enabled and is_equal_approx(module.fireside_bounce.light_energy, 0.13), "warm bounce is soft and shadowless")
	assert(module.snow_fill is DirectionalLight3D and not module.snow_fill.shadow_enabled and is_equal_approx(module.snow_fill.light_energy, 0.11), "sky fill is soft and shadowless")
	assert(module.moon_key.light_color.r < module.fireside_bounce.light_color.r, "key and bounce have opposite colour temperature")
	assert(is_equal_approx(environment.ambient_light_energy, 0.26), "blue ambient fill stays low")

	var practical_lights: Array = module.practical_lights
	assert(practical_lights.size() == 5, "five warm practical lights are live")
	for i in range(practical_lights.size()):
		var light := practical_lights[i] as OmniLight3D
		assert(light != null and String(light.name) == PRACTICAL_NAMES[i], "practical light order/name: " + PRACTICAL_NAMES[i])
		assert(light.visible and light.light_energy > 0.0 and light.omni_range > 0.0, "practical emits light: " + String(light.name))
		assert(light.light_color.r > light.light_color.b, "practical is warm: " + String(light.name))
		assert(light.shadow_enabled == (i == 0), "only the lane lantern casts omni shadows")
	assert(module.glow_sprites.size() == GLOW_NAMES.size(), "three bloom/glow proxies accompany their emitters")
	for i in range(GLOW_NAMES.size()):
		var glow := module.glow_sprites[i] as MeshInstance3D
		assert(glow != null and String(glow.name) == GLOW_NAMES[i], "glow proxy name")
		assert(glow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and glow.material_override is StandardMaterial3D, "glow uses a dedicated material")
		var halo := glow.material_override as StandardMaterial3D
		assert(halo.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and halo.blend_mode == BaseMaterial3D.BLEND_MODE_MIX, "glow is soft alpha blended, never an opaque square")
		assert(halo.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED and halo.billboard_keep_scale, "glow billboards face the camera")
		assert(halo.albedo_texture is GradientTexture2D and halo.albedo_color.a > 0.0, "glow has radial falloff and visible alpha")

	# Runtime PBR override: snow-friendly diffuse + emissive glazing mask.
	var material := module.surface_material as StandardMaterial3D
	assert(material != null and model.material_override == material, "lit PBR material is applied to the imported OBJ")
	for surface_index in range(surface_count):
		assert(model.get_active_material(surface_index) == material, "engine resolves the override on every imported surface")
	assert(material.albedo_texture != null and material.albedo_texture.resource_path.ends_with("圣诞村落3d模型_basecolor.jpg"), "original supplied atlas stays in use")
	assert(material.albedo_texture.get_size() == Vector2(4096, 4096), "supplied 4K atlas imported at native resolution")
	assert(material.albedo_color.is_equal_approx(Color("#dbe7f4")), "snow-friendly albedo tint")
	assert(is_zero_approx(material.metallic) and is_equal_approx(material.roughness, 0.80) and is_equal_approx(material.metallic_specular, 0.34), "snow is dielectric and rough")
	assert(material.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC, "PBR filtering")
	assert(material.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL, "real-time per-pixel shading")
	assert(material.emission_enabled and material.emission.is_equal_approx(Color.WHITE), "emission enabled with white tint")
	assert(is_equal_approx(material.emission_energy_multiplier, 1.0), "emission calibrated to unit energy")
	assert(material.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY, "masked emission uses MULTIPLY so unlit snow stays dark")
	assert(material.emission_texture != null and material.emission_texture.resource_path.ends_with("christmas_village_lit.png"), "separate warm glazing mask is bound")
	assert(material.emission_texture.get_size() == Vector2(1024, 1024), "emissive mask at native 1024 square")

	# Every light/halo/sky clock is deterministic and closes a 12-second loop.
	assert(is_equal_approx(float(module.LOOP_SECONDS), 12.0), "twelve-second lighting loop")
	assert(not module.auto_animate, "scene drives the module from one shared clock")
	module.animate_at(0.0)
	var rest_energy := _practical_energies(module)
	var rest_sky := float(module.sky_material.get_shader_parameter("sky_time"))
	var rest_glow_alpha := _glow_alpha(module, 0)
	module.animate_at(3.25)
	var moved_energy := _practical_energies(module)
	assert(is_equal_approx(float(module.sky_material.get_shader_parameter("sky_time")), 3.25), "sky drift follows the shared clock")
	var changed_energy := false
	var changed_halo := false
	for light_name in PRACTICAL_NAMES:
		changed_energy = changed_energy or absf(float(rest_energy[light_name]) - float(moved_energy[light_name])) > 0.0001
	changed_halo = absf(rest_glow_alpha - _glow_alpha(module, 0)) > 0.0001
	assert(changed_energy and changed_halo, "practical lights and their halo alpha gently breathe over time")
	module.animate_at(0.0)
	module.animate_at(3.25)
	for light_name in PRACTICAL_NAMES:
		assert(is_equal_approx(float(moved_energy[light_name]), module.light_energy_by_name(light_name)), "same clock time reproduces the same light energy")
	module.animate_at(12.0)
	for light_name in PRACTICAL_NAMES:
		assert(is_equal_approx(float(rest_energy[light_name]), module.light_energy_by_name(light_name)), "light loop closes without a jump")
	assert(is_equal_approx(float(module.sky_material.get_shader_parameter("sky_time")), rest_sky), "sky clock wraps")

	# Master power + brightness: real HUD controls -> reusable module -> live
	# rig, masked emission, halos and snow tint. Everything stays deterministic.
	assert(bool(module.lights_enabled) and is_equal_approx(float(module.brightness), 1.0), "lighting starts on at the calibrated 100% look")
	assert(is_equal_approx(module.get_light_gain(), 1.0), "default light gain is unity")
	var lighting_panel := scene.find_child("LightingControlPanel", true, false) as Control
	var power_button := scene.find_child("LightingPowerButton", true, false) as Button
	var brightness_slider := scene.find_child("LightingBrightnessSlider", true, false) as HSlider
	var brightness_label := scene.find_child("LightingBrightnessLabel", true, false) as Label
	var lighting_accent := scene.find_child("LightingPanelAccent", true, false) as ColorRect
	assert(lighting_panel != null and power_button != null and brightness_slider != null and brightness_label != null and lighting_accent != null, "lighting panel and controls are mounted")
	assert(lighting_panel.position == Vector2(384, 298) and lighting_panel.size == Vector2(244, 50), "lighting strip occupies the reserved bottom-right glass area")
	assert(lighting_panel.mouse_filter == Control.MOUSE_FILTER_STOP, "lighting strip consumes its own pointer input instead of orbiting")
	assert(power_button.toggle_mode and power_button.button_pressed and power_button.text == "灯光 开", "lights start switched on")
	assert(brightness_slider.editable and is_equal_approx(brightness_slider.min_value, 0.0) and is_equal_approx(brightness_slider.max_value, 200.0), "brightness slider spans 0..200%")
	assert(is_equal_approx(brightness_slider.value, 100.0) and brightness_label.text == "亮度 100%", "brightness starts at 100%")
	assert(lighting_accent.color.is_equal_approx(Color("#ffcb7a")), "lit panel uses the warm candle accent")

	module.animate_at(3.25)
	var calibrated_energy := _practical_energies(module)
	var calibrated_halo: Array[float] = []
	for i in range(GLOW_NAMES.size()):
		calibrated_halo.append(_glow_alpha(module, i))
	var calibrated_sky := float(module.sky_material.get_shader_parameter("sky_time"))
	assert(is_equal_approx(calibrated_sky, 3.25), "control checks sample the running shared clock")

	# 50%: every light family, masked window glow and halo scales together.
	brightness_slider.value = 50.0
	assert(bool(module.lights_enabled) and is_equal_approx(float(module.brightness), 0.5), "dragging the slider drives module brightness")
	assert(brightness_label.text == "亮度 50%", "brightness readout follows the slider")
	for light_name in PRACTICAL_NAMES:
		assert(absf(module.light_energy_by_name(light_name) - float(calibrated_energy[light_name]) * 0.5) < 0.0001, "50% dims practical: " + light_name)
	assert(is_equal_approx(module.moon_key.light_energy, 0.30) and is_equal_approx(module.fireside_bounce.light_energy, 0.065) and is_equal_approx(module.snow_fill.light_energy, 0.055), "50% dims the full three-point rig")
	assert(is_equal_approx(environment.ambient_light_energy, 0.13), "50% dims blue ambient")
	assert(is_equal_approx(material.emission_energy_multiplier, 0.5) and material.emission_enabled, "50% dims masked window emission without turning it off")
	for i in range(GLOW_NAMES.size()):
		assert(absf(_glow_alpha(module, i) - calibrated_halo[i] * 0.5) < 0.0001, "50% dims halo: " + GLOW_NAMES[i])
	assert(is_equal_approx(float(module.sky_material.get_shader_parameter("sky_time")), calibrated_sky), "dimming never disturbs the aurora clock")

	# 200%: double the calibrated rig; soft halo alpha saturates at one.
	brightness_slider.value = 200.0
	assert(is_equal_approx(float(module.brightness), 2.0) and brightness_label.text == "亮度 200%", "brightness reaches and displays 200%")
	for light_name in PRACTICAL_NAMES:
		assert(absf(module.light_energy_by_name(light_name) - float(calibrated_energy[light_name]) * 2.0) < 0.0001, "200% boosts practical: " + light_name)
	assert(is_equal_approx(module.moon_key.light_energy, 1.20) and is_equal_approx(module.fireside_bounce.light_energy, 0.26) and is_equal_approx(module.snow_fill.light_energy, 0.22), "200% boosts the full three-point rig")
	assert(is_equal_approx(environment.ambient_light_energy, 0.52), "200% boosts blue ambient")
	assert(is_equal_approx(material.emission_energy_multiplier, 2.0), "200% boosts masked window emission")
	for i in range(GLOW_NAMES.size()):
		assert(absf(_glow_alpha(module, i) - minf(1.0, calibrated_halo[i] * 2.0)) < 0.0001, "200% brightens halo within legal alpha: " + GLOW_NAMES[i])

	brightness_slider.value = 100.0
	assert(is_equal_approx(float(module.brightness), 1.0) and brightness_label.text == "亮度 100%", "slider returns to calibrated 100%")
	for light_name in PRACTICAL_NAMES:
		assert(is_equal_approx(module.light_energy_by_name(light_name), float(calibrated_energy[light_name])), "100% restores practical: " + light_name)
	assert(is_equal_approx(material.emission_energy_multiplier, 1.0) and is_equal_approx(environment.ambient_light_energy, 0.26), "100% restores emission and ambient")

	# Public API guards its range even when driven by code rather than the HUD.
	module.set_brightness(99.0)
	assert(is_equal_approx(float(module.brightness), 2.0) and is_equal_approx(brightness_slider.value, 200.0), "module clamps brightness to 200% and syncs the slider")
	module.set_brightness(-99.0)
	assert(is_zero_approx(float(module.brightness)) and is_zero_approx(brightness_slider.value) and brightness_label.text == "亮度 0%", "module clamps brightness to 0% and syncs the readout")
	assert(is_zero_approx(module.moon_key.light_energy) and is_zero_approx(material.emission_energy_multiplier), "0% brightness emits no light while power remains on")
	module.set_brightness(1.0)
	assert(is_equal_approx(float(module.brightness), 1.0) and is_equal_approx(module.moon_key.light_energy, 0.60), "code can restore calibrated brightness")

	# Real toggle-button path: all lights and emission go dark, cool snow and
	# aurora remain, the dimmer locks, and switching on restores the last level.
	power_button.button_pressed = false
	power_button.pressed.emit()
	assert(not bool(module.lights_enabled) and is_zero_approx(module.get_light_gain()), "pressing power off disables the lighting module")
	assert(not power_button.button_pressed and power_button.text == "灯光 关", "power button reflects the off state")
	assert(not brightness_slider.editable and brightness_slider.modulate.a < 0.5, "dimmer is visibly locked while power is off")
	assert(brightness_label.text == "亮度 100%" and lighting_accent.color.is_equal_approx(Color("#657b93")), "off state dims the strip but remembers brightness")
	for light in practical_lights:
		assert(is_zero_approx((light as OmniLight3D).light_energy), "power off extinguishes practical: " + String(light.name))
	assert(is_zero_approx(module.moon_key.light_energy) and is_zero_approx(module.fireside_bounce.light_energy) and is_zero_approx(module.snow_fill.light_energy), "power off extinguishes moon, bounce and fill")
	assert(is_zero_approx(environment.ambient_light_energy), "power off extinguishes blue ambient")
	assert(is_zero_approx(material.emission_energy_multiplier), "power off extinguishes masked window/star emission")
	for i in range(GLOW_NAMES.size()):
		assert(is_zero_approx(_glow_alpha(module, i)), "power off hides halo: " + GLOW_NAMES[i])
	assert(is_equal_approx(float(module.sky_material.get_shader_parameter("sky_time")), calibrated_sky) and environment.background_mode == Environment.BG_SKY, "aurora backdrop keeps drifting while lights are off")
	var control_snow_mesh := (scene.get_node("ChristmasSnowfall") as MultiMeshInstance3D).multimesh
	for i in range(EXPECTED_SNOWFLAKES):
		var dark_flake: Color = control_snow_mesh.get_instance_color(i)
		assert(dark_flake.r < dark_flake.b and dark_flake.a > 0.0, "lights-off snow stays visible with cool moonless tint")

	power_button.button_pressed = true
	power_button.pressed.emit()
	assert(bool(module.lights_enabled) and power_button.button_pressed and power_button.text == "灯光 开", "pressing power on re-enables the rig")
	assert(brightness_slider.editable and is_equal_approx(brightness_slider.value, 100.0), "power on restores the last dimmer level")
	for light_name in PRACTICAL_NAMES:
		assert(is_equal_approx(module.light_energy_by_name(light_name), float(calibrated_energy[light_name])), "power on restores practical: " + light_name)
	assert(is_equal_approx(module.moon_key.light_energy, 0.60) and is_equal_approx(environment.ambient_light_energy, 0.26) and is_equal_approx(material.emission_energy_multiplier, 1.0), "power on restores key, ambient and emission")
	for i in range(GLOW_NAMES.size()):
		assert(is_equal_approx(_glow_alpha(module, i), calibrated_halo[i]), "power on restores halo: " + GLOW_NAMES[i])
	module.set_brightness(1.0)
	module.animate_at(0.0)

	# Lit 3D snowfall: deterministic transforms, MultiMesh colors, visible drift.
	assert(int(scene.get("snow_count")) == EXPECTED_SNOWFLAKES, "156 deterministic snowflakes")
	var snowfall := scene.get_node_or_null("ChristmasSnowfall") as MultiMeshInstance3D
	assert(snowfall != null and snowfall == scene.get("snowfall") and snowfall.visible, "snowfall MultiMesh is live")
	var snow_mesh := snowfall.multimesh
	assert(snow_mesh != null and snow_mesh.instance_count == EXPECTED_SNOWFLAKES and snow_mesh.use_colors, "MultiMesh holds per-flake transforms and colors")
	assert(snow_mesh.transform_format == MultiMesh.TRANSFORM_3D, "snowflakes are real 3D billboards")
	var snow_material := snow_mesh.mesh.surface_get_material(0) as StandardMaterial3D
	assert(snow_material != null and snow_material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and snow_material.blend_mode == BaseMaterial3D.BLEND_MODE_MIX, "snow has soft alpha edges")
	assert(snow_material.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED and snow_material.vertex_color_use_as_albedo, "snow faces camera and accepts lit vertex colors")
	assert(snow_material.albedo_texture is GradientTexture2D, "procedural radial flake texture")
	scene.call("_animate_at", 0.0)
	var snow_rest: Array[Transform3D] = []
	var snow_rest_colors: Array[Color] = []
	var warm_flakes := 0
	for i in range(EXPECTED_SNOWFLAKES):
		snow_rest.append(snow_mesh.get_instance_transform(i))
		var color := snow_mesh.get_instance_color(i)
		snow_rest_colors.append(color)
		assert(color.a >= 0.0 and color.a <= 1.0, "flake alpha is bounded")
		var flake_size := snow_rest[i].basis.get_scale().x
		assert(flake_size > 0.0 and flake_size < 0.02, "flake stays a fine speck at native resolution: %f" % flake_size)
		if color.r > color.b:
			warm_flakes += 1
	assert(warm_flakes > 0, "nearby lantern light warms some flakes")
	scene.call("_animate_at", 6.0)
	var max_fall := 0.0
	var max_sway := 0.0
	var max_color_delta := 0.0
	for i in range(EXPECTED_SNOWFLAKES):
		var moved := snow_mesh.get_instance_transform(i)
		max_fall = maxf(max_fall, absf(snow_rest[i].origin.y - moved.origin.y))
		max_sway = maxf(max_sway, snow_rest[i].origin.distance_to(moved.origin))
		max_color_delta = maxf(max_color_delta, absf(snow_mesh.get_instance_color(i).a - snow_rest_colors[i].a))
	assert(max_fall > 0.1 and max_sway > 0.02, "snowflakes both fall and drift sideways")
	assert(max_color_delta > 0.01, "snow colors update from the shared clock")
	scene.call("_animate_at", 12.0)
	for i in range(EXPECTED_SNOWFLAKES):
		var wrapped := snow_mesh.get_instance_transform(i)
		assert(wrapped.origin.distance_to(snow_rest[i].origin) < 0.00001, "snowfall loops seamlessly")
		assert(absf(snow_mesh.get_instance_color(i).a - snow_rest_colors[i].a) < 0.0001, "snow color loop wraps continuously")
	scene.call("_animate_at", 0.0)

	# Native title/footer and shared six-scene navigation.
	var title := scene.find_child("ChristmasTitle", true, false) as Label
	var subtitle := scene.find_child("ChristmasSubtitle", true, false) as Label
	var footer := scene.find_child("ChristmasFooter", true, false) as Label
	assert(title != null and title.text == "圣诞村落", "Chinese title is shown")
	assert(subtitle != null and subtitle.text == "CHRISTMAS VILLAGE  /  BLUE HOUR", "blue-hour subtitle is shown")
	assert(footer != null and footer.text.contains("Q / E") and footer.text.contains("鼠标拖动 360°") and footer.text.contains("滚轮缩放"), "full-circle orbit/drag/zoom hints are shown")
	assert(scene.find_child("ChristmasHud", true, false) is CanvasLayer, "HUD is mounted")
	var switcher := scene.get_node_or_null("SceneSwitcher") as CanvasLayer
	assert(switcher != null and switcher.get("current_scene_id") == "village", "shared switcher knows the village")
	var destinations := switcher.get("DESTINATIONS") as Array
	assert(destinations.size() == 7, "navigation lists seven dioramas")
	assert(destinations[5]["id"] == "village" and destinations[5]["label"] == "圣诞村落", "village is the sixth destination")
	for destination in destinations:
		var button := switcher.find_child(String(destination["button"]), true, false) as Button
		assert(button != null and button.visible, "destination button exists: " + String(destination["button"]))
		assert(button.disabled == (destination["id"] == "village"), "only the active destination is locked")
	var travel := root.get_node_or_null("SceneTravel")
	assert(travel != null and travel.SCENES.get("village") == "res://scenes/christmas_village.tscn", "shared travel autoload can dissolve into the village")

	# Q/E + arrows drive the production orbit without a stop. Both directions
	# make more than a full revolution and actually pass behind the diorama.
	for action in ["christmas_view_left", "christmas_view_right"]:
		assert(InputMap.has_action(action), "camera action registered: " + action)
		assert(InputMap.action_get_events(action).size() >= 2, "letter and arrow bound: " + action)
	var camera := scene.camera as Camera3D
	assert(camera != null and camera.current and camera.projection == Camera3D.PROJECTION_PERSPECTIVE, "perspective camera is live")
	var start_position := camera.position
	var target: Vector3 = scene.get("CAMERA_TARGET")
	assert(camera.position.distance_to(target) > 1.9, "hero framing keeps a stable distance")
	Input.action_press("christmas_view_right")
	for _i in range(24):
		scene.call("_update_camera", 1.0 / 60.0)
	Input.action_release("christmas_view_right")
	assert(float(scene.get("_target_orbit_yaw")) < -0.2, "E / Right orbits to the right")
	assert(camera.position.distance_to(start_position) > 0.3, "camera physically moves around the imported mesh")
	assert(camera.position.distance_to(target) > 1.9, "orbit keeps the diorama centred")

	var hero_distance := camera.position.distance_to(target)
	scene.set("_target_fov", float(scene.get("CAMERA_BASE_FOV")))
	scene.set("_orbit_yaw", 0.0)
	scene.set("_target_orbit_yaw", 0.0)
	camera.fov = float(scene.get("CAMERA_BASE_FOV"))
	scene.call("_apply_camera")
	var previous_yaw := 0.0
	var right_travel := 0.0
	var reached_rear := false
	Input.action_press("christmas_view_right")
	for _i in range(300):  # 10 s at 0.95 rad/s = 1.51 revolutions.
		scene.call("_update_camera", 1.0 / 30.0)
		var yaw := float(scene.get("_orbit_yaw"))
		right_travel += wrapf(yaw - previous_yaw, -PI, PI)
		previous_yaw = yaw
		if absf(yaw) > deg_to_rad(168.0):
			reached_rear = true
	Input.action_release("christmas_view_right")
	assert(right_travel < -TAU * 1.2, "right orbit completes well over a full 360° revolution without stopping")
	assert(reached_rear, "right orbit passes the rear of the village")
	assert(absf(float(scene.get("_target_orbit_yaw"))) <= PI + 0.0001 and absf(float(scene.get("_orbit_yaw"))) <= PI + 0.0001, "wrapped orbit angles stay bounded after multiple turns")
	assert(absf(camera.position.distance_to(target) - hero_distance) < 0.0001, "full orbit preserves camera distance")

	scene.set("_orbit_yaw", 0.0)
	scene.set("_target_orbit_yaw", 0.0)
	camera.fov = float(scene.get("CAMERA_BASE_FOV"))
	scene.call("_apply_camera")
	previous_yaw = 0.0
	var left_travel := 0.0
	reached_rear = false
	Input.action_press("christmas_view_left")
	for _i in range(300):
		scene.call("_update_camera", 1.0 / 30.0)
		var yaw := float(scene.get("_orbit_yaw"))
		left_travel += wrapf(yaw - previous_yaw, -PI, PI)
		previous_yaw = yaw
		if absf(yaw) > deg_to_rad(168.0):
			reached_rear = true
	Input.action_release("christmas_view_left")
	assert(left_travel > TAU * 1.2, "left orbit completes well over a full 360° revolution without stopping")
	assert(reached_rear, "left orbit passes the rear of the village")
	assert(absf(camera.position.distance_to(target) - hero_distance) < 0.0001, "reverse full orbit preserves camera distance")

	# Wheel zoom remains eased and clamped.
	scene.set("_target_fov", float(scene.get("CAMERA_BASE_FOV")))
	scene.set("_orbit_yaw", 0.0)
	scene.set("_target_orbit_yaw", 0.0)
	camera.fov = float(scene.get("CAMERA_BASE_FOV"))
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	scene.call("_unhandled_input", wheel_up)
	assert(is_equal_approx(float(scene.get("_target_fov")), 34.75), "wheel up steps FOV inward")
	for _i in range(36):
		scene.call("_update_camera", 1.0 / 60.0)
	assert(camera.fov < 35.6 and camera.fov >= float(scene.get("CAMERA_MIN_FOV")), "zoom eases toward the closer target")
	var wheel_down := InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down.pressed = true
	for _i in range(24):
		scene.call("_unhandled_input", wheel_down)
	assert(is_equal_approx(float(scene.get("_target_fov")), float(scene.get("CAMERA_MAX_FOV"))), "wheel down clamps at max FOV")
	for _i in range(180):
		scene.call("_update_camera", 1.0 / 60.0)
	assert(camera.fov > 43.5 and camera.fov <= float(scene.get("CAMERA_MAX_FOV")) + 0.001, "zoom-back eases within limits")
	wheel_down.pressed = false
	scene.call("_unhandled_input", wheel_down)
	assert(is_equal_approx(float(scene.get("_target_fov")), float(scene.get("CAMERA_MAX_FOV"))), "released wheel does nothing")

	# Direct horizontal mouse drag: one viewport-width sweep is exactly one
	# full turn. The camera follows through the back and settles at its origin.
	scene.set("_target_fov", float(scene.get("CAMERA_BASE_FOV")))
	scene.set("_orbit_yaw", 0.0)
	scene.set("_target_orbit_yaw", 0.0)
	camera.fov = float(scene.get("CAMERA_BASE_FOV"))
	scene.call("_apply_camera")
	var viewport_width := scene.get_viewport().get_visible_rect().size.x
	assert(viewport_width > 0.0, "viewport width is available for normalized drag")
	var drag_start := Vector2(viewport_width * 0.2, 180.0)
	var drag_press := InputEventMouseButton.new()
	drag_press.button_index = MOUSE_BUTTON_LEFT
	drag_press.pressed = true
	drag_press.position = drag_start
	scene.call("_unhandled_input", drag_press)
	assert(bool(scene.get("_dragging_orbit")), "left press on the free view starts orbit drag")
	var drag_step := viewport_width * float(scene.get("ORBIT_DRAG_TURNS_PER_WIDTH")) / 40.0
	var previous_target := 0.0
	var drag_target_travel := 0.0
	var previous_actual := 0.0
	var drag_actual_travel := 0.0
	var furthest_from_start := 0.0
	var start_camera_position := camera.position
	for i in range(40):
		var drag_motion := InputEventMouseMotion.new()
		drag_motion.position = drag_start + Vector2(drag_step * float(i + 1), 0.0)
		drag_motion.relative = Vector2(drag_step, 0.0)
		drag_motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		scene.call("_unhandled_input", drag_motion)
		scene.call("_update_camera", 1.0 / 60.0)
		var current_target := float(scene.get("_target_orbit_yaw"))
		drag_target_travel += wrapf(current_target - previous_target, -PI, PI)
		previous_target = current_target
		var current_actual := float(scene.get("_orbit_yaw"))
		drag_actual_travel += wrapf(current_actual - previous_actual, -PI, PI)
		previous_actual = current_actual
		furthest_from_start = maxf(furthest_from_start, camera.position.distance_to(start_camera_position))
	assert(absf(drag_target_travel + TAU) < 0.02, "full-width horizontal drag requests one complete 360° turn")
	assert(drag_actual_travel < -TAU * 0.70, "damped camera follows the drag around the diorama")
	assert(furthest_from_start > 0.8, "dragged camera visibly leaves the starting pose")
	var drag_release := InputEventMouseButton.new()
	drag_release.button_index = MOUSE_BUTTON_LEFT
	drag_release.pressed = false
	drag_release.position = drag_start + Vector2(viewport_width, 0.0)
	scene.call("_unhandled_input", drag_release)
	assert(not bool(scene.get("_dragging_orbit")), "left release ends orbit drag")
	for _i in range(90):
		scene.call("_update_camera", 1.0 / 60.0)
	assert(camera.position.distance_to(start_camera_position) < 0.002, "after one full-width drag the camera settles at the same angle")

	var halo_count: int = module.glow_sprites.size()
	print("CHRISTMAS_VILLAGE_SMOKE_OK triangles=", scene.get("triangles_drawn"),
		" surfaces=", surface_count, " snowflakes=", snow_mesh.instance_count, " warm_flakes=", warm_flakes,
		" practicals=", practical_lights.size(), " halos=", halo_count,
		" destinations=", destinations.size(), " masked_emission=true orbit_full_360=true drag_orbit=true",
		" light_power=true light_brightness=0..200 snow_loop=true")
	quit(0)
