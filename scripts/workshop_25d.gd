extends Node3D

## Full 2.5D rewrite: every visible object is a shallow 3D volume viewed by
## one orthographic camera from an azimuth of 45 degrees. The low viewport and
## flat, low-poly materials keep the pixel-art silhouette crisp.

const FLOOR_X := 9
const FLOOR_Z := 7
const CAMERA_POS := Vector3(7.0, 7.0, 7.0)
const CAMERA_TARGET := Vector3(0.0, 1.25, 0.0)
const FURNACE_POS := Vector3(0.0, 0.0, -1.65)
const WORKBENCH_POS := Vector3(-2.2, 0.0, -0.2)
const FRONT := Vector3(0.7071, 0.0, 0.7071)
const RIGHT := Vector3(0.7071, 0.0, -0.7071)

const WALL_DARK := Color("#211720")
const BRICK_A := Color("#4a292a")
const BRICK_B := Color("#63342f")
const BRICK_EDGE := Color("#25171e")
const FLOOR_A := Color("#39434d")
const FLOOR_B := Color("#46515b")
const FLOOR_EDGE := Color("#1c252d")
const IRON := Color("#24242e")
const IRON_SIDE := Color("#151821")
const GOLD_DARK := Color("#89502d")
const GOLD := Color("#e1a14a")
const GOLD_HI := Color("#ffe18a")
const FIRE_DARK := Color("#a72f20")
const FIRE := Color("#ed5a24")
const FIRE_HI := Color("#ffad38")
const FIRE_CORE := Color("#ffe6a0")
const GREEN_DARK := Color("#23734e")
const GREEN := Color("#67c66b")
const GREEN_HI := Color("#a9ee86")
const GREEN_SHADOW := Color("#3a9c5e")
const EYE := Color("#fff4d0")
const INK := Color("#161928")
const TEAR := Color("#6ed3e0")

var player: Node3D
var player_body: MeshInstance3D
var fire_root: Node3D
var furnace_light: OmniLight3D
var status_label: Label
var hint_label: Label
var player_target := Vector3(0.0, 0.0, 0.8)
var furnace_on := true
var time := 0.0
var blink := 0.0


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("#17121b"))
	_setup_environment()
	_setup_camera()
	_build_world()
	_build_player()
	_build_ui()


func _process(delta: float) -> void:
	time += delta
	blink = fmod(time, 4.0)
	if player:
		player.position = player.position.move_toward(player_target, delta * 4.0)
		var walking := player.position.distance_to(player_target) > 0.02
		var bob := sin(time * 11.0) * 0.025 if walking else sin(time * 3.0) * 0.012
		player_body.position.y = 0.64 + bob
		var squash := 1.0 + sin(time * 3.0) * 0.025
		player_body.scale = Vector3(1.0 / sqrt(squash), squash, 1.0 / sqrt(squash))
	if fire_root:
		var flame_scale := 1.0 + sin(time * 8.0) * 0.10 + sin(time * 13.7) * 0.05 if furnace_on else 0.28
		fire_root.scale = Vector3(1.0, flame_scale, 1.0)
	if furnace_light:
		furnace_light.light_energy = (2.2 + sin(time * 9.0) * 0.28 + sin(time * 17.0) * 0.14) if furnace_on else 0.0
	_update_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var dir := Vector3.ZERO
		match event.keycode:
			KEY_W, KEY_UP:
				dir = Vector3(0.0, 0.0, -1.0)
			KEY_S, KEY_DOWN:
				dir = Vector3(0.0, 0.0, 1.0)
			KEY_A, KEY_LEFT:
				dir = Vector3(-1.0, 0.0, 0.0)
			KEY_D, KEY_RIGHT:
				dir = Vector3(1.0, 0.0, 0.0)
			KEY_E:
				_interact()
		if dir != Vector3.ZERO:
			_try_move(dir)


func _try_move(dir: Vector3) -> void:
	var next := player_target + dir
	next.x = clamp(next.x, -3.7, 3.7)
	next.z = clamp(next.z, -0.5, 2.8)
	# Leave a small interaction pocket in front of the furnace.
	if Vector2(next.x - FURNACE_POS.x, next.z - FURNACE_POS.z).length() < 1.15:
		return
	player_target = next


