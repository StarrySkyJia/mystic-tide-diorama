@tool
extends CharacterBody3D

## Arcade boat handling on the horizontal water plane. The visual model bobs
## independently in mystic_island.gd, so bobbing never disturbs physics.

@export var maximum_speed := 3.2
@export var acceleration := 4.2
@export var braking := 5.5
@export var turn_speed := 1.65
# Open-water sailing ellipse. The 16:9 default framing keeps its whole rim in view.
@export var sea_radius_x := 16.0
@export var sea_radius_z := 12.0
@export var navigate_unbounded := true

var speed := 0.0
# Hull footprint in steering space, measured from the actual imported mesh.
# Wake placement and buoyancy sampling both read these values.
var hull_half_beam := 0.535
var hull_half_length := 1.41
var hull_center_local := Vector2.ZERO
var hull_bow_distance := 1.40
var hull_stern_distance := 1.42
var hull_stern_half_beam := 0.34

# Offline convex envelope of the imported 9,106-triangle hull, already rotated
# into steering space and extended below the waterline. Generating this envelope
# at startup cost 60 ms and its 220-point raw form caused multi-hundred-ms
# physics warm-up stalls; the 32-point baked form keeps the same hull locally.
const BAKED_HULL_POINTS: Array[Vector3] = [
	Vector3(-0.6214091, -0.07527667, -0.22584574), Vector3(-0.5875021, -0.14080715, -0.21280663),
	Vector3(0.23570123, 0.9115698, -1.443968), Vector3(0.19057809, -0.30093667, -0.9926128),
	Vector3(-0.12505427, 0.6859098, 1.4433491), Vector3(-0.07981631, -0.30093667, 0.99171126),
	Vector3(-0.17017749, 0.9566134, 0.26988196), Vector3(0.55156344, 0.5956017, 0.31510225),
	Vector3(0.38270223, 0.9632527, 0.20822102), Vector3(0.37872568, -0.2126948, 0.4130394),
	Vector3(0.05520859, 0.9566134, -1.3987478), Vector3(0.5064403, 0.6408661, -0.4963198),
	Vector3(0.05520874, 0.6408661, 1.4433491), Vector3(0.055208605, -0.16558483, -1.1279911),
	Vector3(-0.3505553, 0.550558, 0.9467735), Vector3(0.0552086, 1.0469216, -1.2181491),
	Vector3(-0.6214091, -0.16558483, -0.0003093928), Vector3(-0.3505554, 0.6408661, -0.5415401),
	Vector3(0.37278217, -0.20585993, -0.40797457), Vector3(0.05520859, 0.82126164, -1.443968),
	Vector3(0.28082454, 0.550558, 1.0818692), Vector3(-0.034922786, -0.14651519, 1.2062804),
	Vector3(0.23570125, 0.28007513, -1.2181491), Vector3(-0.3957933, 0.5956017, 0.6307966),
	Vector3(0.055208612, -0.30093667, -0.9926128), Vector3(-0.12505428, -0.30093667, 0.99171126),
	Vector3(0.19057807, 1.0469216, -1.2181491), Vector3(0.46131715, 0.5956017, 0.6760169),
	Vector3(-0.44080165, 0.550558, 0.13450366), Vector3(0.3362935, -0.25263062, 0.28808415),
	Vector3(-0.30554694, 0.550558, 1.0818692), Vector3(0.38739002, 0.9263726, -0.2535136),
]


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	safe_margin = 0.025
	max_slides = 4
	_create_hull_collision()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var throttle := Input.get_axis("boat_reverse", "boat_forward")
	var steering := Input.get_axis("boat_left", "boat_right")
	if absf(speed) < 0.001 and absf(throttle) < 0.001 and absf(steering) < 0.001:
		velocity = Vector3.ZERO
		return
	var target_speed := throttle * maximum_speed
	var rate := acceleration if absf(throttle) > 0.01 else braking
	speed = move_toward(speed, target_speed, rate * delta)
	var travel_sign := signf(speed) if absf(speed) > 0.02 else 1.0
	var steer_authority := 0.35 + 0.65 * clampf(absf(speed) / maximum_speed, 0.0, 1.0)
	rotation.y -= steering * turn_speed * travel_sign * steer_authority * delta
	velocity = -global_basis.z * speed
	var plane_y := global_position.y
	move_and_slide()
	# Navigation stays on a horizontal plane. Sloped or uneven collision
	# geometry may push a floating body upward; undo that so the root never
	# climbs a bank. Visual heave, pitch and roll belong to the child model.
	global_position.y = plane_y
	velocity.y = 0.0
	if not navigate_unbounded:
		_constrain_to_water()


func reset_motion() -> void:
	speed = 0.0
	velocity = Vector3.ZERO


func _create_hull_collision() -> void:
	var hull := find_child("tripo_part_3", true, false) as MeshInstance3D
	if hull == null or hull.mesh == null:
		push_error("Boat hull mesh tripo_part_3 is missing; no hull collision created")
		return
	var collision := CollisionShape3D.new()
	collision.name = "BoatHullConvexCollision"
	# Only the hull participates in movement. The tall thin sail stays visual,
	# avoiding an oversized collider that would catch on distant ruins.
	# The baked envelope is in steering space for the shared 0.29-scaled model.
	# Church uses the same model at 0.31; scale the points without rebuilding.
	var hull_scale := hull.global_transform.basis.get_scale().x / 0.29
	# The two imported hulls have different pivots. Measure in this body's
	# local steering frame rather than assuming a shared centre or half-length.
	var local_box := (global_transform.affine_inverse() * hull.global_transform) * hull.get_aabb()
	hull_half_beam = maxf(local_box.size.x * 0.5, 0.05)
	hull_half_length = maxf(local_box.size.z * 0.5, 0.05)
	hull_center_local = Vector2(local_box.position.x + hull_half_beam, local_box.position.z + hull_half_length)
	hull_bow_distance = -local_box.position.z
	hull_stern_distance = local_box.end.z
	hull_stern_half_beam = hull_half_beam * 0.66
	var points := PackedVector3Array()
	points.resize(BAKED_HULL_POINTS.size())
	for index in range(BAKED_HULL_POINTS.size()):
		points[index] = BAKED_HULL_POINTS[index] * hull_scale
	var hull_shape := ConvexPolygonShape3D.new()
	hull_shape.points = points
	collision.shape = hull_shape
	add_child(collision)


func _constrain_to_water() -> void:
	var normalized := Vector2(position.x / sea_radius_x, position.z / sea_radius_z)
	if normalized.length() <= 1.0:
		return
	normalized = normalized.normalized()
	position.x = normalized.x * sea_radius_x
	position.z = normalized.y * sea_radius_z
	speed *= -0.12
