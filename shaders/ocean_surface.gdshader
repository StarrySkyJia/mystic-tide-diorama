shader_type spatial;
// Lit, translucent dielectric. The vertex stage carries the travelling swell;
// fragment normals add wind ripples below one grid cell. Both feed the real
// GGX sun glint, Fresnel sky light and planar object mirror.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.23, 0.72, 0.67, 1.0);
uniform vec4 deep_color : source_color = vec4(0.030, 0.36, 0.42, 1.0);
uniform float ocean_time = 0.0;
uniform float swell_strength = 1.0;
uniform float water_level = 1.12;
uniform float inner_radius = 10.58;
uniform float ellipse_ratio = 0.82;
uniform float clarity_shallow : hint_range(0.0, 0.8) = 0.19;
uniform float clarity_deep : hint_range(0.0, 0.95) = 0.62;
uniform float color_variation : hint_range(0.0, 1.0) = 0.04;
uniform float light_gain : hint_range(0.1, 1.5) = 0.82;
uniform float body_emission : hint_range(0.0, 1.2) = 0.14;
uniform float roughness : hint_range(0.04, 1.0) = 0.22;
uniform float geometry_sheen : hint_range(0.0, 1.0) = 0.76;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.85;
uniform float reflection_distortion : hint_range(0.0, 0.15) = 0.014;
uniform float detail_strength : hint_range(0.0, 2.0) = 1.0;
uniform float glint_strength : hint_range(0.0, 5.0) = 2.4;
uniform float sky_reflection_strength : hint_range(0.0, 2.0) = 0.82;
uniform float crest_scatter_strength : hint_range(0.0, 1.0) = 0.24;
uniform vec4 sky_color : source_color = vec4(0.47, 0.72, 0.91, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.14, 0.45, 0.56, 1.0);
uniform vec3 sun_direction = vec3(-0.311479, 0.809017, 0.498470);
uniform vec3 sun_radiance = vec3(0.7483, 0.6953, 0.8082);
uniform vec3 view_direction = vec3(0.5920, 0.4524, 0.6578);
uniform sampler2D reflection_texture : source_color, filter_linear, repeat_disable;
uniform mat4 reflection_matrix = mat4(1.0);
uniform bool reflection_enabled = false;
const int MAX_RIPPLES = 12;
uniform vec4 ripple_data[MAX_RIPPLES];
uniform vec4 ripple_params[MAX_RIPPLES];
// Live hull state, mirrored by ocean_water.gd::_hull_field on the CPU.
// xy = hull centre in world XZ, z = current speed, w = speed / maximum_speed.
uniform vec4 hull_pos_speed = vec4(0.0, 0.0, 0.0, 0.0);
// xy = forward (toward the bow), zw = starboard, both in world XZ.
uniform vec4 hull_axes = vec4(0.0, -1.0, 1.0, 0.0);
// x = half beam, y = bow distance from the hull centre, z = stern distance.
uniform vec4 hull_dims = vec4(0.535, 1.40, 1.42, 0.0);
// Optional atmospheric coupling used by the foggy exterior diorama.
uniform float atmosphere_strength = 0.0;
uniform vec4 atmosphere_tint : source_color = vec4(0.13, 0.24, 0.33, 1.0);
uniform vec4 atmosphere_sun_color : source_color = vec4(1.0, 0.70, 0.40, 1.0);
uniform float atmosphere_density = 0.17;
uniform float atmosphere_falloff = 0.55;
uniform float atmosphere_ground = 1.10;
uniform float atmosphere_extinction_red = 1.46;
uniform float atmosphere_extinction_blue = 0.74;
uniform vec3 atmosphere_camera = vec3(18.6, 17.2, 21.2);

varying vec3 world_pos;
varying float v_depth;
varying float v_foam;
varying vec2 v_slope;
varying float v_elevation;
varying vec3 v_wave_normal;

float bed_height(vec2 p) {
	float r = length(vec2(p.x / inner_radius, p.y / (inner_radius * ellipse_ratio)));
	float shelf = smoothstep(0.10, 0.90, r);
	return water_level - 0.72 - 2.35 * shelf + 0.08 * sin(p.x * 0.55) * sin(p.y * 0.48);
}

