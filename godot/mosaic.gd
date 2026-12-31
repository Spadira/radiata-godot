extends ColorRect
## The picture in coarse blocks, as the game shows it while something clouds the player's sight (f_00306080 in radiata-decomp): a copy of the picture,
## 512 x 512, whose places lose their lowest bits. Packet RDM1 in tools/bridge.py.

var _seen := -1  # picture the last packet was for


## The whole picture, hidden until it is needed.
func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = "shader_type canvas_item; render_mode unshaded; uniform sampler2D under : hint_screen_texture, filter_linear; uniform float much; uniform vec2 size; uniform ivec2 kept;
void fragment() { ivec2 at = ivec2(((UV - 0.5) * size + 0.5) * 512.0 - 0.5) & kept; COLOR = vec4(textureLod(under, (vec2(at) + 0.5) / 512.0, 0.0).rgb, much); }"
	material = m


## How strong, how large, and which bits of a place are kept.
func take(b: PackedByteArray) -> void:
	_seen = b.decode_u32(4)
	set_to(clampf(b.decode_float(12), 0, 1), Vector2(b.decode_float(16), b.decode_float(20)), Vector2i(b.decode_u32(24), b.decode_u32(28)))


## much: opacity, 0 to 1. part: how much of the picture's width and height the blocks show. kept: bits of a place across and down (of 512) that count; the lost ones make the block.
func set_to(much: float, part: Vector2, kept: Vector2i) -> void:
	var m := material as ShaderMaterial
	m.set_shader_parameter("much", much)
	m.set_shader_parameter("size", part)
	m.set_shader_parameter("kept", kept)


## With every picture; only what came for this one is shown.
func show_with(picture: int) -> void:
	visible = _seen == picture
