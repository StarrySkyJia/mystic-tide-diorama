class_name YuleSnowField
extends MeshInstance3D

## Conforming interactive snow banks. Unlike a flat slab floating above the
## village, this skin follows the baked Yule_Ground sculpt height 1:1 and covers
## only the two powder banks (front courtyard bank + right-side bank). On roads,
## curbs, plazas and lamp planters its vertices tuck beneath the opaque ground,
## so there are no cutaway side walls, no black borders and no coplanar overlap.
## The rigid ground mesh's vertices underneath are lowered by BED_DROP so real
## 3D depressions never expose the rigid base. Every stamped cell recovers to
## exact zero RECOVERY_SECONDS after the pointer last touched it.

signal trail_stamped(world_position: Vector3)

const COLUMNS := 192
const ROWS := 180
const RECOVERY_DEFAULT := 0.5
const MAX_DEPTH := 0.056
const BRUSH_RADIUS := 0.068
const BASE_THICKNESS := 0.012
const BED_DROP := 0.075
const TUCK_DEPTH := 0.09

## Planar field bounds (world XZ) for the depth texture and vertex grid.
const FIELD_MIN_X := -0.94
const FIELD_MIN_Z := -0.28
const FIELD_WIDTH := 1.86
const FIELD_DEPTH := 1.74

## Representative front-snow height used by cursor ray projection and tests.
const SURFACE_Y := -0.175
const SNOW_BOTTOM_Y := -0.262
const SNOWPACK_THICKNESS := 0.087

## Baked world-XZ map metadata (must match tools/bake_yule_ground.gd).
const BAKE_RES := 512
const BAKE_MIN_X := -0.96856
const BAKE_SPAN_X := 1.93712
const BAKE_MIN_Z := -0.46
const BAKE_SPAN_Z := 1.96
const HEIGHT_PATH := "res://assets/yule_hearth/tex/yule_ground_height.bin"
const MASK_PATH := "res://assets/yule_hearth/tex/yule_ground_mask.bin"
const ALBEDO_PATH := "res://assets/yule_hearth/tex/yule_ground_base_albedo.png"

var RECOVERY_SECONDS := RECOVERY_DEFAULT

var _amplitude := PackedFloat32Array()
var _time_left := PackedFloat32Array()
var _depth := PackedFloat32Array()
var _bytes := PackedByteArray()
var _base_heights := PackedFloat32Array()
var _base_mask := PackedFloat32Array()
var _mask_bytes := PackedByteArray()
var _image: Image
var _texture: ImageTexture
var _material: ShaderMaterial
var _active := false
var _dirty_upload := false
var _last_mark := Vector2.ZERO
var _last_mark_valid := false
var _spacing_x := FIELD_WIDTH / float(COLUMNS - 1)
var _spacing_z := FIELD_DEPTH / float(ROWS - 1)

## Optional world-space X/Z footprints where carving is suppressed.
var blocked_rects: Array[Rect2] = []
## Optional world-space circular exclusions: Vector3(x, z, radius).
var blocked_circles: Array[Vector3] = []
var stamp_events_total := 0
var recovery_events_total := 0


func _ready() -> void:
	name = "Yule_InteractiveSnow"
	add_to_group("yule_interactive_snow")
	_spacing_x = FIELD_WIDTH / float(COLUMNS - 1)
	_spacing_z = FIELD_DEPTH / float(ROWS - 1)
	_load_baked_maps()
	_allocate_fields()
	_build_top_mesh()
	_upload_image()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(delta: float) -> void:
	tick(delta)


func _load_baked_maps() -> void:
	var hf := FileAccess.open(HEIGHT_PATH, FileAccess.READ)
	if hf != null:
		_base_heights = hf.get_buffer(BAKE_RES * BAKE_RES * 4).to_float32_array()
		hf.close()
	if _base_heights.size() != BAKE_RES * BAKE_RES:
		_base_heights.resize(BAKE_RES * BAKE_RES)
		_base_heights.fill(-0.18)
		push_error("YuleSnowField: baked ground height map missing — run tools/bake_yule_ground.gd")

	var mf := FileAccess.open(MASK_PATH, FileAccess.READ)
	if mf != null:
		_base_mask = mf.get_buffer(BAKE_RES * BAKE_RES * 4).to_float32_array()
		mf.close()
	if _base_mask.size() != BAKE_RES * BAKE_RES:
		_base_mask.resize(BAKE_RES * BAKE_RES)
		_base_mask.fill(0.0)
		push_error("YuleSnowField: baked ground mask missing — run tools/bake_yule_ground.gd")

	_mask_bytes.resize(BAKE_RES * BAKE_RES)
	for i in BAKE_RES * BAKE_RES:
		_mask_bytes[i] = int(round(clampf(_base_mask[i], 0.0, 1.0) * 255.0))


