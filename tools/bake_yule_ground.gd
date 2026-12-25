extends SceneTree

## One-shot baker: projects Yule_Ground's exact sculpted surface into a planar
## world-XZ albedo atlas + float32 heightfield so the interactive snow skin
## conforms 1:1 to the model's real ground, road and curbs.
## Run:
##   Godot --headless --path . --script res://tools/bake_yule_ground.gd

const SCALE := 1.96
const ORIGIN := Vector3(0.0, -0.30, 0.52)
const RES := 512
const WX_MIN := -0.96856  # ORIGIN.x + (-0.494)*SCALE
const WX_SPAN := 1.93712  # 0.988 * SCALE
const WZ_MIN := -0.46000  # ORIGIN.z + (-0.5)*SCALE
const WZ_SPAN := 1.96000  # 1.0 * SCALE


static func _round_rect_sdf(px: float, pz: float, cx: float, cz: float, hx: float, hz: float, radius: float) -> float:
	var qx := absf(px - cx) - (hx - radius)
	var qz := absf(pz - cz) - (hz - radius)
	var out := Vector2(maxf(qx, 0.0), maxf(qz, 0.0)).length()
	return out + minf(maxf(qx, qz), 0.0) - radius


static func snow_cover_weight(wx: float, wz: float) -> float:
	# Two sculpted powder banks separated by the cobble walkway and village
	# street/plaza. Snow dives smoothly below the opaque ground outside these
	# rounded footprints, so roads, curbs, doorsteps and house plazas stay clear.
	var d_main := _round_rect_sdf(wx, wz, -0.235, 1.045, 0.675, 0.385, 0.10)
	var m1 := 1.0 - smoothstep(-0.045, 0.022, d_main)
	var d_right := _round_rect_sdf(wx, wz, 0.740, 0.585, 0.155, 0.825, 0.09)
	var m2 := 1.0 - smoothstep(-0.040, 0.020, d_right)
	var m := maxf(m1, m2)
	# Circular planter opening beneath the front-right street lamp.
	var lamp_d := Vector2(wx - 0.808, wz - 1.357).length()
	m *= smoothstep(0.048, 0.078, lamp_d)
	return m


