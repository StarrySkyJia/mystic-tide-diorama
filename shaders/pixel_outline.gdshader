shader_type spatial;
render_mode unshaded, cull_front;

uniform float thickness = 0.035;
uniform vec4 ink : source_color = vec4(0.07, 0.06, 0.11, 1.0);

void vertex() {
	VERTEX += NORMAL * thickness;
}

void fragment() {
	ALBEDO = ink.rgb;
}
