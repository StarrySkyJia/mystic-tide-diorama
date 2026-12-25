class_name YuleCelestial
extends Node

## YULE HEARTH / one small but complete 24-hour lighting rig.
## A real directional Sun and Moon orbit the diorama; the analytic aurora dome
## blends into daylight with them. The painting itself never changes materials.

signal time_changed(hours: float)
signal flow_changed(enabled: bool)

@export_range(0.0, 24.0, 0.05) var time_of_day := 22.0:
	set(value):
		time_of_day = wrapf(value, 0.0, 24.0)
@export var time_flow_enabled := false
@export_range(0.01, 2.0, 0.01) var flow_speed := 0.36

var daylight := 0.0
var twilight := 0.0
var night_factor := 1.0
var solar_height := 0.0
var lunar_height := 0.0
var sun_azimuth_degrees := 0.0
var moon_azimuth_degrees := 0.0
var sun_v := 0.54
var moon_v := 0.54
var sun_visible := 0.0
var moon_visible := 0.0
var moon_phase := 0.72
var sky_time := 0.0

var sky_material: ShaderMaterial
var environment: Environment
var sun_light: DirectionalLight3D
var moon_light: DirectionalLight3D
var rim_light: DirectionalLight3D


func configure(hearth: YuleHearth) -> void:
	name = "Yule_CelestialRig"
	sky_material = hearth.sky_material
	environment = hearth.environment
	sun_light = hearth.sun_light
	moon_light = hearth.moon_light
	rim_light = hearth.rim_light
	apply()


func _process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.2)
	sky_time += dt
	if time_flow_enabled:
		time_of_day = wrapf(time_of_day + dt * flow_speed, 0.0, 24.0)
		time_changed.emit(time_of_day)
	apply()


func set_time(hours: float) -> void:
	time_of_day = wrapf(hours, 0.0, 24.0)
	apply()
	time_changed.emit(time_of_day)


func set_time_flow(enabled: bool) -> void:
	if time_flow_enabled == enabled:
		return
	time_flow_enabled = enabled
	flow_changed.emit(enabled)


func toggle_time_flow() -> bool:
	set_time_flow(not time_flow_enabled)
	return time_flow_enabled


func get_clock_text() -> String:
	var total_minutes := int(round(time_of_day * 60.0)) % 1440
	return "%02d:%02d" % [total_minutes / 60, total_minutes % 60]


func get_phase_name() -> String:
	if daylight > 0.78:
		return "晴昼"
	if daylight > 0.36:
		return "晨曦" if time_of_day < 12.0 else "暮光"
	if twilight > 0.42:
		return "破晓" if time_of_day < 12.0 else "晚霞"
	if time_of_day < 5.0:
		return "深夜"
	return "极光夜"