func _interact() -> void:
	var distance := Vector2(player_target.x - FURNACE_POS.x, player_target.z - FURNACE_POS.z).length()
	if distance > 1.65:
		hint_label.text = "走到熔炉旁边再按 E"
		return
	furnace_on = not furnace_on
	hint_label.text = "熔炉已点燃！" if furnace_on else "熔炉熄灭了"


func _setup_environment() -> void:
	var environment_node := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#17121b")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#8b6c66")
	environment.ambient_light_energy = 0.72
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment_node.environment = environment
	add_child(environment_node)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	key.light_color = Color("#ffd5ac")
	key.light_energy = 0.65
	key.shadow_enabled = true
	add_child(key)


func _setup_camera() -> void:
	var camera := Camera3D.new()
	camera.name = "IsometricCamera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 6.7
	camera.look_at_from_position(CAMERA_POS, CAMERA_TARGET, Vector3.UP)
	camera.current = true
	add_child(camera)


func _build_world() -> void:
	var floor_mat_a := _material(FLOOR_A)
	var floor_mat_b := _material(FLOOR_B)
	var edge_mat := _material(FLOOR_EDGE)
	for x in range(-4, 5):
		for z in range(-1, 6):
			var mat := floor_mat_a if (x + z) % 2 == 0 else floor_mat_b
			_add_box(self, "Floor_%d_%d" % [x, z], Vector3(1.0, 0.10, 1.0), Vector3(x, -0.06, z), mat)
	# Dark rear wall with chunky extruded bricks.
	_add_box(self, "WallBacking", Vector3(10.0, 4.5, 0.20), Vector3(0.0, 2.15, -2.75), _material(WALL_DARK))
	for row in range(0, 9):
		var y := 0.10 + row * 0.50
		var offset := 0.0 if row % 2 == 0 else -0.45
		for col in range(-5, 6):
			var x := col * 0.90 + offset
			var c: Color = BRICK_A if (row + col) % 3 else BRICK_B
			_add_box(self, "Brick_%d_%d" % [row, col], Vector3(0.84, 0.40, 0.10), Vector3(x, y, -2.62), _material(c))
	# Side wall gives the scene a real corner instead of a flat backdrop.
	_add_box(self, "SideWall", Vector3(0.20, 4.5, 5.3), Vector3(-4.9, 2.15, 0.0), _material(WALL_DARK))
	for row in range(0, 8):
		for depth in range(-2, 5):
			var c: Color = BRICK_A if (row + depth) % 2 else BRICK_B
			_add_box(self, "SideBrick_%d_%d" % [row, depth], Vector3(0.10, 0.42, 0.82), Vector3(-4.78, 0.22 + row * 0.52, depth * 0.90), _material(c))
	_build_furnace()
	_build_workbench()


