class_name YuleHearth
extends Node3D

## YULE HEARTH — an interactive, snowbound winter diorama.
##
## The imported pixel-painted parts are composed at runtime so the authoring
## scene stays a single self-contained Node3D. Every visible GLB instance uses
## the unified 2048² PBR albedo + emissive sheets from assets/yule_hearth/tex.

signal tooltip_changed(text: String)

const MODEL_DIR := "res://assets/yule_hearth/models/"
const ALBEDO_PATH := "res://assets/yule_hearth/tex/yule_atlas_2048.png"
const EMISSIVE_PATH := "res://assets/yule_hearth/tex/yule_atlas_2048_emissive.png"
## Original music-box/strings arrangement of traditional public-domain carols.
const MUSIC_PATH := "res://assets/yule_hearth/audio/yule_christmas_medley.wav"
const MUSIC_VOLUME_DB := -3.0

const BACKDROP_SCALE := 1.96
const LAYOUT_ORIGIN := Vector3(0.0, -0.30, 0.52)
const TREE_SCALE := 1.96
const SNOWMAN_SCALE := 1.96
const GIFT_SCALE := 1.96
const HOLD_LIFT := 0.14
const SWITCHER_SCRIPT := preload("res://scripts/scene_switcher.gd")

## Free diorama camera: left-drag orbits horizontally through 360°, vertical
## drag adjusts elevation, the wheel zooms and right-drag pans the optical centre.
const CAMERA_PITCH_DEGREES := 45.0
const CAMERA_MIN_PITCH_DEGREES := 12.0
const CAMERA_MAX_PITCH_DEGREES := 85.0
const CAMERA_FOV_DEGREES := 34.0
const CAMERA_DISTANCE := 6.80
const CAMERA_MIN_DISTANCE := 3.60
const CAMERA_MAX_DISTANCE := 12.0
## Vertical orbit axis through the measured footprint centre of the shared
## backdrop and ground rigs (X≈0, Z≈0.54); the elevation only frames the
## finished miniature, it does not move the horizontal pivot.
const CAMERA_TARGET := Vector3(0.0, 0.78, 0.54)
## Shifts the optical centre left of the right-hand observatory dock while
## the orbit itself still rotates around the diorama's own vertical axis.
const CAMERA_H_OFFSET := 0.72
const ORBIT_START_DEGREES := -14.0
const ORBIT_KEY_SPEED_DEGREES := 112.0
const ORBIT_TAP_STEP_DEGREES := 8.0
const ORBIT_MOUSE_DEGREES_PER_PIXEL := 0.36
const PITCH_MOUSE_DEGREES_PER_PIXEL := 0.28
const PAN_WORLD_UNITS_PER_PIXEL := 0.0022
const ORBIT_DRAG_THRESHOLD := 5.0
const CAMERA_PAN_LIMIT := 1.8
const GIFT_STACK_RESTITUTION := 0.46
const GIFT_SIDE_RESTITUTION := 0.38
const DEFAULT_TIME_OF_DAY := 22.0
## Authored house footprints in world XZ at BACKDROP_SCALE=1.96, measured from
## the baked emissive window planes and facade bounds. Used for gift collision
## and snow-trail blocking so neither gifts nor trails clip into walls.
const HOUSE_WORLD_RECTS := [
	Rect2(-0.98, -0.46, 0.62, 0.86),
	Rect2(-0.36, -0.46, 0.60, 0.80),
	Rect2(0.24, -0.46, 0.56, 0.67),
]

const TIP_IDLE := "左键环绕 · 滚轮缩放 · 右键平移 · Shift+左键划雪 · 拖礼物/戳雪人/点树"
const TIP_CARVING := "雪在指针下缓缓塌陷 · 0.5 秒内雪路会自己恢复"
const TIP_GIFT_HOVER := "礼物 · 点按拿起，松开后它会 Q 弹地落回雪面"
const TIP_GIFT_HOLD := "已拿起礼物 · 拖动它换个位置，松开左键让它落下"
const TIP_SNOWMAN := "雪人 · 点一下，它会蹦起来再晃一晃"
const TIP_SNOWMAN_HIT := "软乎乎的雪人 · 跳起来啦，可以再点一下"
const TIP_TREE := "圣诞树 · 点一下，枝头积雪会轻轻抖落"
const TIP_STACK_HIT := "礼物堆在一起了 · 互相碰撞、Q 弹地叠起来"
const TIP_SNOW_PAUSED := "飘雪已暂停 · 按空格重新开始下雪"
const TIP_SNOW_RESUMED := "雪花又落下来了 · 按空格可以暂停"

@export_range(0.1, 2.0, 0.01) var snow_recovery_seconds := 0.5:
	set(value):
		snow_recovery_seconds = clampf(value, 0.1, 2.0)
		if is_instance_valid(snow_field):
			snow_field.RECOVERY_SECONDS = snow_recovery_seconds
@export_range(0.0, 2.0, 0.01) var wind_strength := 1.0:
	set(value):
		wind_strength = value
		if is_instance_valid(_tree_material):
			_tree_material.set_shader_parameter("wind_strength", 0.04 * wind_strength)
		if is_instance_valid(tree_dressing):
			tree_dressing.wind_strength = wind_strength
@export_range(0.4, 2.0, 0.01) var warm_glow := 1.0:
	set(value):
		warm_glow = clampf(value, 0.4, 2.0)
		_apply_warm_glow()
@export_range(0.0, 1.0, 0.01) var snowfall_amount := 1.0:
	set(value):
		snowfall_amount = clampf(value, 0.0, 1.0)
		_apply_snowfall_amount()
@export var ambient_snowfall := true
@export var practical_lights_enabled := true:
	set(value):
		practical_lights_enabled = value
		_apply_warm_glow()
@export var fairy_lights_enabled := true:
	set(value):
		fairy_lights_enabled = value
		if is_instance_valid(tree_dressing):
			tree_dressing.set_fairy_enabled(fairy_lights_enabled)
		_sync_light_controls()

var environment: Environment
var world_environment: WorldEnvironment
var sky_material: ShaderMaterial
var sun_light: DirectionalLight3D
var moon_light: DirectionalLight3D
var rim_light: DirectionalLight3D
var celestial: YuleCelestial
var window_lights: Array[SpotLight3D] = []
var lantern_lights: Array[OmniLight3D] = []
var main_camera: Camera3D
var snow_field: YuleSnowField
var snowfall: YuleSnowfall
var tree_rig: Node3D
var tree_dressing: YuleTreeDressing
var snowman: YuleSnowman
var gifts: Array[YuleGift] = []
var _switcher: CanvasLayer
var background_music: AudioStreamPlayer

var _painted_material: StandardMaterial3D
var _tree_material: ShaderMaterial
var _star_material: ShaderMaterial
var _star_pivot: Node3D
var _star_halo: MeshInstance3D
var _albedo_texture: Texture2D
var _emissive_texture: Texture2D
var _held_gift: YuleGift
var _hovered_gift: YuleGift
var _hold_distance := 2.0
var _stroke_active := false
var _pointer_position := Vector2.ZERO
var _pointer_inside := false
var _status_text := ""
var _status_label: Label
var _orbit_angle := 0.0
var _camera_pitch_degrees := CAMERA_PITCH_DEGREES
var _camera_distance := CAMERA_DISTANCE
var _camera_pan := Vector3.ZERO
var _left_orbit_pending := false
var _left_orbit_active := false
var _left_click_carve := false
var _pending_prop_click := ""
var _left_press_origin := Vector2.ZERO
var _right_pan_active := false
var _flicker_time := 0.0
var _light_base_energy: Array[float] = []
var _solid_rects: Array[Rect2] = []
var _time_slider: HSlider
var _glow_slider: HSlider
var _clock_label: Label
var _phase_label: Label
var _flow_button: Button
var _window_button: Button
var _fairy_button: Button
var _glow_label: Label
var _syncing_lights_ui := false
var _time_drag_active := false
var _hud_root: Control
var _observatory_dock: PanelContainer
var _observatory_rows: VBoxContainer
var _observatory_header: HBoxContainer
var _dock_toggle_button: Button
var _interface_toggle_button: Button
var _observatory_expanded := true
var _ui_hidden := false


