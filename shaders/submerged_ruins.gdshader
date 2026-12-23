shader_type spatial;
// Real sunken masonry, shaded unpolluted by aerial fog first. The transparent
// pass at priority 9 places it after the atmospheric underlay (8) and before
// the water surface (10), so the water itself filters and tints the stone.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform vec4 stone_color : source_color = vec4(0.075, 0.26, 0.33, 1.0);
uniform vec4 lit_color : source_color = vec4(0.14, 0.40, 0.46, 1.0);
uniform float water_level = 1.10;
uniform float ocean_time = 0.0;
uniform float masonry_strength : hint_range(0.0, 1.0) = 0.55;
uniform float caustic_strength : hint_range(0.0, 1.0) = 0.34;
uniform float glow_strength : hint_range(0.0, 1.0) = 0.0;
uniform float stone_scale = 1.0;

varying vec3 world_pos;
varying vec3 world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(cell), hash21(cell + vec2(1.0, 0.0)), f.x),
		mix(hash21(cell + vec2(0.0, 1.0)), hash21(cell + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 normal = normalize(world_normal);
	vec2 face = abs(normal.x) > abs(normal.z) ? world_pos.zy : world_pos.xy;
	float course = face.y * 4.5 * stone_scale;
	float row = floor(course);
	float alternate = mod(row, 2.0) * 0.5;
	float block = (face.x * 1.45 + alternate) * stone_scale;
	float joint_x = 1.0 - smoothstep(0.025, 0.075, abs(fract(block) - 0.5));
	float joint_y = 1.0 - smoothstep(0.035, 0.105, abs(fract(course) - 0.5));
	float horizontal_face = 1.0 - smoothstep(0.55, 0.9, abs(normal.y));
	float joints = max(joint_x, joint_y) * horizontal_face * masonry_strength;

	// Keep the mortar in world space while offsetting each course: the joints
	// remain fixed to the stone as the seabed light moves over it.
	float tone = hash21(vec2(row * 1.71, floor(block) * 0.83 + row * 0.37));
	tone = mix(-0.10, 0.10, tone);
	float grain = value_noise(world_pos.xz * 6.3 + world_pos.y * 2.15);
	float rising = clamp((water_level - world_pos.y) / 2.15, 0.0, 1.0);
	vec3 stone = mix(lit_color.rgb, stone_color.rgb, smoothstep(0.04, 0.92, rising));
	stone *= (1.0 + tone + (grain - 0.5) * 0.12);
	stone = mix(stone, stone * vec3(0.28, 0.34, 0.33), joints);

	vec2 drift = vec2(ocean_time * 0.045, -ocean_time * 0.035);
	vec2 sample_point = world_pos.xz * 1.22 + world_pos.y * vec2(0.31, -0.24);
	float a = value_noise(sample_point + drift);
	float b = value_noise(sample_point * 1.63 - drift * 1.4 + vec2(4.7, 9.2));
	float web = pow(clamp(1.0 - abs(a - b) * 4.6, 0.0, 1.0), 3.0);
	float exposed = 1.0 - smoothstep(0.42, 0.98, rising);
	float caustics = web * exposed * caustic_strength * (1.0 - joints * 0.72);
	vec3 color = stone + vec3(0.52, 0.55, 0.24) * caustics;
	// Moss gathers in the mortar and on lit horizontal courses.
	float moss = smoothstep(0.66, 0.84, value_noise(world_pos.xz * 2.6 + vec2(3.7, 1.1)));
	color = mix(color, vec3(0.085, 0.31, 0.24), moss * exposed * 0.24 * (1.0 - horizontal_face));
	color += lit_color.rgb * glow_strength;
	ALBEDO = color;
}
