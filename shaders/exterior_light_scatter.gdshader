shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_add, shadows_disabled;

// Additive volumetric sunlight, composited after all 3D transparency. A fixed
// number of depth taps per native pixel integrates open air along the projected
// light direction; solid silhouettes interrupt the beams. The CPU-side jitter
// changes per pixel and is far below one source pixel, so no temporal blur or
// noisy upsample is needed. At 640x360 this costs one quarter of a 720p pass.
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 sunlight_tint : source_color = vec4(1.0, 0.70, 0.40, 1.0);
uniform float sun_scatter : hint_range(0.0, 3.0) = 0.30;
uniform float shaft_distance : hint_range(0.05, 1.0) = 0.46;
uniform vec2 sun_screen_uv = vec2(-1.28, -2.28);
uniform float aspect_ratio = 1.7777778;
uniform float fog_density = 0.17;
uniform float height_falloff = 0.55;
uniform float ground_height = 1.10;
uniform float maximum_distance = 84.0;
uniform float maximum_opacity = 0.91;
uniform float volume_time = 0.0;
uniform mat4 inverse_projection;
uniform mat4 inverse_view;
uniform int debug_mode = 0;
const int SHAFT_STEPS = 16;

float hash12(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec3 world_from_depth(vec2 uv, float raw_depth) {
	vec4 view = inverse_projection * vec4(uv * 2.0 - 1.0, raw_depth, 1.0);
	view /= view.w;
	return (inverse_view * vec4(view.xyz, 1.0)).xyz;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 to_sun = sun_screen_uv - uv;
	vec2 corrected = to_sun * vec2(aspect_ratio, 1.0);
	vec2 march = normalize(corrected + vec2(0.00001)) * (shaft_distance / float(SHAFT_STEPS)) / vec2(aspect_ratio, 1.0);
	float jitter = hash12(floor(FRAGCOORD.xy) + floor(volume_time * 11.0) * 0.37);
	vec2 sample_uv = uv + march * jitter;
	float lit_path = 0.0;
	float weight_sum = 0.0;
	for (int i = 0; i < SHAFT_STEPS; i++) {
		float band = 1.0 - float(i) / float(SHAFT_STEPS);
		float inside = step(0.0, sample_uv.x) * step(sample_uv.x, 1.0) * step(0.0, sample_uv.y) * step(sample_uv.y, 1.0);
		float sample_depth = texture(depth_texture, clamp(sample_uv, vec2(0.0), vec2(1.0))).r;
		// The seabed and the transparent ocean do not write depth in this
		// renderer. Open water therefore has a cleared depth of zero here.
		float open_air = 1.0 - smoothstep(0.0015, 0.08, sample_depth);
		lit_path += open_air * inside * band;
		weight_sum += band;
		sample_uv += march;
	}
	float shafts = lit_path / max(weight_sum, 0.0001);
	// Shape the falloff so only coherent shafts stand out from ambient haze.
	shafts = max(shafts - 0.10, 0.0);
	shafts = shafts * shafts * (3.0 - 2.0 * shafts);

	// Compute how much hazy air lies on the visible ray, so near-camera
	// foregrounds stay clear while open-air shafts gain depth.
	float raw_depth = texture(depth_texture, uv).r;
	vec3 camera_position = (inverse_view * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 ray = world_from_depth(uv, raw_depth) - camera_position;
	float ray_length = length(ray);
	vec3 direction = ray / max(ray_length, 0.0001);
	float path = min(ray_length, maximum_distance);
	float k = height_falloff;
	float start_den = exp(-k * max(camera_position.y - ground_height, -2.0));
	float end_den = exp(-k * clamp(camera_position.y + direction.y * path - ground_height, -4.0, 26.0));
	float denom = k * direction.y;
	float integral = abs(denom * path) > 0.001 ? (start_den - end_den) / denom : start_den * path;
	float optical = max(integral, 0.0) * fog_density;
	float forward_fog = clamp((1.0 - exp(-optical * 1.42)) * 1.35, 0.0, 1.0);

	vec2 grain_uv = vec2(uv.x * aspect_ratio * 2.8 + volume_time * 0.035, uv.y * 3.3 - volume_time * 0.025);
	float dust_density = value_noise(grain_uv + vec2(shafts * 2.6, shafts * 1.3));
	float filaments = 0.15 + 0.85 * pow(dust_density, 1.55);
	// Soft drifting curtains of denser mist break the broad fan into distinct
	// warm shafts. The coordinate is constant along rays from the sun.
	vec2 sun_ray = normalize(vec2(-1.281 * aspect_ratio, -2.28));
	float ray_axis = uv.x * aspect_ratio * sun_ray.y - uv.y * sun_ray.x;
	float curtains = value_noise(vec2(ray_axis * 6.4 + volume_time * 0.045, 7.1 + volume_time * 0.025));
	filaments *= 0.22 + 0.78 * smoothstep(0.28, 0.68, curtains);
	vec3 sun_energy = sunlight_tint.rgb * shafts * filaments * sun_scatter * forward_fog;
	if (debug_mode == 1) {
		sun_energy = vec3(shafts);
	} else if (debug_mode == 2) {
		sun_energy = vec3(smoothstep(0.0015, 0.08, raw_depth), raw_depth * 8.0, 0.0);
	}
	ALBEDO = sun_energy;
	ALPHA = 1.0;
}
