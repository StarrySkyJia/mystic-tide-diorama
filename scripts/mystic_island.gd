@tool
extends Node3D

## Mystic Sea reused as a visual-first 45-degree pixel diorama.
## Blender supplies repaired low-poly meshes and tiny palette textures;
## Godot supplies the cut water base, portal, lighting and restrained motion.

const MODEL_SCALE := 0.58
const BOAT_CONTROLLER_SCRIPT := preload("res://scripts/boat_controller.gd")
const WATER_SURFACE_SCRIPT := preload("res://scripts/ocean_water.gd")
const WATER_COLOR_CONTROLS_SCRIPT := preload("res://scripts/water_color_controls.gd")
const ORBIT_CAMERA_SCRIPT := preload("res://scripts/orbit_camera.gd")
const SCENE_SWITCHER_SCRIPT := preload("res://scripts/scene_switcher.gd")
const COARSE_COLLISION := preload("res://assets/mystic_island_coarse_collision.res")
const CAMERA_POS := Vector3(18.0, 15.0, 20.0)
const CAMERA_TARGET := Vector3(0.0, 1.25, 0.0)
const BOAT_SPAWN := Vector3(6.10, 1.23, 0.20)
const BOAT_SPAWN_YAW := PI + 0.35
const PORTAL_TRIGGER_RADIUS := 3.6
const INK := Color("#11121f")
const WATER_SIDE := Color("#1b2038")
const WATER_EDGE := Color("#292d49")
const VIOLET := Color("#b45aaa")
const VIOLET_HI := Color("#efacd9")

var island_root: Node3D
var boat_root: CharacterBody3D
var boat_visual: Node3D
var water
var camera: Camera3D
var portal_light: OmniLight3D
var portal_transform := Transform3D.IDENTITY
var portal_width := 2.68
var portal_height := 4.02
var sparkles: Array[MeshInstance3D] = []
var time := 0.0
var _spawn_pos := BOAT_SPAWN
var _spawn_yaw := BOAT_SPAWN_YAW
var _in_portal_range := false
var _prompt_panel: Panel
var _prompt_accent: ColorRect
var _prompt_label: Label
var _bob_velocity := 0.0
var _pitch_velocity := 0.0
var _roll_velocity := 0.0


func _ready() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	sparkles.clear()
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
			var arrival: Dictionary = travel.consume_arrival("island", BOAT_SPAWN, BOAT_SPAWN_YAW)
			_spawn_pos = arrival.get("spawn", BOAT_SPAWN)
			_spawn_yaw = float(arrival.get("yaw", BOAT_SPAWN_YAW))
	_setup_environment()
	_setup_camera()
	_build_water_base()
	_build_models()
	_build_portal()
	_build_sparkles()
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
	if portal_light:
		portal_light.light_energy = 1.25 + sin(time * 2.6) * 0.13
	for i in range(sparkles.size()):
		var sparkle := sparkles[i]
		sparkle.position.y = float(sparkle.get_meta("base_y")) + sin(time * 1.35 + i * 1.7) * 0.10
		sparkle.rotation.y += delta * 0.65
		sparkle.rotation.z += delta * 0.25
	_update_prompt()


func _travel_node() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/SceneTravel")


func _setup_environment() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = INK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#a49abb")
	environment.ambient_light_energy = 0.68
	world.environment = environment
	add_child(world)
	var key := DirectionalLight3D.new()
	key.name = "MoonKey"
	key.rotation_degrees = Vector3(-54, -32, 0)
	key.light_color = Color("#d4c5e5")
	key.light_energy = 0.90
	key.shadow_enabled = true
	# A single, short-range map avoids cascade shimmer on this small diorama.
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 35.0
	key.shadow_bias = 0.16
	key.shadow_normal_bias = 1.8
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.name = "SeaFill"
	fill.rotation_degrees = Vector3(-32, 138, 0)
	fill.light_color = Color("#667fb5")
	fill.light_energy = 0.32
	add_child(fill)


func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "DioramaCamera45"
	camera.set_script(ORBIT_CAMERA_SCRIPT)
	camera.set("orbit_target", CAMERA_TARGET)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 17.4
	camera.look_at_from_position(CAMERA_POS, CAMERA_TARGET, Vector3.UP)
	camera.current = not Engine.is_editor_hint()
	add_child(camera)