func _ready() -> void:
	name = "YuleHearth"
	add_to_group("yule_hearth")
	_albedo_texture = load(ALBEDO_PATH) as Texture2D
	_emissive_texture = load(EMISSIVE_PATH) as Texture2D
	if _albedo_texture == null or _emissive_texture == null:
		push_error("YuleHearth: unified atlas textures are missing; reimport assets/yule_hearth/tex.")
	_build_environment()
	_build_snow_terrain()
	_build_backdrop()
	_build_tree()
	_build_snowman()
	_build_gifts()
	_build_lights()
	_build_weather()
	_build_camera()
	_build_astronomy()
	_build_hud()
	_add_switcher()
	_build_music()
	_apply_warm_glow()
	_apply_snowfall_amount()
	_set_status(TIP_IDLE)
	get_viewport().size_changed.connect(_on_viewport_resized)
	set_process(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_cancel_camera_drags()
		if is_instance_valid(_held_gift):
			_held_gift.release()
		_stroke_active = false
		if is_instance_valid(snow_field):
			snow_field.end_stroke()


# ------------------------------------------------------------------------------
# Imported assets: one material override, shared textures, zero duplicate draws
# ------------------------------------------------------------------------------

func _make_painted_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "Yule | Painted snow • unified 2048² PBR"
	material.albedo_texture = _albedo_texture
	material.albedo_color = Color.WHITE
	material.emission_enabled = true
	material.emission = Color.WHITE
	material.emission_texture = _emissive_texture
	material.emission_energy_multiplier = 1.0
	# Match the glTF palette material's response (rough matte snow, subtle warm
	# emission multiplied over the painted colour sheet).
	material.roughness = 0.95
	material.metallic = 0.0
	material.metallic_specular = 0.0
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	return material


func _add_switcher() -> void:
	# Same shared navigation and display switch as every other diorama.
	_switcher = SWITCHER_SCRIPT.new()
	_switcher.current_scene_id = "yule"
	add_child(_switcher)


func _build_music() -> void:
	# The carol medley is stitched sample-accurately, so a forward loop has no gap.
	var stream := load(MUSIC_PATH) as AudioStream
	if stream == null:
		push_error("YuleHearth: background music is missing; reimport assets/yule_hearth/audio.")
		return
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(round(wav.get_length() * wav.mix_rate))
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	background_music = AudioStreamPlayer.new()
	background_music.name = "ChristmasCarolLoop"
	background_music.stream = stream
	background_music.volume_db = MUSIC_VOLUME_DB
	background_music.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(background_music)
	background_music.play()


func _load_packed(part: String) -> PackedScene:
	var path := "%syule_%s_pixel.glb" % [MODEL_DIR, part]
	var packed := load(path) as PackedScene
	if packed == null:
		push_error("YuleHearth: missing optimized imported part %s" % path)
	return packed


func _make_tree_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.resource_name = "Yule | Wind-blown painted evergreen"
	material.shader = load("res://shaders/yule_tree_sway.gdshader")
	material.set_shader_parameter("albedo_tex", _albedo_texture)
	material.set_shader_parameter("emissive_tex", _emissive_texture)
	material.set_shader_parameter("emission_energy", 1.05)
	material.set_shader_parameter("wind_strength", 0.04 * wind_strength)
	material.set_shader_parameter("wind_speed", 1.35)
	material.set_shader_parameter("bend_height", 0.55)
	return material


func _make_star_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.resource_name = "Yule | Ever-bright gold star"
	material.shader = load("res://shaders/yule_star.gdshader")
	material.set_shader_parameter("albedo_tex", _albedo_texture)
	material.set_shader_parameter("emission_energy", 2.8)
	material.set_shader_parameter("gold_tint", Color(1.0, 0.56, 0.06))
	return material


func _make_star_halo_texture() -> ImageTexture:
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		var ny := (float(y) + 0.5) / float(size) * 2.0 - 1.0
		for x in size:
			var nx := (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var radius := sqrt(nx * nx + ny * ny)
			var core := exp(-radius * radius * 22.0)
			var halo := exp(-radius * radius * 4.2) * 0.32
			var alpha := (core + halo) * smoothstep(1.0, 0.68, radius)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0)))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _build_backdrop() -> void:
	var packed := _load_packed("backdrop")
	if packed == null:
		return
	var imported := packed.instantiate()
	var rig := Node3D.new()
	rig.name = "Backdrop_Rig"
	rig.position = LAYOUT_ORIGIN
	rig.scale = Vector3.ONE * BACKDROP_SCALE
	add_child(rig)
	# Every part of this diorama shares one village transform. Backdrop and the
	# sculpted Yule_Ground plinth both sit at local identity inside this rig —
	# never re-centred by AABB — so curbs, roads, house walls and snow banks meet.
	var source := imported.find_child("Yule_Backdrop", true, false) as MeshInstance3D
	if source != null and source.mesh != null:
		var backdrop := MeshInstance3D.new()
		backdrop.name = "Cobblestone_Cottage_Backdrop"
		backdrop.mesh = source.mesh
		backdrop.material_override = _painted_material
		backdrop.position = Vector3.ZERO
		backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		rig.add_child(backdrop)
	else:
		push_error("YuleHearth: Yule_Backdrop mesh absent from imported scene.")
	# The source FBX omitted the tall house's front gable. The asset repair is a
	# separate closed insert so every original vertex/normal/UV stays untouched;
	# mount it explicitly because this scene flattens the imported root mesh.
	var repair_source := imported.find_child("Yule_RoofRepair_FrontGable", true, false) as MeshInstance3D
	if repair_source != null and repair_source.mesh != null:
		var repair := repair_source.duplicate() as MeshInstance3D
		repair.name = "Yule_RoofRepair_FrontGable"
		repair.material_override = _painted_material
		repair.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		rig.add_child(repair)
	imported.free()
	# Yule_Ground is its own exported part (yule_ground_pixel.glb) sharing the
	# same village local coordinates as Yule_Backdrop.
	var ground_packed := _load_packed("ground")
	var ground_source: MeshInstance3D = null
	var ground_imported: Node = null
	if ground_packed != null:
		ground_imported = ground_packed.instantiate()
		ground_source = ground_imported.find_child("Yule_Ground", true, false) as MeshInstance3D
	if ground_source != null and ground_source.mesh != null:
		var ground := MeshInstance3D.new()
		ground.name = "Yule_SnowGroundPlinth"
		ground.mesh = _make_lowered_ground_mesh(ground_source.mesh)
		ground.material_override = _painted_material
		ground.position = Vector3.ZERO
		ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		rig.add_child(ground)
	else:
		push_error("YuleHearth: Yule_Ground mesh absent from backdrop scene.")
	if ground_imported != null:
		ground_imported.free()
	_solid_rects.clear()
	for rect in HOUSE_WORLD_RECTS:
		_solid_rects.append(rect)
		snow_field.blocked_rects.append((rect as Rect2).grow(-0.015))
	# Street lamp post planter and soft collision keep-out.
	var lamp_rect := Rect2(0.834 - 0.055, 1.357 - 0.055, 0.11, 0.11)
	_solid_rects.append(lamp_rect)
	snow_field.blocked_circles.append(Vector3(0.834, 1.357, 0.075))


func _make_lowered_ground_mesh(source_mesh: Mesh) -> ArrayMesh:
	# Under the two powder banks the rigid ground bed drops by BED_DROP. That
	# leaves an 8.7 cm physical snowpack above the bed, so a full 5.6 cm carve
	# can never punch a hole into brown stone and exposes zero side cut walls.
	var lowered := ArrayMesh.new()
	for surface_index in source_mesh.get_surface_count():
		var arrays := source_mesh.surface_get_arrays(surface_index)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for vi in verts.size():
			var v := verts[vi]
			var wx := v.x * BACKDROP_SCALE + LAYOUT_ORIGIN.x
			var wz := v.z * BACKDROP_SCALE + LAYOUT_ORIGIN.z
			var m := snow_field.snow_mask_at(wx, wz)
			verts[vi] = Vector3(v.x, v.y - (YuleSnowField.BED_DROP * m) / BACKDROP_SCALE, v.z)
		arrays[Mesh.ARRAY_VERTEX] = verts
		lowered.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return lowered


func _build_tree() -> void:
	var packed := _load_packed("tree")
	if packed == null:
		return
	var imported := packed.instantiate()
	var source := imported.find_child("Yule_Tree", true, false) as MeshInstance3D
	if source == null or source.mesh == null:
		push_error("YuleHearth: Yule_Tree mesh absent from imported scene.")
		imported.free()
		return
	_tree_material = _make_tree_material()
	# The baked tree mesh vertices are already local to its trunk base; the GLB
	# node translation IS its authored village position.
	var axis_x := source.position.x * BACKDROP_SCALE + LAYOUT_ORIGIN.x
	var axis_z := source.position.z * BACKDROP_SCALE + LAYOUT_ORIGIN.z
	tree_rig = Node3D.new()
	tree_rig.name = "Yule_WindTree"
	tree_rig.position = Vector3(axis_x, snow_field.ground_height_at(axis_x, axis_z) - 0.008, axis_z)
	tree_rig.scale = Vector3.ONE * TREE_SCALE
	add_child(tree_rig)
	var visual := MeshInstance3D.new()
	visual.name = "Yule_Tree_PaintedMesh"
	visual.mesh = source.mesh
	visual.material_override = _tree_material
	visual.position = Vector3.ZERO
	visual.rotation = Vector3.ZERO
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	tree_rig.add_child(visual)
	# The exported star mesh vertices are already trunk-local (x/z centred on
	# the axis, y 0.528..0.597 above the trunk base) and thin along Z: its
	# five-point face already lies in XY facing +Z. Never apply the old 90° yaw
	# that turned its flat face edge-on.
	_star_material = _make_star_material()
	var star_mesh: Mesh = null
	var star_packed := _load_packed("star")
	if star_packed != null:
		var star_imported := star_packed.instantiate()
		var star_source := star_imported.find_child("Yule_Star", true, false) as MeshInstance3D
		if star_source != null and star_source.mesh != null:
			# Keep the resource alive after the template instance is released.
			star_mesh = star_source.mesh.duplicate()
		star_imported.free()
	if star_mesh != null:
		# Rotate around the star's own centre, NOT the trunk base (rotating the
		# node at (0,0,0) swung the star ~40 cm forward off the treetop).
		# The pivot inherits the crown's analytic wind translation in tree_rig
		# space; the mesh vertices stay rigid in camera-facing pivot space.
		var star_bounds := star_mesh.get_aabb()
		var star_center := star_bounds.position + star_bounds.size * 0.5
		var star_pivot := Node3D.new()
		star_pivot.name = "Yule_TopStarPivot"
		_star_pivot = star_pivot
		star_pivot.position = star_center
		star_pivot.rotation = Vector3(deg_to_rad(-34.0), deg_to_rad(ORBIT_START_DEGREES), 0.0)
		tree_rig.add_child(star_pivot)
		var star := MeshInstance3D.new()
		star.name = "Yule_TopStar_AlwaysBright"
		star.mesh = star_mesh
		star.material_override = _star_material
		star.position = -star_center
		star.rotation = Vector3.ZERO
		star.scale = Vector3.ONE
		star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		star_pivot.add_child(star)
		# The compatibility renderer does not illuminate from emissive meshes.
		# An additive halo and a subtle real point light make the always-on star
		# read as a source of light, independently of both practical-light banks.
		var halo := MeshInstance3D.new()
		halo.name = "Yule_TopStar_Glow"
		_star_halo = halo
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * 0.20
		var halo_material := StandardMaterial3D.new()
		halo_material.resource_name = "Yule | Ever-bright star halo"
		halo_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		halo_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		halo_material.billboard_keep_scale = true
		halo_material.albedo_texture = _make_star_halo_texture()
		halo_material.albedo_color = Color(1.8, 0.85, 0.12, 0.55)
		halo_material.disable_receive_shadows = true
		halo_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		halo_material.render_priority = 1
		quad.material = halo_material
		halo.mesh = quad
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		star_pivot.add_child(halo)
		var star_light := OmniLight3D.new()
		star_light.name = "Yule_TopStar_WarmLight"
		star_light.light_color = Color(1.0, 0.58, 0.16)
		star_light.light_energy = 0.16
		star_light.omni_range = 0.55
		star_light.omni_attenuation = 1.35
		star_light.shadow_enabled = false
		star_pivot.add_child(star_light)
	else:
		push_error("YuleHearth: Yule_Star mesh absent from imported tree scene.")
	imported.free()
	# Living overlay: instanced spiral of twinkling fairy bulbs, gradually
	# accumulating snow pillows, shed flakes and a damped wobble/squash spring.
	tree_dressing = YuleTreeDressing.new()
	tree_dressing.base_scale = TREE_SCALE
	tree_rig.add_child(tree_dressing)
	tree_dressing.configure(tree_rig, visual, _tree_material, _star_material, _star_pivot)
	tree_dressing.wind_strength = wind_strength
	tree_dressing.set_fairy_enabled(fairy_lights_enabled)
	tree_dressing.tree_shaken.connect(_on_tree_shaken)
	tree_dressing.accumulation_changed.connect(_on_tree_snow_changed)
	# The trunk stays anchored in the snow when a cursor passes nearby.
	snow_field.blocked_circles.append(Vector3(axis_x, axis_z, 0.085))
	_solid_rects.append(Rect2(axis_x - 0.045, axis_z - 0.045, 0.09, 0.09))


