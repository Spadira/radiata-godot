extends MeshInstance3D
## The trail of a spell or a weapon (f_003144e0 in radiata-decomp): a band between the places its two edges have been at, the newest strongest.
## Packet RDT1 in tools/bridge.py.

const Effect := preload("res://effect.gd")  # for its pictures
const HEAD := 48  # bytes before the places

var seen := 0  # the last picture of the game it was in
var _shape := ArrayMesh.new()  # built anew for each picture
var _paint := ShaderMaterial.new()  # its material
var _blend := -1  # way of drawing it is made for


## A mesh of its own; throws no shadow.
func _init() -> void:
	mesh = _shape
	material_override = _paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Packet RDT1: builds the band, each step back a little weaker.
func take(b: PackedByteArray) -> void:
	if b.size() < HEAD or b.size() < HEAD + b.decode_u32(44) * 24:
		return
	seen = b.decode_u32(4)
	_shape.clear_surfaces()
	var mark := b.decode_u32(12)
	var look := Effect._picture(mark) if mark else null
	var count := b.decode_u32(44)
	if count < 2 or mark and not look:
		return
	if _blend != b[19]:
		_blend = b[19]
		_paint.shader = Room.shader(Room.LIGHT if _blend == 0x48 else Room.DARK if _blend == 0x42 else Room.CLEAR, true)
	_paint.set_shader_parameter("picture", look)
	_paint.set_shader_parameter("tint", Vector4(b.decode_float(24), b.decode_float(28), b.decode_float(32), b.decode_float(36)))
	var pieces := maxi(b.decode_u32(40), 1)
	var middle := Effect._place(b, HEAD)
	position = middle                                # the order of clear things goes by this
	var at := PackedVector3Array()
	var uv := PackedVector2Array()
	var colour := PackedColorArray()
	for i in count:
		var much := maxi(pieces - i, 0) * 160 / pieces / 128.0
		for side in 2:
			at.append(Effect._place(b, HEAD + i * 24 + side * 12) - middle)
			uv.append(Vector2(float(i) / pieces, side))
			colour.append(Color(b[16 + side * 4] / 255.0, b[17 + side * 4] / 255.0, b[18 + side * 4] / 255.0, much))
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = at
	all[Mesh.ARRAY_TEX_UV] = uv
	all[Mesh.ARRAY_COLOR] = colour
	_shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, all)
