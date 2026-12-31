extends Control
## Text, bars and menu pictures, flat over everything else, as the game draws them (docs/bridge.md, "Text and menus"). Packets RDI1 (pictures) and RDX1 (what is drawn) in tools/bridge.py.

const SIZE := Vector2(576, 416)               # the game's picture
const PART := 16000                           # bytes in a piece
const KEPT := 48                              # pictures remembered

var unknown := 0                              # pieces whose picture has not come yet
var pieces := 0  # in the last picture
var _held := 0  # pictures the last one has stayed because the new one is not complete
var _seen := -1  # number of the picture that is coming in
var _waiting := PackedByteArray()             # packets of the picture that is just coming in
var _pictures := {}                           # checksum -> [texture with the numbers, texture with the colours, the bytes, last drawn with this picture of the game]
var _parts := {}                              # checksum and that of the picture it changes -> {offset: bytes}, until it is complete
var _looks := {}                              # checksum, format, colours, smooth -> material
var _items: Array[RID] = []  # what is drawn on
var _shader := Shader.new()  # finds the colour of a number, as the console does
var _light := Shader.new()                    # the same, added to what is behind (PS2 blend 48)


## The shader reads pictures of 4 and 8 bits with their list of colours; 128 is full brightness.
func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shader.code = "shader_type canvas_item; render_mode unshaded;
uniform sampler2D numbers : filter_nearest; uniform sampler2D colours : filter_nearest; uniform int kind; uniform int row; uniform bool smooth_; uniform bool plain; uniform bool solid;
varying vec4 tone;
vec4 at(ivec2 p) {
	int n = int(texelFetch(numbers, clamp(p, ivec2(0), textureSize(numbers, 0) - 1), 0).r * 255.0 + 0.5);
	n = kind == 36 ? (n & 15) + row * 16 : kind == 44 ? (n >> 4) + row * 16 : n;
	return texelFetch(colours, ivec2(min(n, textureSize(colours, 0).x - 1), 0), 0) * vec4(1.0, 1.0, 1.0, 255.0 / 128.0);
}
void vertex() { tone = COLOR * (255.0 / 128.0); }
void fragment() {
	vec4 c = plain ? vec4(128.0 / 255.0, 128.0 / 255.0, 128.0 / 255.0, 1.0) : vec4(0.0);
	if (!plain && smooth_) {
		vec2 p = UV - 0.5; ivec2 i = ivec2(floor(p)); vec2 f = p - floor(p);
		c = mix(mix(at(i), at(i + ivec2(1, 0)), f.x), mix(at(i + ivec2(0, 1)), at(i + ivec2(1, 1)), f.x), f.y);
	} else if (!plain) c = at(ivec2(floor(UV)));
	COLOR = clamp(c * tone, 0.0, 1.0);
	if (solid) COLOR.a = 1.0;
}"
	_light.code = _shader.code.replace("unshaded;", "unshaded, blend_add;")


## Gives back what was drawn on.
func _exit_tree() -> void:
	for i in _items:
		RenderingServer.free_rid(i)
	_items.clear()


## A piece of a picture.
func image(b: PackedByteArray) -> void:
	var sum := b.decode_u32(8)
	if _pictures.has(sum) or b.size() < 41:
		return
	var base := b.decode_u32(32)
	if base and not _pictures.has(base):              # the whole one comes within a second
		return
	var key := "%x %x" % [sum, base]
	var parts: Dictionary = _parts.get_or_add(key, {})
	parts[b.decode_u32(28)] = b.slice(40)
	if parts.size() < b.decode_u32(36):
		return
	var all := PackedByteArray()
	if base:
		var old: PackedByteArray = _pictures[base][2]
		for at: int in range(0, old.size(), PART):
			all.append_array(parts.get(at, old.slice(at, at + PART)))
	else:
		while parts.has(all.size()) and parts[all.size()]:
			all.append_array(parts[all.size()])
	var colours := b.decode_u32(12)
	var wide := b.decode_u32(16)
	var high := b.decode_u32(20)
	if all.size() != b.decode_u32(24) or all.size() != colours * 4 + wide * high or not colours or not wide or not high:
		return
	_parts.clear()                                  # what is still incomplete by now is out of date or comes again
	if _pictures.size() >= KEPT:
		var old: int = _pictures.keys()[0]
		for k: int in _pictures:
			if _pictures[k][3] < _pictures[old][3]:          # the one that has not been drawn for longest
				old = k
		_pictures.erase(old)
		for k: String in _looks.keys():
			if k.begins_with("%x " % old):
				_looks.erase(k)
	_pictures[sum] = [ImageTexture.create_from_image(Image.create_from_data(wide, high, false, Image.FORMAT_R8, all.slice(colours * 4))),
			ImageTexture.create_from_image(Image.create_from_data(colours, 1, false, Image.FORMAT_RGBA8, all.slice(0, colours * 4))), all, _seen]


