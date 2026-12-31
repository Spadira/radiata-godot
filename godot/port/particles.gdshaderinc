// Particles of one source, worked out from what each was born with (docs/particles.md, docs/vu1-particles.md of radiata-decomp).
// A particle's way has a closed form, so nothing is kept from picture to picture: born holds a row for each place in the store,
// written once when a particle is born. A corner of the mesh knows its row (x), its corner (y, 0 to 3) and its piece of the tail (z).
// Numbers are the game's own: 100 = 1 m, y grows downwards, seconds, colours up to 255, opacity 128 = whole.
uniform sampler2D picture : filter_linear, repeat_enable, hint_default_white;      // it goes on at its edges (CLAMP_1 = 0, Particles_BuildPacket 00200750): some frames reach a dot over it
uniform sampler2D born : filter_nearest, repeat_disable;
uniform vec4 frames[96];                 // corners x0 y0 x1 y1; part of the picture u0 v0 u1 v1; colour: for each frame
uniform float until[32];                 // when a frame is over, from the first on, in seconds
uniform int many = 1;                    // frames
uniform int after = 0;                   // the last: 0 the first again, 1 backwards, 2 it stays
uniform float now = 0.0;                 // rounds since the source is there
uniform int drawn = 3;                   // 0 points, 2 lines, 3 pictures, 4 streaks, 6 leaves
uniform bool circles = false;
uniform bool ahead = false;              // the tail lies behind a new one as if it had been flying
uniform int lies = 0;                    // the tail: 0 follows the particle's way, 1 stays where it was laid at birth, 2 all of it at one place, `tail_far` from the middle of the store towards the particle
uniform float tail_far = 0.0;                 // cm
uniform bool laid = false;               // row 8 of a particle says where its tail was laid; else where it was born
uniform int pieces = 1;
uniform float stretch = 1.0;
uniform float fade_per_piece = 0.0;
uniform float width = 0.0;               // half of a line's or a streak's, cm
uniform int own_colours = 0;             // the tail has colours of its own: 1 with their opacity, 3 with that of the particle
uniform vec4 tail_from;
uniform vec4 tail_to;
uniform bool lit = false;
uniform bool foggy = false;
uniform float full = 1.0;                // without a picture a colour of 255 is whole, with one 128 is
uniform vec4 tint = vec4(1.0);
global uniform vec3 light;
uniform vec3 lamps = vec3(0.0);         // what the lamps of the room add to it for this source (PortParticles._lamps_on)
global uniform vec3 fog;
global uniform vec2 fog_curve;

const float STEP = 1.0 / 60.0;

// Number k (four at a time) of the particle in place n: see Store.rows in particles.gd.
vec4 row(int n, int k) {
	return texelFetch(born, ivec2(k, n), 0);
}

// Where on its circle a particle is after t seconds: angles and their speeds a, their change b, radii r, their speed rs and change ra.
vec3 circle(vec4 a, vec4 b, vec3 r, vec3 rs, vec3 ra, float t) {
	float half_way = 0.5 * t * (t - STEP);
	vec2 q = a.xy + a.zw * t + b.xy * half_way;
	r += rs * t + ra * half_way;
	return vec3(cos(q.x) * r.x * cos(q.y), r.y * sin(q.x), cos(q.x) * r.z * sin(q.y));
}

// Where particle n is t seconds after its birth, in the space of its store, cm. The game adds up round by round: hence t - STEP.
vec3 place(int n, float t) {
	if (t < 0.0 && !ahead) {
		t = 0.0;
	}
	vec4 p = row(n, 0);
	vec3 v = row(n, 1).xyz;
	vec3 at = p.xyz + v * t + (t > 0.0 ? row(n, 2).xyz * 0.5 * t * (t - STEP) : vec3(0.0));
	if (circles) {
		vec4 a = row(n, 8);
		vec4 b = row(n, 9);
		vec3 r = row(n, 10).xyz;
		vec3 rs = row(n, 11).xyz;
		vec3 ra = row(n, 12).xyz;
		at += circle(a, b, r, rs, ra, t) - circle(a, b, r, rs, ra, 0.0);
	}
	return at;
}

