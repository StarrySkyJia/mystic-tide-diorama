class_name ChristmasLightingModule
extends Node3D

## Twilight lighting module for the Christmas village.
##
## One reusable node owns the blue-hour environment, a shadow-casting cool
## moon key, a shadowless warm fireside bounce and soft sky fill, five warm
## practical lights, their soft alpha-blended lantern/star glow sprites and the
## snow-friendly PBR surface material. The imported model remains untouched;
## the scene simply mounts this module next to it.
##
## `animate_at(t)` drives every light pulse, halo and sky drift from a single
## deterministic clock, so both the live scene and lossless previews agree.
##
## Runtime controls: `set_lights_enabled(bool)` is the master power switch for
## the complete rig (moon, bounce, fill, ambient, practicals, halos and masked
## emission); `set_brightness(0..2)` scales that rig around its calibrated
## 100% look. The aurora backdrop and drifting snow stay alive when lights are
## off, so the silhouette remains readable against the night sky.

const SKY_SHADER := preload("res://shaders/christmas_night_sky.gdshader")
const LOOP_SECONDS := 12.0
const TAU := PI * 2.0
const MIN_BRIGHTNESS := 0.0
const DEFAULT_BRIGHTNESS := 1.0
const MAX_BRIGHTNESS := 2.0

const MOON_COLOR := Color("#a7c5ff")
const MOON_ENERGY := 0.60
const BOUNCE_COLOR := Color("#ffbd91")
const BOUNCE_ENERGY := 0.13
const SKY_FILL_COLOR := Color("#629dff")
const SKY_FILL_ENERGY := 0.11
const AMBIENT_COLOR := Color("#5d7dcc")
const AMBIENT_ENERGY := 0.26

# Positions were picked on the imported OBJ's real triangles, so emitters sit
# exactly on the two street lantern glasses and the modelled gold tree star.
const PRACTICALS := [
	{
		"name": "LaneLanternLight",
		"position": Vector3(0.448, 0.278, 0.444),
		"color": Color("#ffc36d"),
		"energy": 1.08,
		"range": 0.50,
		"attenuation": 1.25,
		"shadow": true,
		"halo": true,
		"halo_position": Vector3(0.446, 0.280, 0.437),
		"halo_size": 0.235,
		"halo_strength": 0.95,
		"pulse": 0.055,
		"phase": 0.30,
		"rate": 2,
	},
	{
		"name": "CourtyardLanternLight",
		"position": Vector3(0.018, 0.261, 0.019),
		"color": Color("#ffc06a"),
		"energy": 0.90,
		"range": 0.39,
		"attenuation": 1.35,
		"shadow": false,
		"halo": true,
		"halo_position": Vector3(0.008, 0.265, -0.001),
		"halo_size": 0.135,
		"halo_strength": 0.88,
		"pulse": 0.065,
		"phase": 1.45,
		"rate": 3,
	},
	{
		"name": "AtelierWindowSpill",
		"position": Vector3(-0.203, 0.365, -0.016),
		"color": Color("#ffab68"),
		"energy": 0.53,
		"range": 0.32,
		"attenuation": 1.55,
		"shadow": false,
		"halo": false,
		"pulse": 0.040,
		"phase": 2.15,
		"rate": 1,
	},
	{
		"name": "PatisserieWindowSpill",
		"position": Vector3(0.153, 0.205, -0.106),
		"color": Color("#ffd084"),
		"energy": 0.79,
		"range": 0.37,
		"attenuation": 1.40,
		"shadow": false,
		"halo": false,
		"pulse": 0.050,
		"phase": 3.40,
		"rate": 2,
	},
	{
		"name": "TreeStarLight",
		"position": Vector3(-0.251, 0.641, 0.331),
		"color": Color("#ffd778"),
		"energy": 0.33,
		"range": 0.23,
		"attenuation": 1.6,
		"shadow": false,
		"halo": true,
		"halo_position": Vector3(-0.254, 0.641, 0.328),
		"halo_size": 0.108,
		"halo_strength": 0.82,
		"pulse": 0.115,
		"phase": 0.85,
		"rate": 4,
	},
]

const SHADOW_BIAS := 0.028
const SHADOW_NORMAL_BIAS := 0.72
const SHADOW_BLUR := 1.35

signal lighting_changed(enabled: bool, brightness: float)

var world_environment: WorldEnvironment
var environment: Environment
var sky: Sky
var sky_material: ShaderMaterial
var moon_key: DirectionalLight3D
var fireside_bounce: DirectionalLight3D
var snow_fill: DirectionalLight3D
var practical_lights: Array[OmniLight3D] = []
var glow_sprites: Array[MeshInstance3D] = []
var surface_material: StandardMaterial3D
var auto_animate := true
var lights_enabled := true
var brightness := DEFAULT_BRIGHTNESS
var _flicker: Array[Dictionary] = []
var _halo_texture: GradientTexture2D
var _time := 0.0


