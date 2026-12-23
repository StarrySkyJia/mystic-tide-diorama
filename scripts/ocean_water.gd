extends MeshInstance3D

## An endless procedural sea. The dense wave grid follows the boat in whole-cell
## steps over a fixed world-space lattice, so sailing has no boundary and the
## waves never slide underneath the hull. Buoyancy and rendering share the same
## analytic swell below; the richer surface detail is generated in the shaders.
const SURFACE_SHADER := preload("res://shaders/ocean_surface.gdshader")
const SEABED_SHADER := preload("res://shaders/ocean_seabed.gdshader")
const FOAM_TRAIL_SCRIPT := preload("res://scripts/ocean_foam_trail.gd")
const CONTACT_FX_SCRIPT := preload("res://scripts/ocean_contact_fx.gd")
const REFLECTION_RIG_SCRIPT := preload("res://scripts/ocean_reflection.gd")
const WATER_RENDER_LAYER := 2
const MAX_RIPPLES := 12
const SURFACE_SIDE := 72.0
const SURFACE_CELLS := 192
const SURFACE_CELL := SURFACE_SIDE / float(SURFACE_CELLS)
const RIPPLE_LIFETIME := 4.2

@export var radius := 10.58
@export var ocean_radius := 0.0
@export var ellipse_ratio := 0.82
@export var water_level := 1.12
@export var swell_strength := 1.0
@export_range(0.0, 1.0) var geometry_sheen := 0.76
@export var shallow_color := Color("3bb8ab")
@export var deep_color := Color("085c6b")
@export_group("Optical Surface")
@export_range(0.0, 0.8) var clarity_shallow := 0.19
@export_range(0.0, 0.95) var clarity_deep := 0.62
@export_range(0.0, 1.0) var color_variation := 0.04
@export_range(0.1, 1.5) var light_gain := 0.82
@export_range(0.0, 1.2) var body_emission := 0.14
@export_range(0.04, 1.0) var roughness := 0.22
@export_range(0.0, 1.0) var reflection_strength := 0.85
@export_range(0.0, 0.15) var reflection_distortion := 0.014
@export_range(0.0, 2.0) var detail_strength := 1.0
@export_range(0.0, 5.0) var glint_strength := 2.4
@export_range(0.0, 2.0) var sky_reflection_strength := 0.82
@export_range(0.0, 1.0) var crest_scatter_strength := 0.24
@export var sky_reflection_color := Color(0.47, 0.72, 0.91)
@export var sky_horizon_color := Color(0.14, 0.45, 0.56)
@export_group("Atmospheric Coupling")
@export var atmosphere_strength := 0.0
@export var atmosphere_tint := Color("#29485d")
@export var atmosphere_sun_color := Color("#ffb15a")
@export var atmosphere_density := 0.17
@export var atmosphere_falloff := 0.55
@export var atmosphere_ground := 1.10
@export var atmosphere_extinction := Vector3(1.46, 1.0, 0.74)
@export var atmosphere_camera := Vector3(18.6, 17.2, 21.2)

var _surface_material: ShaderMaterial
var _seabed_material: ShaderMaterial
var _surface_mesh: MeshInstance3D
var _seabed_floor: MeshInstance3D
var _foam: MultiMeshInstance3D
var _contact_fx: Node3D
var _reflection_rig: Node
var _ripple_data := PackedVector4Array()
var _ripple_params := PackedVector4Array()
var _interactors: Array[Dictionary] = []
var _next_ripple := 0
var _time := 0.0
var _surface_center := Vector2.ZERO
var _ripple_uniforms_dirty := true
var _sun_light: DirectionalLight3D
var _sun_direction := Vector3(-0.311479, 0.809017, 0.498470)
var _sun_radiance := Vector3(0.7483, 0.6953, 0.8082)
var _view_direction := Vector3(0.5920, 0.4524, 0.6578)


