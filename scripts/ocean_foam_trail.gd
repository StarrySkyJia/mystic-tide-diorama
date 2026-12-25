extends MultiMeshInstance3D

## Two coherent stern ribbons, one per quarter, plus a short-lived aerated
## wash directly behind the transom. Emission distance, lateral drift and
## tangent come from the measured hull and real boat velocity. Every quad
## rides the same wave field as buoyancy. The shader supplies a crisp ribbon
## core, its translucent turquoise shoulder, and torn froth for the stern
## wash; no sprite or bitmap is involved.
const FOAM_SHADER := preload("res://shaders/ocean_foam.gdshader")
const FOAM_CAPACITY := 256
const TRAIL_SPACING := 0.055
const STERN_EMIT_EVERY := 2

var ocean: Node3D
var boat: Node3D
var contact_fx: Node3D
var _particles: Array[Dictionary] = []
var _cursor := 0
var _travel_since_emit := 0.0
var _emission_count := 0
var _last_boat_position := Vector3.ZERO
var _elapsed := 0.0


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
			"alive": false, "origin": Vector2.ZERO, "forward": Vector2(0.0, -1.0),
			"right": Vector2(1.0, 0.0), "side": 1.0, "speed": 0.0,
			"emitter_center": Vector2.ZERO, "lateral_drift": 0.0, "back_drift": 0.0, "age": 0.0, "life": 1.0,
			"length": 0.1, "width": 0.1, "growth_width": 1.0, "growth_length": 1.0,
			"seed": 0.0, "opacity": 1.0, "kind": 0.0,
		})
		_park(index)
	set_process(false)


func set_crest_light(
		edge: Color, body: Color, light: Color, gain: float, feather: float,
		froth_energy := 1.0
) -> void:
	var material := material_override as ShaderMaterial
	if material == null:
		return
	material.set_shader_parameter("foam_edge_color", edge)
	material.set_shader_parameter("foam_body_color", body)
	material.set_shader_parameter("foam_light_color", light)
	material.set_shader_parameter("foam_light_gain", clampf(gain, 0.0, 1.0))
	material.set_shader_parameter("froth_feather", clampf(feather, 0.0, 1.0))
	material.set_shader_parameter("froth_energy", clampf(froth_energy, 0.001, 1.0))


func get_wake_summary() -> Dictionary:
	var ribbon_active := 0
	var left_active := 0
	var right_active := 0
	var stern_active := 0
	var stern_center_error := 0.0
	var inward_quads := 0
	var minimum_lane_offset := INF
	for particle in _particles:
		if not bool(particle["alive"]):
			continue
		var kind := float(particle["kind"])
		if kind > 0.5:
			stern_active += 1
			var stern_emitter: Vector2 = particle["emitter_center"]
			var stern_origin: Vector2 = particle["origin"]
			var stern_right: Vector2 = particle["right"]
			stern_center_error = maxf(stern_center_error, absf((stern_origin - stern_emitter).dot(stern_right)))
			continue
		ribbon_active += 1
		var side := float(particle["side"])
		if side < 0.0:
			left_active += 1
		else:
			right_active += 1
		# A ribbon may only move away from the centerline on its emitter's side.
		# Keep this check independent from the particle's rendered tangent so a
		# swapped origin/drift sign regression (two crossing ribbons) is caught.
		var emitter_center: Vector2 = particle["emitter_center"]
		var right: Vector2 = particle["right"]
		var origin: Vector2 = particle["origin"]
		var age := float(particle["age"])
		var life := float(particle["life"])
		var drift_time := age * (1.0 - (age / life) * 0.08)
		var start_offset := (origin - emitter_center).dot(right) * side
		var outward_travel := float(particle["lateral_drift"]) * drift_time
		if side * side != 1.0 or start_offset <= 0.0 or outward_travel <= 0.0:
			inward_quads += 1
		minimum_lane_offset = minf(minimum_lane_offset, start_offset + maxf(outward_travel, 0.0))
	return {
		"ribbon_quads": ribbon_active, "left_quads": left_active, "right_quads": right_active,
		"stern_quads": stern_active, "stern_center_error": stern_center_error,
		"inward_quads": inward_quads, "minimum_lane_offset": minimum_lane_offset,
	}


func track_boat(target: Node3D) -> void:
	boat = target
	_last_boat_position = boat.global_position
	set_process(true)