// Held between 0 and 255 in every round, so where its change turns round it goes on from the edge.
vec4 colour_at(int n, float t) {
	vec4 c = row(n, 3);
	vec4 d = row(n, 4);
	vec4 e = row(n, 5);
	t = max(t, 0.0);
	vec4 turn = mix(vec4(1e9), 0.5 * STEP - d / mix(vec4(1.0), e, notEqual(e, vec4(0.0))), notEqual(e, vec4(0.0)));
	vec4 end = c + d * t + e * 0.5 * t * (t - STEP);
	vec4 top = c + d * turn + e * 0.5 * turn * (turn - STEP);
	bvec4 past = lessThan(turn, vec4(t));
	bvec4 real = greaterThan(turn, vec4(0.0));
	vec4 back = clamp(top, 0.0, 255.0) + end - top;
	return clamp(mix(end, back, vec4(past) * vec4(real)), 0.0, 255.0);
}

// Which frame of its picture it shows after t seconds. The time of a frame is taken off before it is drawn, so the first one is seen a round less than it lasts (ParticlesFadePic_StepPictures).
int frame(int n, float t) {
	if (many < 2) {
		return 0;
	}
	int first = int(row(n, 1).w);
	float whole = until[many - 1];
	float at = max(t, 0.0) + (first > 0 ? until[first - 1] : 0.0);
	if (after == 0) {
		at = mod(at, whole);
	} else if (after == 1) {
		at = mod(at, 2.0 * whole);
		at = at < whole ? at : 2.0 * whole - at - 1e-5;
	}
	int f = 0;
	while (f < many - 1 && until[f] <= at + 1e-5) {
		f++;
	}
	return f;
}

// Its place seen from the camera (to the right, down, ahead, cm), for piece number `piece` of a tail: each is a round older.
vec3 view_place(mat4 mv, int n, float age, int piece) {
	vec3 p = place(n, lies == 1 && piece > 0 ? 0.0 : age - float(piece) * STEP);
	if (piece > 0 && lies == 1 && laid) {
		p = row(n, 8).xyz;
	} else if (piece > 0 && lies == 2) {
		p = place(n, age);
		p = length(p) > 1e-6 ? normalize(p) * tail_far : vec3(0.0);
	}
	if (piece > 0 && stretch != 1.0) {
		p = mix(place(n, age), p, stretch);
	}
	vec3 v = (mv * vec4(p, 1.0)).xyz * vec3(100.0, -100.0, -100.0);      // to the right, down, ahead
	return v;
}

#include "res://framing.gdshaderinc"

// Like a mesh, a triangle with one corner too near or far outside the picture is left out as a whole (vu1-particles.md of radiata-decomp, 4): else a spark that
// passes the camera floods the picture. The numbers are those of surface.gdshaderinc; 0 = off.
global uniform float drop_near;
global uniform vec2 drop_beside;
varying float too_near;