func _ready() -> void:
	position.y = water_level
	extra_cull_margin = 1.0
	# The mirror camera renders only layer 1. Water, foam and atmosphere each
	# opt out so they can never be painted into their own reflection.
	layers = 1 << (WATER_RENDER_LAYER - 1)
	_surface_material = ShaderMaterial.new()
	_surface_material.shader = SURFACE_SHADER
	# Drawn after the exterior height-fog underlay (priority 8) and before its
	# additive light-scatter pass. Other scenes leave the fog slots unused.
	_surface_material.render_priority = 10
	material_override = _surface_material
	_surface_mesh = MeshInstance3D.new()
	_surface_mesh.name = "WaveLattice"
	_surface_mesh.mesh = _build_wave_grid()
	_surface_mesh.material_override = _surface_material
	# The ocean updates after the boat has moved, before the renderer consumes
	# its new lattice position for the frame.
	_surface_mesh.process_priority = 1
	_surface_mesh.extra_cull_margin = 1.0
	_surface_mesh.layers = layers
	add_child(_surface_mesh)
	for index in range(MAX_RIPPLES):
		_ripple_data.append(Vector4(0.0, 0.0, -100.0, 0.0))
		_ripple_params.append(Vector4(1.35, 0.52, 7.0, 0.0))
	_build_seabed()
	_foam = FOAM_TRAIL_SCRIPT.new()
	_foam.ocean = self
	_foam.layers = layers
	add_child(_foam)
	_contact_fx = CONTACT_FX_SCRIPT.new()
	_contact_fx.set("ocean", self)
	_contact_fx.set("layers", layers)
	add_child(_contact_fx)
	_foam.set("contact_fx", _contact_fx)
	_reflection_rig = REFLECTION_RIG_SCRIPT.new()
	add_child(_reflection_rig)
	_reflection_rig.call("setup", self)
	_bind_sun_light()
	_sync_static_uniforms()
	_sync_wave_uniforms()
	_follow_traveler(true)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_time += delta
	_follow_traveler()
	_update_ripple_sources(delta)
	_sync_scene_light()
	_track_interactors(delta)
	_sync_wave_uniforms()


func set_water_colors(shallow: Color, deep: Color) -> void:
	shallow_color = shallow
	deep_color = deep
	_sync_static_uniforms()


func register_interactor(body: Node3D, _interaction_radius := 0.72) -> void:
	for data in _interactors:
		if data["body"] == body:
			return
	_interactors.append({
		"body": body,
		"last_position": body.global_position,
		"emit_distance": 0.0,
		"collision_cooldown": 0.0,
	})
	if _foam:
		_foam.call("track_boat", body)
	if _contact_fx:
		_contact_fx.call("track_boat", body)
	_follow_traveler(true)


func emit_ripple(world_position: Vector3, speed := 1.35, strength := 1.0) -> void:
	_ripple_data[_next_ripple] = Vector4(world_position.x, world_position.z, 0.0, strength)
	_ripple_params[_next_ripple] = Vector4(speed, 0.52, 7.0, 0.0)
	_next_ripple = (_next_ripple + 1) % MAX_RIPPLES
	_ripple_uniforms_dirty = true
	_sync_wave_uniforms()


func sample_base_displacement(point: Vector2) -> float:
	return _base_displacement(point) * swell_strength


func sample_height(world_position: Vector3) -> float:
	var point := Vector2(world_position.x, world_position.z)
	return global_position.y + _base_displacement(point) * swell_strength + _interaction_displacement(point)


func sample_interaction_displacement(world_position: Vector3) -> float:
	var point := Vector2(world_position.x, world_position.z)
	return _interaction_displacement(point)


func sample_normal(world_position: Vector3) -> Vector3:
	var epsilon := 0.035
	var left := sample_height(world_position - Vector3(epsilon, 0.0, 0.0))
	var right := sample_height(world_position + Vector3(epsilon, 0.0, 0.0))
	var back := sample_height(world_position - Vector3(0.0, 0.0, epsilon))
	var front := sample_height(world_position + Vector3(0.0, 0.0, epsilon))
	return Vector3(left - right, epsilon * 2.0, back - front).normalized()


func sample_hull(world_position: Vector3, basis: Basis) -> Vector3:
	return sample_hull_for_body(world_position, basis, null)


