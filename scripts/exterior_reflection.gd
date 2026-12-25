@tool
extends Node

## Planar tide reflection for the drowned ruins exterior.
##
## A mirrored orthographic camera renders lightweight reflection-only proxies
## of every mesh that rises above the tide line into a transparent SubViewport
## (layer 16). Proxies clip submerged fragments and are excluded from the main
## camera. The exterior water shader samples the texture through the mirror
## projection and adds lattice-snapped wave wobble.

const PROXY_LAYER_BIT := 32768 # VisualInstance3D layer 16 (1 << 15)
const PROXY_SHADER := preload("res://shaders/exterior_reflection_proxy.gdshader")
const REFLECTION_SCALE := 0.75
const PROXY_GAIN := 0.95

var source_camera: Camera3D
var water_material: ShaderMaterial
var sun_light: DirectionalLight3D
var viewport: SubViewport
var mirror_camera: Camera3D
var proxies_root: Node3D
var water_level := 1.72
var proxies: Array[Dictionary] = []

var _original_cull_mask := 0
var _reflection_fade_enabled := false
var _reflection_fade_start := 0.0
var _reflection_fade_length := 0.0
var _reflection_fade_turbidity_scale := 0.0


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
	_read_fade_settings()

	_original_cull_mask = cam.cull_mask
	cam.cull_mask = _original_cull_mask & ~PROXY_LAYER_BIT

	viewport = SubViewport.new()
	viewport.name = "ExteriorReflectionViewport"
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
	mirror_camera.name = "MirroredExteriorCamera"
	mirror_camera.cull_mask = PROXY_LAYER_BIT
	mirror_camera.near = 0.05
	mirror_camera.far = 220.0
	mirror_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	viewport.add_child(mirror_camera)
	mirror_camera.current = true

	proxies_root = Node3D.new()
	proxies_root.name = "ExteriorReflectionProxies"
	add_child(proxies_root)

	for src in sources:
		_add_proxy(src, water_level)

	water_material.set_shader_parameter("ext_reflection_texture", viewport.get_texture())
	water_material.set_shader_parameter("ext_reflection_enabled", true)
	set_process(true)
	_update_mirror()


func _read_fade_settings() -> void:
	_reflection_fade_enabled = false
	_reflection_fade_start = 0.0
	_reflection_fade_length = 0.0
	_reflection_fade_turbidity_scale = 0.0
	if water_material == null or water_material.shader == null:
		return
	# Older water shaders do not declare these uniforms; they keep the original
	# opaque mirror mask. The diorama opts in by exposing the three parameters.
	if not water_material.shader.code.contains("ext_reflection_fade_length"):
		return
	_reflection_fade_length = float(water_material.get_shader_parameter("ext_reflection_fade_length"))
	if _reflection_fade_length <= 0.0:
		return
	_reflection_fade_start = maxf(0.0, float(water_material.get_shader_parameter("ext_reflection_fade_start")))
	_reflection_fade_turbidity_scale = maxf(0.0, float(water_material.get_shader_parameter("ext_reflection_turbidity_scale")))
	_reflection_fade_enabled = true


func _effective_fade_length() -> float:
	if water_material == null:
		return _reflection_fade_length
	var turbidity_value: Variant = water_material.get_shader_parameter("water_turbidity")
	var turbidity := clampf(float(turbidity_value), 0.0, 1.0) if turbidity_value != null else 0.0
	return _reflection_fade_length / (1.0 + turbidity * _reflection_fade_turbidity_scale)