func _init() -> void:
	var packed := load("res://assets/yule_hearth/models/yule_ground_pixel.glb") as PackedScene
	var root := packed.instantiate()
	var mi := root.find_child("Yule_Ground", true, false) as MeshInstance3D
	if mi == null:
		push_error("Yule_Ground child missing")
		quit(1)
		return
	var mesh := mi.mesh
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var atlas := Image.load_from_file(ProjectSettings.globalize_path("res://assets/yule_hearth/tex/yule_atlas_2048.png"))
	if atlas == null:
		push_error("atlas PNG load failed")
		quit(1)
		return
	atlas.convert(Image.FORMAT_RGBA8)
	var aw := atlas.get_width()
	var ah := atlas.get_height()

	# Build world-space triangles (Ground child transform is identity).
	var tv := PackedVector3Array()
	tv.resize(indices.size())
	for i in indices.size():
		var v := verts[indices[i]]
		tv[i] = Vector3(ORIGIN.x + v.x * SCALE, ORIGIN.y + v.y * SCALE, ORIGIN.z + v.z * SCALE)

	# Spatial hash 64x64 buckets.
	var buckets := 64
	var lists: Array = []
	lists.resize(buckets * buckets)
	for i in range(buckets * buckets):
		lists[i] = PackedInt32Array()
	var tri_count := indices.size() / 3
	for t in tri_count:
		var a := tv[t * 3]
		var b := tv[t * 3 + 1]
		var c := tv[t * 3 + 2]
		var min_x := mini(0, 0) + minf(a.x, minf(b.x, c.x))
		var max_x := maxf(a.x, maxf(b.x, c.x))
		var min_z := minf(a.z, minf(b.z, c.z))
		var max_z := maxf(a.z, maxf(b.z, c.z))
		var bx0 := clampi(int(floor((min_x - WX_MIN) / WX_SPAN * buckets)), 0, buckets - 1)
		var bx1 := clampi(int(floor((max_x - WX_MIN) / WX_SPAN * buckets)), 0, buckets - 1)
		var bz0 := clampi(int(floor((min_z - WZ_MIN) / WZ_SPAN * buckets)), 0, buckets - 1)
		var bz1 := clampi(int(floor((max_z - WZ_MIN) / WZ_SPAN * buckets)), 0, buckets - 1)
		for bz in range(bz0, bz1 + 1):
			for bx in range(bx0, bx1 + 1):
				var idx := bz * buckets + bx
				var arr: PackedInt32Array = lists[idx]
				arr.append(t)
				lists[idx] = arr

	var heights := PackedFloat32Array()
	heights.resize(RES * RES)
	heights.fill(-999.0)
	var slope_ys := PackedFloat32Array()
	slope_ys.resize(RES * RES)
	slope_ys.fill(1.0)
	var albedo_img := Image.create(RES, RES, false, Image.FORMAT_RGBA8)
	var color_counts := {}
	var color_sample_pos := {}

	for iz in RES:
		var wz := WZ_MIN + (float(iz) + 0.5) / float(RES) * WZ_SPAN
		var bz := clampi(int(floor((wz - WZ_MIN) / WZ_SPAN * buckets)), 0, buckets - 1)
		for ix in RES:
			var wx := WX_MIN + (float(ix) + 0.5) / float(RES) * WX_SPAN
			var bx := clampi(int(floor((wx - WX_MIN) / WX_SPAN * buckets)), 0, buckets - 1)
			var candidates: PackedInt32Array = lists[bz * buckets + bx]
			var best_y := -999.0
			var best_uv := Vector2(0.5, 0.5)
			var best_ny := 1.0
			for t in candidates:
				var i0 := t * 3
				var a := tv[i0]
				var b := tv[i0 + 1]
				var c := tv[i0 + 2]
				var denom := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
				if absf(denom) < 1e-12:
					continue
				var w0 := ((b.z - c.z) * (wx - c.x) + (c.x - b.x) * (wz - c.z)) / denom
				var w1 := ((c.z - a.z) * (wx - c.x) + (a.x - c.x) * (wz - c.z)) / denom
				var w2 := 1.0 - w0 - w1
				if w0 < -0.0005 or w1 < -0.0005 or w2 < -0.0005:
					continue
				var y := w0 * a.y + w1 * b.y + w2 * c.y
				if y > best_y:
					best_y = y
					var j0: int = indices[i0]
					var j1: int = indices[i0 + 1]
					var j2: int = indices[i0 + 2]
					best_uv = uvs[j0] * w0 + uvs[j1] * w1 + uvs[j2] * w2
					best_ny = normals[j0].y * w0 + normals[j1].y * w1 + normals[j2].y * w2
			var cell := iz * RES + ix
			heights[cell] = best_y
			slope_ys[cell] = best_ny
			var col := Color(0.92, 0.95, 1.0, 1.0)
			if best_y > -900.0:
				var px := clampi(int(wrapf(best_uv.x, 0.0, 1.0) * float(aw)), 0, aw - 1)
				var py := clampi(int(wrapf(best_uv.y, 0.0, 1.0) * float(ah)), 0, ah - 1)
				col = atlas.get_pixel(px, py)
				if best_ny > 0.75:
					var key := "%02x%02x%02x" % [int(round(col.r * 255.0)) >> 3, int(round(col.g * 255.0)) >> 3, int(round(col.b * 255.0)) >> 3]
					color_counts[key] = int(color_counts.get(key, 0)) + 1
					if not color_sample_pos.has(key):
						color_sample_pos[key] = Vector3(wx, wz, col.r * 0.299 + col.g * 0.587 + col.b * 0.114)
			albedo_img.set_pixel(ix, iz, col)

	# Fill empty exterior texels by nearest valid neighbor (simple 3px dilation passes).
	for pass_i in 4:
		for iz in RES:
			for ix in RES:
				var cell := iz * RES + ix
				if heights[cell] > -900.0:
					continue
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx: int = clampi(ix + d.x, 0, RES - 1)
					var nz: int = clampi(iz + d.y, 0, RES - 1)
					if heights[nz * RES + nx] > -900.0:
						heights[cell] = heights[nz * RES + nx]
						albedo_img.set_pixel(ix, iz, albedo_img.get_pixel(nx, nz))
						break

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/yule_hearth/tex"))
	var f := FileAccess.open("res://assets/yule_hearth/tex/yule_ground_height.bin", FileAccess.WRITE)
	f.store_buffer(heights.to_byte_array())
	f.close()
	albedo_img.save_png(ProjectSettings.globalize_path("res://assets/yule_hearth/tex/yule_ground_base_albedo.png"))

	# Annotated preview with 0.25m world grid lines and labels for inspection.
	var preview := albedo_img.duplicate() as Image
	for iz in RES:
		var wz := WZ_MIN + float(iz) / float(RES) * WZ_SPAN
		var is_zline := absf(fposmod(wz + 2.0, 0.25)) < 0.0038
		for ix in RES:
			if not is_zline:
				continue
			var wx := WX_MIN + float(ix) / float(RES) * WX_SPAN
			var is_xline := absf(fposmod(wx + 2.0, 0.25)) < 0.0038
			if is_xline and (ix + iz) % 2 == 0:
				preview.set_pixel(ix, iz, Color(0.15, 0.55, 0.95))
			elif ix % 7 == 0:
				preview.set_pixel(ix, iz, Color(0.85, 0.35, 0.25))
	preview.save_png(ProjectSettings.globalize_path("res://tools_out/ground_base_albedo_grid.png"))

	# Height visualization (dark = low, white = high).
	var h_img := Image.create(RES, RES, false, Image.FORMAT_RGB8)
	for iz in RES:
		for ix in RES:
			var y := heights[iz * RES + ix]
			var t := clampf((y + 0.24) / 0.14, 0.0, 1.0)
			h_img.set_pixel(ix, iz, Color(t, t, t))
	h_img.save_png(ProjectSettings.globalize_path("res://tools_out/ground_base_height_vis.png"))

	# Smooth snow-cover weight map (shared by snow skin and lowered ground bed).
	var mask := PackedFloat32Array()
	mask.resize(RES * RES)
	for iz in RES:
		var wz := WZ_MIN + (float(iz) + 0.5) / float(RES) * WZ_SPAN
		for ix in RES:
			var wx := WX_MIN + (float(ix) + 0.5) / float(RES) * WX_SPAN
			mask[iz * RES + ix] = snow_cover_weight(wx, wz)
	# Two light smoothing passes remove grid stair-steps on bed lowering.
	for pass_j in 2:
		var src := mask.duplicate()
		for iz in range(2, RES - 2):
			for ix in range(2, RES - 2):
				var sum := 0.0
				for dz in range(-2, 3):
					for dx in range(-2, 3):
						sum += src[(iz + dz) * RES + (ix + dx)]
				mask[iz * RES + ix] = sum / 25.0
	var mf := FileAccess.open("res://assets/yule_hearth/tex/yule_ground_mask.bin", FileAccess.WRITE)
	mf.store_buffer(mask.to_byte_array())
	mf.close()
	var m_img := Image.create(RES, RES, false, Image.FORMAT_RGB8)
	for iz in RES:
		for ix in RES:
			var m := mask[iz * RES + ix]
			var h := heights[iz * RES + ix]
			m_img.set_pixel(ix, iz, Color(h * 0.2 + 0.5, m, m * 0.5) if m > 0.02 else Color(0.18, 0.2, 0.25))
	m_img.save_png(ProjectSettings.globalize_path("res://tools_out/ground_mask_preview.png"))

	var keys := color_counts.keys()
	keys.sort_custom(func(a, b): return int(color_counts[a]) > int(color_counts[b]))
	print("GROUND_BAKE_OK tris=", tri_count, " unique_keys=", keys.size())
	for k in keys.slice(0, 22):
		var sp: Vector3 = color_sample_pos[k]
		print("  color_bucket=", k, " count=", color_counts[k], " sample_wxz=(", snappedf(sp.x, 0.01), ",", snappedf(sp.z, 0.01), ") lum=", snappedf(sp.z, 0.001))
	root.free()
	quit(0)
