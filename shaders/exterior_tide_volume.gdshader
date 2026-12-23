shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, blend_mix, shadows_disabled;

// The exterior's raised tide lens.  Its top repeats the full-sea random-noise
// palette, while its cut face carries that same palette down through graded,
// translucent water courses.  Normal alpha blending is deliberate: drowned
// masonry is drawn after the base sea and is tinted by these water faces.
uniform sampler2D wave_noise : repeat_enable, filter_linear;

uniform vec4 shallow_color : source_color = vec4(0.224, 0.749, 0.788, 1.0);
uniform vec4 deep_color : source_color = vec4(0.106, 0.380, 0.635, 1.0);
uniform vec4 foam_color : source_color = vec4(0.86, 0.965, 0.945, 1.0);
uniform vec4 glint_color : source_color = vec4(0.64, 0.87, 0.88, 1.0);

uniform float ocean_time = 0.0;
uniform float pixel_cells = 9.0;
uniform float foam_amount : hint_range(0.0, 1.0) = 0.32;
uniform float sparkle_amount : hint_range(0.0, 1.0) = 0.055;
uniform float tide_shift = 0.08;

uniform float surface_level = 1.72;
uniform float floor_level = -1.68;
uniform vec2 center_xz = vec2(-0.40, 0.0);
uniform vec2 tide_radii = vec2(10.0, 8.2);
uniform float top_opacity : hint_range(0.0, 1.0) = 0.52;

varying vec3 v_world;
varying vec3 v_local;
varying float v_cap;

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

// Lockstep with exterior_full_sea.gdshader::base_waves.  Only the height is
// needed here to tie the cap's wave colours to the shared physical swell.
float base_height(vec2 p) {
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
	float phase = dot(q, direction) * frequency + t * 0.62;
	result.x += sin(phase) * 0.160 * envelope;
	direction = vec2(-0.359, 0.933);
	frequency = 1.3659;
	phase = dot(q, direction) * frequency + t * 0.88;
	result.x += sin(phase) * 0.076;
	direction = vec2(0.200, -0.980);
	frequency = 2.2440;
	phase = dot(q, direction) * frequency + t * 1.16;
	result.x += sin(phase) * 0.033;
	direction = vec2(-0.925, -0.380);
	frequency = 3.8079;
	phase = dot(q, direction) * frequency + t * 1.48;
	result.x += sin(phase) * 0.014;
	return result.x;
}

