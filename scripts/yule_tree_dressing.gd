class_name YuleTreeDressing
extends Node3D

## YULE HEARTH / living Christmas tree overlay.
## • A spiral of 36 tiny HDR bulbs twinkles asynchronously in six colours.
## • Thirty soft snow pillows build up gradually on the real branch silhouette.
## • Clicking kicks a damped two-axis wobble + squash spring and shakes snow off.
## Everything is instanced (3 MultiMeshes) and follows the same analytic wind as
## the painted tree vertex shader; no per-frame node allocation is performed.

signal accumulation_changed(amount: float)
signal tree_shaken(shed_count: int, remaining_snow: float)

const LIGHT_COUNT := 36
const CAP_COUNT := 44
const SHED_COUNT := 56
const ACCUMULATION_SECONDS := 30.0
const FULL_ACCUMULATION := 0.88
const WOBBLE_STIFFNESS := 128.0
const WOBBLE_DAMPING := 8.2
const PULSE_STIFFNESS := 178.0
const PULSE_DAMPING := 9.0
const WIND_BEND_HEIGHT := 0.55
## Measured centre of the rounded crown tip in the evergreen's local space.
## The billboarded star pivot inherits this exact analytic wind displacement,
## so the mesh itself must not also sway in its camera-facing coordinate system.
const CROWN_TIP_LOCAL := Vector3(-0.002305, 0.55007, 0.000601)

var accumulation := 0.18
var accumulation_enabled := true
var fairy_enabled := true
var wind_strength := 1.0
var wind_speed := 1.35
var shake_count := 0
var shed_particles_emitted := 0
var wobble := Vector2.ZERO
var wobble_velocity := Vector2.ZERO
var pulse := 0.0
var pulse_velocity := 0.0

var tree_rig: Node3D
var tree_visual: MeshInstance3D
var tree_material: ShaderMaterial
var star_material: ShaderMaterial
var _top_star_pivot: Node3D
var _star_rest_position := Vector3.ZERO
## World scale of the tree rig at rest (set by YuleHearth before configure()).
var base_scale := 1.96
var _bead_mm: MultiMeshInstance3D
var _glow_mm: MultiMeshInstance3D
var _snow_mm: MultiMeshInstance3D
var _shed_mm: MultiMeshInstance3D
var _bead_multi: MultiMesh
var _glow_multi: MultiMesh
var _snow_multi: MultiMesh
var _shed_multi: MultiMesh

var _center := Vector3.ZERO
var _time := 0.0
var _last_percent := -1
var _rng := RandomNumberGenerator.new()

var _light_anchor: Array[Vector3] = []
var _light_color: Array[Color] = []
var _light_phase := PackedFloat32Array()
var _light_speed := PackedFloat32Array()
var _light_halo_size := PackedFloat32Array()
var _light_bead_size := PackedFloat32Array()
## CPU mirror of the HDR halo colours. The headless dummy renderer exposes
## an empty MultiMesh buffer, so tests read these authored values instead.
var _halo_color: Array[Color] = []

var _cap_anchor: Array[Vector3] = []
var _cap_tangent: Array[Vector3] = []
var _cap_radial: Array[Vector3] = []
var _cap_width := PackedFloat32Array()
var _cap_height := PackedFloat32Array()
var _cap_depth := PackedFloat32Array()
var _cap_threshold := PackedFloat32Array()

var _shed_active: Array[bool] = []
var _shed_pos: Array[Vector3] = []
var _shed_vel: Array[Vector3] = []
var _shed_age := PackedFloat32Array()
var _shed_life := PackedFloat32Array()
var _shed_size := PackedFloat32Array()


func configure(rig: Node3D, painted_tree: MeshInstance3D, sway_material: ShaderMaterial, top_star_material: ShaderMaterial, top_star_pivot: Node3D = null) -> void:
	name = "Yule_TreeDressing"
	tree_rig = rig
	tree_visual = painted_tree
	tree_material = sway_material
	star_material = top_star_material
	_top_star_pivot = top_star_pivot
	if is_instance_valid(_top_star_pivot):
		_star_rest_position = _top_star_pivot.position
	_rng.seed = 20261225
	var bounds := tree_visual.mesh.get_aabb()
	_center = Vector3(bounds.position.x + bounds.size.x * 0.5, 0.0, bounds.position.z + bounds.size.z * 0.5)
	_compute_radial_profile()
	_build_fairy_lights()
	_build_snow_caps()
	_build_shed_pool()
	_refresh_light_colors()
	_refresh_snow_transforms()
	_refresh_shed_transforms()
	_apply_tree_pose()
	_sync_top_star()


