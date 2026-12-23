shader_type spatial;
render_mode cull_disabled;

// The source rose window is already part of this texture. Only its palette
// swatches emit; masonry and moss never receive a procedural window overlay.
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_disable;
uniform float glow_energy = 0.55;

void fragment() {
	vec3 color = texture(albedo_tex, UV).rgb;
	float violet_rose = smoothstep(0.050, 0.145, min(color.r, color.b) - color.g);
	float amber = smoothstep(0.105, 0.235, color.r - color.g) * smoothstep(0.115, 0.225, color.g - color.b);
	float glass = max(violet_rose, amber);
	float pulse = 0.95 + 0.05 * sin(TIME * 1.10);
	ALBEDO = color;
	EMISSION = color * glass * glow_energy * pulse;
	ROUGHNESS = 0.96;
	SPECULAR = 0.0;
}
