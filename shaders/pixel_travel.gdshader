shader_type canvas_item;
render_mode unshaded;

// Full-screen pixel-block dissolve used by the SceneTravel autoload.
// progress 0.0 -> 0.5: ink blocks cover the old scene from the edges inward.
// progress 0.5 -> 1.0: the blocks break apart and reveal the destination.
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 ink_color : source_color = vec4(0.035, 0.055, 0.105, 1.0);
uniform vec4 ember_color : source_color = vec4(0.95, 0.62, 0.72, 1.0);
uniform vec4 gold_color : source_color = vec4(1.0, 0.83, 0.60, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 grid = vec2(48.0, 36.0);
	vec2 cell = floor(UV * grid);
	vec2 local = fract(UV * grid);
	float n = hash(cell);
	// Order: centre goes last when covering, edges open first when revealing.
	float edge = length((UV - 0.5) * vec2(1.0, 0.75));
	float order = clamp(n * 0.72 + edge * 0.62, 0.0, 1.0);
	bool covering = progress <= 0.5;
	float phase = covering ? progress * 2.0 : (progress - 0.5) * 2.0;
	float threshold = phase * 1.15 - 0.08;
	float block = smoothstep(order - 0.06, order + 0.03, threshold);
	float cover = covering ? block : 1.0 - block;
	// A few bright ember cells at the dissolving frontier.
	float frontier = 1.0 - smoothstep(0.0, 0.10, abs(order - threshold));
	float ember = step(0.72, n) * frontier;
	vec3 col = mix(ink_color.rgb, ember_color.rgb, ember * 0.85);
	col = mix(col, gold_color.rgb, ember * step(0.90, n) * 0.75);
	// Small inner block glint keeps the transition feeling pixel-native.
	float inset = step(0.18, local.x) * step(local.x, 0.82) * step(0.18, local.y) * step(local.y, 0.82);
	col += ink_color.rgb * 0.30 * (1.0 - inset) * cover;
	COLOR = vec4(col, cover);
}