## Packet RDX1: what is drawn. Belongs to one picture together with those that came before it.
func take(b: PackedByteArray) -> void:
	if b.decode_u32(4) != _seen:
		_waiting.clear()
		_seen = b.decode_u32(4)
	_waiting.append_array(b.slice(12))


## Material for a picture drawn this way. kind: format, 0 = without a picture; blend: 0 solid, 48h added.
func _look(sum: int, kind: int, row: int, smooth: bool, blend: int) -> ShaderMaterial:
	var k := "%x %d %d %s %d" % [sum, kind, row, smooth, blend]
	if not _looks.has(k):
		var m := ShaderMaterial.new()
		m.shader = _light if blend == 0x48 else _shader
		m.set_shader_parameter("solid", blend == 0)
		m.set_shader_parameter("plain", kind == 0)
		m.set_shader_parameter("kind", kind)
		m.set_shader_parameter("row", row)
		m.set_shader_parameter("smooth_", smooth)
		if kind:
			m.set_shader_parameter("numbers", _pictures[sum][0])
			m.set_shader_parameter("colours", _pictures[sum][1])
		_looks[k] = m
	return _looks[k]


## Is a picture missing for what is to be drawn?
func _lacks() -> bool:
	var at := 0
	while at + 12 <= _waiting.size():
		if _waiting[at + 4] and _waiting.decode_u32(at) and not _pictures.has(_waiting.decode_u32(at)):
			return true
		at += 12 + _waiting.decode_u32(at + 8) * 20
	return false


## With every picture; only what came for this one is shown.
func show_with(picture: int) -> void:
	if _seen == picture and _held < 10 and _lacks():             # a new picture takes some 5 pictures of the game to come: what was there stays that long, so nothing blinks
		_held += 1
		return
	_held = 0
	for i in _items:
		RenderingServer.canvas_item_clear(i)
	pieces = 0
	if _seen != picture:
		return
	var scale_ := size / SIZE
	var at := 0
	while at + 12 <= _waiting.size():
		var sum := _waiting.decode_u32(at)
		var kind := _waiting[at + 4]
		var row := _waiting[at + 5]
		var blend := _waiting[at + 6]
		var smooth := _waiting[at + 7] != 0
		var n := _waiting.decode_u32(at + 8)
		at += 12
		if at + n * 20 > _waiting.size():
			break
		if kind and not _pictures.has(sum):
			unknown += 1
			at += n * 20
			continue
		if kind:
			_pictures[sum][3] = picture
		var points := PackedVector2Array()
		var places := PackedVector2Array()
		var colours := PackedColorArray()
		var order := PackedInt32Array()
		points.resize(n)
		places.resize(n)
		colours.resize(n)
		order.resize(n)
		for i in n:
			points[i] = Vector2(_waiting.decode_float(at), _waiting.decode_float(at + 4)) * scale_
			places[i] = Vector2(_waiting.decode_float(at + 8), _waiting.decode_float(at + 12))
			colours[i] = Color8(_waiting[at + 16], _waiting[at + 17], _waiting[at + 18], _waiting[at + 19])
			order[i] = i
			at += 20
		if pieces == _items.size():
			_items.append(RenderingServer.canvas_item_create())
			RenderingServer.canvas_item_set_parent(_items[-1], get_canvas_item())
			RenderingServer.canvas_item_set_draw_index(_items[-1], pieces)
		RenderingServer.canvas_item_set_material(_items[pieces], _look(sum, kind, row, smooth, blend).get_rid())
		RenderingServer.canvas_item_add_triangle_array(_items[pieces], order, points, colours, places)
		pieces += 1
