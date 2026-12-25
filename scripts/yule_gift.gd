class_name YuleGift
extends Node3D

## A tactile, Q-elastic gift. The centre follows a damped spring while held,
## then becomes a little gravity-driven soft body on release: it bounces,
## squashes on impact and stretches back through a damped spring. Volume is
## approximately preserved (xz expands when y compresses).

signal picked_up(gift: YuleGift)
signal released(gift: YuleGift)
signal floor_bounced(gift: YuleGift, impact_speed: float)
signal stack_bounced(gift: YuleGift, support: YuleGift, impact_speed: float)
signal collided(gift_a: YuleGift, gift_b: YuleGift, impact_speed: float)

const GRAVITY := 7.4
const RESTITUTION := 0.57
const HOLD_STIFFNESS := 190.0
const HOLD_DAMPING := 19.0
const SQUASH_STIFFNESS := 265.0
const SQUASH_DAMPING := 8.8
const TILT_STIFFNESS := 155.0
const TILT_DAMPING := 7.6
const MIN_SQUASH := 0.48
const MAX_SQUASH := 1.38

var label := ""
var visual: MeshInstance3D
var snow: YuleSnowField
var solid_rects: Array[Rect2] = []

var grabbed := false
var center := Vector3.ZERO
var velocity := Vector3.ZERO
var held_target := Vector3.ZERO
var home_xz := Vector2.ZERO
var base_scale := 1.7
var base_half_height := 0.06
var collision_radius := 0.045
var half_width_x := 0.045
var half_width_z := 0.045
## Minimum-area horizontal OBB in mesh-local XZ (exact oriented box, not an
## axis-aligned box shrunk to 80% — rotated gift corners never interpenetrate).
var obb_half_x := 0.06
var obb_half_z := 0.06
var obb_local_center := Vector2.ZERO
var obb_axis_u := Vector2.RIGHT
var obb_axis_v := Vector2.DOWN
var _mesh_mid_y := 0.0
var pick_radius := 0.075
var squash := 1.0
var squash_velocity := 0.0
var tilt := Vector2.ZERO            # x = pitch around X, y = roll around Z
var tilt_velocity := Vector2.ZERO
var spin_yaw := 0.0
var spin_velocity := 0.0
var _configured := false
var _shape_phase := 0.0
var bounce_count := 0
var stack_bounce_count := 0
var collision_count := 0
var last_collision_speed := 0.0
var supported_by: YuleGift = null
var last_impact_speed := 0.0
var prev_bottom_y := 0.0
## Floor height imposed by a lower gift in the previous contact-solver pass.
var support_floor_y: float = -INF
## Entire diorama plinth (world XZ), not only the front courtyard. The same
## limits apply while held, falling and colliding, so a parcel cannot escape.
var play_min_x := YuleSnowField.BAKE_MIN_X
var play_max_x := YuleSnowField.BAKE_MIN_X + YuleSnowField.BAKE_SPAN_X
var play_min_z := YuleSnowField.BAKE_MIN_Z
var play_max_z := YuleSnowField.BAKE_MIN_Z + YuleSnowField.BAKE_SPAN_Z


func configure(source_mesh: Mesh, material: Material, gift_label: String, scale_multiplier: float, snow_ref: YuleSnowField, phase: float) -> void:
	label = gift_label
	name = gift_label
	base_scale = scale_multiplier
	_shape_phase = phase
	snow = snow_ref
	visual = MeshInstance3D.new()
	visual.name = "GiftMesh"
	visual.mesh = source_mesh
	visual.material_override = material
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(visual)
	var bounds := source_mesh.get_aabb()
	base_half_height = maxf(bounds.size.y * 0.5 * base_scale, 0.01)
	_mesh_mid_y = bounds.position.y + bounds.size.y * 0.5
	_fit_horizontal_obb(source_mesh)
	collision_radius = maxf(maxf(obb_half_x, obb_half_z) * base_scale * 1.08, 0.02)
	half_width_x = maxf(obb_half_x * base_scale, 0.017)
	half_width_z = maxf(obb_half_z * base_scale, 0.017)
	pick_radius = bounds.size.length() * 0.5 * base_scale * 1.08
	_configured = true
	set_process(true)


