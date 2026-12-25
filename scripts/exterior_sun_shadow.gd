@tool
extends Node

## Real projected shadow mask for the drowned ruins exterior.
##
## Lightweight duplicates of the above-water masonry, foliage, kelp and the
## movable sailboat are flattened along the true sun direction (see the caster
## shader) and rasterized by a top-down orthographic camera into a 2048px
## coverage texture. The water shader samples it by world position, so the
## shadows on the tide are actual silhouettes of whatever protrudes above the
## surface: the chapel facade and its openings, trees, statue, kelp and boat.

const CASTER_SHADER := preload("res://shaders/exterior_sun_shadow_caster.gdshader")
const CASTER_LAYER_BIT := 64 # Layer 7, reserved for shadow-map duplicates.
const SHADOW_MAP_SIZE := 2048
## Full width/height of the square world-space capture in metres.
const SHADOW_EXTENT := 96.0
const SHADOW_CAMERA_HEIGHT := 40.0

var source_camera: Camera3D
var water_material: ShaderMaterial
var sun_light: DirectionalLight3D
var water_level := 1.72
var viewport: SubViewport
var shadow_camera: Camera3D
var casters_root: Node3D
var caster_material: ShaderMaterial
var casters: Array[Dictionary] = []
var _original_cull_mask := 0
var _slope := Vector2(-0.494, 0.791)


func setup(
	cam: Camera3D,
	water_mat: ShaderMaterial,
	sun: DirectionalLight3D,
	sources: Array[MeshInstance3D],
	level: float
) -> void:
	_clear_rig()
	source_camera = cam
	water_material = water_mat
	sun_light = sun
	water_level = level

	_original_cull_mask = cam.cull_mask
	cam.cull_mask = _original_cull_mask & ~CASTER_LAYER_BIT

	caster_material = ShaderMaterial.new()
	caster_material.shader = CASTER_SHADER
	caster_material.set_shader_parameter("water_level", water_level)

	viewport = SubViewport.new()
	viewport.name = "ExteriorSunShadowViewport"
	viewport.size = Vector2i(SHADOW_MAP_SIZE, SHADOW_MAP_SIZE)
	viewport.transparent_bg = true
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	viewport.own_world_3d = false
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)

	shadow_camera = Camera3D.new()
	shadow_camera.name = "SunProjectionCamera"
	shadow_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	shadow_camera.size = SHADOW_EXTENT
	shadow_camera.near = 0.1
	shadow_camera.far = 96.0
	shadow_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	shadow_camera.cull_mask = CASTER_LAYER_BIT
	viewport.add_child(shadow_camera)
	shadow_camera.look_at_from_position(Vector3(0.0, SHADOW_CAMERA_HEIGHT, 0.0), Vector3.ZERO, Vector3(0.0, 0.0, -1.0))
	shadow_camera.current = true

	casters_root = Node3D.new()
	casters_root.name = "ExteriorSunShadowCasters"
	add_child(casters_root)
	for src in sources:
		_add_caster(src, level)

	var shadow_matrix: Projection = shadow_camera.get_camera_projection() * Projection(shadow_camera.global_transform.affine_inverse())
	water_material.set_shader_parameter("sun_shadow_texture", viewport.get_texture())
	water_material.set_shader_parameter("sun_shadow_matrix", shadow_matrix)
	water_material.set_shader_parameter("sun_shadow_enabled", true)
	update_sun_direction(_resolve_sun_direction())
	set_process(true)


func _add_caster(src: MeshInstance3D, _level: float) -> void:
	if src == null or not is_instance_valid(src) or src.mesh == null:
		return
	var proxy := MeshInstance3D.new()
	proxy.name = "SunCaster_" + String(src.name)
	proxy.mesh = src.mesh
	proxy.layers = CASTER_LAYER_BIT
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	proxy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	proxy.extra_cull_margin = 4.0
	casters_root.add_child(proxy)
	proxy.global_transform = src.global_transform
	proxy.material_override = caster_material
	casters.append({"src": src, "node": proxy})


func _process(_delta: float) -> void:
	var changed := false
	for entry in casters:
		var src := entry["src"] as MeshInstance3D
		var node := entry["node"] as MeshInstance3D
		if src == null or not is_instance_valid(src) or node == null:
			continue
		if not node.global_transform.is_equal_approx(src.global_transform):
			node.global_transform = src.global_transform
			changed = true
		var visible_now := src.is_visible_in_tree()
		if node.visible != visible_now:
			node.visible = visible_now
			changed = true
	if changed and viewport != null and is_instance_valid(viewport):
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func update_sun_direction(dir_to_sun: Vector3) -> void:
	if caster_material == null:
		return
	var d := dir_to_sun.normalized()
	var safe_y := maxf(d.y, 0.05)
	_slope = Vector2(d.x / safe_y, d.z / safe_y)
	caster_material.set_shader_parameter("sun_slope", _slope)
	if viewport != null and is_instance_valid(viewport):
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _resolve_sun_direction() -> Vector3:
	if sun_light != null and is_instance_valid(sun_light):
		return sun_light.global_transform.basis.z.normalized()
	return Vector3(-0.361404, 0.731354, 0.578367).normalized()


func _clear_rig() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	casters.clear()
	if source_camera != null and is_instance_valid(source_camera):
		source_camera.cull_mask = _original_cull_mask
	if water_material != null:
		water_material.set_shader_parameter("sun_shadow_enabled", false)
	viewport = null
	shadow_camera = null
	casters_root = null
	caster_material = null


func _exit_tree() -> void:
	if source_camera != null and is_instance_valid(source_camera):
		source_camera.cull_mask = _original_cull_mask
	if water_material != null:
		water_material.set_shader_parameter("sun_shadow_enabled", false)
