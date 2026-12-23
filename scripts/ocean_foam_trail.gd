extends MultiMeshInstance3D

## Distance-emitted wake geometry. Every foam patch is a small world-space quad
## riding the same swell as the ocean: bright diverging lip trails leave the
## stern, translucent prop-wash widens underneath, and a broken ribbon hugs the
## hull. Growth, drift and erosion are driven by the boat's real motion; no
## sprite sheet, bitmap or static foam decal is involved.
const FOAM_SHADER := preload("res://shaders/ocean_foam.gdshader")
const FOAM_CAPACITY := 512
const HULL_FLECKS := 48
const TRAIL_SPACING := 0.058

var ocean: Node3D
var boat: Node3D
var _particles: Array[Dictionary] = []
var _cursor := HULL_FLECKS
var _travel_since_emit := 0.0
var _last_boat_position := Vector3.ZERO
var _sequence := 0
var _elapsed := 0.0
var _hull_wash_visible := false


func _ready() -> void:
	name = "OceanFoamTrail"
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _foam_quad()
	multimesh.instance_count = FOAM_CAPACITY
	material_override = ShaderMaterial.new()
	material_override.shader = FOAM_SHADER
	(material_override as ShaderMaterial).render_priority = 12
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 2.0
	for index in range(FOAM_CAPACITY):
		_particles.append({
			"alive": false, "position": Vector2.ZERO, "age": 0.0, "life": 1.0,
			"length": 0.1, "width": 0.1, "growth_width": 1.0, "growth_length": 1.0,
			"drift": Vector2.ZERO, "tangent": Vector2(0.0, -1.0), "kind": 0.0,
			"seed": 0.0, "opacity": 1.0,
		})
		_park(index)
	set_process(false)


func track_boat(target: Node3D) -> void:
	boat = target
	_last_boat_position = boat.global_position
	set_process(true)


func _process(delta: float) -> void:
	if boat == null or not is_instance_valid(boat) or ocean == null:
		set_process(false)
		return
	_elapsed += delta
	var speed := _boat_speed()
	var speed_ratio := clampf(maxf(speed, 0.0) / 3.2, 0.0, 1.0)
	_update_hull_wash(speed_ratio)
	var travelled := boat.global_position.distance_to(_last_boat_position)
	_last_boat_position = boat.global_position
	if speed > 0.04 and speed_ratio > 0.022 and travelled < 1.0:
		_travel_since_emit += travelled
		var steps := 0
		while _travel_since_emit >= TRAIL_SPACING and steps < 4:
			_travel_since_emit -= TRAIL_SPACING
			_emit_step(speed_ratio)
			steps += 1
		# A long frame should not create a burst of overlapping new foam.
		if steps == 4:
			_travel_since_emit = minf(_travel_since_emit, TRAIL_SPACING)
	_update_particles(delta)