func _build_snowman() -> void:
	var packed := _load_packed("snowman")
	if packed == null:
		return
	var imported := packed.instantiate()
	var source := imported.find_child("Yule_Snowman", true, false) as MeshInstance3D
	if source == null or source.mesh == null:
		push_error("YuleHearth: Yule_Snowman mesh absent from imported scene.")
		imported.free()
		return
	var rest_x := source.position.x * BACKDROP_SCALE + LAYOUT_ORIGIN.x
	var rest_z := source.position.z * BACKDROP_SCALE + LAYOUT_ORIGIN.z
	snowman = YuleSnowman.new()
	snowman.configure(source.mesh, _painted_material, SNOWMAN_SCALE, snow_field, Vector2(rest_x, rest_z), 0.4)
	add_child(snowman)
	snowman.clicked.connect(_on_snowman_clicked)
	snowman.landed.connect(_on_snowman_landed)
	imported.free()
	snow_field.blocked_circles.append(Vector3(rest_x, rest_z, 0.13))
	_solid_rects.append(Rect2(rest_x - 0.07, rest_z - 0.07, 0.14, 0.14))


func _build_gifts() -> void:
	var packed := _load_packed("gifts")
	if packed == null:
		return
	var imported := packed.instantiate()
	var index := 0
	for child in imported.get_children():
		var source := child as MeshInstance3D
		if source == null or source.mesh == null:
			continue
		index += 1
		var home_x := source.position.x * BACKDROP_SCALE + LAYOUT_ORIGIN.x
		var home_z := source.position.z * BACKDROP_SCALE + LAYOUT_ORIGIN.z
		var gift := YuleGift.new()
		gift.configure(source.mesh, _painted_material, "Yule_Gift_%02d" % index, GIFT_SCALE, snow_field, float(index - 1) * 1.37)
		gift.solid_rects = _solid_rects.duplicate()
		add_child(gift)
		gift.set_home(home_x, home_z)
		gift.picked_up.connect(_on_gift_grabbed)
		gift.released.connect(_on_gift_released)
		gift.floor_bounced.connect(_on_gift_bounced)
		gift.stack_bounced.connect(_on_gift_stack_bounced)
		gift.collided.connect(_on_gift_collided)
		# The diorama steps every parcel and then solves parcel-to-parcel
		# contacts in one ordered pass; no autonomous tick can race the solver.
		gift.set_process(false)
		gifts.append(gift)
	imported.free()
	# Separate any parcel pair whose true rotated footprints overlap at spawn
	# (authored G03/G04 touch by ~1.2 cm). Relaxation nudges each by <7 mm and
	# rewrites home_xz so R / reset_props always restores this clean layout.
	_relax_initial_gift_layout()


# ------------------------------------------------------------------------------
# Atmosphere: a cold blue night with warm practical lights
# ------------------------------------------------------------------------------

func _build_environment() -> void:
	_painted_material = _make_painted_material()
	sky_material = ShaderMaterial.new()
	sky_material.resource_name = "Yule | Analytic aurora & 24h celestial dome"
	sky_material.shader = load("res://shaders/yule_aurora_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.background_energy_multiplier = 1.0
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.66, 0.90)
	environment.ambient_light_energy = 0.32
	environment.ambient_light_sky_contribution = 0.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.97
	environment.tonemap_white = 6.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.54
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.06
	environment.glow_hdr_threshold = 0.86
	environment.glow_hdr_scale = 2.0
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.set_glow_level(1, 0.0)
	environment.set_glow_level(2, 0.35)
	environment.set_glow_level(3, 0.65)
	environment.set_glow_level(4, 0.85)
	environment.set_glow_level(5, 0.55)
	environment.set_glow_level(6, 0.30)
	# The project ships the portable GL Compatibility renderer. True volumetric
	# fog is Forward+ only, so it is enabled only when that renderer is active;
	# on Compatibility, YuleLightShafts gives the windows atmospheric depth.
	var rendering_method := RenderingServer.get_current_rendering_method()
	if rendering_method == "forward_plus":
		environment.volumetric_fog_enabled = true
		environment.volumetric_fog_density = 0.018
		environment.volumetric_fog_albedo = Color(0.64, 0.76, 0.95)
		environment.volumetric_fog_emission = Color(0.025, 0.04, 0.085)
		environment.volumetric_fog_emission_energy = 0.35
		environment.volumetric_fog_anisotropy = 0.38
		environment.volumetric_fog_length = 9.0
		environment.volumetric_fog_detail_spread = 2.4
		environment.volumetric_fog_ambient_inject = 0.30
		environment.volumetric_fog_sky_affect = 0.18
		environment.ssao_enabled = true
		environment.ssao_radius = 0.28
		environment.ssao_intensity = 1.7
		environment.ssao_power = 1.4
		environment.ssao_detail = 0.6
	environment.adjustment_enabled = true
	environment.adjustment_brightness = 1.02
	environment.adjustment_contrast = 1.045
	environment.adjustment_saturation = 1.06
	world_environment = WorldEnvironment.new()
	world_environment.name = "Yule_WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)


func _build_snow_terrain() -> void:
	snow_field = YuleSnowField.new()
	snow_field.RECOVERY_SECONDS = snow_recovery_seconds
	add_child(snow_field)


func _make_window_cookie() -> ImageTexture:
	# Tall arched casement with a central mullion and two transoms. The warm
	# projector texture gives each Volumetric Fog shaft a recognisable window shape.
	var width := 96
	var height := 128
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		var ny := (float(y) + 0.5) / float(height) * 2.0 - 1.0
		for x in width:
			var nx := (float(x) + 0.5) / float(width) * 2.0 - 1.0
			# Rounded romanesque top, softly antialiased shoulders.
			var half_width := 0.78
			var arch := 0.0
			if ny < -0.22:
				var d := (ny + 0.22) / 0.76
				arch = sqrt(maxf(0.0, 1.0 - d * d)) * 0.78
				half_width = arch
			var dx := absf(nx)
			var inside := smoothstep(half_width + 0.035, half_width - 0.035, dx) * smoothstep(0.94, 0.87, absf(ny))
			# Keep the very top of the arch gently rounded too.
			if ny < -0.22:
				inside *= smoothstep(-0.995, -0.955, ny)
			var vertical_bar := smoothstep(0.064, 0.032, dx)
			var horizontal_bar := smoothstep(0.049, 0.020, absf(ny - 0.24)) + smoothstep(0.036, 0.014, absf(ny + 0.37))
			var frame := clampf(vertical_bar + horizontal_bar, 0.0, 1.0)
			var panes := inside * (1.0 - frame)
			# Gentle bloom at the centre of the mullions looks like frosted glass.
			var glazing := 0.74 + 0.26 * (1.0 - absf(nx)) * (1.0 - absf(ny) * 0.45)
			var warm := clampf(panes * glazing, 0.0, 1.0)
			image.set_pixel(x, y, Color(warm, warm * 0.94, warm * 0.84, 1.0))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _build_lights() -> void:
	# A complete celestial pair. Positions and energies are driven by
	# YuleCelestial; both are real DirectionalLight3D sources with shadows.
	sun_light = DirectionalLight3D.new()
	sun_light.name = "Sun_Directional"
	sun_light.light_color = Color(1.0, 0.90, 0.78)
	sun_light.light_energy = 0.0
	sun_light.light_specular = 0.38
	sun_light.shadow_enabled = true
	sun_light.shadow_blur = 1.2
	sun_light.directional_shadow_max_distance = 9.0
	sun_light.light_volumetric_fog_energy = 0.55
	sun_light.visible = false
	add_child(sun_light)

	moon_light = DirectionalLight3D.new()
	moon_light.name = "Moonlight_Key"
	moon_light.rotation_degrees = Vector3(-43.0, -31.0, 0.0)
	moon_light.light_color = Color(0.55, 0.71, 1.0)
	moon_light.light_energy = 0.11
	moon_light.light_specular = 0.38
	moon_light.shadow_enabled = true
	moon_light.shadow_blur = 1.4
	moon_light.directional_shadow_max_distance = 8.5
	moon_light.light_volumetric_fog_energy = 0.35
	add_child(moon_light)

	# Frost rim: a second, shadowless soft directional helps snow read as a volume.
	rim_light = DirectionalLight3D.new()
	rim_light.name = "BlueHour_Rimfill"
	rim_light.rotation_degrees = Vector3(-24.0, 148.0, 0.0)
	rim_light.light_color = Color(0.42, 0.57, 0.92)
	rim_light.light_energy = 0.02
	rim_light.light_specular = 0.22
	rim_light.shadow_enabled = false
	add_child(rim_light)

	var cookie := _make_window_cookie()
	# Interior spotlights sit behind the casements, aimed outward across the snow.
	# Their projected panes and shadowed shafts do the lighting, not painted decals.
	var placements := [
		{
			"name": "WindowLight_CozyCasement",
			"origin": Vector3(-0.66, 0.085, 0.415),
			"target": Vector3(-0.78, -0.17, 1.08),
			"color": Color(1.0, 0.52, 0.16),
			"energy": 0.46,
			"range": 2.5,
			"angle": 30.0,
			"shadow": true,
		},
		{
			"name": "WindowLight_AtticSpill",
			"origin": Vector3(-0.30, 0.44, 0.42),
			"target": Vector3(-0.18, -0.17, 1.15),
			"color": Color(1.0, 0.44, 0.10),
			"energy": 0.36,
			"range": 2.4,
			"angle": 27.0,
			"shadow": true,
		},
		{
			"name": "WindowLight_ParlourGlow",
			"origin": Vector3(0.02, 0.285, 0.355),
			"target": Vector3(0.22, -0.17, 1.10),
			"color": Color(1.0, 0.58, 0.20),
			"energy": 0.38,
			"range": 2.4,
			"angle": 29.0,
			"shadow": true,
		},
	]
	for placement in placements:
		var light := SpotLight3D.new()
		light.name = placement["name"]
		light.position = placement["origin"]
		light.look_at_from_position(placement["origin"], placement["target"], Vector3.UP)
		light.light_color = placement["color"]
		light.light_energy = placement["energy"]
		light.light_specular = 0.42
		light.spot_range = placement["range"]
		light.spot_attenuation = 1.25
		light.spot_angle = placement["angle"]
		light.spot_angle_attenuation = 1.35
		light.shadow_enabled = placement["shadow"]
		light.shadow_bias = 0.035
		light.shadow_normal_bias = 1.1
		light.light_projector = cookie
		light.light_volumetric_fog_energy = 2.8
		light.add_to_group("yule_window_light")
		add_child(light)
		window_lights.append(light)
		_light_base_energy.append(float(placement["energy"]))

	# Tiny warm practicals just outside the cottage give soft lantern falloff.
	var lanterns := [
		{"name": "Lantern_PorchLeft", "position": Vector3(0.834, 0.255, 1.35), "energy": 0.11, "range": 1.45, "color": Color(1.0, 0.55, 0.22)},
		{"name": "Lantern_PorchRight", "position": Vector3(0.03, 0.25, 0.53), "energy": 0.08, "range": 1.20, "color": Color(1.0, 0.58, 0.25)},
	]
	for entry in lanterns:
		var lantern := OmniLight3D.new()
		lantern.name = entry["name"]
		lantern.position = entry["position"]
		lantern.light_color = entry["color"]
		lantern.light_energy = entry["energy"]
		lantern.light_specular = 0.32
		lantern.omni_range = entry["range"]
		lantern.omni_attenuation = 1.45
		lantern.shadow_enabled = false
		lantern.light_volumetric_fog_energy = 1.4
		lantern.add_to_group("yule_window_light")
		add_child(lantern)
		lantern_lights.append(lantern)
		_light_base_energy.append(float(entry["energy"]))


