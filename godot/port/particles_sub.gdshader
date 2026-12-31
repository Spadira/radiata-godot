// Particles, blended this way: sub (see particles.gdshaderinc)
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_sub, depth_draw_never, skip_vertex_transform;

#include "res://port/particles.gdshaderinc"
#ifdef OVER
#include "res://over.gdshaderinc"
#endif

varying vec4 colour;

void vertex() {
	vec4 position;
	vec2 uv;
	vec4 now_coloured;
	float near;
	particle(VERTEX, MODELVIEW_MATRIX, PROJECTION_MATRIX, VIEWPORT_SIZE, CAMERA_VISIBLE_LAYERS, position, uv, now_coloured, near);
	too_near = near;
	colour = now_coloured;
	POSITION = position;
	UV = uv;
	VERTEX = (INV_PROJECTION_MATRIX * position).xyz;
}

void fragment() {
	if (too_near > 0.0) {
		discard;
	}
	vec4 c = painted_with(UV, colour, (CAMERA_VISIBLE_LAYERS & 1u) != 0u ? -VERTEX.z : 0.0);
#ifdef OVER
	c = over(c, SCREEN_UV);
#endif
	ALBEDO = shown(c.rgb, OUTPUT_IS_SRGB);
	ALPHA = c.a;
}