func build(base_texture: Texture2D = null, lit_texture: Texture2D = null) -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	practical_lights.clear()
	glow_sprites.clear()
	_flicker.clear()
	if base_texture != null:
		surface_material = create_surface_material(base_texture, lit_texture)
	_build_environment()
	_build_directional_rig()
	_build_practicals()
	animate_at(0.0)


func _process(delta: float) -> void:
	if not auto_animate:
		return
	_time = fmod(_time + delta, LOOP_SECONDS)
	animate_at(_time)


# ---------------------------------------------------------------------------
# Runtime controls. Setters are idempotent and immediately refresh the live
# rig; the scene listens to `lighting_changed` for its HUD and snow tint.
# ---------------------------------------------------------------------------
func set_lights_enabled(enabled: bool) -> void:
	if lights_enabled == enabled:
		return
	lights_enabled = enabled
	_refresh_lighting()
	lighting_changed.emit(lights_enabled, brightness)


func toggle_lights() -> bool:
	set_lights_enabled(not lights_enabled)
	return lights_enabled


func set_brightness(value: float) -> void:
	var bounded := clampf(value, MIN_BRIGHTNESS, MAX_BRIGHTNESS)
	if is_equal_approx(brightness, bounded):
		return
	brightness = bounded
	_refresh_lighting()
	lighting_changed.emit(lights_enabled, brightness)


func get_light_gain() -> float:
	return brightness if lights_enabled else 0.0


# ---------------------------------------------------------------------------
# Environment + sky.
# ---------------------------------------------------------------------------
func _build_environment() -> void:
	sky_material = ShaderMaterial.new()
	sky_material.resource_name = "ChristmasBlueHourSky"
	sky_material.shader = SKY_SHADER
	sky = Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	environment = Environment.new()
	environment.resource_name = "ChristmasTwilightEnvironment"
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.background_energy_multiplier = 1.0
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = AMBIENT_COLOR
	environment.ambient_light_energy = AMBIENT_ENERGY
	environment.ambient_light_sky_contribution = 0.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.tonemap_exposure = 1.0
	world_environment = WorldEnvironment.new()
	world_environment.name = "ChristmasEnvironment"
	world_environment.environment = environment
	add_child(world_environment)


# ---------------------------------------------------------------------------
# Real-time PBR surface. The supplied atlas is daylight-baked, so the base
# colour is paired with an emissive glazing mask and metallic is forced to 0.
# ---------------------------------------------------------------------------
func create_surface_material(base_texture: Texture2D, lit_texture: Texture2D) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "ChristmasVillageSnowAndStucco"
	# A faint periwinkle tint keeps daylight-baked snow from clipping under the
	# moon key, while warm emissive glazing and practicals still read as amber.
	material.albedo_color = Color("#dbe7f4")
	material.albedo_texture = base_texture
	material.metallic = 0.0
	material.metallic_specular = 0.34
	material.roughness = 0.80
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if lit_texture != null:
		material.emission_enabled = true
		material.emission = Color.WHITE
		material.emission_texture = lit_texture
		material.emission_energy_multiplier = 1.0
		# MULTIPLY keeps unlit snow black while letting the pale-gold glazing
		# texels glow; ADD would lift every texel by the white emission colour.
		material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	return material


# ---------------------------------------------------------------------------
# Three-point twilight rig: cool silver moon key (the only shadow caster),
# warm fireside bounce, and a low blue snow fill.
# ---------------------------------------------------------------------------
func _build_directional_rig() -> void:
	moon_key = DirectionalLight3D.new()
	moon_key.name = "MoonKey"
	moon_key.light_color = MOON_COLOR
	moon_key.light_energy = MOON_ENERGY
	moon_key.shadow_enabled = true
	moon_key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	moon_key.directional_shadow_max_distance = 8.0
	moon_key.shadow_bias = SHADOW_BIAS
	moon_key.shadow_normal_bias = SHADOW_NORMAL_BIAS
	moon_key.shadow_blur = SHADOW_BLUR
	moon_key.light_angular_distance = 1.15
	moon_key.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(moon_key)
	moon_key.look_at_from_position(Vector3(-2.15, 3.05, 2.05), Vector3(0.0, 0.30, 0.0), Vector3.UP)

	fireside_bounce = DirectionalLight3D.new()
	fireside_bounce.name = "FiresideBounce"
	fireside_bounce.light_color = BOUNCE_COLOR
	fireside_bounce.light_energy = BOUNCE_ENERGY
	fireside_bounce.shadow_enabled = false
	fireside_bounce.light_specular = 0.35
	fireside_bounce.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(fireside_bounce)
	fireside_bounce.look_at_from_position(Vector3(2.1, 1.35, 1.55), Vector3(0.0, 0.28, 0.0), Vector3.UP)

	snow_fill = DirectionalLight3D.new()
	snow_fill.name = "SnowSkyFill"
	snow_fill.light_color = SKY_FILL_COLOR
	snow_fill.light_energy = SKY_FILL_ENERGY
	snow_fill.shadow_enabled = false
	snow_fill.light_specular = 0.15
	snow_fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(snow_fill)
	snow_fill.look_at_from_position(Vector3(-1.15, 1.0, -2.15), Vector3(0.0, 0.34, 0.0), Vector3.UP)


