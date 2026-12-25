shader_type spatial;
render_mode unshaded, cull_back;

// A full, raised tide over the abyssal temple. The sea is one closed tide
// block: its top is a sunlit pixel lagoon and its sides are the cut face of
// the water column. The shader reads the already-rendered scene through a
// screen texture, so the drowned architecture stays readable without a
// transparent sorting pass or depth pre-pass. The submerged stone is cooled
// and veiled by water, while open water over the ink sky is fully pigmented.
//
// On the lagoon top the shader also composites a real planar reflection from
// a mirrored camera (SubViewport on layer 16) and samples a projected sun
// shadow map rasterized from the actual above-water temple meshes. Shadowed
// water shifts toward a deep cool lapis tint while reflections stay legible
// inside shadows, matching pixel-art water.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D reflection_texture : source_color, filter_nearest, repeat_disable;

uniform vec4 deep_color : source_color = vec4(0.035, 0.300, 0.472, 1.0);
uniform vec4 outer_color : source_color = vec4(0.047, 0.486, 0.635, 1.0);
uniform vec4 mid_color : source_color = vec4(0.075, 0.635, 0.741, 1.0);
uniform vec4 lagoon_color : source_color = vec4(0.137, 0.761, 0.827, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.310, 0.871, 0.871, 1.0);
uniform vec4 aqua_color : source_color = vec4(0.549, 0.941, 0.882, 1.0);
uniform vec4 pale_color : source_color = vec4(0.769, 0.976, 0.922, 1.0);
uniform vec4 foam_color : source_color = vec4(0.953, 1.0, 0.969, 1.0);
uniform vec4 glint_color : source_color = vec4(0.788, 0.992, 1.0, 1.0);

uniform float river_level = 2.02;
uniform float river_bottom = -0.06;
uniform float ellipse_radius_x = 5.68;
uniform float ellipse_radius_z = 4.14;
uniform float time_override = -1.0;
uniform float loop_seconds = 6.0;
uniform float pixel_cells = 15.0;
uniform float sparkle_amount : hint_range(0.0, 1.0) = 0.82;
uniform float veil_strength : hint_range(0.0, 1.0) = 0.30;
uniform vec2 trident_waterline = vec2(0.54, -3.24);
uniform vec2 crown_waterline = vec2(0.15, -2.18);

// Planar reflection controls.
uniform bool reflection_enabled = false;
uniform mat4 reflection_matrix;
uniform float reflection_strength : hint_range(0.0, 1.5) = 1.15;
uniform float reflection_ripple = 0.32;
uniform vec4 reflection_water_tint : source_color = vec4(0.80, 0.96, 1.04, 1.0);
uniform float reflection_tint_amount : hint_range(0.0, 1.0) = 0.25;
uniform float reflection_scanline : hint_range(0.0, 1.0) = 0.16;

// Cast shadow & warm lantern bounce controls.
uniform vec3 sun_direction = vec3(0.903, 0.391, -0.159);
uniform vec3 sun_direction_view = vec3(0.0, 0.0, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.54, 0.68, 0.90, 1.0);
uniform vec4 sunlit_tint : source_color = vec4(1.03, 1.04, 1.0, 1.0);
uniform float shadow_softness : hint_range(0.0, 1.0) = 0.0;

// Real projected cast-shadow map (alpha coverage of the sun-flattened temple).
uniform sampler2D sun_shadow_texture : filter_linear, repeat_disable;
uniform mat4 sun_shadow_matrix;
uniform bool sun_shadow_enabled = false;
uniform float cast_shadow_strength : hint_range(0.0, 1.0) = 1.0;
uniform vec2 lantern_a_xz = vec2(-3.0, 1.05);
uniform vec2 lantern_b_xz = vec2(-0.95, 1.05);
uniform float lantern_glow_strength : hint_range(0.0, 1.0) = 0.22;
uniform vec4 lantern_glow_color : source_color = vec4(0.86, 0.87, 0.56, 1.0);

varying vec3 world_position;
varying vec3 world_normal;

const float COS_T = 0.9238795;
const float SIN_T = 0.3826834;

