shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

// Ruins exterior: the abyssal temple's full sunlit sea, opened out into an
// endless navigable tide.  The vertex swell is the same analytic field used
// for buoyancy in ocean_water.gd; the painted wave faces come from a real,
// seeded random-noise RGB map, scrolled in three layers (broad basins, rolling
// swells, fine chop).  Colour is quantised on a world-anchored pixel lattice,
// so the sea stays still in the world while sailing across it.  A screen-
// texture veil keeps real drowned masonry legible below the surface.
//
// Like the abyssal temple, the surface also composites a real planar mirror
// (a second orthographic camera on layer 16) and a projected sun-shadow mask
// rasterized from the above-water facade, trees, kelp, jellies and sailboat.
// Shadowed tide shifts toward a deep cool cerulean while reflections remain
// legible inside the shadow, and warm sunlit water keeps its sea-glass palette.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D wave_noise : repeat_enable, filter_linear;

uniform vec4 shallow_color : source_color = vec4(0.224, 0.749, 0.788, 1.0);
uniform vec4 deep_color : source_color = vec4(0.106, 0.380, 0.635, 1.0);
// Crests climb from the brightest tidal cyan into this soft sea-glass aqua.
// Deliberately far below paper white: the lit water stays part of the palette.
uniform vec4 foam_color : source_color = vec4(0.682, 0.925, 0.906, 1.0);
uniform vec4 glint_color : source_color = vec4(0.557, 0.875, 0.894, 1.0);

uniform float ocean_time = 0.0;
uniform float swell_strength = 1.0;
uniform float pixel_cells = 9.0;
// Turned well down from the first pass: crests are accents, not a dusting of
// white.  At the defaults only the highest noise peaks can break into foam.
uniform float foam_amount : hint_range(0.0, 1.0) = 0.32;
uniform float sparkle_amount : hint_range(0.0, 1.0) = 0.055;
uniform float crest_glow : hint_range(0.0, 1.0) = 0.82;
uniform float veil_strength : hint_range(0.0, 1.0) = 0.27;
uniform float tide_shift = 0.08;
uniform float water_level = 1.72;

// Exterior planar reflection pass (scripts/exterior_reflection.gd).
uniform sampler2D ext_reflection_texture : source_color, filter_nearest, repeat_disable;
uniform mat4 ext_reflection_matrix = mat4(1.0);
uniform bool ext_reflection_enabled = false;
uniform float ext_reflection_strength : hint_range(0.0, 1.5) = 0.42;
uniform float ext_reflection_ripple = 0.26;
uniform vec4 ext_reflection_water_tint : source_color = vec4(0.62, 0.84, 0.96, 1.0);
uniform float ext_reflection_tint_amount : hint_range(0.0, 1.0) = 0.44;
uniform float ext_reflection_scanline : hint_range(0.0, 1.0) = 0.12;
uniform vec3 ext_reflection_sun_direction = vec3(-0.361, 0.731, 0.578);

// Real projected cast-shadow map (alpha coverage of sun-flattened ruins).
uniform sampler2D sun_shadow_texture : filter_linear, repeat_disable;
uniform mat4 sun_shadow_matrix;
uniform bool sun_shadow_enabled = false;
uniform float cast_shadow_strength : hint_range(0.0, 1.0) = 0.84;
uniform vec4 sunlit_tint : source_color = vec4(1.055, 1.035, 0.975, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.47, 0.63, 0.86, 1.0);

const int MAX_RIPPLES = 12;
uniform vec4 ripple_data[MAX_RIPPLES];
uniform vec4 ripple_params[MAX_RIPPLES];

varying vec2 v_world_xz;
varying vec2 v_slope;
varying float v_elevation;
varying float v_wash;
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