func _build_weather() -> void:
	snowfall = YuleSnowfall.new()
	snowfall.falling = ambient_snowfall
	add_child(snowfall)


func _build_camera() -> void:
	main_camera = Camera3D.new()
	main_camera.name = "Yule_OrbitCamera"
	main_camera.fov = CAMERA_FOV_DEGREES
	main_camera.near = 0.05
	main_camera.far = 60.0
	main_camera.current = true
	add_child(main_camera)
	_orbit_angle = deg_to_rad(ORBIT_START_DEGREES)
	_apply_orbit_camera()


func _apply_orbit_camera() -> void:
	if not is_instance_valid(main_camera):
		return
	var pitch := deg_to_rad(_camera_pitch_degrees)
	# Pan is stored in the orbit's own horizontal basis so the framing offset
	# turns with the miniature instead of sliding away during a later orbit.
	var target := CAMERA_TARGET + Basis(Vector3.UP, _orbit_angle) * _camera_pan
	var offset := Vector3(sin(_orbit_angle) * cos(pitch), sin(pitch), cos(_orbit_angle) * cos(pitch)) * _camera_distance
	main_camera.look_at_from_position(target + offset, target, Vector3.UP)
	main_camera.fov = CAMERA_FOV_DEGREES
	main_camera.h_offset = CAMERA_H_OFFSET
	if is_instance_valid(_star_pivot):
		_star_pivot.look_at(main_camera.global_position, Vector3.UP, true)
	if is_instance_valid(_star_halo):
		# Keep the additive card behind the opaque mesh so the five-point silhouette
		# remains gold and readable instead of being washed out by its own halo.
		var to_camera := (main_camera.global_position - _star_pivot.global_position).normalized()
		_star_halo.global_position = _star_pivot.global_position - to_camera * 0.025


func _build_astronomy() -> void:
	celestial = YuleCelestial.new()
	add_child(celestial)
	celestial.time_of_day = DEFAULT_TIME_OF_DAY
	celestial.configure(self)
	# The diorama's frame loop is the single clock, so simulation and tests can
	# pause/step the entire sky without a second process racing it.
	celestial.set_process(false)
	celestial.time_changed.connect(_on_celestial_time_changed)
	celestial.flow_changed.connect(_on_celestial_flow_changed)
	_on_celestial_time_changed(celestial.time_of_day)


func _apply_warm_glow() -> void:
	var power := 1.0 if practical_lights_enabled else 0.0
	if is_instance_valid(_painted_material):
		# A tiny ember remains visible when the interior lights are switched off,
		# so the painted material never turns into a flat black silhouette.
		var paint_glow := lerpf(0.10, 1.05, power) * warm_glow
		_painted_material.emission_energy_multiplier = paint_glow
	if is_instance_valid(_tree_material):
		_tree_material.set_shader_parameter("emission_energy", lerpf(0.08, 1.05, power) * warm_glow)
	for i in window_lights.size():
		if i < _light_base_energy.size():
			window_lights[i].visible = practical_lights_enabled
			window_lights[i].light_energy = _light_base_energy[i] * warm_glow * power
	var offset := window_lights.size()
	for i in lantern_lights.size():
		if offset + i < _light_base_energy.size():
			lantern_lights[i].visible = practical_lights_enabled
			lantern_lights[i].light_energy = _light_base_energy[offset + i] * warm_glow * power
	_sync_light_controls()


func _apply_snowfall_amount() -> void:
	if not is_instance_valid(snowfall):
		return
	var mm := snowfall.multimesh
	if mm != null:
		mm.visible_instance_count = int(round(float(YuleSnowfall.FLAKE_COUNT) * snowfall_amount))
	snowfall.falling = ambient_snowfall and snowfall_amount > 0.0


func _solve_gift_contacts() -> void:
	# Soft rounded boxes: equal mass; top contacts are supported vertically,
	# other overlaps receive a symmetric horizontal impulse. Held parcels are
	# intentionally ghosts so a picked-up present can be placed onto a pile.
	var active: Array[YuleGift] = []
	for gift in gifts:
		if not is_instance_valid(gift):
			continue
		gift.supported_by = null
		gift.support_floor_y = -INF
		if not gift.grabbed:
			active.append(gift)
	active.sort_custom(func(a: YuleGift, b: YuleGift) -> bool: return a.center.y < b.center.y)
	# Six relaxation passes settle three-high piles and rotated corner contacts
	# without any node creation inside the hot path; only pass 0 emits impulses.
	for pass_index in 6:
		for i in active.size():
			var lower := active[i]
			for j in range(i + 1, active.size()):
				var upper := active[j]
				if not is_instance_valid(lower) or not is_instance_valid(upper):
					continue
				_resolve_gift_pair(lower, upper, pass_index == 0)
	# Floor safety after horizontal separations, then push resolved centres to
	# the rendered Node3D positions (tick's _apply_transform ran BEFORE this
	# solver — omitting this was why gifts visibly overlapped on screen).
	for gift in active:
		var floor_y := maxf(gift.get_snow_floor_y(), gift.support_floor_y)
		if gift.center.y < floor_y + gift.get_half_height():
			gift.center.y = floor_y + gift.get_half_height()
		gift._apply_transform()
	for gift in gifts:
		if is_instance_valid(gift) and gift.grabbed:
			gift._apply_transform()


func _obb_overlap(a: Dictionary, b: Dictionary) -> Dictionary:
	# Separating-axis theorem for two 2D oriented boxes on XZ. Returns minimum
	# translation vector pointing from box a toward box b, or {} if disjoint.
	var au: Vector2 = a["u"]
	var av: Vector2 = a["v"]
	var bu: Vector2 = b["u"]
	var bv: Vector2 = b["v"]
	var ah_x := float(a["hx"])
	var ah_z := float(a["hz"])
	var bh_x := float(b["hx"])
	var bh_z := float(b["hz"])
	var d: Vector2 = (b["center"] as Vector2) - (a["center"] as Vector2)
	var axes := [au, av, bu, bv]
	var min_ov := INF
	var best_ax := Vector2.ZERO
	for item in axes:
		var ax: Vector2 = item
		var ra := ah_x * absf(au.dot(ax)) + ah_z * absf(av.dot(ax))
		var rb := bh_x * absf(bu.dot(ax)) + bh_z * absf(bv.dot(ax))
		var proj_d := d.dot(ax)
		var ov := ra + rb - absf(proj_d)
		if ov <= 0.0:
			return {}
		if ov < min_ov:
			min_ov = ov
			best_ax = ax * (signf(proj_d) if absf(proj_d) > 0.000001 else 1.0)
	return {"overlap": min_ov, "normal": Vector3(best_ax.x, 0.0, best_ax.y)}


func _relax_initial_gift_layout() -> void:
	# Resolve the one authored overlap (G03/G04 ~1.28 cm) with sub-millimetre
	# symmetric nudges so the layout matches the original model while resting
	# with zero gift-to-gift penetration. Reset homes to this clean state.
	for _pass_index in 12:
		for i in gifts.size():
			var a := gifts[i]
			for j in range(i + 1, gifts.size()):
				var b := gifts[j]
				if a.get_top_y() <= b.get_bottom_y() or b.get_top_y() <= a.get_bottom_y():
					continue
				var contact := _obb_overlap(a.get_obb(), b.get_obb())
				if contact.is_empty():
					continue
				var n: Vector3 = contact["normal"]
				var push := (float(contact["overlap"]) + 0.0006) * 0.5
				a.center -= n * push
				b.center += n * push
				a._resolve_walls()
				b._resolve_walls()
	for gift in gifts:
		gift.home_xz = Vector2(gift.center.x, gift.center.z)
		gift.reset_to_home()


func _resolve_gift_pair(lower: YuleGift, upper: YuleGift, allow_impulse: bool) -> void:
	if lower.grabbed or upper.grabbed:
		return
	if upper.get_top_y() <= lower.get_bottom_y():
		return
	if upper.get_bottom_y() >= lower.get_top_y() + 0.004:
		# Rebounding or passing above the support: no physical overlap.
		return
	var contact := _obb_overlap(lower.get_obb(), upper.get_obb())
	if contact.is_empty():
		return
	var centre_gap := upper.center.y - lower.center.y
	var bottom_gap := upper.get_bottom_y() - lower.get_top_y()
	# A parcel supported on a neighbour's top: resting on its top face, or just
	# fell onto it this step (continuous collision via prev_bottom_y so fast
	# drops cannot tunnel through). Shallow vertical overlap from a side nudge
	# instead separates horizontally.
	var shoulder_top := lower.get_top_y() - minf(lower.get_half_height() * 0.30, 0.012)
	var is_on_top := centre_gap > 0.0 and bottom_gap <= 0.004 and (upper.get_bottom_y() >= shoulder_top or (upper.prev_bottom_y >= lower.get_top_y() - 0.004 and upper.get_bottom_y() >= lower.get_bottom_y() + lower.get_half_height() * 0.45))
	if is_on_top:
		upper.supported_by = lower
		upper.support_floor_y = maxf(upper.support_floor_y, lower.get_top_y())
		var penetration := -bottom_gap
		if penetration > 0.0:
			upper.center.y += penetration
		var relative_vy := upper.velocity.y - lower.velocity.y
		if relative_vy >= 0.0:
			return
		var impact := -relative_vy
		if allow_impulse and impact > 0.34:
			# Elastic two-body impulse. A lower parcel that is already resting
			# transfers its weight through the snow instead of being driven
			# through the floor; an airborne lower parcel is genuinely launched.
			var jolt := (1.0 + GIFT_STACK_RESTITUTION) * impact * 0.5
			var floor_gap := lower.center.y - lower.get_half_height() - lower.get_snow_floor_y()
			var lower_resting := lower.velocity.y > -0.06 and (floor_gap < 0.006 or is_instance_valid(lower.supported_by))
			if lower_resting:
				upper.velocity.y = impact * GIFT_STACK_RESTITUTION
			else:
				upper.velocity.y += jolt
				lower.velocity.y -= jolt
			upper.register_support_impact(lower, impact)
		else:
			upper.velocity.y = maxf(upper.velocity.y, lower.velocity.y)
		return
	# Side-by-side contact: separate along the exact OBB minimum-penetration axis.
	var normal: Vector3 = contact["normal"]
	var penetration_side := float(contact["overlap"]) + 0.0004
	upper.center += normal * penetration_side * 0.5
	lower.center -= normal * penetration_side * 0.5
	var approaching := (upper.velocity - lower.velocity).dot(normal)
	if approaching < 0.0 and allow_impulse:
		var impact_side := -approaching
		if impact_side > 0.05:
			var impulse := (1.0 + GIFT_SIDE_RESTITUTION) * impact_side * 0.5
			upper.velocity += normal * impulse
			lower.velocity -= normal * impulse
		if impact_side > 0.06:
			upper.register_side_collision(lower, impact_side)
	# Keep both parcels inside the tray and outside the toy cottage.
	upper._resolve_walls()
	lower._resolve_walls()


