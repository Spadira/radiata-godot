// The body that throws a figure's shadow, seen from above, every corner moved along the light to the height of the map (shade.gd).
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, world_vertex_coords;

uniform vec4 lamp;                        // w: 1 = it stands there, 0 = it shines in this direction
uniform vec4 own_lamp = vec4(0.0, 0.0, 0.0, -1.0);         // of a body in the map of another lamp (shade.gd, _borrow); w -1: the map is its own
uniform vec4 plane;                       // where the shadow ends
uniform float strength = 1.0;           // 1 darkens by half
uniform bool own = false;               // by the body's own opacity instead of half
uniform vec4 middle = vec4(0.0, 0.0, 0.0, 30.0);         // of the map it is drawn into, as in room.gdshader

varying float high;
varying float low;

#include "res://tones.gdshaderinc"

void vertex() {
	vec3 at = VERTEX;
	if (own_lamp.w > -0.5) {                 // first down to the ground along its own light; the plane of a stretched body lies 10 cm below it
		vec3 o = own_lamp.w < 0.5 ? own_lamp.xyz : at - own_lamp.xyz;
		o.y = min(o.y, -0.001);
		float down = dot(plane.xyz, o);
		at -= abs(down) > 0.0001 ? o * ((dot(plane.xyz, at) + plane.w - (own ? 0.0 : 0.1 * plane.y)) / down) : vec3(0.0);
	}
	vec3 d = lamp.w < 0.5 ? lamp.xyz : at - lamp.xyz;
	d.y = min(d.y, -0.001);
	high = VERTEX.y - middle.y + 32.0;
	low = (abs(plane.y) > 0.001 ? -(plane.x * VERTEX.x + plane.z * VERTEX.z + plane.w) / plane.y : VERTEX.y - 2.0) - middle.y;
	VERTEX.xz = at.xz + d.xz * ((middle.y - at.y) / d.y);
}

void fragment() {
	float dark = floor(clamp(strength * (own ? COLOR.a * 255.0 / 128.0 : 1.0), 0.0, 1.0) * 31.0 + 0.5);        // 31 steps, so that a lamp that pulses or somebody who fades does not jump
	// Nothing below its plane, 10 cm under the ground, gets the shadow (ShadowBody_BuildPacket 0022d770 counts the stretched body only before what is seen). The height of the plane goes from the middle of the map in
	// steps of 2.5 cm, from 5 m on of 50 cm. A flat one is a mesh of its own that lies on the ground: 26 cm more, for ground that is not level.
	float down = own ? low - 0.26 : low;
	float code = abs(down) < 5.0 ? floor(down * 40.0 + 0.5) : sign(down) * 200.0 + floor((down - sign(down) * 5.0) * 2.0);
	code = clamp(code + 256.0, 1.0, 511.0);
	float up = clamp(ceil(high * 16.0 - 0.01), 0.0, 1023.0);
	// Three bytes: 10 bits height in steps of 6 cm, 5 bits darkness, 9 bits lower end (1 to 511, 0 = no body here). room.gdshader takes them apart.
	vec3 c = vec3(floor(up / 16.0) * 4.0 + mod(dark, 4.0), mod(up, 16.0) * 16.0 + mod(code, 16.0), floor(code / 16.0) * 8.0 + floor(dark / 4.0)) / 255.0;
	ALBEDO = shown(c, OUTPUT_IS_SRGB);
}