func _compute_radial_profile() -> void:
	# Sample the authoring mesh once: radius quantiles by 2 cm height slice.
	var arrays := tree_visual.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var profile := PackedFloat32Array()
	profile.resize(32)
	profile.fill(0.03)
	var buckets: Array = []
	for b in 32:
		buckets.append([])
	for vertex in vertices:
		var h := vertex.y
		if h < 0.0 or h > 0.62:
			continue
		var b := clampi(int(floor(h / 0.02)), 0, 31)
		var radial := Vector2(vertex.x - _center.x, vertex.z - _center.z).length()
		buckets[b].append(radial)
	for b in 32:
		var values: Array = buckets[b]
		if values.is_empty():
			continue
		values.sort()
		# The 87th percentile hugs the outer twigs without chasing one ornament.
		var idx := clampi(int(float(values.size() - 1) * 0.87), 0, values.size() - 1)
		profile[b] = maxf(float(values[idx]), 0.018)
	# Smooth tiny step discontinuities between neighbouring height slices.
	var smoothed := profile.duplicate()
	for b in 32:
		var left := profile[maxi(b - 1, 0)]
		var right := profile[mini(b + 1, 31)]
		smoothed[b] = profile[b] * 0.62 + maxf(left, right) * 0.26 + minf(left, right) * 0.12
	set_meta("tree_radius_profile", smoothed)


func _radius_at(height: float) -> float:
	var profile: PackedFloat32Array = get_meta("tree_radius_profile")
	var sample := clampf(height / 0.02, 0.0, 31.0)
	var lo := int(floor(sample))
	var hi := mini(lo + 1, 31)
	return lerpf(profile[lo], profile[hi], sample - float(lo))