func _emit_step(speed_ratio: float) -> void:
	var forward := -boat.global_transform.basis.z.normalized()
	var right := boat.global_transform.basis.x.normalized()
	var fwd := Vector2(forward.x, forward.z)
	var rgt := Vector2(right.x, right.z)
	var center := _boat_center()
	var stern_distance := _boat_metric("hull_stern_distance", 1.42)
	var stern_beam := _boat_metric("hull_stern_half_beam", 0.34)
	var boat_xz := Vector2(boat.global_position.x, boat.global_position.z)
	# Leave from the actual transom rather than from a point near midship.
	var stern := boat_xz + rgt * center.x - fwd * stern_distance
	for side in [-1.0, 1.0]:
		var side_sign := float(side)
		# Two bright outer lips trail from the quarters of the hull. Their
		# lateral velocity rises with throttle, opening a wake rather than
		# leaving an evenly spaced row of dots.
		var lip_jitter := absf(_random())
		var lip_point: Vector2 = stern - rgt * side_sign * stern_beam * (0.94 + lip_jitter * 0.08) + fwd * (absf(_random()) * 0.040)
		var lip_drift: Vector2 = rgt * side_sign * (0.105 + speed_ratio * 0.34 + absf(_random()) * 0.045) - fwd * (0.012 + speed_ratio * 0.038)
		var lip_tangent: Vector2 = (-fwd + lip_drift.normalized() * 0.28).normalized()
		_spawn(
			lip_point, lip_drift, lip_tangent,
			(0.215 + speed_ratio * 0.12) * (0.86 + absf(_random()) * 0.31),
			(0.070 + speed_ratio * 0.032) * (0.83 + absf(_random()) * 0.34),
			0.73 + speed_ratio * 0.56 + absf(_random()) * 0.31,
			0.12, (0.77 + absf(_random()) * 0.15) * (0.68 + speed_ratio * 0.32), 1.72, 1.68
		)
		# Diffuse prop-wash fills the middle of the V with larger, slower,
		# transparent aqua clouds. Noise in the shader leaves airy pores.
		var wash_jitter := _random() * 0.034
		var wash_point: Vector2 = stern - rgt * (side_sign * stern_beam * (0.22 + absf(_random()) * 0.46) + wash_jitter) + fwd * (absf(_random()) * 0.030)
		var wash_drift: Vector2 = rgt * side_sign * (0.020 + speed_ratio * 0.052) - fwd * (0.009 + speed_ratio * 0.017)
		var wash_tangent: Vector2 = (-fwd + wash_drift.normalized() * 0.16).normalized()
		_spawn(
			wash_point, wash_drift, wash_tangent,
			(0.245 + speed_ratio * 0.105) * (0.84 + absf(_random()) * 0.31),
			(0.125 + speed_ratio * 0.082) * (0.84 + absf(_random()) * 0.30),
			0.80 + absf(_random()) * 0.38 + speed_ratio * 0.24,
			0.54, (0.30 + speed_ratio * 0.15) * (0.84 + absf(_random()) * 0.28), 1.34, 0.96
		)


func _spawn(
	position_2d: Vector2, drift: Vector2, tangent: Vector2, length: float, width: float,
	life: float, kind: float, opacity: float, growth_width: float, growth_length: float
) -> void:
	var particle := _particles[_cursor]
	particle["alive"] = true
	particle["position"] = position_2d
	particle["age"] = 0.0
	particle["life"] = life
	particle["length"] = length
	particle["width"] = width
	particle["growth_width"] = growth_width
	particle["growth_length"] = growth_length
	particle["drift"] = drift
	particle["tangent"] = tangent
	particle["kind"] = kind
	particle["seed"] = absf(_random())
	particle["opacity"] = opacity
	_cursor = HULL_FLECKS + (_cursor - HULL_FLECKS + 1) % (FOAM_CAPACITY - HULL_FLECKS)


func _update_particles(delta: float) -> void:
	for index in range(HULL_FLECKS, FOAM_CAPACITY):
		var particle := _particles[index]
		if not bool(particle["alive"]):
			continue
		particle["age"] = float(particle["age"]) + delta
		var age := float(particle["age"])
		var life := float(particle["life"])
		if age >= life:
			particle["alive"] = false
			_park(index)
			continue
		var t := age / life
		# Drifting foam quickly settles relative to the moving surface, then
		# spreads outward. Its individual fleck stretches as surface tension
		# gives way; its opacity dissolves rather than popping out.
		var drift_time := age * (1.0 - t * 0.13)
		var point: Vector2 = particle["position"] + (particle["drift"] as Vector2) * drift_time
		var width := float(particle["width"]) * (1.0 + t * float(particle["growth_width"]))
		var length := float(particle["length"]) * (1.0 + t * float(particle["growth_length"]))
		var fade_power := 1.08 if float(particle["kind"]) < 0.34 else 0.92
		var opacity := float(particle["opacity"]) * pow(1.0 - t, fade_power)
		_place_foam(index, point, particle["tangent"], length, width, float(particle["kind"]), float(particle["seed"]), t, opacity)


