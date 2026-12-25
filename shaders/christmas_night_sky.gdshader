shader_type sky;

// Blue-hour backdrop for the Christmas village. The supplied diorama is
// rendered in the foreground; this shader only paints the vast winter sky:
// a twilight gradient, sparse twinkling stars and two soft aurora curtains.
// All motion is driven by sky_time so previews are deterministic.
//
// The hero framing uses a hand-tuned gnomonic painting. Its detail is
// intentionally concentrated around HERO_FORWARD, so the orbit camera
// cross-fades into a second, spherical aurora painting for side and rear
// views. Both hemispheres share the same palette, clock and star colours;
// the world-fixed sky never turns black as the village rotates.

uniform vec3 twilight_color : source_color = vec3(0.06, 0.10, 0.215);
uniform vec3 abyss_color : source_color = vec3(0.012, 0.025, 0.067);
uniform vec3 violet_haze : source_color = vec3(0.26, 0.15, 0.35);
uniform vec3 teal_aurora : source_color = vec3(0.18, 0.90, 0.68);
uniform vec3 violet_aurora : source_color = vec3(0.50, 0.36, 0.98);
uniform vec3 warm_stardust : source_color = vec3(0.95, 0.90, 0.79);
uniform vec3 cool_stardust : source_color = vec3(0.66, 0.84, 1.0);
uniform float sky_time = 0.0;
uniform float aurora_strength = 0.235;
uniform float star_strength = 0.72;

