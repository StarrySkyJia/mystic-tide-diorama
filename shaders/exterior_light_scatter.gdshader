shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_add, shadows_disabled;

// Additive sunlight in the air column above the sea. The depth silhouette
// march is seeded from the projected key light and breaks the broad fan into
// shafts around solid roofs. The energy integral uses the same explicit
// orthographic rays as exterior_height_fog and stops at the water plane, so it
// never lights the drowned geometry below the surface.
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 sunlight_tint : source_color = vec4(1.0, 0.76, 0.52, 1.0);
uniform float sun_scatter : hint_range(0.0, 3.0) = 0.19;
uniform float shaft_distance : hint_range(0.05, 1.0) = 0.40;
uniform vec2 sun_screen_uv = vec2(-0.25, -0.12);
uniform float aspect_ratio = 1.7777778;
uniform float fog_density = 0.10;
uniform float height_falloff = 0.55;
uniform float ground_height = 1.10;
uniform float water_height = 1.10;
uniform float maximum_distance = 62.0;
uniform float maximum_opacity = 0.72;
uniform float volume_time = 0.0;
uniform vec3 camera_origin = vec3(18.6, 17.2, 21.2);
uniform vec3 camera_right = vec3(1.0, 0.0, 0.0);
uniform vec3 camera_up = vec3(0.0, 1.0, 0.0);
uniform vec3 camera_forward = vec3(0.0, 0.0, -1.0);
uniform float camera_half_width = 14.66;
uniform float camera_half_height = 8.25;
uniform float camera_near = 0.05;
uniform float camera_far = 4000.0;
uniform int debug_mode = 0;
const int SHAFT_STEPS = 12;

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

float distance_from_depth(float raw_depth) {
	return mix(camera_far, camera_near, clamp(raw_depth, 0.0, 1.0));
}

vec3 orthographic_origin(vec2 uv) {
	vec2 ndc = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
	return camera_origin
		+ camera_right * (ndc.x * camera_half_width)
		+ camera_up * (ndc.y * camera_half_height)
		+ camera_forward * camera_near;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	// Projected light direction in aspect-corrected screen space. The same
	// vector drives both the occlusion march and the drifting mist curtains.
	vec2 to_sun = sun_screen_uv - uv;
	vec2 corrected = to_sun * vec2(aspect_ratio, 1.0);
	float sun_length = max(length(corrected), 0.0001);
	vec2 sun_dir = corrected / sun_length;
	vec2 march = normalize(corrected + vec2(0.00001)) * (shaft_distance / float(SHAFT_STEPS)) / vec2(aspect_ratio, 1.0);
	float jitter = hash12(floor(FRAGCOORD.xy) + floor(volume_time * 11.0) * 0.37);
	vec2 sample_uv = uv + march * jitter;
	float lit_path = 0.0;
	float weight_sum = 0.0;
	for (int i = 0; i < SHAFT_STEPS; i++) {
		float band = 1.0 - float(i) / float(SHAFT_STEPS);
		float inside = step(0.0, sample_uv.x) * step(sample_uv.x, 1.0) * step(0.0, sample_uv.y) * step(sample_uv.y, 1.0);
		float sample_depth = texture(depth_texture, clamp(sample_uv, vec2(0.0), vec2(1.0))).r;
		// Opaque roofs and the sail write depth and interrupt the shaft. Open
		// water carries no depth, which correctly lets air-light cross it.
		float open_air = 1.0 - smoothstep(0.0015, 0.08, sample_depth);
		lit_path += open_air * inside * band;
		weight_sum += band;
		sample_uv += march;
	}
	float shafts = lit_path / max(weight_sum, 0.0001);
	shafts = max(shafts - 0.10, 0.0);
	shafts = shafts * shafts * (3.0 - 2.0 * shafts);

	// Visible air column along this pixel's orthographic ray. It terminates at
	// the opaque surface if closer, otherwise at the sea surface. Underwater
	// ruins are therefore never treated as space filled with additive light.
	float raw_depth = texture(depth_texture, uv).r;
	vec3 ray_start = orthographic_origin(uv);
	float surface_distance = distance_from_depth(raw_depth);
	float water_distance = maximum_distance;
	if (camera_forward.y < -0.0001) {
		water_distance = clamp((water_height - ray_start.y) / camera_forward.y, 0.0, maximum_distance);
	}
	float path = clamp(min(surface_distance, water_distance), 0.0, maximum_distance);
	float k = height_falloff;
	float dy = camera_forward.y;
	float start_den = exp(-k * max(ray_start.y - ground_height, -2.0));
	float end_den = exp(-k * clamp(ray_start.y + dy * path - ground_height, -4.0, 26.0));
	float denom = k * dy;
	float integral = abs(denom * path) > 0.001 ? (start_den - end_den) / denom : start_den * path;
	float optical = max(integral, 0.0) * fog_density;
	float forward_fog = clamp((1.0 - exp(-optical * 1.42)) * 1.35, 0.0, 1.0);

	vec2 grain_uv = vec2(uv.x * aspect_ratio * 2.8 + volume_time * 0.035, uv.y * 3.3 - volume_time * 0.025);
	float dust_density = value_noise(grain_uv + vec2(shafts * 2.6, shafts * 1.3));
	float filaments = 0.15 + 0.85 * pow(dust_density, 1.55);
	float ray_axis = dot(vec2(uv.x * aspect_ratio, uv.y), vec2(-sun_dir.y, sun_dir.x));
	float curtains = value_noise(vec2(ray_axis * 6.4 + volume_time * 0.045, 7.1 + volume_time * 0.025));
	filaments *= 0.22 + 0.78 * smoothstep(0.28, 0.68, curtains);
	// Broad, gentle falloff away from the light's projected direction.
	float beam_focus = 0.80 + 0.20 * smoothstep(2.4, 0.2, sun_length);
	vec3 sun_energy = sunlight_tint.rgb * shafts * filaments * sun_scatter * forward_fog * beam_focus;
	if (debug_mode == 1) {
		sun_energy = vec3(shafts);
	} else if (debug_mode == 2) {
		sun_energy = vec3(smoothstep(0.0015, 0.08, raw_depth), raw_depth * 8.0, 0.0);
	}
	ALBEDO = sun_energy;
	ALPHA = 1.0;
}
