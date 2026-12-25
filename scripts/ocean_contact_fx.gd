extends Node3D

## Contact effects shared by every ocean scene.
##
## 1. Static colliders crossing the waterline are sampled once after physics
##    is ready. Marching squares turns that occupancy grid into a real
##    water-side contour: foam lace rides the same wave function as buoyancy.
## 2. Lapping crests, the moving bow and collision impacts launch a small
##    fixed pool of ballistic droplets. Their landing test uses sample_height.
## No texture animation is used for either effect.
const FOAM_SHADER := preload("res://shaders/ocean_shore_foam.gdshader")
const SPRAY_SHADER := preload("res://shaders/ocean_spray.gdshader")
const FOAM_CAPACITY := 448
const SPRAY_CAPACITY := 224
const SCAN_STEP := 0.34
const SHORE_SLICES := 4
const SHORE_SCAN_BUDGET_USEC := 1800
const UP := Vector3.UP

var ocean: MeshInstance3D
var layers := 2
var scan_static_bodies := true
var _foam_instance: MultiMeshInstance3D
var _foam_mesh: MultiMesh
var _spray_instance: MultiMeshInstance3D
var _spray_mesh: MultiMesh
var _foam_material: ShaderMaterial
var _spray_material: ShaderMaterial
var _sites: Array[Dictionary] = []
var _spray: Array[Dictionary] = []
var _vessel: Node3D
var _vessel_contour := PackedVector2Array()
var _vessel_site_start := -1
var _vessel_site_count := 0
var _rng := RandomNumberGenerator.new()
var _elapsed := 0.0
var _shore_age := 0.0
var _shore_scanned := false
var _scan_started := false
var _bow_accumulators := [0.0, 0.0]
var _idle_accumulator := 0.0
var _shore_slice := 0
var _shore_dt := 0.0
var _shore_sweep_dt := 0.0
var _scan_active := false
var _scan_allowed: Dictionary = {}
var _scan_solid := PackedByteArray()
var _scan_cols := 0
var _scan_rows := 0
var _scan_row := 0
var _scan_start_x := 0.0
var _scan_start_z := 0.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_rng.seed = 917304
	_build_foam_instance()
	_build_spray_instance()
	call_deferred("_begin_shore_scan")


func track_boat(body: Node3D) -> void:
	_vessel = body
	_prepare_vessel_contour()


