shader_type spatial;
// Contact foam follows the actual water-side contour of static colliders.
// Every quad is animated by wave height and a travelling lapping phase; the
// broken lace and translucent turquoise shoulder are procedural, not a sprite.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform vec4 foam_edge_color : source_color = vec4(0.808, 0.969, 0.973, 1.0);
uniform vec4 foam_body_color : source_color = vec4(0.557, 0.875, 0.894, 1.0);
uniform vec4 foam_light_color : source_color = vec4(0.988, 1.0, 0.988, 1.0);
uniform float foam_light_gain : hint_range(0.0, 1.0) = 1.0;
// Zero keeps the original two-tone lacquer.  A positive ramp adds the mid
// aqua stop and feathers both the body and the lit lip of the lattice.
uniform float crest_ramp : hint_range(0.0, 1.0) = 0.0;
varying vec4 contact_state;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(cell), hash21(cell + vec2(1.0, 0.0)), f.x),
		mix(hash21(cell + vec2(0.0, 1.0)), hash21(cell + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	contact_state = INSTANCE_CUSTOM;
}

void fragment() {
	// u follows the contour, v points into open water.
	vec2 uv = UV * 2.0 - 1.0;
	float surge = clamp(contact_state.x, 0.0, 1.0);
	float seed = contact_state.y;
	float opacity_now = contact_state.w;
	float ends = 1.0 - smoothstep(0.66, 1.0, abs(uv.x));
	float meander = 0.07 * sin(uv.x * 4.7 + seed * 21.0) + 0.035 * sin(uv.x * 9.3 - seed * 13.0);
	float distance_from_contact = uv.y - meander;
	float width = (0.50 + 0.16 * surge) * (0.86 + 0.20 * value_noise(vec2(uv.x * 1.8 + seed * 19.0, seed)));
	float inner = smoothstep(-0.14, 0.03, distance_from_contact);
	float outer = 1.0 - smoothstep(width * 0.56, width, distance_from_contact);
	float band = inner * outer;
	// Two scales of cellular holes make a ragged foam lattice with water
	// showing through. The outer lip stays thin, bright and responsive.
	vec2 drift = vec2(TIME * 0.08 + seed * 17.0, TIME * 0.045 + seed * 9.0);
	float cells = value_noise((vec2(uv.x, distance_from_contact) + drift) * vec2(4.6, 7.5));
	float flecks = value_noise((vec2(uv.x, distance_from_contact) - drift * 0.6) * vec2(9.5, 13.0) + vec2(seed * 31.0, 3.0));
	float lace = smoothstep(0.36, 0.62, cells * 0.72 + flecks * 0.28);
	lace = mix(lace, 1.0, 0.22 + 0.16 * surge);
	float lip_position = width * 0.72 + 0.045 * sin(uv.x * 8.4 + seed * 41.0);
	float lip = 1.0 - smoothstep(0.0, 0.11, abs(distance_from_contact - lip_position));
	float shoulder = (1.0 - smoothstep(0.0, width * 0.50, max(distance_from_contact, 0.0))) * 0.22;
	float density = band * lace * 0.88 + lip * band * 0.42 + band * shoulder * 0.38;
	float crest = clamp(lace * 0.72 + lip * 0.65, 0.0, 1.0);
	vec3 tint;
	if (crest_ramp > 0.001) {
		vec3 body = mix(foam_edge_color.rgb, foam_body_color.rgb, smoothstep(0.02, 0.58, crest));
		float lit = smoothstep(0.30, 1.0, crest) * foam_light_gain;
		tint = mix(body, foam_light_color.rgb, lit);
	} else {
		tint = mix(vec3(0.62, 0.93, 0.94), vec3(0.97, 1.0, 0.97), crest * foam_light_gain);
	}
	tint *= mix(0.77, 1.08, surge);
	ALBEDO = tint;
	ALPHA = clamp(density * ends * opacity_now * opacity, 0.0, 1.0);
}