func _add_proxy(src: MeshInstance3D, level: float) -> void:
	if src == null or not is_instance_valid(src) or src.mesh == null:
		return
	var proxy := MeshInstance3D.new()
	proxy.name = "ReflectionProxy_" + String(src.name)
	proxy.mesh = src.mesh
	proxy.layers = PROXY_LAYER_BIT
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	proxy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	proxy.extra_cull_margin = 2.0
	proxies_root.add_child(proxy)
	proxy.global_transform = src.global_transform

	for surface in range(src.mesh.get_surface_count()):
		var active := src.get_active_material(surface)
		var pm := ShaderMaterial.new()
		pm.shader = PROXY_SHADER
		pm.set_shader_parameter("proxy_brightness", PROXY_GAIN)
		if active is StandardMaterial3D:
			var base := active as StandardMaterial3D
			if base.albedo_texture != null:
				pm.set_shader_parameter("albedo_texture", base.albedo_texture)
			pm.set_shader_parameter("albedo_color", base.albedo_color)
			pm.set_shader_parameter("use_vertex_color", base.vertex_color_use_as_albedo)
			if base.emission_enabled:
				pm.set_shader_parameter("emission_color", base.emission)
				pm.set_shader_parameter("emission_energy", base.emission_energy_multiplier)
		elif active is ShaderMaterial:
			# Facade (albedo_tex + rose glass) and swaying kelp both expose their
			# source texture as `albedo_tex`; read it so the mirror keeps colour.
			var sm := active as ShaderMaterial
			var tex: Variant = sm.get_shader_parameter("albedo_tex")
			if tex is Texture2D:
				pm.set_shader_parameter("albedo_texture", tex as Texture2D)
			if sm.shader != null and sm.shader.resource_path.ends_with("church_exterior_facade.gdshader"):
				var glow: Variant = sm.get_shader_parameter("glow_energy")
				pm.set_shader_parameter("glow_energy", float(glow) if glow != null else 0.55)
		pm.set_shader_parameter("river_level", level)
		if _reflection_fade_enabled:
			pm.set_shader_parameter("reflection_fade_enabled", true)
			pm.set_shader_parameter("reflection_fade_start", _reflection_fade_start)
			pm.set_shader_parameter("reflection_fade_length", _effective_fade_length())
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
	_reflection_fade_enabled = false
	_reflection_fade_start = 0.0
	_reflection_fade_length = 0.0
	_reflection_fade_turbidity_scale = 0.0
	if source_camera != null and is_instance_valid(source_camera):
		source_camera.cull_mask = _original_cull_mask
	if water_material != null:
		water_material.set_shader_parameter("ext_reflection_enabled", false)
	viewport = null
	mirror_camera = null
	proxies_root = null


func _exit_tree() -> void:
	if source_camera != null and is_instance_valid(source_camera):
		source_camera.cull_mask = _original_cull_mask
	if water_material != null:
		water_material.set_shader_parameter("ext_reflection_enabled", false)


func _process(_delta: float) -> void:
	_update_mirror()


func _update_mirror() -> void:
	if source_camera == null or not is_instance_valid(source_camera):
		return
	if mirror_camera == null or water_material == null:
		return

	var sun_world := Vector3(-0.361404, 0.731354, 0.578367).normalized()
	if sun_light != null and is_instance_valid(sun_light):
		sun_world = sun_light.global_transform.basis.z.normalized()
	var fade_length := _effective_fade_length()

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
			if _reflection_fade_enabled:
				(pm as ShaderMaterial).set_shader_parameter("reflection_fade_start", _reflection_fade_start)
				(pm as ShaderMaterial).set_shader_parameter("reflection_fade_length", fade_length)

	var ct := source_camera.global_transform
	var ro := Vector3(ct.origin.x, 2.0 * water_level - ct.origin.y, ct.origin.z)
	var f := -ct.basis.z.normalized()
	var fwd_m := Vector3(f.x, -f.y, f.z).normalized()
	mirror_camera.global_transform = Transform3D(Basis(), ro).looking_at(ro + fwd_m, Vector3.UP)
	mirror_camera.projection = source_camera.projection
	mirror_camera.size = source_camera.size
	mirror_camera.fov = source_camera.fov
	mirror_camera.near = maxf(0.05, source_camera.near)
	mirror_camera.far = maxf(220.0, source_camera.far)
	mirror_camera.keep_aspect = source_camera.keep_aspect

	var proj := mirror_camera.get_camera_projection() * Projection(mirror_camera.global_transform.affine_inverse())
	water_material.set_shader_parameter("ext_reflection_matrix", proj)
	water_material.set_shader_parameter("ext_reflection_sun_direction", sun_world)
