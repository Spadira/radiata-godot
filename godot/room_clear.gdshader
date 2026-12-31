// The PS2 look: picture x painted light x 2, worked out in screen colours, no lamps.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, blend_mix, depth_draw_never;

uniform sampler2D picture : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
#include "res://surface.gdshaderinc"
uniform vec4 tint = vec4(1.0);          // colour and opacity of the whole object, from the running game
#ifdef OVER
uniform float corner = 1.0;            // opacity of a corner at which the file has 1: 255 / 128 where the file says more than 1 (mark "over" of the material)
#include "res://over.gdshaderinc"
#endif
global uniform vec3 light;                // of the room or the time of day
global uniform vec3 fog;
global uniform vec2 fog_curve;           // a colour keeps x + y / distance of itself
uniform bool lit = true;
uniform bool foggy = true;

#include "res://tones.gdshaderinc"

void fragment() {
	if (too_near > 0.0) {
		discard;
	}
#ifdef GLASS
	vec4 p = vec4(texture(ground, through.xy / through.z).rgb, 1.0);
#else
	vec4 p = surface(picture, UV, UV2, VERTEX, NORMAL, INV_VIEW_MATRIX);
#endif
	vec3 c = clamp(p.rgb * grown(lamped(COLOR.rgb, tint.rgb, lit ? light : vec3(1.0)), UV2.y) * (255.0 / 128.0), 0.0, 1.0);
	if (foggy && (CAMERA_VISIBLE_LAYERS & 1u) != 0u) {        // no fog in a view of its own (seats.gd)
		c = mix(fog, c, clamp(fog_curve.x + fog_curve.y / max(-VERTEX.z, 0.01), 0.0, 1.0));
	}
#ifdef OVER
	vec4 all = over(vec4(c, p.a * min(grown_alpha(COLOR.a * corner * tint.a, UV2.y), MOST)), SCREEN_UV);
	ALBEDO = shown(all.rgb, OUTPUT_IS_SRGB);
	ALPHA = all.a;
#else
	ALBEDO = shown(c, OUTPUT_IS_SRGB);
	ALPHA = p.a * grown_alpha(COLOR.a * tint.a, UV2.y);
#endif
}
