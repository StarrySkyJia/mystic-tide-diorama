shader_type sky;

// A tiny procedural winter night: indigo dome, a pale moon and slow stars.
uniform vec3 zenith_color : source_color = vec3(0.012, 0.022, 0.070);
uniform vec3 horizon_color : source_color = vec3(0.075, 0.135, 0.270);
uniform vec3 moon_color : source_color = vec3(1.000, 0.900, 0.710);
uniform vec3 moon_direction = vec3(-0.36, 0.44, -0.82);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = clamp(dir.y, 0.0, 1.0);
	vec3 col = mix(horizon_color, zenith_color, pow(h, 0.58));
	// A whisper of violet near the horizon keeps the snow night from feeling flat.
	float band = exp(-abs(dir.y - 0.10) * 17.0);
	col += vec3(0.050, 0.035, 0.095) * band * (0.55 + 0.45 * sin(atan(dir.x, dir.z) * 2.0 + 0.7));

	vec3 md = normalize(moon_direction);
	float m = max(dot(dir, md), 0.0);
	col += moon_color * (pow(m, 3600.0) * 1.8 + pow(m, 150.0) * 0.19 + pow(m, 14.0) * 0.055);

	// Sparse, gently twinkling square stars on a curved sky lattice.
	vec2 suv = vec2(atan(dir.x, dir.z) * 49.0, asin(clamp(dir.y, -1.0, 1.0)) * 55.0);
	vec2 cell = floor(suv);
	vec2 fr = fract(suv) - 0.5;
	float rnd = hash21(cell);
	float lit = step(0.918, rnd) * smoothstep(0.01, 0.14, dir.y);
	float twinkle = 0.72 + 0.28 * sin(TIME * (1.1 + rnd * 2.3) + rnd * 52.0);
	vec2 jitter = (vec2(hash21(cell + 3.1), hash21(cell + 7.7)) - 0.5) * 0.46;
	float rad = 0.060 + 0.065 * hash21(cell + 11.3);
	float star = smoothstep(rad, rad * 0.25, length(fr - jitter));
	vec3 star_col = mix(vec3(0.72, 0.84, 1.0), vec3(1.0, 0.87, 0.70), hash21(cell + 23.0));
	col += star_col * star * lit * twinkle * (0.42 + 0.58 * hash21(cell + 17.0));
	COLOR = col;
}