func _build_water_base() -> void:
	water = WATER_SURFACE_SCRIPT.new()
	water.name = "PixelSea"
	water.radius = 10.58
	water.ellipse_ratio = 0.82
	water.water_level = 1.12
	add_child(water)


func _build_models() -> void:
	if ResourceLoader.exists("res://assets/mystic_island_pixel.glb"):
		var packed := load("res://assets/mystic_island_pixel.glb") as PackedScene
		island_root = packed.instantiate() as Node3D
		island_root.name = "OptimizedMysticIsland"
		island_root.scale = Vector3.ONE * MODEL_SCALE
		add_child(island_root)
		_configure_imported(island_root)
		_create_model_collisions(island_root)
	else:
		push_error("Missing optimized island: run tools/optimize_mystic_island.py and import assets")
	if ResourceLoader.exists("res://assets/mystic_boat_pixel.glb"):
		var packed := load("res://assets/mystic_boat_pixel.glb") as PackedScene
		boat_root = CharacterBody3D.new()
		boat_root.set_script(BOAT_CONTROLLER_SCRIPT)
		boat_root.name = "OptimizedMysticBoat"
		boat_root.position = _spawn_pos
		boat_root.rotation.y = _spawn_yaw
		boat_visual = packed.instantiate() as Node3D
		boat_visual.name = "BoatVisual"
		boat_visual.scale = Vector3.ONE * (MODEL_SCALE * 0.50)
		# The imported prow points along local +Z; steering moves along -Z.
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


func _create_model_collisions(node: Node) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		var surfaces: Dictionary = COARSE_COLLISION.get("meshes")
		var faces: PackedVector3Array = surfaces.get(String(instance.name), PackedVector3Array())
		if not faces.is_empty():
			# Offline-clustered surfaces keep the concave silhouette and gaps,
			# without making launch rebuild a BVH from 58k render triangles.
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(faces)
			var collision := CollisionShape3D.new()
			collision.name = instance.name + "CoarseSurface"
			collision.shape = shape
			var body := StaticBody3D.new()
			body.name = instance.name + "StaticSurface"
			body.collision_layer = 1
			body.collision_mask = 0
			body.add_child(collision)
			instance.add_child(body)
	for child in node.get_children():
		_create_model_collisions(child)


func _build_portal() -> void:
	# The source arch is thin in X and wide in Z. Its opening therefore faces
	# +/-X, not +Z. Derive the core plane and height from the actual mesh bounds.
	var arch := island_root.find_child("tripo_part_1", true, false) as MeshInstance3D
	var arch_bounds := arch.global_transform * arch.mesh.get_aabb()
	var arch_center := arch_bounds.get_center()
	var portal := MeshInstance3D.new()
	portal.name = "PixelPortalCore"
	var quad := QuadMesh.new()
	portal_width = (arch_bounds.size.z if arch_bounds.size.x < arch_bounds.size.z else arch_bounds.size.x) * 0.68
	portal_height = arch_bounds.size.y * 0.72
	quad.size = Vector2(portal_width, portal_height)
	portal.mesh = quad
	var opening_bottom := arch_bounds.position.y + 0.12
	portal.position = Vector3(arch_center.x, opening_bottom + portal_height * 0.5, arch_center.z)
	portal.rotation.y = PI * 0.5 if arch_bounds.size.x < arch_bounds.size.z else 0.0
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/pixel_portal.gdshader")
	portal.material_override = material
	add_child(portal)
	portal_transform = portal.global_transform
	portal.set_meta("arch_bounds", arch_bounds)
	portal.set_meta("opening_bottom", opening_bottom)
	portal_light = OmniLight3D.new()
	portal_light.name = "PortalGlow"
	portal_light.position = portal_transform * Vector3(0.0, 0.0, 0.85)
	portal_light.light_color = Color("#df72c3")
	portal_light.light_energy = 1.25
	portal_light.omni_range = 4.8
	add_child(portal_light)


