shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx, cull_disabled;

// Dedicated golden five-point top star. The whole pivot rides the tree crown's
// wind offset in the rig's coordinates (YuleTreeDressing); bending the mesh in
// its own camera-facing space would send neighbouring views in opposite ways.
// Its warm self-emission never flickers and never dims with the light switch.
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform float emission_energy = 1.35;
uniform vec3 gold_tint : source_color = vec3(1.0, 0.56, 0.06);

void fragment() {
	vec3 paint = texture(albedo_tex, UV).rgb;
	ALBEDO = gold_tint * 0.85;
	// Honey-gold body colour, never a white blown-out speck; constant regardless
	// of window or fairy switches.
	EMISSION = (gold_tint * 0.50 + paint * 0.08) * emission_energy;
	ROUGHNESS = 0.68;
	SPECULAR = 0.16;
}
