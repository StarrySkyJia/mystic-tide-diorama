shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec4 mist_color : source_color = vec4(0.42, 0.56, 0.65, 1.0);
uniform float opacity = 0.10;
uniform float phase = 0.0;

void fragment() {
	vec2 pixel_uv = floor(UV * vec2(72.0, 14.0)) / vec2(72.0, 14.0);
	float edge = smoothstep(0.0, 0.20, pixel_uv.x) * smoothstep(0.0, 0.20, 1.0 - pixel_uv.x);
	edge *= smoothstep(0.0, 0.28, pixel_uv.y) * smoothstep(0.0, 0.28, 1.0 - pixel_uv.y);
	float bands = 0.55 + 0.45 * sin(pixel_uv.x * 21.0 + pixel_uv.y * 8.0 + floor(TIME * 1.5 + phase));
	ALBEDO = mist_color.rgb;
	ALPHA = opacity * edge * smoothstep(-0.10, 0.90, bands);
}
