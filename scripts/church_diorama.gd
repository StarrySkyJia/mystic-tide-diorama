@tool
extends Node3D

## Dawn chapel diorama — rebuilt from the early "morning mist church ruins"
## concept and the original scene_b.glb. Blender supplies welded, palette-
## limited low-poly parts; Godot supplies the stepped dawn sea, rose-window
## glow, floating jellyfish, swaying seaweed, mist banks and the Tide Gate
## that returns the boat to 秘境之海.

const MODEL_SCALE := 11.0
const MODEL_ROOT_POS := Vector3(0.0, 4.34, 0.0)
const BOAT_CONTROLLER_SCRIPT := preload("res://scripts/boat_controller.gd")
const WATER_SURFACE_SCRIPT := preload("res://scripts/ocean_water.gd")
const ORBIT_CAMERA_SCRIPT := preload("res://scripts/orbit_camera.gd")
const SCENE_SWITCHER_SCRIPT := preload("res://scripts/scene_switcher.gd")
const WATER_COLOR_CONTROLS_SCRIPT := preload("res://scripts/water_color_controls.gd")
const BOAT_VISUAL_SCALE := 0.31
const CAMERA_POS := Vector3(18.6, 18.2, 21.2)
const CAMERA_TARGET := Vector3(0.0, 2.95, 0.0)
const CAMERA_SIZE := 16.3
const BOAT_SPAWN := Vector3(4.70, 1.23, 5.15)
const BOAT_SPAWN_YAW := 1.02
const SEA_RADIUS_X := 10.75
const SEA_RADIUS_Z_RATIO := 0.80
const WATER_LEVEL := 1.12

const TIDE_GATE_POS := Vector3(6.55, 2.72, 2.35)
const TIDE_GATE_SIZE := Vector2(3.10, 3.50)
const TIDE_GATE_TRIGGER_RADIUS := 1.55
const ROSE_LIGHT_POS := Vector3(0.35, 5.70, 0.55)
const JELLY_LIGHT_POS := Vector3(-4.7, 5.9, 0.8)
const ROSE_WINDOW_POS := Vector3(-0.965, 5.919, 1.591)
const ROSE_WINDOW_SIZE := 1.96

const SOLID_PARTS := [
	"GothicFacade", "TreeNear", "TreeFar", "AngelStatue",
	"SeaweedA", "SeaweedB", "SeaweedC", "SeaweedD", "SeaweedE",
]
const JELLY_NAMES := ["JellyfishA", "JellyfishB", "JellyfishC", "JellyfishD", "JellyfishE"]
const SEAWEED_NAMES := ["SeaweedA", "SeaweedB", "SeaweedC", "SeaweedD", "SeaweedE"]

const INK := Color("#0c1424")
const LOWER_STEP := Color("#0a1a2b")
const WATER_SIDE := Color("#13364f")
const FOAM_COOL := Color("#6fa8b2")
const FOAM_WARM := Color("#f1d8b0")
const ROSE := Color("#ff9fb8")
const GOLD := Color("#ffd08f")
const CREAM := Color("#fff0d2")
const AQUA := Color("#8fe8ea")
const VIOLET := Color("#c48be8")

const WARM_MOTES := [Color("#ffe6c4"), Color("#ffd08f"), Color("#ffb38a"), Color("#ff9fb8"), Color("#ffc06a")]
const GATE_MOTES := [Color("#ff9bd0"), Color("#c48be8"), Color("#ffd6a0"), Color("#fff0d0"), Color("#8fe8ea")]

const MIST_BANKS := [
	{"pos": Vector3(-6.20, 1.92, -4.40), "size": Vector2(7.00, 1.60), "opacity": 0.160, "phase": 0.3, "drift": 0.55, "speed": 0.17},
	{"pos": Vector3(0.60, 2.04, -6.90), "size": Vector2(7.60, 1.65), "opacity": 0.145, "phase": 1.7, "drift": 0.60, "speed": 0.14},
	{"pos": Vector3(-8.00, 1.76, 0.20), "size": Vector2(4.60, 1.15), "opacity": 0.125, "phase": 2.9, "drift": 0.35, "speed": 0.19},
	{"pos": Vector3(-4.40, 1.62, 6.00), "size": Vector2(5.20, 1.00), "opacity": 0.110, "phase": 4.1, "drift": 0.42, "speed": 0.16},
	{"pos": Vector3(6.20, 1.92, -4.60), "size": Vector2(5.60, 1.35), "opacity": 0.120, "phase": 5.3, "drift": 0.40, "speed": 0.15},
	{"pos": Vector3(2.20, 1.58, -5.60), "size": Vector2(4.40, 0.95), "opacity": 0.095, "phase": 0.9, "drift": 0.35, "speed": 0.18},
]

