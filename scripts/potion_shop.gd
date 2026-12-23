@tool
extends Node3D

## A large, fully spatial 45-degree 2.5D potion shop.
## Everything in the room is low-poly 3D geometry under one orthographic camera.

const FRONT := Vector3(0.7071, 0.0, 0.7071)
const RIGHT := Vector3(0.7071, 0.0, -0.7071)
const CAMERA_POS := Vector3(12.0, 10.5, 13.0)
const CAMERA_TARGET := Vector3(0.0, 1.1, 0.0)
const SHOPKEEPER_POS := Vector3(0.7, 0.0, -2.25)
const PLAYER_START := Vector3(0.4, 0.0, 2.5)

const INK := Color("#171421")
const WALL_DARK := Color("#28202c")
const WALL_A := Color("#46323b")
const WALL_B := Color("#56373c")
const WOOD_DARK := Color("#382028")
const WOOD := Color("#6e3c2b")
const WOOD_HI := Color("#a86639")
const WOOD_EDGE := Color("#c58a4d")
const FLOOR_A := Color("#4c3432")
const FLOOR_B := Color("#594039")
const FLOOR_C := Color("#65463d")
const GOLD := Color("#e4b865")
const GOLD_HI := Color("#ffe3a0")
const PURPLE := Color("#4e315f")
const PURPLE_HI := Color("#78518b")
const PURPLE_DARK := Color("#291e3d")
const CAT_FUR := Color("#c58c58")
const CAT_LIGHT := Color("#f2cf93")
const CAT_STRIPE := Color("#80523e")
const EYE_GREEN := Color("#b9ef8a")
const RUG := Color("#294a50")
const RUG_HI := Color("#b47748")
const GLASS_GREEN := Color("#67d88a")
const GLASS_BLUE := Color("#68bfe7")
const GLASS_PINK := Color("#e67da4")
const GLASS_PURPLE := Color("#a985e6")
const GLASS_GOLD := Color("#f0c35e")
const FIRE := Color("#f36a31")
const FIRE_HI := Color("#ffc45c")
const FIRE_CORE := Color("#fff0b0")

var player: Node3D
var player_body: MeshInstance3D
var cat: Node3D
var cat_tail: MeshInstance3D
var fireplace_light: OmniLight3D
var candle_lights: Array[OmniLight3D] = []
var sparkles: Array[MeshInstance3D] = []
var flame_parts: Array[MeshInstance3D] = []
var dialogue_panel: Panel
var dialogue_text: Label
var hint_label: Label
var title_label: Label
var player_target := PLAYER_START
var time := 0.0
var dialogue_index := 0
var dialogue_open := false
var obstacles: Array[Rect2] = []


func _ready() -> void:
	# The scene file intentionally stores only the procedural root. In the editor
	# @tool builds an unsaved viewport preview; at runtime the same code builds
	# the playable shop. Clear previous tool previews when scripts reload.
	for child in get_children():
		remove_child(child)
		child.free()
	obstacles.clear()
	sparkles.clear()
	flame_parts.clear()
	candle_lights.clear()
	player_target = PLAYER_START
	dialogue_open = false
	dialogue_index = 0
	time = 0.0
	RenderingServer.set_default_clear_color(Color("#15111d"))
	_setup_environment()
	_setup_camera()
	_build_room()
	_build_shelves()
	_build_counter()
	_build_fireplace()
	_build_decor()
	_build_cat_shopkeeper()
	_build_player()
	if not Engine.is_editor_hint():
		_build_ui()
	set_process(not Engine.is_editor_hint())


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	time += delta
	player.position = player.position.move_toward(player_target, delta * 3.4)
	var walking := player.position.distance_to(player_target) > 0.02
	player_body.position.y = 0.52 + (sin(time * 12.0) * 0.035 if walking else sin(time * 3.0) * 0.014)
	var squash := 1.0 + sin(time * (11.0 if walking else 3.0)) * 0.035
	player_body.scale = Vector3(1.0 / sqrt(squash), squash, 1.0 / sqrt(squash))
	cat.rotation.z = sin(time * 1.4) * 0.018
	cat_tail.rotation.z = -0.65 + sin(time * 2.0) * 0.28
	for i in range(sparkles.size()):
		var sparkle := sparkles[i]
		sparkle.position.y = sparkle.get_meta("base_y") + sin(time * 1.6 + i * 1.7) * 0.12
		sparkle.rotation.y += delta * 0.8
		sparkle.rotation.z += delta * 0.35
	for i in range(flame_parts.size()):
		flame_parts[i].scale.y = float(flame_parts[i].get_meta("base_flame_y")) * (1.0 + sin(time * 7.0 + i * 1.8) * 0.13)
	fireplace_light.light_energy = 1.4 + sin(time * 8.0) * 0.18 + sin(time * 17.0) * 0.10
	for i in range(candle_lights.size()):
		candle_lights[i].light_energy = 0.40 + sin(time * 4.0 + i * 2.1) * 0.05
	_update_interaction_hint()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var direction := Vector3.ZERO
		match event.keycode:
			KEY_W, KEY_UP:
				direction = Vector3(0, 0, -1)
			KEY_S, KEY_DOWN:
				direction = Vector3(0, 0, 1)
			KEY_A, KEY_LEFT:
				direction = Vector3(-1, 0, 0)
			KEY_D, KEY_RIGHT:
				direction = Vector3(1, 0, 0)
			KEY_E, KEY_SPACE:
				_interact()
		if direction != Vector3.ZERO:
			_try_move(direction)