func _process(delta: float) -> void:
	if boat == null or not is_instance_valid(boat) or ocean == null:
		set_process(false)
		return
	_elapsed += delta
	var speed := maxf(_boat_speed(), 0.0)
	var speed_ratio := clampf(speed / 3.2, 0.0, 1.0)
	var travelled := boat.global_position.distance_to(_last_boat_position)
	_last_boat_position = boat.global_position
	if speed > 0.04 and speed_ratio > 0.022 and travelled < 1.0:
		_travel_since_emit += travelled
		var steps := 0
		while _travel_since_emit >= TRAIL_SPACING and steps < 4:
			_travel_since_emit -= TRAIL_SPACING
			_emit_pair(speed, speed_ratio)
			_emission_count += 1
			if _emission_count % STERN_EMIT_EVERY == 0:
				_emit_stern_froth(speed, speed_ratio)
			steps += 1
		if steps == 4:
			_travel_since_emit = minf(_travel_since_emit, TRAIL_SPACING)
	_update_particles(delta)


func _emit_pair(speed: float, speed_ratio: float) -> void:
	var forward := -boat.global_transform.basis.z.normalized()
	var right := boat.global_transform.basis.x.normalized()
	var fwd := Vector2(forward.x, forward.z).normalized()
	var rgt := Vector2(right.x, right.z).normalized()
	var center := _boat_center()
	var stern_distance := _boat_metric("hull_stern_distance", 1.42)
	var stern_beam := _boat_metric("hull_stern_half_beam", 0.34)
	var boat_xz := Vector2(boat.global_position.x, boat.global_position.z)
	var stern := boat_xz + rgt * center.x - fwd * stern_distance
	# One matched particle per quarter at the same longitudinal step. `side`
	# is +1 for starboard/right and -1 for port/left: origin offset and outward
	# drift must use the same sign, otherwise the two ribbons cross behind the
	# stern. The lateral component is tied to actual hull speed; a slow boat
	# gets a short narrow ribbon instead of a sideways blob.
	var lateral_drift := speed * (0.28 + 0.22 * speed_ratio) + 0.08 * speed_ratio
	var back_drift := 0.012 + 0.028 * speed_ratio
	for side in [-1.0, 1.0]:
		var side_sign := float(side)
		var wobble := absf(_noise(41 + _cursor)) * 0.018
		var origin := stern + rgt * side_sign * stern_beam * (0.94 + wobble) + fwd * wobble
		var life := 0.76 + speed_ratio * 0.50 + absf(_noise(91 + _cursor)) * 0.14
		var length := (0.205 + speed_ratio * 0.095) * (0.96 + absf(_noise(7 + _cursor)) * 0.09)
		var width := (0.125 + speed_ratio * 0.060) * (0.95 + absf(_noise(19 + _cursor)) * 0.10)
		var opacity := (0.94 + absf(_noise(23 + _cursor)) * 0.06) * (0.86 + 0.14 * speed_ratio)
		var particle := _particles[_cursor]
		particle["alive"] = true
		particle["origin"] = origin
		particle["forward"] = fwd
		particle["right"] = rgt
		particle["side"] = side_sign
		particle["emitter_center"] = stern
		particle["speed"] = speed
		particle["lateral_drift"] = lateral_drift
		particle["back_drift"] = back_drift
		particle["age"] = 0.0
		particle["life"] = life
		particle["length"] = length
		particle["width"] = width
		particle["growth_width"] = 0.66
		particle["growth_length"] = 1.18
		particle["seed"] = absf(_noise(53 + _cursor))
		particle["opacity"] = opacity
		particle["kind"] = 0.0
		if _emission_count % 3 == 0:
			_emit_wake_grain(origin, side_sign, speed, speed_ratio, fwd, rgt)
		_cursor = (_cursor + 1) % FOAM_CAPACITY


