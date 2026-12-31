// The game limits painted colour x light of a corner to 1 before the picture comes in (vu1-meshes.md of radiata-decomp, 5d); false = only the product is limited, so what shines by itself
// (lit windows) is brighter than in the game. Off until it is decided.
const bool LIMIT_FIRST = false;

// Colour of a corner, own colour of the part and light, multiplied; LIMIT_FIRST: cut off at 1 before the picture is laid on, not behind it.
vec3 painted(vec3 corner, vec3 own, vec3 shine) {
	vec3 c = corner * own * shine;
	return LIMIT_FIRST ? min(c, vec3(1.0)) : c;
}

// The picture on a surface. UV2 says what moves on it (from the converter): x = 1 the picture slides (water, light), 2 by the object's first shift (pupils, wings), 4 by its second (rivers), y = 1 it mirrors the room.
uniform vec2 slide = vec2(0.0);          // how far it has slid, in whole pictures, from the running game
uniform vec2 shift = vec2(0.0);          // the picture itself is shifted, for all that shows it (river edges, waterfalls)
uniform vec2 drift = vec2(0.0);          // the two shifts of the object
uniform vec2 stream = vec2(0.0);
uniform vec3 glint = vec3(0.0);          // a picture shifted by the way to the camera, mirrored in the thing (surface_more.gd): how far, width and height in dots. 0 = off
uniform sampler2D goal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float gone = 0.0;                // how far the picture has gone over into the other one: blushing, ice

// What is drawn over a mesh again (coats.gd, tools/layers.py; vector program 0 of the console, vu1-meshes.md of radiata-decomp, 8). UV2.y below 0 = a corner of fur, minus the number of its step.
uniform vec4 grow = vec4(0.0);           // what a step adds to colour (1 = 255) and opacity (1 = 128), after the light (28e)
uniform float shake = 0.0;               // how far the picture of such a layer jumps from picture to picture, in whole pictures (2af)
uniform int ball = 0;                    // the picture mirrors what is around: 1 = one look for the whole object (1f9), 2 = the look of each corner (22e)
uniform bool held = false;               // the picture ends at its border instead of beginning again (mark 200 of a node, CLAMP_1)
uniform vec2 edge = vec2(-1.0, 0.0);     // opacity of a corner: x where it faces the eye, x + y where it is seen from its edge (746); x below 0 = as painted

// Lit colour of a corner of fur, in shares of 255. y = UV2.y
vec3 grown(vec3 c, float y) {
	return y < -0.5 ? clamp(c - grow.rgb * y, 0.0, 1.0) : c;
}

// Its opacity.
float grown_alpha(float a, float y) {
	return y < -0.5 ? max(a - grow.a * y, 0.0) : a;
}

// Any number between -0.5 and 0.5, another for each corner, step and sixtieth of a second.
vec2 chance(int corner_, float step_) {
	vec3 p = fract(vec3(float(corner_ % 4096), step_ + 7.0, mod(floor(TIME * 60.0), 1024.0)) * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.xx + p.yz) * p.zy) - 0.5;
}

// Where across the picture of a mirror a direction lies, 0 to 1; to the front (-z) is the middle. Program 944 of VU0, with its own series for the angle.
float across_mirror(vec3 r) {
	bool beside = abs(r.x) > abs(r.z);
	float k = beside ? -r.z / r.x : -r.x / r.z;
	float q = k * k;
	float turn = k * (0.172697 + q * (-0.0575658 + q * (0.0345395 - q * 0.0246711)));
	return beside ? (r.x < 0.0 ? 0.25 : 0.75) - turn : (r.z > 0.0 ? (r.x < 0.0 ? 0.0 : 1.0) : 0.5) + turn;
}

// A mirror shows a picture of everything around it (Reflection_Map 00218240): across it is the direction the look is thrown back to, down its height. Per point here, per corner there.
vec4 surface(sampler2D of, vec2 uv, vec2 moves, vec3 at, vec3 normal, mat4 from_view) {
	if (moves.y < 0.5) {                     // below 0: a corner of fur
		int how = int(moves.x + 0.5);
		vec2 q = uv + shift + slide * float(how & 1) + drift * float(how >> 1 & 1) + stream * float(how >> 2 & 1);
		if (held) {
			vec2 half_dot = 0.5 / vec2(textureSize(of, 0));
			q = clamp(q, half_dot, 1.0 - half_dot);
		}
		vec4 p = texture(of, q);
#ifdef CUT
		p.a = textureLod(of, q, 0.0).a;      // what is cut out goes by the full picture at every distance: the console knows no smaller ones (TEX1 = 61, hex). Out of those a leaf or a spine comes too thick, as the least share of it counts
#endif
		return gone > 0.0 ? mix(p, texture(goal, q), gone) : p;
	}
	vec3 d = normalize(mat3(from_view) * -at);
	vec3 n = normalize(mat3(from_view) * normal);
	vec3 r = 2.0 * dot(n, d) * n - d;
	vec2 q = vec2(across_mirror(r), 0.5 - 0.367347 * r.y - 0.0612245 * r.y * r.y * r.y);
	vec2 across = dFdx(q);
	vec2 down = dFdy(q);
	across.x -= round(across.x);             // where the picture meets itself
	down.x -= round(down.x);
	return textureGrad(of, q, across, down);
}