var ruins_root: Node3D
var facade_mesh: MeshInstance3D
var boat_root: CharacterBody3D
var boat_visual: Node3D
var water
var camera: Camera3D
var _bob_velocity := 0.0
var _pitch_velocity := 0.0
var _roll_velocity := 0.0
var tide_gate: MeshInstance3D
var tide_gate_material: ShaderMaterial
var rose_window: MeshInstance3D
var tide_light: OmniLight3D
var rose_light: OmniLight3D
var jelly_light: OmniLight3D
var gate_ripple_mat: StandardMaterial3D
var jellies: Array[Dictionary] = []
var motes: Array[Dictionary] = []
var mist_banks: Array[Dictionary] = []
var time := 0.0
var _spawn_pos := BOAT_SPAWN
var _spawn_yaw := BOAT_SPAWN_YAW
var _in_portal_range := false
var _prompt_panel: Panel
var _prompt_accent: ColorRect
var _prompt_label: Label


func _ready() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	jellies.clear()
	motes.clear()
	mist_banks.clear()
	time = 0.0
	_in_portal_range = false
	_prompt_panel = null
	_prompt_accent = null
	_prompt_label = null
	_spawn_pos = BOAT_SPAWN
	_spawn_yaw = BOAT_SPAWN_YAW
	RenderingServer.set_default_clear_color(INK)
	_setup_input()
	if not Engine.is_editor_hint():
		var travel := _travel_node()
		if travel and travel.has_method("consume_arrival"):
			var arrival: Dictionary = travel.consume_arrival("church", BOAT_SPAWN, BOAT_SPAWN_YAW)
			_spawn_pos = arrival.get("spawn", BOAT_SPAWN)
			_spawn_yaw = float(arrival.get("yaw", BOAT_SPAWN_YAW))
	_setup_environment()
	_setup_camera()
	_build_water_base()
	_build_models()
	_apply_art_materials()
	_build_rose_window()
	_build_tide_gate()
	_build_atmosphere_lights()
	_build_mist()
	_build_motes()
	if not Engine.is_editor_hint():
		_build_ui()
	set_process(not Engine.is_editor_hint())


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	time += delta
	if boat_visual and water:
		var hull: Vector3 = water.sample_hull_for_body(boat_root.global_position, boat_root.global_transform.basis, boat_root)
		var signed_speed := float(boat_root.get("speed"))
		var target_pitch := clampf(hull.y + signed_speed * 0.010, -0.18, 0.18)
		var target_roll := clampf(hull.z, -0.16, 0.16)
		# sample_hull returns world height; the visual is a child of the root.
		var target_local_height := hull.x - boat_root.global_position.y
		# Spring near critical damping so the hull settles onto new water
		# within ~0.4 s instead of ringing after the wake passes.
		_bob_velocity += ((target_local_height - boat_visual.position.y) * 30.0 - _bob_velocity * 10.5) * delta
		_pitch_velocity += ((target_pitch - boat_visual.rotation.x) * 24.0 - _pitch_velocity * 10.0) * delta
		_roll_velocity += ((target_roll - boat_visual.rotation.z) * 24.0 - _roll_velocity * 10.0) * delta
		boat_visual.position.y += _bob_velocity * delta
		boat_visual.rotation.x += _pitch_velocity * delta
		boat_visual.rotation.z += _roll_velocity * delta
	_animate_jellies()
	_update_lights()
	_update_motes(delta)
	_update_mist(delta)
	_face_tide_gate()
	_update_prompt()


func _travel_node() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/SceneTravel")


func _setup_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "DawnEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = INK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#9db4d4")
	environment.ambient_light_energy = 0.64
	world.environment = environment
	add_child(world)
	var key := DirectionalLight3D.new()
	key.name = "DawnKey"
	key.rotation_degrees = Vector3(-46.0, -30.0, 0.0)
	key.light_color = Color("#ffdcb8")
	key.light_energy = 1.08
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 40.0
	key.shadow_bias = 0.14
	key.shadow_normal_bias = 1.6
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.rotation_degrees = Vector3(-30.0, 138.0, 0.0)
	fill.light_color = Color("#6f9ed0")
	fill.light_energy = 0.42
	add_child(fill)