## Intersect the boat's actual ConvexPolygonShape3D with the mean tide plane.
## The resulting local-space section follows the steering body every frame;
## the shared surf pass then adds the same waves, lapping and spray as the
## ruins. No ellipse, bounding box or extra physics collider is involved.
func _prepare_vessel_contour() -> void:
	if _vessel == null or ocean == null or _vessel_site_count > 0:
		return
	var collision := _vessel.get_node_or_null("BoatHullConvexCollision") as CollisionShape3D
	if collision == null or collision.shape == null:
		return
	var debug_mesh := collision.shape.get_debug_mesh()
	if debug_mesh == null:
		return
	var level := float(ocean.get("water_level"))
	var collision_inverse := collision.global_transform.affine_inverse()
	var local_water := collision_inverse * Vector3(collision.global_position.x, level, collision.global_position.z)
	var to_vessel := _vessel.global_transform.affine_inverse() * collision.global_transform
	var crossings: Array[Vector2] = []
	for surface in range(debug_mesh.get_surface_count()):
		if debug_mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := debug_mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var count := indices.size() if not indices.is_empty() else vertices.size()
		for index in range(0, count - 2, 3):
			var triangle: Array[Vector3] = []
			for corner in range(3):
				var vertex_index := indices[index + corner] if not indices.is_empty() else index + corner
				triangle.append(vertices[vertex_index])
			var hits: Array[Vector3] = []
			for edge in range(3):
				var a := triangle[edge]
				var b := triangle[(edge + 1) % 3]
				var da := a.y - local_water.y
				var db := b.y - local_water.y
				if absf(da) <= 0.00001 and absf(db) <= 0.00001:
					continue
				if not ((da < 0.0 and db >= 0.0) or (db < 0.0 and da >= 0.0)):
					continue
				var hit := a.lerp(b, da / (da - db))
				var duplicate := false
				for existing in hits:
					if existing.distance_squared_to(hit) < 0.000001:
						duplicate = true
						break
				if not duplicate:
					hits.append(hit)
			if hits.size() != 2:
				continue
			for hit in hits:
				var point_3d := to_vessel * hit
				var point := Vector2(point_3d.x, point_3d.z)
				var duplicate := false
				for existing in crossings:
					if existing.distance_squared_to(point) < 0.000025:
						duplicate = true
						break
				if not duplicate:
					crossings.append(point)
	if crossings.size() < 3:
		return
	var center := Vector2.ZERO
	for point in crossings:
		center += point
	center /= float(crossings.size())
	# A convex collider's plane section is convex, so angular ordering gives
	# its exact perimeter without a general polygon triangulator.
	crossings.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return atan2(a.y - center.y, a.x - center.x) < atan2(b.y - center.y, b.x - center.x)
	)
	_vessel_contour = PackedVector2Array(crossings)
	var twice_area := 0.0
	for index in range(_vessel_contour.size()):
		var point := _vessel_contour[index]
		var next := _vessel_contour[(index + 1) % _vessel_contour.size()]
		twice_area += point.x * next.y - next.x * point.y
	if absf(twice_area) < 0.001:
		_vessel_contour.clear()
		return
	var winding := 1.0 if twice_area > 0.0 else -1.0
	var segments: Array[Vector2] = []
	for index in range(_vessel_contour.size()):
		var start := _vessel_contour[index]
		var finish := _vessel_contour[(index + 1) % _vessel_contour.size()]
		var delta := finish - start
		if delta.length_squared() < 0.000001:
			continue
		segments.append(start)
		segments.append(finish)
		segments.append(Vector2(delta.y, -delta.x).normalized() * winding)
	_vessel_site_start = _sites.size()
	_sample_shore_segments(segments, 0.88)
	_vessel_site_count = _sites.size() - _vessel_site_start
	for index in range(_vessel_site_start, _sites.size()):
		var site := _sites[index]
		site["vessel"] = true
		site["local_base"] = site["base"]
		site["local_tangent"] = site["tangent"]
		site["local_normal"] = site["normal"]
		site["width_scale"] = 0.72
	_foam_mesh.visible_instance_count = _sites.size()
	_sync_vessel_contour()


func _sync_vessel_contour() -> void:
	if _vessel == null or not is_instance_valid(_vessel) or _vessel_site_start < 0:
		return
	var transform := _vessel.global_transform
	for index in range(_vessel_site_start, _vessel_site_start + _vessel_site_count):
		var site := _sites[index]
		var local_base: Vector2 = site["local_base"]
		var world := transform * Vector3(local_base.x, 0.0, local_base.y)
		site["base"] = Vector2(world.x, world.z)
		var local_tangent: Vector2 = site["local_tangent"]
		var tangent := transform.basis * Vector3(local_tangent.x, 0.0, local_tangent.y)
		site["tangent"] = Vector2(tangent.x, tangent.z).normalized()
		var local_normal: Vector2 = site["local_normal"]
		var normal := transform.basis * Vector3(local_normal.x, 0.0, local_normal.y)
		site["normal"] = Vector2(normal.x, normal.z).normalized()


## Authored contours use the same lapping lace, wave height and spray pool as
## scanned colliders.  Points are world x/z positions on the water side of an
## object; the signed area makes either polygon winding point out to open sea.
func add_shore_contour(points: PackedVector2Array, energy_scale := 1.0) -> void:
	if points.size() < 3 or _foam_mesh == null or Engine.is_editor_hint():
		return
	var twice_area := 0.0
	for index in range(points.size()):
		var point := points[index]
		var next := points[(index + 1) % points.size()]
		twice_area += point.x * next.y - next.x * point.y
	if absf(twice_area) < 0.001:
		return
	var winding := 1.0 if twice_area > 0.0 else -1.0
	var segments: Array[Vector2] = []
	for index in range(points.size()):
		var start := points[index]
		var finish := points[(index + 1) % points.size()]
		var delta := finish - start
		if delta.length_squared() < 0.000001:
			continue
		var outward := Vector2(delta.y, -delta.x).normalized() * winding
		segments.append(start)
		segments.append(finish)
		segments.append(outward)
	_sample_shore_segments(segments, energy_scale)
	_foam_mesh.visible_instance_count = _sites.size()