// The console leaves out a whole triangle when one corner is nearer than a sixteenth of the picture's distance, or far outside the picture (vector program 2; vu1-meshes.md of radiata-decomp).
// Scenes are filmed from inside of crates and walls and rely on it. 0 = off.
global uniform float drop_near;
global uniform vec2 drop_beside;          // how far aside and up a corner may be, in shares of its distance
varying float too_near;

// Lamps of the room on its things (port/room_lamps.gd; vu1-meshes.md of radiata-decomp, 5a and 5c). 0 = none reaches this one.
uniform int lamps = 0;
uniform vec3 lamp_from[4];                 // the direction each comes from
uniform vec3 lamp_colour[4];               // times its strength for this thing
uniform int near_lamps = 0;                // those worked out for every corner
uniform vec4 near_at[5];                   // place, and the distance at which it counts as given
uniform vec4 near_way[5];                  // where it shines to; w = square of the cosine at the edge of its cone, below 0: it has none
uniform vec4 near_colour[5];               // w = how fast the cone fades towards its edge
varying vec3 lamp_light;                   // comes to the light of the room

// painted() with the lamps: they never bring a corner above full, where the game stops (5d).
vec3 lamped(vec3 corner, vec3 own, vec3 shine) {
	vec3 c = painted(corner, own, shine);
	return lamps > 0 || near_lamps > 0 ? min(painted(corner, own, shine + lamp_light), max(c, vec3(1.0))) : c;
}

#ifdef GLASS
// The mesh shows the picture behind it (416): that of a place moved along the normal, drawn together round the middle of the picture.
uniform vec3 glass = vec3(0.0, 1.0, 1.0);  // share of the normal in metres, width, height
uniform sampler2D ground : hint_default_black, filter_linear, repeat_disable;      // the picture without this figure (PortWarp.show_through)
varying vec3 through;                    // place in the picture, times z
#endif

#include "res://framing.gdshaderinc"

void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float far = -p.z;
	if (ball > 0) {                          // the way a round mirror shows everything around it. The room's heights grow downwards on the console, so y and z are turned
		vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
		vec3 e = normalize(CAMERA_POSITION_WORLD - (ball == 1 ? MODEL_MATRIX[3].xyz : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz));
		vec3 r = 2.0 * dot(n, e) * n - e;
		float q = max(sqrt(8.0 * max(1.0 + r.y, 0.0)), 0.001);
		UV = vec2(r.x + q * 0.5, q * 0.5 - r.z) / q;
	}
	if (glint.x != 0.0) {                    // PictureScroll_Build 0026a920, way 2; PortSurfaceMore.shine says the same. One shift for the whole thing, in whole dots
		vec3 n = normalize(MODEL_MATRIX[1].xyz * vec3(-1.0, -1.0, 1.0));
		vec3 e = normalize((CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz) * vec3(1.0, -1.0, -1.0));
		vec3 r = 2.0 * dot(n, e) * n - e;
		UV += trunc(glint.x * (0.5 - 0.159155443 * vec2(atan(abs(r.z), r.x), atan(r.y, r.z))) * glint.yz) / glint.yz;
	}
	if (edge.x >= 0.0) {
		float side = min(1.0, 1.0 - (MODELVIEW_NORMAL_MATRIX * NORMAL).z);
		COLOR.a = clamp(edge.x + edge.y * side * side, 0.0, 1.0);
	}
	if (shake > 0.0 && UV2.y < -0.5) {
		UV += chance(VERTEX_ID, UV2.y) * shake;
	}
#ifdef GLASS
	vec4 clip = framed(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX + NORMAL * glass.x, 1.0), CAMERA_VISIBLE_LAYERS);
	through = vec3(clip.xy * 0.5 * glass.yz + 0.5 * clip.w, clip.w);
#endif
	lamp_light = vec3(0.0);
	if (lamps > 0 || near_lamps > 0) {
		vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
		vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		for (int i = 0; i < lamps; i++) {
			lamp_light += lamp_colour[i] * max(dot(n, lamp_from[i]), 0.0);
		}
		for (int i = 0; i < near_lamps; i++) {
			vec3 u = at - near_at[i].xyz;
			float d = max(length(u), 0.001);
			float c = dot(near_way[i].xyz, u) / d;
			float cone = near_way[i].w < 0.0 ? 1.0 : c <= 0.0 ? 0.0 : clamp((c * c - near_way[i].w) * near_colour[i].w, 0.0, 1.0);
			lamp_light += near_colour[i].rgb * max(-dot(n, u) / d, 0.0) * near_at[i].w / d * cone;
		}
	}
	too_near = drop_near > 0.0 && (far < drop_near || any(greaterThan(abs(p.xy), far * drop_beside))) ? 1.0 : 0.0;
	POSITION = framed(PROJECTION_MATRIX * vec4(p, 1.0), CAMERA_VISIBLE_LAYERS);
}