func _allocate_fields() -> void:
	var count := COLUMNS * ROWS
	_amplitude.resize(count)
	_time_left.resize(count)
	_depth.resize(count)
	_bytes.resize(count)
	_amplitude.fill(0.0)
	_time_left.fill(0.0)
	_depth.fill(0.0)
	_bytes.fill(0)


func _build_top_mesh() -> void:
	# Vertex grid spacing matches the R8 depth texel grid so every depression
	# and its soft lip are represented geometrically, not just shaded.
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	vertices.resize(COLUMNS * ROWS)
	normals.resize(COLUMNS * ROWS)
	uvs.resize(COLUMNS * ROWS)
	for iz in ROWS:
		var v := float(iz) / float(ROWS - 1)
		var z := FIELD_MIN_Z + v * FIELD_DEPTH
		for ix in COLUMNS:
			var u := float(ix) / float(COLUMNS - 1)
			var x := FIELD_MIN_X + u * FIELD_WIDTH
			var index := iz * COLUMNS + ix
			vertices[index] = Vector3(x, SURFACE_Y, z)
			normals[index] = Vector3.UP
			uvs[index] = Vector2(u, v)

	var indices := PackedInt32Array()
	for iz in ROWS - 1:
		for ix in COLUMNS - 1:
			var i00 := iz * COLUMNS + ix
			var i10 := i00 + 1
			var i01 := i00 + COLUMNS
			var i11 := i01 + 1
			# Skip quads wholly outside the two snow banks (roads stay pure mesh).
			var m_max := maxf(maxf(snow_mask_at(vertices[i00].x, vertices[i00].z), snow_mask_at(vertices[i10].x, vertices[i10].z)),
				maxf(snow_mask_at(vertices[i01].x, vertices[i01].z), snow_mask_at(vertices[i11].x, vertices[i11].z)))
			if m_max < 0.03:
				continue
			indices.append_array([i00, i10, i01, i10, i11, i01])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = surface

	_material = ShaderMaterial.new()
	_material.shader = load("res://shaders/yule_snow_field.gdshader")
	_material.set_shader_parameter("grid_size", Vector2(COLUMNS, ROWS))
	_material.set_shader_parameter("field_origin", Vector2(FIELD_MIN_X, FIELD_MIN_Z))
	_material.set_shader_parameter("field_extent", Vector2(FIELD_WIDTH, FIELD_DEPTH))
	_material.set_shader_parameter("bake_origin", Vector2(BAKE_MIN_X, BAKE_MIN_Z))
	_material.set_shader_parameter("bake_extent", Vector2(BAKE_SPAN_X, BAKE_SPAN_Z))
	_material.set_shader_parameter("bake_res", Vector2(BAKE_RES, BAKE_RES))
	_material.set_shader_parameter("max_depth", MAX_DEPTH)
	_material.set_shader_parameter("base_thickness", BASE_THICKNESS)
	_material.set_shader_parameter("tuck_depth", TUCK_DEPTH)

	var height_img := Image.create_from_data(BAKE_RES, BAKE_RES, false, Image.FORMAT_RF, _floats_to_bytes())
	_material.set_shader_parameter("base_height_tex", ImageTexture.create_from_image(height_img))
	var mask_img := Image.create_from_data(BAKE_RES, BAKE_RES, false, Image.FORMAT_R8, _mask_bytes)
	_material.set_shader_parameter("mask_tex", ImageTexture.create_from_image(mask_img))
	_material.set_shader_parameter("albedo_tex", load(ALBEDO_PATH) as Texture2D)

	material_override = _material
	_image = Image.create(COLUMNS, ROWS, false, Image.FORMAT_R8)
	_image.fill(Color(0.0, 0.0, 0.0, 1.0))
	_texture = ImageTexture.create_from_image(_image)
	_material.set_shader_parameter("depth_tex", _texture)
	custom_aabb = AABB(Vector3(FIELD_MIN_X, SNOW_BOTTOM_Y - 0.1, FIELD_MIN_Z), Vector3(FIELD_WIDTH, 0.55, FIELD_DEPTH))


func _floats_to_bytes() -> PackedByteArray:
	# Re-open raw file buffer directly so bytes are IEEE-754 little-endian floats
	# matching FORMAT_RF without a per-pixel loop.
	var hf := FileAccess.open(HEIGHT_PATH, FileAccess.READ)
	if hf == null:
		var fallback := PackedFloat32Array()
		fallback.resize(BAKE_RES * BAKE_RES)
		fallback.fill(-0.18)
		return fallback.to_byte_array()
	var raw := hf.get_buffer(BAKE_RES * BAKE_RES * 4)
	hf.close()
	return raw


