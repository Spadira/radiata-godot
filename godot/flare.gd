extends Node2D
## Lens flare, as the game draws it (f_001dbbe0 in radiata-decomp): discs, rings and a star on the line from the light through the middle of the picture,
## added to it. Every size and colour comes from the running game, packet RDL1 in tools/bridge.py. Counted in points of the game's picture, 576 x 416.

const WIDE := Vector2(576, 416)  # the game's picture
const MOST := 4095.0  # last point the drawing unit can number; the middle of the picture is point 2048

var _b := PackedByteArray()  # packet of this picture, empty = none
var _eye := Transform3D.IDENTITY  # camera
var _half := Vector2.ONE  # of the picture, at distance 1
var _at := PackedVector2Array()  # corners of all triangles
var _paint := PackedColorArray()  # their colours
var _tri := PackedInt32Array()  # corners of each triangle
var _from := PackedVector2Array()  # way of each corner from the middle of its rays; none for the other parts, whose size does not hang on the strength
var _sum := Vector2.ONE              # a circle's width and height
var _tint := Color.WHITE  # colour of the light


## It is added to the picture.
func _init() -> void:
	material = CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD


## Packet RDL1.
func take(b: PackedByteArray) -> void:
	_b = b


## With every picture; only what came for this one is shown.
func show_with(picture: int, eye: Vector3, target: Vector3, up: Vector3, half: Vector2) -> void:
	if _b and (_b.decode_u32(4) != picture or eye.distance_to(target) < 0.01):
		_b = PackedByteArray()
	if _b:
		_eye = Transform3D.IDENTITY.translated(eye).looking_at(target, up)
		_half = half
	if _b or _tri:
		queue_redraw()


## Where a place in the room lies in the game's picture, in points.
func _spot(p: Vector3) -> Vector2:
	var q := p * _eye
	return (Vector2(q.x, -q.y) / (-q.z * _half) + Vector2.ONE) * WIDE / 2


## Strength by how straight one looks at the light, fading when it leaves the picture; then part after part along the line.
func _draw() -> void:
	_tri.clear()
	_at.clear()
	_paint.clear()
	_from.clear()
	if not _b:
		return
	var light := Vector3(_b.decode_float(12), -_b.decode_float(16), -_b.decode_float(20)) * 0.01
	var to := (light - _eye.origin).normalized()
	var facing := to.dot(-_eye.basis.z)
	if facing <= 0:
		return
	var seen := _b.decode_float(32)
	var strength := pow(facing * facing * _b.decode_float(24), 2)
	var p := _spot(light)
	var out := (-p).max(p - WIDE).max(Vector2.ZERO)                   # fades when the light leaves the picture
	strength = (strength - 0.004 * (out.x + out.y)) * seen
	if strength <= 0:
		return
	if material is ShaderMaterial:                                    # the port: there the shader finds out how much is covered
		(material as ShaderMaterial).set_shader_parameter("strength", strength)
	_tint = _color(28)
	var size := get_viewport_rect().size
	if _b.decode_u32(56):                                             # looking right into it: the whole picture
		draw_rect(Rect2(Vector2.ZERO, size), Color(_tint, clampf((pow(facing, 16) - 0.5) * seen, 0, 1)))
	var scale_ := _b.decode_float(36)
	var turn := _b.decode_float(40)
	_sum = Vector2(_b.decode_float(44), _b.decode_float(48))
	var way := _eye.origin - _eye.basis.z * _b.decode_float(52) * 0.01 - light
	var o := 64
	for i in _b.decode_u32(60):
		if o + 60 > _b.size():
			break
		var kind := _b.decode_u32(o)
		var along := light + way * _b.decode_float(o + 4)
		var rays := _b.decode_u32(o + 8)
		if o + 60 + rays * 68 > _b.size():
			break
		if (along * _eye).z < 0:
			_part(kind, rays, o + 12, _spot(along), scale_, turn, strength)
		o += 60 + rays * 68
	if _tri:
		for i in _at.size():
			_at[i] = _at[i] / WIDE * size
			_from[i] = _from[i] / WIDE * size
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _tri, _at, _paint, _from)


## Three bytes of the packet as a colour.
func _color(at: int, tint := Color.WHITE) -> Color:
	return Color(_b[at] / 255.0, _b[at + 1] / 255.0, _b[at + 2] / 255.0) * tint


