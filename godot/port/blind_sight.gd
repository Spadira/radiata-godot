class_name PortBlindSight
extends ColorRect
## What the player sees while the one he leads is blind: the whole picture in coarse blocks, under the bars and words of the fight (BlindMosaic_Begin, BlindMosaic_Update, Patch_Draw).
## The original takes it from its copy of the picture, 512 x 512 points at 16 bits, so a block has the same share of the picture in every screen mode. fight_show.gd makes and moves it.

const COMES := 60.0                # rounds until it covers everything: the original adds 1/30 with each picture, and a fight has 30 pictures a second

## the shader: blocks of 8 points of the copy, enlarged by 1 / 0.97 from the middle, colours in 32 steps; four looks into the one point that counts, since the picture here is finer than the copy
const CODE := """
shader_type canvas_item;
uniform sampler2D picture : hint_screen_texture, filter_linear, repeat_disable;
uniform float amount = 0.0;     // how solid it is

void fragment() {
	vec2 corner = floor(((SCREEN_UV - 0.5) * 0.97 + 0.5) * 64.0) * 8.0;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		sum += textureLod(picture, (corner + vec2(0.25 + 0.5 * float(i & 1), 0.25 + 0.5 * float(i >> 1))) / 512.0, 0.0).rgb;
	}
	COLOR = vec4(floor(sum * 0.25 * 255.0 / 8.0 + 0.001) * 8.0 / 255.0, amount);
}
"""

static var _shader: Shader         # the same for every fight
var _time := 0.0                   # rounds since he is blind


## A sheet over the whole picture, not seen yet.
func _init() -> void:
	if not _shader:
		_shader = Shader.new()
		_shader.code = CODE
	var look := ShaderMaterial.new()
	look.shader = _shader
	material = look
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## One round. blind: the one led by hand is; stands: the world stands still, so it does not get denser. It leaves at once.
func step(blind: bool, stands: bool) -> void:
	if not blind:
		_time = 0.0
	elif not stands:
		_time = minf(_time + 1, COMES)
	visible = blind and _time > 0
	(material as ShaderMaterial).set_shader_parameter("amount", smoothstep(0.0, 1.0, _time / COMES))