func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "DioramaCamera45"
	camera.set_script(ORBIT_CAMERA_SCRIPT)
	camera.set("orbit_target", CAMERA_TARGET)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = CAMERA_SIZE
	camera.look_at_from_position(CAMERA_POS, CAMERA_TARGET, Vector3.UP)
	camera.current = not Engine.is_editor_hint()
	add_child(camera)


func _build_water_base() -> void:
	water = WATER_SURFACE_SCRIPT.new()
	water.name = "PixelSea"
	water.radius = SEA_RADIUS_X
	water.ellipse_ratio = SEA_RADIUS_Z_RATIO
	water.water_level = WATER_LEVEL
	water.shallow_color = Color("4bd7bd")
	water.deep_color = Color("236eae")
	add_child(water)


func _build_models() -> void:
	if ResourceLoader.exists("res://assets/church_ruins_pixel.glb"):
		var packed := load("res://assets/church_ruins_pixel.glb") as PackedScene
		ruins_root = packed.instantiate() as Node3D
		ruins_root.name = "OptimizedChurchRuins"
		ruins_root.position = MODEL_ROOT_POS
		ruins_root.scale = Vector3.ONE * MODEL_SCALE
		add_child(ruins_root)
		_configure_imported(ruins_root)
		_create_model_collisions(ruins_root)
		facade_mesh = ruins_root.find_child("GothicFacade", true, false) as MeshInstance3D
	else:
		push_error("Missing optimized church ruins: run tools/optimize_church_ruins.py and import assets")
	if ResourceLoader.exists("res://assets/mystic_boat_pixel.glb"):
		var boat_packed := load("res://assets/mystic_boat_pixel.glb") as PackedScene
		boat_root = CharacterBody3D.new()
		boat_root.set_script(BOAT_CONTROLLER_SCRIPT)
		boat_root.name = "OptimizedMysticBoat"
		boat_root.position = _spawn_pos
		boat_root.rotation.y = _spawn_yaw
		boat_visual = boat_packed.instantiate() as Node3D
		boat_visual.name = "BoatVisual"
		boat_visual.scale = Vector3.ONE * BOAT_VISUAL_SCALE
		# Match the shared -Z steering direction, so the prow leads and the wake follows.
		boat_visual.rotation.y = PI
		boat_root.add_child(boat_visual)
		add_child(boat_root)
		_configure_imported(boat_visual)
		var initial_surface: float = water.sample_height(_spawn_pos)
		boat_visual.position.y = initial_surface - boat_root.global_position.y
		water.register_interactor(boat_root, 0.72)
		if camera:
			camera.call("follow_body", boat_root)
	else:
		push_error("Missing optimized boat: run tools/optimize_mystic_island.py and import assets")


func _configure_imported(root: Node) -> void:
	for child in root.get_children():
		_configure_imported(child)
	if root is MeshInstance3D:
		var instance := root as MeshInstance3D
		for surface in range(instance.mesh.get_surface_count()):
			var material := instance.get_active_material(surface)
			if material is StandardMaterial3D:
				var standard := material as StandardMaterial3D
				standard.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
				standard.roughness = 0.95
				standard.specular_mode = BaseMaterial3D.SPECULAR_DISABLED


func _create_model_collisions(node: Node) -> void:
	if node is MeshInstance3D and node.name in SOLID_PARTS:
		var instance := node as MeshInstance3D
		instance.create_trimesh_collision()
		for child in instance.get_children():
			if child is StaticBody3D:
				var body := child as StaticBody3D
				body.name = "Collision_" + str(node.name)
				body.collision_layer = 1
				body.collision_mask = 0
	for child in node.get_children():
		_create_model_collisions(child)


