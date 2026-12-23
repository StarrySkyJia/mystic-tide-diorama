shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

// Stepped additive halo that lets the rose window spill honey-rose dawn light
// onto the cool stone tracery around it. Quantised rings keep the pixel look.
uniform vec3 inner_color : source_color = vec3(1.0, 0.76, 0.54);
uniform vec3 outer_color : source_color = vec3(1.0, 0.48, 0.56);
uniform float strength = 0.82;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float radius = length(p);
	float t = clamp(1.0 - radius, 0.0, 1.0);
	float level = (floor(t * 8.0) + 0.5) / 8.0;
	float falloff = level * level;
	vec3 col = mix(outer_color, inner_color, smoothstep(0.10, 0.75, t));
	ALBEDO = col;
	ALPHA = falloff * strength * step(radius, 1.0);
}
