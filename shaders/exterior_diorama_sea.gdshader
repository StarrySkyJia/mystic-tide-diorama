shader_type spatial;
render_mode unshaded, cull_back;

// Ruins exterior diorama tide. One closed square sea-glass block carries the same
// light model as the abyssal temple: a sunlit/seeded pixel lagoon on top,
// a cut water-column face and a real projected sun-shadow mask. The planar
// mirror is rendered by exterior_reflection.gd (layer 16 SubViewport) and is
// sampled here through its orthographic projection with lattice-snapped wobble.
// Colour stays derived from the live shallow/deep swatches owned by
// OceanWater, so the on-screen water colour pickers recolour every course.
// The top is deliberately translucent over rendered submerged masonry, while
// its shallow lagoon steps and rim lace keep the liquid surface unmistakable.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D wave_noise : repeat_enable, filter_linear;
uniform sampler2D ext_reflection_texture : source_color, filter_nearest, repeat_disable;
uniform sampler2D sun_shadow_texture : filter_linear, repeat_disable;

uniform vec4 shallow_color : source_color = vec4(0.224, 0.749, 0.788, 1.0);
uniform vec4 deep_color : source_color = vec4(0.106, 0.380, 0.635, 1.0);
uniform vec4 foam_color : source_color = vec4(0.682, 0.925, 0.906, 1.0);
uniform vec4 glint_color : source_color = vec4(0.557, 0.875, 0.894, 1.0);

uniform float ocean_time = 0.0;
uniform float swell_strength = 1.0;
uniform float pixel_cells = 16.0;
uniform float foam_amount : hint_range(0.0, 1.0) = 0.32;
uniform float sparkle_amount : hint_range(0.0, 1.0) = 0.34;
uniform float crest_glow : hint_range(0.0, 1.0) = 0.82;
uniform float veil_strength : hint_range(0.0, 1.0) = 0.30;
// Live clarity slider (0 = opaque lagoon paint, 1 = the tuned clear film).
// 100% keeps veil_strength as the thinnest film over the drowned masonry.
uniform float water_transparency : hint_range(0.0, 1.0) = 1.0;
// Suspended sediment slider: 0 = the tuned crystal tide, 1 = dense silt that
// scatters the drowned stonework into milky lagoon haze and dulls the surface.
uniform float water_turbidity : hint_range(0.0, 1.0) = 0.0;
uniform vec4 murk_color : source_color = vec4(0.52, 0.65, 0.56, 1.0);
uniform float tide_shift = 0.08;
uniform float water_level = 1.72;
uniform float river_bottom = -1.28;
uniform vec2 slab_center = vec2(-0.2, -0.1);
uniform float slab_half_extent = 10.1;

// Planar reflection (scripts/exterior_reflection.gd).
uniform mat4 ext_reflection_matrix = mat4(1.0);
uniform bool ext_reflection_enabled = false;
uniform float ext_reflection_strength : hint_range(0.0, 1.5) = 1.06;
uniform float ext_reflection_ripple = 0.24;
uniform vec4 ext_reflection_water_tint : source_color = vec4(0.82, 0.96, 1.02, 1.0);
uniform float ext_reflection_tint_amount : hint_range(0.0, 1.0) = 0.16;
uniform float ext_reflection_scanline : hint_range(0.0, 1.0) = 0.10;
uniform vec3 ext_reflection_sun_direction = vec3(-0.361, 0.731, 0.578);
// Mirrored proxies store coverage * tide fade in alpha. Higher real geometry
// (deeper virtual image) fades first; turbidity shortens that distance and
// softens the remaining reflection.
uniform float ext_reflection_fade_start : hint_range(0.0, 2.0) = 0.16;
uniform float ext_reflection_fade_length : hint_range(0.1, 12.0) = 2.7;
uniform float ext_reflection_turbidity_scale : hint_range(0.0, 12.0) = 3.8;
uniform float ext_reflection_turbidity_loss : hint_range(0.0, 1.0) = 0.58;

