class_name PortLensFlare
extends CanvasLayer
## A lamp in the lens: discs, rings and rays on the line from the sun to the middle of the picture, rooms 186 and 187 (data/flares.json of tools/export_flares.py). flare.gd draws it (Flare_Draw
## 001dbbe0 of the game); here are its numbers and how much of the light is covered.

const Flare := preload("res://flare.gd")
const LOOK := 16                   # dots each way that are looked at round the light (FlareTest_Draw 001d93f0)
const KINDS := {0: 3, 1: 1, 2: 0, 3: 2}      # kind in the file -> as flare.gd counts them

const LOOKS := """
shader_type canvas_item;
render_mode unshaded, blend_add;
uniform sampler2D cover : filter_linear;       // what stands before the light, seen where its alpha is 1
uniform float strength;                        // if nothing is covered

void vertex() {
	float seen = 0.0;
	for (int i = 0; i < 64; i++) {             // each of them lies between four dots
		seen += 1.0 - textureLod(cover, (vec2(float(i % 8), float(i / 8)) + 0.5) / 8.0, 0.0).a;
	}
	seen /= 64.0;
	VERTEX -= UV * (1.0 - (1.0 + strength * seen) / (1.0 + strength));       // rays get shorter with it
	COLOR.a *= seen;
}
"""

static var _looks: Shader = null
static var _all: Variant = null    # the file, once read

var _draws := Flare.new()
var _head := {}                    # the room's row
var _parts := PackedByteArray()    # its elements as flare.gd takes them
var _view := SubViewport.new()     # the small picture of what stands before the light
var _eye := Camera3D.new()


## The flare of a room, null = it has none.
static func open(data: String, id: String) -> PortLensFlare:
	if _all == null:
		var path := data.path_join("flares.json")
		_all = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	if not _all.has(id):
		return null
	var f := PortLensFlare.new()
	f.layer = 0                                              # over the glow, under everything that is written
	f._head = _all[id]
	for e: Array in f._head["elements"]:
		f._parts.append_array(_part(e))
	f.add_child(f._draws)
	f._view.size = Vector2i(LOOK, LOOK)
	f._view.transparent_bg = true
	f._view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	f._view.add_child(f._eye)
	var m := ShaderMaterial.new()
	m.shader = looks()
	m.set_shader_parameter("cover", f._view.get_texture())
	f._draws.material = m
	f.add_child(f._view)
	return f


## The shader of all flares, made once.
static func looks() -> Shader:
	if not _looks:
		_looks = Shader.new()
		_looks.code = LOOKS
	return _looks


## One element: kind, place on the line, number of rays, its numbers from how solid it is on, then the rays.
static func _part(e: Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(60)
	var kind := int(e[0])
	b.encode_u32(0, KINDS[kind])
	b.encode_float(4, e[1])
	b.encode_float(12, e[2])
	var whole: int = [4, 5, 1, 4][kind]                      # so many of them are colours or counts
	var rest := e.slice(3)
	if kind == 2:                                            # the number of corners stands last in the game's object
		rest = [e[3], e[5], e[6], e[4]]
	for k in rest.size():
		if k < whole or kind == 2 and k == 3:
			b.encode_u32(16 + 4 * k, int(rest[k]))
		else:
			b.encode_float(16 + 4 * k, rest[k])
	if kind == 3:
		b.encode_u32(8, int(e[5]))
		b.append_array(_rays(e))
	return b


## How far a new ray is from another one. More than half a turn is counted the short way round only when the new one is the smaller angle. That is a slip of
## the original: two rays on both sides of 0 may lie close together.
static func _between(there: float, new: float) -> float:
	var d := there - new
	return absf(d - TAU if d > PI else d)


## Rays at random, kept apart (FlareRays_Make 001d9f30): for each its angle, eight lengths and eight radii of the notches.
static func _rays(e: Array) -> PackedByteArray:
	var out := PackedByteArray()
	var points := int(e[6])
	var angles: Array[float] = []
	var apart := PI / 2
	for i in int(e[5]):
		var angle := 0.0
		var free := false
		while not free:
			for n in 10:
				angle = TAU * randf()
				free = angles.all(func(a: float) -> bool: return _between(a, angle) >= apart)
				if free:
					break
			if not free:                                         # no room after ten tries: half as far is enough from now on
				apart *= 0.5
		angles.append(angle - 0.5 * e[13] * points)
		var ray := PackedFloat32Array()
		ray.resize(17)
		ray[0] = angles[-1]
		var length := randf_range(e[7], e[8])
		var notch := randf_range(e[10], e[11])
		for k in mini(points, 8):
			ray[1 + k] = length + e[9] * randf()
			ray[9 + k] = notch + e[12] * randf()
		out.append_array(ray.to_byte_array())
	return out


## With every picture, after the camera has its place. sharp: distance that is sharp, in centimetres; the line ends there, straight ahead. In a wide picture everything keeps its height and stays round.
func show_with(camera: Camera3D, sharp: float) -> void:
	var size := camera.get_viewport().get_visible_rect().size
	var half := Vector2(1, size.y / size.x) * tan(deg_to_rad(camera.fov) / 2)      # of the picture at distance 1; the angle is that of its width
	var usual := half.y * 576 / 416                          # the same for the picture of the game
	half.y /= PortFraming.tall(camera)                       # and what is seen of it
	var p: Array = _head["place"]
	var light := Vector3(p[0], -p[1], -p[2]) * 0.01
	var before := camera.global_transform.affine_inverse() * light
	var at := Vector2(before.x, before.y) / (-before.z * half) if before.z < 0 else Vector2.INF
	visible = at.abs().x < 2 and at.abs().y < 2             # further outside it has no strength left
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	if not visible:
		return
	_look(camera, light, half)
	var b := PackedByteArray()
	b.resize(64)
	b.encode_float(12, p[0])
	b.encode_float(16, p[1])
	b.encode_float(20, p[2])
	b.encode_float(24, _head["strength"])
	b.encode_u32(28, int(_head["colour"]))
	b.encode_float(32, 1)                                     # the shader takes off what is covered
	b.encode_float(36, 288 / usual / 512)                    # distance of a picture 576 wide, by 512
	b.encode_float(40, 0)                                    # the turn of the camera round its own line; no script turns it in these two rooms
	b.encode_float(44, 576.0 / 640 * usual / half.x)
	b.encode_float(48, 416.0 / 448)
	b.encode_float(52, sharp)
	b.encode_u32(56, int(_head["brightens"]))
	b.encode_u32(60, _head["elements"].size())
	b.append_array(_parts)
	_draws.take(b)
	var g := camera.global_transform
	_draws.show_with(0, g.origin, g.origin - g.basis.z, g.basis.y, half)


## Lets the small camera look at the light alone: 16 dots of the game's picture each way, and only what is nearer. What is seen through counts as cover here, in the game only if it is written into the depths.
func _look(camera: Camera3D, light: Vector3, half: Vector2) -> void:
	_eye.global_transform = camera.global_transform.looking_at(light, camera.global_basis.y)
	_eye.cull_mask = camera.cull_mask & ~PortFraming.LAYER
	_eye.fov = rad_to_deg(2 * atan(half.y * LOOK / 416))
	_eye.near = camera.near
	_eye.far = camera.global_position.distance_to(light) * 0.999
