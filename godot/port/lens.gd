class_name PortLens
extends MeshInstance3D
## Blur by distance (command 5a; Dof_DrawLayers, Dof_BlurAt, Dof_ChooseSize, Dof_BuildWeights): what is not at the distance of the lens' focus gets soft.
## Lies over the solid things of the room, under fire, smoke and glows. The original cuts the distance into five layers; here every point has its own width.

## the shader: 28 points around each one, no nearer thing may smear over what lies behind it
const CODE := """
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform sampler2D picture : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depths : hint_depth_texture, filter_nearest, repeat_disable;
uniform float sharp = 1.0;      // this far away everything is clear
uniform float most = 1.0;       // width of the blur endlessly far away, points of a picture 128 wide
uniform float behind = 25.0;
uniform float before = 0.0;     // the widest blur of what is nearer; 0 = that stays clear
const int MANY = 28;
#include "res://tones.gdshaderinc"

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float far(mat4 back, vec2 at) {
	vec4 v = back * vec4(vec3(at, textureLod(depths, at, 0.0).r) * 2.0 - 1.0, 1.0);
	return -v.z / v.w;
}

float width(float d) {
	return d > sharp ? min(most * (d - sharp) / d, behind) : min(most * (sharp - d) / max(d, 0.01), before);
}

void fragment() {
	float d = far(INV_PROJECTION_MATRIX, SCREEN_UV);
	float own = width(d);
	vec2 one = max(own, 1.2) / 128.0 * vec2(1.0, VIEWPORT_SIZE.x / VIEWPORT_SIZE.y);
	vec3 sum = textureLod(picture, SCREEN_UV, 0.0).rgb;
	float all = 1.0;
	for (int i = 0; i < MANY; i++) {
		float r = sqrt((float(i) + 0.5) / float(MANY)) * 1.2;
		float a = float(i) * 2.39996;
		vec2 at = SCREEN_UV + vec2(cos(a), sin(a)) * r * one;
		float d2 = far(INV_PROJECTION_MATRIX, at);
		float w = exp(-1.625 * r * r);
		if (d2 < d) {               // something clear in front does not run into what is behind it
			w *= clamp(width(d2) / max(own, 1.2) + step(d * 0.97, d2), 0.0, 1.0);
		}
		sum += textureLod(picture, at, 0.0).rgb * w;
		all += w;
	}
	ALBEDO = shown(sum / all, OUTPUT_IS_SRGB);
	ALPHA = clamp(own / 1.2, 0.0, 1.0);
}
"""

static var _shader: Shader         # the same for every scene, so the graphics card translates it once (warm.gd)
var _look := ShaderMaterial.new()  # holds the two numbers set by set_to


## The shader of the blur, made once.
static func shader() -> Shader:
	if not _shader:
		_shader = Shader.new()
		_shader.code = CODE
	return _shader


## A sheet over the whole view, drawn first of all that is not solid.
func _init() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	mesh = quad
	_look.shader = shader()
	_look.render_priority = Material.RENDER_PRIORITY_MIN
	material_override = _look
	extra_cull_margin = 16384
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


const IN_FRONT := 12.0             # the widest blur of what is nearer, in the same points


## sharp in metres, most in points of a picture 128 wide. near: what is nearer than sharp gets soft, too; without it only the background does (+3e1 of the camera).
func set_to(sharp: float, most: float, near := true) -> void:
	_look.set_shader_parameter("before", IN_FRONT if near else 0.0)
	_look.set_shader_parameter("sharp", sharp)
	_look.set_shader_parameter("most", most)
	visible = true
