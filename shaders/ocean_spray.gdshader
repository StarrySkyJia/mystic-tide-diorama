shader_type spatial;
// Ballistic droplets are tiny camera-facing beads. The CPU owns their launch
// trajectories and landing test; the shader only shapes a soft pointed bead
// with a bright core and a translucent aqua edge.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

varying vec4 spray_state;

void vertex() {
	spray_state = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float age = spray_state.x;
	float seed = spray_state.y;
	float opacity = spray_state.w;
	// A slight taper toward the upper tip reads as an airborne splash even at
	// four pixels high. No sprite, texture atlas or giant billboard is needed.
	float taper = mix(1.0, 0.72, smoothstep(-0.05, -1.0, p.y));
	vec2 q = vec2(p.x / taper * 1.46, p.y * 0.96 + 0.06);
	float radius = length(q);
	float shape = 1.0 - smoothstep(0.66, 0.98, radius);
	float core = 1.0 - smoothstep(0.20, 0.70, radius);
	float fresh = smoothstep(0.0, 0.10, age);
	float fade = clamp((1.0 - age) * 2.8, 0.0, 1.0);
	vec3 rim = mix(vec3(0.57, 0.91, 0.95), vec3(0.80, 0.96, 1.0), seed);
	vec3 brightness = mix(rim, vec3(1.0, 0.99, 0.93), clamp(core * 0.84 + fresh * 0.18, 0.0, 1.0));
	ALBEDO = brightness;
	ALPHA = clamp(shape * (0.55 + 0.45 * core) * fresh * fade * opacity, 0.0, 1.0);
}
