extends Node3D

## Sunlit Atoll / 晴夏环礁 — an original low-poly pixel diorama.
##
## Geometry and the six palette-limited colour textures are authored in
## tools/build_sunlit_atoll.py and tools/generate_atoll_textures.py. This
## runtime supplies the banded turquoise lagoon shader, sun/sky lighting,
## breeze animation, a gentle Q/E orbit camera and the shared scene switcher.

const MODEL_PATH := "res://assets/sunlit_atoll/atoll_pixel.glb"
const TEXTURE_DIR := "res://assets/sunlit_atoll/"
const SEA_SHADER := preload("res://shaders/atoll_sea.gdshader")
const SWITCHER_SCRIPT := preload("res://scripts/scene_switcher.gd")

const COS_T := 0.766
const SIN_T := 0.643
const LOOP_SECONDS := 6.0
const BACKGROUND := Color("#061426")
const TAU := PI * 2.0

# Perspective hero framing. Positions use the builder's stage axes:
# s = screen-right, c = toward the viewer, h = up (Godot world Y).
# The base frame leaves breathing room for the shared top bar and the footer
# at 640x360: the island sits at roughly y38..335 rather than touching edges.
const CAMERA_STAGE := Vector3(0.16, 22.4, 11.25)
const CAMERA_TARGET_STAGE := Vector3(-0.22, 0.0, 0.43)
const CAMERA_BASE_FOV := 27.0
const CAMERA_MIN_FOV := 22.0
const CAMERA_MAX_FOV := 34.0
const CAMERA_ORBIT_LIMIT := deg_to_rad(24.0)

const SUN_STAGE_POS := Vector3(-9.0, 4.8, 10.4)
const SUN_TARGET_STAGE := Vector3(0.0, 0.0, 1.4)
const SUN_COLOR := Color("#ffe8c4")
const SKY_FILL_COLOR := Color("#86c9ea")

var model_root: Node3D
var camera: Camera3D
var sun: DirectionalLight3D
var sky_fill: DirectionalLight3D
var sea_material: ShaderMaterial
var materials: Dictionary = {}
var _fronds: Array[Dictionary] = []
var _hud_layer: CanvasLayer
var _switcher: CanvasLayer
var _orbit_yaw := 0.0
var _target_orbit_yaw := 0.0
var _target_fov := CAMERA_BASE_FOV
var _camera_base_offset := Vector3.ZERO
var _camera_target := Vector3.ZERO
var _time := 0.0
var _input_ready := false
## Preview helper: freezes real-time processing so frames use an exact 6 s loop.
var capture_mode := false
var active_frames := 0
var triangles_drawn := 0
var mesh_instances := 0


func _ready() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	_fronds.clear()
	materials.clear()
	_time = 0.0
	_orbit_yaw = 0.0
	_target_orbit_yaw = 0.0
	_target_fov = CAMERA_BASE_FOV
	active_frames = 0
	triangles_drawn = 0
	mesh_instances = 0
	RenderingServer.set_default_clear_color(BACKGROUND)
	_setup_environment()
	_setup_camera()
	_build_materials()
	_load_model()
	_build_hud()
	if not capture_mode:
		_add_switcher()
	_animate_at(0.0)


func _process(delta: float) -> void:
	if capture_mode:
		return
	_time = fmod(_time + delta, LOOP_SECONDS)
	_animate_at(_time)
	_update_camera(delta)


# ---------------------------------------------------------------------------
# Environment, sun and camera.
# ---------------------------------------------------------------------------
func _setup_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "AtollEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = BACKGROUND
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#8ab9e6")
	environment.ambient_light_energy = 0.40
	environment.ambient_light_sky_contribution = 0.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	world.environment = environment
	add_child(world)

	sun = DirectionalLight3D.new()
	sun.name = "TropicalSun"
	sun.light_color = SUN_COLOR
	sun.light_energy = 0.80
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 34.0
	sun.shadow_bias = 0.075
	sun.shadow_normal_bias = 1.25
	sun.shadow_blur = 1.4
	sun.light_angular_distance = 1.25
	add_child(sun)
	sun.look_at_from_position(_stage(SUN_STAGE_POS), _stage(SUN_TARGET_STAGE), Vector3.UP)

	sky_fill = DirectionalLight3D.new()
	sky_fill.name = "LagoonBounce"
	sky_fill.light_color = SKY_FILL_COLOR
	sky_fill.light_energy = 0.20
	sky_fill.shadow_enabled = false
	add_child(sky_fill)
	sky_fill.look_at_from_position(_stage(Vector3(5.8, 5.0, 4.6)), _stage(Vector3(0.0, 0.0, 1.6)), Vector3.UP)


func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "AtollCamera"
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = CAMERA_BASE_FOV
	camera.near = 0.08
	camera.far = 80.0
	camera.current = true
	add_child(camera)
	_camera_target = _stage(CAMERA_TARGET_STAGE)
	_camera_base_offset = _stage(CAMERA_STAGE) - _camera_target
	_orbit_yaw = 0.0
	_apply_camera()