func _build_furnace() -> void:
	var body_mat := _material(Color("#733026"))
	var mouth_mat := _material(Color("#2b1519"))
	var iron_mat := _material(IRON)
	var gold_mat := _material(GOLD)
	var gold_dark_mat := _material(GOLD_DARK)
	# Body has width, height, and visible side depth.
	_add_box(self, "FurnaceBody", Vector3(3.0, 2.20, 0.72), Vector3(0.0, 1.10, -2.25), body_mat)
	_add_box(self, "FurnaceMouth", Vector3(2.15, 1.60, 0.06), Vector3(0.0, 1.05, -1.86), mouth_mat)
	_add_box(self, "FurnaceLeft", Vector3(0.32, 1.80, 0.62), Vector3(-1.25, 0.90, -1.86), gold_dark_mat)
	_add_box(self, "FurnaceRight", Vector3(0.32, 1.80, 0.62), Vector3(1.25, 0.90, -1.86), gold_dark_mat)
	# Segmented arch ring, extruded in depth so it reads as a 2.5D object.
	var arch_center := Vector3(0.0, 1.72, -1.86)
	for i in range(0, 11):
		var angle := PI - PI * float(i) / 10.0
		var pos := arch_center + Vector3(cos(angle) * 1.25, sin(angle) * 1.25, 0.0)
		var block := _add_box(self, "Arch_%d" % i, Vector3(0.34, 0.22, 0.62), pos, gold_mat, Vector3(0.0, 0.0, angle + PI * 0.5))
		block.material_override = gold_mat if i % 3 else _material(GOLD_HI)
	# A heavy iron ledge under the mouth.
	_add_box(self, "FurnaceLedge", Vector3(3.25, 0.16, 0.86), Vector3(0.0, 0.05, -1.92), iron_mat)
	# Fire planes are simple low-poly cards facing the front camera direction.
	fire_root = Node3D.new()
	fire_root.name = "Fire"
	add_child(fire_root)
	var fire_mat := _material(FIRE, FIRE, 2.2)
	var fire_hi_mat := _material(FIRE_HI, FIRE_HI, 2.6)
	var core_mat := _material(FIRE_CORE, FIRE_CORE, 3.0)
	_add_quad(fire_root, "FireOuter", Vector2(1.45, 1.25), Vector3(0.0, 0.95, -1.80), fire_mat)
	_add_quad(fire_root, "FireMid", Vector2(0.95, 0.95), Vector3(-0.05, 0.83, -1.76), fire_hi_mat)
	_add_quad(fire_root, "FireCore", Vector2(0.48, 0.62), Vector3(0.0, 0.70, -1.72), core_mat)
	# Low-poly flame volumes keep the fire visible from the 45-degree camera;
	# unlike a single flat card, they catch the scene light on both sides.
	var flame_outer := _add_sphere(fire_root, "FlameOuterVolume", 0.62, Vector3(0.0, 0.88, -1.48), fire_mat, 8, 4)
	flame_outer.scale = Vector3(0.95, 1.20, 0.42)
	var flame_mid := _add_sphere(fire_root, "FlameMidVolume", 0.42, Vector3(-0.08, 0.76, -1.38), fire_hi_mat, 8, 4)
	flame_mid.scale = Vector3(0.9, 1.20, 0.40)
	var flame_core := _add_sphere(fire_root, "FlameCoreVolume", 0.25, Vector3(0.0, 0.65, -1.28), core_mat, 6, 3)
	flame_core.scale = Vector3(0.85, 1.25, 0.38)
	furnace_light = OmniLight3D.new()
	furnace_light.name = "FurnaceLight"
	furnace_light.position = Vector3(0.0, 1.0, -0.5)
	furnace_light.light_color = Color("#ff8b38")
	furnace_light.omni_range = 5.0
	furnace_light.shadow_enabled = true
	add_child(furnace_light)


func _build_workbench() -> void:
	var wood := _material(Color("#8a4c2c"))
	var wood_hi := _material(Color("#c47a3c"))
	var dark := _material(Color("#382228"))
	_add_box(self, "WorkbenchTop", Vector3(1.65, 0.18, 0.85), WORKBENCH_POS + Vector3(0.0, 1.20, 0.0), wood_hi)
	_add_box(self, "WorkbenchBody", Vector3(1.45, 0.78, 0.72), WORKBENCH_POS + Vector3(0.0, 0.78, 0.0), wood)
	_add_box(self, "WorkbenchLegA", Vector3(0.18, 0.75, 0.18), WORKBENCH_POS + Vector3(-0.55, 0.30, 0.24), dark)
	_add_box(self, "WorkbenchLegB", Vector3(0.18, 0.75, 0.18), WORKBENCH_POS + Vector3(0.55, 0.30, 0.24), dark)
	_add_box(self, "WorkbenchTool", Vector3(0.55, 0.05, 0.12), WORKBENCH_POS + Vector3(0.25, 1.34, 0.0), _material(GOLD_HI), Vector3(0.0, 0.0, -0.18))


