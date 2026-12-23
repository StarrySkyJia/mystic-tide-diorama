shader_type spatial;
render_mode cull_disabled;

// The facade keeps its palette-limited albedo, while the warm glass swatches
// (rose, coral, amber, cream) softly emit like a candle behind the tracery.
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_disable;
uniform float glow_energy = 0.90;
uniform vec3 tint : source_color = vec3(1.0, 0.97, 0.93);

void fragment() {
	vec4 texel = texture(albedo_tex, UV);
	vec3 color = texel.rgb;
	float warmth = smoothstep(0.035, 0.21, color.r - color.g);
	float luminance = smoothstep(0.16, 0.55, color.r);
	float pulse = 0.90 + 0.07 * sin(TIME * 1.25) + 0.03 * sin(TIME * 3.70);
	ALBEDO = color * tint;
	vec3 candle = mix(color, vec3(1.0, 0.58, 0.46), 0.24);
	EMISSION = candle * vec3(1.10, 0.92, 0.82) * warmth * luminance * glow_energy * pulse;
	ROUGHNESS = 0.95;
	SPECULAR = 0.0;
}