// Lockstep with ocean_water.gd::_base_displacement and ocean_surface.gdshader.
vec3 base_waves(vec2 p) {
	float t = ocean_time;
	vec2 warp = vec2(
		sin(p.y * 0.34 + 1.6 + t * 0.13) + 0.46 * sin(p.x * 0.19 + p.y * 0.27 + 0.4 - t * 0.09),
		cos(p.x * 0.31 - 0.7 - t * 0.10) + 0.43 * sin(p.y * 0.22 - p.x * 0.17 + 1.3 + t * 0.08)
	);
	vec2 q = p + warp * 0.92;
	vec3 result = vec3(0.0);
	vec2 direction = vec2(0.864, 0.503);
	float frequency = 0.8727;
	float envelope = 0.87 + 0.13 * sin(q.x * 0.27 - q.y * 0.19 + t * 0.23);
	float envelope_gradient = 0.13 * 0.27 * cos(q.x * 0.27 - q.y * 0.19 + t * 0.23);
	float phase = dot(q, direction) * frequency + t * 0.62;
	result.x += sin(phase) * 0.160 * envelope;
	result.yz += direction * (cos(phase) * frequency * 0.160 * envelope);
	result.yz += vec2(envelope_gradient, -envelope_gradient * 0.70) * sin(phase) * 0.160;
	direction = vec2(-0.359, 0.933);
	frequency = 1.3659;
	phase = dot(q, direction) * frequency + t * 0.88;
	result.x += sin(phase) * 0.076;
	result.yz += direction * (cos(phase) * frequency * 0.076);
	direction = vec2(0.200, -0.980);
	frequency = 2.2440;
	phase = dot(q, direction) * frequency + t * 1.16;
	result.x += sin(phase) * 0.033;
	result.yz += direction * (cos(phase) * frequency * 0.033);
	direction = vec2(-0.925, -0.380);
	frequency = 3.8079;
	phase = dot(q, direction) * frequency + t * 1.48;
	result.x += sin(phase) * 0.014;
	result.yz += direction * (cos(phase) * frequency * 0.014);
	return result * swell_strength;
}

vec4 interaction_waves(vec2 p) {
	vec3 result = vec3(0.0);
	float foam = 0.0;
	for (int i = 0; i < MAX_RIPPLES; i++) {
		vec4 data = ripple_data[i];
		float age = data.z;
		if (age < 0.0 || age > 4.2 || data.w <= 0.001) {
			continue;
		}
		vec4 params = ripple_params[i];
		vec2 delta = p - data.xy;
		float distance_to_source = length(delta);
		float travel = age * params.x;
		float offset = distance_to_source - travel;
		if (abs(offset) > params.y * 2.6) {
			continue;
		}
		float packet = exp(-offset * offset / max(0.001, params.y * params.y));
		float decay = exp(-age * 0.95) * data.w;
		float phase = offset * params.z;
		float amplitude = 0.055 * packet * decay;
		result.x += sin(phase) * amplitude;
		float derivative = (cos(phase) * params.z - sin(phase) * 2.0 * offset / max(0.001, params.y * params.y)) * amplitude;
		result.yz += delta / max(distance_to_source, 0.001) * derivative;
		foam += packet * decay * (0.30 + 0.20 * cos(phase));
	}
	return vec4(result, foam);
}