func _make_glow_texture() -> ImageTexture:
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var ny := (float(y) + 0.5) / float(size) * 2.0 - 1.0
		for x in size:
			var nx := (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var r := sqrt(nx * nx + ny * ny)
			var core := exp(-r * r * 34.0)
			var bloom := exp(-r * r * 7.0) * 0.34
			var halo := (core + bloom) * smoothstep(1.0, 0.72, r)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(halo, 0.0, 1.0)))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _build_fairy_lights() -> void:
	var colors := [
		Color(1.0, 0.20, 0.15), # candy red
		Color(1.0, 0.68, 0.20), # amber gold
		Color(0.20, 1.0, 0.64), # emerald mint
		Color(0.18, 0.72, 1.0), # ice cyan
		Color(0.72, 0.36, 1.0), # orchid violet
		Color(1.0, 0.88, 0.68), # warm pearl
	]
	_light_anchor.resize(LIGHT_COUNT)
	_light_color.resize(LIGHT_COUNT)
	_light_phase.resize(LIGHT_COUNT)
	_light_speed.resize(LIGHT_COUNT)
	_light_halo_size.resize(LIGHT_COUNT)
	_light_bead_size.resize(LIGHT_COUNT)
	_halo_color.resize(LIGHT_COUNT)
	_halo_color.fill(Color.BLACK)
	var turns := 5.6
	for i in LIGHT_COUNT:
		var t := float(i) / float(LIGHT_COUNT - 1)
		# Spiral runs from near the star down to the lowest frosted boughs.
		var h := lerpf(0.492, 0.082, pow(t, 0.92))
		var angle := 0.55 + t * TAU * turns + sin(t * 31.0) * 0.07
		var r := _radius_at(h) + 0.0032
		_light_anchor[i] = _center + Vector3(cos(angle) * r, h, sin(angle) * r)
		_light_color[i] = colors[(i * 5 + (i / 6) * 2) % colors.size()]
		_light_phase[i] = float(i) * 1.913 + _rng.randf_range(-0.3, 0.3)
		_light_speed[i] = _rng.randf_range(2.25, 4.35)
		_light_halo_size[i] = _rng.randf_range(0.022, 0.032)
		_light_bead_size[i] = _rng.randf_range(0.0062, 0.0090)

	_glow_multi = MultiMesh.new()
	_glow_multi.transform_format = MultiMesh.TRANSFORM_3D
	_glow_multi.use_colors = true
	var glow_quad := QuadMesh.new()
	glow_quad.size = Vector2.ONE
	var glow_material := StandardMaterial3D.new()
	glow_material.resource_name = "Yule | Additive fairy-light halo"
	glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	glow_material.billboard_keep_scale = true
	glow_material.vertex_color_use_as_albedo = true
	glow_material.albedo_texture = _make_glow_texture()
	glow_material.disable_receive_shadows = true
	glow_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	glow_quad.material = glow_material
	_glow_multi.mesh = glow_quad
	_glow_multi.instance_count = LIGHT_COUNT
	_glow_mm = MultiMeshInstance3D.new()
	_glow_mm.name = "FairyLight_Halos"
	_glow_mm.multimesh = _glow_multi
	_glow_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow_mm.custom_aabb = AABB(_center + Vector3(-0.26, -0.02, -0.26), Vector3(0.52, 0.72, 0.52))
	add_child(_glow_mm)

	_bead_multi = MultiMesh.new()
	_bead_multi.transform_format = MultiMesh.TRANSFORM_3D
	_bead_multi.use_colors = true
	var bead := SphereMesh.new()
	bead.radius = 0.5
	bead.height = 1.0
	bead.radial_segments = 8
	bead.rings = 4
	var bead_material := StandardMaterial3D.new()
	bead_material.resource_name = "Yule | Glazed fairy-light bead"
	bead_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bead_material.vertex_color_use_as_albedo = true
	bead_material.disable_receive_shadows = true
	bead.material = bead_material
	_bead_multi.mesh = bead
	_bead_multi.instance_count = LIGHT_COUNT
	_bead_mm = MultiMeshInstance3D.new()
	_bead_mm.name = "FairyLight_Beads"
	_bead_mm.multimesh = _bead_multi
	_bead_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bead_mm.custom_aabb = _glow_mm.custom_aabb
	add_child(_bead_mm)


func _build_snow_caps() -> void:
	# Sample real mesh vertex positions once so every snow pillow sits ON a real
	# branch surface instead of floating outside the foliage silhouette.
	var tree_vertices := PackedVector3Array()
	if tree_visual != null and tree_visual.mesh != null:
		var arrays := tree_visual.mesh.surface_get_arrays(0)
		if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] != null:
			tree_vertices = arrays[Mesh.ARRAY_VERTEX]

	_cap_anchor.resize(CAP_COUNT)
	_cap_tangent.resize(CAP_COUNT)
	_cap_radial.resize(CAP_COUNT)
	_cap_width.resize(CAP_COUNT)
	_cap_height.resize(CAP_COUNT)
	_cap_depth.resize(CAP_COUNT)
	_cap_threshold.resize(CAP_COUNT)
	for i in CAP_COUNT:
		var t := (float(i) + 0.5) / float(CAP_COUNT)
		var h_hint := lerpf(0.078, 0.435, pow(t, 0.92))
		var angle := float(i) * 2.399963 + 0.35 + sin(float(i) * 1.71) * 0.24
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var tangent := Vector3(-sin(angle), 0.0, cos(angle))
		var r := _radius_at(h_hint) * _rng.randf_range(0.42, 0.80)
		var tx := _center.x + radial.x * r
		var tz := _center.z + radial.z * r
		var top_y := h_hint
		var found := false
		for v in tree_vertices:
			var dx := v.x - tx
			var dz := v.z - tz
			if dx * dx + dz * dz <= 0.000144: # (0.012 m)^2 footprint around target
				if not found or v.y > top_y:
					top_y = v.y
				found = true
		_cap_width[i] = _rng.randf_range(0.007, 0.012)
		_cap_height[i] = _rng.randf_range(0.004, 0.007)
		_cap_depth[i] = _rng.randf_range(0.006, 0.011)
		# Pillow rests slightly INSET into the bough surface; never floating out
		# in air past the outer twigs, never reading as a round bauble.
		_cap_anchor[i] = Vector3(tx, top_y - _cap_height[i] * 0.45, tz)
		_cap_radial[i] = radial
		_cap_tangent[i] = tangent
		# Earlier patches appear first, so a light dusting grows into real caps.
		_cap_threshold[i] = (float(i) / float(CAP_COUNT)) * 0.89

	_snow_multi = MultiMesh.new()
	_snow_multi.transform_format = MultiMesh.TRANSFORM_3D
	var pillow := _make_soft_cap_mesh()
	var snow_material := StandardMaterial3D.new()
	snow_material.resource_name = "Yule | Accumulated branch snow"
	snow_material.albedo_color = Color(0.88, 0.92, 0.97)
	snow_material.roughness = 0.96
	snow_material.metallic = 0.0
	snow_material.metallic_specular = 0.12
	snow_material.emission_enabled = true
	snow_material.emission = Color(0.88, 0.92, 0.97)
	snow_material.emission_energy_multiplier = 0.055
	_snow_multi.mesh = pillow
	_snow_multi.instance_count = CAP_COUNT
	_snow_mm = MultiMeshInstance3D.new()
	_snow_mm.name = "AccumulatedSnow_Caps"
	_snow_mm.multimesh = _snow_multi
	_snow_mm.material_override = snow_material
	_snow_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_snow_mm.custom_aabb = AABB(_center + Vector3(-0.24, 0.0, -0.24), Vector3(0.48, 0.62, 0.48))
	add_child(_snow_mm)


