shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque;

// Sunlit Atoll tide pool. The authored TideSurface mesh is a single closed
// disc; every colour below is procedural and quantised into crisp pixel rings.
// No screen texture, depth texture or renderer-specific feature is required.

uniform vec4 deep_color : source_color = vec4(0.051, 0.424, 0.592, 1.0);
uniform vec4 outer_color : source_color = vec4(0.059, 0.565, 0.698, 1.0);
uniform vec4 mid_color : source_color = vec4(0.078, 0.678, 0.776, 1.0);
uniform vec4 lagoon_color : source_color = vec4(0.125, 0.757, 0.835, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.282, 0.859, 0.878, 1.0);
uniform vec4 aqua_color : source_color = vec4(0.510, 0.933, 0.886, 1.0);
uniform vec4 pale_color : source_color = vec4(0.729, 0.969, 0.906, 1.0);
uniform vec4 foam_color : source_color = vec4(0.945, 1.0, 0.961, 1.0);
uniform vec4 glint_color : source_color = vec4(0.741, 0.988, 1.0, 1.0);
uniform float time_override = -1.0;
uniform float loop_seconds = 6.0;
uniform float pixel_cells = 15.0;
uniform float sparkle_amount : hint_range(0.0, 1.0) = 0.75;

varying vec3 world_position;

const float COS_T = 0.766;
const float SIN_T = 0.643;
float ellipse_field(vec2 p, vec2 centre, vec2 radii) {
	vec2 d = (p - centre) / radii;
	return sqrt(dot(d, d)) - 1.0;
}

// Waterline footprints follow the rock spires at the water level.
float shoreline_field(vec2 p) {
	float d = 1.0e4;
	d = min(d, ellipse_field(p, vec2(-0.28, 0.12), vec2(2.08, 1.64)));
	d = min(d, ellipse_field(p, vec2(-2.00, 0.15), vec2(1.40, 1.42)));
	d = min(d, ellipse_field(p, vec2(-3.10, 0.35), vec2(1.22, 1.26)));
	d = min(d, ellipse_field(p, vec2(1.43, -0.33), vec2(1.36, 1.34)));
	d = min(d, ellipse_field(p, vec2(2.65, 0.10), vec2(1.12, 1.16)));
	d = min(d, ellipse_field(p, vec2(1.78, 1.20), vec2(0.88, 0.86)));
	d = min(d, ellipse_field(p, vec2(0.38, 2.36), vec2(0.92, 0.87)));
	d = min(d, ellipse_field(p, vec2(-2.60, 1.55), vec2(0.85, 0.81)));
	d = min(d, ellipse_field(p, vec2(-4.33, 1.48), vec2(0.81, 0.77)));
	d = min(d, ellipse_field(p, vec2(4.58, 1.25), vec2(0.89, 0.84)));
	d = min(d, ellipse_field(p, vec2(5.15, 1.63), vec2(0.43, 0.41)));
	d = min(d, ellipse_field(p, vec2(3.58, 2.08), vec2(0.30, 0.27)));
	d = min(d, ellipse_field(p, vec2(-1.42, 2.46), vec2(0.23, 0.21)));
	return d;
}

float pixel_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

