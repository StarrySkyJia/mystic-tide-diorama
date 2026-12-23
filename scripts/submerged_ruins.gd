extends Node3D

## The drowned foundation is genuine geometry below the waterline. It sits on
## layer 4 so the main camera sees it through the translucent tide volume,
## while the mirror camera (layer 1) does not duplicate it in reflection.
## Drawn after the painted sea, then filtered by the translucent column.

const RUIN_SHADER := preload("res://shaders/submerged_ruins.gdshader")
const RUIN_LAYER := 1 << 3

var water_level := 1.10
var _materials: Array[ShaderMaterial] = []
var _masonry: ShaderMaterial
var _cap: ShaderMaterial
var _rubble: ShaderMaterial
var _window: ShaderMaterial


func _ready() -> void:
	_build_materials()
	_build_foundation()
	_build_buttresses()
	_build_lancets()
	_build_fallen_stones()


func _material(color: Color, lit: Color, masonry: float, caustics: float, glow: float = 0.0) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = RUIN_SHADER
	# After the endless surface (10) so this stone remains the material seen
	# through the translucent raised tide volume (13), before its cool veil.
	material.render_priority = 11
	material.set_shader_parameter("stone_color", color)
	material.set_shader_parameter("lit_color", lit)
	material.set_shader_parameter("water_level", water_level)
	material.set_shader_parameter("masonry_strength", masonry)
	material.set_shader_parameter("caustic_strength", caustics)
	material.set_shader_parameter("glow_strength", glow)
	_materials.append(material)
	return material


func _build_materials() -> void:
	# Warm limestone under cool turquoise water reads as a distinct submerged
	# structure instead of another blue shape camouflaged by the sea.
	_masonry = _material(Color("#d9a35b"), Color("#ffe6a8"), 0.82, 0.34, 0.05)
	_cap = _material(Color("#efbd76"), Color("#fff0bd"), 0.62, 0.40, 0.07)
	_rubble = _material(Color("#b98d62"), Color("#f5d9a1"), 0.24, 0.38, 0.03)
	_window = _material(Color("#182a35"), Color("#476d78"), 0.0, 0.0, 0.18)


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
	instance.layers = RUIN_LAYER
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance


func set_ocean_time(value: float) -> void:
	for material in _materials:
		material.set_shader_parameter("ocean_time", value)