## Organic, flattened scalloped snow pillow (unit radius 1 horizontally,
## y in [-0.25, 1.0]) — NOT a sphere. Built once and instanced 44 times.
func _make_soft_cap_mesh() -> ArrayMesh:
	var segments := 12
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var apex := Vector3(0.03, 1.0, -0.02)
	var centre_bottom := Vector3(0.0, -0.24, 0.0)
	for s in segments:
		var a0 := float(s) / float(segments) * TAU
		var a1 := float(s + 1) / float(segments) * TAU
		var outer0 := _cap_ring_point(a0, 1.0, 0.04)
		var outer1 := _cap_ring_point(a1, 1.0, 0.04)
		var inner0 := _cap_ring_point(a0, 0.56, 0.66)
		var inner1 := _cap_ring_point(a1, 0.56, 0.66)
		# Top shoulder band (2 triangles) + apex fan.
		st.add_vertex(outer0)
		st.add_vertex(outer1)
		st.add_vertex(inner0)
		st.add_vertex(outer1)
		st.add_vertex(inner1)
		st.add_vertex(inner0)
		st.add_vertex(inner0)
		st.add_vertex(inner1)
		st.add_vertex(apex)
		# Sunk bottom cap (never visible from above, closes silhouette cleanly).
		st.add_vertex(centre_bottom)
		st.add_vertex(outer1)
		st.add_vertex(outer0)
	st.generate_normals()
	return st.commit()


func _cap_ring_point(angle: float, radius_frac: float, height: float) -> Vector3:
	var scallop := 1.0 + 0.14 * sin(angle * 3.0 + 0.7) + 0.09 * cos(angle * 5.0 - 0.3)
	var r := radius_frac * scallop
	return Vector3(cos(angle) * r + 0.03 * (1.0 - radius_frac), height, sin(angle) * r - 0.02 * (1.0 - radius_frac))