// Real vertex displacement: the same curved phase field is sampled by the CPU
// buoyancy probe. No texture or normal map moves the sea surface.
vec3 base_waves(vec2 p) {
	float t = ocean_time;
	vec2 warp = vec2(
		sin(p.y * 0.34 + 1.6 + t * 0.13) + 0.46 * sin(p.x * 0.19 + p.y * 0.27 + 0.4 - t * 0.09),
		cos(p.x * 0.31 - 0.7 - t * 0.10) + 0.43 * sin(p.y * 0.22 - p.x * 0.17 + 1.3 + t * 0.08)
	);
	vec2 q = p + warp * 0.92;
	vec3 result = vec3(0.0);
	vec2 direction = vec2(0.864, 0.503);
	float frequency = 0.8727;
	float envelope = 0.87 + 0.13 * sin(q.x * 0.27 - q.y * 0.19 + t * 0.23);
	float envelope_gradient = 0.13 * 0.27 * cos(q.x * 0.27 - q.y * 0.19 + t * 0.23);
	float phase = dot(q, direction) * frequency + t * 0.62;
	result.x += sin(phase) * 0.160 * envelope;
	result.yz += direction * (cos(phase) * frequency * 0.160 * envelope);
	result.yz += vec2(envelope_gradient, -envelope_gradient * 0.70) * sin(phase) * 0.160;
	direction = vec2(-0.359, 0.933);
	frequency = 1.3659;
	phase = dot(q, direction) * frequency + t * 0.88;
	result.x += sin(phase) * 0.076;
	result.yz += direction * (cos(phase) * frequency * 0.076);
	direction = vec2(0.200, -0.980);
	frequency = 2.2440;
	phase = dot(q, direction) * frequency + t * 1.16;
	result.x += sin(phase) * 0.033;
	result.yz += direction * (cos(phase) * frequency * 0.033);
	direction = vec2(-0.925, -0.380);
	frequency = 3.8079;
	phase = dot(q, direction) * frequency + t * 1.48;
	result.x += sin(phase) * 0.014;
	result.yz += direction * (cos(phase) * frequency * 0.014);
	return result * swell_strength;
}

vec4 interaction_waves(vec2 p) {
	vec3 result = vec3(0.0);
	float foam = 0.0;
	for (int i = 0; i < MAX_RIPPLES; i++) {
		vec4 data = ripple_data[i];
		float age = data.z;
		vec4 params = ripple_params[i];
		if (age < 0.0 || age > 4.2 || data.w <= 0.001) {
			continue;
		}
		if (age * params.w > 3.0) {
			continue;
		}
		vec2 delta = p - data.xy;
		float distance_to_source = length(delta);
		float travel = age * params.x;
		float offset = distance_to_source - travel;
		if (abs(offset) > params.y * 2.6) {
			continue;
		}
		float packet = exp(-offset * offset / max(0.001, params.y * params.y));
		float decay = exp(-age * params.w) * data.w;
		float phase = offset * params.z;
		float amplitude = 0.075 * packet * decay;
		result.x += sin(phase) * amplitude;
		float derivative = (cos(phase) * params.z - sin(phase) * 2.0 * offset / max(0.001, params.y * params.y)) * amplitude;
		result.yz += delta / max(distance_to_source, 0.001) * derivative;
		foam += packet * decay * (0.30 + 0.20 * cos(phase));
	}
	return vec4(result, foam);
}