# ------------------------------------------------------------------------------
# Frame loop and UI
# ------------------------------------------------------------------------------

func _process(delta: float) -> void:
	# Q/E remains available as a keyboard alternative to left-drag orbit.
	var orbit_direction := 0.0
	if Input.is_key_pressed(KEY_Q):
		orbit_direction -= 1.0
	if Input.is_key_pressed(KEY_E):
		orbit_direction += 1.0
	if orbit_direction != 0.0:
		_orbit_angle = wrapf(_orbit_angle + orbit_direction * deg_to_rad(ORBIT_KEY_SPEED_DEGREES) * delta, -PI, PI)
		_apply_orbit_camera()
	if is_instance_valid(tree_dressing):
		tree_dressing.advance(delta)
	# Ordered elastic parcel simulation: integrate each soft body, then solve
	# horizontal bumps and vertical support contacts in the diorama's frame.
	for gift in gifts:
		if is_instance_valid(gift):
			gift.tick(delta)
	_solve_gift_contacts()
	_flicker_time += delta
	# Candleglow: tiny, slow, incommensurate variations; never a strobe.
	for i in lantern_lights.size():
		var base_index := window_lights.size() + i
		if base_index < _light_base_energy.size():
			var wave := sin(_flicker_time * 5.3 + float(i) * 2.4) * 0.035 + sin(_flicker_time * 11.7 + float(i) * 0.8) * 0.018
			lantern_lights[i].light_energy = _light_base_energy[base_index] * warm_glow * (1.0 + wave) if practical_lights_enabled else 0.0
	if is_instance_valid(_held_gift):
		var vp := get_viewport()
		if vp != null:
			_pointer_position = vp.get_mouse_position()
		_held_gift.set_hold_target(_held_target_from_screen(_pointer_position))
	# Keep the time strip moving while the 24h observer clock advances.
	if is_instance_valid(celestial):
		celestial.step(delta)
		if not _time_drag_active and is_instance_valid(_time_slider):
			_time_slider.set_value_no_signal(celestial.time_of_day)
			_refresh_clock_labels()


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	hud.name = "Yule_Hud"
	hud.layer = 20
	add_child(hud)
	var root := Control.new()
	root.name = "HudRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(root)
	_hud_root = root

	var title := Label.new()
	title.name = "Title"
	title.text = "雪夜 · 炉火小栈"
	title.position = Vector2(22, 15)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color("#fff0d2"))
	title.add_theme_color_override("font_shadow_color", Color(0.02, 0.04, 0.10, 0.9))
	title.add_theme_constant_override("shadow_offset_x", 1)
	title.add_theme_constant_override("shadow_offset_y", 2)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(title)

	var eyebrow := Label.new()
	eyebrow.name = "Eyebrow"
	eyebrow.text = "YULE HEARTH   /   WINTER DIORAMA"
	eyebrow.position = Vector2(24, 42)
	eyebrow.add_theme_font_size_override("font_size", 7)
	eyebrow.add_theme_color_override("font_color", Color(0.90, 0.72, 0.46, 0.92))
	eyebrow.add_theme_color_override("font_shadow_color", Color(0.02, 0.04, 0.10, 0.82))
	eyebrow.add_theme_constant_override("shadow_offset_x", 1)
	eyebrow.add_theme_constant_override("shadow_offset_y", 1)
	eyebrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(eyebrow)

	var accent := ColorRect.new()
	accent.name = "WarmAccent"
	accent.color = Color(0.91, 0.62, 0.32, 0.9)
	accent.position = Vector2(24, 57)
	accent.size = Vector2(24, 2)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(accent)

	# Small weather badge, tucked under the scene switcher and left of the hide button.
	var badge := Label.new()
	badge.name = "WeatherBadge"
	badge.text = "❄  细雪  ·  -6°C"
	badge.position = Vector2(516, 45)
	badge.add_theme_font_size_override("font_size", 8)
	badge.add_theme_color_override("font_color", Color(0.80, 0.90, 1.0, 0.85))
	badge.add_theme_color_override("font_shadow_color", Color(0.02, 0.04, 0.10, 0.9))
	badge.add_theme_constant_override("shadow_offset_x", 1)
	badge.add_theme_constant_override("shadow_offset_y", 1)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(badge)
	_build_observatory_dock(root)
	_interface_toggle_button = _make_dock_button("隐藏", 38, false)
	_interface_toggle_button.name = "ToggleInterfaceButton"
	_interface_toggle_button.anchor_left = 1.0
	_interface_toggle_button.anchor_right = 1.0
	_interface_toggle_button.offset_left = -52.0
	_interface_toggle_button.offset_right = -12.0
	_interface_toggle_button.offset_top = 43.0
	_interface_toggle_button.offset_bottom = 62.0
	_interface_toggle_button.tooltip_text = "隐藏全部界面（H）；保留此按钮用于恢复"
	_interface_toggle_button.pressed.connect(toggle_interface)
	root.add_child(_interface_toggle_button)


func _make_dock_separator() -> ColorRect:
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 1)
	rule.color = Color(0.55, 0.75, 0.88, 0.16)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rule


func _build_observatory_dock(root: Control) -> void:
	# Right-hand "observatory" sidebar. Keeping the controls off the bottom
	# strip leaves the thick snow field, gifts and tree unobstructed. The
	# camera's small h_offset balances the composition for this panel.
	var dock := PanelContainer.new()
	dock.name = "CelestialLightDock"
	dock.anchor_left = 1.0
	dock.anchor_right = 1.0
	dock.anchor_top = 0.0
	dock.anchor_bottom = 0.0
	dock.offset_left = -200.0
	dock.offset_right = -12.0
	dock.offset_top = 78.0
	dock.offset_bottom = 232.0
	dock.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.047, 0.100, 0.90)
	style.border_color = Color(0.45, 0.78, 0.87, 0.38)
	style.set_border_width_all(1)
	style.border_width_top = 2
	style.shadow_color = Color(0.0, 0.015, 0.05, 0.46)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0, 3)
	style.set_corner_radius_all(13)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	dock.add_theme_stylebox_override("panel", style)
	root.add_child(dock)
	_observatory_dock = dock

	var rows := VBoxContainer.new()
	rows.name = "ObservatoryRows"
	rows.add_theme_constant_override("separation", 3)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.add_child(rows)
	_observatory_rows = rows

	var title_row := HBoxContainer.new()
	title_row.name = "ObservatoryHeader"
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(title_row)
	_observatory_header = title_row
	title_row.add_child(_make_dock_label("天光台", 0, Color("#ffe2a6"), 11))
	var header_spacer := Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(header_spacer)
	title_row.add_child(_make_dock_label("日月 · 灯火", 0, Color(0.63, 0.82, 0.90, 0.78), 7))
	_dock_toggle_button = _make_dock_button("—", 22, false)
	_dock_toggle_button.name = "ToggleObservatoryButton"
	_dock_toggle_button.tooltip_text = "折叠 / 展开天光台（B）"
	_dock_toggle_button.pressed.connect(toggle_observatory)
	title_row.add_child(_dock_toggle_button)
	rows.add_child(_make_dock_separator())

	var sun_header := HBoxContainer.new()
	sun_header.name = "SunMoonHeader"
	sun_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(sun_header)
	sun_header.add_child(_make_dock_label("日月", 0, Color("#ffd591"), 9))
	var sun_spacer := Control.new()
	sun_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sun_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sun_header.add_child(sun_spacer)
	_phase_label = _make_dock_label("极光夜", 48, Color("#9cf4da"), 8)
	_phase_label.name = "SkyPhaseLabel"
	_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sun_header.add_child(_phase_label)

	var time_row := HBoxContainer.new()
	time_row.name = "SunMoonRow"
	time_row.add_theme_constant_override("separation", 5)
	time_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(time_row)
	_time_slider = HSlider.new()
	_time_slider.name = "TimeOfDaySlider"
	_time_slider.min_value = 0.0
	_time_slider.max_value = 24.0
	_time_slider.step = 0.05
	_time_slider.value = DEFAULT_TIME_OF_DAY
	_time_slider.custom_minimum_size = Vector2(56, 17)
	_time_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_time_slider.focus_mode = Control.FOCUS_NONE
	_time_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_time_slider.tooltip_text = "拖动调节 0–24 时；日月方向、极光与窗光会一起变化"
	_time_slider.add_theme_stylebox_override("slider", _make_slider_track(Color(0.24, 0.34, 0.52, 0.78)))
	_time_slider.add_theme_stylebox_override("grabber_area", _make_slider_track(Color(0.97, 0.68, 0.33, 0.95)))
	_time_slider.add_theme_stylebox_override("grabber_area_highlight", _make_slider_track(Color(1.0, 0.80, 0.48, 1.0)))
	time_row.add_child(_time_slider)
	_clock_label = _make_dock_label("22:00", 34, Color("#fff1d0"), 9)
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_row.add_child(_clock_label)
	_flow_button = _make_dock_button("自动流转", 50, true)
	_flow_button.name = "TimeFlowButton"
	_flow_button.tooltip_text = "让日月与天空自动走过24小时"
	time_row.add_child(_flow_button)
	rows.add_child(_make_dock_separator())

	var light_header := HBoxContainer.new()
	light_header.name = "PracticalLightsHeader"
	light_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(light_header)
	light_header.add_child(_make_dock_label("灯火", 0, Color("#ffd591"), 9))
	var light_spacer := Control.new()
	light_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	light_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	light_header.add_child(light_spacer)
	light_header.add_child(_make_dock_label("窗暖光  /  星常亮", 0, Color(0.73, 0.84, 0.91, 0.68), 7))

	var light_row := HBoxContainer.new()
	light_row.name = "PracticalLightsRow"
	light_row.add_theme_constant_override("separation", 6)
	light_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(light_row)
	_window_button = _make_dock_button("窗灯 开", 70, true)
	_window_button.name = "WindowLightsButton"
	_window_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window_button.tooltip_text = "切换三盏窗光、门廊灯与暖窗自发光"
	light_row.add_child(_window_button)
	_fairy_button = _make_dock_button("彩灯 闪亮", 70, true)
	_fairy_button.name = "FairyLightsButton"
	_fairy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fairy_button.tooltip_text = "切换树上的36颗彩色灯珠；树顶星始终常亮"
	light_row.add_child(_fairy_button)

	var glow_row := HBoxContainer.new()
	glow_row.name = "WarmGlowRow"
	glow_row.add_theme_constant_override("separation", 7)
	glow_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(glow_row)
	glow_row.add_child(_make_dock_label("暖光", 0, Color("#b9cbe8"), 8))
	_glow_slider = HSlider.new()
	_glow_slider.name = "WarmGlowSlider"
	_glow_slider.min_value = 0.4
	_glow_slider.max_value = 2.0
	_glow_slider.step = 0.05
	_glow_slider.value = warm_glow
	_glow_slider.custom_minimum_size = Vector2(70, 17)
	_glow_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_glow_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_glow_slider.focus_mode = Control.FOCUS_NONE
	_glow_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_glow_slider.tooltip_text = "暖灯亮度 40%–200%；不影响雪花或星星常亮"
	_glow_slider.add_theme_stylebox_override("slider", _make_slider_track(Color(0.24, 0.34, 0.52, 0.78)))
	_glow_slider.add_theme_stylebox_override("grabber_area", _make_slider_track(Color(1.0, 0.56, 0.28, 0.96)))
	_glow_slider.add_theme_stylebox_override("grabber_area_highlight", _make_slider_track(Color(1.0, 0.74, 0.42, 1.0)))
	glow_row.add_child(_glow_slider)
	_glow_label = _make_dock_label("100%", 30, Color("#ffd6a0"), 8)
	_glow_label.name = "WarmGlowReadout"
	_glow_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	glow_row.add_child(_glow_label)
	rows.add_child(_make_dock_separator())

	# Signals connect after initial values so building the UI never toggles
	# production state. Ranges use no-signal setters during sync.
	_time_slider.value_changed.connect(_on_time_slider_changed)
	_time_slider.drag_started.connect(_on_time_drag_started)
	_time_slider.drag_ended.connect(_on_time_drag_ended)
	_flow_button.toggled.connect(_on_flow_button_toggled)
	_glow_slider.value_changed.connect(_on_glow_slider_changed)
	_window_button.toggled.connect(_on_window_button_toggled)
	_fairy_button.toggled.connect(_on_fairy_button_toggled)
	_sync_light_controls()
	_refresh_clock_labels()
	_set_observatory_expanded(true)