func _update_camera(delta: float) -> void:
	if _input_ready:
		var turn := Input.get_axis("atoll_view_left", "atoll_view_right")
		_target_orbit_yaw = clampf(_target_orbit_yaw - turn * 0.95 * delta, -CAMERA_ORBIT_LIMIT, CAMERA_ORBIT_LIMIT)
	_orbit_yaw = lerpf(_orbit_yaw, _target_orbit_yaw, 1.0 - exp(-9.0 * delta))
	camera.fov = lerpf(camera.fov, _target_fov, 1.0 - exp(-11.0 * delta))
	_apply_camera()


func _apply_camera() -> void:
	if camera == null:
		return
	var rotated := Basis(Vector3.UP, _orbit_yaw) * _camera_base_offset
	camera.position = _camera_target + rotated
	camera.look_at(_camera_target, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or capture_mode:
		return
	if event is InputEventMouseButton and event.pressed:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_fov = clampf(_target_fov - 1.25, CAMERA_MIN_FOV, CAMERA_MAX_FOV)
		elif mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_fov = clampf(_target_fov + 1.25, CAMERA_MIN_FOV, CAMERA_MAX_FOV)


func _ensure_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.25)
	for key in keys:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = key
		InputMap.action_add_event(action, key_event)


func _setup_input() -> void:
	_ensure_action("atoll_view_left", [KEY_Q, KEY_LEFT])
	_ensure_action("atoll_view_right", [KEY_E, KEY_RIGHT])
	_input_ready = true


func _stage(p: Vector3) -> Vector3:
	return Vector3(COS_T * p.x + SIN_T * p.y, p.z, -SIN_T * p.x + COS_T * p.y)


