shader_type spatial;
// Visible through the translucent surface. This is diffused seabed colour,
// deliberately calmer and lower-contrast than the moving water above it.
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec4 shallow_color : source_color = vec4(0.23, 0.72, 0.67, 1.0);
uniform vec4 deep_color : source_color = vec4(0.030, 0.36, 0.42, 1.0);
uniform float ocean_time = 0.0;
uniform float water_level = 1.12;
uniform float inner_radius = 10.58;
uniform float ellipse_ratio = 0.82;
varying vec3 world_pos;

float bed_height(vec2 p) {
	float r = length(vec2(p.x / inner_radius, p.y / (inner_radius * ellipse_ratio)));
	float shelf = smoothstep(0.10, 0.90, r);
	return water_level - 0.72 - 2.35 * shelf + 0.08 * sin(p.x * 0.55) * sin(p.y * 0.48);
}

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float height = bed_height(origin.xz);
	VERTEX.y = height - water_level;
	world_pos = vec3(origin.x, height, origin.z);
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

// Soft, rotated fields of diffused light on the sea floor. The absence of
// thresholded ridges is intentional: no parallel rows or marbled contours.
float organic_field(vec2 p, float t) {
	vec2 drift = vec2(t * 0.012, -t * 0.009);
	float a = value_noise(vec2(p.x * 0.866 + p.y * 0.500, -p.x * 0.500 + p.y * 0.866) * 0.31 + drift + vec2(4.1, 9.2));
	float b = value_noise(vec2(p.x * 0.342 - p.y * 0.940, p.x * 0.940 + p.y * 0.342) * 0.73 - drift * 1.6 + vec2(15.3, 3.7));
	float c = value_noise(vec2(p.x * 0.719 + p.y * 0.695, -p.x * 0.695 + p.y * 0.719) * 1.43 + vec2(-t * 0.017, t * 0.014) + vec2(2.8, 21.4));
	return smoothstep(0.20, 0.80, a * 0.55 + b * 0.30 + c * 0.15);
}

void fragment() {
	vec2 p = world_pos.xz;
	float r = length(vec2(p.x / inner_radius, p.y / (inner_radius * ellipse_ratio)));
	float shelf = smoothstep(0.20, 1.10, r);
	float field = organic_field(p, ocean_time);
	vec2 grain_point = vec2(p.x * 0.819 + p.y * 0.574, -p.x * 0.574 + p.y * 0.819);
	float grains = value_noise(grain_point * 4.7 + vec2(ocean_time * 0.025, -ocean_time * 0.018));
	// Sand borrows its hue from the selected water body but stays desaturated,
	// so custom colour palettes remain legible rather than turning to mud.
	vec3 shoal_sand = mix(vec3(0.25, 0.43, 0.405), shallow_color.rgb * 0.62 + deep_color.rgb * 0.20, 0.42);
	vec3 deep_sand = deep_color.rgb * 0.59 + vec3(0.025, 0.055, 0.070);
	vec3 sand = mix(shoal_sand, deep_sand, shelf * 0.74);
	sand *= 0.925 + grains * 0.105;
	sand *= 0.955 + field * 0.095;
	// A faint, broad scattering lift reads as sunlight reaching the shallows.
	sand += shallow_color.rgb * (field * field * (1.0 - shelf) * 0.065);
	ALBEDO = sand;
}