func _build_player() -> void:
	player = Node3D.new()
	player.name = "Player"
	player.position = player_target
	add_child(player)
	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.55
	body_mesh.height = 1.05
	body_mesh.radial_segments = 8
	body_mesh.rings = 4
	player_body = MeshInstance3D.new()
	player_body.name = "PixelBlob"
	player_body.mesh = body_mesh
	player_body.position = Vector3(0.0, 0.64, 0.0)
	player_body.material_override = _material(GREEN)
	player.add_child(player_body)
	# Low-poly light and shadow patches glued to the blob volume.
	var hi := _add_sphere(player, "BlobHighlight", 0.20, Vector3(-0.22, 0.88, 0.12), _material(GREEN_HI), 8, 4)
	hi.scale = Vector3(1.0, 0.65, 0.45)
	var shadow := _add_sphere(player, "BlobShadow", 0.20, Vector3(0.22, 0.42, 0.12), _material(GREEN_SHADOW), 8, 4)
	shadow.scale = Vector3(1.1, 0.60, 0.45)
	var eye_base := Vector3(0.0, 0.86, 0.44)
	for side in [-1.0, 1.0]:
		var eye_pos: Vector3 = eye_base + RIGHT * side * 0.20
		var eye := _add_sphere(player, "Eye_%s" % side, 0.14, eye_pos, _material(EYE), 8, 4)
		var pupil := _add_sphere(player, "Pupil_%s" % side, 0.075, eye_pos + FRONT * 0.10, _material(INK), 6, 3)
		pupil.scale = Vector3(0.8, 1.1, 0.55)
		var tear := _add_box(player, "Tear_%s" % side, Vector3(0.05, 0.17, 0.04), eye_pos + Vector3(0.0, -0.22, 0.02), _material(TEAR))
		tear.rotation_degrees = Vector3(0.0, 0.0, side * 8.0)
	_add_box(player, "Mouth", Vector3(0.16, 0.04, 0.05), Vector3(0.0, 0.46, 0.48), _material(INK))


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UI"
	add_child(layer)
	var panel := ColorRect.new()
	panel.position = Vector2(10, 9)
	panel.size = Vector2(205, 24)
	panel.color = Color(0.04, 0.03, 0.06, 0.92)
	layer.add_child(panel)
	var title := Label.new()
	title.position = Vector2(16, 11)
	title.text = "45° WORKSHOP   WASD 移动   E 互动"
	title.add_theme_font_size_override("font_size", 9)
	title.add_theme_color_override("font_color", GOLD_HI)
	layer.add_child(title)
	hint_label = Label.new()
	hint_label.position = Vector2(16, 214)
	hint_label.size = Vector2(290, 18)
	hint_label.text = "靠近熔炉，按 E 熄火 / 点火"
	hint_label.add_theme_font_size_override("font_size", 9)
	hint_label.add_theme_color_override("font_color", GOLD_HI)
	layer.add_child(hint_label)
	status_label = Label.new()
	status_label.position = Vector2(245, 11)
	status_label.text = ""
	status_label.add_theme_font_size_override("font_size", 8)
	status_label.add_theme_color_override("font_color", Color("#d9d4c7"))
	layer.add_child(status_label)


func _update_ui() -> void:
	if not status_label or not player:
		return
	var near := Vector2(player.position.x - FURNACE_POS.x, player.position.z - FURNACE_POS.z).length() < 1.65
	status_label.text = "● FIRE" if furnace_on else "○ FIRE"
	status_label.modulate = Color("#ffaf50") if furnace_on else Color("#8f8790")
	if near and hint_label.text == "走到熔炉旁边再按 E":
		hint_label.text = "靠近熔炉，按 E 熄火 / 点火"


func _material(color: Color, emission: Color = Color(0, 0, 0, 1), emission_strength: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if emission_strength > 0.0:
		material.emission_enabled = true
		material.emission = emission
		material.emission_energy_multiplier = emission_strength
	return material


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, material: Material, rotation: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.position = pos
	node.rotation = rotation
	node.material_override = material
	parent.add_child(node)
	return node


func _add_sphere(parent: Node3D, node_name: String, radius: float, pos: Vector3, material: Material, segments: int, rings: int) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = segments
	mesh.rings = rings
	node.mesh = mesh
	node.position = pos
	node.material_override = material
	parent.add_child(node)
	return node


func _add_quad(parent: Node3D, node_name: String, size: Vector2, pos: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	var mesh := QuadMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.position = pos
	node.material_override = material
	parent.add_child(node)
	return node
