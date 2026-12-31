// How a surface hands its finished colour to Godot. The compatibility renderer takes a colour of the screen, makes it linear with a short formula
// (c * (c * (c * 0.3053 + 0.6822) + 0.0125)) and turns it back with the exact one. The two do not fit below a sixth of full brightness: of 255, 3 comes out as 0, 8 as 1, 16 as 11, 30 as 27.
// So the short formula is solved backwards here, and what a surface asks for is what stands in the picture. tones_check.gd draws every step and reads it again.

// c = colour of the screen, 0 to 1; screen = OUTPUT_IS_SRGB, which only fragment() knows. Without it Godot wants the linear colour itself.
vec3 shown(vec3 c, bool screen) {
	if (!screen) {
		return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
	}
	vec3 want = pow((c + vec3(0.055)) / 1.055, vec3(2.4));    // the other way round of what Godot does last
	vec3 x = max(c, vec3(0.03));
	for (int i = 0; i < 3; i++) {                             // Newton: after three steps right to a thousandth of a step of 255
		x -= (x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878) - want) / (0.012522878 + x * (1.364342222 + x * 0.915918033));
	}
	return x;
}