func _try_move(direction: Vector3) -> void:
	var next := player_target + direction * 0.75
	next.x = clamp(next.x, -4.65, 4.65)
	next.z = clamp(next.z, -3.55, 4.55)
	for rect in obstacles:
		if rect.grow(0.35).has_point(Vector2(next.x, next.z)):
			return
	player_target = next


func _interact() -> void:
	var distance := Vector2(player.position.x - SHOPKEEPER_POS.x, player.position.z - SHOPKEEPER_POS.z).length()
	if distance > 2.45:
		hint_label.text = "走近柜台，猫店主正在等你"
		return
	dialogue_open = true
	dialogue_panel.visible = true
	var lines := [
		"欢迎来到月尾药水铺！每一瓶都经过月光认证。",
		"绿瓶恢复体力，蓝瓶让人做梦，粉色的……先别问。",
		"今天推荐星尘合剂。喝下去不会飞，但会觉得自己会。",
		"斗篷口袋里有小鱼干，这可是本店的硬通货！"
	]
	dialogue_text.text = lines[dialogue_index % lines.size()]
	dialogue_index += 1


func _update_interaction_hint() -> void:
	if dialogue_open:
		hint_label.text = "E / 空格  继续聊天"
		return
	var distance := Vector2(player.position.x - SHOPKEEPER_POS.x, player.position.z - SHOPKEEPER_POS.z).length()
	hint_label.text = "E  与猫店主交谈" if distance < 2.45 else "WASD / 方向键移动   ·   靠近柜台与店主交谈"


func _setup_camera() -> void:
	var camera := Camera3D.new()
	camera.name = "ShopCamera45"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 10.4
	camera.look_at_from_position(CAMERA_POS, CAMERA_TARGET, Vector3.UP)
	camera.current = not Engine.is_editor_hint()
	add_child(camera)


func _setup_environment() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#15111d")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#a590b8")
	environment.ambient_light_energy = 0.60
	world.environment = environment
	add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-52, -28, 0)
	key.light_color = Color("#ffd6a4")
	key.light_energy = 0.72
	key.shadow_enabled = true
	add_child(key)
	var moon := OmniLight3D.new()
	moon.position = Vector3(3.8, 3.6, -2.6)
	moon.light_color = Color("#8fc8ff")
	moon.light_energy = 1.25
	moon.omni_range = 5.0
	add_child(moon)