// Hull-coupled water: the moving hull physically pushes the surface. A crest
// rides just ahead of the stem and opens into a V, the planking drags the
// surface down along each side, and the wash digs a widening trough behind
// the transom. Everything scales with real speed and vanishes when moored.
float hull_height(vec2 p) {
	float speed_ratio = hull_pos_speed.w;
	float move = smoothstep(0.02, 0.30, speed_ratio);
	if (move <= 0.0001) {
		return 0.0;
	}
	vec2 delta = p - hull_pos_speed.xy;
	float lng = dot(delta, hull_axes.xy);
	float lat = dot(delta, hull_axes.zw);
	float beam = hull_dims.x;
	float bow = hull_dims.y;
	float stern = hull_dims.z;
	// Bow crest: a compact hump hugging the stem. The water the hull displaces
	// rides up beside the planking, not a wide plow wave fanning forward — the
	// dominant wave pattern must read as trailing behind the boat.
	float bow_ahead = lng - (bow + 0.05);
	float bow_width = beam * 0.90 + max(bow_ahead, 0.0) * 0.45;
	float height = 0.115 * speed_ratio
		* exp(-bow_ahead * bow_ahead / 0.36)
		* exp(-lat * lat / max(bow_width * bow_width, 0.0001));
	// Side trough: water dragged down just outside the planking, fading at
	// both ends of the hull instead of stopping with a hard cut.
	float gap = abs(lat) - beam;
	float ends = (1.0 - smoothstep(bow - 0.35, bow + 0.15, lng))
		* (1.0 - smoothstep(stern - 0.35, stern + 0.15, -lng));
	height -= 0.105 * speed_ratio * ends * exp(-gap * gap / 0.36);
	// Stern wash: a widening depression behind the transom, masked so it
	// never leaks forward into the hull.
	float behind = -lng - stern;
	float wash_mask = smoothstep(-0.20, 0.05, behind);
	float wash_center = behind - 0.15;
	float wash_width = beam * 0.62 + max(behind, 0.0) * 0.62;
	height -= 0.155 * speed_ratio * wash_mask
		* exp(-wash_center * wash_center / 0.36)
		* exp(-lat * lat / max(wash_width * wash_width, 0.0001));
	return height * move;
}

// Height plus the analytic-free gradient via central differences on one axis
// each. Three evaluations per vertex keep the shading normal in lockstep with
// the CPU buoyancy probes, which sample the same field through sample_height.
vec3 hull_wave(vec2 p) {
	float height = hull_height(p);
	vec3 result = vec3(height, 0.0, 0.0);
	const float HULL_EPSILON = 0.05;
	result.y = (hull_height(p + vec2(HULL_EPSILON, 0.0)) - height) / HULL_EPSILON;
	result.z = (hull_height(p + vec2(0.0, HULL_EPSILON)) - height) / HULL_EPSILON;
	return result;
}

