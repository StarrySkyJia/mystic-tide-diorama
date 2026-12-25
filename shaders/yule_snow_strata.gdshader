shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

// Cut-away face of the thick snow terrace. Wind-packed ice layers under powder.
uniform vec3 top_color : source_color = vec3(0.79, 0.88, 1.0);
uniform vec3 middle_color : source_color = vec3(0.46, 0.64, 0.88);
uniform vec3 deep_color : source_color = vec3(0.20, 0.34, 0.58);
uniform float layer_count = 22.0;
uniform float layer_noise = 0.035;

varying vec2 strata_uv;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void vertex() {
	strata_uv = UV;
}

void fragment() {
	vec2 uv = strata_uv;
	float edge = uv.y;
	vec3 base = mix(deep_color, middle_color, smoothstep(0.0, 0.56, edge));
	base = mix(base, top_color, smoothstep(0.62, 1.0, edge));
	// Wind-blown deposition layers are wavy, never ruler-straight.
	float warp = sin(uv.x * 31.0 + uv.y * 9.0) * 0.8 + sin(uv.x * 77.0 - uv.y * 16.0) * 0.35;
	float bands = sin(uv.y * layer_count * 6.28318 + warp);
	float strata = smoothstep(0.72, 0.98, bands);
	base = mix(base, top_color * 0.95, strata * 0.16);
	float frost = hash21(floor(vec2(uv.x * 300.0, uv.y * 85.0)));
	base += vec3(0.08, 0.11, 0.15) * step(0.90, frost) * edge;
	ALBEDO = base;
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
}
