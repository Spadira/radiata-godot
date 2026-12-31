// Brightens what is behind it by its alpha (PS2 blend 49: glow on lava and water). Its own colours do not count.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, blend_add, depth_draw_never;

uniform sampler2D picture : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D behind : hint_screen_texture, filter_nearest, repeat_disable;
#include "res://surface.gdshaderinc"
#include "res://tones.gdshaderinc"
uniform vec4 tint = vec4(1.0);          // colour and opacity of the whole object, from the running game
uniform bool lit = true;
uniform bool foggy = true;

void fragment() {
	if (too_near > 0.0) {
		discard;
	}
	ALBEDO = shown(clamp(texture(behind, SCREEN_UV).rgb * surface(picture, UV, UV2, VERTEX, NORMAL, INV_VIEW_MATRIX).a * COLOR.a * tint.a, 0.0, 1.0), OUTPUT_IS_SRGB);
}
