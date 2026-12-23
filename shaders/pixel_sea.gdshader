shader_type spatial;
render_mode cull_back;

uniform vec4 deep_color : source_color = vec4(0.055, 0.075, 0.16, 1.0);
uniform vec4 mid_color : source_color = vec4(0.10, 0.13, 0.25, 1.0);
uniform vec4 high_color : source_color = vec4(0.15, 0.17, 0.29, 1.0);
uniform vec4 foam_color : source_color = vec4(0.29, 0.33, 0.45, 1.0);

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Deliberate rectangular cells instead of noise/dither. Every stroke is a
	// stable pixel-like mark on the water, with only a slow stepped time shift.
	vec2 p = floor(world_position.xz * 4.0) / 4.0;
	float tick = floor(TIME * 3.0) / 3.0;
	float broad = sin(p.x * 0.48 + p.y * 0.36 + tick * 0.55);
	float cross_wave = sin(p.x * 1.20 - p.y * 1.65 - tick * 0.72);
	vec3 color = mix(deep_color.rgb, mid_color.rgb, step(0.18, broad) * 0.78);
	float short_stroke = step(0.91, cross_wave) * step(0.30, sin(p.y * 0.43 + p.x * 0.18));
	color = mix(color, high_color.rgb, short_stroke * 0.48);
	float sparse_glint = step(0.975, sin(p.x * 2.1 + p.y * 1.7 + tick));
	color = mix(color, foam_color.rgb, sparse_glint * short_stroke * 0.38);
	ALBEDO = color;
	ROUGHNESS = 0.94;
	SPECULAR = 0.0;
}
