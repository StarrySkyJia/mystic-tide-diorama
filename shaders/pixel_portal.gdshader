shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec4 edge_color : source_color = vec4(0.36, 0.12, 0.56, 1.0);
uniform vec4 glow_color : source_color = vec4(0.84, 0.32, 0.76, 1.0);
uniform vec4 core_color : source_color = vec4(0.94, 0.66, 0.91, 1.0);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float radius = length(p);
	float angle = atan(p.y, p.x);
	float tick = floor(TIME * 5.0) / 5.0;
	float spiral = sin(angle * 5.0 - radius * 15.0 + tick * 2.2);
	float bands = floor((spiral * 0.5 + 0.5) * 3.0) / 2.0;
	vec3 color = mix(edge_color.rgb, glow_color.rgb, bands);
	float core = 1.0 - smoothstep(0.05, 0.62, radius);
	color = mix(color, core_color.rgb, core * 0.58);
	float edge = 1.0 - smoothstep(0.86, 1.0, radius);
	float rim = smoothstep(0.74, 0.88, radius) * edge;
	color += glow_color.rgb * rim * 0.35;
	ALBEDO = color;
	EMISSION = color * 0.55;
	ALPHA = edge * (0.78 + bands * 0.18);
}
