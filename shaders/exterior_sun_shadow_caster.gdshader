shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Flattens above-water ruins geometry along the true sun direction onto the
// exterior tide plane. Rasterized top-down by exterior_sun_shadow.gd.
uniform float water_level = 1.72;
uniform vec2 sun_slope = vec2(-0.494, 0.791);
varying float above_water;

void vertex() {
	vec4 world_pos = MODEL_MATRIX * vec4(VERTEX, 1.0);
	float above = world_pos.y - water_level;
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