## at: the part from its +10 on.
func _part(kind: int, rays: int, at: int, p: Vector2, s: float, turn: float, strength: float) -> void:
	var f := func(k: int) -> float: return _b.decode_float(at + k - 16)
	var c := func(k: int, tinted := true) -> Color: return _color(at + k - 16, _tint if tinted else Color.WHITE)
	var a := clampf(strength * f.call(0x10), 0, 1)
	var far := 0.0                                                    # how far it reaches from its middle; counted without the shape of a circle, as the game does
	match kind:
		0: far = f.call(0x18) + f.call(0x1c)
		1: far = f.call(0x28) + f.call(0x2c) + f.call(0x30) + f.call(0x34) + f.call(0x38)
		2:                                                            # the longest ray or notch, shorter in weak light (FlareRays_Make)
			for i in rays:
				for j in mini(_b.decode_u32(at + 0x10), 8):
					far = maxf(far, maxf(_b.decode_float(at + 52 + 68 * i + 4 * j), _b.decode_float(at + 84 + 68 * i + 4 * j)))
			far *= 0.5 + 0.5 * strength
		3: far = f.call(0x24) + f.call(0x28) + f.call(0x2c)
	var q := p - WIDE / 2 + Vector2(2048, 2048)
	if minf(q.x, q.y) - far * s < 0 or maxf(q.x, q.y) + far * s > MOST:       # it is left out as a whole, not cut (FlareDisc_Draw and the ones beside it)
		return
	match kind:
		0:                                                                # disc with a soft rim; few corners make it a pentagon
			var n := int(_b.decode_u32(at + 0x10)) + 1
			var inner: float = f.call(0x18) * s
			_ring(p, 0, inner, Color(c.call(0x14), a), Color(c.call(0x14), a), n, PI / 2 + turn)
			_ring(p, inner, inner + f.call(0x1c) * s, Color(c.call(0x14), a), Color(c.call(0x14), 0), n, PI / 2 + turn)
		1:                                                                # four bands, soft inside and outside
			var r: float = f.call(0x28)
			var whole := 0.0
			for k in 5:
				whole += f.call(0x28 + 4 * k)
			for k in 4:
				var next: float = r + f.call(0x2c + 4 * k)
				_ring(p, r * s, next * s, Color(c.call(0x14 + 4 * k), 0.0 if k == 0 else a), Color(c.call(0x18 + 4 * k), 0.0 if k == 3 else a), mini(int(0.2 * whole * s) + 9, 48), turn)
				r = next
		2:
			s *= 0.5 + 0.5 * strength
			var step: float = f.call(0x3c) / 2
			for i in rays:
				var ray := at + 48 + 68 * i
				var t := turn + _b.decode_float(ray)
				var r := s * _b.decode_float(ray + 36)
				for j in mini(_b.decode_u32(at + 0x10), 8):
					var k := _at.size()
					var next := s * _b.decode_float(ray + 36 + 4 * j)
					_at.append_array([p, _round(p, r, t), _round(p, next, t + 2 * step), _round(p, s * _b.decode_float(ray + 4 + 4 * j), t + step)])
					for corner in 4:
						_from.append(_at[k + corner] - p)
					_paint.append_array([Color(c.call(0x18), a), Color(c.call(0x14), a), Color(c.call(0x14), a), Color(c.call(0x14), 0)])
					_tri.append_array([k, k + 1, k + 2, k + 1, k + 2, k + 3])
					t += 2 * step
					r = next
		3:                                                                # disc in three zones
			var inner: float = f.call(0x24) * s
			var mid: float = inner + f.call(0x28) * s
			var n := mini(int(0.2 * mid) + 9, 48)
			_ring(p, 0, inner, Color(c.call(0x14), a), Color(c.call(0x18), a), n, turn)
			_ring(p, inner, mid, Color(c.call(0x18, false), a), Color(c.call(0x1c, false), a), n, turn)
			_ring(p, mid, mid + f.call(0x2c) * s, Color(c.call(0x1c), a), Color(c.call(0x20), 0), n, turn)


## A point on a circle round p; r: radius, t: angle.
func _round(p: Vector2, r: float, t: float) -> Vector2:
	return p + Vector2(cos(t), sin(t)) * _sum * r


## A ring of n corners, from one radius and colour to the other.
func _ring(p: Vector2, r: float, r2: float, inside: Color, outside: Color, n: int, turn: float) -> void:
	for i in n:
		var t := turn + TAU * i / maxi(n - 1, 1)
		var k := _at.size()
		_at.append_array([_round(p, r, t), _round(p, r2, t)])
		_paint.append_array([inside, outside])
		_from.append_array([Vector2.ZERO, Vector2.ZERO])
		if i:
			_tri.append_array([k - 2, k - 1, k, k - 1, k, k + 1])
