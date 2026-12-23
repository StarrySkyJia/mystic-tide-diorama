shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// Wake geometry is emitted by ocean_foam_trail.gd. These are not sprites or a
// baked texture: every dash is a world-space quad on the moving swell, and
// distance emitted foam stretches, frays and breaks up as it ages.
varying vec4 foam_state; // x=age, y=random seed, z=kind, w=opacity

float foam_hash(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.52);
	return fract(p.x * p.y);
}

float foam_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(foam_hash(cell), foam_hash(cell + vec2(1.0, 0.0)), f.x),
		mix(foam_hash(cell + vec2(0.0, 1.0)), foam_hash(cell + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float foam_fbm(vec2 p) {
	float value = foam_noise(p) * 0.54;
	value += foam_noise(p * 2.07 + vec2(11.3, 4.7)) * 0.28;
	value += foam_noise(p * 4.11 + vec2(2.1, 17.9)) * 0.18;
	return value;
}

void vertex() {
	foam_state = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = length(p);
	float age = clamp(foam_state.x, 0.0, 1.0);
	float opacity = foam_state.w;
	if (radius > 1.0 || opacity < 0.004) {
		discard;
	}
	float seed = foam_state.y * 43.0;
	vec2 grain_offset = vec2(cos(seed * 1.7), sin(seed * 2.3));
	float body = 1.0 - smoothstep(0.25, 1.0, radius);
	float mask = 0.0;
	vec3 tint = vec3(0.89, 0.985, 0.965);
	if (foam_state.z < 0.34) {
		// Dense aerated lip of a diverging wake arm. Long feathery filaments
		// erode from the edges toward the crest, leaving broken white lace.
		vec2 flow = vec2(p.x * 2.7 + p.y * 0.42, p.y * 6.1 + p.x * 0.31);
		float fibers = foam_fbm(flow + grain_offset);
		float granules = foam_noise(vec2(p.x * 7.8, p.y * 12.3) + seed * vec2(0.31, 0.47));
		float field = fibers * 0.81 + granules * 0.19 + body * 0.26 - age * 0.38;
		mask = smoothstep(0.385, 0.575, field);
		tint = vec3(0.90, 0.995, 0.975);
	} else if (foam_state.z < 0.74) {
		// Pale, translucent prop-wash under the brighter crest. Larger soft
		// cells grow behind the stern and dissolve before the outer ribbons.
		vec2 curls = vec2(p.x * 3.3 + p.y * 1.1, p.y * 5.4 - p.x * 0.33);
		float aerated = foam_fbm(curls + grain_offset);
		float pores = foam_noise(vec2(p.x * 11.0 + p.y * 2.0, p.y * 8.7) + seed * 0.39);
		float field = aerated * 0.78 + pores * 0.22 + body * 0.21 - age * 0.27;
		mask = smoothstep(0.42, 0.61, field);
		float bubbles = smoothstep(0.57, 0.77, aerated + pores * 0.24);
		tint = mix(vec3(0.30, 0.67, 0.73), vec3(0.61, 0.89, 0.89), bubbles);
	} else {
		// Broken lace directly against the waterline. Tangent-aligned
		// streaks keep the bow ribbon continuous while grain cuts tiny gaps.
		float threads = foam_fbm(vec2(p.x * 3.4 + grain_offset.x, p.y * 5.3 + grain_offset.y));
		float beads = foam_noise(vec2(p.x * 8.0, p.y * 13.5) + seed * vec2(0.7, 0.29));
		float field = threads * 0.76 + beads * 0.24 + body * 0.19 - age * 0.24;
		mask = smoothstep(0.37, 0.58, field);
		tint = vec3(0.925, 1.0, 0.975);
	}
	ALBEDO = tint;
	ALPHA = clamp(mask * opacity, 0.0, 1.0);
}
