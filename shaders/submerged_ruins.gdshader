shader_type spatial;
// Opaque drowned masonry.  The foundation is real depth-writing geometry below
// the ocean pass; the full-sea shader then filters it through the same water
// column as the floating church.  Face normals come from the actual mesh, and
// the joints bevel that normal analytically: sunlit lips, recessed dark mortar
// and moss in the seams.  No screen-space outline or flat colour cubes remain.
render_mode unshaded, cull_back, depth_draw_opaque;

uniform vec4 stone_color : source_color = vec4(0.12, 0.22, 0.29, 1.0);
uniform vec4 lit_color : source_color = vec4(0.57, 0.65, 0.61, 1.0);
uniform float water_level = 1.72;
uniform float ocean_time = 0.0;
uniform float masonry_strength : hint_range(0.0, 1.0) = 0.86;
uniform float caustic_strength : hint_range(0.0, 1.0) = 0.30;
uniform float glow_strength : hint_range(0.0, 1.0) = 0.045;
uniform float stone_scale = 1.0;
uniform vec4 caustic_color : source_color = vec4(0.96, 0.82, 0.52, 1.0);
uniform vec4 moss_color : source_color = vec4(0.24, 0.37, 0.24, 1.0);
uniform vec4 mortar_color : source_color = vec4(0.09, 0.14, 0.19, 1.0);

