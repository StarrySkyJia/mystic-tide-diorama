shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Low warm fog banks built from chunky pixel clouds: rounded billows with
// quantised density steps, never hard rectangular slabs.
uniform vec4 mist_color : source_color = vec4(1.0, 0.84, 0.77, 1.0);
uniform float opacity = 0.14;
uniform float seed = 0.0;

void fragment() {
	vec2 cells = vec2(26.0, 10.0);
	vec2 cell = floor(UV * cells);
	vec2 c = (cell + 0.5) / cells;
	vec2 q = c * 2.0 - 1.0;
	float envelope = 1.0 - (q.x * q.x * 0.98 + q.y * q.y * 1.08);
	float wave = sin(q.x * 3.6 + seed * 6.283 + TIME * 0.22) * 0.11
		+ sin(q.x * 7.3 + seed * 3.1 - TIME * 0.16) * 0.055;
	float billow = sin(q.x * 5.2 + q.y * 2.4 + seed * 12.0 + TIME * 0.12) * 0.035;
	float density = envelope + wave + billow;
	float grain = fract(sin(dot(cell + seed * 17.0, vec2(12.9898, 78.233))) * 43758.5453);
	float cloud = clamp(density * 1.25 + (grain - 0.5) * 0.14, 0.0, 1.0) * step(0.02, density);
	float stepped = floor(cloud * 9.0) / 9.0;
	float lift = smoothstep(-0.8, 0.8, q.y);
	vec3 col = mist_color.rgb * (0.92 + 0.08 * lift);
	ALBEDO = col;
	ALPHA = opacity * stepped;
}
