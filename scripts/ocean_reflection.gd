extends Node

## A low-resolution planar mirror pass for the real ocean surface. The camera,
## lighting and opaque geometry are shared with the main World3D; only the
## water, foam and full-screen atmosphere are excluded with their layers.

const REFLECTION_SIZE := Vector2i(320, 180)
const REFLECTION_LAYER_MASK := 1

var _ocean: MeshInstance3D
var _viewport: SubViewport
var _mirror_camera: Camera3D
var _material: ShaderMaterial
var _last_transform := Transform3D()
var _last_size := -1.0
var _has_frame := false


func setup(ocean: MeshInstance3D) -> void:
	_ocean = ocean
	_material = ocean.get("_surface_material") as ShaderMaterial
	name = "PlanarReflectionRig"
	_viewport = SubViewport.new()
	_viewport.name = "WaterReflectionViewport"
	_viewport.size = REFLECTION_SIZE
	_viewport.transparent_bg = true
	_viewport.own_world_3d = false
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.use_taa = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	add_child(_viewport)
	_mirror_camera = Camera3D.new()
	_mirror_camera.name = "MirroredOrbitCamera"
	_mirror_camera.cull_mask = REFLECTION_LAYER_MASK
	_mirror_camera.near = 0.05
	_mirror_camera.far = 250.0
	_mirror_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_viewport.add_child(_mirror_camera)
	_mirror_camera.current = true
	if _material:
		_material.set_shader_parameter("reflection_texture", _viewport.get_texture())
		_material.set_shader_parameter("reflection_enabled", true)
	process_priority = 2


func _process(_delta: float) -> void:
	_sync_mirror()


func _sync_mirror() -> void:
	if _ocean == null or _material == null or _mirror_camera == null:
		return
	var source := _ocean.get_viewport().get_camera_3d()
	if source == null or not is_instance_valid(source):
		return
	var level: float = _ocean.get("water_level")
	var camera_transform := source.global_transform
	# Reflect the camera through y = level, then flip its local right column so
	# the virtual camera stays right-handed while viewing the mirror image.
	var reflected_basis := Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, -1.0, 0.0), Vector3(0.0, 0.0, 1.0)) * camera_transform.basis
	reflected_basis.x = -reflected_basis.x
	var reflected_origin := Vector3(camera_transform.origin.x, 2.0 * level - camera_transform.origin.y, camera_transform.origin.z)
	_mirror_camera.global_transform = Transform3D(reflected_basis, reflected_origin)
	_mirror_camera.projection = source.projection
	_mirror_camera.size = source.size
	_mirror_camera.frustum_offset = source.frustum_offset
	_mirror_camera.near = source.near
	_mirror_camera.far = source.far
	_mirror_camera.keep_aspect = source.keep_aspect
	var cam_project := _mirror_camera.get_camera_projection()
	var mirror_view := Projection(_mirror_camera.global_transform.affine_inverse())
	_material.set_shader_parameter("reflection_matrix", cam_project * mirror_view)
	_last_transform = camera_transform
	_last_size = source.size
	_has_frame = true
	# A stationary diorama still gets animated boat reflections; the 320×180
	# pass is deliberately rendered every frame rather than freezing stale foam.
	if _viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _exit_tree() -> void:
	if _material:
		_material.set_shader_parameter("reflection_enabled", false)
