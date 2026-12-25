shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

// Vertex wind for the imported Christmas tree. The pivot is the trunk base, so
// height-weighted bending keeps roots still while tip and ornaments ride the
// same gentle wave. Accumulating snow is rendered as conforming snow shelves
// directly on upward-facing bough normals — never as separate round balls.
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D emissive_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform float emission_energy = 0.9;
uniform float wind_strength = 0.038;
uniform float wind_speed = 1.35;
uniform float bend_height = 0.55;
uniform float wind_time = 0.0;
uniform float snow_amount = 0.18;

varying vec3 local_pos;
varying vec3 local_nrm;

void vertex() {
	local_pos = VERTEX;
	local_nrm = NORMAL;
	float tt = wind_time;
	float w = clamp(VERTEX.y / bend_height, 0.0, 1.25);
	float sway = pow(w, 1.65);
	float gust = 0.62 + 0.38 * sin(tt * wind_speed * 0.47 + 0.6);
	float lean = sin(tt * wind_speed) * gust;
	float secondary = sin(tt * wind_speed * 2.1 + 1.4) * 0.24;
	float breeze = sin(tt * wind_speed * 1.7 + VERTEX.z * 3.3 + VERTEX.x * 2.6);
	VERTEX.x += wind_strength * sway * (lean * 0.82 + secondary) + 0.005 * w * breeze;
	VERTEX.z += wind_strength * sway * (cos(tt * wind_speed * 0.83 + 0.3) * 0.40 + breeze * 0.22);
}

void fragment() {
	vec3 paint = texture(albedo_tex, UV).rgb;
	float h = local_pos.y;
	float r = length(local_pos.xz);
	float ang = atan(local_pos.z, local_pos.x);

	// Irregular bough tiers: scalloped edges follow branch rings, and only
	// upward-facing foliage surfaces catch the powder.
	float scallop = sin(ang * 5.0 + h * 41.0) * 0.50
		+ cos(ang * 9.0 - h * 67.0) * 0.32
		+ sin(ang * 19.0 + h * 131.0) * 0.16;
	float score = local_nrm.y * 1.15 + scallop * 0.28 - max(r - 0.04, 0.0) * 0.40;
	float cov = mix(1.35, 0.32, clamp(snow_amount, 0.0, 1.0));
	float mask = smoothstep(cov - 0.035, cov + 0.035, score)
		* smoothstep(0.018, 0.04, snow_amount)
		* smoothstep(0.035, 0.065, h);
	float is_foliage = smoothstep(0.02, 0.08, paint.g - paint.r * 0.9);
	float foliage_mask = clamp(mask * mix(0.25, 1.0, is_foliage), 0.0, 1.0);

	vec3 snow_col = vec3(0.88, 0.92, 0.97);
	ALBEDO = mix(paint, snow_col, foliage_mask);
	EMISSION = texture(emissive_tex, UV).rgb * emission_energy * (1.0 - foliage_mask) + snow_col * 0.055 * foliage_mask;
	ROUGHNESS = 0.95;
	SPECULAR = 0.0;
}
