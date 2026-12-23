shader_type spatial;
render_mode cull_back;

// Stable world-space pixel cells: no screen noise and no full-screen dither.
uniform vec4 deep_color : source_color = vec4(0.055, 0.125, 0.205, 1.0);
uniform vec4 mid_color : source_color = vec4(0.085, 0.220, 0.300, 1.0);
uniform vec4 high_color : source_color = vec4(0.145, 0.335, 0.405, 1.0);
uniform vec4 glint_color : source_color = vec4(0.390, 0.620, 0.650, 1.0);
uniform vec4 glass_reflection : source_color = vec4(0.620, 0.330, 0.480, 1.0);
uniform vec4 gold_reflection : source_color = vec4(0.850, 0.610, 0.370, 1.0);
varying vec3 world_position;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = floor(world_position.xz * 4.0) / 4.0;
	float tick = floor(TIME * 2.0) / 2.0;
	float broad = sin(cell.x * 0.54 + cell.y * 0.42 + tick * 0.28);
	float wave = sin(cell.x * 1.30 - cell.y * 1.55 - tick * 0.42);
	vec3 color = mix(deep_color.rgb, mid_color.rgb, step(-0.22, broad));
	color = mix(color, high_color.rgb, step(0.68, wave) * 0.60);
	float stroke = step(0.89, wave) * step(0.45, hash21(cell + floor(tick)));
	color = mix(color, glint_color.rgb, stroke * 0.42);

	// A restrained broken reflection leading away from the actual rose window.
	vec2 delta = cell - vec2(-0.65, 1.35);
	float along = dot(delta, vec2(0.97, 0.24));
	float across = dot(delta, vec2(-0.24, 0.97));
	float inside = step(0.0, along) * step(along, 5.6) * step(abs(across), 0.55 + along * 0.12);
	float broken = step(0.38, hash21(cell * 1.70 + floor(tick * 0.5)));
	float fade = 1.0 - along / 5.6;
	vec3 reflected = mix(glass_reflection.rgb, gold_reflection.rgb, step(0.58, hash21(cell * 0.70)));
	color = mix(color, reflected, inside * broken * fade * 0.50);
	ALBEDO = color;
	ROUGHNESS = 0.97;
	SPECULAR = 0.0;
}