func _build_room() -> void:
	# A thick foundation and individually modelled planks, not a flat image.
	_box(self, "Foundation", Vector3(11.6, 0.30, 10.6), Vector3(0, -0.22, 0.5), _mat(WOOD_DARK))
	for row in range(18):
		var z := -4.25 + row * 0.55
		for col in range(10):
			var x := -5.0 + col * 1.10
			var palette := [FLOOR_A, FLOOR_B, FLOOR_C, FLOOR_B]
			var material := _mat(palette[(row * 3 + col * 5) % 4])
			_box(self, "Plank", Vector3(1.06, 0.09, 0.51), Vector3(x, -0.015, z), material)
			if (row + col) % 3 == 0:
				_box(self, "PlankGrain", Vector3(0.48, 0.012, 0.018), Vector3(x - 0.15, 0.036, z + 0.10), _mat(WOOD_DARK))
	# Back and left walls, with a genuine visible corner and brick relief.
	_box(self, "BackWall", Vector3(11.6, 5.4, 0.28), Vector3(0, 2.60, -4.75), _mat(WALL_DARK))
	_box(self, "LeftWall", Vector3(0.28, 5.4, 10.5), Vector3(-5.65, 2.60, 0.45), _mat(WALL_DARK))
	for row in range(10):
		for col in range(12):
			var x := -5.5 + col * 1.0 + (0.5 if row % 2 else 0.0)
			if x > 5.45:
				continue
			var color: Color = WALL_A if (row + col) % 3 else WALL_B
			_box(self, "BackBrick", Vector3(0.94, 0.45, 0.08), Vector3(x, 0.28 + row * 0.52, -4.57), _mat(color))
		for col in range(10):
			var z := -4.2 + col * 1.0 + (0.5 if row % 2 else 0.0)
			var color: Color = WALL_B if (row + col) % 3 else WALL_A
			_box(self, "LeftBrick", Vector3(0.08, 0.45, 0.94), Vector3(-5.47, 0.28 + row * 0.52, z), _mat(color))
	# Timber framing ties both walls together.
	for x in [-5.35, -1.8, 1.8, 5.35]:
		_box(self, "BackBeam", Vector3(0.20, 5.1, 0.22), Vector3(x, 2.5, -4.43), _mat(WOOD_DARK))
	_box(self, "BackTopBeam", Vector3(11.4, 0.25, 0.28), Vector3(0, 4.92, -4.43), _mat(WOOD_DARK))
	for z in [-4.4, -0.6, 3.2]:
		_box(self, "SideBeam", Vector3(0.22, 5.1, 0.20), Vector3(-5.34, 2.5, z), _mat(WOOD_DARK))
	_box(self, "SideTopBeam", Vector3(0.28, 0.25, 10.3), Vector3(-5.34, 4.92, 0.45), _mat(WOOD_DARK))
	# A large central rug gives the walkable area a clear silhouette.
	_box(self, "RugBase", Vector3(4.2, 0.035, 3.5), Vector3(0.0, 0.065, 1.85), _mat(RUG))
	for x in [-2.0, 2.0]:
		_box(self, "RugBorder", Vector3(0.12, 0.02, 3.25), Vector3(x, 0.09, 1.85), _mat(RUG_HI))
	for z in [0.25, 3.45]:
		_box(self, "RugBorder", Vector3(4.1, 0.02, 0.12), Vector3(0, 0.09, z), _mat(RUG_HI))
	for i in range(5):
		var rune := _box(self, "RugRune", Vector3(0.50, 0.02, 0.50), Vector3(0, 0.095, 0.65 + i * 0.60), _mat(Color("#487578")))
		rune.rotation.y = PI * 0.25


func _build_shelves() -> void:
	# Three tall shelf bays along the rear wall.
	for bay in range(3):
		var cx := -0.85 + bay * 1.72
		_box(self, "ShelfBack", Vector3(1.58, 3.10, 0.12), Vector3(cx, 2.75, -4.28), _mat(WOOD_DARK))
		for side in [-0.77, 0.77]:
			_box(self, "ShelfPost", Vector3(0.14, 3.28, 0.62), Vector3(cx + side, 2.75, -4.02), _mat(WOOD))
		for level in range(4):
			var y := 1.30 + level * 0.87
			_box(self, "ShelfBoard", Vector3(1.68, 0.13, 0.66), Vector3(cx, y, -4.00), _mat(WOOD_HI))
			_box(self, "ShelfLip", Vector3(1.70, 0.08, 0.08), Vector3(cx, y + 0.04, -3.66), _mat(WOOD_EDGE))
			for slot in range(4):
				var color: Color = [GLASS_GREEN, GLASS_BLUE, GLASS_PINK, GLASS_PURPLE, GLASS_GOLD][(bay * 5 + level * 3 + slot) % 5]
				var pos := Vector3(cx - 0.56 + slot * 0.37, y + 0.09, -3.92 + (0.05 if slot % 2 else 0.0))
				_potion(self, pos, color, 0.68 + (slot % 3) * 0.10, (bay + level + slot) % 3)
	# Left-wall bookcase is rotated into the room, maintaining the same camera.
	var side_shelf := Node3D.new()
	side_shelf.position = Vector3(-4.96, 0, 0.65)
	side_shelf.rotation.y = PI * 0.5
	add_child(side_shelf)
	_box(side_shelf, "SideShelfBack", Vector3(2.60, 3.1, 0.12), Vector3(0, 2.2, 0), _mat(WOOD_DARK))
	for x in [-1.26, 1.26]:
		_box(side_shelf, "SideShelfPost", Vector3(0.14, 3.25, 0.70), Vector3(x, 2.2, 0.25), _mat(WOOD))
	for level in range(4):
		var y := 0.78 + level * 0.86
		_box(side_shelf, "SideShelfBoard", Vector3(2.65, 0.13, 0.72), Vector3(0, y, 0.25), _mat(WOOD_HI))
		for slot in range(6):
			var color: Color = [GLASS_PURPLE, GLASS_GREEN, GLASS_GOLD, GLASS_BLUE][(level + slot) % 4]
			_potion(side_shelf, Vector3(-1.05 + slot * 0.42, y + 0.09, 0.27), color, 0.72 + (slot % 2) * 0.16, slot % 3)
	# Shop sign above the shelves.
	_box(self, "ShopSign", Vector3(4.7, 0.55, 0.15), Vector3(0.85, 4.58, -4.20), _mat(PURPLE_DARK))
	for x in [-1.25, 0.85, 2.95]:
		var star := _box(self, "SignStar", Vector3(0.18, 0.18, 0.05), Vector3(x, 4.58, -4.10), _mat(GOLD, GOLD, 0.4))
		star.rotation.z = PI * 0.25
	var sign_text := Label3D.new()
	sign_text.text = "MOONTAIL  POTIONS"
	sign_text.position = Vector3(0.85, 4.57, -4.09)
	sign_text.font_size = 42
	sign_text.pixel_size = 0.004
	sign_text.modulate = GOLD_HI
	sign_text.outline_size = 0
	add_child(sign_text)