func _apply_art_materials() -> void:
	if ruins_root == null:
		return
	# 1. Rose-window glass softly emits while the stone stays matte.
	if facade_mesh and facade_mesh.mesh and facade_mesh.mesh.get_surface_count() > 0:
		var facade_base := facade_mesh.get_active_material(0) as StandardMaterial3D
		if facade_base and facade_base.albedo_texture:
			var glass_material := ShaderMaterial.new()
			glass_material.shader = load("res://shaders/stained_glass_glow.gdshader")
			glass_material.set_shader_parameter("albedo_tex", facade_base.albedo_texture)
			glass_material.set_shader_parameter("glow_energy", 1.45)
			facade_mesh.material_override = glass_material
	# 2. Jellyfish keep their palette texture and gain a cool bioluminescent lift.
	for i in range(JELLY_NAMES.size()):
		var jelly := ruins_root.find_child(JELLY_NAMES[i], true, false) as MeshInstance3D
		if jelly == null or jelly.mesh == null or jelly.mesh.get_surface_count() == 0:
			continue
		var jelly_base := jelly.get_active_material(0) as StandardMaterial3D
		if jelly_base:
			var jelly_mat := jelly_base.duplicate() as StandardMaterial3D
			jelly_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			jelly_mat.emission_enabled = true
			jelly_mat.albedo_color = Color("#c8ecee")
			jelly_mat.emission = Color("#7fdbe6")
			jelly_mat.emission_texture = jelly_base.albedo_texture
			jelly_mat.emission_energy_multiplier = 0.24
			jelly_mat.roughness = 0.82
			jelly_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			jelly.set_surface_override_material(0, jelly_mat)
		jellies.append({
			"node": jelly,
			"base_pos": jelly.position,
			"base_rot": jelly.rotation,
			"base_scale": jelly.scale,
			"phase": float(i) * 1.37 + 0.4,
		})
	# 3. Seaweed uses a small vertex sway driven by the tips of each mesh.
	for i in range(SEAWEED_NAMES.size()):
		var weed := ruins_root.find_child(SEAWEED_NAMES[i], true, false) as MeshInstance3D
		if weed == null or weed.mesh == null or weed.mesh.get_surface_count() == 0:
			continue
		var weed_base := weed.get_active_material(0) as StandardMaterial3D
		if weed_base == null:
			continue
		var bounds := weed.mesh.get_aabb()
		var weed_mat := ShaderMaterial.new()
		weed_mat.shader = load("res://shaders/swaying_seaweed.gdshader")
		weed_mat.set_shader_parameter("albedo_tex", weed_base.albedo_texture)
		weed_mat.set_shader_parameter("y_min", bounds.position.y)
		weed_mat.set_shader_parameter("y_max", bounds.end.y)
		weed_mat.set_shader_parameter("sway_amount", 0.018)
		weed_mat.set_shader_parameter("sway_speed", 1.05 + 0.08 * float(i % 3))
		weed_mat.set_shader_parameter("sway_phase", float(i) * 1.21)
		weed_mat.set_shader_parameter("tint", Color("#d9f3e6"))
		weed.set_surface_override_material(0, weed_mat)


func _build_rose_window() -> void:
	if ruins_root == null:
		return
	# Warm additive halo, slightly closer to the stone than the glass disc.
	var halo := MeshInstance3D.new()
	halo.name = "RoseWindowHalo"
	var halo_quad := QuadMesh.new()
	halo_quad.size = Vector2(ROSE_WINDOW_SIZE * 1.68, ROSE_WINDOW_SIZE * 1.68)
	halo.mesh = halo_quad
	halo.position = ROSE_WINDOW_POS + Vector3(-0.004, 0.0, 0.0)
	halo.rotation.y = PI * 0.5
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var halo_material := ShaderMaterial.new()
	halo_material.shader = load("res://shaders/rose_window_halo.gdshader")
	halo_material.render_priority = -1
	halo.material_override = halo_material
	add_child(halo)
	rose_window = MeshInstance3D.new()
	rose_window.name = "RoseWindowGlass"
	var quad := QuadMesh.new()
	quad.size = Vector2(ROSE_WINDOW_SIZE, ROSE_WINDOW_SIZE)
	rose_window.mesh = quad
	rose_window.position = ROSE_WINDOW_POS
	# The quad lies flush against the east wall of the chapel (normal +X).
	rose_window.rotation.y = PI * 0.5
	rose_window.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glass := ShaderMaterial.new()
	glass.shader = load("res://shaders/rose_window.gdshader")
	glass.set_shader_parameter("energy", 0.94)
	glass.render_priority = 1
	rose_window.material_override = glass
	add_child(rose_window)


