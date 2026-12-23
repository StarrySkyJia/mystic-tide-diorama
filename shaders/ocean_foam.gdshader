shader_type spatial;
// Two continuous stern ribbons and the short aerated transom wash emitted by
// ocean_foam_trail.gd. Ribbons have a crisp white core over a translucent
// cyan shoulder. The stern wash is torn world-space froth: dense at the tail,
// opening into bubbles and flecks instead of staying an opaque white stripe.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

varying vec4 foam_state; // x=age, y=seed, z=kind, w=opacity
varying vec3 foam_world;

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
	float value = foam_noise(p) * 0.56;
	value += foam_noise(p * 2.07 + vec2(11.3, 4.7)) * 0.28;
	value += foam_noise(p * 4.11 + vec2(2.1, 17.9)) * 0.16;
	return value;
}

vec4 stern_froth(float age, float opacity, vec2 p, vec2 wp) {
	// Every overlapping piece samples the same world-space froth. A newborn
	// patch is a damp, partly solid mat; older patches use a higher density
	// threshold so that the same pattern opens into separate torn flecks.
	float broad = foam_fbm(wp * vec2(6.3, 7.1) + vec2(4.7, 1.3));
	float torn = foam_fbm(wp * vec2(16.5, 14.8) + vec2(11.9, 8.6));
	float bubbles = foam_noise(wp * vec2(38.0, 32.0) + vec2(2.4, 13.1));
	float threshold = mix(0.355, 0.620, age);
	float density = broad * 0.61 + torn * 0.39 + (bubbles - 0.5) * 0.10;
	float curds = smoothstep(threshold - 0.025, threshold + 0.155, density);
	float aeration = smoothstep(threshold - 0.17, threshold + 0.055, density);
	// Feather the patch into the swell. Noise perturbs its contour, so there
	// are no rectangular MultiMesh edges or isolated circular particle dots.
	float ragged = abs(p.y) + (broad - 0.49) * 0.45 + (torn - 0.49) * 0.13;
	float sides = 1.0 - smoothstep(0.68, 0.99, ragged);
	float ends = smoothstep(-1.0, -0.70, p.x) * (1.0 - smoothstep(0.62, 1.0, p.x));
	float envelope = sides * ends;
	float white_mix = smoothstep(0.10, 0.74, curds);
	vec3 aerated_aqua = mix(vec3(0.18, 0.68, 0.77), vec3(0.57, 0.93, 0.92), aeration);
	vec3 colour = mix(aerated_aqua, vec3(0.95, 1.0, 0.98), white_mix);
	float milky = aeration * (0.16 + 0.10 * (1.0 - age));
	float froth = curds * (0.69 + 0.17 * (1.0 - age));
	float alpha = envelope * opacity * clamp(milky + froth, 0.0, 0.94);
	return vec4(colour, alpha);
}

void vertex() {
	foam_state = INSTANCE_CUSTOM;
	foam_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float age = clamp(foam_state.x, 0.0, 1.0);
	float opacity = foam_state.w;
	if (opacity < 0.004) {
		discard;
	}
	vec2 p = UV * 2.0 - 1.0;
	vec2 wp = foam_world.xz;
	if (foam_state.z > 0.5) {
		vec4 wash = stern_froth(age, opacity, p, wp);
		ALBEDO = wash.rgb;
		ALPHA = wash.a;
	} else {
	float across = abs(p.y);
	float seed_phase = foam_state.y * 37.0;
	// Large eddies gently scallop the ribbon edge. Sampling in world space
	// avoids per-quad seams even while overlapping pieces expand and drift.
	float scallop = foam_fbm(wp * vec2(3.1, 3.8) + vec2(seed_phase, 2.7)) - 0.47;
	float grains = foam_noise(wp * vec2(23.0, 19.0) + vec2(seed_phase));
	float fine_flow = foam_fbm(wp * vec2(9.0, 8.0) - vec2(seed_phase, 3.1));
	float ragged = across + scallop * 0.15;
	// The white crest is narrow and nearly continuous near the hull. Its cyan
	// shoulder is wider, semi-transparent, and lets the swell colour through.
	float core_width = 0.28 + 0.065 * age;
	float core = 1.0 - smoothstep(core_width * 0.92, core_width + 0.16, ragged);
	float width_envelope = 0.94 + 0.03 * age;
	float shoulder = 1.0 - smoothstep(width_envelope * 0.55, width_envelope, ragged);
	float inner_shoulder = 1.0 - smoothstep(0.36, 0.90, ragged);
	// At birth the core is almost solid; downstream it pinches into foam lace.
	float erosion_gate = smoothstep(0.22, 0.95, age);
	float porous = smoothstep(0.33 + 0.27 * age, 0.57 + 0.22 * age, fine_flow + (grains - 0.5) * 0.22);
	float solid_core = clamp(mix(0.90 + 0.10 * grains, porous, erosion_gate), 0.0, 1.0);
	float shoulder_air = smoothstep(0.30 + 0.08 * age, 0.66, fine_flow * 1.05 + scallop * 0.3);
	vec3 aqua = mix(vec3(0.16, 0.64, 0.75), vec3(0.54, 0.91, 0.93), inner_shoulder);
	vec3 foam_white = vec3(0.95, 1.0, 0.975);
	vec3 tint = mix(aqua, foam_white, clamp(core * solid_core * 0.95 + grains * 0.07 * shoulder, 0.0, 1.0));
	float shoulder_alpha = shoulder * (0.24 + 0.28 * shoulder_air + 0.10 * inner_shoulder);
	float core_alpha = core * solid_core * (0.82 + 0.16 * grains);
	float alpha = clamp((shoulder_alpha + core_alpha) * opacity, 0.0, 1.0);
	ALBEDO = tint;
	ALPHA = alpha;
	}
}