func _build_sparkles() -> void:
	for i in range(18):
		var angle := float(i) * 2.399963
		var local_pos := Vector3(
			cos(angle) * portal_width * (0.46 + (i % 3) * 0.035),
			sin(angle) * portal_height * (0.44 + (i % 3) * 0.025),
			0.10 + (i % 3) * 0.05
		)
		var pos := portal_transform * local_pos
		var size := 0.045 + (i % 3) * 0.018
		var color: Color = VIOLET_HI if i % 4 == 0 else VIOLET
		var sparkle := _box("PortalPixel", Vector3.ONE * size, pos, _mat(color, color, 0.7))
		sparkle.rotation = Vector3(0.35, angle, PI * 0.25)
		sparkle.set_meta("base_y", pos.y)
		sparkles.append(sparkle)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := ColorRect.new()
	panel.position = Vector2(12, 10)
	panel.size = Vector2(202, 35)
	panel.color = Color(0.045, 0.04, 0.085, 0.88)
	layer.add_child(panel)
	var title := Label.new()
	title.position = Vector2(21, 12)
	title.text = "秘境之海"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color("#ead5ee"))
	layer.add_child(title)
	var subtitle := Label.new()
	subtitle.position = Vector2(22, 32)
	subtitle.text = "MYSTIC TIDE  /  PIXEL DIORAMA"
	subtitle.add_theme_font_size_override("font_size", 8)
	subtitle.add_theme_color_override("font_color", Color("#9c8cb5"))
	layer.add_child(subtitle)
	var footer := Label.new()
	footer.position = Vector2(14, 340)
	footer.text = "WASD 驾船 · Q/E 旋转 · 滚轮缩放 · 点击起涟漪"
	footer.add_theme_font_size_override("font_size", 8)
	footer.add_theme_color_override("font_color", Color("#807895"))
	layer.add_child(footer)

	_prompt_panel = Panel.new()
	_prompt_panel.name = "PortalPrompt"
	var viewport_width := get_viewport().get_visible_rect().size.x
	_prompt_panel.position = Vector2(viewport_width - 156.0, 331)
	_prompt_panel.size = Vector2(144, 20)
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.075, 0.06, 0.13, 0.93)
	style.border_color = Color("#8a6f9e")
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
	_prompt_accent.color = VIOLET_HI
	_prompt_panel.add_child(_prompt_accent)
	_prompt_label = Label.new()
	_prompt_label.name = "PromptText"
	_prompt_label.position = Vector2(6, 0)
	_prompt_label.size = Vector2(136, 20)
	_prompt_label.text = "F  前往晨雾圣堂"
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 9)
	_prompt_label.add_theme_color_override("font_color", Color("#f0d9f0"))
	_prompt_panel.add_child(_prompt_label)
	var color_controls := WATER_COLOR_CONTROLS_SCRIPT.new()
	color_controls.configure(water)
	layer.add_child(color_controls)
	var switcher := SCENE_SWITCHER_SCRIPT.new()
	switcher.current_scene_id = "island"
	add_child(switcher)


func _is_boat_near_portal() -> bool:
	if boat_root == null:
		return false
	var portal_center := portal_transform.origin
	var offset := Vector2(boat_root.global_position.x - portal_center.x, boat_root.global_position.z - portal_center.z)
	return offset.length() <= PORTAL_TRIGGER_RADIUS


func _update_prompt() -> void:
	if _prompt_panel == null:
		return
	var travel := _travel_node()
	var busy := travel != null and bool(travel.get("is_traveling"))
	var near := _is_boat_near_portal() and not busy
	if near != _in_portal_range:
		_in_portal_range = near
		_prompt_panel.visible = near
	if near and _prompt_accent:
		var pulse := 0.5 + 0.5 * sin(time * 4.2)
		_prompt_accent.color = VIOLET.lerp(VIOLET_HI, pulse)
	if near and Input.is_action_just_pressed("travel_interact"):
		_request_chapel_travel()


func _request_chapel_travel() -> void:
	var travel := _travel_node()
	if travel and travel.has_method("request_travel"):
		travel.request_travel("church")
		return
	if is_inside_tree():
		get_tree().change_scene_to_file("res://scenes/church.tscn")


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


func _box(node_name: String, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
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