func _fit_horizontal_obb(source_mesh: Mesh) -> void:
	# Rotating-calipers style minimum-area rectangle over vertex XZ projections
	# (0.5° resolution is exact to within <0.1 mm for these ~12 cm parcels).
	var pts := PackedVector2Array()
	if source_mesh.get_surface_count() > 0:
		var arrays := source_mesh.surface_get_arrays(0)
		if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] != null:
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var step_i := maxi(1, verts.size() / 900)
			for i in range(0, verts.size(), step_i):
				pts.append(Vector2(verts[i].x, verts[i].z))
	if pts.is_empty():
		obb_half_x = 0.031
		obb_half_z = 0.031
		obb_local_center = Vector2.ZERO
		return
	var best_area := INF
	var best_min := Vector2.ZERO
	var best_max := Vector2.ZERO
	var best_deg := 0.0
	for s in 180:
		var deg := float(s) * 0.5
		var th := deg_to_rad(deg)
		var u := Vector2(cos(th), sin(th))
		var v := Vector2(-sin(th), cos(th))
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for p in pts:
			var pu := p.dot(u)
			var pv := p.dot(v)
			mn.x = minf(mn.x, pu)
			mn.y = minf(mn.y, pv)
			mx.x = maxf(mx.x, pu)
			mx.y = maxf(mx.y, pv)
		var area := (mx.x - mn.x) * (mx.y - mn.y)
		if area < best_area:
			best_area = area
			best_min = mn
			best_max = mx
			best_deg = deg
	var bu := Vector2(cos(deg_to_rad(best_deg)), sin(deg_to_rad(best_deg)))
	var bv := Vector2(-sin(deg_to_rad(best_deg)), cos(deg_to_rad(best_deg)))
	var cu := (best_min.x + best_max.x) * 0.5
	var cv := (best_min.y + best_max.y) * 0.5
	obb_half_x = maxf((best_max.x - best_min.x) * 0.5, 0.01)
	obb_half_z = maxf((best_max.y - best_min.y) * 0.5, 0.01)
	obb_local_center = bu * cu + bv * cv
	obb_axis_u = bu
	obb_axis_v = bv


func get_obb() -> Dictionary:
	# Exact world-space OBB of the visible gift computed directly from physics
	# state (never stale node transforms mid-solver pass), including spin_yaw,
	# elastic tilt and squash-induced sideways bulge.
	var hs := maxf(squash, MIN_SQUASH)
	var ws := 1.0 / sqrt(hs)
	var r := Basis.from_euler(Vector3(tilt.x, spin_yaw, tilt.y))
	var vo := Vector3(0.0, -base_half_height * hs, 0.0)
	var local_mid := Vector3(obb_local_center.x * base_scale * ws, _mesh_mid_y * base_scale * hs, obb_local_center.y * base_scale * ws)
	var world_center: Vector3 = center + r * (vo + local_mid)
	var u3: Vector3 = r * Vector3(obb_axis_u.x * base_scale * ws, 0.0, obb_axis_u.y * base_scale * ws)
	var v3: Vector3 = r * Vector3(obb_axis_v.x * base_scale * ws, 0.0, obb_axis_v.y * base_scale * ws)
	var ux := Vector2(u3.x, u3.z)
	var vx := Vector2(v3.x, v3.z)
	var ulen := maxf(ux.length(), 0.00001)
	var vlen := maxf(vx.length(), 0.00001)
	return {
		"center": Vector2(world_center.x, world_center.z),
		"u": ux / ulen,
		"v": vx / vlen,
		"hx": obb_half_x * ulen + 0.0003,
		"hz": obb_half_z * vlen + 0.0003,
	}


func set_home(x: float, z: float) -> void:
	home_xz = Vector2(x, z)
	reset_to_home()


func reset_to_home() -> void:
	grabbed = false
	velocity = Vector3.ZERO
	squash = 1.0
	squash_velocity = 0.0
	tilt = Vector2.ZERO
	tilt_velocity = Vector2.ZERO
	spin_yaw = 0.0
	spin_velocity = 0.0
	supported_by = null
	support_floor_y = -INF
	var floor_y := get_snow_floor_y(home_xz)
	center = Vector3(home_xz.x, floor_y + base_half_height, home_xz.y)
	prev_bottom_y = center.y - base_half_height
	held_target = center
	_apply_transform()