## Crisp, soft-edged irregular snow-clump sprite (no glowing circular halo).
func _make_flake_texture() -> ImageTexture:
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var ny := (float(y) + 0.5) / float(size) * 2.0 - 1.0
		for x in size:
			var nx := (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var r := sqrt(nx * nx + ny * ny)
			var ang := atan2(ny, nx)
			var r_mod := r * (1.0 + 0.18 * sin(ang * 5.0 + 0.8) + 0.11 * cos(ang * 3.0 - 0.4))
			var alpha := smoothstep(0.94, 0.56, r_mod)
			image.set_pixel(x, y, Color(0.92, 0.96, 1.0, alpha))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _build_shed_pool() -> void:
	_shed_active.resize(SHED_COUNT)
	_shed_pos.resize(SHED_COUNT)
	_shed_vel.resize(SHED_COUNT)
	_shed_age.resize(SHED_COUNT)
	_shed_life.resize(SHED_COUNT)
	_shed_size.resize(SHED_COUNT)
	for i in SHED_COUNT:
		_shed_active[i] = false
		_shed_pos[i] = _center
		_shed_vel[i] = Vector3.ZERO
		_shed_age[i] = 0.0
		_shed_life[i] = 1.0
		_shed_size[i] = 0.012

	_shed_multi = MultiMesh.new()
	_shed_multi.transform_format = MultiMesh.TRANSFORM_3D
	_shed_multi.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var flake_material := StandardMaterial3D.new()
	flake_material.resource_name = "Yule | Tree snow shed sprite"
	flake_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flake_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flake_material.billboard_keep_scale = true
	flake_material.vertex_color_use_as_albedo = true
	flake_material.albedo_texture = _make_flake_texture()
	flake_material.disable_receive_shadows = true
	flake_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = flake_material
	_shed_multi.mesh = quad
	_shed_multi.instance_count = SHED_COUNT
	_shed_mm = MultiMeshInstance3D.new()
	_shed_mm.name = "SloughedSnow_Flakes"
	_shed_mm.multimesh = _shed_multi
	_shed_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shed_mm.custom_aabb = AABB(_center + Vector3(-0.40, -0.45, -0.40), Vector3(0.80, 1.20, 0.80))
	add_child(_shed_mm)


func _wind_offset_at(point: Vector3) -> Vector3:
	var w := clampf(point.y / WIND_BEND_HEIGHT, 0.0, 1.25)
	var sway := pow(w, 1.65)
	var gust := 0.62 + 0.38 * sin(_time * wind_speed * 0.47 + 0.6)
	var lean := sin(_time * wind_speed) * gust
	var secondary := sin(_time * wind_speed * 2.1 + 1.4) * 0.24
	var breeze := sin(_time * wind_speed * 1.7 + point.z * 3.3 + point.x * 2.6)
	var strength := 0.04 * wind_strength
	var dx := strength * sway * (lean * 0.82 + secondary) + 0.005 * w * breeze
	var dz := strength * sway * (cos(_time * wind_speed * 0.83 + 0.3) * 0.40 + breeze * 0.22)
	return Vector3(dx, 0.0, dz)


func get_crown_wind_offset() -> Vector3:
	return _wind_offset_at(CROWN_TIP_LOCAL)


func _sync_top_star() -> void:
	if is_instance_valid(_top_star_pivot):
		_top_star_pivot.position = _star_rest_position + get_crown_wind_offset()


func advance(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.1)
	_time += dt
	if is_instance_valid(tree_material):
		tree_material.set_shader_parameter("wind_time", _time)
	_sync_top_star()
	if accumulation_enabled and accumulation < 1.0:
		accumulation = minf(1.0, accumulation + dt / ACCUMULATION_SECONDS)
		var percent := int(accumulation * 100.0)
		if percent != _last_percent:
			_last_percent = percent
			accumulation_changed.emit(accumulation)
	_refresh_light_colors()
	_refresh_snow_transforms()
	_refresh_shed_particles(dt)
	_step_elastic_pose(dt)


func _refresh_light_colors() -> void:
	if _glow_multi == null or _bead_multi == null:
		return
	for i in LIGHT_COUNT:
		var wave := sin(_time * _light_speed[i] + _light_phase[i])
		var sparkle := 0.5 + 0.5 * wave
		var gate := 0.22 + 0.78 * pow(sparkle, 1.45)
		var breath := 0.92 + 0.08 * sin(_time * 0.83 + float(i) * 0.4)
		var factor := (gate * breath * 2.65) if fairy_enabled else 0.0
		var tint := _light_color[i] * factor
		var offset := _wind_offset_at(_light_anchor[i])
		var p := _light_anchor[i] + offset
		var halo := _light_halo_size[i] * (0.84 + 0.22 * gate)
		var halo_basis := Basis.from_scale(Vector3(halo, halo, halo))
		_glow_multi.set_instance_transform(i, Transform3D(halo_basis, p))
		_glow_multi.set_instance_color(i, Color(tint.r, tint.g, tint.b, 1.0))
		_halo_color[i] = Color(tint.r, tint.g, tint.b, 1.0)
		var bead := _light_bead_size[i]
		var bead_basis := Basis.from_scale(Vector3(bead, bead, bead))
		_bead_multi.set_instance_transform(i, Transform3D(bead_basis, p))
		_bead_multi.set_instance_color(i, Color(tint.r * 1.35, tint.g * 1.35, tint.b * 1.35, 1.0))


func _refresh_snow_transforms() -> void:
	if is_instance_valid(tree_material):
		tree_material.set_shader_parameter("snow_amount", accumulation)
	if _snow_multi == null:
		return
	for i in CAP_COUNT:
		var growth := smoothstep(_cap_threshold[i], _cap_threshold[i] + 0.155, accumulation)
		# Ultra-thin relief sheets blend into the conforming bough-snow shader
		# mask on the foliage — no detached round spheres on the Christmas tree.
		var g := maxf(growth, 0.00001)
		var spread := sqrt(g)
		var thickness := (g * g * 0.78 + g * 0.22) * 0.55
		var p := _cap_anchor[i] + _wind_offset_at(_cap_anchor[i]) + Vector3(0.0, -_cap_height[i] * thickness * 0.42, 0.0)
		var basis := Basis(
			_cap_tangent[i] * _cap_width[i] * spread,
			Vector3.UP * _cap_height[i] * thickness,
			-_cap_radial[i] * _cap_depth[i] * spread
		)
		_snow_multi.set_instance_transform(i, Transform3D(basis, p))


func _refresh_shed_particles(delta: float) -> void:
	if _shed_multi == null:
		return
	for i in SHED_COUNT:
		if not _shed_active[i]:
			continue
		_shed_age[i] += delta
		if _shed_age[i] >= _shed_life[i]:
			_shed_active[i] = false
			_shed_multi.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.00001), _shed_pos[i]))
			continue
		_shed_vel[i].y -= 0.62 * delta
		_shed_vel[i].x *= exp(-0.42 * delta)
		_shed_vel[i].z *= exp(-0.42 * delta)
		var flutter := sin(_shed_age[i] * 12.0 + float(i) * 1.9) * 0.016
		_shed_pos[i] += (_shed_vel[i] + Vector3(flutter, 0.0, flutter * 0.6)) * delta
		var life_t := _shed_age[i] / _shed_life[i]
		var s := _shed_size[i] * (1.0 - smoothstep(0.62, 1.0, life_t))
		# The pool shares the painted mesh's parent space, so positions already
		# follow the tree's yaw and the wobbling rig with no extra matrix math.
		_shed_multi.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, s, s)), _shed_pos[i]))
		var fade := 1.0 - smoothstep(0.78, 1.0, life_t)
		_shed_multi.set_instance_color(i, Color(0.94, 0.97, 1.0, fade))


