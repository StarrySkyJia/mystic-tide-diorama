extends MeshInstance3D

## Raised, translucent cut-water mantle around the exterior ruins.  The sea
## plane stays endless; this mesh gives the foreground tide a readable depth.
## Its top repeats the full-sea noise palette and its skirt descends below the
## architectural bases so drowned masonry shows through the water column.

const TIDE_SHADER := preload("res://shaders/exterior_tide_volume.gdshader")
const SEGMENTS := 128

var surface_level := 1.72
var floor_level := -1.68
var center_xz := Vector2(-0.40, 0.0)
var tide_radii := Vector2(10.0, 8.2)
var top_opacity := 0.52

var _material: ShaderMaterial
var _built_levels := Vector2.ZERO
var _built_center := Vector2.INF
var _built_radii := Vector2.ZERO


func _ready() -> void:
	name = "ExteriorTideVolume"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material = ShaderMaterial.new()
	_material.shader = TIDE_SHADER
	# After fog(8), sea(10), drowned stone(11) and wake foam(12). Additive
	# light shafts at 127 still skim over the finished water volume.
	_material.render_priority = 13
	material_override = _material
	_build_volume()


func _build_volume() -> void:
	var height := maxf(surface_level - floor_level, 0.05)
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 1.0
	cylinder.bottom_radius = 1.0
	cylinder.height = 1.0
	cylinder.radial_segments = SEGMENTS
	cylinder.rings = 1
	cylinder.cap_top = true
	cylinder.cap_bottom = false
	mesh = cylinder
	position = Vector3(center_xz.x, (surface_level + floor_level) * 0.5, center_xz.y)
	scale = Vector3(tide_radii.x, height, tide_radii.y)
	_built_levels = Vector2(surface_level, floor_level)
	_built_center = center_xz
	_built_radii = tide_radii
	if _material == null:
		return
	_material.set_shader_parameter("surface_level", surface_level)
	_material.set_shader_parameter("floor_level", floor_level)
	_material.set_shader_parameter("center_xz", center_xz)
	_material.set_shader_parameter("tide_radii", tide_radii)
	_material.set_shader_parameter("top_opacity", top_opacity)


func set_ocean_time(value: float) -> void:
	if _material:
		_material.set_shader_parameter("ocean_time", value)


func sync_from_water(water: Object) -> void:
	if _material == null or water == null:
		return
	var surface := water.get("_surface_material") as ShaderMaterial
	if surface == null:
		return
	for parameter in ["shallow_color", "deep_color", "wave_noise", "pixel_cells", "tide_shift", "foam_amount", "sparkle_amount"]:
		_material.set_shader_parameter(parameter, surface.get_shader_parameter(parameter))


func get_depth() -> float:
	return surface_level - floor_level