func _build_counter() -> void:
	# A deep wooden counter separates the browsing area from the shopkeeper.
	_box(self, "CounterBody", Vector3(4.35, 1.15, 0.92), Vector3(0.7, 0.60, -1.35), _mat(WOOD))
	_box(self, "CounterTop", Vector3(4.65, 0.20, 1.15), Vector3(0.7, 1.23, -1.35), _mat(WOOD_HI))
	_box(self, "CounterTopInlay", Vector3(4.30, 0.025, 0.75), Vector3(0.7, 1.345, -1.35), _mat(WOOD))
	for x in [-1.0, 0.7, 2.4]:
		_box(self, "CounterPanel", Vector3(1.38, 0.78, 0.08), Vector3(x, 0.62, -0.855), _mat(WOOD_DARK))
		_box(self, "CounterInset", Vector3(1.15, 0.58, 0.05), Vector3(x, 0.62, -0.80), _mat(PURPLE))
		var diamond := _box(self, "CounterRune", Vector3(0.24, 0.24, 0.05), Vector3(x, 0.62, -0.76), _mat(GOLD))
		diamond.rotation.z = PI * 0.25
	# Display bottles, a brass scale, an open ledger and a glowing crystal.
	_potion(self, Vector3(-0.95, 1.36, -1.20), GLASS_PINK, 1.05, 1)
	_potion(self, Vector3(-0.45, 1.36, -1.22), GLASS_BLUE, 0.90, 0)
	_potion(self, Vector3(2.20, 1.36, -1.30), GLASS_GREEN, 1.12, 2)
	_book(Vector3(0.25, 1.38, -1.12))
	_crystal(Vector3(1.42, 1.43, -1.20), GLASS_PURPLE, 0.42)
	# Register collision as one piece of furniture.
	obstacles.append(Rect2(Vector2(-1.50, -1.95), Vector2(4.40, 1.25)))


func _build_fireplace() -> void:
	var cx := -3.65
	_box(self, "Hearth", Vector3(2.15, 0.18, 1.25), Vector3(cx, 0.10, -3.80), _mat(Color("#49404b")))
	_box(self, "FireplaceBody", Vector3(1.95, 2.30, 0.65), Vector3(cx, 1.15, -4.10), _mat(Color("#5a4544")))
	_box(self, "FireplaceMouth", Vector3(1.25, 1.35, 0.10), Vector3(cx, 0.84, -3.72), _mat(INK))
	for x in [-0.82, 0.82]:
		_box(self, "FireplacePillar", Vector3(0.35, 1.70, 0.78), Vector3(cx + x, 0.85, -3.80), _mat(Color("#8b6b57")))
	_box(self, "Mantel", Vector3(2.35, 0.23, 0.95), Vector3(cx, 1.82, -3.82), _mat(WOOD_HI))
	_box(self, "Chimney", Vector3(1.50, 2.50, 0.52), Vector3(cx, 3.12, -4.10), _mat(Color("#4e3a3e")))
	for i in range(3):
		var flame := _sphere(self, "Flame", 0.36 - i * 0.06, Vector3(cx - 0.27 + i * 0.27, 0.52 + (i % 2) * 0.14, -3.57), _mat([FIRE, FIRE_HI, FIRE_CORE][i], [FIRE, FIRE_HI, FIRE_CORE][i], 1.2), 7, 4)
		flame.scale = Vector3(0.85, 1.45, 0.65)
		flame.set_meta("base_flame_y", flame.scale.y)
		flame_parts.append(flame)
	fireplace_light = OmniLight3D.new()
	fireplace_light.position = Vector3(cx, 1.15, -2.9)
	fireplace_light.light_color = Color("#ff9c55")
	fireplace_light.omni_range = 5.0
	fireplace_light.shadow_enabled = true
	add_child(fireplace_light)
	# Mantel clutter.
	_potion(self, Vector3(cx - 0.70, 1.96, -3.74), GLASS_GOLD, 0.72, 1)
	_potion(self, Vector3(cx + 0.70, 1.96, -3.74), GLASS_PURPLE, 0.84, 0)
	obstacles.append(Rect2(Vector2(cx - 1.1, -4.45), Vector2(2.2, 1.15)))


