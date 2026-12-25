shader_type spatial;
render_mode unshaded, cull_disabled;

// Reflection-only proxy shader for the drowned ruins exterior.
// Rendered on layer 16 by the mirrored orthographic camera into a transparent
// SubViewport. Everything below the tide line is clipped away so only the
// facade, trees, statue, kelp, jellyfish and sailboat appear in the mirror.

uniform sampler2D albedo_texture : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
uniform float river_level = 1.72;
uniform vec3 sun_direction = vec3(-0.361, 0.731, 0.578);
uniform float proxy_brightness = 1.0;
uniform float glow_energy = 0.0;
uniform bool use_vertex_color = false;
// Opt-in tide fade: mirrored points progressively lose weight with the height
// of the real object above the waterline (equivalently, with the depth of its
// virtual image below the surface). The diorama enables this; the legacy
// endless ocean leaves it off and keeps its original opaque mirror mask.
uniform bool reflection_fade_enabled = false;
uniform float reflection_fade_start = 0.16;
uniform float reflection_fade_length = 2.7;

varying vec3 world_position;
varying vec3 world_normal;
varying vec3 vertex_color;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vertex_color = COLOR.rgb;
}

void fragment() {
	if (world_position.y < river_level - 0.015) {
		discard;
	}
	vec3 tex = texture(albedo_texture, UV).rgb * albedo_color.rgb;
	if (use_vertex_color) {
		tex *= vertex_color;
	}
	float ndl = dot(normalize(world_normal), normalize(sun_direction));
	vec3 lit_tint = vec3(1.20, 1.13, 1.00);
	vec3 mid_tint = vec3(0.84, 0.98, 1.04);
	vec3 dark_tint = vec3(0.48, 0.70, 0.88);
	vec3 tint = dark_tint;
	if (ndl > 0.35) {
		tint = lit_tint;
	} else if (ndl > -0.10) {
		tint = mid_tint;
	}
	vec3 colour = tex * tint * proxy_brightness;
	colour += emission_color.rgb * tex * emission_energy * 1.8;
	// The facade keeps its glowing stained-glass rose inside the reflection.
	if (glow_energy > 0.0) {
		float violet_rose = smoothstep(0.050, 0.145, min(tex.r, tex.b) - tex.g);
		float amber = smoothstep(0.105, 0.235, tex.r - tex.g) * smoothstep(0.115, 0.225, tex.g - tex.b);
		colour += tex * max(violet_rose, amber) * glow_energy * 1.5;
	}
	float fade = 1.0;
	if (reflection_fade_enabled) {
		// Texture alpha carries coverage * fade; the water shader un-premultiplies
		// the stored colour before applying this weight.
		float lift = max(world_position.y - river_level, 0.0);
		fade = exp(-max(lift - reflection_fade_start, 0.0) / max(reflection_fade_length, 0.001));
	}
	ALBEDO = colour;
	ALPHA = fade;
}
