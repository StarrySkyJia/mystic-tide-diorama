shader_type spatial;
render_mode unshaded, cull_disabled;

// Reflection-only proxy shader for the flooded abyssal temple.
// Rendered on dedicated layer 16 by the mirrored camera into a transparent
// SubViewport. Submerged fragments are clipped at the tide line, and lighting
// is stylised into three cel bands so silhouettes stay crisp on pixel water.

uniform sampler2D albedo_texture : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
uniform float river_level = 2.02;
uniform vec3 sun_direction = vec3(0.354, 0.609, -0.727);
uniform float proxy_brightness = 1.0;
uniform bool use_vertex_color = false;

varying vec3 world_position;
varying vec3 world_normal;
varying vec3 vertex_color;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vertex_color = COLOR.rgb;
}

void fragment() {
	if (world_position.y < river_level - 0.012) {
		discard;
	}
	vec3 tex = texture(albedo_texture, UV).rgb * albedo_color.rgb;
	if (use_vertex_color) {
		tex *= vertex_color;
	}
	float ndl = dot(normalize(world_normal), normalize(sun_direction));
	vec3 lit_tint = vec3(1.20, 1.15, 1.06);
	vec3 mid_tint = vec3(0.78, 0.96, 1.06);
	vec3 dark_tint = vec3(0.42, 0.68, 0.88);
	vec3 tint = dark_tint;
	if (ndl > 0.35) {
		tint = lit_tint;
	} else if (ndl > -0.10) {
		tint = mid_tint;
	}
	vec3 colour = tex * tint * proxy_brightness;
	colour += emission_color.rgb * tex * emission_energy * 1.6;
	ALBEDO = colour;
}