func _build_decor() -> void:
	# Arched moon window on the left wall: a luminous inset with thick mullions.
	var window_root := Node3D.new()
	window_root.position = Vector3(-5.28, 2.9, 3.05)
	window_root.rotation.y = PI * 0.5
	add_child(window_root)
	_box(window_root, "WindowFrame", Vector3(2.05, 2.35, 0.20), Vector3(0, 0, 0), _mat(WOOD_DARK))
	_box(window_root, "WindowGlow", Vector3(1.72, 2.02, 0.08), Vector3(0, 0, 0.13), _mat(Color("#375578"), Color("#5d83b3"), 0.35))
	_box(window_root, "WindowCrossV", Vector3(0.10, 2.12, 0.15), Vector3(0, 0, 0.22), _mat(WOOD_EDGE))
	_box(window_root, "WindowCrossH", Vector3(1.85, 0.10, 0.15), Vector3(0, 0, 0.22), _mat(WOOD_EDGE))
	for i in range(7):
		var star := _box(window_root, "WindowStar", Vector3(0.05, 0.05, 0.02), Vector3(-0.65 + (i % 4) * 0.42, -0.65 + (i / 4) * 0.85 + (i % 2) * 0.25, 0.20), _mat(GOLD_HI, GOLD_HI, 0.8))
		star.rotation.z = PI * 0.25
	# Hanging herbs near the fireplace.
	for i in range(4):
		var root := Vector3(-4.55 + i * 0.36, 3.75, -3.55)
		_cylinder(self, "HerbCord", 0.018, 0.018, 0.70, root + Vector3(0, 0.30, 0), _mat(WOOD_EDGE), 5)
		for j in range(3):
			var leaf := _sphere(self, "HerbLeaf", 0.13, root + Vector3((j % 2) * 0.10, -j * 0.15, 0), _mat(Color("#587449")), 6, 3)
			leaf.scale = Vector3(0.65, 1.35, 0.65)
	# A small round table and stool on the open right side.
	_cylinder(self, "TableTop", 0.80, 0.80, 0.16, Vector3(3.65, 0.90, 1.35), _mat(WOOD_HI), 12)
	_cylinder(self, "TableLeg", 0.16, 0.22, 0.82, Vector3(3.65, 0.43, 1.35), _mat(WOOD_DARK), 8)
	_cylinder(self, "TableFoot", 0.46, 0.52, 0.10, Vector3(3.65, 0.07, 1.35), _mat(WOOD), 8)
	_potion(self, Vector3(3.40, 1.00, 1.35), GLASS_BLUE, 0.82, 0)
	_book(Vector3(3.90, 1.01, 1.30))
	_cylinder(self, "StoolSeat", 0.43, 0.43, 0.15, Vector3(3.85, 0.52, 2.75), _mat(WOOD_HI), 10)
	for offset in [Vector3(-0.25, 0, -0.20), Vector3(0.25, 0, -0.20), Vector3(0, 0, 0.25)]:
		_box(self, "StoolLeg", Vector3(0.10, 0.48, 0.10), Vector3(3.85, 0.25, 2.75) + offset, _mat(WOOD_DARK))
	obstacles.append(Rect2(Vector2(2.80, 0.50), Vector2(1.75, 2.75)))
	# Candles make small pools of warm light without washing out the palette.
	_candle(Vector3(-1.18, 1.40, -1.35), 0.40)
	_candle(Vector3(4.05, 1.00, 1.20), 0.32)
	_candle(Vector3(-4.95, 2.45, 0.55), 0.35)
	obstacles.append(Rect2(Vector2(-5.25, -0.80), Vector2(0.90, 2.90)))


