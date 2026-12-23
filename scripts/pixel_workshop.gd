extends Node2D

## A deliberately 2D pixel-art reconstruction.
## The original reference is not a low-res 3D render: its look comes from
## large, hand-placed color clusters, a small palette, and hard pixel edges.

const W := 180
const H := 256

const BG := Color("#1b1118")
const MORTAR := Color("#120d12")
const BRICK_A := Color("#3a2023")
const BRICK_B := Color("#4a2725")
const BRICK_HI := Color("#63342b")
const BRICK_SOOT := Color("#28171d")
const FLOOR := Color("#30353d")
const FLOOR_HI := Color("#58606a")
const FLOOR_SHADOW := Color("#20262e")
const IRON := Color("#222027")
const IRON_HI := Color("#62534c")
const GOLD_DARK := Color("#8b542f")
const GOLD := Color("#e2a04a")
const GOLD_HI := Color("#ffe08a")
const FIRE_DARK := Color("#a72f20")
const FIRE := Color("#ef5a24")
const FIRE_HI := Color("#ffad38")
const FIRE_CORE := Color("#ffe6a0")
const GREEN_DARK := Color("#23734e")
const GREEN := Color("#67c66b")
const GREEN_HI := Color("#a9ee86")
const GREEN_SHADOW := Color("#3a9c5e")
const EYE := Color("#fff4d0")
const INK := Color("#161928")
const TEAR := Color("#6ed3e0")

var _time := 0.0
var _blink := 0.0


func _ready() -> void:
	RenderingServer.set_default_clear_color(BG)
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	_blink = fmod(_time, 3.8)
	queue_redraw()


func _draw() -> void:
	_draw_wall()
	_draw_furnace()
	_draw_floor()
	_draw_blob()


func _draw_wall() -> void:
	draw_rect(Rect2(0, 0, W, 207), BG)
	# Mortar is intentionally wide and dark; bricks are clean clusters, not noise.
	for row in range(0, 21):
		var y := row * 10
		var offset := 0 if row % 2 == 0 else -9
		for col in range(-1, 12):
			var x := col * 18 + offset
			var shade: Color = [BRICK_A, BRICK_B, BRICK_A, BRICK_HI][(row * 5 + col * 3) % 4]
			draw_rect(Rect2(x + 1, y + 1, 16, 8), shade)
			# One or two broad painted pixels per brick, never full-screen static.
			if (row + col) % 5 == 0:
				draw_rect(Rect2(x + 4, y + 3, 5, 1), BRICK_SOOT)
			if (row * 2 + col) % 7 == 0:
				draw_rect(Rect2(x + 11, y + 6, 3, 1), BRICK_SOOT)
	# A warm horizontal band behind the furnace.
	draw_rect(Rect2(0, 118, W, 2), Color("#58292a"))


func _draw_furnace() -> void:
	var c := Vector2(90, 137)
	# Sparse ordered pixels around the arch: a deliberate halo, not Bayer noise.
	for r in range(67, 76, 3):
		for i in range(9, 172, 7):
			var y := 202 - int(sqrt(max(0.0, float(r * r - (i - 90) * (i - 90)))))
			if y > 115 and (i + r) % 4 == 0:
				draw_rect(Rect2(i, y, 2, 2), Color(0.45, 0.16, 0.10, 0.55))
	# Outer iron silhouette and stone arch bands.
	draw_arc(c, 71.0, PI, TAU, 48, IRON, 13.0)
	draw_line(Vector2(19, 137), Vector2(19, 207), IRON, 13.0)
	draw_line(Vector2(161, 137), Vector2(161, 207), IRON, 13.0)
	draw_arc(c, 66.0, PI, TAU, 48, GOLD_DARK, 9.0)
	draw_line(Vector2(25, 137), Vector2(25, 207), GOLD_DARK, 9.0)
	draw_line(Vector2(155, 137), Vector2(155, 207), GOLD_DARK, 9.0)
	draw_arc(c, 61.0, PI, TAU, 48, GOLD, 5.0)
	draw_line(Vector2(30, 137), Vector2(30, 207), GOLD, 5.0)
	draw_line(Vector2(150, 137), Vector2(150, 207), GOLD, 5.0)
	# Pixel highlights on the arch.
	for p in [Vector2(42, 91), Vector2(51, 79), Vector2(65, 69), Vector2(89, 64), Vector2(116, 71), Vector2(136, 84), Vector2(145, 102)]:
		draw_rect(Rect2(p, Vector2(4, 3)), GOLD_HI)
	# Deep opening.
	var inner := _arch_shape(Vector2(90, 142), 57.0, 204.0, 28)
	draw_colored_polygon(inner, Color("#541d1a"))
	# Back wall lit by the fire.
	draw_rect(Rect2(39, 140, 102, 62), Color("#c54824"))
	for y in range(148, 199, 9):
		draw_line(Vector2(40, y), Vector2(140, y), Color("#e87933"), 2.0)
	# Rear firelight blocks.
	draw_colored_polygon(PackedVector2Array([Vector2(56, 190), Vector2(64, 158), Vector2(78, 143), Vector2(91, 150), Vector2(102, 141), Vector2(119, 165), Vector2(126, 201)]), FIRE_HI)
	draw_colored_polygon(PackedVector2Array([Vector2(68, 200), Vector2(71, 166), Vector2(87, 149), Vector2(100, 169), Vector2(113, 154), Vector2(120, 200)]), FIRE_CORE)
	# Side flames.
	_draw_flame(Vector2(54, 194), 1.0)
	_draw_flame(Vector2(128, 195), 0.86)
	# Furnace ledge.
	draw_rect(Rect2(34, 201, 112, 6), IRON)
	draw_rect(Rect2(39, 201, 102, 2), GOLD_DARK)
	for x in range(43, 139, 12):
		draw_rect(Rect2(x, 204, 7, 3), FIRE_DARK)


