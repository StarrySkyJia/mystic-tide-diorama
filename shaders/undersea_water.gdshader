shader_type spatial;
render_mode unshaded, cull_back;

// Low-frequency world-space cells keep the underwater base crisp and stable.
uniform vec4 deep_color : source_color = vec4(0.025, 0.105, 0.155, 1.0);
uniform vec4 mid_color : source_color = vec4(0.045, 0.230, 0.285, 1.0);
uniform vec4 high_color : source_color = vec4(0.075, 0.390, 0.420, 1.0);
uniform vec4 glint_color : source_color = vec4(0.300, 0.680, 0.660, 1.0);
varying vec3 world_position;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = floor(world_position.xz * 5.0) / 5.0;
	float tick = floor(TIME * 2.0) / 2.0;
	float broad = sin(cell.x * 0.62 + cell.y * 0.48 + tick * 0.24);
	float wave = sin(cell.x * 1.55 - cell.y * 1.25 - tick * 0.36);
	vec3 color = mix(deep_color.rgb, mid_color.rgb, step(-0.30, broad));
	color = mix(color, high_color.rgb, step(0.52, wave) * 0.62);
	float caustic = step(0.91, wave) * step(0.50, hash21(cell + floor(tick)));
	color = mix(color, glint_color.rgb, caustic * 0.42);
	ALBEDO = color;
}
