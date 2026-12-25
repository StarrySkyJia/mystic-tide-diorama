@tool
extends Node

## Planar water reflection rig for the flooded abyssal temple.
##
## A mirrored Camera3D renders lightweight reflection-only proxies of every
## mesh that pierces the tide line into a transparent SubViewport (layer 16).
## The water shader samples that texture through the mirror camera projection
## and adds lattice-snapped wave wobble. Proxies never cast shadows and are
## removed from the main camera's cull mask so the real scene is untouched.

const PROXY_LAYER_BIT := 32768 # VisualInstance3D layer 16 (1 << 15)
const PROXY_SHADER := preload("res://shaders/undersea_reflection_proxy.gdshader")
const REFLECTION_SCALE := 0.75

var source_camera: Camera3D
var water_material: ShaderMaterial
var sun_light: DirectionalLight3D
var viewport: SubViewport
var mirror_camera: Camera3D
var proxies_root: Node3D
var water_level := 2.02
var proxies: Array[Dictionary] = []

var _original_cull_mask := 0


func setup(
	cam: Camera3D,
	water_mat: ShaderMaterial,
	sun: DirectionalLight3D,
	sources: Array[MeshInstance3D],
	level: float,
	scale_factor: float = REFLECTION_SCALE
) -> void:
	_clear_rig()
	source_camera = cam
	water_material = water_mat
	sun_light = sun
	water_level = level

	_original_cull_mask = cam.cull_mask
	cam.cull_mask = _original_cull_mask & ~PROXY_LAYER_BIT

	viewport = SubViewport.new()
	viewport.name = "UnderseaReflectionViewport"
	var target_size := Vector2i(480, 270)
	if not Engine.is_editor_hint() and get_viewport() != null:
		var vp_size := get_viewport().get_visible_rect().size
		if vp_size.x > 0.0 and vp_size.y > 0.0:
			target_size = Vector2i(maxi(64, int(round(vp_size.x * scale_factor))), maxi(36, int(round(vp_size.y * scale_factor))))
	viewport.size = target_size
	viewport.transparent_bg = true
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	viewport.own_world_3d = false
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if Engine.is_editor_hint() else SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	mirror_camera = Camera3D.new()
	mirror_camera.name = "MirroredCamera"
	mirror_camera.cull_mask = PROXY_LAYER_BIT
	mirror_camera.near = 0.05
	mirror_camera.far = 120.0
	mirror_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	viewport.add_child(mirror_camera)
	mirror_camera.current = true

	proxies_root = Node3D.new()
	proxies_root.name = "UnderseaReflectionProxies"
	add_child(proxies_root)

	for src in sources:
		_add_proxy(src, water_level)

	water_material.set_shader_parameter("reflection_texture", viewport.get_texture())
	water_material.set_shader_parameter("reflection_enabled", true)
	set_process(true)
	_update_mirror()


func _add_proxy(src: MeshInstance3D, level: float) -> void:
	if src == null or not is_instance_valid(src) or src.mesh == null:
		return
	var proxy := MeshInstance3D.new()
	proxy.name = "Proxy_" + String(src.name)
	proxy.mesh = src.mesh
	proxy.layers = PROXY_LAYER_BIT
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	proxy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	proxy.extra_cull_margin = 1.5
	proxies_root.add_child(proxy)
	proxy.global_transform = src.global_transform

	for surface in range(src.mesh.get_surface_count()):
		var base := src.get_active_material(surface) as StandardMaterial3D
		var pm := ShaderMaterial.new()
		pm.shader = PROXY_SHADER
		if base != null:
			if base.albedo_texture != null:
				pm.set_shader_parameter("albedo_texture", base.albedo_texture)
			pm.set_shader_parameter("albedo_color", base.albedo_color)
			pm.set_shader_parameter("use_vertex_color", base.vertex_color_use_as_albedo)
			if base.emission_enabled:
				pm.set_shader_parameter("emission_color", base.emission)
				pm.set_shader_parameter("emission_energy", base.emission_energy_multiplier)
		pm.set_shader_parameter("river_level", level)
		if sun_light != null:
			pm.set_shader_parameter("sun_direction", sun_light.global_transform.basis.z.normalized())
		proxy.set_surface_override_material(surface, pm)

	proxies.append({"src": src, "node": proxy, "materials": _proxy_materials(proxy)})


func _proxy_materials(proxy: MeshInstance3D) -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial] = []
	for surface in range(proxy.get_surface_override_material_count()):
		var mat := proxy.get_surface_override_material(surface) as ShaderMaterial
		if mat != null:
			result.append(mat)
	return result


func _clear_rig() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	proxies.clear()
	if source_camera != null and is_instance_valid(source_camera):
		source_camera.cull_mask = _original_cull_mask
	if water_material != null:
		water_material.set_shader_parameter("reflection_enabled", false)
	viewport = null
	mirror_camera = null
	proxies_root = null


func _exit_tree() -> void:
	if source_camera != null and is_instance_valid(source_camera):
		source_camera.cull_mask = _original_cull_mask
	if water_material != null:
		water_material.set_shader_parameter("reflection_enabled", false)


func _process(_delta: float) -> void:
	_update_mirror()


func _update_mirror() -> void:
	if source_camera == null or not is_instance_valid(source_camera):
		return
	if mirror_camera == null or water_material == null:
		return

	var sun_world := Vector3(0.903, 0.391, -0.159).normalized()
	if sun_light != null and is_instance_valid(sun_light):
		sun_world = sun_light.global_transform.basis.z.normalized()

	for entry in proxies:
		var src := entry["src"] as MeshInstance3D
		var node := entry["node"] as MeshInstance3D
		if src == null or not is_instance_valid(src) or node == null:
			continue
		node.global_transform = src.global_transform
		node.visible = src.is_visible_in_tree()
		for pm in entry["materials"] as Array:
			(pm as ShaderMaterial).set_shader_parameter("sun_direction", sun_world)
			(pm as ShaderMaterial).set_shader_parameter("river_level", water_level)

	var ct := source_camera.global_transform
	var ro := Vector3(ct.origin.x, 2.0 * water_level - ct.origin.y, ct.origin.z)
	var f := -ct.basis.z.normalized()
	var fwd_m := Vector3(f.x, -f.y, f.z).normalized()
	mirror_camera.global_transform = Transform3D(Basis(), ro).looking_at(ro + fwd_m, Vector3.UP)
	mirror_camera.projection = source_camera.projection
	mirror_camera.size = source_camera.size
	mirror_camera.fov = source_camera.fov
	mirror_camera.near = maxf(0.05, source_camera.near)
	mirror_camera.far = source_camera.far
	mirror_camera.keep_aspect = source_camera.keep_aspect

	var proj := mirror_camera.get_camera_projection() * Projection(mirror_camera.global_transform.affine_inverse())
	water_material.set_shader_parameter("reflection_matrix", proj)
	water_material.set_shader_parameter("sun_direction", sun_world)
	water_material.set_shader_parameter("sun_direction_view", (ct.basis.inverse() * sun_world).normalized())