// All of a corner: which = its row, corner and piece; gives its place on the screen, its place in the picture, its colour (up to 255, opacity 128 = whole) and near = 1 when its triangle is left out.
void particle(vec3 which, mat4 mv, mat4 projection, vec2 screen, uint layers, out vec4 position, out vec2 uv, out vec4 colour, out float near) {
	int n = int(which.x);
	int corner = int(which.y);
	int piece = int(which.z);
	vec4 zero = row(n, 0);
	vec4 two = row(n, 2);
	float age = (now - zero.w) * STEP;
	position = vec4(0.0, 0.0, 2.0, 1.0);
	uv = vec2(0.0);
	colour = vec4(0.0);
	near = 0.0;
	if (age <= 0.0 || now - zero.w > two.w || row(n, 7).z > 0.5) {       // the last: left out because it is far away
		position = vec4(2.0, 2.0, 2.0, 1.0);
		return;
	}
	bool band = drawn == 2 || drawn == 4;
	int mine = piece + (band && corner > 1 ? 1 : 0);
	float t = age - float(mine) * STEP;
	float shown = band ? age : age - float(piece > 1 ? piece - 1 : piece) * STEP;      // turn, size and frame: pieces 1 and 2 are alike (StepPictures, StepTails)
	int f = frame(n, shown);
	vec3 v = view_place(mv, n, age, mine);
	vec4 six = row(n, 6);
	vec4 seven = row(n, 7);
	float still = max(shown, 0.0);
	float turn = six.x + six.y * still;
	vec2 size = six.zw + seven.xy * still;
	if (piece > 0 && shown < -0.5 * STEP) {      // it has no size yet
		size = vec2(0.0);
	}
	vec4 box = frames[f * 3];
	vec4 part = frames[f * 3 + 1];
	if (band) {
		vec3 a = view_place(mv, n, age, max(mine - 1, 0));
		vec3 b = view_place(mv, n, age, min(mine + 1, pieces - 1));
		vec2 d = a.xy - b.xy;                     // across the band; a piece has no width before the particle has flown that far
		d = length(d) > 1e-6 ? normalize(d) * (ahead || age > (float(mine) - 0.5) * STEP ? width : 0.0) : vec2(0.0);
		bool other = (corner & 1) == 1;
		v.xy += other ? vec2(-d.y, d.x) : vec2(d.y, -d.x);
		uv = vec2(other ? part.z : part.x, mix(part.y, part.w, float(mine) / float(max(pieces - 1, 1))));
	} else if (drawn == 0) {
		uv = vec2(0.5);
	} else {
		vec2 q = vec2((corner & 1) == 1 ? box.z : box.x, corner > 1 ? box.w : box.y);
		uv = vec2((corner & 1) == 1 ? part.z : part.x, corner > 1 ? part.w : part.y);
		float c = cos(turn);
		float s = sin(turn);
		if (drawn == 6) {                        // turned, tilted, one size, which the depth does not get
			v += vec3(size.y * (c * q.x + s * cos(size.x) * q.y), size.y * (-s * q.x + c * cos(size.x) * q.y), sin(size.x) * q.y);
		} else {
			q *= size;
			v.xy += vec2(c * q.x + s * q.y, -s * q.x + c * q.y);
		}
	}
	vec3 m = v * 0.01;
	near = drop_near > 0.0 && (layers & 1u) != 0u && (m.z < drop_near || any(greaterThan(abs(m.xy), m.z * drop_beside))) ? 1.0 : 0.0;
	position = framed(projection * vec4(v * vec3(0.01, -0.01, -0.01), 1.0), layers);
	if (drawn == 0) {                            // one point of the game's picture
		position.xy += (vec2((corner & 1) == 1 ? 1.0 : -1.0, corner > 1 ? -1.0 : 1.0) / 448.0) * vec2(screen.y / screen.x, 1.0) * position.w;
	}
	colour = colour_at(n, t);
	if (mine > 0 && own_colours > 0) {
		vec4 own = mix(tail_from, tail_to, float(mine) / float(pieces));
		colour = vec4(own.rgb, own_colours == 3 ? colour.a : own.a);
	}
	colour.a = max(colour.a - fade_per_piece * float(mine), 0.0);
	colour.rgb = min(colour.rgb * tint.rgb * (lit ? light + lamps : vec3(1.0)), vec3(255.0));
	colour.a *= tint.a;
	if (drawn != 0 && drawn != 2) {
		colour = min(colour * frames[f * 3 + 2], vec4(255.0));
	}
}

#include "res://tones.gdshaderinc"

// Picture x colour as the game blends it, in screen colours; far = metres from the camera, for the fog of the room; 0 = none lies here.
vec4 painted_with(vec2 uv, vec4 colour, float far) {
	vec4 p = texture(picture, uv);
	vec3 c = min(p.rgb * colour.rgb / (128.0 * full), vec3(1.0));
	if (foggy && far > 0.0) {
		c = mix(fog, c, clamp(fog_curve.x + fog_curve.y / far, 0.0, 1.0));
	}
	return vec4(c, p.a * colour.a / 128.0);
}