void vertex() {
	vec3 rest_world = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	vec2 point = rest_world.xz;
	vec4 interaction = interaction_waves(point);
	vec3 wave = base_waves(point) + interaction.xyz;
	v_world_xz = point;
	v_slope = wave.yz;
	v_elevation = wave.x;
	v_wash = interaction.w;
	VERTEX.y = wave.x;
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 under = texture(screen_texture, SCREEN_UV).rgb;
	float under_lum = dot(under, vec3(0.2126, 0.7152, 0.0722));
	float t = ocean_time;
	// Three decorrelated bands of the seeded random texture drift over one
	// another.  R supplies the large tidal basins, G the longer rolling swell
	// bands and B the smaller, faster chop.  The weak shared geometric swell
	// keeps the colour crests under the floating boat.  No sinusoidal colour
	// pattern remains: every island and contour comes from map samples.
	vec2 q = (floor(v_world_xz * pixel_cells) + vec2(0.5)) / pixel_cells;
	vec2 basin_uv = q * vec2(0.0205, 0.0225) + vec2(0.018, 0.007) * t;
	vec2 swell_uv = q * vec2(0.046, 0.050) + vec2(-0.054, 0.031) * t + vec2(0.27, 0.63);
	vec2 chop_uv = q * vec2(0.095, 0.105) + vec2(0.155, -0.085) * t + vec2(0.41, 0.18);
	float broad = texture(wave_noise, basin_uv).r;
	float rolling = texture(wave_noise, swell_uv).g;
	float fine = texture(wave_noise, chop_uv).b;
	// tide_shift biases the whole field toward deep or shallow pools.
	float field = broad * 0.58 + rolling * 0.50 + fine * 0.10 + v_elevation * 0.62 - 0.47 + tide_shift;

	int index = 0;
	if (field < -0.095) { index = 0; }
	else if (field < 0.030) { index = 1; }
	else if (field < 0.150) { index = 2; }
	else if (field < 0.270) { index = 3; }
	else if (field < 0.390) { index = 4; }
	else if (field < 0.500) { index = 5; }
	else { index = 6; }

	vec3 pale = mix(shallow_color.rgb, vec3(0.83, 1.0, 0.925), 0.74);
	vec3 water_color = sea_palette(index, pale);
	float highlight = 0.0;

	// The top two colour courses melt into one another across the tallest
	// swell faces.  This is a luminance ramp through mint/cyan, never a jump
	// to white: the troughs retain the stepped atlas palette around it.
	if (index >= 5) {
		float high_tide = smoothstep(0.430, 0.760, field);
		water_color = mix(sea_palette(5, pale), sea_palette(6, pale), high_tide);
		highlight = high_tide * 0.52;
	}

	// Breakers need a high wave field and fine chop crossing its upper band.
	// Both gates feather outward, and the crest colour itself is a soft blend
	// from tidal cyan to sea-glass light.  Even the strongest cap therefore
	// has an aqua shoulder and a low-chroma luminous heart, not flat white.
	float crest_cut = mix(0.58, 0.47, foam_amount);
	float lace_cut = mix(0.82, 0.56, foam_amount);
	if (foam_amount > 0.001) {
		float crest_rise = smoothstep(crest_cut, crest_cut + 0.17, field);
		float lace_rise = smoothstep(lace_cut - 0.10, lace_cut + 0.12, fine);
		float breaker = crest_rise * lace_rise;
		float breaker_light = smoothstep(0.0, 1.0, breaker) * crest_glow;
		water_color = mix(water_color, foam_color.rgb, breaker_light);
		highlight = max(highlight, breaker * 0.78);
	}

	// Boat wakes, oar strokes and collision ripples use the full measured wash
	// range instead of clipping at its bright shoulder.  The energy ramps from
	// quiet tidal cyan at the fringe into sea-glass aqua at the transom, while
	// the existing fine chop and rolling swell vary the lift across the lobe.
	// No part of the wash is allowed to collapse into one flat white patch.
	float wash = smoothstep(0.025, 0.820, v_wash);
	float wake_ramp = smoothstep(0.12, 1.0, wash);
	float wake_lace = smoothstep(0.20, 0.78, fine * 0.62 + rolling * 0.38);
	float wake_light = wake_ramp * mix(0.46, 0.92, wake_lace) * crest_glow;
	water_color = mix(water_color, foam_color.rgb, wake_light);
	highlight = max(highlight, wake_light * 0.62);

	// Pin-prick cross glints sparkle on a coarse world clock.  They are a
	// couple of lattice pixels across, clear of the larger torn foam caps.
	if (sparkle_amount > 0.0 && index >= 2 && index <= 5) {
		vec2 cell = (floor(v_world_xz * 5.5) + vec2(0.5)) / 5.5;
		float twinkle_step = mod(floor(t * 3.5 + 0.001), 20.0);
		float chance = hash12(cell * 3.17 + vec2(twinkle_step * 1.93, 4.2));
		vec2 d = q - cell;
		float horizontal = step(abs(d.x), 0.074) * step(abs(d.y), 0.034);
		float vertical = step(abs(d.x), 0.037) * step(abs(d.y), 0.078);
		float twinkle = step(1.0 - 0.052 * sparkle_amount, chance) * max(horizontal, vertical);
		water_color = mix(water_color, glint_color.rgb, twinkle);
		highlight = max(highlight, twinkle * (0.24 + 0.18 * sparkle_amount));
	}

	// The same veil as the temple tide: over open sea the painted body is
	// almost solid, while drowned geometry opens it to an absorption tint
	// normalised from the live shallow color.  Cyan water filters toward
	// sea-glass teal; coral water filters toward rose instead of staying blue.
	float solid_hint = smoothstep(0.085, 0.245, under_lum);
	float veil = mix(0.955, veil_strength, solid_hint);
	veil = max(veil, highlight * (0.86 - 0.10 * solid_hint));
	float shallow_luma = max(dot(shallow_color.rgb, vec3(0.2126, 0.7152, 0.0722)), 0.12);
	vec3 tint_axis = clamp(shallow_color.rgb / shallow_luma, vec3(0.0), vec3(1.25));
	vec3 absorption_tint = mix(vec3(0.55), tint_axis, 0.64);
	vec3 absorbed = under * absorption_tint;
	vec3 colour = mix(absorbed, water_color, clamp(veil, 0.0, 1.0));
	colour += under * shallow_color.rgb * 0.22 * solid_hint * (1.0 - clamp(veil, 0.0, 1.0) * 0.45);

	// Planar reflection with lattice-snapped wave wobble and stepped weights.
	float weight = 0.0;
	vec3 refl_rgb = vec3(0.0);
	if (ext_reflection_enabled && ext_reflection_strength > 0.0) {
		float stepped_phase = floor(t * 6.0) / 6.0;
		float w1 = sin(q.x * 1.30 + q.y * 1.65 + stepped_phase * 2.0)
			+ 0.45 * sin(q.y * 3.10 - stepped_phase * 3.0);
		float w2 = cos(q.x * 1.85 - q.y * 1.05 - stepped_phase * 2.4);
		vec2 wobble = vec2(floor(w1 * 1.4), floor(w2 * 1.4)) * (ext_reflection_ripple / pixel_cells);
		vec4 rclip = ext_reflection_matrix * vec4(world_position.x + wobble.x, water_level + 0.0, world_position.z + wobble.y, 1.0);
		vec2 muv = rclip.xy / max(rclip.w, 0.0001) * 0.5 + 0.5;
		muv.y = 1.0 - muv.y;
		if (muv.x >= 0.0 && muv.x <= 1.0 && muv.y >= 0.0 && muv.y <= 1.0) {
			vec4 refl = texture(ext_reflection_texture, muv);
			vec3 cam_world = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
			float ndv = clamp(dot(normalize(cam_world - world_position), normalize(world_normal)), 0.0, 1.0);
			float fresnel = mix(0.86, 1.0, 1.0 - ndv);
			// Luminous foam, wake lace and sparkles stay above the mirror image.
			float foam_suppress = 1.0 - highlight * 0.62;
			float scan = mix(1.0 - ext_reflection_scanline, 1.0, mod(floor(FRAGCOORD.y + floor(t * 5.0)), 2.0));
			weight = clamp(refl.a * ext_reflection_strength * fresnel * foam_suppress * scan, 0.0, 0.90);
			weight = floor(weight * 8.0 + 0.5) / 8.0;
			refl_rgb = mix(refl.rgb, refl.rgb * ext_reflection_water_tint.rgb, ext_reflection_tint_amount);
		}
	}

	// Sample the true projected silhouette mask by world position on the tide.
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

	vec3 lit_body = colour * sunlit_tint.rgb;
	vec3 shadow_body = colour * shadow_tint.rgb;
	vec3 lit_col = mix(lit_body, refl_rgb, weight);
	vec3 shadow_col = mix(shadow_body, refl_rgb, weight);
	ALBEDO = mix(lit_col, shadow_col, cast);
	ALPHA = 1.0;
}