func _refresh_shed_transforms() -> void:
	if _shed_multi == null:
		return
	for i in SHED_COUNT:
		_shed_multi.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.00001), _center + Vector3(0.0, 0.3, 0.0)))
		_shed_multi.set_instance_color(i, Color(0.93, 0.97, 1.0, 1.0))


func shake(side_bias: float = 0.0) -> void:
	if not is_instance_valid(tree_rig):
		return
	shake_count += 1
	var direction := 1.0 if side_bias >= 0.0 else -1.0
	# Kick the damped wobble + volume-preserving squash spring. Magnitudes are
	# deliberately small: this is a gentle holiday-tree shiver, not a collapse.
	wobble_velocity += Vector2(1.18 * direction, 0.62 - 0.22 * absf(side_bias))
	pulse_velocity -= 1.02
	var shed_now := _emit_shed()
	_refresh_snow_transforms()
	# Report the flakes released by THIS tap; shed_particles_emitted remains the
	# cumulative counter used by diagnostics and acceptance checks.
	tree_shaken.emit(shed_now, accumulation)


func _emit_shed() -> int:
	var prior := accumulation
	var visible_caps := int(clampf(round(prior * 1.15 * float(CAP_COUNT)), 0.0, float(CAP_COUNT)))
	accumulation = maxf(0.0, prior * 0.18)
	var wanted := int(clampf(14.0 + prior * 52.0, 14.0, float(SHED_COUNT)))
	var emitted := 0
	for i in SHED_COUNT:
		if emitted >= wanted:
			_shed_active[i] = false
			continue
		var anchor_index := 0
		if visible_caps > 0:
			anchor_index = (i * 7 + shake_count * 3 + _rng.randi_range(0, 2)) % visible_caps
			anchor_index = clampi(anchor_index, 0, CAP_COUNT - 1)
		var radial := _cap_radial[anchor_index]
		var tangent := _cap_tangent[anchor_index]
		var spread := _rng.randf_range(-0.017, 0.017)
		_shed_pos[i] = _cap_anchor[anchor_index] + radial * _rng.randf_range(0.001, 0.014) + tangent * spread + Vector3(0.0, 0.004, 0.0)
		_shed_vel[i] = radial * _rng.randf_range(0.035, 0.105) + tangent * _rng.randf_range(-0.045, 0.045) + Vector3(_rng.randf_range(-0.018, 0.018), _rng.randf_range(0.025, 0.105), _rng.randf_range(-0.014, 0.014))
		_shed_age[i] = 0.0
		_shed_life[i] = _rng.randf_range(0.80, 1.52)
		_shed_size[i] = _rng.randf_range(0.0070, 0.0130)
		_shed_active[i] = true
		emitted += 1
	shed_particles_emitted += emitted
	_last_percent = int(accumulation * 100.0)
	accumulation_changed.emit(accumulation)
	return emitted