func _update_hull_wash(speed_ratio: float) -> void:
	# At rest the hull simply sits in the swell. As throttle rises a lace of
	# tangent-aligned foam wakes around the bow and runs aft along both cheeks.
	if speed_ratio < 0.018:
		if not _hull_wash_visible:
			return
		_hull_wash_visible = false
		for index in range(HULL_FLECKS):
			_particles[index]["alive"] = false
			_park(index)
		return
	if not _hull_wash_visible:
		_hull_wash_visible = true
		for index in range(HULL_FLECKS):
			multimesh.set_instance_custom_data(index, Color(0.08, fposmod(sin(float(index + 1) * 12.9898) * 43758.5453, 1.0), 0.90, 0.0))
		# Populate all parked rings once, then only refresh while actually sailing.
		_update_hull_wash(speed_ratio)
		return
	var forward := -boat.global_transform.basis.z.normalized()
	var right := boat.global_transform.basis.x.normalized()
	var center := _boat_center()
	var center_world := boat.global_position + right * center.x - forward * center.y
	var beam := _boat_metric("hull_half_beam", 0.535) * 1.01 + speed_ratio * 0.035
	var keel := _boat_metric("hull_half_length", 1.41) * 0.99 + speed_ratio * 0.045
	for index in range(HULL_FLECKS):
		_particles[index]["alive"] = true
		var angle := TAU * float(index) / float(HULL_FLECKS)
		var along := sin(angle)
		var across := cos(angle)
		var pulse := 0.012 * sin(angle * 5.0 + _elapsed * 1.7 + float(index) * 0.61)
		var offset := right * (across * (beam + pulse)) + forward * (along * (keel + pulse * 0.7))
		var point := center_world + offset
		var tangent_world := -right * (along * beam) + forward * (across * keel)
		var tangent := Vector2(tangent_world.x, tangent_world.z).normalized()
		var bow := smoothstep(-0.08, 0.82, along)
		var cheek := absf(across)
		var stern := smoothstep(0.18, -0.86, along)
		var variation := 0.82 + 0.18 * sin(float(index) * 2.39 + _elapsed * 0.9)
		var opacity := (0.065 + bow * 0.72 + cheek * 0.17 + stern * 0.085) * variation
		opacity *= clampf(speed_ratio * 1.12, 0.0, 1.0)
		if index % 3 == 0:
			opacity *= 0.76
		var length := (0.155 + bow * 0.045 + speed_ratio * 0.024) * (0.86 + 0.14 * sin(float(index) * 1.73))
		var width := (0.045 + bow * 0.022 + speed_ratio * 0.009) * (0.86 + 0.14 * cos(float(index) * 0.79))
		var seed := fposmod(sin(float(index + 1) * 12.9898) * 43758.5453, 1.0)
		_place_foam(index, Vector2(point.x, point.z), tangent, length, width, 0.90, seed, 0.08, opacity)


func _place_foam(
	index: int, point: Vector2, tangent: Vector2, length: float, width: float,
	kind: float, seed: float, age: float, opacity: float
) -> void:
	var surface_height: float = ocean.call("sample_height", Vector3(point.x, 0.0, point.y))
	var base_level: float = ocean.get("water_level")
	var height := surface_height - base_level + 0.026
	var direction := tangent.normalized()
	var x_axis := Vector3(direction.x, 0.0, direction.y) * length
	var z_axis := Vector3(-direction.y, 0.0, direction.x) * width
	var basis := Basis(x_axis, Vector3.UP, z_axis)
	multimesh.set_instance_transform(index, Transform3D(basis, Vector3(point.x, height, point.y)))
	multimesh.set_instance_custom_data(index, Color(age, seed, kind, clampf(opacity, 0.0, 1.0)))


func _park(index: int) -> void:
	multimesh.set_instance_transform(index, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	multimesh.set_instance_custom_data(index, Color(0.0, 0.0, 0.0, 0.0))


func _boat_speed() -> float:
	if boat == null or not is_instance_valid(boat):
		return 0.0
	var value: Variant = boat.get("speed")
	if value is float or value is int:
		return value
	return 0.0


func _boat_center() -> Vector2:
	if boat == null or not is_instance_valid(boat):
		return Vector2.ZERO
	var value: Variant = boat.get("hull_center_local")
	if value is Vector2:
		return value
	return Vector2.ZERO


func _boat_metric(property: String, fallback: float) -> float:
	if boat == null or not is_instance_valid(boat):
		return fallback
	var value: Variant = boat.get(property)
	if value is float or value is int:
		return maxf(float(value), 0.05)
	return fallback


func _random() -> float:
	_sequence += 1
	var value := sin(float(_sequence) * 12.9898) * 43758.5453
	return (value - floor(value)) * 2.0 - 1.0


func _foam_quad() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-0.5, 0.0, -0.5), Vector3(0.5, 0.0, -0.5),
		Vector3(0.5, 0.0, 0.5), Vector3(-0.5, 0.0, 0.5)
	])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	var quad := ArrayMesh.new()
	quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return quad