func _build_cat_shopkeeper() -> void:
	cat = Node3D.new()
	cat.name = "MoontailShopkeeper"
	# A raised shopkeeper platform keeps the cloak and clasp visible above the counter.
	cat.position = SHOPKEEPER_POS + Vector3(0, 0.32, 0)
	cat.scale = Vector3.ONE * 1.08
	add_child(cat)
	# Cloak is a real low-poly cone with shoulders, hem, clasp and raised collar.
	var cloak := _cylinder(cat, "Cloak", 0.37, 0.72, 1.25, Vector3(0, 0.76, 0), _mat(PURPLE), 8)
	cloak.rotation.y = PI / 8.0
	_cylinder(cat, "CloakHem", 0.72, 0.73, 0.10, Vector3(0, 0.15, 0), _mat(PURPLE_HI), 8)
	_sphere(cat, "ShoulderLeft", 0.28, Vector3(-0.36, 1.15, 0), _mat(PURPLE_HI), 7, 4)
	_sphere(cat, "ShoulderRight", 0.28, Vector3(0.36, 1.15, 0), _mat(PURPLE_HI), 7, 4)
	# Front panel and embroidered stars face the camera.
	var panel := _box(cat, "CloakFront", Vector3(0.36, 0.75, 0.055), Vector3(0, 0.68, 0.47), _mat(PURPLE_DARK))
	panel.rotation.x = -0.13
	for i in range(3):
		var star := _box(cat, "CloakStar", Vector3(0.11, 0.11, 0.035), Vector3(0, 0.48 + i * 0.26, 0.54 - i * 0.04), _mat(GOLD))
		star.rotation.z = PI * 0.25
	_sphere(cat, "CloakClasp", 0.105, Vector3(0, 1.20, 0.38), _mat(GOLD, GOLD, 0.25), 8, 4)
	# Cat head, muzzle and unmistakable triangular ears.
	_sphere(cat, "CatHead", 0.52, Vector3(0, 1.70, 0.03), _mat(CAT_FUR), 10, 5).scale = Vector3(1.0, 0.90, 0.88)
	for side in [-1.0, 1.0]:
		var ear := _cone(cat, "CatEar", 0.25, 0.58, Vector3(side * 0.33, 2.08, 0.00), _mat(CAT_FUR), 3)
		ear.rotation.z = side * -0.12
		var inner := _cone(cat, "InnerEar", 0.13, 0.36, Vector3(side * 0.33, 2.08, 0.14), _mat(Color("#d99591")), 3)
		inner.rotation.z = side * -0.12
		_sphere(cat, "Muzzle", 0.19, Vector3(side * 0.14, 1.52, 0.43), _mat(CAT_LIGHT), 8, 4).scale = Vector3(1.0, 0.72, 0.65)
		# Large green eyes, dark pupils and a single highlight pixel.
		_sphere(cat, "CatEye", 0.13, Vector3(side * 0.21, 1.77, 0.43), _mat(EYE_GREEN), 8, 4).scale = Vector3(0.85, 1.20, 0.55)
		_sphere(cat, "CatPupil", 0.065, Vector3(side * 0.21, 1.77, 0.51), _mat(INK), 6, 3).scale = Vector3(0.48, 1.25, 0.45)
		_sphere(cat, "EyeGlint", 0.025, Vector3(side * 0.21 - 0.02, 1.82, 0.555), _mat(Color.WHITE, Color.WHITE, 0.3), 5, 3)
		# Forehead stripes.
		for stripe in range(2):
			var mark := _box(cat, "ForeheadStripe", Vector3(0.045, 0.15, 0.025), Vector3(side * (0.10 + stripe * 0.11), 1.98 - stripe * 0.035, 0.34), _mat(CAT_STRIPE))
			mark.rotation.z = side * 0.20
		# Whiskers are thin spatial rods rather than a painted face.
		for w in range(2):
			var whisker := _box(cat, "Whisker", Vector3(0.34, 0.018, 0.018), Vector3(side * 0.38, 1.51 + w * 0.09, 0.47), _mat(CAT_LIGHT))
			whisker.rotation.z = side * (-0.10 + w * 0.18)
	_sphere(cat, "CatNose", 0.075, Vector3(0, 1.60, 0.56), _mat(Color("#6d3543")), 6, 3).scale = Vector3(1.1, 0.75, 0.65)
	# Paws rest over the counter edge.
	for side in [-1.0, 1.0]:
		_sphere(cat, "CatPaw", 0.18, Vector3(side * 0.36, 1.16, 0.62), _mat(CAT_LIGHT), 8, 4).scale = Vector3(1.0, 0.70, 1.15)
	# A curved, animated tail made from several tapered segments.
	cat_tail = _cylinder(cat, "TailBase", 0.11, 0.15, 0.80, Vector3(-0.65, 0.60, -0.10), _mat(CAT_FUR), 7)
	cat_tail.rotation.z = -0.65
	_sphere(cat_tail, "TailTip", 0.14, Vector3(0, 0.43, 0), _mat(CAT_STRIPE), 7, 4)
	# Floating shopkeeper marker.
	var marker := _box(cat, "ShopkeeperMarker", Vector3(0.16, 0.16, 0.16), Vector3(0, 2.63, 0), _mat(GOLD, GOLD, 0.6))
	marker.rotation = Vector3(0.4, 0.4, PI * 0.25)
	sparkles.append(marker)
	marker.set_meta("base_y", marker.position.y)