func set_crest_light(edge: Color, body: Color, light: Color, gain: float) -> void:
	if _foam_material:
		_foam_material.set_shader_parameter("foam_edge_color", edge)
		_foam_material.set_shader_parameter("foam_body_color", body)
		_foam_material.set_shader_parameter("foam_light_color", light)
		_foam_material.set_shader_parameter("foam_light_gain", gain)
		_foam_material.set_shader_parameter("crest_ramp", 1.0)
	if _spray_material:
		_spray_material.set_shader_parameter("spray_rim_color", edge)
		_spray_material.set_shader_parameter("spray_rim_warm_color", body)
		_spray_material.set_shader_parameter("spray_light_color", light)
		_spray_material.set_shader_parameter("spray_light_gain", gain)


func _build_foam_instance() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_foam_material = ShaderMaterial.new()
	_foam_material.shader = FOAM_SHADER
	_foam_material.render_priority = 11
	_foam_instance = MultiMeshInstance3D.new()
	_foam_instance.name = "ContactFoamLace"
	_foam_instance.layers = layers
	_foam_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_foam_instance.material_override = _foam_material
	_foam_instance.custom_aabb = AABB(Vector3(-34.0, -2.0, -34.0), Vector3(68.0, 5.0, 68.0))
	_foam_mesh = MultiMesh.new()
	_foam_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_foam_mesh.use_colors = true
	_foam_mesh.use_custom_data = true
	_foam_mesh.mesh = quad
	_foam_mesh.instance_count = FOAM_CAPACITY
	_foam_mesh.visible_instance_count = 0
	_foam_instance.multimesh = _foam_mesh
	add_child(_foam_instance)


func _build_spray_instance() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_spray_material = ShaderMaterial.new()
	_spray_material.shader = SPRAY_SHADER
	_spray_material.render_priority = 12
	_spray_instance = MultiMeshInstance3D.new()
	_spray_instance.name = "BallisticSeaSpray"
	_spray_instance.layers = layers
	_spray_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spray_instance.material_override = _spray_material
	_spray_instance.custom_aabb = AABB(Vector3(-34.0, -2.0, -34.0), Vector3(68.0, 8.0, 68.0))
	_spray_mesh = MultiMesh.new()
	_spray_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_spray_mesh.use_colors = true
	_spray_mesh.use_custom_data = true
	_spray_mesh.mesh = quad
	_spray_mesh.instance_count = SPRAY_CAPACITY
	_spray_mesh.visible_instance_count = SPRAY_CAPACITY
	for index in range(SPRAY_CAPACITY):
		_spray_mesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, Vector3(0.0, -180.0, 0.0)))
		_spray_mesh.set_instance_custom_data(index, Color(0.0, 0.0, 0.0, 0.0))
		_spray.append({
			"alive": false, "age": 0.0, "life": 1.0, "position": Vector3.ZERO,
			"velocity": Vector3.ZERO, "size": 0.08, "opacity": 1.0, "seed": 0.0,
			"kind": 0.0, "gravity": 5.2, "drag": 0.6
		})
	_spray_instance.multimesh = _spray_mesh
	add_child(_spray_instance)


func _begin_shore_scan() -> void:
	if _scan_started or ocean == null or not is_inside_tree():
		return
	_scan_started = true
	# Models, collision shapes and the boat's first physics state are all
	# present by the second rendered frame. The scan itself is one-time work.
	await get_tree().physics_frame
	await get_tree().process_frame
	if not is_inside_tree() or ocean == null:
		return
	_prepare_shore_scan()