varying vec3 world_pos;
varying vec3 world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(cell), hash21(cell + vec2(1.0, 0.0)), f.x),
		mix(hash21(cell + vec2(0.0, 1.0)), hash21(cell + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 normal = normalize(world_normal);
	// The masonry is box-built, so the dominant world normal identifies the
	// face.  UVs are generated from those world axes: texel size stays constant
	// across every course and every rotated fallen block, and there is no UV
	// seam for a normal map to disagree with.
	float upness = abs(normal.y);
	float side_coord = abs(normal.z) > abs(normal.x) ? world_pos.x : world_pos.z;
	float side_sign = abs(normal.z) > abs(normal.x) ? sign(normal.z) : sign(normal.x);

	vec2 grid_coord;
	float course_height = 0.43 * stone_scale;
	float block_width = 0.92 * stone_scale;
	if (upness > 0.55) {
		// Broad worn flagstones over the top course, in running bond.
		grid_coord = vec2(world_pos.x, world_pos.z) / vec2(1.08, 0.76);
	} else {
		grid_coord = vec2(side_coord / block_width, world_pos.y / course_height);
	}
	float row = floor(grid_coord.y);
	float stagger = upness > 0.55 ? mod(row, 2.0) * 0.5 : mod(row, 2.0) * 0.5 + (hash21(vec2(row, 7.13)) - 0.5) * 0.16;
	vec2 cell = vec2(floor(grid_coord.x + stagger), row);
	vec2 f = vec2(fract(grid_coord.x + stagger), fract(grid_coord.y));

	// Edge distance in world-scaled fractions.  These widths keep a hairline
	// joint and a distinct chamfer even at the native 640x360 presentation.
	float edge_x = min(f.x, 1.0 - f.x);
	float edge_y = min(f.y, 1.0 - f.y);
	float soft_x = upness > 0.55 ? 0.055 : 0.075;
	float soft_y = upness > 0.55 ? 0.080 : 0.115;
	float away_x = smoothstep(0.015, soft_x, edge_x);
	float away_y = smoothstep(0.020, soft_y, edge_y);
	float joint = (1.0 - min(away_x, away_y)) * masonry_strength;

	// Chipped corners take the chamfer farther into the block.
	float chip = step(0.91, hash21(cell + vec2(23.7, 5.2)));
	float corner = (1.0 - smoothstep(0.0, 0.20 + chip * 0.13, min(edge_x, edge_y))) * chip;
	joint = clamp(joint + corner * 0.72, 0.0, 1.0);

	// Per-block mineral tone: three deliberately spaced grades, so variation
	// reads as cut stone instead of television static.
	float mineral = hash21(cell * vec2(1.27, 2.01) + vec2(11.3, 4.7));
	float grade = floor(mineral * 3.999) / 3.0;
	float base_mix = 0.15 + grade * 0.22;
	vec3 albedo = mix(stone_color.rgb, lit_color.rgb, base_mix);

	// One soft directional key, quantised into pigment bands.  The bright edge
	// of each block follows the real out-facing wall normal; east faces catch
	// the light, south and rear faces settle into cooler tones.
	vec3 sunward = normalize(vec3(0.68, 0.58, 0.44));
	float ndl = max(dot(normal, sunward), 0.0);
	float light = 0.46 + ndl * 0.68;
	light = mix(0.90, 1.0, side_sign * 0.5 + 0.5) * light;
	light = floor(light * 8.0 + 0.35) / 8.0;
	albedo *= 0.62 + light * 0.76;

	// A bright top-left chamfer and a narrow underside shadow make each course
	// legible without outlines.  They are painted from the joint normal rather
	// than mistaken for texture noise.
	float inside_x = away_x * (1.0 - joint) * masonry_strength;
	float inside_y = away_y * (1.0 - joint) * masonry_strength;
	float top_lip = smoothstep(upness > 0.55 ? 0.83 : 0.79, 1.0, f.y) * inside_x;
	float bottom_shadow = (1.0 - smoothstep(0.0, 0.18, f.y)) * inside_x;
	float west_lip = (1.0 - smoothstep(0.0, upness > 0.55 ? 0.13 : 0.16, f.x)) * inside_y;
	albedo += lit_color.rgb * top_lip * (0.13 + 0.07 * ndl);
	albedo += lit_color.rgb * west_lip * (0.055 + 0.04 * ndl);
	albedo *= 1.0 - bottom_shadow * 0.24;

	// Recessed mortar is dark wet blue rather than black.  Granular stone grain
	// only modulates the face gently and is quantised to keep the pixel finish.
	float grit = value_noise(world_pos.xz * 7.0 + world_pos.y * 3.3);
	grit = floor(grit * 4.0) / 3.0 - 0.5;
	albedo *= 1.0 + grit * 0.105;
	vec3 mortar = mortar_color.rgb * (0.78 + 0.38 * ndl);
	albedo = mix(albedo, mortar, clamp(joint, 0.0, 1.0));

	// Tide-darkening rises from the abyss, while the top course catches a pale
	// mineral wash.  This is depth inside the stone itself, before seawater.
	float submerged = clamp((water_level - world_pos.y) / 4.2, 0.0, 1.0);
	albedo = mix(albedo, albedo * vec3(0.56, 0.68, 0.78), submerged * 0.68);
	float high_water = 1.0 - smoothstep(0.55, 1.55, water_level - world_pos.y);
	albedo += lit_color.rgb * high_water * 0.045;

	// Damp moss settles on upward flags and creeps from the joints down the
	// walls.  It follows a slow world-space field so every block participates.
	float moss_field = value_noise(world_pos.xz * 2.25 + vec2(world_pos.y * 3.1, -world_pos.y * 1.7) + vec2(4.2, 1.8));
	float moss_patch = smoothstep(0.52, 0.76, moss_field);
	float up_mask = smoothstep(0.35, 0.85, normal.y);
	float seam_mask = clamp(joint * 1.35, 0.0, 1.0);
	float moss = moss_patch * mix(0.22 + seam_mask * 0.54, 0.72, up_mask) * masonry_strength;
	moss = floor(moss * 5.0 + 0.25) / 5.0;
	albedo = mix(albedo, moss_color.rgb * (0.62 + light * 0.54), clamp(moss, 0.0, 0.82));

	// Thin dappled caustics skitter over exposed stone.  Two decorrelated noise
	// sheets interfere to make moving light ribbons; the joints stay shadowed.
	vec2 sample_point = world_pos.xz * 0.78 + world_pos.y * vec2(0.43, -0.31);
	vec2 drift = vec2(ocean_time * 0.070, -ocean_time * 0.052);
	float a = value_noise(sample_point + drift);
	float b = value_noise(sample_point * 1.57 - drift * 1.35 + vec2(4.7, 9.2));
	float ribbons = pow(clamp(1.0 - abs(a - b) * 3.6, 0.0, 1.0), 3.2);
	float exposure = mix(0.58, 1.0, high_water);
	albedo += caustic_color.rgb * ribbons * exposure * caustic_strength * (1.0 - joint * 0.82) * (1.0 - moss * 0.55);

	// Deep-set glazing / worn gilding keeps a quiet inner glow.
	float breath = 0.86 + 0.14 * sin(ocean_time * 1.15 + world_pos.z * 1.7 + world_pos.y * 2.3);
	albedo += lit_color.rgb * glow_strength * breath * (0.55 + grade * 0.45);
	ALBEDO = albedo;
}
