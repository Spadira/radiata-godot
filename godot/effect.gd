extends MeshInstance3D
## The particles of one carrier (halo of a lamp, fire, dust, a spell) as the running game hands them over: packet RDP1 in tools/bridge.py.

const Glow := preload("res://glow.gd")  # for its layer
const SIZE := 52                     # bytes per element
const LINES := 448.0                 # of the game's picture: how large one of its points is

static var _keys := {}              # CRC-32 of a picture in the game -> its file in textures/
static var _pictures := {}  # picture in the game -> texture, null = not converted
static var _data: String  # folder of the converted data
static var _mods: Mods  # may replace pictures
static var unknown := {}  # pictures that are missing

var seen := 0  # the last picture of the game it was in
var count := 0  # particles in it
var _packet: PackedByteArray  # as it came
var _drawn := -1                     # picture and way of drawing the material is made for
var _shape := ArrayMesh.new()  # built anew for each picture
var _paint := ShaderMaterial.new()  # its material


## Reads the list of pictures, once for all.
static func open(data: String, mods: Mods) -> void:
	_keys.clear()
	_pictures.clear()
	unknown.clear()
	_data = data
	_mods = mods
	var index := data.path_join("effects.json")
	if FileAccess.file_exists(index):
		_keys = JSON.parse_string(FileAccess.get_file_as_string(index))


## The texture for a picture of the game; null and noted if it is not there.
static func _picture(mark: int) -> Texture2D:
	if not _pictures.has(mark):
		var key: String = _keys.get("%08x" % mark, "")
		_pictures[mark] = null
		if key:
			_pictures[mark] = PortPaints.of(_mods.texture_path(key, _data.path_join("textures").path_join(key + ".png")))
		if not _pictures[mark]:
			unknown["%08x" % mark] = true
	return _pictures[mark]


## A mesh of its own; throws no shadow.
func _init() -> void:
	mesh = _shape
	material_override = _paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## A packet for this carrier; too short ones are left out.
func take(b: PackedByteArray) -> void:
	if b.size() < 24 or b.size() < 24 + b.decode_u32(20) * (SIZE + (8 if b[16] == 6 else 0)):
		return
	_packet = b
	seen = b.decode_u32(4)
	layers = Glow.LAYER if glows() else 1


## Does the game draw it into the glow?
func glows() -> bool:
	return _packet[18] & 2 != 0


## Builds the pictures anew, turned to the camera.
func draw(eye: Vector3, target: Vector3, up: Vector3, half: Vector2) -> void:
	if not _packet:
		return
	var b := _packet
	var mark := b.decode_u32(12)
	var kind := b[16]
	var how := mark << 24 | b[17] << 8 | b[18]
	if how != _drawn:
		_drawn = how
		_paint.shader = Room.shader(Room.LIGHT if b[17] == 0x48 else Room.DARK if b[17] == 0x42 else Room.CLEAR, true)
		_paint.set_shader_parameter("lit", b[18] & 1 != 0)
		_paint.set_shader_parameter("foggy", b[18] & 1 != 0)
		_paint.set_shader_parameter("picture", _picture(mark) if mark else null)
	_shape.clear_surfaces()
	count = b.decode_u32(20)
	if mark and not _picture(mark):
		count = 0
	var f := (target - eye).normalized()
	if count == 0 or f.length() < 0.5:
		return
	var r := f.cross(up).normalized()
	var u := r.cross(f)
	var each := maxi(b[19], 1)
	var paired := kind == 2 or kind == 4           # two elements are the ends of one line or streak
	var middle := Vector3.ZERO
	for i in count:
		middle += _place(b, 24 + i * SIZE)
	middle /= count
	position = middle                                # the order of clear things goes by this
	var at := PackedVector3Array()
	var uv := PackedVector2Array()
	var colour := PackedColorArray()
	var glow := 1.0 if mark else 128.0 / 255.0       # without a picture 255 is full, with one 128
	for i in count:
		var o := 24 + i * SIZE
		var p := _place(b, o)
		var c := Color(b[o + 48] / 255.0 * glow, b[o + 49] / 255.0 * glow, b[o + 50] / 255.0 * glow, b[o + 51] / 128.0)
		var low := Vector2(b.decode_float(o + 16), b.decode_float(o + 20)) * 0.01
		var high := Vector2(b.decode_float(o + 24), b.decode_float(o + 28)) * 0.01
		var from := Vector2(b.decode_float(o + 32), b.decode_float(o + 36))
		var to := Vector2(b.decode_float(o + 40), b.decode_float(o + 44))
		var dot := (p - eye).dot(f) * half.y / LINES    # half a point of the game's picture, there
		p -= middle
		if paired:
			if i + 1 >= count or i % each == each - 1:
				continue                                 # the last one has no next
			var q := _place(b, o + SIZE) - middle
			var d := Color(b[o + 100] / 255.0 * glow, b[o + 101] / 255.0 * glow, b[o + 102] / 255.0 * glow, b[o + 103] / 128.0)
			var side := (q - p).cross(f).normalized() * (maxf(b.decode_float(o + 12) * 0.01, dot))
			_quad(at, p - side, p + side, q - side, q + side)
			uv.append_array([from, Vector2(to.x, from.y), Vector2(from.x, to.y), Vector2(to.x, from.y), to, Vector2(from.x, to.y)])
			colour.append_array([c, c, d, c, d, d])
			continue
		if not mark:
			low = Vector2(-dot, -dot)
			high = -low
		var turn := -b.decode_float(o + 12)           # the game turns the other way round (vector programs of kinds 3 and 6; seen on the title's leaves)
		var x := r * cos(turn) - u * sin(turn)
		var y := -r * sin(turn) - u * cos(turn)       # heights grow downwards in the game
		var near := y * low.y
		var far := y * high.y
		if kind == 6:                                    # leaves are tilted
			near += f * b.decode_float(24 + count * SIZE + i * 8) * 0.01
			far += f * b.decode_float(28 + count * SIZE + i * 8) * 0.01
		_quad(at, p + x * low.x + near, p + x * high.x + near, p + x * low.x + far, p + x * high.x + far)
		uv.append_array([from, Vector2(to.x, from.y), Vector2(from.x, to.y), Vector2(to.x, from.y), to, Vector2(from.x, to.y)])
		colour.append_array([c, c, c, c, c, c])
	if at.is_empty():
		return
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = at
	all[Mesh.ARRAY_TEX_UV] = uv
	all[Mesh.ARRAY_COLOR] = colour
	_shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)


## Two triangles for the corners a b c d.
static func _quad(at: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	at.append_array([a, b, c, b, d, c])


## Three numbers of the game (cm, downwards) as a place here.
static func _place(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), -b.decode_float(o + 4), -b.decode_float(o + 8)) * 0.01