func _build_player() -> void:
	player = Node3D.new()
	player.name = "Player"
	player.position = PLAYER_START
	add_child(player)
	player_body = _sphere(player, "LittleSlime", 0.43, Vector3(0, 0.52, 0), _mat(GLASS_GREEN), 8, 4)
	_sphere(player, "SlimeHighlight", 0.16, Vector3(-0.16, 0.70, 0.17), _mat(Color("#b5ef9b")), 7, 4).scale = Vector3(1.0, 0.65, 0.6)
	for side in [-1.0, 1.0]:
		var pos: Vector3 = Vector3(0, 0.58, 0.34) + RIGHT * side * 0.14
		_sphere(player, "PlayerEye", 0.09, pos, _mat(Color("#fff0cb")), 7, 4)
		_sphere(player, "PlayerPupil", 0.045, pos + FRONT * 0.065, _mat(INK), 6, 3)
	_sphere(player, "PlayerMouth", 0.045, Vector3(0, 0.37, 0.38), _mat(INK), 6, 3).scale = Vector3(1.4, 0.5, 0.5)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var top := ColorRect.new()
	top.position = Vector2(12, 10)
	top.size = Vector2(330, 31)
	top.color = Color(0.055, 0.035, 0.085, 0.94)
	layer.add_child(top)
	title_label = Label.new()
	title_label.position = Vector2(22, 12)
	title_label.text = "月尾魔法药水铺"
	title_label.add_theme_font_size_override("font_size", 15)
	title_label.add_theme_color_override("font_color", GOLD_HI)
	layer.add_child(title_label)
	var controls := Label.new()
	controls.position = Vector2(22, 31)
	controls.text = "MOONTAIL POTIONS   ·   WASD 移动   E 交谈"
	controls.add_theme_font_size_override("font_size", 8)
	controls.add_theme_color_override("font_color", Color("#c9accd"))
	layer.add_child(controls)
	hint_label = Label.new()
	hint_label.position = Vector2(16, 335)
	hint_label.size = Vector2(450, 18)
	hint_label.add_theme_font_size_override("font_size", 10)
	hint_label.add_theme_color_override("font_color", GOLD_HI)
	layer.add_child(hint_label)
	dialogue_panel = Panel.new()
	dialogue_panel.position = Vector2(32, 267)
	dialogue_panel.size = Vector2(416, 66)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#21172e")
	style.border_color = GOLD
	style.set_border_width_all(2)
	dialogue_panel.add_theme_stylebox_override("panel", style)
	layer.add_child(dialogue_panel)
	var speaker := Label.new()
	speaker.position = Vector2(12, 5)
	speaker.text = "店主 · 月尾"
	speaker.add_theme_font_size_override("font_size", 10)
	speaker.add_theme_color_override("font_color", Color("#d8a7e7"))
	dialogue_panel.add_child(speaker)
	dialogue_text = Label.new()
	dialogue_text.position = Vector2(12, 26)
	dialogue_text.size = Vector2(392, 34)
	dialogue_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_text.add_theme_font_size_override("font_size", 11)
	dialogue_text.add_theme_color_override("font_color", Color("#fff0d0"))
	dialogue_panel.add_child(dialogue_text)
	dialogue_panel.visible = false