func _build_celestial_dock(root: Control) -> void:
	# Compact two-row observatory strip. It floats above the hint pill so the
	# entire imported village stays visible, and it consumes GUI clicks so
	# touching a slider never carves the snow behind it.
	var dock := PanelContainer.new()
	dock.name = "CelestialLightDock"
	dock.anchor_left = 0.5
	dock.anchor_right = 0.5
	dock.anchor_top = 1.0
	dock.anchor_bottom = 1.0
	dock.offset_left = -300.0
	dock.offset_right = 300.0
	dock.offset_top = -102.0
	dock.offset_bottom = -37.0
	dock.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.047, 0.100, 0.91)
	style.border_color = Color(0.47, 0.72, 0.83, 0.36)
	style.set_border_width_all(1)
	style.border_width_top = 2
	style.border_color = Color(0.47, 0.72, 0.83, 0.36)
	style.set_corner_radius_all(14)
	style.shadow_color = Color(0.0, 0.015, 0.05, 0.42)
	style.shadow_size = 7
	style.shadow_offset = Vector2(0, 2)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	dock.add_theme_stylebox_override("panel", style)
	root.add_child(dock)
	var rows := VBoxContainer.new()
	rows.name = "ObservatoryRows"
	rows.add_theme_constant_override("separation", 2)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.add_child(rows)

	var time_row := HBoxContainer.new()
	time_row.name = "SunMoonRow"
	time_row.add_theme_constant_override("separation", 7)
	time_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(time_row)
	time_row.add_child(_make_dock_label("日月", 32, Color("#ffd591"), 10))
	_time_slider = HSlider.new()
	_time_slider.name = "TimeOfDaySlider"
	_time_slider.min_value = 0.0
	_time_slider.max_value = 24.0
	_time_slider.step = 0.05
	_time_slider.value = DEFAULT_TIME_OF_DAY
	_time_slider.custom_minimum_size = Vector2(120, 20)
	_time_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_time_slider.focus_mode = Control.FOCUS_NONE
	_time_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_time_slider.tooltip_text = "拖动调节 0–24 时；日月方向、极光与窗光会一起变化"
	_time_slider.add_theme_stylebox_override("slider", _make_slider_track(Color(0.24, 0.34, 0.52, 0.78)))
	_time_slider.add_theme_stylebox_override("grabber_area", _make_slider_track(Color(0.97, 0.68, 0.33, 0.95)))
	_time_slider.add_theme_stylebox_override("grabber_area_highlight", _make_slider_track(Color(1.0, 0.80, 0.48, 1.0)))
	time_row.add_child(_time_slider)
	_clock_label = _make_dock_label("22:00", 44, Color("#fff1d0"), 10)
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_row.add_child(_clock_label)
	_flow_button = _make_dock_button("自动流转", 68, true)
	_flow_button.name = "TimeFlowButton"
	_flow_button.tooltip_text = "让日月与天空自动走过24小时"
	time_row.add_child(_flow_button)
	_phase_label = _make_dock_label("极光夜", 56, Color("#9cf4da"), 9)
	_phase_label.name = "SkyPhaseLabel"
	_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_row.add_child(_phase_label)

	var light_row := HBoxContainer.new()
	light_row.name = "PracticalLightsRow"
	light_row.add_theme_constant_override("separation", 7)
	light_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(light_row)
	light_row.add_child(_make_dock_label("灯光", 32, Color("#ffd591"), 10))
	_window_button = _make_dock_button("窗灯 开", 68, true)
	_window_button.name = "WindowLightsButton"
	_window_button.tooltip_text = "切换三盏窗光、门廊灯与暖窗自发光"
	light_row.add_child(_window_button)
	_fairy_button = _make_dock_button("彩灯 闪亮", 80, true)
	_fairy_button.name = "FairyLightsButton"
	_fairy_button.tooltip_text = "切换树上的36颗彩色灯珠；星顶始终常亮"
	light_row.add_child(_fairy_button)
	light_row.add_child(_make_dock_label("亮度", 28, Color("#b9cbe8"), 9))
	_glow_slider = HSlider.new()
	_glow_slider.name = "WarmGlowSlider"
	_glow_slider.min_value = 0.4
	_glow_slider.max_value = 2.0
	_glow_slider.step = 0.05
	_glow_slider.value = warm_glow
	_glow_slider.custom_minimum_size = Vector2(70, 20)
	_glow_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_glow_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_glow_slider.focus_mode = Control.FOCUS_NONE
	_glow_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_glow_slider.tooltip_text = "暖灯亮度 40%–200%；不影响雪花或星星常亮"
	_glow_slider.add_theme_stylebox_override("slider", _make_slider_track(Color(0.24, 0.34, 0.52, 0.78)))
	_glow_slider.add_theme_stylebox_override("grabber_area", _make_slider_track(Color(1.0, 0.56, 0.28, 0.96)))
	_glow_slider.add_theme_stylebox_override("grabber_area_highlight", _make_slider_track(Color(1.0, 0.74, 0.42, 1.0)))
	light_row.add_child(_glow_slider)
	var always_star := _make_dock_label("★ 星星常亮", 78, Color("#ffe08a"), 9)
	always_star.name = "AlwaysBrightStarBadge"
	always_star.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	always_star.tooltip_text = "树顶金色星星拥有独立自发光，不受窗灯开关和彩灯闪烁影响"
	light_row.add_child(always_star)

	# Signals connect after initial values so building the UI never toggles
	# production state. Ranges use no-signal setters during sync.
	_time_slider.value_changed.connect(_on_time_slider_changed)
	_time_slider.drag_started.connect(_on_time_drag_started)
	_time_slider.drag_ended.connect(_on_time_drag_ended)
	_flow_button.toggled.connect(_on_flow_button_toggled)
	_glow_slider.value_changed.connect(_on_glow_slider_changed)
	_window_button.toggled.connect(_on_window_button_toggled)
	_fairy_button.toggled.connect(_on_fairy_button_toggled)
	_sync_light_controls()
	_refresh_clock_labels()


func _set_observatory_expanded(expanded: bool) -> void:
	_observatory_expanded = expanded
	if is_instance_valid(_observatory_rows) and is_instance_valid(_observatory_header):
		for child in _observatory_rows.get_children():
			if child != _observatory_header:
				(child as Control).visible = expanded
	if is_instance_valid(_observatory_dock):
		_observatory_dock.offset_bottom = _observatory_dock.offset_top + (154.0 if expanded else 40.0)
	if is_instance_valid(_dock_toggle_button):
		_dock_toggle_button.text = "—" if expanded else "+"
		_dock_toggle_button.tooltip_text = "折叠天光台（B）" if expanded else "展开天光台（B）"


func toggle_observatory() -> bool:
	_set_observatory_expanded(not _observatory_expanded)
	return _observatory_expanded


func _set_interface_hidden(hidden: bool) -> void:
	_ui_hidden = hidden
	if is_instance_valid(_hud_root):
		for child in _hud_root.get_children():
			if child != _interface_toggle_button:
				(child as Control).visible = not hidden
	if is_instance_valid(_switcher) and _switcher.has_method("set_ui_hidden"):
		_switcher.call("set_ui_hidden", hidden)
	if is_instance_valid(_interface_toggle_button):
		_interface_toggle_button.text = "显示" if hidden else "隐藏"
		_interface_toggle_button.tooltip_text = "显示全部界面（H）" if hidden else "隐藏全部界面（H）"


func toggle_interface() -> bool:
	_set_interface_hidden(not _ui_hidden)
	return not _ui_hidden


func toggle_scene_tabs() -> bool:
	if is_instance_valid(_switcher) and _switcher.has_method("toggle_tabs"):
		return bool(_switcher.call("toggle_tabs"))
	return false


func _make_dock_label(text: String, min_width: float, color: Color, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(min_width, 17)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_slider_track(color: Color) -> StyleBoxFlat:
	var track := StyleBoxFlat.new()
	track.bg_color = color
	track.set_corner_radius_all(2)
	track.content_margin_top = 2.0
	track.content_margin_bottom = 2.0
	return track


func _make_dock_button(text: String, min_width: float, toggle: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = toggle
	button.custom_minimum_size = Vector2(min_width, 19)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 8)
	button.add_theme_color_override("font_color", Color("#e2ecff"))
	button.add_theme_color_override("font_hover_color", Color("#fff5d9"))
	button.add_theme_color_override("font_pressed_color", Color("#1a1720"))
	button.add_theme_color_override("font_hover_pressed_color", Color("#1a1720"))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.11, 0.18, 0.30, 0.92)
	normal.border_color = Color(0.48, 0.62, 0.84, 0.42)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 6.0
	normal.content_margin_right = 6.0
	normal.content_margin_top = 1.0
	normal.content_margin_bottom = 1.0
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.16, 0.26, 0.41, 0.96)
	hover.border_color = Color(0.68, 0.82, 1.0, 0.68)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(1.0, 0.72, 0.39, 0.96)
	pressed.border_color = Color(1.0, 0.88, 0.64, 0.92)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return button


