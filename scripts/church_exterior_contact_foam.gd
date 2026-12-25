class_name ChurchExteriorContactFoam
extends Node3D

## Extracts the exterior art meshes' real horizontal waterline intersections.
## The resulting world-space contours are fed to the shared ocean contact
## system, which supplies wave-height following, travelling lap foam and spray.
## No circular collar meshes or extra boat-blocking physics bodies are created.

const PLANE_EPSILON := 0.0001
const WELD_STEP := 0.02
const MIN_PERIMETER := 0.30
const MAX_OPEN_GAP := 0.28

var source_root: Node3D
var ocean: MeshInstance3D
var water_level := 1.72
var contours_by_mesh: Dictionary = {}
var total_contours := 0
var total_segments := 0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	rebuild_waterline_contacts()


func rebuild_waterline_contacts() -> void:
	contours_by_mesh.clear()
	total_contours = 0
	total_segments = 0
	if source_root == null or ocean == null:
		return
	var meshes := source_root.find_children("*", "MeshInstance3D", true, false)
	for node in meshes:
		var instance := node as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		var bounds: AABB = instance.global_transform * instance.mesh.get_aabb()
		if bounds.position.y > water_level + PLANE_EPSILON or bounds.end.y < water_level - PLANE_EPSILON:
			continue
		var result := _extract_waterline(instance)
		var contours: Array = result["contours"]
		total_segments += int(result["segments"])
		if contours.is_empty():
			continue
		contours_by_mesh[String(instance.name)] = contours
		var energy := _contact_energy(String(instance.name))
		for contour in contours:
			ocean.call("add_shore_contour", contour as PackedVector2Array, energy)
			total_contours += 1


func _contact_energy(mesh_name: String) -> float:
	if mesh_name == "Facade":
		return 0.88
	if mesh_name == "Statue":
		return 0.80
	if mesh_name.begins_with("Tree"):
		return 0.74
	if mesh_name.begins_with("Vine"):
		return 0.64
	return 0.70


func _extract_waterline(instance: MeshInstance3D) -> Dictionary:
	var faces := instance.mesh.get_faces()
	var transform := instance.global_transform
	var points: Array[Vector2] = []
	var point_ids: Dictionary = {}
	var edges: Array[Vector2i] = []
	var edge_ids: Dictionary = {}
	for index in range(0, faces.size() - 2, 3):
		var triangle := [
			transform * faces[index],
			transform * faces[index + 1],
			transform * faces[index + 2],
		]
		var hits: Array[Vector2] = []
		for edge in range(3):
			var a: Vector3 = triangle[edge]
			var b: Vector3 = triangle[(edge + 1) % 3]
			var da := a.y - water_level
			var db := b.y - water_level
			# Coplanar edges have no unique crossing; adjacent non-coplanar
			# triangles provide the same boundary without duplicate segments.
			if absf(da) <= PLANE_EPSILON and absf(db) <= PLANE_EPSILON:
				continue
			if not ((da < 0.0 and db >= 0.0) or (db < 0.0 and da >= 0.0)):
				continue
			var weight := da / (da - db)
			var hit := a.lerp(b, weight)
			var point := Vector2(hit.x, hit.z)
			var duplicate := false
			for existing in hits:
				if existing.distance_squared_to(point) < 0.000025:
					duplicate = true
					break
			if not duplicate:
				hits.append(point)
		if hits.size() != 2 or hits[0].distance_to(hits[1]) < 0.008:
			continue
		var a_id := _point_id(hits[0], points, point_ids)
		var b_id := _point_id(hits[1], points, point_ids)
		if a_id == b_id:
			continue
		var key := _edge_key(a_id, b_id)
		if edge_ids.has(key):
			continue
		edge_ids[key] = edges.size()
		edges.append(Vector2i(a_id, b_id))
	var contours := _trace_contours(points, edges, edge_ids)
	return {"contours": contours, "segments": edges.size()}


func _point_id(point: Vector2, points: Array[Vector2], point_ids: Dictionary) -> int:
	var key := Vector2i(roundi(point.x / WELD_STEP), roundi(point.y / WELD_STEP))
	if point_ids.has(key):
		return int(point_ids[key])
	var id := points.size()
	point_ids[key] = id
	points.append(point)
	return id


func _edge_key(a: int, b: int) -> String:
	return "%d:%d" % [mini(a, b), maxi(a, b)]


func _trace_contours(points: Array[Vector2], edges: Array[Vector2i], edge_ids: Dictionary) -> Array:
	var neighbors: Array = []
	neighbors.resize(points.size())
	for index in range(points.size()):
		neighbors[index] = []
	for edge in edges:
		neighbors[edge.x].append(edge.y)
		neighbors[edge.y].append(edge.x)
	var used: Dictionary = {}
	var contours: Array = []
	for edge in edges:
		var first_key := _edge_key(edge.x, edge.y)
		if used.has(first_key):
			continue
		used[first_key] = true
		var chain: Array[int] = [edge.x, edge.y]
		var previous := edge.x
		var current := edge.y
		var closed := false
		for _step in range(1024):
			var following := -1
			var following_key := ""
			for candidate in neighbors[current]:
				if candidate == previous:
					continue
				var candidate_key := _edge_key(current, candidate)
				if used.has(candidate_key):
					continue
				following = candidate
				following_key = candidate_key
				break
			if following < 0:
				break
			used[following_key] = true
			chain.append(following)
			previous = current
			current = following
			if current == edge.x:
				closed = true
				break
		if chain.size() < 4:
			continue
		if closed:
			chain.remove_at(chain.size() - 1)
		elif points[chain[0]].distance_to(points[chain[-1]]) > MAX_OPEN_GAP:
			# Do not invent a long closing segment across an open mesh boundary.
			continue
		var contour := PackedVector2Array()
		for id in chain:
			contour.append(points[id])
		contour = _thin_contour(contour)
		if _perimeter(contour) >= MIN_PERIMETER and absf(_twice_area(contour)) >= 0.008:
			contours.append(contour)
	return contours


func _thin_contour(points: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for index in range(points.size()):
		var point := points[index]
		var previous := points[(index - 1 + points.size()) % points.size()]
		var following := points[(index + 1) % points.size()]
		var incoming := (point - previous).normalized()
		var outgoing := (following - point).normalized()
		var turn := absf(incoming.cross(outgoing))
		if not result.is_empty() and point.distance_to(result[-1]) < 0.055 and turn < 0.24:
			continue
		result.append(point)
	if result.size() > 3 and result[0].distance_to(result[-1]) < 0.035:
		result.remove_at(result.size() - 1)
	return result


func _perimeter(points: PackedVector2Array) -> float:
	var length := 0.0
	for index in range(points.size()):
		length += points[index].distance_to(points[(index + 1) % points.size()])
	return length


func _twice_area(points: PackedVector2Array) -> float:
	var area := 0.0
	for index in range(points.size()):
		var next := (index + 1) % points.size()
		area += points[index].x * points[next].y - points[next].x * points[index].y
	return area
