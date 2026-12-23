shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix;

// Low layer of the exterior fog system. This diorama uses an orthographic
// camera, so every pixel starts on its own point of the near plane and travels
// along one shared forward vector. Reconstructing that ray explicitly avoids
// renderer-specific inverse-projection conventions and stays stable at every
// orbit angle. The path ends at the first opaque surface OR at the water plane.
uniform sampler2D scene_texture : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 fog_tint : source_color = vec4(0.13, 0.24, 0.33, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.055, 0.13, 0.20, 1.0);
uniform float fog_density : hint_range(0.0, 0.30) = 0.10;
uniform float height_falloff : hint_range(0.1, 2.5) = 0.55;
uniform float ground_height = 1.10;
uniform float water_height = 1.10;
uniform float maximum_opacity : hint_range(0.0, 0.95) = 0.72;
uniform float maximum_distance : hint_range(12.0, 160.0) = 62.0;
uniform vec3 channel_extinction = vec3(1.46, 1.0, 0.74);
uniform float volume_time = 0.0;
uniform vec3 camera_origin = vec3(18.6, 17.2, 21.2);
uniform vec3 camera_right = vec3(1.0, 0.0, 0.0);
uniform vec3 camera_up = vec3(0.0, 1.0, 0.0);
uniform vec3 camera_forward = vec3(0.0, 0.0, -1.0);
uniform float camera_half_width = 14.66;
uniform float camera_half_height = 8.25;
uniform float camera_near = 0.05;
uniform float camera_far = 4000.0;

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
	// Godot 4's reversed-Z depth: cleared/far is 0, near approaches 1.
	return mix(camera_far, camera_near, clamp(raw_depth, 0.0, 1.0));
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 scene_color = texture(scene_texture, uv).rgb;
	float raw_depth = texture(depth_texture, uv).r;
	vec2 ndc = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
	vec3 ray_start = camera_origin
		+ camera_right * (ndc.x * camera_half_width)
		+ camera_up * (ndc.y * camera_half_height)
		+ camera_forward * camera_near;
	float surface_distance = distance_from_depth(raw_depth);
	float water_distance = maximum_distance;
	if (camera_forward.y < -0.0001) {
		water_distance = clamp((water_height - ray_start.y) / camera_forward.y, 0.0, maximum_distance);
	}
	float path = clamp(min(surface_distance, water_distance), 0.0, maximum_distance);

	// Closed-form integral of rho(y) = rho0 * exp(-k * (y - ground)).
	// Integrating only the actual air column above the water removes the
	// angle-dependent full-screen washout from the old matrix reconstruction.
	float k = height_falloff;
	float dy = camera_forward.y;
	float start_density = exp(-k * max(ray_start.y - ground_height, -2.0));
	float end_density = exp(-k * clamp(ray_start.y + dy * path - ground_height, -4.0, 26.0));
	float denominator = k * dy;
	float integrated = abs(denominator * path) > 0.001
		? (start_density - end_density) / denominator : start_density * path;
	integrated = max(integrated, 0.0);
	// Low, slowly breathing unevenness modulates only extinction. No tiled
	// cloud bitmap or billboard participates in this calculation.
	vec3 mid_world = ray_start + camera_forward * (path * 0.42);
	float breath = value_noise(mid_world.xz * 0.36 + vec2(volume_time * 0.12, volume_time * 0.06));
	float depth_roll = value_noise(vec2(mid_world.x * 0.19 - volume_time * 0.05, mid_world.y * 0.72 + volume_time * 0.09));
	float uneven = 0.86 + 0.20 * breath + 0.09 * depth_roll;
	float optical_depth = integrated * fog_density * uneven;

	// RGB Beer-Lambert extinction: red attenuates faster and blue survives.
	vec3 transmittance = max(exp(-optical_depth * channel_extinction), vec3(1.0 - maximum_opacity));
	vec3 tint_energy = 1.0 - transmittance;
	vec3 inscatter = fog_tint.rgb * tint_energy;
	inscatter += shadow_tint.rgb * (transmittance.b - transmittance.r) * 0.32;
	ALBEDO = scene_color * transmittance + inscatter;
	ALPHA = 1.0;
}
