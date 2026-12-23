shader_type canvas_item;

// Ordered-dither + posterize post pass: this is what turns the low-res 3D
// render into the chunky "pixel-art with dotted gradients" look.
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float color_levels : hint_range(2.0, 16.0) = 6.0;
uniform float dither_strength : hint_range(0.0, 2.0) = 0.12;

float bayer4(vec2 p) {
	float lut[16] = {
		0.0, 8.0, 2.0, 10.0,
		12.0, 4.0, 6.0, 14.0,
		3.0, 11.0, 1.0, 9.0,
		15.0, 7.0, 13.0, 5.0
	};
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	return lut[y * 4 + x] / 16.0;
}

void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	// Subtle ramp helper; full-strength Bayer on every pixel looks like static.
	float ramp = smoothstep(0.08, 0.72, max(c.r, max(c.g, c.b)));
	float d = (bayer4(floor(FRAGCOORD.xy)) - 0.5) * dither_strength * ramp;
	c = floor(c * color_levels + 0.5 + d) / color_levels;
	COLOR = vec4(c, 1.0);
}