void vertex() {
	v_local = VERTEX;
	v_cap = step(0.5, NORMAL.y);
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec4 tide_top() {
	vec2 q = (floor(v_world.xz * pixel_cells) + vec2(0.5)) / pixel_cells;
	float t = ocean_time;
	vec2 basin_uv = q * vec2(0.0205, 0.0225) + vec2(0.018, 0.007) * t;
	vec2 swell_uv = q * vec2(0.046, 0.050) + vec2(-0.054, 0.031) * t + vec2(0.27, 0.63);
	vec2 chop_uv = q * vec2(0.095, 0.105) + vec2(0.155, -0.085) * t + vec2(0.41, 0.18);
	float broad = texture(wave_noise, basin_uv).r;
	float rolling = texture(wave_noise, swell_uv).g;
	float fine = texture(wave_noise, chop_uv).b;
	float field = broad * 0.58 + rolling * 0.50 + fine * 0.10
		+ base_height(q) * 0.62 - 0.47 + tide_shift;

	int index = 0;
	if (field < -0.095) { index = 0; }
	else if (field < 0.030) { index = 1; }
	else if (field < 0.150) { index = 2; }
	else if (field < 0.270) { index = 3; }
	else if (field < 0.390) { index = 4; }
	else if (field < 0.500) { index = 5; }
	else { index = 6; }

	float crest_cut = mix(0.58, 0.47, foam_amount);
	float lace_cut = mix(0.82, 0.56, foam_amount);
	float breaker = step(crest_cut, field) * step(lace_cut, fine) * step(0.001, foam_amount);
	if (breaker > 0.5) { index = 7; }

	// A lapping luminous edge marks the surface of the deep tide block.
	float angle = atan(v_local.z, v_local.x);
	float rim = length(v_local.xz)
		+ 0.007 * sin(angle * 17.0 + t * 1.2)
		+ 0.004 * sin(angle * 31.0 - t * 1.8);
	if (rim > 0.991) { index = 7; }
	else if (rim > 0.982) { index = max(index, 6); }
	else if (rim > 0.969) { index = max(index, 5); }

	vec3 pale = mix(shallow_color.rgb, vec3(0.83, 1.0, 0.925), 0.74);
	vec3 colour = sea_palette(index, pale);
	float highlight = 0.0;
	if (index >= 6) { highlight = 0.62; }
	if (index == 7) { highlight = 0.86; }

	if (sparkle_amount > 0.0 && index >= 2 && index <= 5) {
		vec2 cell = (floor(q * 5.5) + vec2(0.5)) / 5.5;
		float twinkle_step = mod(floor(t * 3.5 + 0.001), 20.0);
		float chance = hash12(cell * 3.17 + vec2(twinkle_step * 1.93, 4.2));
		vec2 d = q - cell;
		float horizontal = step(abs(d.x), 0.074) * step(abs(d.y), 0.034);
		float vertical = step(abs(d.x), 0.037) * step(abs(d.y), 0.078);
		float twinkle = step(1.0 - 0.052 * sparkle_amount, chance) * max(horizontal, vertical);
		colour = mix(colour, glint_color.rgb, twinkle);
		highlight = max(highlight, twinkle * (0.30 + 0.25 * sparkle_amount));
	}
	float opacity = mix(top_opacity, 0.88, highlight);
	if (index <= 1) { opacity = min(0.72, top_opacity + 0.08); }
	return vec4(colour, opacity);
}

vec4 tide_face() {
	float height = max(surface_level - floor_level, 0.001);
	float depth = clamp((surface_level - v_world.y) / height, 0.0, 1.0);
	// Snap the strata to horizontal pixel courses, then let real noise in the
	// random tide map lap slowly across their edges.
	float course = floor((surface_level - v_world.y) * 11.0 + 0.0001) / 11.0 / height;
	float t = ocean_time;
	vec3 normal = normalize(vec3(
		v_local.x / max(tide_radii.x, 0.001), 0.0,
		v_local.z / max(tide_radii.y, 0.001)));
	float light = clamp(dot(normal, normalize(vec3(0.68, 0.0, 0.73))), 0.0, 1.0);
	vec2 flow = vec2(
		v_world.x * 0.043 + v_world.z * 0.017 + t * 0.018,
		course * 1.35 - t * 0.028 + v_world.x * 0.008);
	float lap = texture(wave_noise, flow).r - 0.5;
	float layer = course + lap * 0.055 * sin(clamp(course, 0.0, 1.0) * 3.1415);

	int index = 0;
	if (layer < 0.036) { index = 7; }
	else if (layer < 0.078) { index = 6; }
	else if (layer < 0.134) { index = 5; }
	else if (layer < 0.204) { index = 4; }
	else if (layer < 0.298) { index = 3; }
	else if (layer < 0.420) { index = 2; }
	else if (layer < 0.590) { index = 1; }
	else { index = 0; }

	// Soft caustic pillars drift through the cut water.  They are broad,
	// low-contrast bands from the noise map, not scattered white speckles.
	float pillars = texture(wave_noise, vec2(flow.x * 0.74 + 0.37, depth * 1.85 - t * 0.022)).g;
	if (pillars > 0.62 && index >= 1 && index <= 4 && depth > 0.08 && depth < 0.72) {
		index += 1;
	}
	vec3 pale = mix(shallow_color.rgb, vec3(0.83, 1.0, 0.925), 0.74);
	vec3 colour = sea_palette(index, pale);
	// A quiet left-to-right volume gradient keeps the ellipse legible.
	colour *= mix(0.72, 1.07, floor(light * 4.0 + 0.5) / 4.0);
	float opacity;
	if (index == 7) { opacity = 0.90; }
	else if (index == 6) { opacity = 0.78; }
	else if (index == 5) { opacity = 0.68; }
	else if (index >= 2) { opacity = 0.61; }
	else { opacity = mix(0.64, 0.73, depth); }
	return vec4(colour, opacity);
}

void fragment() {
	vec4 result = v_cap > 0.5 ? tide_top() : tide_face();
	ALBEDO = result.rgb;
	ALPHA = result.a;
}