func sample_hull_for_body(world_position: Vector3, basis: Basis, body: Node3D) -> Vector3:
	var forward := -basis.z.normalized()
	var right := basis.x.normalized()
	var center_x := 0.0
	var center_z := 0.0
	var half_beam := 0.535
	var half_length := 1.41
	if body != null and is_instance_valid(body):
		var center: Variant = body.get("hull_center_local")
		if center is Vector2:
			center_x = (center as Vector2).x
			center_z = (center as Vector2).y
		var measured_beam: Variant = body.get("hull_half_beam")
		if measured_beam is float:
			half_beam = measured_beam
		var measured_length: Variant = body.get("hull_half_length")
		if measured_length is float:
			half_length = measured_length
	var center_world := world_position + right * center_x - forward * center_z
	var long_probe := half_length * 0.86
	var beam_probe := half_beam * 0.68
	var front := sample_height(center_world + forward * long_probe)
	var back := sample_height(center_world - forward * long_probe)
	var left := sample_height(center_world - right * beam_probe)
	var right_height := sample_height(center_world + right * beam_probe)
	var average := (front + back + left + right_height) * 0.25
	var pitch := atan2(back - front, long_probe * 2.0)
	var roll := atan2(left - right_height, beam_probe * 2.0)
	return Vector3(average, pitch, roll)


func _hull_world_point(body: Node3D, local_xz: Vector2) -> Vector3:
	var basis := body.global_transform.basis
	var forward := -basis.z.normalized()
	var right := basis.x.normalized()
	return body.global_position + right * local_xz.x - forward * local_xz.y


func _track_interactors(delta: float) -> void:
	for data in _interactors:
		var body := data["body"] as Node3D
		if not is_instance_valid(body):
			continue
		var current := body.global_position
		var travelled := current.distance_to(data["last_position"] as Vector3)
		data["last_position"] = current
		data["collision_cooldown"] = maxf(0.0, float(data["collision_cooldown"]) - delta)
		var speed := absf(float(body.get("speed")))
		var speed_ratio := clampf(speed / 3.2, 0.0, 1.0)
		if travelled > 0.0001 and travelled < 1.0 and speed_ratio > 0.04:
			data["emit_distance"] = float(data["emit_distance"]) + travelled
			if float(data["emit_distance"]) >= 0.26:
				data["emit_distance"] = fmod(float(data["emit_distance"]), 0.26)
				var wake_local := Vector2(0.0, 1.18)
				var center: Variant = body.get("hull_center_local")
				if center is Vector2:
					wake_local.x = (center as Vector2).x
				var stern: Variant = body.get("hull_stern_distance")
				if stern is float:
					wake_local.y = maxf((stern as float) - 0.16, 0.4)
				emit_ripple(_hull_world_point(body, wake_local), 1.15 + speed_ratio * 0.40, 0.22 + speed_ratio * 0.32)
		if body is CharacterBody3D and float(data["collision_cooldown"]) <= 0.0:
			var character := body as CharacterBody3D
			if character.get_slide_collision_count() > 0:
				var hit := character.get_slide_collision(0)
				var hit_point := hit.get_position()
				var hit_normal := hit.get_normal()
				emit_ripple(hit_point, 1.55, 1.0)
				if _contact_fx:
					_contact_fx.call("emit_impact", hit_point, hit_normal, 1.0 + speed_ratio * 0.65)
				data["collision_cooldown"] = 0.55


func _update_ripple_sources(delta: float) -> void:
	for index in range(MAX_RIPPLES):
		var source := _ripple_data[index]
		if source.z < -50.0:
			continue
		source.z += delta
		if source.z > RIPPLE_LIFETIME:
			source = Vector4(0.0, 0.0, -100.0, 0.0)
		_ripple_data[index] = source


