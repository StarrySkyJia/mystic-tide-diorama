shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Projects the real above-water temple geometry along the current sun rays
// onto the horizontal water plane. A top-down orthographic camera rasterizes
// these displaced triangles; the resulting alpha coverage is the true cast
// shadow mask of the pillars, arches, trident and protruding relic crowns.

uniform float water_level = 2.02;
// (sun_dir.x / sun_dir.y, sun_dir.z / sun_dir.y): horizontal shadow shift per
// unit of height above the water plane.
uniform vec2 sun_slope = vec2(2.31, -0.407);

varying float above_water;

void vertex() {
	vec4 world_pos = MODEL_MATRIX * vec4(VERTEX, 1.0);
	float above = world_pos.y - water_level;
	// Continuous affine projection of every vertex onto the water plane; the
	// fragment discards anything underwater so only the exposed part casts.
	world_pos.xz -= above * sun_slope;
	above_water = above;
	VERTEX = (inverse(MODEL_MATRIX) * world_pos).xyz;
}

void fragment() {
	if (above_water <= 0.0) {
		discard;
	}
	ALBEDO = vec3(1.0);
	ALPHA = 1.0;
}