void vertex() {
	// The lattice is translated to follow the traveller, but waves live in
	// world space. Evaluate the swell at the undisplaced world XZ so the
	// rendered surface, CPU buoyancy and ripple centres share one origin.
	vec3 rest_world = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	vec2 point = rest_world.xz;
	vec3 swell = base_waves(point);
	vec4 interaction = interaction_waves(point);
	vec3 hull = hull_wave(point);
	vec3 wave = swell + interaction.xyz + hull;
	v_foam = interaction.w + max(hull.x, 0.0) * 2.4;
	v_elevation = wave.x;
	VERTEX.y = wave.x;
	v_wave_normal = normalize(vec3(-wave.y, 1.0, -wave.z));
	NORMAL = v_wave_normal;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_slope = wave.yz;
	v_depth = max(0.0, water_level - bed_height(world_pos.xz));
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = hash21(cell);
	float b = hash21(cell + vec2(1.0, 0.0));
	float c = hash21(cell + vec2(0.0, 1.0));
	float d = hash21(cell + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Broad drifts of colour, built from low-contrast rotated noise. Unlike a
// wrapped contour field there is no fold, sharp ridge or directional marble
// line here. Three incommensurate scales and rotations break axis alignment.
float organic_field(vec2 p, float t) {
	vec2 flow = vec2(t * 0.018, -t * 0.012);
	float large = value_noise(vec2(p.x * 0.813 + p.y * 0.582, -p.x * 0.582 + p.y * 0.813) * 0.205 + flow + vec2(3.1, 8.7));
	float middle = value_noise(vec2(p.x * 0.951 - p.y * 0.309, p.x * 0.309 + p.y * 0.951) * 0.47 - flow * 1.7 + vec2(13.4, 2.6));
	float fine = value_noise(vec2(p.x * 0.275 + p.y * 0.962, -p.x * 0.962 + p.y * 0.275) * 0.87 + vec2(-t * 0.023, t * 0.019) + vec2(5.2, 19.6));
	float signal = large * 0.55 + middle * 0.31 + fine * 0.14;
	return smoothstep(0.22, 0.78, signal);
}

// Analytic wind ripples (0.24 .. 1.0 m wavelength). They perturb each
// fragment's normal below the buoyant geometry grid, giving the sea small
// real slopes for GGX glints and Fresnel instead of painting highlights on.
vec2 micro_wave_slope(vec2 p, float t) {
	vec2 slope = vec2(0.0);
	vec2 direction = normalize(vec2(-0.30, -0.954));
	float phase = dot(p, direction) * 6.30 + t * 1.90 + 0.4;
	slope += direction * (cos(phase) * 0.122);
	direction = normalize(vec2(-0.78, -0.626));
	phase = dot(p, direction) * 8.10 + t * 2.35 + 1.7;
	slope += direction * (cos(phase) * 0.101);
	direction = normalize(vec2(-0.976, 0.218));
	phase = dot(p, direction) * 10.40 + t * 2.85 + 2.2;
	slope += direction * (cos(phase) * 0.084);
	direction = normalize(vec2(-0.16, -0.987));
	phase = dot(p, direction) * 12.80 + t * 3.30 + 4.1;
	slope += direction * (cos(phase) * 0.094);
	direction = normalize(vec2(0.53, -0.848));
	phase = dot(p, direction) * 15.70 + t * 3.85 + 5.3;
	slope += direction * (cos(phase) * 0.076);
	direction = normalize(vec2(-0.67, -0.742));
	phase = dot(p, direction) * 18.90 + t * 4.45 + 0.9;
	slope += direction * (cos(phase) * 0.065);
	direction = normalize(vec2(0.26, -0.966));
	phase = dot(p, direction) * 22.40 + t * 5.05 + 3.4;
	slope += direction * (cos(phase) * 0.057);
	direction = normalize(vec2(-0.94, -0.342));
	phase = dot(p, direction) * 26.00 + t * 5.70 + 2.8;
	slope += direction * (cos(phase) * 0.046);
	return slope;
}

void fragment() {
	vec2 p = world_pos.xz;
	vec2 wind_slope = micro_wave_slope(p, ocean_time) * detail_strength;
	vec3 world_normal = normalize(vec3(-v_slope.x - wind_slope.x, 1.0, -v_slope.y - wind_slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(world_normal, 0.0)).xyz);
	float geometric_depth = smoothstep(0.28, 2.70, v_depth);
	float field = organic_field(p, ocean_time);
	// The optical body mixes geometric shoal depth with irregular slow currents,
	// so shallow water remains readable rather than becoming a flat coloured lid.
	float optical_depth = clamp(mix(geometric_depth, field, color_variation), 0.0, 1.0);
	vec3 color = mix(shallow_color.rgb, deep_color.rgb, optical_depth);
	color *= 0.97 + 0.06 * field;
	// Lift the lit shoulders of real displaced swells and cool their troughs.
	// This reads the vertex height and slope, not a scrolling water texture.
	float swell_light = smoothstep(-0.15, 0.17, v_elevation);
	color *= mix(1.0, 0.75 + 0.43 * swell_light, geometry_sheen);
	float foam = clamp(v_foam * 0.62, 0.0, 0.76);
	color = mix(color, vec3(0.76, 0.965, 0.955), foam);
	float alpha = mix(clarity_shallow, clarity_deep, optical_depth * 0.82 + field * 0.18);
	alpha = clamp(alpha + foam * 0.16, 0.0, 0.92);
	// Filtered light inside the transparent body stays cooler than the raw
	// pigment. Sun glints are computed from the perturbed normal against the
	// scene's strongest DirectionalLight3D, not from a screen-space texture.
	vec3 reflection_emission = color * vec3(0.90, 0.98, 1.20) * body_emission;
	float crest = smoothstep(0.055, 0.245, v_elevation);
	reflection_emission += vec3(0.08, 0.34, 0.33) * crest * crest * crest_scatter_strength;
	vec3 eye = normalize(view_direction);
	float ndv_world = max(dot(world_normal, eye), 0.001);
	vec3 sun_light_direction = normalize(sun_direction);
	vec3 half_vector = normalize(eye + sun_light_direction);
	float ndl = max(dot(world_normal, sun_light_direction), 0.0);
	float ndh = max(dot(world_normal, half_vector), 0.0);
	float vdh = max(dot(eye, half_vector), 0.0);
	float alpha_ggx = max(roughness * roughness, 0.015);
	float alpha_squared = alpha_ggx * alpha_ggx;
	float ggx_denom = ndh * ndh * (alpha_squared - 1.0) + 1.0;
	float distribution = alpha_squared / max(3.14159265 * ggx_denom * ggx_denom, 0.00001);
	float k_ggx = alpha_ggx * 0.5;
	float visibility = (ndl / max(ndl * (1.0 - k_ggx) + k_ggx, 0.001)) * (ndv_world / max(ndv_world * (1.0 - k_ggx) + k_ggx, 0.001));
	float sun_fresnel = 0.035 + 0.965 * pow(1.0 - vdh, 5.0);
	float sun_specular = distribution * visibility * sun_fresnel / max(4.0 * ndv_world, 0.001);
	reflection_emission += sun_radiance * clamp(sun_specular, 0.0, 8.0) * glint_strength;
	// Fresnel sky light separates brighter lit slopes from cool troughs. The
	// horizon term supplies a soft directional glow around the same sun.
	vec3 reflected_eye = reflect(-eye, world_normal);
	float sky_blend = smoothstep(-0.05, 0.72, reflected_eye.y);
	vec3 sky_radiance = mix(horizon_color.rgb, sky_color.rgb, sky_blend);
	sky_radiance += sun_radiance * pow(max(dot(reflected_eye, sun_light_direction), 0.0), 16.0) * 0.38;
	float sky_fresnel = 0.035 + 0.965 * pow(1.0 - ndv_world, 5.0);
	reflection_emission += sky_radiance * sky_reflection_strength * sky_fresnel;
	vec3 transmit = vec3(1.0);
	if (atmosphere_strength > 0.001) {
		vec3 ray = world_pos - atmosphere_camera;
		float ray_length = length(ray);
		vec3 direction = ray / max(ray_length, 0.0001);
		float path = min(ray_length, 84.0);
		float k = atmosphere_falloff;
		float start_den = exp(-k * max(atmosphere_camera.y - atmosphere_ground, -2.0));
		float end_den = exp(-k * clamp(atmosphere_camera.y + direction.y * path - atmosphere_ground, -4.0, 26.0));
		float denom = k * direction.y;
		float integral = abs(denom * path) > 0.001 ? (start_den - end_den) / denom : start_den * path;
		float optical = max(integral, 0.0) * atmosphere_density * 0.96;
		vec3 extinction = vec3(atmosphere_extinction_red, 1.0, atmosphere_extinction_blue);
		transmit = max(exp(-optical * extinction), vec3(0.09));
		vec3 hazed = color * transmit + atmosphere_tint.rgb * (1.0 - transmit);
		color = mix(color, hazed, atmosphere_strength);
	}
	if (reflection_enabled) {
		vec4 clip = reflection_matrix * vec4(world_pos, 1.0);
		vec2 mirror_uv = clip.xy / max(abs(clip.w), 0.0001) * 0.5 + vec2(0.5);
		mirror_uv.y = 1.0 - mirror_uv.y;
		// Tiny normal-driven offsets keep reflected silhouettes alive with swell.
		mirror_uv += vec2(v_slope.x, -v_slope.y) * reflection_distortion;
		if (mirror_uv.x > 0.002 && mirror_uv.x < 0.998 && mirror_uv.y > 0.002 && mirror_uv.y < 0.998) {
			vec4 mirrored = texture(reflection_texture, mirror_uv);
			// The mirror target has a transparent clear colour: alpha is exactly
			// the silhouette coverage of real objects above the waterline.
			float coverage = clamp(mirrored.a, 0.0, 1.0);
			// Fresnel depends on the angle between the view ray and the wavy
			// surface normal. A small floor keeps the room reflection legible
			// under the diorama's elevated orthographic camera.
			float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
			float fresnel = max(0.18, 0.04 + 0.96 * pow(1.0 - ndv, 5.0));
			reflection_emission += mirrored.rgb * reflection_strength * coverage * fresnel;
			reflection_emission *= mix(vec3(1.0), transmit, atmosphere_strength);
		}
	}
	ALBEDO = color * light_gain;
	ALPHA = alpha;
	ROUGHNESS = roughness;
	METALLIC = 0.0;
	SPECULAR = 0.55;
	EMISSION = reflection_emission;
}