# ------------------------------------------------------------------------------
# Baked ground height + snow mask sampling (matches shader bilinear exactly)
# ------------------------------------------------------------------------------

func ground_height_at(x: float, z: float) -> float:
	var fx := clampf((x - BAKE_MIN_X) / BAKE_SPAN_X * float(BAKE_RES) - 0.5, 0.0, float(BAKE_RES - 1))
	var fz := clampf((z - BAKE_MIN_Z) / BAKE_SPAN_Z * float(BAKE_RES) - 0.5, 0.0, float(BAKE_RES - 1))
	var ix := mini(int(floor(fx)), BAKE_RES - 2)
	var iz := mini(int(floor(fz)), BAKE_RES - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var a := _base_heights[iz * BAKE_RES + ix]
	var b := _base_heights[iz * BAKE_RES + ix + 1]
	var c := _base_heights[(iz + 1) * BAKE_RES + ix]
	var d := _base_heights[(iz + 1) * BAKE_RES + ix + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func snow_mask_at(x: float, z: float) -> float:
	if _base_mask.size() != BAKE_RES * BAKE_RES:
		return 0.0
	var fx := clampf((x - BAKE_MIN_X) / BAKE_SPAN_X * float(BAKE_RES) - 0.5, 0.0, float(BAKE_RES - 1))
	var fz := clampf((z - BAKE_MIN_Z) / BAKE_SPAN_Z * float(BAKE_RES) - 0.5, 0.0, float(BAKE_RES - 1))
	var ix := mini(int(floor(fx)), BAKE_RES - 2)
	var iz := mini(int(floor(fz)), BAKE_RES - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var a := _base_mask[iz * BAKE_RES + ix]
	var b := _base_mask[iz * BAKE_RES + ix + 1]
	var c := _base_mask[(iz + 1) * BAKE_RES + ix]
	var d := _base_mask[(iz + 1) * BAKE_RES + ix + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func contains_world_xz(x: float, z: float) -> bool:
	return x >= FIELD_MIN_X and x <= FIELD_MIN_X + FIELD_WIDTH and z >= FIELD_MIN_Z and z <= FIELD_MIN_Z + FIELD_DEPTH


func is_carvable_point(x: float, z: float) -> bool:
	return contains_world_xz(x, z) and snow_mask_at(x, z) > 0.12


func depression_at(x: float, z: float) -> float:
	if not contains_world_xz(x, z):
		return 0.0
	var fx := (x - FIELD_MIN_X) / FIELD_WIDTH * float(COLUMNS - 1)
	var fz := (z - FIELD_MIN_Z) / FIELD_DEPTH * float(ROWS - 1)
	return _bilinear(_depth, fx, fz)


func _bilinear(field: PackedFloat32Array, fx: float, fz: float) -> float:
	fx = clampf(fx, 0.0, float(COLUMNS - 1))
	fz = clampf(fz, 0.0, float(ROWS - 1))
	var ix := mini(int(floor(fx)), COLUMNS - 2)
	var iz := mini(int(floor(fz)), ROWS - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var a := field[iz * COLUMNS + ix]
	var b := field[iz * COLUMNS + ix + 1]
	var c := field[(iz + 1) * COLUMNS + ix]
	var d := field[(iz + 1) * COLUMNS + ix + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


## World Y of the snow skin before dynamic impressions (and current Y minus
## trench depth after impressions). Pure, deterministic when no stroke active.
func surface_height(x: float, z: float) -> float:
	var m := snow_mask_at(x, z)
	return ground_height_at(x, z) + BASE_THICKNESS * m - depression_at(x, z)


## Highest snow support point beneath a box footprint so a parcel never sinks
## into a snow mound slope. Resting parcels on uneven powder sit level.
func support_height(x: float, z: float, half_x: float = 0.04, half_z: float = 0.04) -> float:
	var best := surface_height(x, z)
	# 5x5 grid over the full box footprint: interior snow bumps cannot poke
	# through a gift's bottom face between sparse corner samples.
	for ix in 5:
		var ox := lerpf(-half_x, half_x, float(ix) / 4.0)
		for iz in 5:
			var oz := lerpf(-half_z, half_z, float(iz) / 4.0)
			best = maxf(best, surface_height(x + ox, z + oz))
	return best


func max_active_depth() -> float:
	var deepest := 0.0
	for value in _depth:
		if value > deepest:
			deepest = value
	return deepest


func active_cell_count() -> int:
	var count := 0
	for value in _time_left:
		if value > 0.0:
			count += 1
	return count


# ------------------------------------------------------------------------------
# Carving + 0.5 s recovery
# ------------------------------------------------------------------------------

func _is_blocked(x: float, z: float) -> bool:
	for rect in blocked_rects:
		if rect.has_point(Vector2(x, z)):
			return true
	for c in blocked_circles:
		var dx := x - c.x
		var dz := z - c.y
		if dx * dx + dz * dz < c.z * c.z:
			return true
	return false


func begin_stroke(world_xz: Vector2) -> void:
	_last_mark_valid = false
	if contains_world_xz(world_xz.x, world_xz.y):
		_stamp_point(world_xz.x, world_xz.y)
		_last_mark = world_xz
		_last_mark_valid = true


func stroke_to_world(world_xz: Vector2) -> bool:
	if not contains_world_xz(world_xz.x, world_xz.y):
		end_stroke()
		return false
	if _last_mark_valid:
		stamp_segment(_last_mark, world_xz)
	else:
		_stamp_point(world_xz.x, world_xz.y)
	_last_mark = world_xz
	_last_mark_valid = true
	return true


func end_stroke() -> void:
	_last_mark_valid = false


func stamp_segment(from_xz: Vector2, to_xz: Vector2) -> void:
	var distance := from_xz.distance_to(to_xz)
	var steps := maxi(1, int(ceil(distance / (BRUSH_RADIUS * 0.22))))
	for step in steps + 1:
		var point := from_xz.lerp(to_xz, float(step) / float(steps))
		_stamp_point(point.x, point.y)


func _stamp_point(wx: float, wz: float) -> void:
	var spacing_x := FIELD_WIDTH / float(COLUMNS - 1)
	var spacing_z := FIELD_DEPTH / float(ROWS - 1)
	var local_col := (wx - FIELD_MIN_X) / spacing_x
	var local_row := (wz - FIELD_MIN_Z) / spacing_z
	var reach_x := int(ceil(BRUSH_RADIUS / spacing_x))
	var reach_z := int(ceil(BRUSH_RADIUS / spacing_z))
	var ix0 := maxi(2, int(floor(local_col)) - reach_x)
	var ix1 := mini(COLUMNS - 3, int(ceil(local_col)) + reach_x)
	var iz0 := maxi(2, int(floor(local_row)) - reach_z)
	var iz1 := mini(ROWS - 3, int(ceil(local_row)) + reach_z)
	for iz in range(iz0, iz1 + 1):
		var z := FIELD_MIN_Z + float(iz) * spacing_z
		for ix in range(ix0, ix1 + 1):
			var x := FIELD_MIN_X + float(ix) * spacing_x
			var dx := x - wx
			var dz := z - wz
			var r2 := dx * dx + dz * dz
			if r2 >= BRUSH_RADIUS * BRUSH_RADIUS:
				continue
			if _is_blocked(x, z):
				continue
			var m := snow_mask_at(x, z)
			if m < 0.2:
				continue
			var normalized := 1.0 - r2 / (BRUSH_RADIUS * BRUSH_RADIUS)
			var edge_scale := clampf((m - 0.2) / 0.55, 0.0, 1.0)
			var target := MAX_DEPTH * normalized * sqrt(normalized) * edge_scale
			var index := iz * COLUMNS + ix
			var peak := maxf(_depth[index], target)
			_amplitude[index] = maxf(peak, _amplitude[index] if _time_left[index] > 0.0 else 0.0)
			_depth[index] = peak
			_time_left[index] = RECOVERY_SECONDS
			_bytes[index] = int(round(clampf(peak / MAX_DEPTH, 0.0, 1.0) * 255.0))
	_active = true
	_dirty_upload = true
	stamp_events_total += 1
	trail_stamped.emit(Vector3(wx, surface_height(wx, wz), wz))


func tick(delta: float) -> void:
	if not _active:
		return
	var work_left := false
	var expired_any := false
	var count := COLUMNS * ROWS
	for index in range(count):
		var t := _time_left[index]
		if t <= 0.0:
			continue
		t -= delta
		if t <= 0.0:
			_time_left[index] = 0.0
			_amplitude[index] = 0.0
			_depth[index] = 0.0
			_bytes[index] = 0
			expired_any = true
		else:
			_time_left[index] = t
			_depth[index] = _amplitude[index] * (t / RECOVERY_SECONDS)
			_bytes[index] = int(round(clampf(_depth[index] / MAX_DEPTH, 0.0, 1.0) * 255.0))
			work_left = true
		_dirty_upload = true
	if expired_any:
		recovery_events_total += 1
	if not work_left:
		_active = false
	if _dirty_upload:
		_upload_image()


func _upload_image() -> void:
	if _image == null or _texture == null:
		return
	_image.set_data(COLUMNS, ROWS, false, Image.FORMAT_R8, _bytes)
	_texture.update(_image)
	_dirty_upload = false


func carve_debug_line(from_xz: Vector2, to_xz: Vector2) -> void:
	begin_stroke(from_xz)
	stroke_to_world(to_xz)
	end_stroke()
