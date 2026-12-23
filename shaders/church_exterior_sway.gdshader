shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_disable;
uniform float y_min = -0.31;
uniform float y_max = 0.20;
uniform float phase = 0.0;

void vertex() {
	float height_weight = clamp((VERTEX.y - y_min) / max(0.0001, y_max - y_min), 0.0, 1.0);
	height_weight *= height_weight;
	VERTEX.x += sin(TIME * 1.05 + phase + VERTEX.y * 8.0) * 0.013 * height_weight;
	VERTEX.z += cos(TIME * 0.83 + phase) * 0.007 * height_weight;
}

void fragment() {
	ALBEDO = texture(albedo_tex, UV).rgb;
	ROUGHNESS = 0.95;
	SPECULAR = 0.0;
}