func _emit_stern_froth(speed: float, speed_ratio: float) -> void:
	var strength := smoothstep(0.04, 0.42, speed_ratio)
	if strength <= 0.01:
		return
	var forward := -boat.global_transform.basis.z.normalized()
	var right := boat.global_transform.basis.x.normalized()
	var fwd := Vector2(forward.x, forward.z).normalized()
	var rgt := Vector2(right.x, right.z).normalized()
	var boat_xz := Vector2(boat.global_position.x, boat.global_position.z)
	var stern := boat_xz + rgt * _boat_center().x - fwd * _boat_metric("hull_stern_distance", 1.42)
	var index := _cursor
	# Keep the froth centred on the transom, just on its downstream face. It is
	# thin and ragged from the first frame, spreads while decelerating in the
	# water, and is short-lived so it breaks up into the two quarter ribbons.
	var origin := stern - fwd * (0.026 + absf(_noise(37 + index)) * 0.012)
	var life := 0.28 + speed_ratio * 0.17 + absf(_noise(67 + index)) * 0.08
	var length := (0.215 + speed_ratio * 0.055) * (0.94 + absf(_noise(11 + index)) * 0.12)
	var width := (0.39 + speed_ratio * 0.09) * (0.95 + absf(_noise(17 + index)) * 0.10)
	var particle := _particles[index]
	particle["alive"] = true
	particle["origin"] = origin
	particle["forward"] = fwd
	particle["right"] = rgt
	particle["side"] = 0.0
	particle["emitter_center"] = stern
	particle["speed"] = speed
	particle["lateral_drift"] = 0.0
	particle["back_drift"] = 0.022 + 0.020 * speed_ratio
	particle["age"] = 0.0
	particle["life"] = life
	particle["length"] = length
	particle["width"] = width
	particle["growth_width"] = 0.86
	particle["growth_length"] = 0.78
	particle["seed"] = absf(_noise(83 + index) * 0.5 + 0.5)
	particle["opacity"] = strength * (0.86 + absf(_noise(71 + index)) * 0.10)
	particle["kind"] = 1.0
	if _emission_count % 4 == 0:
		_emit_wake_grain(stern, 0.0, speed, speed_ratio, fwd, rgt)
	_cursor = (_cursor + 1) % FOAM_CAPACITY


func _emit_wake_grain(origin: Vector2, side: float, speed: float, speed_ratio: float, fwd: Vector2, rgt: Vector2) -> void:
	if contact_fx == null or ocean == null:
		return
	var world_origin := Vector3(origin.x, 0.0, origin.y)
	var world_forward := Vector3(fwd.x, 0.0, fwd.y)
	var world_right := Vector3(rgt.x, 0.0, rgt.y)
	contact_fx.call("emit_wake_grain", world_origin, world_forward, world_right, side, speed, speed_ratio)


func _update_particles(delta: float) -> void:
	for index in range(FOAM_CAPACITY):
		var particle := _particles[index]
		if not bool(particle["alive"]):
			continue
		var age := float(particle["age"]) + delta
		var life := float(particle["life"])
		particle["age"] = age
		if age >= life:
			particle["alive"] = false
			_park(index)
			continue
		var t := age / life
		# The ribbon center follows its own spreading velocity while the boat's
		# contribution trails behind as an envelope. The analytic derivative of
		# this locus is the quad's tangent, so consecutive pieces stay collinear
		# with the curve even while the spray grows wider.
		var drift_time := age * (1.0 - t * 0.08)
		var drift: Vector2 = (particle["right"] as Vector2) * float(particle["side"]) * float(particle["lateral_drift"])
		drift -= (particle["forward"] as Vector2) * float(particle["back_drift"])
		var point: Vector2 = (particle["origin"] as Vector2) + drift * drift_time
		var lateral_now := float(particle["lateral_drift"]) * (1.0 - 0.16 * t)
		var tangent: Vector2 = (particle["right"] as Vector2) * float(particle["side"]) * lateral_now
		tangent -= (particle["forward"] as Vector2) * (float(particle["speed"]) + float(particle["back_drift"]))
		tangent = tangent.normalized()
		var width := float(particle["width"]) * (1.0 + t * float(particle["growth_width"]))
		var length := float(particle["length"]) * (1.0 + t * float(particle["growth_length"]))
		var kind := float(particle["kind"])
		var fade_in := clampf(age / (0.034 if kind > 0.5 else 0.055), 0.0, 1.0)
		var fade_power := 1.16 if kind > 0.5 else 0.78
		var opacity := float(particle["opacity"]) * pow(1.0 - t, fade_power) * fade_in
		_place_foam(index, point, tangent, length, width, float(particle["seed"]), t, opacity, kind)


func _place_foam(
	index: int, point: Vector2, tangent: Vector2, length: float, width: float,
	seed: float, age: float, opacity: float, kind: float
) -> void:
	var surface_height: float = ocean.call("sample_height", Vector3(point.x, 0.0, point.y))
	var base_level: float = ocean.get("water_level")
	var height := surface_height - base_level + 0.029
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


func _noise(sample: int) -> float:
	var value := sin(float(sample) * 12.9898 + 4.31) * 43758.5453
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
