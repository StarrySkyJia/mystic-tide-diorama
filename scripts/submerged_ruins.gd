extends Node3D

## Opaque drowned masonry below the waterline.  It renders before the sea just
## like the floated church, so the full-sea pass filters both through the same
## water.  The shader cuts real courses and bevels from world-space normals.

const RUIN_SHADER := preload("res://shaders/submerged_ruins.gdshader")
const RUIN_LAYER := 1 << 3
const DEFAULT_SHALLOW := Color("39bfc9")
const DEFAULT_DEEP := Color("1b61a2")
const DEFAULT_CAUSTIC := Color("#f2d99b")
const DEFAULT_MOSS := Color("#58774e")
const DEFAULT_MORTAR := Color("#182938")

var water_level := 1.10
var _materials: Array[ShaderMaterial] = []
var _masonry: ShaderMaterial
var _cap: ShaderMaterial
var _rubble: ShaderMaterial
var _window: ShaderMaterial
var _grades: Array[Dictionary] = []


func _ready() -> void:
	_build_materials()
	_build_foundation()
	_build_buttresses()
	_build_lancets()
	_build_fallen_stones()


func _material(color: Color, lit: Color, masonry: float, caustics: float, glow: float = 0.0) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = RUIN_SHADER
	# Opaque geometry: the endless sea samples this in SCREEN_TEXTURE.
	material.render_priority = 0
	material.set_shader_parameter("stone_color", color)
	material.set_shader_parameter("lit_color", lit)
	material.set_shader_parameter("water_level", water_level)
	material.set_shader_parameter("masonry_strength", masonry)
	material.set_shader_parameter("caustic_strength", caustics)
	material.set_shader_parameter("glow_strength", glow)
	_materials.append(material)
	_grades.append({"material": material, "stone": color, "lit": lit})
	return material


func _build_materials() -> void:
	# Weathered limestone and slate: cool, wet lower courses, paler worn caps
	# with olive moss, and deep lancets with a faint marine-glass glow.  Seawater
	# adds the cyan cast in the ocean pass, so the stone itself keeps its warmth.
	_masonry = _material(Color("#283249"), Color("#f2d294"), 0.80, 0.34, 0.045)
	_cap = _material(Color("#36455b"), Color("#ffe1a3"), 0.72, 0.44, 0.05)
	_rubble = _material(Color("#283247"), Color("#c4b696"), 0.68, 0.28, 0.02)
	_window = _material(Color("#141c35"), Color("#ffd58b"), 0.40, 0.12, 0.20)
	_apply_palette(DEFAULT_SHALLOW, DEFAULT_DEEP)


func _build_foundation() -> void:
	# The upper face meets the lowest roots of the imported facade. The broad
	# courses below it remain completely submerged and are visible in depth.
	_add_box("DeepFooting", Vector3(4.18, 0.62, 8.36), Vector3(-2.18, -0.95, 0.0), _masonry)
	_add_box("DrownedNave", Vector3(3.64, 1.62, 7.92), Vector3(-2.20, 0.09, 0.0), _masonry)
	_add_box("WeatheredTopCourse", Vector3(3.86, 0.18, 8.10), Vector3(-2.18, 0.955, 0.0), _cap)
	# Stepped eastern end and low crypt apse, both under the ripple line.
	_add_box("CryptApse", Vector3(2.70, 1.42, 1.18), Vector3(-2.12, -0.20, 4.29), _masonry)
	_add_box("ApseRoofCourse", Vector3(2.94, 0.18, 1.28), Vector3(-2.12, 0.55, 4.25), _cap)
	_add_box("ApseFooting", Vector3(3.12, 0.52, 1.34), Vector3(-2.10, -0.91, 4.25), _rubble)
	_add_box("ButtressStringCourse", Vector3(0.10, 0.22, 7.84), Vector3(-0.31, 0.55, 0.0), _cap)
	# The eastern gallery projects into clearer water. Unlike a reflection, its
	# low chapels, buttresses and little tower have real depth below the swells.
	_add_box("DrownedGallery", Vector3(1.05, 1.22, 2.42), Vector3(0.05, 0.027, 1.20), _masonry)
	_add_box("GalleryRoof", Vector3(1.17, 0.16, 2.56), Vector3(0.05, 0.69, 1.20), _cap)
	_add_box("GalleryFooting", Vector3(1.18, 0.38, 2.58), Vector3(0.065, -0.47, 1.20), _rubble)
	_add_box("DrownedSacristy", Vector3(0.58, 1.10, 0.66), Vector3(1.02, -0.05, 1.94), _masonry)
	_add_box("SacristyCap", Vector3(0.70, 0.16, 0.78), Vector3(1.02, 0.545, 1.94), _cap)
	_add_box("SacristyFooting", Vector3(0.72, 0.34, 0.80), Vector3(1.02, -0.49, 1.94), _rubble)
	for index in range(3):
		var pilaster_z := 0.18 + float(index) * 1.02
		_add_box("GalleryButtress%d" % index, Vector3(0.22, 1.06, 0.26), Vector3(0.59, 0.02, pilaster_z), _cap)
		_add_box("GalleryButtressFoot%d" % index, Vector3(0.31, 0.28, 0.36), Vector3(0.61, -0.46, pilaster_z), _rubble)
	for index in range(2):
		var window_z := 0.69 + float(index) * 1.02
		_add_box("GalleryLancet%d" % index, Vector3(0.062, 0.68, 0.44), Vector3(0.557, 0.04, window_z), _window)
		_add_box("GalleryArchLower%d" % index, Vector3(0.068, 0.16, 0.36), Vector3(0.557, 0.46, window_z), _window)
		_add_box("GalleryArchUpper%d" % index, Vector3(0.07, 0.14, 0.24), Vector3(0.557, 0.55, window_z), _window)
		_add_box("GalleryArchApex%d" % index, Vector3(0.068, 0.08, 0.11), Vector3(0.557, 0.618, window_z), _window)
		_add_box("GallerySill%d" % index, Vector3(0.12, 0.07, 0.55), Vector3(0.58, -0.33, window_z), _cap)
		_add_box("GalleryMullion%d" % index, Vector3(0.078, 0.58, 0.045), Vector3(0.574, 0.035, window_z), _rubble)
	# Narrow lancet in the side of the little submerged tower.
	_add_box("SacristyLancet", Vector3(0.062, 0.56, 0.29), Vector3(1.317, -0.08, 1.94), _window)
	_add_box("SacristyArch", Vector3(0.068, 0.13, 0.19), Vector3(1.317, 0.25, 1.94), _window)
	_add_box("SacristySill", Vector3(0.11, 0.065, 0.39), Vector3(1.34, -0.37, 1.94), _cap)


