extends Control
## What has a camera of its own, over the finished picture of the room: the black bars of a cutscene and the large figures of those who speak (docs/bridge.md,
## "Views of their own"). Packet RDV1 in tools/bridge.py. The figures stand in the same world as everybody else, on a layer only their own camera sees.

const FIRST_LAYER := 8                        # 1 = the room, 2 = what glows, 19 what glow.gd measures, from 20 on the shadows
const MOST := 4  # views at once

var scene: SubViewport                        # whose world the figures stand in
var shown := 0  # views in this picture
var _views: Array[Dictionary] = []            # {frame, eye, sheet}
var _now := {}                                # address of the view in the game -> its packet
var _seen := -1  # picture that is coming in
var _away := {}                               # figures that are in a view: address -> [figure, layer]


## Over the whole picture.
func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Packet RDV1: one view of this picture.
func take(b: PackedByteArray) -> void:
	if b.decode_u32(4) != _seen:
		_seen = b.decode_u32(4)
		_now.clear()
	if b.size() >= 100 + b.decode_u32(96) * 4:
		_now[b.decode_u32(8)] = b


## With every picture; people: Bridge.people.
func show_with(picture: int, people: Dictionary) -> void:
	var all: Array = _now.values() if _seen == picture else []
	all.sort_custom(func(a: PackedByteArray, b: PackedByteArray) -> bool: return a.decode_float(76) < b.decode_float(76))       # what is nearer lies on top
	shown = mini(all.size(), MOST)
	var here := {}
	for i in shown:
		if i == _views.size():
			_views.append(_view(i))
		_aim(_views[i], all[i])
		for k in all[i].decode_u32(96):
			var whose: int = all[i].decode_u32(100 + k * 4)
			if people.has(whose):
				here[whose] = [people[whose]["who"], 1 << (FIRST_LAYER + i)]
	for i in _views.size():
		_views[i]["frame"].render_target_update_mode = SubViewport.UPDATE_ALWAYS if i < shown else SubViewport.UPDATE_DISABLED
		_views[i]["sheet"].visible = i < shown
	for k: int in _away:
		if not here.has(k) and is_instance_valid(_away[k][0]):
			_away[k][0].on_layer(1)
	for k: int in here:
		if not _away.has(k) or not is_same(_away[k][0], here[k][0]) or _away[k][1] != here[k][1]:
			here[k][0].on_layer(here[k][1])
	_away = here


## A new view: its own camera, and a sheet that lays what it sees over the picture.
func _view(i: int) -> Dictionary:
	var frame := SubViewport.new()
	frame.world_3d = scene.find_world_3d()
	frame.transparent_bg = true
	frame.msaa_3d = get_viewport().msaa_3d
	add_child(frame)
	var eye := Camera3D.new()
	eye.cull_mask = 1 << (FIRST_LAYER + i)
	frame.add_child(eye)
	var sheet := TextureRect.new()
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sheet.texture = frame.get_texture()
	var paint := ShaderMaterial.new()                                      # drawn over nothing, a colour is already multiplied with its opacity
	paint.shader = Shader.new()
	paint.shader.code = "shader_type canvas_item; render_mode unshaded, blend_premul_alpha; uniform vec4 part = vec4(0.0, 0.0, 1.0, 1.0);
void fragment() { COLOR = texture(TEXTURE, UV) * step(part.x, UV.x) * step(part.y, UV.y) * step(UV.x, part.z) * step(UV.y, part.w); }"
	sheet.material = paint
	add_child(sheet)
	return {"frame": frame, "eye": eye, "sheet": sheet}


## Camera, part of the picture and edges as the packet says.
func _aim(view: Dictionary, b: PackedByteArray) -> void:
	var eye: Camera3D = view["eye"]
	eye.global_transform = Person.matrix(b.slice(12, 60).to_float32_array(), 0).affine_inverse()
	view["sheet"].material.set_shader_parameter("part", Vector4(b.decode_float(80) / 576.0, b.decode_float(84) / 416.0, b.decode_float(88) / 576.0, b.decode_float(92) / 416.0))
	var edge := Vector4(b.decode_float(60), b.decode_float(64), b.decode_float(68), b.decode_float(72))        # left, top, right, bottom at distance 1, downwards
	var wide := Vector2(edge.z - edge.x, edge.w - edge.y)
	if not wide.is_finite() or wide.x < 0.01 or wide.y < 0.01:
		return
	var tall := maxf(size.y, size.x * wide.y / wide.x)                    # the shape of the game's own picture; the sheet stretches it over the window, as with the text
	var now := Vector2i(roundi(tall * wide.x / wide.y), roundi(tall)).clamp(Vector2i(2, 2), Vector2i(8192, 8192))
	if view["frame"].size != now:
		view["frame"].size = now
	eye.set_frustum(wide.y * 0.05, Vector2(edge.x + edge.z, -edge.y - edge.w) * 0.5 * 0.05, 0.05, 100.0)