func _refresh_clock_labels() -> void:
	if not is_instance_valid(celestial):
		return
	if is_instance_valid(_clock_label):
		_clock_label.text = celestial.get_clock_text()
	if is_instance_valid(_phase_label):
		_phase_label.text = celestial.get_phase_name()


func _sync_light_controls() -> void:
	_syncing_lights_ui = true
	if is_instance_valid(_glow_slider):
		_glow_slider.set_value_no_signal(warm_glow)
	if is_instance_valid(_glow_label):
		_glow_label.text = "%d%%" % roundi(warm_glow * 100.0)
	if is_instance_valid(_window_button):
		_window_button.set_pressed_no_signal(practical_lights_enabled)
		_window_button.text = "窗灯 开" if practical_lights_enabled else "窗灯 关"
	if is_instance_valid(_fairy_button):
		_fairy_button.set_pressed_no_signal(fairy_lights_enabled)
		_fairy_button.text = "彩灯 闪亮" if fairy_lights_enabled else "彩灯 关"
	if is_instance_valid(_flow_button) and is_instance_valid(celestial):
		_flow_button.set_pressed_no_signal(celestial.time_flow_enabled)
		_flow_button.text = "流转中" if celestial.time_flow_enabled else "自动流转"
	_syncing_lights_ui = false


func _on_time_slider_changed(value: float) -> void:
	if is_instance_valid(celestial):
		celestial.set_time(value)
	_refresh_clock_labels()


func _on_time_drag_started() -> void:
	_time_drag_active = true


func _on_time_drag_ended(value_changed: bool) -> void:
	_time_drag_active = false
	if value_changed and is_instance_valid(celestial) and is_instance_valid(_time_slider):
		celestial.set_time(_time_slider.value)


func _on_flow_button_toggled(pressed: bool) -> void:
	if _syncing_lights_ui or not is_instance_valid(celestial):
		return
	celestial.set_time_flow(pressed)
	_set_status("日月流转中 · 白昼、晚霞与极光会依次到来" if pressed else "日月流转已暂停 · 拖动时间条观察不同时刻的光")


func _on_glow_slider_changed(value: float) -> void:
	if _syncing_lights_ui:
		return
	warm_glow = value
	_apply_warm_glow()


func _on_window_button_toggled(pressed: bool) -> void:
	if _syncing_lights_ui:
		return
	practical_lights_enabled = pressed
	_set_status("窗灯已点亮 · 暖光从窗格洒向雪地" if pressed else "窗灯已熄灭 · 星星仍然常亮")


func _on_fairy_button_toggled(pressed: bool) -> void:
	if _syncing_lights_ui:
		return
	fairy_lights_enabled = pressed
	_set_status("树上彩灯开始闪亮 · 树顶星星常亮" if pressed else "彩灯已关闭 · 树顶金色星星始终常亮")


func _on_celestial_time_changed(hours: float) -> void:
	if is_instance_valid(_time_slider) and not _time_drag_active:
		_time_slider.set_value_no_signal(hours)
	_refresh_clock_labels()


func _on_celestial_flow_changed(enabled: bool) -> void:
	_sync_light_controls()
	_on_flow_button_toggled(enabled)


func _set_status(text: String) -> void:
	if _status_text == text:
		return
	_status_text = text
	if is_instance_valid(_status_label):
		_status_label.text = text
	tooltip_changed.emit(text)


func _on_viewport_resized() -> void:
	pass