func _build_buttresses() -> void:
	var positions: Array[float] = [-3.18, -1.58, 0.0, 1.58, 3.18]
	for index in range(positions.size()):
		var z: float = positions[index]
		var shoulder := 1.0 - absf(z) * 0.035
		_add_box("SunkenButtress%d" % index, Vector3(0.54, 1.77, 0.62), Vector3(-0.31, -0.01, z), _masonry)
		_add_box("ButtressFoot%d" % index, Vector3(0.72, 0.37, 0.78), Vector3(-0.26, -0.81, z), _cap)
		_add_box("ButtressCoping%d" % index, Vector3(0.64, 0.16, 0.70), Vector3(-0.31, 0.76 * shoulder, z), _cap)
		# A dark tide stain is painted into geometry rather than the water.
		_add_box("TideBand%d" % index, Vector3(0.568, 0.22, 0.65), Vector3(-0.31, 0.24, z), _rubble)


func _build_lancets() -> void:
	var positions: Array[float] = [-2.38, -0.79, 0.79, 2.38]
	for index in range(positions.size()):
		var z: float = positions[index]
		var x := -0.373
		# Stepped pointed arch made of dark recessed glass; each tier narrows.
		_add_box("CryptLancet%d" % index, Vector3(0.075, 0.97, 0.65), Vector3(x, -0.04, z), _window)
		_add_box("LancetArchLower%d" % index, Vector3(0.084, 0.17, 0.53), Vector3(x, 0.525, z), _window)
		_add_box("LancetArchUpper%d" % index, Vector3(0.088, 0.15, 0.35), Vector3(x, 0.675, z), _window)
		_add_box("LancetArchApex%d" % index, Vector3(0.086, 0.12, 0.16), Vector3(x, 0.796, z), _window)
		# Small projecting sill and mullion catch the filtered light.
		_add_box("LancetSill%d" % index, Vector3(0.15, 0.095, 0.80), Vector3(-0.33, -0.555, z), _cap)
		_add_box("LancetMullion%d" % index, Vector3(0.10, 0.86, 0.065), Vector3(x - 0.018, -0.055, z), _rubble)
		_add_box("LancetTransom%d" % index, Vector3(0.10, 0.055, 0.59), Vector3(x - 0.018, 0.075, z), _rubble)