func get_snow_floor_y(at_xz: Variant = null) -> float:
	# Highest snow point under the parcel footprint: the box rests ON the powder
	# and never penetrates the slope (no z-fighting / no dark intersection line).
	var p := Vector2(center.x, center.z) if at_xz == null else Vector2(at_xz)
	if snow == null:
		return -0.2
	return snow.support_height(p.x, p.y, half_width_x, half_width_z)


func _process(delta: float) -> void:
	tick(delta)


func grab(at_target: Vector3) -> void:
	if not _configured:
		return
	grabbed = true
	supported_by = null
	held_target = at_target
	# A tiny elastic lift sells the grab before the cursor has even moved.
	velocity *= 0.28
	velocity.y += 0.22
	squash_velocity += 0.85
	spin_velocity *= 0.3
	picked_up.emit(self)


func set_hold_target(raw_target: Vector3) -> void:
	if not grabbed:
		return
	var target := raw_target
	target.x = clampf(target.x, play_min_x + collision_radius, play_max_x - collision_radius)
	target.z = clampf(target.z, play_min_z + collision_radius, play_max_z - collision_radius)
	var clearance := collision_radius * (1.0 / sqrt(maxf(squash, MIN_SQUASH)))
	target = push_outside_solids_xz(target, clearance)
	var floor_y := get_snow_floor_y(Vector2(target.x, target.z))
	target.y = clampf(target.y, floor_y + base_half_height + 0.004, floor_y + base_half_height + 0.92)
	held_target = target


func release() -> void:
	if not grabbed:
		return
	grabbed = false
	# Angular follow-through from a sideways fling; a straight drop just falls.
	spin_velocity = clampf(velocity.x * 4.2 - velocity.z * 1.3, -7.0, 7.0)
	released.emit(self)


func tick(raw_delta: float) -> void:
	if not _configured:
		return
	var delta := clampf(raw_delta, 0.0, 1.0 / 30.0)
	if delta <= 0.0:
		return
	prev_bottom_y = get_bottom_y()
	var acceleration := Vector3.ZERO
	if grabbed:
		var error := held_target - center
		acceleration = error * HOLD_STIFFNESS - velocity * HOLD_DAMPING
		velocity += acceleration * delta
		# Keep the pointer-following spring numerically gentle on slow frames.
		var speed := velocity.length()
		if speed > 5.5:
			velocity = velocity * (5.5 / speed)
		center += velocity * delta
		center = push_outside_solids_xz(center, collision_radius)
		var hold_floor := get_snow_floor_y() + base_half_height * maxf(squash, MIN_SQUASH)
		if center.y < hold_floor:
			center.y = hold_floor
			velocity.y = maxf(velocity.y, 0.0)
		var tilt_target := Vector2(clampf(error.z * 2.3, -0.24, 0.24), clampf(-error.x * 2.3, -0.24, 0.24))
		tilt_velocity += ((tilt_target - tilt) * TILT_STIFFNESS - tilt_velocity * TILT_DAMPING) * delta
		tilt += tilt_velocity * delta
		spin_velocity *= exp(-7.0 * delta)
		spin_yaw += spin_velocity * delta
		# Inertial stretch when lifted, compress when the cursor suddenly stops.
		var spring_target := clampf(1.0 + acceleration.y * 0.006, 0.90, 1.16)
		squash_velocity += ((spring_target - squash) * SQUASH_STIFFNESS - squash_velocity * SQUASH_DAMPING) * delta
		squash += squash_velocity * delta
		squash = clampf(squash, MIN_SQUASH, MAX_SQUASH)
	else:
		acceleration.y = -GRAVITY
		velocity.y += acceleration.y * delta
		velocity.x *= exp(-0.28 * delta)
		velocity.z *= exp(-0.28 * delta)
		center += velocity * delta
		_resolve_walls()
		spin_yaw += spin_velocity * delta
		spin_velocity *= exp(-0.42 * delta)
		# Soft landing / rebound.
		var surface := maxf(get_snow_floor_y(), support_floor_y)
		var half_extent := base_half_height * squash
		var bottom := center.y - half_extent
		if bottom <= surface:
			center.y = surface + half_extent
			var impact := -velocity.y
			# Resting contact carries one frame of gravity (~0.25 u/s). Only a
			# real drop/fall should count as a visible rebound.
			if impact > 0.34:
				var pre_vx := velocity.x
				var pre_vz := velocity.z
				velocity.y = impact * RESTITUTION
				velocity.x *= 0.69
				velocity.z *= 0.69
				last_impact_speed = impact
				bounce_count += 1
				# Impact compression: the bottom flattens and the sides swell.
				squash = clampf(squash - minf(0.075 + impact * 0.090, 0.32), MIN_SQUASH, 1.0)
				squash_velocity -= minf(0.35 + impact * 0.42, 2.1)
				tilt_velocity.x += clampf(pre_vz * 1.15, -3.4, 3.4)
				tilt_velocity.y -= clampf(pre_vx * 1.15, -3.4, 3.4)
				spin_velocity += pre_vx * 1.8
				floor_bounced.emit(self, impact)
			else:
				velocity.y = 0.0
				var friction := maxf(0.0, 1.0 - 10.0 * delta)
				velocity.x *= friction
				velocity.z *= friction
				spin_velocity *= maxf(0.0, 1.0 - 8.0 * delta)
				if absf(velocity.x) < 0.006:
					velocity.x = 0.0
				if absf(velocity.z) < 0.006:
					velocity.z = 0.0
		# Damped elastic wobble after the object leaves the hand / hits the snow.
		squash_velocity += ((1.0 - squash) * SQUASH_STIFFNESS - squash_velocity * SQUASH_DAMPING) * delta
		squash += squash_velocity * delta
		squash = clampf(squash, MIN_SQUASH, MAX_SQUASH)
		tilt_velocity += (-tilt * TILT_STIFFNESS - tilt_velocity * TILT_DAMPING) * delta
		tilt += tilt_velocity * delta
		tilt.x = clampf(tilt.x, -0.44, 0.44)
		tilt.y = clampf(tilt.y, -0.44, 0.44)
	_apply_transform()