# ---------------------------------------------------------------------------
# Practical warmth: omni lanterns + window spills + soft glow proxies.
# ---------------------------------------------------------------------------
func _build_practicals() -> void:
	_halo_texture = _make_halo_texture()
	for preset: Dictionary in PRACTICALS:
		var light := OmniLight3D.new()
		light.name = preset["name"]
		light.position = preset["position"]
		light.light_color = preset["color"]
		light.light_energy = preset["energy"]
		light.omni_range = preset["range"]
		light.omni_attenuation = preset["attenuation"]
		light.shadow_enabled = bool(preset["shadow"])
		if light.shadow_enabled:
			light.shadow_bias = 0.035
			light.shadow_normal_bias = 0.4
			light.shadow_blur = 1.5
		light.light_specular = 0.45
		add_child(light)
		practical_lights.append(light)
		var entry := {
			"light": light,
			"energy": float(preset["energy"]),
			"pulse": float(preset["pulse"]),
			"phase": float(preset["phase"]),
			"rate": int(preset["rate"]),
			"halo_material": null,
			"halo_color": Color(1, 1, 1, 0),
		}
		if bool(preset["halo"]):
			var halo_color: Color = preset["color"].lightened(0.24)
			var sprite := _make_halo(preset["name"].trim_suffix("Light") + "Glow", preset["halo_position"], float(preset["halo_size"]), halo_color, float(preset["halo_strength"]))
			glow_sprites.append(sprite)
			entry["halo_material"] = sprite.material_override as StandardMaterial3D
			entry["halo_color"] = halo_color
			entry["halo_strength"] = float(preset["halo_strength"])
		_flicker.append(entry)


func _make_halo_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.07, 0.18, 0.34, 0.56, 0.78, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.82),
		Color(1.0, 1.0, 1.0, 0.43),
		Color(1.0, 1.0, 1.0, 0.17),
		Color(1.0, 1.0, 1.0, 0.055),
		Color(1.0, 1.0, 1.0, 0.014),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var texture := GradientTexture2D.new()
	texture.resource_name = "ChristmasGlowFalloff"
	texture.width = 96
	texture.height = 96
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	return texture


func _make_halo(halo_name: String, at: Vector3, size: float, color: Color, strength: float) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.resource_name = halo_name + "Material"
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_texture = _halo_texture
	material.albedo_color = Color(color.r, color.g, color.b, strength)
	material.disable_receive_shadows = true
	material.no_depth_test = false
	var quad := QuadMesh.new()
	quad.resource_name = halo_name + "Quad"
	quad.size = Vector2(size, size)
	var instance := MeshInstance3D.new()
	instance.name = halo_name
	instance.mesh = quad
	instance.material_override = material
	instance.position = at
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(instance)
	return instance


# ---------------------------------------------------------------------------
# Deterministic candle-like breathing. Integer harmonics loop in 12 s.
# ---------------------------------------------------------------------------
func animate_at(t: float) -> void:
	_time = fmod(t, LOOP_SECONDS)
	if sky_material != null:
		sky_material.set_shader_parameter("sky_time", _time)
	_refresh_lighting()


func _refresh_lighting() -> void:
	var gain := get_light_gain()
	if environment != null:
		environment.ambient_light_energy = AMBIENT_ENERGY * gain
	if moon_key != null:
		moon_key.light_energy = MOON_ENERGY * gain
	if fireside_bounce != null:
		fireside_bounce.light_energy = BOUNCE_ENERGY * gain
	if snow_fill != null:
		snow_fill.light_energy = SKY_FILL_ENERGY * gain
	if surface_material != null and surface_material.emission_enabled:
		surface_material.emission_energy_multiplier = gain
	var w := TAU * _time / LOOP_SECONDS
	for entry in _flicker:
		var rate := float(entry["rate"])
		var phase := float(entry["phase"])
		# Warm lights breathe slowly; a faint second harmonic avoids a
		# mechanical sine. Peak amplitude stays below each preset's pulse.
		var wave := sin(w * rate + phase) * 0.72 + sin(w * (rate + 2.0) + phase * 1.9) * 0.28
		var factor := 1.0 + float(entry["pulse"]) * wave
		var light := entry["light"] as OmniLight3D
		if light != null:
			light.light_energy = float(entry["energy"]) * factor * gain
		var halo := entry["halo_material"] as StandardMaterial3D
		if halo != null:
			var halo_color: Color = entry["halo_color"]
			var halo_alpha := float(entry["halo_strength"]) * (1.0 + float(entry["pulse"]) * 1.7 * wave) * gain
			halo.albedo_color = Color(halo_color.r, halo_color.g, halo_color.b, clampf(halo_alpha, 0.0, 1.0))


func light_energy_by_name(light_name: String) -> float:
	for light in practical_lights:
		if light != null and light.name == light_name:
			return light.light_energy
	return 0.0