func _build_fallen_stones() -> void:
	var pieces := [
		[Vector3(1.07, 0.34, 0.70), Vector3(1.30, -0.28, 1.16), 0.22],
		[Vector3(0.68, 0.49, 0.57), Vector3(2.05, -0.22, 2.03), -0.36],
		[Vector3(0.47, 0.31, 0.84), Vector3(0.87, -0.47, 2.82), 0.11],
		[Vector3(0.63, 0.26, 0.48), Vector3(2.35, -0.57, 0.82), -0.20],
		[Vector3(0.78, 0.35, 0.62), Vector3(0.83, -0.49, -1.86), 0.28],
		[Vector3(0.49, 0.61, 0.51), Vector3(1.67, -0.46, -2.48), -0.14],
		[Vector3(0.88, 0.25, 0.50), Vector3(2.36, -0.62, -0.42), 0.38],
	]
	for index in range(pieces.size()):
		var piece: Array = pieces[index]
		var stone := _add_box("FallenCourse%d" % index, piece[0], piece[1], _rubble if index % 2 == 0 else _masonry)
		stone.rotation.y = float(piece[2])
	# Two broken pillars in the flooded court, cut at different heights.
	_add_box("BrokenColumnFoot", Vector3(0.54, 0.76, 0.54), Vector3(1.31, -0.42, -0.64), _cap)
	_add_box("BrokenColumnDrum", Vector3(0.49, 0.21, 0.49), Vector3(1.36, -0.02, -0.59), _masonry).rotation.y = 0.16
	_add_box("BrokenColumnBaseLeft", Vector3(0.70, 0.24, 0.70), Vector3(1.31, -0.83, -0.64), _rubble)
	_add_box("LowColumnFoot", Vector3(0.58, 0.43, 0.58), Vector3(2.44, -0.40, 1.62), _cap)
	_add_box("LowColumnBase", Vector3(0.76, 0.22, 0.76), Vector3(2.44, -0.69, 1.62), _rubble)


func _add_box(label: String, size: Vector3, position: Vector3, material: ShaderMaterial) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance


func set_ocean_time(value: float) -> void:
	for material in _materials:
		material.set_shader_parameter("ocean_time", value)


## Sea-glass stone follows the same two live colors as the sea.  Rotating the
## masonry's cool hue by the palette's offset keeps every course, joint and
## cap's relative value intact: red gives wine/rose masonry, amber sandstone,
## blue-cyan moonstone.  The default pair reproduces the original art exactly.
func set_sea_palette(shallow: Color, deep: Color) -> void:
	_apply_palette(shallow, deep)


func _apply_palette(shallow: Color, deep: Color) -> void:
	if _grades.is_empty():
		return
	var is_default := shallow.is_equal_approx(DEFAULT_SHALLOW) and deep.is_equal_approx(DEFAULT_DEEP)
	var hue_offset := 0.0
	var saturation_scale := 1.0
	var value_scale := 1.0
	if not is_default:
		var anchor := shallow.lerp(deep, 0.25)
		var default_anchor := DEFAULT_SHALLOW.lerp(DEFAULT_DEEP, 0.25)
		if anchor.s < 0.025:
			# Near-neutral water gives silvered, pearl-washed masonry rather
			# than an arbitrary hue picked from a gray pixel.
			saturation_scale = 0.14
			value_scale = clampf(anchor.v / default_anchor.v, 0.86, 1.16)
		else:
			hue_offset = fposmod(anchor.h - default_anchor.h + 0.5, 1.0) - 0.5
			saturation_scale = clampf(anchor.s / default_anchor.s, 0.68, 1.12)
			value_scale = clampf(anchor.v / default_anchor.v, 0.88, 1.14)
	for grade in _grades:
		var material := grade["material"] as ShaderMaterial
		if is_default:
			material.set_shader_parameter("stone_color", grade["stone"])
			material.set_shader_parameter("lit_color", grade["lit"])
		else:
			material.set_shader_parameter("stone_color", _grade_color(grade["stone"], hue_offset, saturation_scale, value_scale))
			material.set_shader_parameter("lit_color", _grade_color(grade["lit"], hue_offset, saturation_scale, value_scale))
	if is_default:
		_apply_lighting(DEFAULT_CAUSTIC, DEFAULT_MOSS, DEFAULT_MORTAR)
	else:
		var light := shallow.lerp(Color.WHITE, 0.52)
		var caustic := light.lerp(Color("#ffe0a0"), 0.32) * Color(0.68, 0.68, 0.68, 1.0)
		var drift := deep.lerp(shallow, 0.34)
		var moss := Color(drift.r * 0.72, drift.g * 0.68, drift.b * 0.76, 1.0)
		var mortar := light.lerp(deep, 0.56) * Color(0.48, 0.48, 0.48, 1.0)
		_apply_lighting(caustic, moss, mortar)


func _grade_color(source: Color, hue_offset: float, saturation_scale: float, value_scale: float) -> Color:
	var hue := fposmod(source.h + hue_offset, 1.0)
	var saturation := clampf(source.s * saturation_scale, 0.0, 1.0)
	var value := clampf(source.v * value_scale, 0.0, 1.0)
	return Color.from_hsv(hue, saturation, value, 1.0)


func _apply_lighting(caustic: Color, moss: Color, mortar: Color) -> void:
	for material in _materials:
		material.set_shader_parameter("caustic_color", caustic)
		material.set_shader_parameter("moss_color", moss)
		material.set_shader_parameter("mortar_color", mortar)
