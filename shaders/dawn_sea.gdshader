shader_type spatial;
render_mode cull_back;

// Dawn tide: quantised world-space cells keep every ripple mark a stable,
// rectangular pixel block. Only the stepped time offset changes, so there is
// no random noise, dither or shimmering screen-space grain.
uniform vec4 deep_color : source_color = vec4(0.035, 0.095, 0.165, 1.0);
uniform vec4 mid_color : source_color = vec4(0.060, 0.185, 0.285, 1.0);
uniform vec4 high_color : source_color = vec4(0.105, 0.315, 0.405, 1.0);
uniform vec4 glint_color : source_color = vec4(0.520, 0.760, 0.760, 1.0);
uniform vec4 warm_glint : source_color = vec4(1.000, 0.820, 0.640, 1.0);

// A blocky reflection of the rose window, stretching from the church steps
// across the water toward the morning light.
uniform vec2 reflection_start = vec2(-0.20, 0.25);
uniform vec2 reflection_dir = vec2(0.78, 0.625);
uniform float reflection_length = 6.4;
uniform float reflection_width = 1.05;
uniform float reflection_strength = 0.60;
uniform vec4 rose_dark : source_color = vec4(0.720, 0.280, 0.390, 1.0);
uniform vec4 rose_light : source_color = vec4(1.000, 0.540, 0.440, 1.0);
uniform vec4 gold_light : source_color = vec4(1.000, 0.820, 0.580, 1.0);
uniform vec4 violet_tint : source_color = vec4(0.470, 0.310, 0.630, 1.0);

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = floor(world_position.xz * 4.0) / 4.0;
	float tick = floor(TIME * 2.5) / 2.5;
	float broad = sin(cell.x * 0.42 + cell.y * 0.34 + tick * 0.35);
	float cross_wave = sin(cell.x * 1.12 - cell.y * 1.48 - tick * 0.50);

	vec3 color = mix(deep_color.rgb, mid_color.rgb, smoothstep(-0.35, 0.55, broad));
	color = mix(color, high_color.rgb, step(0.62, cross_wave) * 0.55);

	// Cool, short foam-like glints.
	float stroke = step(0.86, cross_wave) * step(0.25, sin(cell.y * 0.70 + cell.x * 0.21 + tick * 0.25));
	color = mix(color, glint_color.rgb, stroke * 0.42);

	// A sparse warm tint on the side facing the sunrise.
	float warm_mask = step(0.0, cell.x * 0.55 + cell.y * 0.35 - 0.6);
	float warm_stroke = stroke * warm_mask * step(0.55, sin(cell.x * 0.83 - cell.y * 0.67 + tick * 0.20));
	color = mix(color, warm_glint.rgb, warm_stroke * 0.50);

	// Rose-window reflection in the same pixel grid as the water.
	vec2 offset = cell - reflection_start;
	float along = dot(offset, reflection_dir);
	float across = dot(offset, vec2(-reflection_dir.y, reflection_dir.x));
	float width = reflection_width + along * 0.24;
	float inside = step(0.0, along) * step(along, reflection_length) * (1.0 - smoothstep(width - 0.35, width, abs(across)));
	float fade = 1.0 - clamp(along / reflection_length, 0.0, 1.0);
	float tile_noise = sin(cell.x * 2.70 + cell.y * 1.90 + tick * 0.70) * 0.5 + 0.5;
	float tile_break = step(0.30, tile_noise);
	float band = sin(along * 3.10 - tick * 0.90 + across * 1.40);
	vec3 reflect_color = mix(rose_dark.rgb, rose_light.rgb, step(-0.10, band));
	reflect_color = mix(reflect_color, gold_light.rgb, step(0.55, band) * step(0.0, across));
	reflect_color = mix(reflect_color, violet_tint.rgb, step(0.60, tile_noise) * 0.35);
	float reflection_amount = inside * tile_break * fade * reflection_strength;
	color = mix(color, reflect_color, reflection_amount);

	ALBEDO = color;
	ROUGHNESS = 0.95;
	SPECULAR = 0.0;
}