# ---------------------------------------------------------------------------
# Palette-limited runtime materials. All colour textures load with NEAREST.
# ---------------------------------------------------------------------------
func _texture_material(key: String, texture_name: String, tint: Color, roughness: float, double_sided: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = key
	material.albedo_texture = load(TEXTURE_DIR + texture_name) as Texture2D
	material.albedo_color = tint
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.texture_repeat = true
	material.roughness = roughness
	material.metallic = 0.0
	material.metallic_specular = 0.0
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	if double_sided:
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	materials[key] = material
	return material


func _colour_material(key: String, colour: Color, roughness: float, emission: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = key
	material.albedo_color = colour
	material.roughness = roughness
	material.metallic = 0.0
	material.metallic_specular = 0.0
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = colour
		material.emission_energy_multiplier = emission
	materials[key] = material
	return material


func _build_materials() -> void:
	_texture_material("limestone", "atoll_limestone.png", Color(0.72, 0.69, 0.63), 0.96)
	_texture_material("moss", "atoll_moss.png", Color(0.68, 0.86, 0.55), 0.97)
	_texture_material("palm_leaf", "atoll_palm_leaf.png", Color(0.80, 0.90, 0.68), 0.88, true)
	_texture_material("teal_blade", "atoll_teal_blade.png", Color(0.72, 0.90, 0.92), 0.88, true)
	_texture_material("trunk", "atoll_palm_trunk.png", Color(0.68, 0.58, 0.48), 0.94)
	_texture_material("basin", "atoll_basin.png", Color(0.86, 0.84, 0.80), 0.96)
	_colour_material("petal_white", Color("#fffdf0"), 0.85, 0.10)
	_colour_material("petal_coral", Color("#ff9180"), 0.85, 0.10)
	_colour_material("gold", Color("#ffd95a"), 0.78, 0.24)
	_colour_material("coconut", Color("#8f6039"), 0.92)

	sea_material = ShaderMaterial.new()
	sea_material.resource_name = "AtollSea"
	sea_material.shader = SEA_SHADER
	# A hand-tuned tropical ramp. source_color uniforms are converted by Godot.
	sea_material.set_shader_parameter("deep_color", Color("#0d6c97"))
	sea_material.set_shader_parameter("outer_color", Color("#0f90b2"))
	sea_material.set_shader_parameter("mid_color", Color("#14adc6"))
	sea_material.set_shader_parameter("lagoon_color", Color("#20c1d5"))
	sea_material.set_shader_parameter("shallow_color", Color("#48dbe0"))
	sea_material.set_shader_parameter("aqua_color", Color("#82eee2"))
	sea_material.set_shader_parameter("pale_color", Color("#baf7e7"))
	sea_material.set_shader_parameter("foam_color", Color("#f4fff2"))
	sea_material.set_shader_parameter("glint_color", Color("#d2fff4"))
	sea_material.set_shader_parameter("loop_seconds", LOOP_SECONDS)
	sea_material.set_shader_parameter("pixel_cells", 15.0)
	sea_material.set_shader_parameter("sparkle_amount", 0.32)


func _load_model() -> void:
	if not ResourceLoader.exists(MODEL_PATH):
		push_error("Sunlit Atoll: missing runtime GLB %s — run tools/build_sunlit_atoll.py and import." % MODEL_PATH)
		return
	var packed := load(MODEL_PATH) as PackedScene
	model_root = packed.instantiate() as Node3D
	model_root.name = "SunlitAtollModel"
	add_child(model_root)
	_configure_meshes(model_root)


func _configure_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		var label := String(instance.name)
		mesh_instances += 1
		if instance.mesh != null and instance.mesh.get_surface_count() > 0:
			triangles_drawn += instance.mesh.get_faces().size() / 3
		if label.begins_with("TideSurface"):
			instance.material_override = sea_material
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			instance.name = "TideSurface"
		elif label.begins_with("Moss_"):
			instance.material_override = materials["moss"]
		elif label.begins_with("Cliff_") or label.begins_with("ReefPebble_"):
			instance.material_override = materials["limestone"]
		elif label.begins_with("PalmLeft_Frond") or label.begins_with("PalmRight_Frond") or label.begins_with("ShrubLime"):
			instance.material_override = materials["palm_leaf"]
		elif label.begins_with("ShrubTeal"):
			instance.material_override = materials["teal_blade"]
		elif label.contains("_Trunk"):
			instance.material_override = materials["trunk"]
		elif label.contains("_Coconut"):
			instance.material_override = materials["coconut"]
		elif label.begins_with("Blossoms_WhitePetals"):
			instance.material_override = materials["petal_white"]
		elif label.begins_with("Blossoms_CoralPetals"):
			instance.material_override = materials["petal_coral"]
		elif label.begins_with("Blossoms_GoldCenters"):
			instance.material_override = materials["gold"]
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif label == "Atoll_Basin":
			instance.material_override = materials["basin"]
		if label.contains("Frond"):
			var index := _fronds.size()
			var golden := float(index) * 1.6180339
			var amplitude := deg_to_rad(1.9 if label.contains("Palm") else 2.6)
			_fronds.append({
				"node": instance,
				"basis": instance.transform.basis,
				"origin": instance.transform.origin,
				"phase": golden * TAU,
				"amp": amplitude,
				"teal": label.begins_with("ShrubTeal"),
			})
	for child in node.get_children():
		_configure_meshes(child)


# ---------------------------------------------------------------------------
# Seamless 6 s breeze loop. Fronds pivot around their own crown from Blender.
# ---------------------------------------------------------------------------
func _animate_at(t: float) -> void:
	_time = t
	if sea_material != null:
		sea_material.set_shader_parameter("time_override", t)
	var w := TAU * t / LOOP_SECONDS
	for entry in _fronds:
		var instance := entry["node"] as MeshInstance3D
		var phase := float(entry["phase"])
		var amp := float(entry["amp"])
		var is_teal := bool(entry["teal"])
		# Integer harmonics keep the loop seamless; pixel-scale amplitude stays gentle.
		var flutter := sin(w * 2.0 + phase) * 0.65 + sin(w * 5.0 + phase * 1.7) * 0.22
		var lift := sin(w * 3.0 + phase * 1.3) * 0.55 + sin(w * 7.0 + phase * 0.6) * 0.16
		if is_teal:
			flutter *= 1.25
			lift *= 1.2
		var sway := Basis(Vector3.UP, amp * 0.48 * flutter) * Basis(Vector3.RIGHT, amp * lift)
		instance.transform = Transform3D(sway * (entry["basis"] as Basis), entry["origin"] as Vector3)


# ---------------------------------------------------------------------------
# HUD + shared switcher.
# ---------------------------------------------------------------------------
func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "AtollHud"
	_hud_layer.layer = 10
	add_child(_hud_layer)

	var panel := ColorRect.new()
	panel.name = "TitlePlate"
	panel.position = Vector2(12, 10)
	panel.size = Vector2(232, 36)
	panel.color = Color(0.025, 0.07, 0.125, 0.86)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(panel)
	var sunbar := ColorRect.new()
	sunbar.name = "SunriseAccent"
	sunbar.position = Vector2(12, 10)
	sunbar.size = Vector2(2, 36)
	sunbar.color = Color("#ffd876")
	sunbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(sunbar)

	var title := Label.new()
	title.name = "AtollTitle"
	title.position = Vector2(22, 11)
	title.text = "晴夏环礁"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color("#fff0c2"))
	_hud_layer.add_child(title)
	var subtitle := Label.new()
	subtitle.name = "AtollSubtitle"
	subtitle.position = Vector2(23, 31)
	subtitle.text = "SUNLIT ATOLL  /  PIXEL DIORAMA"
	subtitle.add_theme_font_size_override("font_size", 8)
	subtitle.add_theme_color_override("font_color", Color("#97c4d4"))
	_hud_layer.add_child(subtitle)

	var footer := Label.new()
	footer.name = "AtollFooter"
	footer.position = Vector2(14, 340)
	footer.text = "Q / E 环绕视角 · 滚轮缩放"
	footer.add_theme_font_size_override("font_size", 8)
	footer.add_theme_color_override("font_color", Color("#8fb4c4"))
	_hud_layer.add_child(footer)


func _add_switcher() -> void:
	_setup_input()
	_switcher = SWITCHER_SCRIPT.new()
	_switcher.current_scene_id = "atoll"
	add_child(_switcher)