func _potion(parent: Node3D, pos: Vector3, color: Color, scale_factor: float, shape: int) -> void:
	var bottle := Node3D.new()
	bottle.position = pos
	bottle.scale = Vector3.ONE * scale_factor
	parent.add_child(bottle)
	var glass := _mat(color, color, 0.18)
	var dark_glass := _mat(color.darkened(0.35))
	if shape == 0:
		_sphere(bottle, "RoundBottle", 0.18, Vector3(0, 0.18, 0), glass, 8, 4).scale = Vector3(1, 1.05, 1)
	elif shape == 1:
		_box(bottle, "SquareBottle", Vector3(0.28, 0.34, 0.25), Vector3(0, 0.18, 0), glass)
	else:
		_cylinder(bottle, "TallBottle", 0.14, 0.18, 0.38, Vector3(0, 0.20, 0), glass, 7)
	_cylinder(bottle, "BottleNeck", 0.07, 0.08, 0.20, Vector3(0, 0.45, 0), dark_glass, 7)
	_cylinder(bottle, "BottleCork", 0.085, 0.085, 0.08, Vector3(0, 0.58, 0), _mat(WOOD_EDGE), 6)
	# A crisp glint and a paper label make each bottle readable at low resolution.
	_box(bottle, "BottleGlint", Vector3(0.035, 0.16, 0.025), Vector3(-0.075, 0.22, 0.16), _mat(Color("#e5f6d7")))
	_box(bottle, "BottleLabel", Vector3(0.15, 0.11, 0.025), Vector3(0, 0.18, 0.18), _mat(Color("#e4cf9c")))
	_box(bottle, "LabelRune", Vector3(0.055, 0.055, 0.015), Vector3(0, 0.18, 0.20), _mat(PURPLE)).rotation.z = PI * 0.25


func _book(pos: Vector3) -> void:
	_box(self, "BookCover", Vector3(0.62, 0.07, 0.44), pos, _mat(PURPLE_DARK), Vector3(0, 0.15, 0))
	_box(self, "BookPages", Vector3(0.56, 0.06, 0.40), pos + Vector3(0, 0.06, 0), _mat(Color("#e5cf9f")), Vector3(0, 0.15, 0))
	for i in range(3):
		_box(self, "BookInk", Vector3(0.27, 0.008, 0.018), pos + Vector3(-0.06, 0.096, -0.10 + i * 0.08), _mat(PURPLE), Vector3(0, 0.15, 0))


func _crystal(pos: Vector3, color: Color, height: float) -> void:
	var crystal := _cylinder(self, "Crystal", 0.0, 0.18, height, pos + Vector3(0, height * 0.5, 0), _mat(color, color, 0.65), 5)
	crystal.rotation.z = -0.12
	_cylinder(self, "CrystalBase", 0.23, 0.25, 0.08, pos, _mat(GOLD), 8)
	var sparkle := _box(self, "CrystalSparkle", Vector3(0.06, 0.06, 0.06), pos + Vector3(0.28, height + 0.15, 0), _mat(GOLD_HI, GOLD_HI, 0.7))
	sparkle.set_meta("base_y", sparkle.position.y)
	sparkles.append(sparkle)


func _candle(pos: Vector3, height: float) -> void:
	_cylinder(self, "Candle", 0.065, 0.075, height, pos + Vector3(0, height * 0.5, 0), _mat(Color("#e7cfaa")), 8)
	var flame := _sphere(self, "CandleFlame", 0.09, pos + Vector3(0, height + 0.10, 0), _mat(FIRE_CORE, FIRE_HI, 1.3), 6, 3)
	flame.scale = Vector3(0.65, 1.35, 0.65)
	flame.set_meta("base_flame_y", flame.scale.y)
	flame_parts.append(flame)
	var light := OmniLight3D.new()
	light.position = pos + Vector3(0, height + 0.25, 0)
	light.light_color = Color("#ffd28a")
	light.omni_range = 2.2
	add_child(light)
	candle_lights.append(light)


func _mat(color: Color, emission: Color = Color.BLACK, strength: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if strength > 0:
		material.emission_enabled = true
		material.emission = emission
		material.emission_energy_multiplier = strength
	return material


func _box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.position = pos
	instance.rotation = rot
	instance.material_override = material
	parent.add_child(instance)
	return instance


func _sphere(parent: Node3D, node_name: String, radius: float, pos: Vector3, material: Material, segments: int = 8, rings: int = 4) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2
	mesh.radial_segments = segments
	mesh.rings = rings
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
	parent.add_child(instance)
	return instance


func _cylinder(parent: Node3D, node_name: String, top: float, bottom: float, height: float, pos: Vector3, material: Material, sides: int = 8) -> MeshInstance3D:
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
	parent.add_child(instance)
	return instance


func _cone(parent: Node3D, node_name: String, radius: float, height: float, pos: Vector3, material: Material, sides: int = 4) -> MeshInstance3D:
	return _cylinder(parent, node_name, 0.0, radius, height, pos, material, sides)
