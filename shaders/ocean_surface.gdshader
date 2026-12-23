shader_type spatial;
// Lit, translucent dielectric. The vertex stage carries real swell; the
// fragment stage carries soft colour depth, object shadows and a planar mirror.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.23, 0.72, 0.67, 1.0);
uniform vec4 deep_color : source_color = vec4(0.030, 0.36, 0.42, 1.0);
uniform float ocean_time = 0.0;
uniform float swell_strength = 1.0;
uniform float water_level = 1.12;
uniform float inner_radius = 10.58;
uniform float ellipse_ratio = 0.82;
uniform float clarity_shallow : hint_range(0.0, 0.8) = 0.22;
uniform float clarity_deep : hint_range(0.0, 0.95) = 0.62;
uniform float color_variation : hint_range(0.0, 1.0) = 0.08;
uniform float light_gain : hint_range(0.1, 1.5) = 0.66;
uniform float body_emission : hint_range(0.0, 1.2) = 0.36;
uniform float roughness : hint_range(0.04, 1.0) = 0.64;
uniform float geometry_sheen : hint_range(0.0, 1.0) = 0.55;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.85;
uniform float reflection_distortion : hint_range(0.0, 0.15) = 0.014;
uniform sampler2D reflection_texture : source_color, filter_linear, repeat_disable;
uniform mat4 reflection_matrix = mat4(1.0);
uniform bool reflection_enabled = false;
const int MAX_RIPPLES = 12;
uniform vec4 ripple_data[MAX_RIPPLES];
uniform vec4 ripple_params[MAX_RIPPLES];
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
	float phase = dot(q, direction) * frequency + t * 0.72;
	result.x += sin(phase) * 0.120 * envelope;
	result.yz += direction * (cos(phase) * frequency * 0.120 * envelope);
	result.yz += vec2(envelope_gradient, -envelope_gradient * 0.70) * sin(phase) * 0.120;
	direction = vec2(-0.359, 0.933);
	frequency = 1.3659;
	phase = dot(q, direction) * frequency + t * 0.96;
	result.x += sin(phase) * 0.055;
	result.yz += direction * (cos(phase) * frequency * 0.055);
	direction = vec2(0.200, -0.980);
	frequency = 2.2440;
	phase = dot(q, direction) * frequency + t * 1.22;
	result.x += sin(phase) * 0.024;
	result.yz += direction * (cos(phase) * frequency * 0.024);
	direction = vec2(-0.925, -0.380);
	frequency = 3.8079;
	phase = dot(q, direction) * frequency + t * 1.55;
	result.x += sin(phase) * 0.010;
	result.yz += direction * (cos(phase) * frequency * 0.010);
	return result * swell_strength;
}

vec4 interaction_waves(vec2 p) {
	vec3 result = vec3(0.0);
	float foam = 0.0;
	for (int i = 0; i < MAX_RIPPLES; i++) {
		vec4 data = ripple_data[i];
		float age = data.z;
		if (age < 0.0 || age > 4.2 || data.w <= 0.001) {
			continue;
		}
		vec4 params = ripple_params[i];
		vec2 delta = p - data.xy;
		float distance_to_source = length(delta);
		float travel = age * params.x;
		float offset = distance_to_source - travel;
		if (abs(offset) > params.y * 2.6) {
			continue;
		}
		float packet = exp(-offset * offset / max(0.001, params.y * params.y));
		float decay = exp(-age * 0.95) * data.w;
		float phase = offset * params.z;
		float amplitude = 0.055 * packet * decay;
		result.x += sin(phase) * amplitude;
		float derivative = (cos(phase) * params.z - sin(phase) * 2.0 * offset / max(0.001, params.y * params.y)) * amplitude;
		result.yz += delta / max(distance_to_source, 0.001) * derivative;
		foam += packet * decay * (0.30 + 0.20 * cos(phase));
	}
	return vec4(result, foam);
}

void vertex() {
	// The lattice is translated to follow the traveller, but waves live in
	// world space. Evaluate the swell at the undisplaced world XZ so the
	// rendered surface, CPU buoyancy and ripple centres share one origin.
	vec3 rest_world = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	vec2 point = rest_world.xz;
	vec3 swell = base_waves(point);
	vec4 interaction = interaction_waves(point);
	vec3 wave = swell + interaction.xyz;
	v_foam = interaction.w;
	v_elevation = wave.x;
	VERTEX.y = wave.x;
	NORMAL = normalize(vec3(-wave.y, 1.0, -wave.z));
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

void fragment() {
	vec2 p = world_pos.xz;
	float geometric_depth = smoothstep(0.28, 2.70, v_depth);
	float field = organic_field(p, ocean_time);
	// The optical body mixes geometric shoal depth with irregular slow currents,
	// so shallow water remains readable rather than becoming a flat coloured lid.
	float optical_depth = clamp(mix(geometric_depth, field, color_variation), 0.0, 1.0);
	vec3 color = mix(shallow_color.rgb, deep_color.rgb, optical_depth);
	color *= 0.94 + 0.12 * field;
	// Lift the lit shoulders of real displaced swells and cool their troughs.
	// This reads the vertex height and slope, not a scrolling water texture.
	float swell_light = smoothstep(-0.15, 0.17, v_elevation);
	color *= mix(1.0, 0.75 + 0.43 * swell_light, geometry_sheen);
	float foam = clamp(v_foam * 0.62, 0.0, 0.76);
	color = mix(color, vec3(0.76, 0.965, 0.955), foam);
	float alpha = mix(clarity_shallow, clarity_deep, optical_depth * 0.82 + field * 0.18);
	alpha = clamp(alpha + foam * 0.16, 0.0, 0.92);
	// Filtered light inside the transparent body stays cooler than the raw
	// pigment. This is intentionally separate from the planar room reflection.
	vec3 reflection_emission = color * vec3(0.90, 0.98, 1.20) * body_emission;
	reflection_emission += vec3(0.055, 0.135, 0.145) * swell_light * sqrt(swell_light) * geometry_sheen;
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