vec3 palette(int index) {
	// Ordered from cool deep water to warm-white shoreline foam.
	if (index <= 0) { return deep_color.rgb; }
	if (index == 1) { return outer_color.rgb; }
	if (index == 2) { return mid_color.rgb; }
	if (index == 3) { return lagoon_color.rgb; }
	if (index == 4) { return shallow_color.rgb; }
	if (index == 5) { return aqua_color.rgb; }
	if (index == 6) { return pale_color.rgb; }
	return foam_color.rgb;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = time_override >= 0.0 ? time_override : TIME;
	float phase = TAU * t / loop_seconds;
	// Stepped shoreline breathing at a pixel-art cadence (12 steps per loop).
	float ts = floor(t * 12.0) / 12.0;
	float pshape = TAU * ts / loop_seconds;

	// Snap to a regular world-space lattice so highlights read as hand-placed pixels.
	vec2 q = floor(world_position.xz * pixel_cells) / pixel_cells;
	// Inverse of the stage rotation used by the builder: Godot (x,z) -> stage (s,c).
	float stage_s = COS_T * q.x - SIN_T * q.y;
	float stage_c = SIN_T * q.x + COS_T * q.y;
	vec2 p = vec2(stage_s, stage_c);

	float raw_shore = shoreline_field(p);
	// Deep inside a rock footprint the only visible water is the sheltered pool
	// glimpsed through the carved sea arch. Keep it jewel-toned instead of foam.
	bool cave_pool = raw_shore < -0.032;
	float shore = raw_shore;
	// Soft lapping ribbon: thin waves roll in and out around every rock foot.
	float lapping = 0.014 * sin(stage_s * 8.0 + stage_c * 4.2 + pshape * 2.0)
		+ 0.008 * sin(stage_s * 16.0 - stage_c * 9.0 - pshape * 3.0)
		+ 0.006 * sin(stage_c * 21.0 + stage_s * 5.0 + pshape * 4.0);
	shore += lapping;

	// Faceted colour bands: foam at the rock edge, then pale aqua shallows,
	// saturated lagoon, and cooler blue toward the cut rim of the plinth.
	int index = 0;
	if (shore < 0.040) { index = 7; }
	else if (shore < 0.086) { index = 6; }
	else if (shore < 0.150) { index = 5; }
	else if (shore < 0.240) { index = 4; }
	else if (shore < 0.385) { index = 3; }
	else if (shore < 0.640) { index = 2; }
	else if (shore < 1.02) { index = 1; }
	else { index = 0; }

	// Broad rolling swell expressed as sparse, blocky crest strokes.
	float swell = sin(stage_c * 6.4 + stage_s * 1.25 + phase * 1.0 + 0.55 * sin(stage_s * 2.2))
		+ 0.62 * sin(stage_c * 10.7 - stage_s * 3.1 - phase * 2.0);
	float dash = step(0.90, swell) * step(0.50, sin(stage_s * 3.6 + stage_c * 1.9 + phase));
	if (index >= 1 && index <= 4) {
		index += int(dash);
	} else if (index == 2 && swell < -0.82) {
		index = 1;
	}

	// Small white foam flecks drifting just outside the lapping ring.
	float speck = sin(stage_s * 7.3 - stage_c * 5.1 + phase * 2.0 + 1.3 * sin(stage_c * 4.0))
		* sin(stage_s * 11.7 + stage_c * 8.3 - phase * 3.0);
	float speck_mask = step(0.955, speck) * step(0.075, shore) * step(shore, 0.42);
	if (speck_mask > 0.5) { index = 7; }

	vec3 colour = palette(index);
	if (cave_pool) {
		float glimmer = 0.5 + 0.5 * sin(stage_s * 16.0 + stage_c * 9.0 + pshape * 2.0);
		vec3 inner_a = mix(deep_color.rgb, outer_color.rgb, 0.72);
		vec3 inner_b = mix(mid_color.rgb, lagoon_color.rgb, 0.60);
		colour = mix(inner_a, inner_b, floor(glimmer * 4.0) / 4.0);
	}

	// Pin-prick sun glints: sparse, animated, deterministic world-space cells.
	if (sparkle_amount > 0.0 && index <= 5 && !cave_pool) {
		vec2 cell = floor(p * 10.0) / 10.0;
		float tick = floor(t * 8.0) / 8.0;
		float chance = pixel_hash(cell * 3.17 + vec2(floor(tick * 3.0 + 0.001) * 1.93, 4.2));
		float cross_shape = step(abs(p.x - cell.x - 0.05), 0.055) * step(abs(p.y - cell.y - 0.05), 0.022)
			+ step(abs(p.x - cell.x - 0.05), 0.020) * step(abs(p.y - cell.y - 0.05), 0.060);
		float twinkle = step(1.0 - 0.045 * sparkle_amount, chance) * clamp(cross_shape, 0.0, 1.0);
		colour = mix(colour, glint_color.rgb, twinkle);
	}

	ALBEDO = colour;
}