func _animate_jellies() -> void:
	for i in range(jellies.size()):
		var data: Dictionary = jellies[i]
		var jelly: MeshInstance3D = data["node"]
		var base_pos: Vector3 = data["base_pos"]
		var base_rot: Vector3 = data["base_rot"]
		var base_scale: Vector3 = data["base_scale"]
		var phase: float = data["phase"]
		jelly.position = Vector3(base_pos.x, base_pos.y + sin(time * 0.92 + phase) * 0.018, base_pos.z)
		jelly.rotation = Vector3(
			base_rot.x + sin(time * 0.50 + phase * 0.7) * 0.035,
			base_rot.y + sin(time * 0.43 + phase) * 0.30,
			base_rot.z + sin(time * 0.64 + phase * 1.3) * 0.060
		)
		var pulse := 1.0 + sin(time * 1.90 + phase) * 0.045
		jelly.scale = Vector3(base_scale.x * pulse, base_scale.y * (2.0 - pulse), base_scale.z * pulse)


func _build_tide_gate() -> void:
	tide_gate = MeshInstance3D.new()
	tide_gate.name = "TideGatePortal"
	var quad := QuadMesh.new()
	quad.size = TIDE_GATE_SIZE
	tide_gate.mesh = quad
	tide_gate.position = TIDE_GATE_POS
	tide_gate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tide_gate_material = ShaderMaterial.new()
	tide_gate_material.shader = load("res://shaders/tide_gate.gdshader")
	tide_gate_material.set_shader_parameter("energy", 0.92)
	tide_gate.material_override = tide_gate_material
	add_child(tide_gate)
	_face_tide_gate()
	# Rose-coloured pixel ripples under the floating gate.
	gate_ripple_mat = _mat(Color("#f08fbf"), Color("#f08fbf"), 0.55)
	var ring_rx := 1.95
	var ring_rz := 1.18
	for i in range(12):
		var angle := float(i) / 12.0 * TAU + 0.13
		var pos := Vector3(TIDE_GATE_POS.x + cos(angle) * ring_rx, WATER_LEVEL + 0.018, TIDE_GATE_POS.z + sin(angle) * ring_rz)
		var length := 0.30 + 0.12 * float(i % 3)
		var stroke := _box("GateRipple", Vector3(length, 0.016, 0.045), pos, gate_ripple_mat)
		stroke.rotation.y = -angle + PI * 0.5
		stroke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_atmosphere_lights() -> void:
	rose_light = OmniLight3D.new()
	rose_light.name = "RoseWindowGlow"
	rose_light.position = ROSE_LIGHT_POS
	rose_light.light_color = Color("#ffc08f")
	rose_light.light_energy = 1.8
	rose_light.omni_range = 6.6
	rose_light.omni_attenuation = 1.0
	add_child(rose_light)
	tide_light = OmniLight3D.new()
	tide_light.name = "TideGateGlow"
	tide_light.position = TIDE_GATE_POS + Vector3(0.0, 0.05, 0.35)
	tide_light.light_color = Color("#ff9fc6")
	tide_light.light_energy = 1.15
	tide_light.omni_range = 5.2
	add_child(tide_light)
	jelly_light = OmniLight3D.new()
	jelly_light.name = "JellyBioluminescence"
	jelly_light.position = JELLY_LIGHT_POS
	jelly_light.light_color = Color("#6fdcec")
	jelly_light.light_energy = 0.72
	jelly_light.omni_range = 4.8
	add_child(jelly_light)


func _update_lights() -> void:
	if rose_light:
		rose_light.light_energy = 1.80 + sin(time * 1.25) * 0.14 + sin(time * 3.7) * 0.04
	if tide_light:
		tide_light.light_energy = 1.15 + sin(time * 2.4) * 0.10
	if jelly_light:
		jelly_light.light_energy = 0.72 + sin(time * 1.7) * 0.08
	if gate_ripple_mat:
		gate_ripple_mat.emission_energy_multiplier = 0.48 + 0.14 * sin(time * 2.6)


func _face_tide_gate() -> void:
	if tide_gate and camera:
		var delta_pos := camera.global_position - tide_gate.global_position
		tide_gate.rotation.y = atan2(delta_pos.x, delta_pos.z)


