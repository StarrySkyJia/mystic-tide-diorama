extends Node2D

## Fresh interactive 2D isometric scene.
## The camera is a 45-degree diamond grid, while the characters and props are
## hand-drawn pixel clusters so the visual language stays close to the source.

const TILE_W := 26.0
const TILE_H := 13.0
const ORIGIN := Vector2(160.0, 76.0)
const MAP_W := 10
const MAP_H := 8
const FURNACE := Vector2(5.0, 1.0)
const WORKBENCH := Vector2(2.0, 3.0)
const MOVE_SPEED := 5.5

const BG := Color("#17121b")
const WALL := Color("#251a25")
const WALL_A := Color("#43252b")
const WALL_B := Color("#5b3030")
const MORTAR := Color("#171219")
const FLOOR_A := Color("#39434d")
const FLOOR_B := Color("#46515b")
const FLOOR_EDGE := Color("#1c252d")
const FLOOR_HI := Color("#78828a")
const IRON := Color("#20202a")
const IRON_HI := Color("#6d5b55")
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

var player := Vector2(5.0, 5.0)
var target := Vector2(5.0, 5.0)
var furnace_on := false
var toast := "靠近熔炉，按 E 点火"
var toast_time := 3.0
var anim_time := 0.0
var blink_time := 0.0
var _font: Font


func _ready() -> void:
	_font = ThemeDB.fallback_font
	RenderingServer.set_default_clear_color(BG)
	queue_redraw()


func _process(delta: float) -> void:
	anim_time += delta
	blink_time = fmod(anim_time, 4.0)
	player = player.move_toward(target, MOVE_SPEED * delta)
	if toast_time > 0.0:
		toast_time -= delta
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var dir := Vector2.ZERO
		match event.keycode:
			KEY_W, KEY_UP:
				dir = Vector2(0, -1)
			KEY_S, KEY_DOWN:
				dir = Vector2(0, 1)
			KEY_A, KEY_LEFT:
				dir = Vector2(-1, 0)
			KEY_D, KEY_RIGHT:
				dir = Vector2(1, 0)
			KEY_E:
				_interact()
		if dir != Vector2.ZERO:
			_try_move(dir)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var clicked := screen_to_world(event.position)
		if clicked.distance_to(FURNACE) < 1.4:
			_interact()
		else:
			var step := Vector2(sign(clicked.x - player.x), sign(clicked.y - player.y))
			if abs(clicked.x - player.x) > abs(clicked.y - player.y):
				step = Vector2(sign(clicked.x - player.x), 0)
			else:
				step = Vector2(0, sign(clicked.y - player.y))
			_try_move(step)


func _try_move(dir: Vector2) -> void:
	var next := target + dir
	if next.x < 0.0 or next.x >= MAP_W or next.y < 0.0 or next.y >= MAP_H:
		return
	if next == FURNACE or next == WORKBENCH:
		return
	target = next
	toast_time = 0.0


func _interact() -> void:
	if target.distance_to(FURNACE) > 1.55:
		toast = "还太远了，走到熔炉旁边再按 E"
		toast_time = 2.0
		return
	furnace_on = not furnace_on
	toast = "熔炉已点燃！" if furnace_on else "熔炉熄灭了"
	toast_time = 2.0


func world_to_screen(world: Vector2, height: float = 0.0) -> Vector2:
	return ORIGIN + Vector2((world.x - world.y) * TILE_W * 0.5, (world.x + world.y) * TILE_H * 0.5 - height)


func screen_to_world(screen: Vector2) -> Vector2:
	var q := screen - ORIGIN
	return Vector2(q.x / (TILE_W * 0.5) + q.y / (TILE_H * 0.5), q.y / (TILE_H * 0.5) - q.x / (TILE_W * 0.5)) * 0.5


func _diamond(center: Vector2, extra_y: float = 0.0) -> PackedVector2Array:
	return PackedVector2Array([
		center + Vector2(TILE_W * 0.5, extra_y),
		center + Vector2(0, TILE_H * 0.5 + extra_y),
		center + Vector2(-TILE_W * 0.5, extra_y),
		center + Vector2(0, -TILE_H * 0.5 + extra_y)
	])


func _draw() -> void:
	_draw_back_wall()
	_draw_floor()
	# Painter's order: props and player are sorted by their isometric depth.
	if player.x + player.y < FURNACE.x + FURNACE.y:
		_draw_player()
		_draw_furnace()
	else:
		_draw_furnace()
		_draw_player()
	_draw_workbench()
	_draw_ui()


