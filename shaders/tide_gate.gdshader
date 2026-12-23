shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Tide mirror: a circular portal of stepped rose, violet and peach spiral
// bands. It reuses the visual language of the island portal but is its own
// dawn-coloured, free-standing water gate.
uniform vec4 edge_color : source_color = vec4(0.17, 0.08, 0.29, 1.0);
uniform vec4 glow_color : source_color = vec4(0.84, 0.38, 0.56, 1.0);
uniform vec4 core_color : source_color = vec4(1.00, 0.79, 0.60, 1.0);
uniform vec4 aqua_color : source_color = vec4(0.55, 0.90, 0.92, 1.0);
uniform float energy = 0.92;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float radius = length(p);
	float angle = atan(p.y, p.x);
	float tick = floor(TIME * 4.0) / 4.0;
	float spiral = sin(angle * 4.0 - radius * 18.0 + tick * 1.9);
	float bands = floor((spiral * 0.5 + 0.5) * 3.0) / 2.0;
	vec3 color = mix(edge_color.rgb, glow_color.rgb, bands);
	float core = 1.0 - smoothstep(0.05, 0.60, radius);
	color = mix(color, core_color.rgb, core * 0.62);
	// Aqua dawn sparks embedded in the rim.
	float aqua_band = step(0.83, radius) * step(radius, 0.92) * step(0.45, sin(angle * 9.0 + tick * 1.4));
	color = mix(color, aqua_color.rgb, aqua_band * 0.58);
	float ring = step(0.72, radius) * step(radius, 0.94);
	color += glow_color.rgb * ring * 0.24;
	float disc = 1.0 - smoothstep(0.91, 0.99, radius);
	vec3 emitted = color * energy;
	ALBEDO = emitted;
	EMISSION = emitted * 0.72;
	ALPHA = disc * (0.72 + bands * 0.22 + core * 0.08);
}