func _sync_static_uniforms() -> void:
	if _surface_material == null:
		return
	for material in [_surface_material, _seabed_material]:
		material.set_shader_parameter("shallow_color", shallow_color)
		material.set_shader_parameter("deep_color", deep_color)
		material.set_shader_parameter("inner_radius", radius)
		material.set_shader_parameter("ellipse_ratio", ellipse_ratio)
	_surface_material.set_shader_parameter("water_level", water_level)
	_surface_material.set_shader_parameter("swell_strength", swell_strength)
	# Exterior haze already separates long light and dark bands; the main
	# scene gets more of the swell-light response to keep wave motion legible.
	var sheen := geometry_sheen * (0.42 if atmosphere_strength > 0.001 else 1.0)
	_surface_material.set_shader_parameter("geometry_sheen", sheen)
	_surface_material.set_shader_parameter("clarity_shallow", clarity_shallow)
	_surface_material.set_shader_parameter("clarity_deep", clarity_deep)
	_surface_material.set_shader_parameter("color_variation", color_variation)
	_surface_material.set_shader_parameter("roughness", roughness)
	_surface_material.set_shader_parameter("body_emission", body_emission)
	_surface_material.set_shader_parameter("light_gain", light_gain)
	_surface_material.set_shader_parameter("reflection_strength", reflection_strength)
	_surface_material.set_shader_parameter("reflection_distortion", reflection_distortion)
	_surface_material.set_shader_parameter("detail_strength", detail_strength)
	_surface_material.set_shader_parameter("glint_strength", glint_strength)
	_surface_material.set_shader_parameter("sky_reflection_strength", sky_reflection_strength)
	_surface_material.set_shader_parameter("crest_scatter_strength", crest_scatter_strength)
	_surface_material.set_shader_parameter("sky_color", sky_reflection_color)
	_surface_material.set_shader_parameter("horizon_color", sky_horizon_color)
	_surface_material.set_shader_parameter("atmosphere_strength", atmosphere_strength)
	_surface_material.set_shader_parameter("atmosphere_tint", atmosphere_tint)
	_surface_material.set_shader_parameter("atmosphere_sun_color", atmosphere_sun_color)
	_surface_material.set_shader_parameter("atmosphere_density", atmosphere_density)
	_surface_material.set_shader_parameter("atmosphere_falloff", atmosphere_falloff)
	_surface_material.set_shader_parameter("atmosphere_ground", atmosphere_ground)
	_surface_material.set_shader_parameter("atmosphere_extinction_red", atmosphere_extinction.x)
	_surface_material.set_shader_parameter("atmosphere_extinction_blue", atmosphere_extinction.z)
	_surface_material.set_shader_parameter("atmosphere_camera", atmosphere_camera)


func _sync_wave_uniforms() -> void:
	if _surface_material:
		_surface_material.set_shader_parameter("ocean_time", _time)
		_surface_material.set_shader_parameter("sun_direction", _sun_direction)
		_surface_material.set_shader_parameter("sun_radiance", _sun_radiance)
		_surface_material.set_shader_parameter("view_direction", _view_direction)
		if _ripple_uniforms_dirty:
			_surface_material.set_shader_parameter("ripple_data", _ripple_data)
			_surface_material.set_shader_parameter("ripple_params", _ripple_params)
			_ripple_uniforms_dirty = false
	if _seabed_material:
		_seabed_material.set_shader_parameter("ocean_time", _time)


func _bind_sun_light() -> void:
	if not is_inside_tree():
		return
	var strongest: DirectionalLight3D = null
	var best_energy := 0.0
	for node in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		var light := node as DirectionalLight3D
		if light.visible and light.light_energy > best_energy:
			best_energy = light.light_energy
			strongest = light
	_sun_light = strongest
	if _sun_light:
		_sync_scene_light()


func _sync_scene_light() -> void:
	if _sun_light == null or not is_instance_valid(_sun_light):
		_bind_sun_light()
	if _sun_light and is_instance_valid(_sun_light):
		_sun_direction = _sun_light.global_transform.basis.z.normalized()
		_sun_radiance = Vector3(_sun_light.light_color.r, _sun_light.light_color.g, _sun_light.light_color.b) * _sun_light.light_energy
	var camera := get_viewport().get_camera_3d()
	if camera:
		# Orthographic rays share the camera basis; this is the direction from
		# a water fragment toward the viewer.
		_view_direction = camera.global_transform.basis.z.normalized()


