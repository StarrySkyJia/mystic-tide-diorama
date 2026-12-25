shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

// Conforming snow skin over the two sculpted powder banks. It samples the exact
// baked Yule_Ground heightfield, adds a thin layer of powder, subtracts live
// depression and lifts a soft pushed-aside lip. Outside the snow mask it dives
// below the un-lowered opaque ground (no cutaway walls, no black outlines).
uniform sampler2D depth_tex : filter_linear, repeat_disable;
uniform sampler2D base_height_tex : filter_nearest, repeat_disable;
uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 grid_size = vec2(192.0, 180.0);
uniform vec2 field_origin = vec2(-0.94, -0.28);
uniform vec2 field_extent = vec2(1.86, 1.74);
uniform vec2 bake_origin = vec2(-0.96856, -0.46);
uniform vec2 bake_extent = vec2(1.93712, 1.96);
uniform vec2 bake_res = vec2(512.0, 512.0);
uniform float max_depth = 0.056;
uniform float base_thickness = 0.012;
uniform float tuck_depth = 0.09;
uniform float rim_lift = 0.65;
// Ease the sampled relief so a narrow pressed groove catches soft powder light
// instead of turning its walls into hard, nearly black facets.
uniform float relief_softness = 0.58;
uniform vec3 snow_light : source_color = vec3(0.90, 0.94, 1.0);
uniform vec3 snow_trough : source_color = vec3(0.72, 0.83, 0.96);

varying vec2 field_uv;
varying float local_depth;


vec2 world_to_bake_uv(vec2 world_xz) {
	return (world_xz - bake_origin) / bake_extent;
}


float height_tap(ivec2 texel) {
	ivec2 tc = clamp(texel, ivec2(0), ivec2(int(bake_res.x) - 1, int(bake_res.y) - 1));
	// Manual nearest tap via UV texel centres works on every GLES3 device.
	vec2 uv = (vec2(tc) + vec2(0.5)) / bake_res;
	return textureLod(base_height_tex, uv, 0.0).r;
}


float ground_height_world(vec2 world_xz) {
	vec2 st = (world_to_bake_uv(world_xz) * bake_res) - vec2(0.5);
	st = clamp(st, vec2(0.0), bake_res - vec2(1.0));
	ivec2 i0 = ivec2(floor(st));
	vec2 f = st - vec2(i0);
	float a = height_tap(i0);
	float b = height_tap(i0 + ivec2(1, 0));
	float c = height_tap(i0 + ivec2(0, 1));
	float d = height_tap(i0 + ivec2(1, 1));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}


float depth_world(vec2 world_xz) {
	vec2 uv = (world_xz - field_origin) / field_extent;
	return textureLod(depth_tex, clamp(uv, vec2(0.0), vec2(1.0)), 0.0).r;
}


float surface_offset_world(vec2 world_xz) {
	float m = textureLod(mask_tex, world_to_bake_uv(world_xz), 0.0).r;
	float dn = depth_world(world_xz);
	// Soft displaced rim around the trench from an 8-tap ring just outside brush.
	float ring_r = 0.021;
	vec2 r1 = vec2(ring_r, 0.0);
	vec2 r2 = vec2(0.0, ring_r);
	vec2 r3 = vec2(ring_r * 0.7071);
	float ring = (depth_world(world_xz + r1) + depth_world(world_xz - r1)
		+ depth_world(world_xz + r2) + depth_world(world_xz - r2)
		+ depth_world(world_xz + r3) + depth_world(world_xz - r3)
		+ depth_world(world_xz + vec2(r3.x, -r3.y)) + depth_world(world_xz + vec2(-r3.x, r3.y))) * 0.125;
	float rim = max(ring - dn, 0.0) * max_depth * rim_lift * m;
	float dep = dn * max_depth * m;
	return base_thickness * m + rim - dep - tuck_depth * (1.0 - m);
}


float surface_y_world(vec2 world_xz) {
	return ground_height_world(world_xz) + surface_offset_world(world_xz);
}


float m_at(vec2 world_xz) {
	return textureLod(mask_tex, world_to_bake_uv(world_xz), 0.0).r;
}


void vertex() {
	field_uv = UV;
	vec2 wxz = field_origin + UV * field_extent;
	float sy = surface_y_world(wxz);
	VERTEX.y = sy;

	float eps = 0.018;
	float hl = surface_y_world(wxz - vec2(eps, 0.0));
	float hr = surface_y_world(wxz + vec2(eps, 0.0));
	float hz0 = surface_y_world(wxz - vec2(0.0, eps));
	float hz1 = surface_y_world(wxz + vec2(0.0, eps));
	NORMAL = normalize(vec3(-(hr - hl) / (2.0 * eps) * relief_softness, 1.0, -(hz1 - hz0) / (2.0 * eps) * relief_softness));
	local_depth = depth_world(wxz) * m_at(wxz);
}


void fragment() {
	vec3 paint = texture(albedo_tex, field_uv).rgb;
	// Painted snow from the original sculpt supplies organic tonal variation;
	// blend toward a clean frosty palette colour so banks read as fresh snow.
	vec3 fresh = mix(paint, snow_light, 0.78);
	float d = clamp(local_depth / max(max_depth, 0.0001), 0.0, 1.0);
	// Compressed snow is cooler and a little denser than the loose surface, but
	// it is still snow: keep most of the bright powder value in the packed mix.
	vec3 packed_snow = mix(snow_trough, fresh, 0.58);
	vec3 albedo = mix(fresh, packed_snow, smoothstep(0.06, 0.85, d)) * mix(1.0, 0.94, smoothstep(0.05, 1.0, d));
	float grain = sin(field_uv.x * 1431.0 + sin(field_uv.y * 997.0)) * sin(field_uv.y * 1553.0);
	albedo += vec3(0.008, 0.010, 0.014) * grain;
	ALBEDO = albedo;
	// A soft in-scattering fill keeps the compacted trough powder-blue under
	// night lighting, where steep wall normals otherwise fall almost to black.
	EMISSION = albedo * (0.025 + 0.15 * d);
	ROUGHNESS = mix(0.94, 0.86, d);
	SPECULAR = 0.14;
}