func _resolve_walls() -> void:
	var radius := collision_radius
	var min_x := play_min_x + radius
	var max_x := play_max_x - radius
	var min_z := play_min_z + radius
	var max_z := play_max_z - radius
	if center.x < min_x:
		center.x = min_x
		velocity.x = absf(velocity.x) * 0.35
	elif center.x > max_x:
		center.x = max_x
		velocity.x = -absf(velocity.x) * 0.35
	if center.z < min_z:
		center.z = min_z
		velocity.z = absf(velocity.z) * 0.35
	elif center.z > max_z:
		center.z = max_z
		velocity.z = -absf(velocity.z) * 0.35
	# Only use escape directions that remain on the plinth. Clamping after an
	# arbitrary push can otherwise put a rear-corner parcel back inside a wall.
	var before := center
	center = push_outside_solids_xz(center, radius)
	var correction := center - before
	if absf(correction.x) > 0.000001:
		velocity.x = signf(correction.x) * absf(velocity.x) * 0.3
	if absf(correction.z) > 0.000001:
		velocity.z = signf(correction.z) * absf(velocity.z) * 0.3


func push_outside_solids_xz(point: Vector3, radius: float) -> Vector3:
	var result := point
	result.x = clampf(result.x, play_min_x + radius, play_max_x - radius)
	result.z = clampf(result.z, play_min_z + radius, play_max_z - radius)
	if not _inside_any_solid(result, radius):
		return result
	# Solve the union of overlapping cottage/lamp footprints, not one rectangle
	# at a time. Face projections and rectangle corners cover concave escapes at
	# adjoining houses; every candidate must be valid against *all* obstacles.
	var candidates: Array[Vector3] = []
	for rect in solid_rects:
		var expanded := rect.grow(radius)
		var left := expanded.position.x
		var right := expanded.end.x
		var back := expanded.position.y
		var front := expanded.end.y
		candidates.append(Vector3(left, result.y, result.z))
		candidates.append(Vector3(right, result.y, result.z))
		candidates.append(Vector3(result.x, result.y, back))
		candidates.append(Vector3(result.x, result.y, front))
		candidates.append(Vector3(left, result.y, back))
		candidates.append(Vector3(left, result.y, front))
		candidates.append(Vector3(right, result.y, back))
		candidates.append(Vector3(right, result.y, front))
	var best := result
	var best_distance := INF
	for candidate in candidates:
		candidate.x = clampf(candidate.x, play_min_x + radius, play_max_x - radius)
		candidate.z = clampf(candidate.z, play_min_z + radius, play_max_z - radius)
		if _inside_any_solid(candidate, radius):
			continue
		var distance := Vector2(candidate.x - result.x, candidate.z - result.z).length_squared()
		if distance < best_distance:
			best_distance = distance
			best = candidate
	return best


