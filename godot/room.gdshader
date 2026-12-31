// The PS2 look: picture x painted light x 2, worked out in screen colours, no lamps.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

uniform sampler2D picture : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
#define CUT
#include "res://surface.gdshaderinc"
uniform vec4 tint = vec4(1.0);          // colour and opacity of the whole object, from the running game
global uniform vec3 light;                // of the room or the time of day
global uniform vec3 fog;
global uniform vec2 fog_curve;           // a colour keeps x + y / distance of itself
global uniform float fog_on_shadows;       // 1: shadows of figures take the colour of the fog too (shadows.gd)
uniform bool lit = true;
uniform bool foggy = true;
uniform bool cutout = true;
uniform bool catches = false;             // shadows of figures fall on it: rooms only, as in the game
global uniform sampler2D shade_a : filter_nearest, repeat_disable;
global uniform sampler2D shade_b : filter_nearest, repeat_disable;
global uniform vec4 shade_light_a;       // w: 1 = it stands there, 0 = it shines in this direction, -1 = no such light
global uniform vec4 shade_light_b;
global uniform sampler2D shade_c : filter_nearest, repeat_disable;
global uniform sampler2D shade_d : filter_nearest, repeat_disable;
global uniform vec4 shade_light_c;
global uniform vec4 shade_light_d;
global uniform vec4 shade_middle_a;       // of each map; y = the height it is drawn for, w = metres it shows (shade.gd)
global uniform vec4 shade_middle_b;
global uniform vec4 shade_middle_c;
global uniform vec4 shade_middle_d;
global uniform vec4 shade_tone_a;        // colour of the shadows in each map; w: 1 = the light of the room falls on them (shade.gd)
global uniform vec4 shade_tone_b;
global uniform vec4 shade_tone_c;
global uniform vec4 shade_tone_d;

// How much of a point lies under a body (outside the map nobody stands): its place is followed along the light to the height of the map. There shade.gdshader has put the height of the body, how dark it is, and the height below which its shadow ends.
#define SHADE(map, l, m, p, out) if (l.w > -0.5) { \
	vec3 d = l.w < 0.5 ? l.xyz : p - l.xyz; \
	if (d.y < -0.01) { \
		vec2 q = (p.xz + d.xz * ((m.y - p.y) / d.y) - m.xz) / m.w + 0.5; \
		float sum = 0.0; \
		vec2 one = 0.5 / vec2(textureSize(map, 0)); \
		if (q == clamp(q, one, 1.0 - one)) for (int i = 0; i < 4; i++) { \
			vec4 s = texture(map, q + (vec2(float(i & 1), float(i >> 1)) * 2.0 - 1.0) * one); \
			float r = floor(s.r * 255.0 + 0.5); \
			float g = floor(s.g * 255.0 + 0.5); \
			float b = floor(s.b * 255.0 + 0.5); \
			float h = floor(r / 4.0) + floor(g / 16.0) / 16.0 - 32.0 + m.y; \
			float code = floor(b / 8.0) * 16.0 + mod(g, 16.0); \
			float low = code - 256.0; \
			low = m.y + (abs(low) < 200.5 ? low * 0.025 : sign(low) * 5.0 + (low - sign(low) * 200.0) * 0.5); \
			sum += code > 0.0 && h > p.y + 0.02 && low < p.y ? 0.25 * (mod(b, 8.0) * 4.0 + mod(r, 4.0)) / 31.0 : 0.0; \
		} \
		out = sum; \
	} \
}

#include "res://tones.gdshaderinc"

// The colour of a shadow at this point: a flat one can be lit by the room, like any mesh (Mesh_SetLight 0020c770). Fog goes by the distance of each dot; the original takes that of the
// body for its whole shadow (ShadowBody_BuildPacket 0022d770).
vec3 shadow_colour(vec4 tone, vec3 at, bool fogged) {
	vec3 dark = tone.rgb * (tone.w > 0.5 ? light : vec3(1.0));
	if (fogged) {
		dark = mix(fog, dark, clamp(fog_curve.x + fog_curve.y / max(-at.z, 0.01), 0.0, 1.0));
	}
	return dark;
}

void fragment() {
	if (too_near > 0.0) {
		discard;
	}
	vec4 p = surface(picture, UV, UV2, VERTEX, NORMAL, INV_VIEW_MATRIX);
	if (cutout && p.a * grown_alpha(COLOR.a, UV2.y) < 0.02) {
		discard;
	}
	vec3 c = clamp(p.rgb * grown(lamped(COLOR.rgb, tint.rgb, lit ? light : vec3(1.0)), UV2.y) * (255.0 / 128.0), 0.0, 1.0);
	if (foggy && (CAMERA_VISIBLE_LAYERS & 1u) != 0u) {        // no fog in a view of its own (seats.gd)
		c = mix(fog, c, clamp(fog_curve.x + fog_curve.y / max(-VERTEX.z, 0.01), 0.0, 1.0));
	}
	if (catches) {
		vec3 at = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float a = 0.0;
		float b = 0.0;
		float e = 0.0;
		float f = 0.0;
		SHADE(shade_a, shade_light_a, shade_middle_a, at, a)
		SHADE(shade_b, shade_light_b, shade_middle_b, at, b)
		SHADE(shade_c, shade_light_c, shade_middle_c, at, e)
		SHADE(shade_d, shade_light_d, shade_middle_d, at, f)
		bool fogged = fog_on_shadows > 0.0 && (CAMERA_VISIBLE_LAYERS & 1u) != 0u;
		float left_a = 1.0 - a * 0.5;
		float left_b = 1.0 - b * 0.5;
		float left_e = 1.0 - e * 0.5;
		float left_f = 1.0 - f * 0.5;
		c = mix(shadow_colour(shade_tone_a, VERTEX, fogged), c, left_a);         // one over the other, each in the colour of its map
		c = mix(shadow_colour(shade_tone_b, VERTEX, fogged), c, left_b);
		c = mix(shadow_colour(shade_tone_c, VERTEX, fogged), c, left_e);
		c = mix(shadow_colour(shade_tone_d, VERTEX, fogged), c, left_f);
	}
	ALBEDO = shown(c, OUTPUT_IS_SRGB);
#ifdef FADES
	ALPHA = p.a * grown_alpha(COLOR.a * tint.a, UV2.y);         // mixed with what is behind; made by Room.fading
#endif
}