float pixel_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

vec3 palette(int index) {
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
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// The temple rises through the looking glass at several points. The largest
// silhouette is the trident: a sculpted, breathing foam collar marks where
// its shaft enters the tide.
float trident_ripple(vec2 q, float phase) {
	vec2 d = q - trident_waterline;
	// A tiny anisotropy follows the broad fork; the water footprint is round.
	d *= vec2(1.0, 1.13);
	float dist = length(d);
	float angle = atan(d.y, d.x);
	float lap = 0.017 * sin(angle * 3.0 + dist * 25.0 - phase * 2.0)
		+ 0.011 * sin(angle * 7.0 - dist * 42.0 + phase * 3.0)
		+ 0.007 * sin(dist * 85.0 - phase * 5.0);
	return dist + lap;
}

// The sea god's crown breaks the surface as a cluster of white peaks rather
// than a single shaft. Its shoal is a wider, lobed turquoise halo that bends
// around the spikes and rolls away toward the drowned temple.
float crown_shoal(vec2 q, float phase) {
	vec2 d = (q - crown_waterline) / vec2(0.39, 0.46);
	vec2 bent = vec2(d.x + 0.10 * d.y * d.y - 0.03, d.y + 0.07 * d.x * d.x);
	float dist = length(bent);
	float angle = atan(bent.y, bent.x);
	float lap = 0.052 * sin(angle * 5.0 + dist * 11.0 - phase * 2.0)
		+ 0.031 * sin(angle * 9.0 - dist * 17.0 + phase * 3.0)
		+ 0.019 * sin(angle * 3.0 + phase * 2.0);
	return dist + lap;
}

float lantern_pool(vec2 q, vec2 center, float phase) {
	float d = length((q - center) * vec2(1.0, 1.15));
	float lap = 0.10 * sin(d * 9.0 - phase * 2.0) + 0.05 * sin(q.x * 8.0 + q.y * 5.0 + phase);
	float v = clamp(1.0 - (d + lap) / 1.25, 0.0, 1.0);
	return floor(v * 4.0 + 0.001) / 4.0;
}

void fragment() {
	vec3 under = texture(screen_texture, SCREEN_UV).rgb;
	float under_lum = dot(under, vec3(0.2126, 0.7152, 0.0722));
	float t = time_override >= 0.0 ? time_override : TIME;
	float phase = TAU * t / loop_seconds;
	float stepped_t = floor(t * 12.0) / 12.0;
	float stepped_phase = TAU * stepped_t / loop_seconds;

	// Crisp regular pixel lattice shared by both the lagoon and its cut face.
	vec2 q = floor(world_position.xz * pixel_cells + vec2(0.0001)) / pixel_cells;

	vec3 water_colour;
	float brightness_boost = 0.0;
	float highlight = 0.0;
	float open_water = 1.0;
	bool is_top = world_normal.y > 0.42;

	if (is_top) {
		// ---------- The full lagoon top ----------
		// Inverse of the mesh's Y rotation, then normalise by ellipse radii.
		vec2 local = vec2(COS_T * q.x - SIN_T * q.y, SIN_T * q.x + COS_T * q.y);
		vec2 e = local / vec2(ellipse_radius_x, ellipse_radius_z);
		float r = length(e);
		float angle = atan(e.y, e.x);

		// Atoll-like sloping tide field. The lagoon is brightest and shallowest
		// around the drowned sanctuary, cooling to deep lapis at the far rim.
		float swell = sin(q.x * 1.55 + q.y * 1.22 + phase * 0.8)
			+ 0.58 * sin(q.x * 2.85 - q.y * 2.35 - phase * 1.45 + 0.66 * sin(q.y * 1.75));
		float facets = sin(angle * 5.0 + r * 8.5 - phase * 1.2) * 0.5
			+ sin(angle * 11.0 - r * 13.0 + phase * 0.7) * 0.25;
		float shore = 0.238 + r * 0.965 + swell * 0.071 + facets * 0.036;

		int index = 0;
		if (shore < 0.040) { index = 7; }
		else if (shore < 0.086) { index = 6; }
		else if (shore < 0.150) { index = 5; }
		else if (shore < 0.240) { index = 4; }
		else if (shore < 0.385) { index = 3; }
		else if (shore < 0.640) { index = 2; }
		else if (shore < 1.020) { index = 1; }
		else { index = 0; }

		// Broad rolling swell as stepped, blocky crest strokes. It drifts
		// across the temple and never resolves into smooth vector gradients.
		float swell_long = sin(q.y * 6.4 + q.x * 1.25 + phase + 0.55 * sin(q.x * 2.2))
			+ 0.62 * sin(q.y * 10.7 - q.x * 3.1 - phase * 2.0);
		float crest_gate = step(0.50, sin(q.x * 3.6 + q.y * 1.9 + phase));
		float dash = step(0.88, swell_long) * crest_gate;
		if (index >= 1 && index <= 4) {
			index += int(dash);
		}
		if (index == 2 && swell_long < -0.92) {
			index = 1;
		}

		// Fine white foam flecks crest the moving water; deterministic and
		// sparse enough to read as deliberately hand-placed pixels.
		float speck = sin(q.x * 7.3 - q.y * 5.1 + phase * 2.0 + 1.3 * sin(q.y * 4.0))
			* sin(q.x * 11.7 + q.y * 8.3 - phase * 3.0);
		float speck_mask = step(0.957, speck) * step(0.170, shore) * step(shore, 0.650);
		if (speck_mask > 0.5) {
			index = 7;
		}

		// The trident breaks the surface through this ring. It is a bright
		// island shoal of its own: white foam at the shaft, then graded rings
		// of pale aqua opening into the lagoon and erasing the deep water.
		float collar = trident_ripple(q, stepped_phase);
		if (collar < 0.148) { index = 7; }
		else if (collar < 0.228) { index = 6; }
		else if (collar < 0.325) { index = 5; }
		else if (collar < 0.440) { index = max(index, 4); }
		else if (collar < 0.600) { index = max(index, 3); }

		// A second, wider shoal gathers around the drowned king's crown.
		// Its lobes wrap the spikes instead of forming a plain disc.
		float shoal = crown_shoal(q, stepped_phase);
		if (shoal < 1.08) { index = max(index, 5); }
		else if (shoal < 1.24) { index = max(index, 4); }
		else if (shoal < 1.47) { index = max(index, 3); }
		else if (shoal < 1.78) { index = max(index, 2); }

		// Luminous rim: an unbroken, lapping pixel line around the tide block.
		float rim_breath = 0.011 * sin(angle * 17.0 + stepped_phase * 2.0)
			+ 0.007 * sin(angle * 31.0 - stepped_phase * 3.0);
		if (r + rim_breath > 0.984) { index = 7; }
		else if (r + rim_breath > 0.958) { index = max(index, 6); }
		else if (r + rim_breath > 0.922) { index = max(index, 5); }

		water_colour = palette(index);
		if (index >= 5) { highlight = 1.0; }

		// Pin-prick cross glints, each a few lattice cells wide, twinkling on
		// the pixel beat. They sit on colour bands rather than on white foam.
		if (sparkle_amount > 0.0 && index <= 5) {
			vec2 cell = floor(q * 9.0) / 9.0;
			float twinkle_step = mod(floor(t * 3.0 + 0.001), 18.0);
			float chance = pixel_hash(cell * 3.17 + vec2(twinkle_step * 1.93, 4.2));
			float cross_shape = step(abs(q.x - cell.x - 0.058), 0.040) * step(abs(q.y - cell.y - 0.055), 0.019)
				+ step(abs(q.x - cell.x - 0.058), 0.019) * step(abs(q.y - cell.y - 0.055), 0.061);
			float twinkle = step(1.0 - 0.062 * sparkle_amount, chance) * clamp(cross_shape, 0.0, 1.0);
			water_colour = mix(water_colour, glint_color.rgb, twinkle);
			brightness_boost = max(brightness_boost, twinkle);
		}
	} else {
		// ---------- The cut face of the sea ----------
		float height = max(river_level - river_bottom, 0.001);
		float level = (river_level - world_position.y) / height;
		// Snap the strata to small horizontal pixel courses.
		float yq = floor((river_level - world_position.y) * 16.0) / 16.0 / height;
		vec2 radial = normalize(world_position.xz / vec2(ellipse_radius_x, ellipse_radius_z) + vec2(0.0001));
		float around = atan(radial.y, radial.x);
		float lap = 0.018 * sin(around * 7.0 + stepped_phase * 2.0 + level * 12.0)
			+ 0.011 * sin(around * 15.0 - stepped_phase * 3.0 - level * 19.0);
		float layer = yq + lap;

		int index = 0;
		if (layer < 0.028) { index = 7; }
		else if (layer < 0.072) { index = 6; }
		else if (layer < 0.126) { index = 5; }
		else if (layer < 0.196) { index = 4; }
		else if (layer < 0.300) { index = 3; }
		else if (layer < 0.445) { index = 2; }
		else if (layer < 0.612) { index = 1; }
		else { index = 0; }

		// Drifting caustic bars in the face, snapped to the pixel courses so
		// the wall reads as a cross-section of living water, not glass.
		float face_angle = around + 0.11 * sin(q.x * 0.9 + q.y * 1.1);
		float bar_wave = sin(face_angle * 19.0 + layer * 22.0 + phase * 1.6)
			+ 0.55 * sin(face_angle * 37.0 - layer * 31.0 - phase * 2.2);
		float bar = step(1.18, bar_wave) * step(0.11, layer) * step(layer, 0.67);
		if (bar > 0.5 && index >= 1 && index <= 4) { index += 1; }

		// Foam grains curl just below the rim and ride the cut face.
		float face_speck = sin(face_angle * 83.0 + layer * 61.0 - phase * 3.0)
			* sin(face_angle * 47.0 - layer * 38.0 + phase * 2.0);
		float fleck = step(0.970, face_speck) * step(0.065, layer) * step(layer, 0.40);
		if (fleck > 0.5) { index = 7; }

		water_colour = palette(index);
		if (index >= 5) { highlight = 1.0; }

		// Volume tint: the right-facing belly catches the surface glow, the
		// far flank rolls into indigo. Quantised softly to avoid smooth 3D look.
		float lighting = dot(normalize(vec3(radial.x, 0.0, radial.y)), normalize(vec3(0.72, 0.0, 0.68)));
		float ribbon = 0.84 + 0.16 * floor((lighting * 0.5 + 0.5) * 4.0) / 3.0;
		water_colour *= mix(0.78, 1.08, clamp(ribbon, 0.0, 1.0));
		// A bright wet lip where the top surface folds into the cut face.
		if (level < 0.022) {
			water_colour = mix(water_colour, foam_color.rgb, 0.72);
		}
		open_water = 0.86;
		brightness_boost = max(brightness_boost, fleck * 0.55);
	}

	// ---------- Looking through water ----------
	// Where the sampled pixel is open abyss, scatter dominates and the sea is
	// saturated and solid. Where it is carved stone, the veil opens and a cool
	// absorption tint lets the submerged forms read clearly.
	float solid_hint = smoothstep(0.012, 0.38, under_lum);
	float veil = mix(0.88 * open_water + 0.07, veil_strength, solid_hint);

	// Foam, pale crests and rim highlights stay crisp and bright over stone.
	veil = max(veil, highlight * (0.86 - 0.10 * solid_hint) + brightness_boost * 0.10);

	vec3 absorbed = under * vec3(0.43, 0.70, 0.81);
	vec3 colour = mix(absorbed, water_colour, clamp(veil, 0.0, 1.0));
	// A little caustic lift on the brightest submerged pixels keeps the stone
	// from flattening into silhouette under the veil.
	colour += under * vec3(0.10, 0.24, 0.24) * solid_hint * (1.0 - clamp(veil, 0.0, 1.0) * 0.4);

	if (is_top) {
		// Warm golden light pools beneath the two lanterns, snapped to the lattice.
		float pool = max(lantern_pool(q, lantern_a_xz, stepped_phase), lantern_pool(q, lantern_b_xz, stepped_phase + 1.4));
		float pool_amount = pool * lantern_glow_strength * (1.0 - highlight * 0.55);
		colour = mix(colour, lantern_glow_color.rgb, clamp(pool_amount, 0.0, 1.0));

		// Planar reflection with lattice-snapped wave wobble and stepped weights.
		float weight = 0.0;
		vec3 refl_rgb = vec3(0.0);
		if (reflection_enabled && reflection_strength > 0.0) {
			float w1 = sin(q.x * 2.7 + q.y * 3.4 + stepped_phase * 2.0)
				+ 0.45 * sin(q.y * 6.3 - stepped_phase * 3.0);
			float w2 = cos(q.x * 3.9 - q.y * 2.1 - stepped_phase * 2.4);
			// Whole-lattice-cell wobble keeps reflected silhouettes coherent while
			// breaking them into rippling pixel bands across the tide lattice.
			vec2 wobble = vec2(floor(w1 * 1.4), floor(w2 * 1.4)) * (reflection_ripple / pixel_cells);
			vec4 clip = reflection_matrix * vec4(world_position + vec3(wobble.x, 0.0, wobble.y), 1.0);
			vec2 muv = clip.xy / max(clip.w, 0.0001) * 0.5 + 0.5;
			muv.y = 1.0 - muv.y;
			if (muv.x >= 0.0 && muv.x <= 1.0 && muv.y >= 0.0 && muv.y <= 1.0) {
				vec4 refl = texture(reflection_texture, muv);
				vec3 cam_world = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
				float ndv = clamp(dot(normalize(cam_world - world_position), world_normal), 0.0, 1.0);
				float fresnel = mix(0.88, 1.0, 1.0 - ndv);
				// Bright foam crests partially veil reflections, mid and deep bands carry them.
				float foam_suppress = mix(0.72, 1.0, 1.0 - highlight) * (1.0 - brightness_boost * 0.45);
				float scan = mix(1.0 - reflection_scanline, 1.0,
					mod(floor(FRAGCOORD.y + floor(stepped_t * 6.0)), 2.0));
				weight = clamp(refl.a * reflection_strength * fresnel * foam_suppress * scan, 0.0, 0.90);
				// Stepped alpha keeps reflections in pixel-art bands rather than smooth glass.
				weight = floor(weight * 6.0 + 0.5) / 6.0;
				refl_rgb = mix(refl.rgb, refl.rgb * reflection_water_tint.rgb, reflection_tint_amount);
			}
		}

		// Sample the real projected shadow mask by world position. Alpha is the
		// coverage of the sun-flattened above-water geometry, so every shape is
		// the true silhouette of pillars, arches, trident and crown spikes.
		float cast = 0.0;
		if (sun_shadow_enabled) {
			vec4 sclip = sun_shadow_matrix * vec4(world_position, 1.0);
			vec2 suv = sclip.xy / max(abs(sclip.w), 0.0001) * 0.5 + 0.5;
			suv.y = 1.0 - suv.y;
			if (suv.x >= 0.0 && suv.x <= 1.0 && suv.y >= 0.0 && suv.y <= 1.0) {
				cast = texture(sun_shadow_texture, suv).a;
			}
			cast = smoothstep(0.32, 0.68, cast) * clamp(cast_shadow_strength, 0.0, 1.0);
		}

		// Shadowed body shifts toward cool lapis; reflection silhouettes keep their
		// contrast inside shadows just like real water under a passing shadow.
		vec3 lit_body = colour * sunlit_tint.rgb;
		vec3 shadow_body = colour * shadow_tint.rgb;
		vec3 lit_col = mix(lit_body, refl_rgb, weight);
		vec3 shadow_col = mix(shadow_body, refl_rgb, weight);
		ALBEDO = mix(lit_col, shadow_col, cast);
	} else {
		// Cut face keeps its watery palette and pixel courses.
		ALBEDO = colour * 0.94;
	}
}