func _inside_any_solid(point: Vector3, radius: float) -> bool:
	for rect in solid_rects:
		var expanded := rect.grow(radius)
		if point.x > expanded.position.x and point.x < expanded.end.x and point.z > expanded.position.y and point.z < expanded.end.y:
			return true
	return false


func _apply_transform() -> void:
	position = center
	rotation = Vector3(tilt.x, spin_yaw, tilt.y)
	var height_scale := maxf(squash, MIN_SQUASH)
	var width_scale := 1.0 / sqrt(height_scale)
	visual.scale = Vector3(base_scale * width_scale, base_scale * height_scale, base_scale * width_scale)
	visual.position = Vector3(0.0, -base_half_height * height_scale, 0.0)
	visual.rotation = Vector3.ZERO


## World-space picking sphere around the gift's centre of mass.
func ray_pick_distance(origin: Vector3, direction: Vector3) -> float:
	if not _configured:
		return -1.0
	var radius := pick_radius * (0.5 + 0.5 * sqrt(maxf(squash, MIN_SQUASH)))
	var oc := center - origin
	var along := oc.dot(direction)
	if along < 0.0:
		return -1.0
	var closest_sq := oc.length_squared() - along * along
	if closest_sq > radius * radius:
		return -1.0
	return along - sqrt(radius * radius - closest_sq)


func get_bottom_y() -> float:
	return center.y - base_half_height * squash


func get_half_height() -> float:
	return base_half_height * maxf(squash, MIN_SQUASH)


func get_half_width_x() -> float:
	# Volume preservation: compressed gifts bulge sideways and need more room.
	return half_width_x / sqrt(maxf(squash, MIN_SQUASH))


func get_half_width_z() -> float:
	return half_width_z / sqrt(maxf(squash, MIN_SQUASH))


func get_top_y() -> float:
	return center.y + get_half_height()


func register_support_impact(support: YuleGift, impact: float) -> void:
	stack_bounce_count += 1
	bounce_count += 1
	last_impact_speed = impact
	var pre_vx := velocity.x
	var pre_vz := velocity.z
	squash = clampf(squash - minf(0.052 + impact * 0.078, 0.27), MIN_SQUASH, 1.0)
	squash_velocity -= minf(0.30 + impact * 0.38, 1.9)
	tilt_velocity.x += clampf(pre_vz * 0.72, -2.2, 2.2)
	tilt_velocity.y -= clampf(pre_vx * 0.72, -2.2, 2.2)
	# The lower parcel feels a small share of the landing weight and jiggles.
	support.squash = clampf(support.squash - minf(0.018 + impact * 0.020, 0.10), MIN_SQUASH, 1.0)
	support.squash_velocity -= minf(0.10 + impact * 0.105, 0.58)
	stack_bounced.emit(self, support, impact)


func register_side_collision(other: YuleGift, impact: float) -> void:
	collision_count += 1
	other.collision_count += 1
	last_collision_speed = maxf(last_collision_speed, impact)
	other.last_collision_speed = maxf(other.last_collision_speed, impact)
	if impact > 0.085:
		# Bumping parcels gives a tiny tactile squash as well as momentum.
		var kick := minf(0.26 * impact, 0.42)
		squash_velocity -= kick
		other.squash_velocity -= kick * 0.72
	collided.emit(self, other, impact)


func is_visually_grounded() -> bool:
	var on_support := is_instance_valid(supported_by) and not grabbed
	var floor_y := maxf(get_snow_floor_y(), support_floor_y)
	return not grabbed and (center.y - get_half_height() - floor_y < 0.006 or on_support) and absf(velocity.x) < 0.025 and absf(velocity.z) < 0.025 and absf(velocity.y) < 0.08 and absf(squash - 1.0) < 0.045