func _prepare_shore_scan() -> void:
	if not scan_static_bodies:
		# Exact art-mesh contours replace the invisible boat blocker's outline.
		_shore_scanned = true
		return
	var level := float(ocean.get("water_level"))
	var allowed: Dictionary = {}
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	for node in get_tree().root.find_children("*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		if body == null or not body.is_visible_in_tree():
			continue
		var body_used := false
		for child in body.find_children("*", "CollisionShape3D", true, false):
			var shape_node := child as CollisionShape3D
			if shape_node.disabled or shape_node.shape == null:
				continue
			var debug_mesh := shape_node.shape.get_debug_mesh()
			if debug_mesh == null:
				continue
			var bounds: AABB = shape_node.global_transform * debug_mesh.get_aabb()
			if bounds.size.x > 30.0 or bounds.size.z > 30.0:
				continue
			if bounds.position.y > level + 0.22 or bounds.end.y < level - 0.10:
				continue
			body_used = true
			min_x = minf(min_x, bounds.position.x)
			max_x = maxf(max_x, bounds.end.x)
			min_z = minf(min_z, bounds.position.z)
			max_z = maxf(max_z, bounds.end.z)
		if body_used:
			allowed[body] = true
	if allowed.is_empty() or not is_finite(min_x):
		_shore_scanned = true
		return
	var start_x := (floorf(min_x / SCAN_STEP) - 2.0) * SCAN_STEP
	var end_x := (ceilf(max_x / SCAN_STEP) + 2.0) * SCAN_STEP
	var start_z := (floorf(min_z / SCAN_STEP) - 2.0) * SCAN_STEP
	var end_z := (ceilf(max_z / SCAN_STEP) + 2.0) * SCAN_STEP
	var cols := roundi((end_x - start_x) / SCAN_STEP) + 1
	var rows := roundi((end_z - start_z) / SCAN_STEP) + 1
	if cols < 3 or rows < 3 or cols * rows > 24000:
		_shore_scanned = true
		return
	_scan_cols = cols
	_scan_rows = rows
	_scan_row = 0
	_scan_start_x = start_x
	_scan_start_z = start_z
	_scan_allowed = allowed
	_scan_solid = PackedByteArray()
	_scan_solid.resize(cols * rows)
	_scan_active = true


## Rays are budgeted over rendered frames. A 180 ms synchronous scan is a
## visible startup freeze even when steady-state rendering is fast.
func _scan_shore_rows(budget_usec: int) -> void:
	if not _scan_active or _scan_cols < 3 or _scan_rows < 3:
		return
	var level := float(ocean.get("water_level"))
	var space := get_world_3d().direct_space_state
	var deadline := Time.get_ticks_usec() + budget_usec
	var query := PhysicsRayQueryParameters3D.create(
		Vector3.ZERO, Vector3.DOWN, 1
	)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	while _scan_row < _scan_rows and Time.get_ticks_usec() < deadline:
		var iz := _scan_row
		var z := _scan_start_z + float(iz) * SCAN_STEP
		for ix in range(_scan_cols):
			var x := _scan_start_x + float(ix) * SCAN_STEP
			query.from = Vector3(x, level + 0.32, z)
			query.to = Vector3(x, level - 0.04, z)
			var excluded: Array[RID] = []
			for attempt in range(3):
				query.exclude = excluded
				var hit := space.intersect_ray(query)
				if hit.is_empty():
					break
				var collider: Object = hit["collider"]
				if _scan_allowed.has(collider):
					_scan_solid[iz * _scan_cols + ix] = 1
					break
				if collider is CollisionObject3D:
					excluded.append((collider as CollisionObject3D).get_rid())
				else:
					break
		_scan_row += 1
	if _scan_row >= _scan_rows:
		_scan_active = false
		_finish_shore_scan()


func _finish_shore_scan() -> void:
	var cols := _scan_cols
	var rows := _scan_rows
	var start_x := _scan_start_x
	var start_z := _scan_start_z
	var solid := _scan_solid
	var segments: Array[Vector2] = []
	for iz in range(rows - 1):
		for ix in range(cols - 1):
			var i0 := iz * cols + ix
			var v0 := solid[i0] == 1
			var v1 := solid[i0 + 1] == 1
			var v2 := solid[i0 + cols + 1] == 1
			var v3 := solid[i0 + cols] == 1
			if v0 == v1 and v1 == v2 and v2 == v3:
				continue
			var p0 := Vector2(start_x + float(ix) * SCAN_STEP, start_z + float(iz) * SCAN_STEP)
			var p1 := p0 + Vector2(SCAN_STEP, 0.0)
			var p2 := p0 + Vector2(SCAN_STEP, SCAN_STEP)
			var p3 := p0 + Vector2(0.0, SCAN_STEP)
			var crossings: Array[Vector2] = []
			if v0 != v1:
				crossings.append((p0 + p1) * 0.5)
			if v1 != v2:
				crossings.append((p1 + p2) * 0.5)
			if v2 != v3:
				crossings.append((p2 + p3) * 0.5)
			if v3 != v0:
				crossings.append((p3 + p0) * 0.5)
			if crossings.size() == 2:
				var midpoint := (crossings[0] + crossings[1]) * 0.5
				var delta := crossings[1] - crossings[0]
				var direction := delta.normalized()
				var normal := Vector2(direction.y, -direction.x)
				if _grid_is_solid(solid, cols, rows, start_x, start_z, midpoint + normal * SCAN_STEP * 0.24):
					normal = -normal
				segments.append(crossings[0])
				segments.append(crossings[1])
				segments.append(normal)
			elif crossings.size() == 4:
				for pair in [[0, 1], [2, 3]]:
					var a: Vector2 = crossings[pair[0]]
					var b: Vector2 = crossings[pair[1]]
					var midpoint2 := (a + b) * 0.5
					var delta2 := b - a
					var direction2 := delta2.normalized()
					var normal2 := Vector2(direction2.y, -direction2.x)
					if _grid_is_solid(solid, cols, rows, start_x, start_z, midpoint2 + normal2 * SCAN_STEP * 0.24):
						normal2 = -normal2
					segments.append(a)
					segments.append(b)
					segments.append(normal2)
	_sample_shore_segments(segments)
	_shore_scanned = true
	if not _sites.is_empty():
		_foam_mesh.visible_instance_count = _sites.size()


func _grid_is_solid(solid: PackedByteArray, cols: int, rows: int, start_x: float, start_z: float, point: Vector2) -> bool:
	var ix := clampi(roundi((point.x - start_x) / SCAN_STEP), 0, cols - 1)
	var iz := clampi(roundi((point.y - start_z) / SCAN_STEP), 0, rows - 1)
	return solid[iz * cols + ix] == 1


func _sample_shore_segments(segments: Array[Vector2], energy_scale := 1.0) -> void:
	var spacing := 0.21
	for iteration in range(8):
		var estimated := 0
		for index in range(0, segments.size(), 3):
			var length := segments[index].distance_to(segments[index + 1])
			estimated += maxi(1, ceili(length / spacing))
		if _sites.size() + estimated <= FOAM_CAPACITY - 4:
			break
		spacing *= 1.13
	for index in range(0, segments.size(), 3):
		var a := segments[index]
		var b := segments[index + 1]
		var normal := segments[index + 2]
		var delta := b - a
		var span := delta.length()
		if span < 0.001:
			continue
		var tangent := delta / span
		var pieces := maxi(1, ceili(span / spacing))
		for piece in range(pieces):
			if _sites.size() >= FOAM_CAPACITY:
				return
			var point := a.lerp(b, (float(piece) + 0.5) / float(pieces))
			var seed := _rng.randf()
			var energy := 0.84 + 0.24 * (0.5 + 0.5 * sin(point.x * 0.41 - point.y * 0.31))
			energy += _rng.randf_range(-0.05, 0.07)
			energy *= energy_scale
			_sites.append({
				"base": point, "tangent": tangent, "normal": normal,
				"phase": point.x * 0.88 + point.y * 0.68 + _rng.randf_range(-0.22, 0.22),
				"energy": energy, "seed": seed, "length": maxf(0.21, span / float(pieces) * 1.52),
				"accum": _rng.randf(), "surge": 0.0, "crest": 0.0
			})


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or ocean == null or not is_inside_tree():
		return
	var dt := minf(delta, 0.05)
	_elapsed += dt
	if _scan_active:
		_scan_shore_rows(SHORE_SCAN_BUDGET_USEC)
	_sync_vessel_contour()
	_update_shore(dt)
	_update_vessel_emission(dt)
	_update_spray(dt)


func _update_shore(dt: float) -> void:
	if _sites.is_empty():
		return
	# Each wave-washed contour advances at 24..30 Hz even on a 95..120 Hz
	# display. Only one slice touches the multimesh per frame, avoiding a
	# multi-millisecond CPU spike from hundreds of transforms at once.
	_shore_dt += dt
	_shore_age += dt
	if _shore_slice == 0:
		_shore_sweep_dt = _shore_dt
		_shore_dt = 0.0
	var per_slice := ceili(float(_sites.size()) / float(SHORE_SLICES))
	var slice_start := _shore_slice * per_slice
	var slice_end := mini(slice_start + per_slice, _sites.size())
	_shore_slice = (_shore_slice + 1) % SHORE_SLICES
	var step_dt := _shore_sweep_dt
	var level := float(ocean.get("water_level"))
	var fade_in := smoothstep(0.0, 0.65, _shore_age)
	var vessel_speed_ratio := 0.0
	if _vessel != null and is_instance_valid(_vessel):
		vessel_speed_ratio = clampf(absf(float(_vessel.get("speed"))) / 3.2, 0.0, 1.0)
	for index in range(_sites.size()):
		var site: Dictionary = _sites[index]
		var vessel_site := bool(site.get("vessel", false))
		if not vessel_site and (index < slice_start or index >= slice_end):
			continue
		var base: Vector2 = site["base"]
		var normal: Vector2 = site["normal"]
		var energy := float(site["energy"])
		if vessel_site:
			energy *= 0.88 + vessel_speed_ratio * 0.38
		var lap := 0.5 + 0.5 * sin(_elapsed * (2.15 + energy * 0.65) + float(site["phase"]))
		# One wave sample drives both the crest response and the rendered height.
		var predicted_position := base + normal * (0.045 + 0.072 * clampf(0.16 + 0.56 * lap + 0.20, 0.0, 1.0))
		var wave_y := float(ocean.call("sample_height", Vector3(predicted_position.x, level, predicted_position.y))) - level
		var crest := clampf((wave_y + 0.075) / 0.245, 0.0, 1.0)
		var surge := clampf(0.16 + 0.56 * lap + 0.44 * crest, 0.0, 1.0)
		site["surge"] = surge
		site["crest"] = crest
		var position_2d := base + normal * (0.045 + 0.072 * surge)
		var tangent_3d := Vector3((site["tangent"] as Vector2).x, 0.0, (site["tangent"] as Vector2).y)
		var normal_3d := Vector3(normal.x, 0.0, normal.y)
		var length := float(site["length"]) * (0.93 + 0.10 * energy + 0.10 * surge)
		var width := (0.19 + 0.065 * surge) * sqrt(energy) * float(site.get("width_scale", 1.0))
		var basis := Basis(tangent_3d * length, normal_3d * width, Vector3.UP)
		_foam_mesh.set_instance_transform(index, Transform3D(basis, Vector3(position_2d.x, wave_y + 0.022, position_2d.y)))
		_foam_mesh.set_instance_custom_data(index, Color(surge, float(site["seed"]), crest, fade_in))
		var site_dt := dt if vessel_site else step_dt
		var accumulator := float(site["accum"]) + site_dt * energy * (0.028 + 1.24 * crest * surge * surge)
		var emit_budget := 0
		while accumulator >= 1.0 and emit_budget < 3:
			accumulator -= 1.0
			emit_budget += 1
			_emit_shore_spray(site, surge, crest, level)
		site["accum"] = accumulator


func _emit_shore_spray(site: Dictionary, surge: float, crest: float, level: float) -> void:
	var base: Vector2 = site["base"]
	var normal: Vector2 = site["normal"]
	var tangent: Vector2 = site["tangent"]
	var point := base + normal * (0.055 + 0.09 * surge)
	var surface := float(ocean.call("sample_height", Vector3(point.x, level, point.y)))
	var origin := Vector3(point.x, surface + 0.025, point.y)
	var outward := Vector3(normal.x, 0.0, normal.y)
	var along := Vector3(tangent.x, 0.0, tangent.y)
	var outward_speed := _rng.randf_range(0.20, 0.52) + surge * 0.16
	var upward_speed := _rng.randf_range(0.88, 1.42) * (0.74 + 0.32 * crest + 0.24 * surge)
	var velocity := outward * outward_speed + along * _rng.randf_range(-0.27, 0.27) + UP * upward_speed
	_spawn_spray(
		origin, velocity, _rng.randf_range(0.072, 0.125), _rng.randf_range(0.42, 0.78),
		_rng.randf_range(0.62, 0.84), 0.0, 5.4, 0.55
	)


func _update_vessel_emission(dt: float) -> void:
	if _vessel == null or not is_instance_valid(_vessel):
		return
	var speed_value: Variant = _vessel.get("speed")
	var speed: float = absf(float(speed_value)) if speed_value != null else 0.0
	var speed_ratio := clampf(speed / 3.2, 0.0, 1.0)
	var level := float(ocean.get("water_level"))
	var vessel_basis := _vessel.global_transform.basis
	var forward := -vessel_basis.z.normalized()
	var right := vessel_basis.x.normalized()
	var center_x := 0.0
	var center_z := 0.0
	var beam := 0.566
	var bow_distance := 1.421
	var center_value: Variant = _vessel.get("hull_center_local")
	if center_value is Vector2:
		center_x = (center_value as Vector2).x
		center_z = (center_value as Vector2).y
	var beam_value: Variant = _vessel.get("hull_half_beam")
	if beam_value is float:
		beam = beam_value
	var bow_value: Variant = _vessel.get("hull_bow_distance")
	if bow_value is float:
		bow_distance = bow_value
	var center_world := _vessel.global_position + right * center_x - forward * center_z
	if speed > 0.08 and speed_ratio > 0.04:
		var rate := 4.0 + speed_ratio * 22.0
		var bow_origin := center_world + forward * (bow_distance * 0.88)
		for side_index in range(2):
			var side := -1.0 if side_index == 0 else 1.0
			var accumulator := float(_bow_accumulators[side_index]) + dt * rate
			var budget := 0
			while accumulator >= 1.0 and budget < 4:
				accumulator -= 1.0
				budget += 1
				var lateral := beam * _rng.randf_range(0.42, 0.72)
				var origin := bow_origin + right * side * lateral + forward * _rng.randf_range(-0.18, 0.12)
				origin.y = float(ocean.call("sample_height", origin)) + 0.028
				var velocity := forward * (speed * 0.16 + _rng.randf_range(0.12, 0.42))
				velocity += right * side * (_rng.randf_range(0.36, 0.64) + speed_ratio * 0.50)
				velocity += UP * (_rng.randf_range(0.95, 1.45) + speed_ratio * 0.55)
				_spawn_spray(
					origin, velocity, _rng.randf_range(0.072, 0.126), _rng.randf_range(0.36, 0.72),
					_rng.randf_range(0.68, 0.94), 1.0, 5.3, 0.60
				)
			_bow_accumulators[side_index] = accumulator
	else:
		for side_index in range(2):
			_bow_accumulators[side_index] = maxf(0.0, float(_bow_accumulators[side_index]) - dt * 0.8)
		var base_height := float(ocean.call("sample_base_displacement", Vector2(center_world.x, center_world.z)))
		var crest := clampf((base_height + 0.07) / 0.24, 0.0, 1.0)
		_idle_accumulator += dt * (0.26 + crest * 1.15)
		if _idle_accumulator >= 1.0:
			_idle_accumulator -= 1.0
			var side := -1.0 if _rng.randf() < 0.5 else 1.0
			var origin := center_world + right * side * beam * _rng.randf_range(0.84, 1.04)
			origin += forward * _rng.randf_range(-bow_distance * 0.55, bow_distance * 0.45)
			origin.y = float(ocean.call("sample_height", origin)) + 0.02
			var velocity := right * side * _rng.randf_range(0.14, 0.32)
			velocity += UP * _rng.randf_range(0.78, 1.24) + forward * _rng.randf_range(-0.08, 0.16)
			_spawn_spray(
				origin, velocity, _rng.randf_range(0.066, 0.108), _rng.randf_range(0.38, 0.68),
				_rng.randf_range(0.58, 0.78), 0.0, 5.2, 0.70
			)


func emit_impact(world_point: Vector3, normal: Vector3, strength := 1.0) -> void:
	if ocean == null or not is_inside_tree():
		return
	var outward := Vector3(normal.x, 0.0, normal.z)
	if outward.length_squared() < 0.001:
		outward = Vector3(0.0, 0.0, 1.0)
	outward = outward.normalized()
	var along := Vector3(-outward.z, 0.0, outward.x)
	var water_y := float(ocean.call("sample_height", world_point))
	var contact := Vector3(world_point.x, maxf(world_point.y, water_y), world_point.z)
	var count := clampi(roundi(10.0 * strength), 7, 20)
	for index in range(count):
		var origin := contact + outward * _rng.randf_range(0.04, 0.15) + UP * 0.035
		origin += along * _rng.randf_range(-0.14, 0.14)
		var velocity := outward * (_rng.randf_range(0.38, 0.86) + 0.15 * strength)
		velocity += along * _rng.randf_range(-0.78, 0.78)
		velocity += UP * (_rng.randf_range(1.05, 1.72) * sqrt(strength))
		_spawn_spray(
			origin, velocity, _rng.randf_range(0.082, 0.145), _rng.randf_range(0.44, 0.80),
			_rng.randf_range(0.76, 0.98), 2.0, 5.4, 0.55
		)


## Same ballistic spray shader as the bow, but launched from the transom or
## one of the two stern ribbons. Used sparingly so the wake keeps its clean
## double line while gaining a handful of visible white grains.
func emit_wake_grain(world_origin: Vector3, world_forward: Vector3, world_right: Vector3, side: float, speed: float, speed_ratio: float) -> void:
	if ocean == null or not is_inside_tree():
		return
	speed_ratio = clampf(speed_ratio, 0.0, 1.0)
	if speed_ratio <= 0.04:
		return
	var surface := float(ocean.call("sample_height", Vector3(world_origin.x, 0.0, world_origin.z)))
	var origin := Vector3(world_origin.x, maxf(world_origin.y, surface) + 0.028, world_origin.z)
	var velocity := -world_forward * (speed * 0.12 + _rng.randf_range(0.06, 0.22))
	velocity += world_right * side * (_rng.randf_range(0.20, 0.44) + speed_ratio * 0.32)
	velocity += UP * (_rng.randf_range(0.74, 1.16) + speed_ratio * 0.30)
	_spawn_spray(
		origin, velocity, _rng.randf_range(0.066, 0.114), _rng.randf_range(0.34, 0.68),
		_rng.randf_range(0.60, 0.90), 1.0, 5.4, 0.62
	)


func _spawn_spray(origin: Vector3, velocity: Vector3, size: float, life: float, opacity: float, kind: float, gravity: float, drag: float) -> void:
	for droplet in _spray:
		if bool(droplet["alive"]):
			continue
		droplet["alive"] = true
		droplet["age"] = 0.0
		droplet["life"] = life
		droplet["position"] = origin
		droplet["velocity"] = velocity
		droplet["size"] = size
		droplet["opacity"] = opacity
		droplet["seed"] = _rng.randf()
		droplet["kind"] = kind
		droplet["gravity"] = gravity
		droplet["drag"] = drag
		return


func _update_spray(dt: float) -> void:
	var camera := ocean.get_viewport().get_camera_3d()
	if camera == null:
		return
	var camera_basis := camera.global_transform.basis
	var world_to_ocean := ocean.global_transform.affine_inverse()
	var level := float(ocean.get("water_level"))
	for index in range(SPRAY_CAPACITY):
		var droplet: Dictionary = _spray[index]
		if not bool(droplet["alive"]):
			continue
		var age := float(droplet["age"]) + dt
		var life := float(droplet["life"])
		var velocity: Vector3 = droplet["velocity"]
		var position: Vector3 = droplet["position"]
		velocity.y -= float(droplet["gravity"]) * dt
		var damping := exp(-float(droplet["drag"]) * dt)
		velocity.x *= damping
		velocity.z *= damping
		position += velocity * dt
		droplet["velocity"] = velocity
		droplet["position"] = position
		droplet["age"] = age
		var landed := age > 0.06 and position.y < float(ocean.call("sample_height", Vector3(position.x, level, position.z)))
		if landed or age >= life:
			droplet["alive"] = false
			_spray_mesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, Vector3(0.0, -180.0, 0.0)))
			_spray_mesh.set_instance_custom_data(index, Color(0.0, 0.0, 0.0, 0.0))
			continue
		var age_ratio := clampf(age / life, 0.0, 1.0)
		var width := float(droplet["size"]) * (0.74 + 0.26 * (1.0 - age_ratio))
		var stretch := 1.10 + clampf(velocity.length() * 0.26, 0.0, 0.82)
		var world_basis := Basis(camera_basis.x * width, camera_basis.y * width * stretch, camera_basis.z * width)
		_spray_mesh.set_instance_transform(index, world_to_ocean * Transform3D(world_basis, position))
		var opacity := float(droplet["opacity"]) * clampf((1.0 - age_ratio) * 3.0, 0.0, 1.0)
		_spray_mesh.set_instance_custom_data(index, Color(age_ratio, float(droplet["seed"]), float(droplet["kind"]) * 0.5, opacity))


func get_contact_summary() -> Dictionary:
	var alive := 0
	for droplet in _spray:
		if bool(droplet["alive"]):
			alive += 1
	var lifted := 0
	var strongest_surge := 0.0
	for site in _sites:
		if float(site["crest"]) > 0.25:
			lifted += 1
		strongest_surge = maxf(strongest_surge, float(site["surge"]))
	return {
		"scanned": _shore_scanned, "shore_sites": _sites.size(), "crest_lifted_sites": lifted,
		"strongest_surge": strongest_surge, "spray_active": alive, "spray_capacity": SPRAY_CAPACITY,
		"foam_capacity": FOAM_CAPACITY, "vessel_sites": _vessel_site_count,
		"vessel_contour_points": _vessel_contour.size()
	}