func _arch_shape(center: Vector2, radius: float, bottom: float, steps: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(steps + 1):
		var a := PI - PI * float(i) / float(steps)
		points.append(center + Vector2(cos(a) * radius, sin(a) * radius))
	points.append(Vector2(center.x + radius, bottom))
	points.append(Vector2(center.x - radius, bottom))
	return points


func _draw_flame(origin: Vector2, scale: float) -> void:
	var sway := sin(_time * 7.0 + origin.x) * 2.0
	var p := Vector2(origin.x + sway, origin.y)
	draw_colored_polygon(PackedVector2Array([
		p + Vector2(-11, 6), p + Vector2(-9, -10 * scale), p + Vector2(-2, -22 * scale),
		p + Vector2(1, -8 * scale), p + Vector2(9, -16 * scale), p + Vector2(11, 5)
	]), FIRE_DARK)
	draw_colored_polygon(PackedVector2Array([
		p + Vector2(-7, 5), p + Vector2(-4, -7 * scale), p + Vector2(1, -14 * scale),
		p + Vector2(4, -5 * scale), p + Vector2(7, 4)
	]), FIRE_HI)
	draw_rect(Rect2(p + Vector2(-3, -5), Vector2(6, 9)), FIRE_CORE)


func _draw_floor() -> void:
	draw_rect(Rect2(0, 207, W, H - 207), FLOOR)
	# Large floor slabs like the reference, with hard 1px seams.
	for x in range(0, W + 1, 45):
		draw_rect(Rect2(x, 207, 2, 49), FLOOR_SHADOW)
	for y in [222, 241]:
		draw_rect(Rect2(0, y, W, 2), FLOOR_SHADOW)
	# Warm reflected light under the furnace.
	draw_colored_polygon(PackedVector2Array([Vector2(35, 207), Vector2(145, 207), Vector2(166, 226), Vector2(15, 226)]), Color("#72514b"))
	for x in range(0, W + 1, 45):
		draw_rect(Rect2(x, 207, 2, 49), FLOOR_SHADOW)
	for y in [222, 241]:
		draw_rect(Rect2(0, y, W, 2), FLOOR_SHADOW)
	for p in [Vector2(9, 214), Vector2(24, 231), Vector2(157, 215), Vector2(120, 233), Vector2(68, 216)]:
		draw_rect(Rect2(p, Vector2(3, 2)), FLOOR_HI)


func _draw_blob() -> void:
	var bob := sin(_time * 3.2) * 1.5
	var center := Vector2(90, 185 + bob)
	# Pixel shadow.
	draw_rect(Rect2(center.x - 26, center.y + 25, 52, 5), Color("#17141a"))
	draw_rect(Rect2(center.x - 20, center.y + 30, 40, 2), Color("#17141a"))
	# Dark pixel outline and body.
	draw_circle(center, 30.0, INK, false, 3.0)
	draw_circle(center, 27.0, GREEN_DARK)
	draw_circle(center + Vector2(0, -2), 24.0, GREEN)
	# Large, readable light/shadow clusters.
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(-19, -15), center + Vector2(-5, -24), center + Vector2(11, -22),
		center + Vector2(2, -10), center + Vector2(-12, -7)
	]), GREEN_HI)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(8, 8), center + Vector2(25, 0), center + Vector2(21, 17),
		center + Vector2(6, 23), center + Vector2(0, 15)
	]), GREEN_SHADOW)
	# Eyes blink occasionally, using chunky 1px stair steps.
	var eyes_closed := _blink > 3.42 and _blink < 3.62
	if eyes_closed:
		draw_rect(Rect2(center + Vector2(-17, -4), Vector2(11, 2)), INK)
		draw_rect(Rect2(center + Vector2(7, -4), Vector2(11, 2)), INK)
	else:
		_draw_eye(center + Vector2(-11, -5), -1.0)
		_draw_eye(center + Vector2(11, -5), 1.0)
	# Tears and tiny mouth are signature details from the reference.
	draw_rect(Rect2(center + Vector2(-16, 8), Vector2(3, 6)), TEAR)
	draw_rect(Rect2(center + Vector2(14, 8), Vector2(3, 6)), TEAR)
	draw_rect(Rect2(center + Vector2(-2, 15), Vector2(5, 2)), INK)
	draw_rect(Rect2(center + Vector2(0, 17), Vector2(2, 1)), INK)


func _draw_eye(pos: Vector2, direction: float) -> void:
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(-7, 4), pos + Vector2(-4, -4), pos + Vector2(2, -6),
		pos + Vector2(7, -1), pos + Vector2(6, 7), pos + Vector2(-1, 8)
	]), EYE)
	draw_rect(Rect2(pos + Vector2(direction * 1, -1), Vector2(4, 6)), INK)
	draw_rect(Rect2(pos + Vector2(direction * 2, -2), Vector2(2, 2)), Color.WHITE)
