shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix;

// Low layer of the exterior fog system. It reads the opaque scene and its depth,
// leaving transparent water to be hazed by its own surface shader. The additive
// sunlight pass is drawn later, after water and foam, by exterior_light_scatter.
// Native viewport is 640x360 (one quarter of 1280x720), and this pass is
// composited one-to-one with that native buffer: no noisy low-res upsample.
uniform sampler2D scene_texture : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 fog_tint : source_color = vec4(0.13, 0.24, 0.33, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.055, 0.13, 0.20, 1.0);
uniform float fog_density : hint_range(0.0, 0.30) = 0.17;
uniform float height_falloff : hint_range(0.1, 2.5) = 0.55;
uniform float ground_height = 1.10;
uniform float maximum_opacity : hint_range(0.0, 0.95) = 0.91;
uniform float maximum_distance : hint_range(12.0, 160.0) = 84.0;
uniform vec3 channel_extinction = vec3(1.46, 1.0, 0.74);
uniform float volume_time = 0.0;
uniform mat4 inverse_projection;
uniform mat4 inverse_view;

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
	vec3 scene_color = texture(scene_texture, uv).rgb;
	float raw_depth = texture(depth_texture, uv).r;
	vec3 camera_position = (inverse_view * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 world_position = world_from_depth(uv, raw_depth);
	vec3 ray = world_position - camera_position;
	float surface_distance = length(ray);
	vec3 direction = ray / max(surface_distance, 0.0001);
	float path = min(surface_distance, maximum_distance);

	// Closed-form integral of rho(y) = rho0 * exp(-k * (y - ground)).
	// This is a continuous exponential layer, not a coloured fog sprite.
	float k = height_falloff;
	float dy = direction.y;
	float start_density = exp(-k * max(camera_position.y - ground_height, -2.0));
	float end_density = exp(-k * clamp(camera_position.y + dy * path - ground_height, -4.0, 26.0));
	float denominator = k * dy;
	float integrated = abs(denominator * path) > 0.001
		? (start_density - end_density) / denominator : start_density * path;
	integrated = max(integrated, 0.0);
	// Low, slowly breathing unevenness modulates only extinction. No tiled
	// cloud bitmap or billboard participates in this calculation.
	vec3 mid_world = camera_position + direction * (path * 0.36);
	float breath = value_noise(mid_world.xz * 0.36 + vec2(volume_time * 0.12, volume_time * 0.06));
	float depth_roll = value_noise(vec2(mid_world.x * 0.19 - volume_time * 0.05, mid_world.y * 0.72 + volume_time * 0.09));
	float uneven = 0.87 + 0.20 * breath + 0.09 * depth_roll;
	float optical_depth = integrated * fog_density * uneven;

	// RGB beer-lambert extinction: red attenuates faster and blue survives.
	vec3 transmittance = max(exp(-optical_depth * channel_extinction), vec3(1.0 - maximum_opacity));
	vec3 tint_energy = 1.0 - transmittance;
	vec3 inscatter = fog_tint.rgb * tint_energy;
	inscatter += shadow_tint.rgb * (transmittance.b - transmittance.r) * 0.32;
	ALBEDO = scene_color * transmittance + inscatter;
	ALPHA = 1.0;
}
