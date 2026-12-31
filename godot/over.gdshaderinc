// Opacity above 1. The console mixes with (colour - behind) x a + behind, and a goes from 0 to 255 / 128: above 1 what is behind counts below nothing, so the colour is driven away from it (a light
// ground makes a dark sign darker). The sum is held between 0 and 1. Colour x picture is held at 1 before that, and so is opacity x picture at 255 / 128 (GS: texture function MODULATE, ALPHA_1, COLCLAMP).
// Godot's own mixing stops at 1, so the surface reads what is behind it and lays the finished colour over it. What it reads is the picture before anything see-through was drawn.
// Used only by surfaces whose opacity can go above 1 (Room.OVER, PortParticles).
#ifdef OVER_MIX
uniform sampler2D behind : hint_screen_texture, filter_nearest, repeat_disable;
#endif

const float MOST = 255.0 / 128.0;          // the largest opacity the console knows

// c = screen colour and opacity, at = place on the screen. Gives what Godot is to mix, add or subtract.
vec4 over(vec4 c, vec2 at) {
	c.a = min(c.a, MOST);
	if (c.a <= 1.0) {
		return c;
	}
#ifdef OVER_MIX
	return vec4(clamp(c.rgb * c.a + texture(behind, at).rgb * (1.0 - c.a), 0.0, 1.0), 1.0);
#else
	return vec4(min(c.rgb * c.a, vec3(1.0)), 1.0);
#endif
}
