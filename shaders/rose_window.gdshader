shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Stained-glass rose window: a warm candle-lit disc that fills the carved
// gothic medallion of the dawn chapel. 12 outer petals, 8 inner petals, a
// honey-coloured heart and alternating amber beads on the outer rim.
uniform float energy = 1.0;
uniform vec3 rose_color : source_color = vec3(1.0, 0.42, 0.56);
uniform vec3 coral_color : source_color = vec3(1.0, 0.58, 0.42);
uniform vec3 amber_color : source_color = vec3(1.0, 0.76, 0.42);
uniform vec3 violet_color : source_color = vec3(0.74, 0.30, 0.56);
uniform vec3 gold_color : source_color = vec3(1.0, 0.86, 0.58);
uniform vec3 cream_color : source_color = vec3(1.0, 0.95, 0.80);
uniform vec3 tracery_color : source_color = vec3(0.17, 0.05, 0.11);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float radius = length(p);
	float angle = atan(p.y, p.x);
	float tick = floor(TIME * 3.0) / 3.0;
	float breath = 0.93 + 0.07 * sin(tick * 2.0);
	vec3 col = tracery_color;

	// Outer ring of alternating amber and cream beads.
	float rim = step(0.895, radius);
	float bead = step(0.0, sin(angle * 24.0 + tick * 0.9));
	vec3 rim_col = mix(amber_color, cream_color, bead);
	rim_col = mix(rim_col, gold_color, step(0.965, radius));
	col = mix(col, rim_col * 1.08, rim);

	// 12 large jewel petals radiating from the inner medallion.
	float outer_u = angle / 6.2831853 * 12.0;
	float outer_cell = floor(outer_u + 0.5);
	float outer_local = outer_u - outer_cell;
	float radial_t = clamp((radius - 0.36) / (0.895 - 0.36), 0.0, 1.0);
	float petal_width = 0.27 + 0.15 * sin(radial_t * 3.14159);
	float outer_mask = step(0.36, radius) * step(radius, 0.895) * step(abs(outer_local), petal_width);
	float outer_index = mod(outer_cell, 4.0);
	vec3 petal = mix(rose_color, coral_color, step(0.5, outer_index));
	petal = mix(petal, amber_color, step(1.5, outer_index));
	petal = mix(petal, violet_color, step(2.5, outer_index));
	// A lighter vein down the middle of every petal.
	float vein = 1.0 - smoothstep(0.015, 0.05, abs(outer_local));
	petal = mix(petal, cream_color, vein * 0.34);
	float petal_light = 0.86 + 0.18 * sin(radial_t * 3.14159);
	col = mix(col, petal * petal_light, outer_mask);

	// 8 small inner petals around the heart.
	float inner_u = angle / 6.2831853 * 8.0;
	float inner_cell = floor(inner_u + 0.5);
	float inner_local = inner_u - inner_cell;
	float inner_mask = step(0.175, radius) * step(radius, 0.36) * step(abs(inner_local), 0.34);
	float inner_index = mod(inner_cell, 2.0);
	vec3 inner_col = mix(gold_color, coral_color, step(0.5, inner_index));
	inner_col = mix(inner_col, cream_color, (1.0 - smoothstep(0.02, 0.06, abs(inner_local))) * 0.22);
	col = mix(col, inner_col * 1.02, inner_mask);

	// Honey heart with a bright cream centre.
	float heart = step(radius, 0.175);
	vec3 heart_col = mix(gold_color, cream_color, 1.0 - smoothstep(0.045, 0.135, radius));
	col = mix(col, heart_col * 1.06, heart);

	ALBEDO = col * energy * breath;
	ALPHA = 1.0 - smoothstep(0.985, 1.0, radius);
}