func apply() -> void:
	# Solar hour angle: -90° at dawn, 0° at noon, +90° at dusk.
	var angle := (time_of_day - 6.0) / 24.0 * TAU
	solar_height = sin(angle)
	lunar_height = -solar_height
	sun_azimuth_degrees = wrapf((time_of_day - 12.0) / 24.0 * 360.0, -180.0, 180.0)
	# Sky-art azimuths place Moon and Sun inside the visible band above roofs.
	moon_azimuth_degrees = wrapf((time_of_day - 22.0) / 24.0 * 360.0 - 17.0, -180.0, 180.0)
	sun_v = 0.42 + maxf(solar_height, 0.0) * 0.030
	moon_v = 0.37 + maxf(lunar_height, 0.0) * 0.070
	daylight = smoothstep(-0.10, 0.24, solar_height)
	twilight = exp(-pow(solar_height / 0.24, 2.0))
	night_factor = 1.0 - daylight
	sun_visible = smoothstep(-0.035, 0.025, solar_height)
	moon_visible = smoothstep(0.015, 0.12, lunar_height) * (1.0 - daylight * 0.88)

	var sky := sky_material
	if is_instance_valid(sky):
		sky.set_shader_parameter("sky_time", sky_time)
		sky.set_shader_parameter("daylight", daylight)
		sky.set_shader_parameter("twilight", twilight)
		sky.set_shader_parameter("sun_azimuth", deg_to_rad(sun_azimuth_degrees))
		sky.set_shader_parameter("sun_v", sun_v)
		sky.set_shader_parameter("sun_visible", sun_visible)
		sky.set_shader_parameter("moon_azimuth", deg_to_rad(moon_azimuth_degrees))
		sky.set_shader_parameter("moon_v", moon_v)
		sky.set_shader_parameter("moon_visible", moon_visible)
		sky.set_shader_parameter("moon_phase", moon_phase)

	# Real directional sources, simultaneously visible in the art sky above.
	if is_instance_valid(sun_light):
		var sun_alt := deg_to_rad(8.0 + maxf(solar_height, 0.0) * 54.0)
		var az := deg_to_rad(sun_azimuth_degrees)
		var from_sun := Vector3(sin(az) * cos(sun_alt), sin(sun_alt), cos(az) * cos(sun_alt))
		sun_light.visible = daylight > 0.004
		sun_light.look_at_from_position(from_sun * 8.0, Vector3.ZERO, Vector3.UP)
		# Keep a real, dominant noon key while leaving headroom for the warm
		# painted whites; raw 2+ energy on a 0.95 albedo clips the pixel palette.
		sun_light.light_energy = (0.10 + 1.60 * daylight) * smoothstep(0.0, 0.11, solar_height)
		sun_light.light_color = Color(1.0, 0.68, 0.43).lerp(Color(1.0, 0.92, 0.84), smoothstep(0.05, 0.52, solar_height))
		sun_light.light_specular = 0.32
	if is_instance_valid(moon_light):
		var moon_alt := deg_to_rad(12.0 + maxf(lunar_height, 0.0) * 50.0)
		var maz := deg_to_rad(moon_azimuth_degrees)
		var from_moon := Vector3(sin(maz) * cos(moon_alt), sin(moon_alt), cos(maz) * cos(moon_alt))
		moon_light.look_at_from_position(from_moon * 8.0, Vector3.ZERO, Vector3.UP)
		moon_light.light_energy = 0.125 * (1.0 - daylight) * smoothstep(0.02, 0.28, lunar_height)
		moon_light.visible = moon_light.light_energy > 0.001
	if is_instance_valid(rim_light):
		rim_light.light_energy = 0.018 + 0.050 * night_factor + 0.045 * twilight
		rim_light.light_color = Color(0.42, 0.57, 0.92).lerp(Color(1.0, 0.56, 0.42), twilight * 0.72)

	if is_instance_valid(environment):
		var night_ambient := Color(0.48, 0.61, 0.94)
		var day_ambient := Color(0.63, 0.76, 0.96)
		var warm_ambient := Color(0.93, 0.66, 0.56)
		var ambient_color := night_ambient.lerp(day_ambient, daylight).lerp(warm_ambient, twilight * 0.42)
		environment.ambient_light_color = ambient_color
		# Night keeps its full aurora-lamp exposure.  During clear daylight the
		# camera stops down like a real exposure, so the hand-painted roof, snow
		# cutaway and gift colours survive instead of washing into one white plate.
		# Twilight gets a softer landing: golden hour stays luminous but not clipped.
		var clear_sky := daylight * (1.0 - twilight * 0.32)
		environment.ambient_light_energy = lerpf(0.35, 0.57, daylight) + twilight * 0.04
		# Keep the authored dome radiance near its neutral 1.0: overdriving the
		# background to offset world exposure just bleaches the painted sky to
		# white.  The lit diorama stops down; the azure/rose sky stays saturated.
		environment.background_energy_multiplier = lerpf(1.06, 1.0, daylight)
		environment.glow_intensity = lerpf(0.62, 0.16, daylight)
		environment.tonemap_exposure = lerpf(1.04, 0.30, clear_sky)
		environment.adjustment_saturation = lerpf(1.10, 1.08, daylight)
		if environment.volumetric_fog_enabled:
			environment.volumetric_fog_density = lerpf(0.018, 0.008, daylight)
			environment.volumetric_fog_emission_energy = lerpf(0.35, 0.16, daylight)


func get_sky_uniform(name: String) -> Variant:
	if not is_instance_valid(sky_material):
		return null
	return sky_material.get_shader_parameter(name)