func _draw_back_wall() -> void:
	draw_rect(Rect2(0, 0, 320, 138), WALL)
	for row in range(0, 14):
		var y := row * 10
		var off := 0 if row % 2 == 0 else -13
		for col in range(-1, 14):
			var x := col * 26 + off
			var c: Color = WALL_A if (row + col) % 3 else WALL_B
			draw_rect(Rect2(x + 1, y + 1, 24, 8), c)
			if (row * 3 + col) % 5 == 0:
				draw_rect(Rect2(x + 5, y + 4, 7, 1), MORTAR)
	# dark horizontal base where the wall meets the isometric floor
	draw_rect(Rect2(0, 132, 320, 8), MORTAR)


func _draw_floor() -> void:
	for y in range(MAP_H):
		for x in range(MAP_W):
			var center := world_to_screen(Vector2(x, y))
			var c: Color = FLOOR_A if (x + y) % 2 == 0 else FLOOR_B
			draw_colored_polygon(_diamond(center), c)
			draw_polyline(PackedVector2Array([
			center + Vector2(TILE_W * 0.5, 0), center + Vector2(0, TILE_H * 0.5),
			center + Vector2(-TILE_W * 0.5, 0), center + Vector2(0, -TILE_H * 0.5),
			center + Vector2(TILE_W * 0.5, 0)
		]), FLOOR_EDGE, 1.0)
	# warm reflection under the furnace
	var glow := world_to_screen(FURNACE + Vector2(0, 1))
	draw_colored_polygon(PackedVector2Array([
		glow + Vector2(-31, -2), glow + Vector2(31, -2), glow + Vector2(21, 12), glow + Vector2(-21, 12)
	]), Color("#765047"))
	for p in [Vector2(63, 168), Vector2(222, 169), Vector2(101, 193), Vector2(188, 195)]:
		draw_rect(Rect2(p, Vector2(3, 2)), FLOOR_HI)


func _draw_furnace() -> void:
	var p := world_to_screen(FURNACE, 0)
	# rear platform and side plane make the prop read in 45 degrees
	draw_colored_polygon(_diamond(p + Vector2(0, 4)), IRON)
	draw_colored_polygon(PackedVector2Array([
		p + Vector2(24, 4), p + Vector2(12, 11), p + Vector2(12, 22), p + Vector2(24, 15)
	]), Color("#14151d"))
	# Upright pixel-art furnace front
	var left := p.x - 30.0
	var top := p.y - 47.0
	draw_rect(Rect2(left - 5, top - 4, 70, 57), IRON)
	draw_rect(Rect2(left, top, 60, 53), GOLD_DARK)
	draw_rect(Rect2(left + 5, top + 5, 50, 44), Color("#6d261d"))
	# rounded arch, built from stepped pixel bands
	for i in range(0, 5):
		var r := 25.0 + float(i) * 4.0
		draw_arc(Vector2(p.x, top + 25), r, PI, TAU, 22, GOLD_DARK if i < 3 else GOLD, 2.0)
	draw_rect(Rect2(left, top + 23, 8, 29), GOLD)
	draw_rect(Rect2(left + 52, top + 23, 8, 29), GOLD)
	# dark mouth and bright fire
	draw_rect(Rect2(left + 10, top + 19, 40, 30), Color("#33151b"))
	var sway := sin(anim_time * 7.0) * 2.0 if furnace_on else 0.0
	draw_colored_polygon(PackedVector2Array([
		Vector2(p.x - 18 + sway, top + 47), Vector2(p.x - 16, top + 30),
		Vector2(p.x - 7, top + 37), Vector2(p.x, top + 20),
		Vector2(p.x + 7, top + 36), Vector2(p.x + 16, top + 28),
		Vector2(p.x + 18, top + 47)
	]), FIRE if furnace_on else FIRE_DARK)
	if furnace_on:
		draw_colored_polygon(PackedVector2Array([
			Vector2(p.x - 10, top + 47), Vector2(p.x - 7, top + 35), Vector2(p.x, top + 28),
			Vector2(p.x + 8, top + 37), Vector2(p.x + 11, top + 47)
		]), FIRE_HI)
		draw_rect(Rect2(p.x - 4, top + 37, 8, 10), FIRE_CORE)
	# highlight pixels on the arch
	for q in [Vector2(-23, -29), Vector2(-14, -38), Vector2(0, -43), Vector2(14, -38), Vector2(23, -29)]:
		draw_rect(Rect2(p + q, Vector2(4, 3)), GOLD_HI)
	# interaction marker
	if target.distance_to(FURNACE) < 1.55:
		var marker_y := top - 12.0 + sin(anim_time * 3.0) * 2.0
		draw_rect(Rect2(p.x - 2, marker_y, 4, 4), GOLD_HI)


