class_name YuleSnowfall
extends MultiMeshInstance3D

## Round, softly feathered snowflakes drifting around the diorama.
## A single MultiMesh keeps the whole storm to one draw call; one tiny radial
## alpha texture (generated once at runtime) makes every billboard circular.

const FLAKE_COUNT := 460
const DOMAIN_MIN_X := -1.85
const DOMAIN_MAX_X := 1.95
const DOMAIN_MIN_Y := -0.18
const DOMAIN_MAX_Y := 1.92
const DOMAIN_MIN_Z := -0.48
const DOMAIN_MAX_Z := 1.98
const RNG_SEED := 20261224

var falling := true
var flake_texture: ImageTexture
var _x := PackedFloat32Array()
var _y := PackedFloat32Array()
var _z := PackedFloat32Array()
var _fall_speed := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _size := PackedFloat32Array()
var _sway_amplitude := PackedFloat32Array()
var _time := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "Yule_FallingSnow"
	add_to_group("yule_snowfall")
	_rng.seed = RNG_SEED
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var flake_material := StandardMaterial3D.new()
	flake_material.resource_name = "Yule | Round snowflake sprite"
	flake_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flake_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flake_material.billboard_keep_scale = true
	flake_material.vertex_color_use_as_albedo = true
	flake_material.disable_receive_shadows = true
	flake_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	flake_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake_material.albedo_color = Color(0.93, 0.97, 1.0, 1.0)
	flake_texture = _make_round_flake_texture()
	flake_material.albedo_texture = flake_texture
	flake_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	quad.material = flake_material
	mm.mesh = quad
	mm.instance_count = FLAKE_COUNT
	multimesh = mm
	for key in ["_x", "_y", "_z", "_fall_speed", "_phase", "_size", "_sway_amplitude"]:
		var array: PackedFloat32Array = get(key)
		array.resize(FLAKE_COUNT)
		set(key, array)
	for i in FLAKE_COUNT:
		_x[i] = _rng.randf_range(DOMAIN_MIN_X, DOMAIN_MAX_X)
		_y[i] = _rng.randf_range(DOMAIN_MIN_Y, DOMAIN_MAX_Y)
		_z[i] = _rng.randf_range(DOMAIN_MIN_Z, DOMAIN_MAX_Z)
		_fall_speed[i] = _rng.randf_range(0.095, 0.285)
		_phase[i] = _rng.randf_range(0.0, TAU)
		_size[i] = _rng.randf_range(0.010, 0.027)
		_sway_amplitude[i] = _rng.randf_range(0.035, 0.13)
		# Cool snow with occasional warm, lantern-lit pale gold flakes.
		var warm := _rng.randf()
		var tint := Color(0.86, 0.93, 1.0).lerp(Color(1.0, 0.88, 0.68), 0.32 * warm)
		mm.set_instance_color(i, tint)
	custom_aabb = AABB(
		Vector3(DOMAIN_MIN_X - 0.22, DOMAIN_MIN_Y - 0.05, DOMAIN_MIN_Z - 0.1),
		Vector3(DOMAIN_MAX_X - DOMAIN_MIN_X + 0.44, DOMAIN_MAX_Y - DOMAIN_MIN_Y + 0.1, DOMAIN_MAX_Z - DOMAIN_MIN_Z + 0.2)
	)
	_update_instance_transforms()


func _make_round_flake_texture() -> ImageTexture:
	# 64² RGBA radial dot: opaque frosted core, antialiased curved rim. The
	# square QuadMesh never shows corners because alpha reaches zero before it.
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var ny := (float(y) + 0.5) / float(size) * 2.0 - 1.0
		for x in size:
			var nx := (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var radius := sqrt(nx * nx + ny * ny)
			var alpha := smoothstep(0.96, 0.54, radius)
			# A subtle pearly highlight at the upper-left sells a round flake.
			var sheen := 1.0 - 0.14 * sqrt((nx + 0.28) * (nx + 0.28) + (ny + 0.28) * (ny + 0.28))
			image.set_pixel(x, y, Color(sheen, sheen, 1.0, alpha))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _process(delta: float) -> void:
	if falling:
		tick(delta)


func tick(delta: float) -> void:
	if multimesh == null:
		return
	var dt := clampf(delta, 0.0, 0.1)
	_time += dt
	for i in FLAKE_COUNT:
		var phase := _phase[i]
		var sway := sin(_time * (0.72 + _fall_speed[i] * 2.1) + phase)
		var cross_sway := cos(_time * 0.61 + phase * 1.73)
		_x[i] += (0.050 + sway * _sway_amplitude[i]) * dt
		_z[i] += (0.012 + cross_sway * _sway_amplitude[i] * 0.38) * dt
		_y[i] -= _fall_speed[i] * dt
		if _y[i] < DOMAIN_MIN_Y:
			_y[i] += DOMAIN_MAX_Y - DOMAIN_MIN_Y
		if _x[i] > DOMAIN_MAX_X:
			_x[i] -= DOMAIN_MAX_X - DOMAIN_MIN_X
		if _z[i] > DOMAIN_MAX_Z:
			_z[i] -= DOMAIN_MAX_Z - DOMAIN_MIN_Z
	_update_instance_transforms()


func _update_instance_transforms() -> void:
	var mm := multimesh
	if mm == null:
		return
	for i in FLAKE_COUNT:
		var s := _size[i]
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(_x[i], _y[i], _z[i])))


func get_flake_position(index: int) -> Vector3:
	return Vector3(_x[index], _y[index], _z[index])


func get_flake_count() -> int:
	return FLAKE_COUNT