// Real projected cast-shadow mask rasterized from above-water proxies.
uniform mat4 sun_shadow_matrix = mat4(1.0);
uniform bool sun_shadow_enabled = false;
uniform float cast_shadow_strength : hint_range(0.0, 1.0) = 0.84;
uniform vec4 sunlit_tint : source_color = vec4(1.045, 1.035, 0.975, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.42, 0.58, 0.82, 1.0);

varying vec3 world_position;
varying vec3 world_normal;

float hash12(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec3 sea_palette(int index, vec3 pale) {
	vec3 deep = deep_color.rgb;
	vec3 shallow = shallow_color.rgb;
	if (index <= 0) { return deep * 0.50; }
	if (index == 1) { return deep * 0.68; }
	if (index == 2) { return mix(deep, shallow, 0.16) * vec3(0.82, 0.93, 0.95); }
	if (index == 3) { return mix(deep, shallow, 0.34) * vec3(0.82, 0.92, 0.94); }
	if (index == 4) { return mix(deep, shallow, 0.56) * vec3(0.88, 0.95, 0.96); }
	if (index == 5) { return mix(deep, shallow, 0.78) * vec3(0.94, 0.98, 0.98); }
	if (index == 6) { return mix(shallow, pale, 0.34); }
	return foam_color.rgb;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 under = texture(screen_texture, SCREEN_UV).rgb;
	float under_lum = dot(under, vec3(0.2126, 0.7152, 0.0722));
	float t = ocean_time;
	float phase = TAU * t / 6.0;
	float stepped_t = floor(t * 12.0) / 12.0;
	float stepped_phase = TAU * stepped_t / 6.0;

	vec2 q = (floor(world_position.xz * pixel_cells) + vec2(0.5)) / pixel_cells;
	vec2 local = (q - slab_center) / slab_half_extent;
	// Chebyshev rings follow the square deck: shallow sea-glass around the
	// sunken nave, stepping out through lagoon teal to deep cerulean at the rim.
	float r = max(abs(local.x), abs(local.y));
	float angle = atan(local.y, local.x);

	vec3 pale = mix(shallow_color.rgb, vec3(0.83, 1.0, 0.925), 0.74);
	vec3 water_color = sea_palette(0, pale);
	float highlight = 0.0;
	float open_water = 1.0;
	bool is_top = world_normal.y > 0.42;

	if (is_top) {
		// Three scrolling bands of the seeded noise map paint broad basins,
		// rolling swells and fine chop. The square-ring term lifts the pool around
		// the ruin into sunlit sea-glass and sinks the far rim to deep cerulean.
		vec2 basin_uv = q * vec2(0.0205, 0.0225) + vec2(0.018, 0.007) * t;
		vec2 swell_uv = q * vec2(0.046, 0.050) + vec2(-0.054, 0.031) * t + vec2(0.27, 0.63);
		vec2 chop_uv = q * vec2(0.095, 0.105) + vec2(0.155, -0.085) * t + vec2(0.41, 0.18);
		float broad = texture(wave_noise, basin_uv).r;
		float rolling = texture(wave_noise, swell_uv).g;
		float fine = texture(wave_noise, chop_uv).b;
		float field = broad * 0.58 + rolling * 0.50 + fine * 0.10 - 0.47 + tide_shift;
		field += 0.125 - 0.36 * r;

		int index = 0;
		if (field < -0.095) { index = 0; }
		else if (field < 0.030) { index = 1; }
		else if (field < 0.150) { index = 2; }
		else if (field < 0.270) { index = 3; }
		else if (field < 0.390) { index = 4; }
		else if (field < 0.500) { index = 5; }
		else { index = 6; }

		water_color = sea_palette(index, pale);

		// High-tide courses melt gently between cyan and sea-glass, then the
		// finest chop gates narrow pixels of soft foam across the crests.
		if (index >= 5) {
			float high_tide = smoothstep(0.430, 0.760, field);
			water_color = mix(sea_palette(5, pale), sea_palette(6, pale), high_tide);
			highlight = high_tide * 0.46;
		}
		if (foam_amount > 0.001) {
			float crest_cut = mix(0.56, 0.45, foam_amount);
			float lace_cut = mix(0.80, 0.55, foam_amount);
			float crest_rise = smoothstep(crest_cut, crest_cut + 0.17, field);
			float lace_rise = smoothstep(lace_cut - 0.10, lace_cut + 0.12, fine);
			float breaker = crest_rise * lace_rise;
			float breaker_light = smoothstep(0.0, 1.0, breaker) * crest_glow;
			water_color = mix(water_color, foam_color.rgb, breaker_light);
			highlight = max(highlight, breaker * 0.78);
		}

		// Luminous, breathing square shoreline where the top folds into the cut face.
		float rim_breath = 0.009 * sin(angle * 29.0 + stepped_phase * 2.0)
			+ 0.006 * sin(angle * 47.0 - stepped_phase * 3.0);
		float rim_band = r + rim_breath;
		if (rim_band > 0.986) {
			water_color = mix(water_color, foam_color.rgb, 0.88);
			highlight = max(highlight, 0.72);
		} else if (rim_band > 0.962) {
			water_color = mix(water_color, sea_palette(6, pale), 0.58);
			highlight = max(highlight, 0.34);
		}

		// Sparse pin-prick cross glints twinkling on the coarse pixel beat.
		if (sparkle_amount > 0.0 && index >= 2) {
			vec2 cell = (floor(world_position.xz * 4.6) + vec2(0.5)) / 4.6;
			float twinkle_step = mod(floor(t * 3.2 + 0.001), 20.0);
			float chance = hash12(cell * 3.17 + vec2(twinkle_step * 1.93, 4.2));
			vec2 d = q - cell;
			float horizontal = step(abs(d.x), 0.085) * step(abs(d.y), 0.030);
			float vertical = step(abs(d.x), 0.030) * step(abs(d.y), 0.085);
			float twinkle = step(1.0 - 0.070 * sparkle_amount, chance) * max(horizontal, vertical);
			water_color = mix(water_color, glint_color.rgb, twinkle);
			highlight = max(highlight, twinkle * (0.34 + 0.24 * sparkle_amount));
		}
	} else {
		// ---------- Cut face of the tide block ----------
		float height = max(water_level - river_bottom, 0.001);
		float level = clamp((water_level - world_position.y) / height, 0.0, 1.0);
		float yq = floor((water_level - world_position.y) * 16.0) / 16.0 / height;
		vec2 radial = normalize(world_position.xz - slab_center + vec2(0.0001));
		float around = atan(radial.y, radial.x);
		float lap = 0.018 * sin(around * 7.0 + stepped_phase * 2.0 + level * 12.0)
			+ 0.011 * sin(around * 15.0 - stepped_phase * 3.0 - level * 19.0);
		float layer = yq + lap;

		int index = 0;
		if (layer < 0.040) { index = 7; }
		else if (layer < 0.090) { index = 6; }
		else if (layer < 0.150) { index = 5; }
		else if (layer < 0.230) { index = 4; }
		else if (layer < 0.330) { index = 3; }
		else if (layer < 0.460) { index = 2; }
		else if (layer < 0.590) { index = 1; }
		else { index = 0; }

		// Drifting caustic bars snapped to horizontal pixel courses.
		float face_angle = around + 0.11 * sin(q.x * 0.9 + q.y * 1.1);
		float bar_wave = sin(face_angle * 19.0 + layer * 22.0 + phase * 1.6)
			+ 0.55 * sin(face_angle * 37.0 - layer * 31.0 - phase * 2.2);
		float bar = step(1.18, bar_wave) * step(0.11, layer) * step(layer, 0.67);
		if (bar > 0.5 && index >= 1 && index <= 4) { index += 1; }

		float face_speck = sin(face_angle * 83.0 + layer * 61.0 - phase * 3.0)
			* sin(face_angle * 47.0 - layer * 38.0 + phase * 2.0);
		float fleck = step(0.970, face_speck) * step(0.085, layer) * step(layer, 0.42);
		if (fleck > 0.5) { index = 7; }

		water_color = sea_palette(index, pale);
		if (index >= 5) { highlight = 1.0; }

		float lighting = dot(normalize(vec3(radial.x, 0.0, radial.y)), normalize(vec3(0.72, 0.0, 0.68)));
		float ribbon = 0.84 + 0.16 * floor((lighting * 0.5 + 0.5) * 4.0) / 3.0;
		water_color *= mix(0.76, 1.06, clamp(ribbon, 0.0, 1.0));
		if (level < 0.024) {
			water_color = mix(water_color, foam_color.rgb, 0.62);
		}
		open_water = 0.84;
		highlight = max(highlight, fleck * 0.55);
	}

	// ---------- Suspended silt (turbidity) ----------
	float turbidity = clamp(water_turbidity, 0.0, 1.0);
	// Two drifting noise bands form soft flocculent sediment clouds sampled on
	// the same snapped lattice as the tide paint, so murk stays pixel-legible.
	float silt_a = texture(wave_noise, q * vec2(0.052, 0.060) + vec2(0.022, -0.017) * t + vec2(0.37, 0.14)).r;
	float silt_b = texture(wave_noise, q * vec2(0.118, 0.102) + vec2(-0.030, 0.021) * t + vec2(0.61, 0.28)).g;
	float silt_cloud = clamp(silt_a * 0.68 + silt_b * 0.32, 0.0, 1.0);
	float silt_tone = smoothstep(0.28, 0.72, silt_cloud);
	vec3 silt_scatter = mix(murk_color.rgb, mix(murk_color.rgb, pale, 0.42), silt_tone);
	silt_scatter *= mix(0.86, 1.08, silt_b);
	if (turbidity > 0.0001) {
		// The visible surface turns from translucent lagoon glass to silt-laden
		// paint: contrast flattens and the bright foam/glint lace is dulled.
		float surface_silt = turbidity * (is_top ? 0.64 : 0.34);
		water_color = mix(water_color, silt_scatter, surface_silt);
		highlight *= 1.0 - turbidity * (is_top ? 0.50 : 0.30);
	}

	// ---------- Looking through water ----------
	float solid_hint = smoothstep(0.085, 0.245, under_lum);
	float clarity = clamp(water_transparency, 0.0, 1.0);
	// Clarity drives how much of the drowned stonework shows through. At 100%
	// this is exactly the tuned clear film; at 0% the lagoon becomes an opaque
	// painted surface while foam, planar reflections and cast shadows remain.
	float open_film = mix(1.0, 0.955 * open_water + 0.045, clarity);
	float stone_film = mix(1.0, veil_strength, clarity);
	float veil = mix(open_film, stone_film, solid_hint);
	// Over the drowned masonry the surface breaks into a thinner, clearer film:
	// foam and glints stay as pale crests instead of hiding the stones below.
	veil = max(veil, highlight * mix(0.86, 0.20, solid_hint));
	float shallow_luma = max(dot(shallow_color.rgb, vec3(0.2126, 0.7152, 0.0722)), 0.12);
	vec3 tint_axis = clamp(shallow_color.rgb / shallow_luma, vec3(0.0), vec3(1.25));
	// Clear lagoon filter: keep the stone's own light and shade while cooling it
	// gently toward the selected shallow hue.
	vec3 absorption_tint = mix(vec3(0.88, 0.95, 0.99), tint_axis, 0.07);
	// Turbidity adds in-scattering of suspended particles in front of whatever
	// lies below: dense clouds wash stone contrast toward a milky silt glow.
	float scatter_mix = clamp(turbidity * mix(0.82, 0.985, silt_cloud), 0.0, 0.985);
	vec3 under_scattered = mix(under * absorption_tint, silt_scatter, scatter_mix);
	vec3 colour = mix(under_scattered, water_color, clamp(veil, 0.0, 1.0));
	colour += under * vec3(0.045, 0.13, 0.145) * solid_hint * (1.0 - clamp(veil, 0.0, 1.0) * 0.45) * (1.0 - scatter_mix);

	if (is_top) {
		// Planar reflection with lattice-snapped wave wobble. Mirrored alpha
		// already tapers with reflected height (tide fade); the weight below
		// adds foam/clear-film masking and turbidity softening.
		float weight = 0.0;
		vec3 refl_rgb = vec3(0.0);
		if (ext_reflection_enabled && ext_reflection_strength > 0.0) {
			float w1 = sin(q.x * 1.55 + q.y * 1.95 + stepped_phase * 2.0)
				+ 0.45 * sin(q.y * 3.7 - stepped_phase * 3.0);
			float w2 = cos(q.x * 2.15 - q.y * 1.25 - stepped_phase * 2.4);
			vec2 wobble = vec2(floor(w1 * 1.4), floor(w2 * 1.4)) * (ext_reflection_ripple / pixel_cells);
			vec4 rclip = ext_reflection_matrix * vec4(world_position.x + wobble.x, water_level, world_position.z + wobble.y, 1.0);
			vec2 muv = rclip.xy / max(rclip.w, 0.0001) * 0.5 + 0.5;
			muv.y = 1.0 - muv.y;
			if (muv.x >= 0.0 && muv.x <= 1.0 && muv.y >= 0.0 && muv.y <= 1.0) {
				vec4 refl = texture(ext_reflection_texture, muv);
				// The mirrored SubViewport stores premultiplied colour. Alpha now
				// carries coverage * fade, so recover the straight tint first.
				vec3 refl_colour = clamp(refl.rgb / max(refl.a, 0.001), vec3(0.0), vec3(1.8));
				vec3 cam_world = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
				float ndv = clamp(dot(normalize(cam_world - world_position), normalize(world_normal)), 0.0, 1.0);
				float fresnel = mix(0.90, 1.0, 1.0 - ndv);
				float foam_suppress = 1.0 - highlight * 0.52;
				float scan = mix(1.0 - ext_reflection_scanline, 1.0, mod(floor(FRAGCOORD.y + floor(stepped_t * 6.0)), 2.0));
				float revealed = solid_hint * clarity;
				float clear_soften = mix(1.0, 0.46, revealed);
				float turbid_soften = 1.0 - ext_reflection_turbidity_loss * turbidity;
				weight = clamp(refl.a * ext_reflection_strength * fresnel * foam_suppress * scan * clear_soften * turbid_soften, 0.0, 0.90);
				// Sixteen finer steps let the tall-facade tail dissolve smoothly.
				weight = floor(weight * 16.0 + 0.5) / 16.0;
				refl_rgb = mix(refl_colour, refl_colour * ext_reflection_water_tint.rgb, ext_reflection_tint_amount);
			}
		}

		// True projected silhouette of every above-water ruin, tree, kelp and boat.
		float cast = 0.0;
		if (sun_shadow_enabled) {
			vec4 sclip = sun_shadow_matrix * vec4(world_position.x, water_level, world_position.z, 1.0);
			vec2 suv = sclip.xy / max(abs(sclip.w), 0.0001) * 0.5 + 0.5;
			suv.y = 1.0 - suv.y;
			if (suv.x >= 0.0 && suv.x <= 1.0 && suv.y >= 0.0 && suv.y <= 1.0) {
				cast = texture(sun_shadow_texture, suv).a;
			}
			cast = smoothstep(0.30, 0.70, cast) * clamp(cast_shadow_strength, 0.0, 1.0);
		}

		// A cast shadow reads strongest on open water; over the drowned stones it
		// cools into a gentler navy wash so the brick courses stay legible.
		cast *= mix(1.0, 0.58, solid_hint * clarity);
		vec3 lit_body = colour * sunlit_tint.rgb;
		vec3 shadow_body = colour * shadow_tint.rgb;
		vec3 lit_col = mix(lit_body, refl_rgb, weight);
		vec3 shadow_col = mix(shadow_body, refl_rgb, weight);
		ALBEDO = mix(lit_col, shadow_col, cast);
	} else {
		ALBEDO = colour * 0.94;
	}
}