func _build_foam_strokes() -> void:
	var cool_mat := _mat(FOAM_COOL, FOAM_COOL, 0.10)
	var warm_mat := _mat(FOAM_WARM, FOAM_WARM, 0.16)
	# 1. Sparse pixel dashes around the outer dawn tide.
	for i in range(28):
		var angle := float(i) * 2.399963
		var radius := 6.95 + float(i % 6) * 0.44
		var pos := Vector3(cos(angle) * radius, WATER_LEVEL + 0.016, sin(angle) * radius * SEA_RADIUS_Z_RATIO)
		if Vector2(pos.x - TIDE_GATE_POS.x, pos.z - TIDE_GATE_POS.z).length() < 2.25:
			continue
		if Vector2(pos.x - BOAT_SPAWN.x, pos.z - BOAT_SPAWN.z).length() < 1.35:
			continue
		var length := 0.30 + float(i % 4) * 0.15
		var stroke := _box("DawnFoam", Vector3(length, 0.016, 0.045 + float(i % 2) * 0.02), pos, warm_mat if i % 5 == 0 else cool_mat)
		var tangent_x := -sin(angle)
		var tangent_z := cos(angle) * SEA_RADIUS_Z_RATIO
		stroke.rotation.y = atan2(-tangent_z, tangent_x)
		stroke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 2. Small ripples hugging each seaweed cluster.
	if ruins_root:
		for i in range(SEAWEED_NAMES.size()):
			var weed := ruins_root.find_child(SEAWEED_NAMES[i], true, false) as MeshInstance3D
			if weed == null or weed.mesh == null:
				continue
			var bounds := weed.global_transform * weed.mesh.get_aabb()
			var center := Vector2(bounds.get_center().x, bounds.get_center().z)
			var rx := bounds.size.x * 0.5 + 0.32
			var rz := bounds.size.z * 0.5 + 0.24
			for k in range(5):
				var a := float(k) * TAU / 5.0 + float(i) * 0.63
				var p := Vector3(center.x + cos(a) * rx, WATER_LEVEL + 0.014, center.y + sin(a) * rz)
				var tangent := Vector2(-rx * sin(a), rz * cos(a))
				var stroke := _box("ShoreFoam", Vector3(0.25 + float(k % 3) * 0.05, 0.014, 0.042), p, cool_mat)
				stroke.rotation.y = atan2(-tangent.y, tangent.x) + 0.14 * float((k % 3) - 1)
				stroke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 3. Warm tide lapping the front arc of the chapel.
	if facade_mesh and facade_mesh.mesh:
		var f_bounds := facade_mesh.global_transform * facade_mesh.mesh.get_aabb()
		var f_center := Vector2(f_bounds.get_center().x, f_bounds.get_center().z)
		var frx := f_bounds.size.x * 0.5 + 0.60
		var frz := f_bounds.size.z * 0.5 + 0.42
		for k in range(11):
			var theta := lerpf(-0.98, 0.98, float(k) / 10.0)
			var p := Vector3(f_center.x + cos(theta) * frx, WATER_LEVEL + 0.015, f_center.y + sin(theta) * frz)
			var tangent := Vector2(-frx * sin(theta), frz * cos(theta))
			var length := 0.26 + float((k * 3) % 4) * 0.055
			var stroke := _box("ChapelFoam", Vector3(length, 0.015, 0.05), p, warm_mat if k % 3 == 0 else cool_mat)
			stroke.rotation.y = atan2(-tangent.y, tangent.x) + 0.10 * float((k % 3) - 1)
			stroke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_mist() -> void:
	for i in range(MIST_BANKS.size()):
		var bank: Dictionary = MIST_BANKS[i]
		var quad := QuadMesh.new()
		quad.size = bank["size"]
		var fog := MeshInstance3D.new()
		fog.name = "MorningMistBank%d" % i
		fog.mesh = quad
		fog.position = bank["pos"]
		fog.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fog.extra_cull_margin = 2.0
		var fog_mat := ShaderMaterial.new()
		fog_mat.shader = load("res://shaders/morning_mist.gdshader")
		fog_mat.set_shader_parameter("opacity", bank["opacity"])
		fog_mat.set_shader_parameter("seed", float(i) * 0.173 + 0.11)
		fog.material_override = fog_mat
		add_child(fog)
		mist_banks.append({
			"node": fog,
			"base_pos": bank["pos"],
			"phase": bank["phase"],
			"drift": bank["drift"],
			"speed": bank["speed"],
		})
	_face_mist()


func _face_mist() -> void:
	if camera == null:
		return
	for i in range(mist_banks.size()):
		var data: Dictionary = mist_banks[i]
		var fog: MeshInstance3D = data["node"]
		var delta_pos := camera.global_position - fog.global_position
		fog.rotation.y = atan2(delta_pos.x, delta_pos.z)


