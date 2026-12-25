shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// The day/moon disc: one soft-edged core inside a wider halo, screen-facing,
// unlit and faded by the celestial clock. Depth is never written so the quad
// stays a pure sky element behind every lit surface, while the default depth
// test still lets the drowned facade occlude it.

uniform vec4 core_color : source_color = vec4(1.0, 0.95, 0.78, 1.0);
uniform vec4 halo_color : source_color = vec4(1.0, 0.84, 0.55, 1.0);
uniform float core_radius = 0.34;
uniform float glow_radius = 0.52;
uniform float fade = 1.0;

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float core = 1.0 - smoothstep(core_radius, core_radius + 0.06, d);
	float halo = (1.0 - smoothstep(core_radius, glow_radius, d)) * 0.5;
	float alpha = max(core, halo) * fade;
	if (alpha < 0.01) {
		discard;
	}
	ALBEDO = mix(halo_color.rgb, core_color.rgb, core);
	ALPHA = alpha;
}
