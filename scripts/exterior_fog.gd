extends MeshInstance3D

## Depth-aware atmospheric post-process used by the exterior diorama.
## Height fog and RGB extinction are analytic; directional sunlight is a
## depth-silhouette march in the native pixel viewport. No fog bitmap, particle
## puff or full-cost 720p full-screen pass is required.
const FOG_SHADER := preload("res://shaders/exterior_height_fog.gdshader")
const SCATTER_SHADER := preload("res://shaders/exterior_light_scatter.gdshader")

@export var fog_density := 0.17
@export var height_falloff := 0.55
@export var ground_height := 1.10
@export var maximum_opacity := 0.91
@export var maximum_distance := 84.0
@export var channel_extinction := Vector3(1.46, 1.0, 0.74)
@export var fog_tint := Color("#29485d")
@export var sunlight_tint := Color("#ffb15a")
@export var shadow_tint := Color("#102536")
@export var sun_scatter := 0.30
@export var shaft_distance := 0.46

var _material: ShaderMaterial
var _scatter_material: ShaderMaterial
var _scatter: MeshInstance3D
var _time := 0.0
var _light: DirectionalLight3D
var _camera: Camera3D
var _sun_screen_uv := Vector2(-0.25, -0.12)
var debug_scatter := 0


func _ready() -> void:
	name = "ExteriorHeightFog"
	# Camera-space atmosphere belongs to the main image only, never the planar
	# water reflection or its screen reads would recurse into each other.
	layers = 4
	mesh = QuadMesh.new()
	(mesh as QuadMesh).size = Vector2(2.0, 2.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	# The atmosphere is a camera-space full-screen pass. Its mesh has no useful
	# world-space extent, so let Godot's frustum and occlusion culling see a
	# deliberately unbounded volume. Without this, certain orbit angles cull
	# BOTH passes and expose the raw un-fogged sea for a frame (or longer).
	custom_aabb = AABB(Vector3(-100000.0, -100000.0, -100000.0), Vector3(200000.0, 200000.0, 200000.0))
	ignore_occlusion_culling = true
	# Must run after the sail, foam and other animated 3D objects have posed.
	process_priority = 100
	_material = ShaderMaterial.new()
	_material.shader = FOG_SHADER
	# Transparent priority order: base mist < fog underlay (8) < ocean surface
	# (10) < foam flecks (12) < additive shafts (127). The height-fog colour
	# therefore lands beneath water, which applies the same RGB extinction in
	# its shader, and the warm shafts finally graze everything in front.
	_material.render_priority = 8
	material_override = _material
	_scatter = MeshInstance3D.new()
	_scatter.name = "DirectionalSunScatter"
	_scatter.layers = 4
	_scatter.mesh = mesh
	_scatter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scatter.extra_cull_margin = 16384.0
	_scatter.custom_aabb = custom_aabb
	_scatter.ignore_occlusion_culling = true
	_scatter.process_priority = 101
	_scatter_material = ShaderMaterial.new()
	_scatter_material.shader = SCATTER_SHADER
	_scatter_material.render_priority = 127
	_scatter.material_override = _scatter_material
	add_child(_scatter)
	_push_static_parameters()


func configure(camera: Camera3D, key_light: DirectionalLight3D) -> void:
	_camera = camera
	_light = key_light
	_update_projection()


func _push_static_parameters() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("fog_tint", fog_tint)
	_material.set_shader_parameter("sunlight_tint", sunlight_tint)
	_material.set_shader_parameter("shadow_tint", shadow_tint)
	_material.set_shader_parameter("fog_density", fog_density)
	_material.set_shader_parameter("height_falloff", height_falloff)
	_material.set_shader_parameter("ground_height", ground_height)
	_material.set_shader_parameter("maximum_opacity", maximum_opacity)
	_material.set_shader_parameter("maximum_distance", maximum_distance)
	_material.set_shader_parameter("channel_extinction", channel_extinction)
	_material.set_shader_parameter("sun_scatter", sun_scatter)
	_material.set_shader_parameter("shaft_distance", shaft_distance)
	if _scatter_material != null:
		_scatter_material.set_shader_parameter("sunlight_tint", sunlight_tint)
		_scatter_material.set_shader_parameter("sun_scatter", sun_scatter)
		_scatter_material.set_shader_parameter("shaft_distance", shaft_distance)
		_scatter_material.set_shader_parameter("fog_density", fog_density)
		_scatter_material.set_shader_parameter("height_falloff", height_falloff)
		_scatter_material.set_shader_parameter("ground_height", ground_height)
		_scatter_material.set_shader_parameter("maximum_distance", maximum_distance)
		_scatter_material.set_shader_parameter("maximum_opacity", maximum_opacity)
		_scatter_material.set_shader_parameter("debug_mode", debug_scatter)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_time += delta
	if _material == null:
		return
	_material.set_shader_parameter("volume_time", _time)
	_scatter_material.set_shader_parameter("volume_time", _time)
	_update_projection()


func _update_projection() -> void:
	if _material == null:
		return
	var viewport_camera := _camera
	if viewport_camera == null or not is_instance_valid(viewport_camera):
		viewport_camera = get_viewport().get_camera_3d()
	if viewport_camera == null:
		return
	var rect := get_viewport().get_visible_rect().size
	if rect.y > 0.0:
		_material.set_shader_parameter("aspect_ratio", rect.x / rect.y)
		_scatter_material.set_shader_parameter("aspect_ratio", rect.x / rect.y)
	var inverse_projection := viewport_camera.get_camera_projection().inverse()
	var inverse_view := viewport_camera.global_transform.affine_inverse()
	for pass_material in [_material, _scatter_material]:
		pass_material.set_shader_parameter("inverse_projection", inverse_projection)
		pass_material.set_shader_parameter("inverse_view", inverse_view)
	if _light != null and is_instance_valid(_light):
		# Directional lights travel along local -Z; local +Z points at the sun.
		var toward_sun := _light.global_transform.basis.z.normalized()
		var sun_point := viewport_camera.global_position + toward_sun * 80.0
		var projected := viewport_camera.unproject_position(sun_point)
		_sun_screen_uv = Vector2(projected.x / maxf(rect.x, 1.0), projected.y / maxf(rect.y, 1.0))
	_material.set_shader_parameter("sun_screen_uv", _sun_screen_uv)
	_scatter_material.set_shader_parameter("sun_screen_uv", _sun_screen_uv)


func get_debug_state() -> Dictionary:
	return {
		"time": _time,
		"sun_screen_uv": _sun_screen_uv,
		"density": fog_density,
		"opacity_cap": maximum_opacity,
		"extinction": channel_extinction,
	}