func _update_mist(_delta: float) -> void:
	for i in range(mist_banks.size()):
		var data: Dictionary = mist_banks[i]
		var fog: MeshInstance3D = data["node"]
		var base_pos: Vector3 = data["base_pos"]
		var phase: float = data["phase"]
		var drift: float = data["drift"]
		var speed: float = data["speed"]
		var t := time * speed + phase
		fog.position = Vector3(base_pos.x + sin(t) * drift, base_pos.y + sin(t * 0.7 + 1.2) * 0.035, base_pos.z + cos(t * 0.63) * drift * 0.30)
	_face_mist()


func _build_motes() -> void:
	# Warm dust motes drifting in front of the glowing rose window.
	var anchor := Vector3(0.20, 5.62, 0.25)
	for i in range(20):
		var angle := float(i) * 2.399963
		var r := 0.55 + fmod(float(i) * 0.37, 1.0) * 1.45
		var base := anchor + Vector3(
			(0.5 + 0.25 * cos(angle)) * r * 0.55,
			sin(angle) * r * 0.78,
			cos(angle * 1.7) * r * 0.62
		)
		var color: Color = WARM_MOTES[i % WARM_MOTES.size()]
		var size := 0.05 + float(i % 4) * 0.018
		var mote := _box("RoseDust", Vector3.ONE * size, base, _mat(color, color, 1.05))
		mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mote.rotation = Vector3(0.4, angle, PI * 0.25)
		motes.append({
			"space": "rose", "node": mote, "base": base,
			"phase": float(i) * 0.83, "speed": 0.70 + fmod(float(i) * 0.17, 1.0) * 0.50,
			"amp": 0.10 + fmod(float(i) * 0.29, 1.0) * 0.10,
			"amp_y": 0.12 + fmod(float(i) * 0.41, 1.0) * 0.10,
		})
	# Ember pixels orbiting the Tide Gate, parented so they stay in its plane.
	for i in range(16):
		var color: Color = GATE_MOTES[i % GATE_MOTES.size()]
		var size := 0.055 + float(i % 4) * 0.017
		var mote := _make_box("GateEmber", Vector3.ONE * size, Vector3.ZERO, _mat(color, color, 1.15))
		mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tide_gate.add_child(mote)
		motes.append({
			"space": "gate", "node": mote,
			"phase": float(i) / 16.0 * TAU, "speed": 0.38 + fmod(float(i) * 0.13, 1.0) * 0.22,
			"radius": 1.58 + fmod(float(i) * 0.37, 1.0) * 0.55,
			"depth": 0.10 + fmod(float(i) * 0.31, 1.0) * 0.22,
			"tilt": float(i) * 0.7,
		})


func _update_motes(delta: float) -> void:
	for i in range(motes.size()):
		var data: Dictionary = motes[i]
		var mote: MeshInstance3D = data["node"]
		var phase: float = data["phase"]
		var speed: float = data["speed"]
		var t := time * speed + phase
		if data["space"] == "rose":
			var base: Vector3 = data["base"]
			var amp: float = data["amp"]
			var amp_y: float = data["amp_y"]
			mote.position = base + Vector3(sin(t * 0.77 + phase) * amp, sin(t * 1.13) * amp_y, cos(t * 0.63 + phase) * amp)
			mote.rotation = Vector3(t * 0.6 + phase, t * 0.4, PI * 0.25 + t * 0.2)
		else:
			var radius: float = data["radius"]
			var depth: float = data["depth"]
			var tilt: float = data["tilt"]
			var rr := radius * (1.0 + 0.05 * sin(t * 1.3 + phase))
			mote.position = Vector3(cos(t) * rr, sin(t) * rr * 0.94, depth + 0.08 * sin(t * 1.7 + phase))
			mote.rotation = Vector3(t * 0.6 + tilt, t * 0.8, PI * 0.25 + t * 0.3)


func _setup_input() -> void:
	_bind_keys("boat_forward", [KEY_W, KEY_UP])
	_bind_keys("boat_reverse", [KEY_S, KEY_DOWN])
	_bind_keys("boat_left", [KEY_A, KEY_LEFT])
	_bind_keys("boat_right", [KEY_D, KEY_RIGHT])
	_bind_keys("view_rotate_left", [KEY_Q])
	_bind_keys("view_rotate_right", [KEY_E])
	_bind_keys("travel_interact", [KEY_F, KEY_ENTER])


