shader_type spatial;
render_mode cull_disabled;

// Gentle tidal sway: vertices are displaced in mesh space (raw metres) with a
// quadratic weight toward the tips. The palette texture is untouched.
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_disable;
uniform float y_min = -0.31;
uniform float y_max = -0.13;
uniform float sway_amount = 0.018;
uniform float sway_speed = 1.15;
uniform float sway_phase = 0.0;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);

void vertex() {
	float h = clamp((VERTEX.y - y_min) / max(0.0001, y_max - y_min), 0.0, 1.0);
	float weight = h * h;
	float t = TIME * sway_speed + sway_phase;
	VERTEX.x += (sin(t + VERTEX.y * 9.0) * sway_amount + sin(t * 0.53 + VERTEX.z * 5.0) * sway_amount * 0.45) * weight;
	VERTEX.z += cos(t * 0.82 + VERTEX.x * 7.0 + sway_phase) * sway_amount * 0.55 * weight;
}

void fragment() {
	ALBEDO = texture(albedo_tex, UV).rgb * tint;
	ROUGHNESS = 0.92;
	SPECULAR = 0.0;
}