func _step_elastic_pose(delta: float) -> void:
	if not is_instance_valid(tree_rig):
		return
	var wobble_acc := -wobble * WOBBLE_STIFFNESS - wobble_velocity * WOBBLE_DAMPING
	wobble_velocity += wobble_acc * delta
	wobble += wobble_velocity * delta
	var pulse_acc := -pulse * PULSE_STIFFNESS - pulse_velocity * PULSE_DAMPING
	pulse_velocity += pulse_acc * delta
	pulse += pulse_velocity * delta
	if wobble.length_squared() < 0.00000002 and wobble_velocity.length_squared() < 0.00000004:
		wobble = Vector2.ZERO
		wobble_velocity = Vector2.ZERO
	if absf(pulse) < 0.00005 and absf(pulse_velocity) < 0.0004:
		pulse = 0.0
		pulse_velocity = 0.0
	_apply_tree_pose()


func _apply_tree_pose() -> void:
	if not is_instance_valid(tree_rig):
		return
	tree_rig.rotation = Vector3(wobble.x, 0.0, wobble.y)
	tree_rig.scale = Vector3(base_scale * (1.0 + pulse * 0.46), base_scale * (1.0 + pulse), base_scale * (1.0 + pulse * 0.46))


func reset_snow(amount: float = 0.18, clear_wobble: bool = true) -> void:
	accumulation = clampf(amount, 0.0, 1.0)
	_last_percent = int(accumulation * 100.0)
	if clear_wobble:
		wobble = Vector2.ZERO
		wobble_velocity = Vector2.ZERO
		pulse = 0.0
		pulse_velocity = 0.0
		for i in SHED_COUNT:
			_shed_active[i] = false
		_refresh_shed_transforms()
		_apply_tree_pose()
	_refresh_snow_transforms()
	accumulation_changed.emit(accumulation)


func set_fairy_enabled(enabled: bool) -> void:
	fairy_enabled = enabled
	_refresh_light_colors()


func get_visible_cap_count() -> int:
	var count := 0
	for i in CAP_COUNT:
		if smoothstep(_cap_threshold[i], _cap_threshold[i] + 0.155, accumulation) > 0.04:
			count += 1
	return count


func get_active_shed_count() -> int:
	var count := 0
	for active in _shed_active:
		if active:
			count += 1
	return count


func get_wobble_degrees() -> float:
	return rad_to_deg(wobble.length())


func get_fairy_light_count() -> int:
	return LIGHT_COUNT if _glow_multi != null else 0


func get_halo_color(index: int) -> Color:
	return _halo_color[index] if index >= 0 and index < _halo_color.size() else Color.BLACK


func get_wind_offset_for_height(height: float) -> Vector3:
	return _wind_offset_at(Vector3(_center.x, height, _center.z))