func _bind_keys(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.20)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		if not InputMap.action_has_event(action, event):
			InputMap.action_add_event(action, event)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ChapelHud"
	layer.layer = 10
	add_child(layer)
	var panel := ColorRect.new()
	panel.name = "TitlePlate"
	panel.position = Vector2(12, 10)
	panel.size = Vector2(236, 35)
	panel.color = Color(0.04, 0.065, 0.11, 0.88)
	layer.add_child(panel)
	var title := Label.new()
	title.position = Vector2(21, 12)
	title.text = "晨雾圣堂"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color("#ffe3c4"))
	layer.add_child(title)
	var subtitle := Label.new()
	subtitle.position = Vector2(22, 32)
	subtitle.text = "DAWN VEIL CHAPEL  /  PIXEL DIORAMA"
	subtitle.add_theme_font_size_override("font_size", 8)
	subtitle.add_theme_color_override("font_color", Color("#9db4c4"))
	layer.add_child(subtitle)
	var footer := Label.new()
	footer.position = Vector2(14, 340)
	footer.text = "WASD 驾船 · Q/E 旋转 · 滚轮缩放 · 点击起涟漪"
	footer.add_theme_font_size_override("font_size", 8)
	footer.add_theme_color_override("font_color", Color("#8797a8"))
	layer.add_child(footer)

	_prompt_panel = Panel.new()
	_prompt_panel.name = "TideGatePrompt"
	var viewport_width := get_viewport().get_visible_rect().size.x
	_prompt_panel.position = Vector2(viewport_width - 156.0, 331)
	_prompt_panel.size = Vector2(144, 20)
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.085, 0.14, 0.93)
	style.border_color = Color("#9a7488")
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	_prompt_panel.add_theme_stylebox_override("panel", style)
	_prompt_panel.visible = false
	layer.add_child(_prompt_panel)
	_prompt_accent = ColorRect.new()
	_prompt_accent.name = "PulseAccent"
	_prompt_accent.position = Vector2(2, 2)
	_prompt_accent.size = Vector2(2, 16)
	_prompt_accent.color = GOLD
	_prompt_panel.add_child(_prompt_accent)
	_prompt_label = Label.new()
	_prompt_label.name = "PromptText"
	_prompt_label.position = Vector2(6, 0)
	_prompt_label.size = Vector2(136, 20)
	_prompt_label.text = "F  返回秘境之海"
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 9)
	_prompt_label.add_theme_color_override("font_color", Color("#ffe2b8"))
	_prompt_panel.add_child(_prompt_label)
	var color_controls := WATER_COLOR_CONTROLS_SCRIPT.new()
	color_controls.configure(water)
	layer.add_child(color_controls)
	var switcher := SCENE_SWITCHER_SCRIPT.new()
	switcher.current_scene_id = "church"
	add_child(switcher)


func _is_boat_near_tide_gate() -> bool:
	if boat_root == null:
		return false
	var offset := Vector2(boat_root.global_position.x - TIDE_GATE_POS.x, boat_root.global_position.z - TIDE_GATE_POS.z)
	return offset.length() <= TIDE_GATE_TRIGGER_RADIUS


func _update_prompt() -> void:
	if _prompt_panel == null:
		return
	var near := _is_boat_near_tide_gate()
	if near != _in_portal_range:
		_in_portal_range = near
		_prompt_panel.visible = near
	if near and _prompt_accent:
		var pulse := 0.5 + 0.5 * sin(time * 4.2)
		_prompt_accent.color = GOLD.lerp(CREAM, pulse)
	if near and Input.is_action_just_pressed("travel_interact"):
		_request_return_to_island()


func _request_return_to_island() -> void:
	var travel := _travel_node()
	if travel and travel.has_method("request_travel"):
		travel.request_travel("island")
		return
	if is_inside_tree():
		get_tree().change_scene_to_file("res://scenes/main.tscn")


func _mat(color: Color, emission: Color = Color.BLACK, strength: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if strength > 0.0:
		material.emission_enabled = true
		material.emission = emission
		material.emission_energy_multiplier = strength
	return material


func _make_box(node_name: String, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
	return instance


func _box(node_name: String, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var instance := _make_box(node_name, size, pos, material)
	add_child(instance)
	return instance


func _cylinder(node_name: String, top: float, bottom: float, height: float, pos: Vector3, material: Material, sides: int) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = sides
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
	add_child(instance)
	return instance