// Nominal hero-view basis. The sky stays world-fixed as the camera orbits.
const vec3 HERO_FORWARD = vec3(-0.6492, -0.3965, -0.6492);
const vec3 HERO_RIGHT = vec3(0.7071, 0.0, -0.7071);
const vec3 HERO_UP = vec3(-0.2803, 0.9184, -0.2803);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash12(cell);
	float b = hash12(cell + vec2(1.0, 0.0));
	float c = hash12(cell + vec2(0.0, 1.0));
	float d = hash12(cell + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float curtain_noise(vec2 p) {
	float sum = 0.0;
	float weight = 0.56;
	for (int i = 0; i < 4; i++) {
		sum += value_noise(p) * weight;
		p = p * 2.07 + vec2(7.13, 3.71);
		weight *= 0.48;
	}
	return sum;
}

float aurora_curtain(vec2 uv, float baseline, float width, float height, vec2 noise_uv) {
	float d = uv.y - baseline;
	float band = exp(-(d * d) / (2.0 * width * width));
	float rays = curtain_noise(noise_uv);
	float streak = value_noise(vec2(noise_uv.x * 3.6, 1.7));
	float curtain = smoothstep(-height * 0.22, height * 0.18, d) * exp(-max(d, 0.0) / height);
	float density = band * 0.34 + curtain * (0.36 + rays * 0.76) * (0.58 + streak * 0.42);
	return density;
}

void sky() {
	vec3 eye = normalize(EYEDIR);
	float depth = max(dot(eye, HERO_FORWARD), 0.12);
	vec2 uv = vec2(dot(eye, HERO_RIGHT), dot(eye, HERO_UP)) / depth;
	float altitude = smoothstep(-0.37, 0.36, uv.y);
	vec3 color = mix(abyss_color, twilight_color, altitude);

	// A low lilac afterglow on the right and a cool breath on the left keep
	// the flat clear colour from looking like empty void.
	float violet_cloud = exp(-((uv.x - 0.32) * (uv.x - 0.32)) / 0.10 - ((uv.y + 0.08) * (uv.y + 0.08)) / 0.075);
	float violet_wisps = 0.62 + 0.38 * value_noise(vec2(uv.x * 8.0 + 2.0, uv.y * 11.0));
	color += violet_haze * violet_cloud * violet_wisps * 0.28;
	color += vec3(0.035, 0.085, 0.150) * exp(-((uv.x + 0.43) * (uv.x + 0.43)) / 0.14 - ((uv.y + 0.04) * (uv.y + 0.04)) / 0.13);

	// Sparse pinprick stars, each with its own phase and a warm/cool tint.
	vec2 star_grid = uv * 25.0;
	vec2 star_cell = floor(star_grid);
	vec2 star_local = fract(star_grid) - 0.5;
	float seed = hash12(star_cell + 9.17);
	float present = step(0.795, seed);
	vec2 offset = (vec2(hash12(star_cell + 17.31), hash12(star_cell + 43.77)) - 0.5) * 0.66;
	float radius = 0.035 + 0.075 * hash12(star_cell + 31.9);
	float distance_to_star = length(star_local - offset);
	float point = smoothstep(radius, 0.0, distance_to_star);
	float twinkle = 0.72 + 0.28 * sin(sky_time * 1.35 + seed * 37.0);
	float star_size = 0.35 + 0.65 * fract(seed * 157.0);
	vec3 star_tint = mix(cool_stardust, warm_stardust, step(0.58, fract(seed * 71.0)));
	color += star_tint * point * present * star_size * twinkle * star_strength;

	// Main emerald/violet drapery meandering across the upper sky.
	float drift = sky_time * 0.085;
	float path_a = 0.018 + uv.x * 0.105 + 0.042 * sin(uv.x * 4.6 + 0.35 + drift * 0.55) + 0.016 * sin(uv.x * 10.5 - drift * 0.8);
	float path_b = -0.106 - uv.x * 0.068 + 0.030 * sin(uv.x * 5.4 + 2.1 - drift * 0.42) + 0.012 * sin(uv.x * 12.0 + drift);
	float envelope_a = smoothstep(-0.68, -0.26, uv.x) * (1.0 - smoothstep(0.29, 0.67, uv.x));
	float envelope_b = smoothstep(-0.68, -0.30, uv.x) * (1.0 - smoothstep(0.42, 0.68, uv.x));
	color += mix(teal_aurora, violet_aurora, 0.44) * aurora_curtain(uv, path_a, 0.023, 0.155, vec2(uv.x * 24.0 + drift * 2.1, uv.y * 3.5 + drift * 0.25)) * envelope_a * aurora_strength * 2.6;
	color += mix(teal_aurora, violet_aurora, 0.70) * aurora_curtain(uv, path_b, 0.014, 0.095, vec2(uv.x * 34.0 + 13.0 - drift * 1.5, uv.y * 4.2 + 4.0)) * envelope_b * aurora_strength * 1.45;
	float lower_glow = (uv.y - path_b) / 0.013;
	color += vec3(0.24, 0.38, 0.34) * exp(-lower_glow * lower_glow) * envelope_b * aurora_strength * 0.06;

	// --- Full-sphere surround -------------------------------------------------
	// Azimuth is measured from the hero view, so every term below is periodic
	// around the horizon. Elevation uses world-space eye.y and therefore stays
	// upright for every camera heading.
	float facing = dot(eye, HERO_FORWARD);
	float azimuth = atan(dot(eye, HERO_RIGHT), facing);
	float azimuth_cos = cos(azimuth);
	float azimuth_sin = sin(azimuth);
	float elevation = asin(clamp(eye.y, -1.0, 1.0));
	float surround_horizon = smoothstep(-0.46, -0.045, eye.y);
	vec3 surround = mix(abyss_color, twilight_color * 0.82, surround_horizon);

	// A violet horizon belt and a cooler low haze wrap all the way around the
	// diorama. Circular noise coordinates avoid a seam directly behind it.
	float belt = exp(-pow((eye.y + 0.150 + 0.025 * sin(azimuth * 2.0 + drift * 0.3)) / 0.120, 2.0));
	float surround_wisps = 0.30 + 0.70 * value_noise(vec2(azimuth_cos * 5.8 + drift * 0.22 + 2.0, azimuth_sin * 5.8 + eye.y * 7.0));
	surround += violet_haze * belt * surround_wisps * 0.165;
	float cool_breath = exp(-pow((eye.y + 0.205) / 0.145, 2.0));
	surround += vec3(0.035, 0.085, 0.150) * cool_breath * (0.22 + 0.24 * sin(azimuth + 0.8 - drift * 0.18));

	// Two wind-blown curtains circling the entire horizon. Their baselines
	// meander with azimuth and their rays are sampled on a circle, so the
	// drapery flows continuously through the rear view.
	float path_surround_a = -0.236 + 0.042 * sin(azimuth * 2.0 + 0.40 + drift * 0.55) + 0.018 * sin(azimuth * 5.0 + 1.1 - drift * 0.8);
	float path_surround_b = -0.322 + 0.036 * sin(azimuth * 3.0 + 2.1 - drift * 0.42) + 0.015 * sin(azimuth * 7.0 + 0.6 + drift);
	float surround_envelope_a = 0.30 + 0.70 * (0.5 + 0.5 * sin(azimuth * 2.0 + 0.70 + drift * 0.22));
	float surround_envelope_b = 0.24 + 0.76 * (0.5 + 0.5 * sin(azimuth * 2.0 - 1.75 - drift * 0.30));
	vec2 surround_noise_a = vec2(azimuth_cos * 8.6 + drift * 0.24 + 3.1, azimuth_sin * 8.6 + eye.y * 1.4 + 5.0);
	vec2 surround_noise_b = vec2(azimuth_cos * 11.8 + 13.0 - drift * 0.18, azimuth_sin * 11.8 + eye.y * 1.8 + 4.0);
	surround += mix(teal_aurora, violet_aurora, 0.22) * aurora_curtain(vec2(0.0, eye.y), path_surround_a, 0.018, 0.165, surround_noise_a) * surround_envelope_a * aurora_strength * 4.35;
	surround += mix(teal_aurora, violet_aurora, 0.62) * aurora_curtain(vec2(0.0, eye.y), path_surround_b, 0.013, 0.105, surround_noise_b) * surround_envelope_b * aurora_strength * 2.45;
	float surround_glow = (eye.y - path_surround_b) / 0.014;
	surround += vec3(0.24, 0.38, 0.34) * exp(-surround_glow * surround_glow) * surround_envelope_b * aurora_strength * 0.06;

	// Equal-angle star grid for the surrounding dome. Columns wrap at the
	// back seam; the warm/cool mix matches the hero painting's pinpricks.
	vec2 dome_grid = vec2((azimuth + PI) / (2.0 * PI) * 56.0, (elevation + PI * 0.5) / PI * 28.0);
	vec2 dome_cell = floor(dome_grid);
	dome_cell.x = mod(dome_cell.x, 56.0);
	vec2 dome_local = fract(dome_grid) - 0.5;
	float dome_seed = hash12(dome_cell + 29.3);
	float dome_present = step(0.83, dome_seed);
	vec2 dome_offset = (vec2(hash12(dome_cell + 51.1), hash12(dome_cell + 87.4)) - 0.5) * 0.64;
	float dome_radius = 0.020 + 0.050 * hash12(dome_cell + 63.7);
	float dome_point = smoothstep(dome_radius, 0.0, length(dome_local - dome_offset));
	float dome_twinkle = 0.72 + 0.28 * sin(sky_time * 1.35 + dome_seed * 37.0);
	float dome_size = 0.35 + 0.65 * fract(dome_seed * 157.0);
	vec3 dome_tint = mix(cool_stardust, warm_stardust, step(0.58, fract(dome_seed * 71.0)));
	surround += dome_tint * dome_point * dome_present * dome_size * dome_twinkle * star_strength;

	float hero_weight = smoothstep(0.06, 0.30, facing);
	COLOR = mix(surround, color, hero_weight);
}