func _base_displacement(point: Vector2) -> float:
	# Keep this in lockstep with ocean_surface.gdshader. The curved phase field
	# bends wave crests organically instead of exposing parallel raster lines.
	var warp := Vector2(
		sin(point.y * 0.34 + 1.6 + _time * 0.13) + 0.46 * sin(point.x * 0.19 + point.y * 0.27 + 0.4 - _time * 0.09),
		cos(point.x * 0.31 - 0.7 - _time * 0.10) + 0.43 * sin(point.y * 0.22 - point.x * 0.17 + 1.3 + _time * 0.08)
	)
	var q := point + warp * 0.92
	var envelope := 0.87 + 0.13 * sin(q.x * 0.27 - q.y * 0.19 + _time * 0.23)
	var height := sin(q.dot(Vector2(0.864, 0.503)) * 0.8727 + _time * 0.62) * 0.160 * envelope
	height += sin(q.dot(Vector2(-0.359, 0.933)) * 1.3659 + _time * 0.88) * 0.076
	height += sin(q.dot(Vector2(0.200, -0.980)) * 2.2440 + _time * 1.16) * 0.033
	height += sin(q.dot(Vector2(-0.925, -0.380)) * 3.8079 + _time * 1.48) * 0.014
	return height


func _interaction_displacement(point: Vector2) -> float:
	var height := 0.0
	for index in range(MAX_RIPPLES):
		var source := _ripple_data[index]
		if source.z < 0.0 or source.z > RIPPLE_LIFETIME or source.w <= 0.001:
			continue
		var params := _ripple_params[index]
		var delta := point - Vector2(source.x, source.y)
		var offset := delta.length() - source.z * params.x
		if absf(offset) > params.y * 2.6:
			continue
		var packet := exp(-offset * offset / maxf(0.001, params.y * params.y))
		var decay := exp(-source.z * 0.95) * source.w
		height += sin(offset * params.z) * 0.055 * packet * decay
	return height


func _build_seabed() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(SURFACE_SIDE, SURFACE_SIDE)
	plane.subdivide_width = 0
	plane.subdivide_depth = 0
	_seabed_floor = MeshInstance3D.new()
	_seabed_floor.name = "EndlessSeabed"
	_seabed_floor.mesh = plane
	_seabed_material = ShaderMaterial.new()
	_seabed_material.shader = SEABED_SHADER
	_seabed_floor.material_override = _seabed_material
	_seabed_floor.layers = layers
	_seabed_floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_seabed_floor)


func _build_wave_grid() -> PlaneMesh:
	var plane := PlaneMesh.new()
	plane.size = Vector2(SURFACE_SIDE, SURFACE_SIDE)
	plane.subdivide_width = SURFACE_CELLS - 1
	plane.subdivide_depth = SURFACE_CELLS - 1
	return plane


func _follow_traveler(force := false) -> void:
	if _surface_mesh == null:
		return
	var center := Vector2.ZERO
	if not _interactors.is_empty() and is_instance_valid(_interactors[0]["body"] as Node3D):
		var traveler := _interactors[0]["body"] as Node3D
		center = Vector2(traveler.global_position.x, traveler.global_position.z)
	# Whole-cell jumps keep every world-space vertex phase-stable. The center
	# is the nearest lattice point, never a fractional follow offset.
	var snapped := Vector2(round(center.x / SURFACE_CELL), round(center.y / SURFACE_CELL)) * SURFACE_CELL
	if not force and snapped.is_equal_approx(_surface_center):
		return
	_surface_center = snapped
	_surface_mesh.position = Vector3(snapped.x, 0.0, snapped.y)
	if _seabed_floor:
		_seabed_floor.position = Vector3(snapped.x, 0.0, snapped.y)


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not event is InputEventMouseButton:
		return
	var click := event as InputEventMouseButton
	if click.button_index != MOUSE_BUTTON_LEFT or not click.pressed:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var origin := camera.project_ray_origin(click.position)
	var direction := camera.project_ray_normal(click.position)
	if absf(direction.y) < 0.0001:
		return
	var distance := (water_level - origin.y) / direction.y
	if distance <= 0.0:
		return
	emit_ripple(origin + direction * distance, 1.35, 0.85)
	get_viewport().set_input_as_handled()