func _draw_workbench() -> void:
	var p := world_to_screen(WORKBENCH, 0)
	draw_colored_polygon(_diamond(p + Vector2(0, 4)), Color("#2b1d1b"))
	draw_rect(Rect2(p.x - 17, p.y - 20, 34, 20), Color("#75432c"))
	draw_rect(Rect2(p.x - 20, p.y - 24, 40, 6), Color("#c37a3c"))
	draw_rect(Rect2(p.x - 13, p.y - 17, 26, 3), Color("#2a1c20"))
	draw_rect(Rect2(p.x - 12, p.y, 5, 12), Color("#39252a"))
	draw_rect(Rect2(p.x + 7, p.y, 5, 12), Color("#39252a"))


func _draw_player() -> void:
	var p := world_to_screen(player, 0)
	var walking := player.distance_to(target) > 0.01
	var bob := sin(anim_time * 12.0) * 1.2 if walking else sin(anim_time * 3.0) * 0.7
	var body := p + Vector2(0, -18 + bob)
	# iso ground shadow
	draw_colored_polygon(PackedVector2Array([
		p + Vector2(-15, 2), p + Vector2(0, -3), p + Vector2(15, 2), p + Vector2(0, 7)
	]), Color("#16141b"))
	# outline, body, and large readable clusters
	draw_circle(body, 19.0, INK, false, 3.0)
	draw_circle(body, 17.0, GREEN_DARK)
	draw_circle(body + Vector2(-1, -2), 15.0, GREEN)
	draw_colored_polygon(PackedVector2Array([
		body + Vector2(-13, -9), body + Vector2(-3, -15), body + Vector2(8, -13),
		body + Vector2(2, -4), body + Vector2(-9, -3)
	]), GREEN_HI)
	draw_colored_polygon(PackedVector2Array([
		body + Vector2(5, 5), body + Vector2(14, 0), body + Vector2(12, 11), body + Vector2(2, 14)
	]), GREEN_SHADOW)
	var closed := blink_time > 3.55 and blink_time < 3.76
	if closed:
		draw_rect(Rect2(body + Vector2(-12, -3), Vector2(8, 2)), INK)
		draw_rect(Rect2(body + Vector2(5, -3), Vector2(8, 2)), INK)
	else:
		_draw_eye(body + Vector2(-7, -4))
		_draw_eye(body + Vector2(8, -4))
	draw_rect(Rect2(body + Vector2(-12, 6), Vector2(2, 5)), TEAR)
	draw_rect(Rect2(body + Vector2(12, 6), Vector2(2, 5)), TEAR)
	draw_rect(Rect2(body + Vector2(-2, 11), Vector2(5, 2)), INK)


func _draw_eye(pos: Vector2) -> void:
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(-5, 3), pos + Vector2(-3, -4), pos + Vector2(2, -5),
		pos + Vector2(6, -1), pos + Vector2(5, 5), pos + Vector2(0, 7)
	]), EYE)
	draw_rect(Rect2(pos + Vector2(-1, -1), Vector2(4, 5)), INK)
	draw_rect(Rect2(pos + Vector2(0, -2), Vector2(2, 2)), Color.WHITE)


func _draw_ui() -> void:
	draw_rect(Rect2(7, 7, 145, 19), Color(0.06, 0.05, 0.08, 0.92))
	draw_rect(Rect2(7, 7, 145, 1), Color("#8d5b41"))
	draw_string(_font, Vector2(14, 20), "WASD / 方向键移动    E 互动", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#f4dba4"))
	if toast_time > 0.0:
		var width := 126.0
		draw_rect(Rect2(97, 219, width, 16), Color(0.04, 0.03, 0.05, 0.9))
		draw_string(_font, Vector2(103, 230), toast, HORIZONTAL_ALIGNMENT_LEFT, width - 8, 7, GOLD_HI)