# ------------------------------------------------------------------------------
# Input: mouse hover carving, elastic drag/drop and snowman poking
# ------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		_pointer_position = motion.position
		_pointer_inside = true
		if _right_pan_active:
			pan_by(motion.relative)
			get_viewport().set_input_as_handled()
		elif _left_orbit_pending:
			if not _left_orbit_active and _pointer_position.distance_to(_left_press_origin) >= ORBIT_DRAG_THRESHOLD:
				_left_orbit_active = true
			if _left_orbit_active:
				orbit_by(-motion.relative.x * deg_to_rad(ORBIT_MOUSE_DEGREES_PER_PIXEL))
				pitch_by(-motion.relative.y * PITCH_MOUSE_DEGREES_PER_PIXEL)
				get_viewport().set_input_as_handled()
		elif _stroke_active:
			_extend_snow_stroke(_pointer_position)
		elif not is_instance_valid(_held_gift):
			_update_hover(_pointer_position)
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			_pointer_position = button.position
			_pointer_inside = true
			if button.pressed:
				_handle_left_press(_pointer_position, button.shift_pressed)
			else:
				_handle_left_release()
				_left_orbit_pending = false
				_left_orbit_active = false
			get_viewport().set_input_as_handled()
		elif button.button_index == MOUSE_BUTTON_RIGHT:
			_pointer_position = button.position
			_right_pan_active = button.pressed
			Input.set_default_cursor_shape(Input.CURSOR_DRAG if button.pressed else Input.CURSOR_ARROW)
			get_viewport().set_input_as_handled()
		elif button.pressed and (button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var zoom_step := -0.55 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 0.55
			zoom_by(zoom_step)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			match key.keycode:
				KEY_Q:
					orbit_by(deg_to_rad(-ORBIT_TAP_STEP_DEGREES))
				KEY_E:
					orbit_by(deg_to_rad(ORBIT_TAP_STEP_DEGREES))
				KEY_V:
					reset_view()
				KEY_R:
					reset_props()
				KEY_H:
					toggle_interface()
				KEY_B:
					toggle_observatory()
				KEY_TAB:
					toggle_scene_tabs()
				KEY_SPACE:
					toggle_snowfall()
				_:
					return
			get_viewport().set_input_as_handled()


func _handle_left_press(mouse_position: Vector2, carve_drag: bool = false) -> void:
	_left_orbit_pending = false
	_left_orbit_active = false
	_left_click_carve = false
	_pending_prop_click = ""
	_left_press_origin = mouse_position
	if is_instance_valid(_held_gift):
		# Safety: a press can never leave an older gift stuck to the cursor.
		_held_gift.release()
		return
	var camera := _active_camera()
	if camera == null:
		return
	var ray_origin := camera.project_ray_origin(mouse_position)
	var ray_direction := camera.project_ray_normal(mouse_position).normalized()

	var picked_gift := _pick_gift(ray_origin, ray_direction)
	var tree_distance := _tree_ray_distance(ray_origin, ray_direction)
	var snowman_distance := -1.0
	if is_instance_valid(snowman):
		snowman_distance = snowman.ray_pick_distance(ray_origin, ray_direction)
	# Pick the nearest interactive surface along the ray. The gifts sit close in
	# front of the tree, so a gift-first priority made a generous pick sphere
	# steal clicks aimed at the nearer, clearly visible canopy.
	var gift_distance := INF
	if picked_gift != null:
		gift_distance = picked_gift.ray_pick_distance(ray_origin, ray_direction)
	if picked_gift != null and (tree_distance < 0.0 or gift_distance <= tree_distance) and (snowman_distance < 0.0 or gift_distance <= snowman_distance):
		_begin_gift_drag(picked_gift)
		return

	if is_instance_valid(snowman) and snowman_distance >= 0.0 and (tree_distance < 0.0 or snowman_distance <= tree_distance):
		# Keep a stationary tap responsive, but let a drag starting on a prop
		# turn into an orbit instead of swallowing the gesture on mouse-down.
		_pending_prop_click = "snowman"
		_left_orbit_pending = true
		Input.set_default_cursor_shape(Input.CURSOR_DRAG)
		return

	if tree_distance >= 0.0:
		_pending_prop_click = "tree"
		_left_orbit_pending = true
		Input.set_default_cursor_shape(Input.CURSOR_DRAG)
		return

	# Defer a normal empty click until release. A drag past the threshold orbits;
	# Shift+left keeps the original continuous snow-carving gesture available.
	_stroke_active = false
	var snow_point = _ray_to_snow(mouse_position)
	if carve_drag and snow_point != null:
		var point: Vector3 = snow_point
		snow_field.begin_stroke(Vector2(point.x, point.z))
		_stroke_active = true
		_set_status(TIP_CARVING)
	else:
		_left_orbit_pending = true
		_left_click_carve = snow_point != null
	Input.set_default_cursor_shape(Input.CURSOR_DRAG)


func _handle_left_release() -> void:
	var carve_click := _left_orbit_pending and not _left_orbit_active and _left_click_carve
	var prop_click := _pending_prop_click if _left_orbit_pending and not _left_orbit_active else ""
	_left_orbit_pending = false
	_left_orbit_active = false
	_left_click_carve = false
	_pending_prop_click = ""
	if is_instance_valid(_held_gift):
		_held_gift.release()
		return
	if _stroke_active:
		_stroke_active = false
		snow_field.end_stroke()
		_update_hover(_pointer_position)
	elif carve_click:
		var snow_point = _ray_to_snow(_pointer_position)
		if snow_point != null:
			var point: Vector3 = snow_point
			snow_field.begin_stroke(Vector2(point.x, point.z))
			snow_field.end_stroke()
			_set_status(TIP_CARVING)
	elif prop_click == "snowman" and is_instance_valid(snowman):
		snowman.click()
	elif prop_click == "tree":
		_click_tree()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _extend_snow_stroke(mouse_position: Vector2) -> void:
	var snow_point = _ray_to_snow(mouse_position)
	if snow_point == null:
		snow_field.end_stroke()
		return
	var point: Vector3 = snow_point
	if not snow_field.stroke_to_world(Vector2(point.x, point.z)):
		snow_field.end_stroke()


func _pick_gift(ray_origin: Vector3, ray_direction: Vector3) -> YuleGift:
	var winner: YuleGift = null
	var nearest := INF
	for gift in gifts:
		if not is_instance_valid(gift):
			continue
		var distance := gift.ray_pick_distance(ray_origin, ray_direction)
		if distance >= 0.0 and distance < nearest:
			nearest = distance
			winner = gift
	return winner


func _active_camera() -> Camera3D:
	return main_camera


func _ray_to_snow(mouse_position: Vector2) -> Variant:
	var camera := _active_camera()
	if camera == null:
		return null
	var origin := camera.project_ray_origin(mouse_position)
	var direction := camera.project_ray_normal(mouse_position)
	if absf(direction.y) < 0.0001:
		return null
	var t := (YuleSnowField.SURFACE_Y - origin.y) / direction.y
	if t <= 0.0:
		return null
	# Iteratively intersect the ray with the LIVE sculpted snow skin (ground
	# height + base snow thickness - active carve depth), so strokes land where
	# the cursor visually points on undulating powder rather than on a flat plane.
	var hit := Vector3.ZERO
	var target_y := YuleSnowField.SURFACE_Y
	for _i in 4:
		hit = origin + direction * t
		target_y = snow_field.surface_height(hit.x, hit.z)
		t = (target_y - origin.y) / direction.y
	if t <= 0.0:
		return null
	hit = origin + direction * t
	if not snow_field.is_carvable_point(hit.x, hit.z):
		return null
	return Vector3(hit.x, target_y, hit.z)


func _update_hover(mouse_position: Vector2) -> void:
	var camera := _active_camera()
	if camera == null:
		return
	var origin := camera.project_ray_origin(mouse_position)
	var direction := camera.project_ray_normal(mouse_position).normalized()
	var picked_gift := _pick_gift(origin, direction)
	var gift_distance := INF
	if picked_gift != null:
		gift_distance = picked_gift.ray_pick_distance(origin, direction)
	var tree_distance := _tree_ray_distance(origin, direction)
	var snowman_distance := -1.0
	if is_instance_valid(snowman):
		snowman_distance = snowman.ray_pick_distance(origin, direction)
	var over_gift: YuleGift = null
	if picked_gift != null and (tree_distance < 0.0 or gift_distance <= tree_distance) and (snowman_distance < 0.0 or gift_distance <= snowman_distance):
		over_gift = picked_gift
	_set_hovered_gift(over_gift)
	if over_gift != null:
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
		_set_status(TIP_GIFT_HOVER)
		return
	if is_instance_valid(snowman) and snowman_distance >= 0.0 and (tree_distance < 0.0 or snowman_distance <= tree_distance):
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
		_set_status(TIP_SNOWMAN)
		return
	if tree_distance >= 0.0:
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
		_set_status(TIP_TREE)
		return
	if _ray_to_snow(mouse_position) != null:
		Input.set_default_cursor_shape(Input.CURSOR_DRAG)
		_set_status(TIP_IDLE)
	else:
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
		_set_status(TIP_IDLE)


func _set_hovered_gift(gift: YuleGift) -> void:
	if _hovered_gift == gift:
		return
	_hovered_gift = gift


func _begin_gift_drag(gift: YuleGift) -> void:
	_held_gift = gift
	var camera := _active_camera()
	var forward := -camera.global_transform.basis.z.normalized()
	_hold_distance = (gift.center - camera.global_position).dot(forward) - 0.025
	var target := _held_target_from_screen(_pointer_position)
	Input.set_default_cursor_shape(Input.CURSOR_DRAG)
	gift.grab(target)
	gift.set_hold_target(target)
	_set_status(TIP_GIFT_HOLD)


func _held_target_from_screen(mouse_position: Vector2) -> Vector3:
	var camera := _active_camera()
	if camera == null:
		return Vector3.ZERO
	var origin := camera.project_ray_origin(mouse_position)
	var direction := camera.project_ray_normal(mouse_position).normalized()
	var forward := -camera.global_transform.basis.z.normalized()
	var denom := direction.dot(forward)
	if absf(denom) < 0.0001:
		return Vector3.ZERO
	var t := (_hold_distance - (origin - camera.global_position).dot(forward)) / denom
	var target := origin + direction * t
	target.y += HOLD_LIFT
	return target


func _on_gift_grabbed(gift: YuleGift) -> void:
	if _hovered_gift == gift:
		_hovered_gift = null


func _on_gift_released(gift: YuleGift) -> void:
	if _held_gift == gift:
		_held_gift = null
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_set_status("礼物松开了 · 落下、轻弹、压扁再回弹")


func _on_gift_bounced(gift: YuleGift, _impact_speed: float) -> void:
	if is_instance_valid(gift):
		_set_status("礼物Q弹落地 ×%d · 抓起来再试一次" % gift.bounce_count)


func _on_gift_stack_bounced(gift: YuleGift, support: YuleGift, impact_speed: float) -> void:
	if is_instance_valid(gift) and is_instance_valid(support):
		_set_status("%s · 稳稳叠在 %s 上（%.2f m/s），Q弹传导给下面一份" % [TIP_STACK_HIT, support.label, impact_speed])


func _on_gift_collided(gift_a: YuleGift, gift_b: YuleGift, impact_speed: float) -> void:
	if is_instance_valid(gift_a) and is_instance_valid(gift_b) and impact_speed > 0.12:
		_set_status("两份礼物碰在一起 · 软弹碰撞，可以继续堆叠")


func _on_snowman_clicked(_who: YuleSnowman, count: int) -> void:
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	_set_status("%s · 第 %d 次轻戳" % [TIP_SNOWMAN_HIT, count])


func _on_snowman_landed(_who: YuleSnowman, _impact_speed: float) -> void:
	if _status_text.begins_with(TIP_SNOWMAN_HIT):
		_set_status("雪人软软地落回雪面 · 再点一下试试")


func _tree_ray_distance(origin: Vector3, direction: Vector3) -> float:
	if not is_instance_valid(tree_rig):
		return -1.0
	var xf := tree_rig.global_transform
	var spheres := [
		[Vector3(0.0, 0.085, 0.0), 0.110],
		[Vector3(0.0, 0.210, 0.0), 0.125],
		[Vector3(0.0, 0.340, 0.0), 0.098],
		[Vector3(0.0, 0.450, 0.0), 0.062],
		[Vector3(0.0, 0.535, 0.0), 0.035],
	]
	var nearest := INF
	for entry in spheres:
		var center: Vector3 = xf * (entry[0] as Vector3)
		var radius: float = float(entry[1]) * xf.basis.get_scale().x
		var oc := center - origin
		var along := oc.dot(direction)
		if along < 0.0:
			continue
		var closest_sq := oc.length_squared() - along * along
		if closest_sq <= radius * radius:
			nearest = minf(nearest, along - sqrt(radius * radius - closest_sq))
	return -1.0 if nearest == INF else nearest


func _click_tree() -> void:
	if not is_instance_valid(tree_dressing):
		return
	var bias := 0.35
	if is_instance_valid(main_camera) and is_instance_valid(tree_rig):
		var axis := main_camera.unproject_position(tree_rig.global_position + Vector3(0.0, 0.36 * TREE_SCALE, 0.0))
		bias = clampf((_pointer_position.x - axis.x) / 80.0, -1.0, 1.0)
	tree_dressing.shake(bias)


func _on_tree_shaken(shed_count: int, _remaining_snow: float) -> void:
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	_set_status("圣诞树微微Q弹 · 抖落 %d 片枝头积雪 · 雪又会慢慢积回来" % shed_count)


func _on_tree_snow_changed(_amount: float) -> void:
	pass


# ------------------------------------------------------------------------------
# Small public controls, also used by the integration checks.
# ------------------------------------------------------------------------------

func toggle_snowfall() -> bool:
	ambient_snowfall = not ambient_snowfall
	_apply_snowfall_amount()
	if not ambient_snowfall:
		_set_status(TIP_SNOW_PAUSED)
	else:
		_set_status(TIP_SNOW_RESUMED)
	return ambient_snowfall


func reset_props() -> void:
	if is_instance_valid(_held_gift):
		_held_gift.grabbed = false
		_held_gift = null
	_stroke_active = false
	snow_field.end_stroke()
	for gift in gifts:
		if is_instance_valid(gift):
			gift.reset_to_home()
	if is_instance_valid(snowman):
		snowman.reset_rest()
	if is_instance_valid(tree_dressing):
		tree_dressing.reset_snow(0.18, true)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_set_status(TIP_IDLE)


func orbit_by(angle_radians: float) -> void:
	_orbit_angle = wrapf(_orbit_angle + angle_radians, -PI, PI)
	_apply_orbit_camera()


func pitch_by(angle_degrees: float) -> void:
	_camera_pitch_degrees = clampf(_camera_pitch_degrees + angle_degrees, CAMERA_MIN_PITCH_DEGREES, CAMERA_MAX_PITCH_DEGREES)
	_apply_orbit_camera()


func zoom_by(distance_delta: float) -> void:
	_camera_distance = clampf(_camera_distance + distance_delta, CAMERA_MIN_DISTANCE, CAMERA_MAX_DISTANCE)
	_apply_orbit_camera()


func pan_by(screen_delta: Vector2) -> void:
	if not is_instance_valid(main_camera):
		return
	# Pan in the orbit's local ground plane. Vertical pointer travel is divided
	# by sin(pitch) so it stays predictable at every elevation; _apply then
	# turns this offset with the camera around the fixed diorama centre.
	var pan_scale := _camera_distance / CAMERA_DISTANCE * PAN_WORLD_UNITS_PER_PIXEL
	_camera_pan.x -= screen_delta.x * pan_scale
	_camera_pan.z -= screen_delta.y * pan_scale / maxf(sin(deg_to_rad(_camera_pitch_degrees)), 0.2)
	_camera_pan.x = clampf(_camera_pan.x, -CAMERA_PAN_LIMIT, CAMERA_PAN_LIMIT)
	_camera_pan.z = clampf(_camera_pan.z, -CAMERA_PAN_LIMIT, CAMERA_PAN_LIMIT)
	_apply_orbit_camera()


func _cancel_camera_drags() -> void:
	_left_orbit_pending = false
	_left_orbit_active = false
	_left_click_carve = false
	_pending_prop_click = ""
	_right_pan_active = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func reset_view() -> void:
	_orbit_angle = deg_to_rad(ORBIT_START_DEGREES)
	_camera_pitch_degrees = CAMERA_PITCH_DEGREES
	_camera_distance = CAMERA_DISTANCE
	_camera_pan = Vector3.ZERO
	_cancel_camera_drags()
	_apply_orbit_camera()
	_set_status("视角已复位 · 左键环绕，滚轮缩放，右键平移")


func get_orbit_degrees() -> float:
	return fposmod(rad_to_deg(_orbit_angle), 360.0)


func get_camera_pitch_degrees() -> float:
	if not is_instance_valid(main_camera):
		return 0.0
	var forward := -main_camera.global_transform.basis.z.normalized()
	return rad_to_deg(asin(clampf(-forward.y, -1.0, 1.0)))


func get_status_text() -> String:
	return _status_text


func get_held_gift() -> YuleGift:
	return _held_gift


func simulate_pointer_press(screen_position: Vector2, carve_drag: bool = false) -> void:
	_pointer_position = screen_position
	_handle_left_press(screen_position, carve_drag)


func simulate_pointer_drag(screen_position: Vector2) -> void:
	var relative := screen_position - _pointer_position
	_pointer_position = screen_position
	if _right_pan_active:
		pan_by(relative)
	elif _left_orbit_pending:
		if not _left_orbit_active and screen_position.distance_to(_left_press_origin) >= ORBIT_DRAG_THRESHOLD:
			_left_orbit_active = true
		if _left_orbit_active:
			orbit_by(-relative.x * deg_to_rad(ORBIT_MOUSE_DEGREES_PER_PIXEL))
			pitch_by(-relative.y * PITCH_MOUSE_DEGREES_PER_PIXEL)
	elif _stroke_active:
		_extend_snow_stroke(screen_position)
	elif is_instance_valid(_held_gift):
		_held_gift.set_hold_target(_held_target_from_screen(screen_position))


func simulate_pointer_release() -> void:
	_handle_left_release()
