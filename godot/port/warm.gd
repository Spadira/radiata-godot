class_name PortWarm
extends SubViewport
## The graphics card translates each shader when it is first drawn with, and the picture stands still for that long. So everything a room or a fight can bring is drawn once,
## a few points large and out of sight, while the title stands or the first room begins: one kind in each picture.

const LOOKS := 2                   # pictures each kind is drawn in

static var done := false  # once for the whole program
static var took := []              # ms from one picture to the next while it works, for speed_check.gd
static var working := false  # just now
static var share := 0.0             # of all kinds drawn already, 0 to 1

var _kinds: Array[Callable] = []  # makers of what is still to be drawn
var _now: Node  # what is drawn
var _left := 0  # pictures it stays
var _all := 1  # how many kinds there were
var _last := Time.get_ticks_usec()  # when the last picture was, microseconds


## Starts it once for the whole program; not without a picture.
static func begin() -> void:
	if done or DisplayServer.get_name() == "headless":
		return
	done = true
	working = true
	PortPaints.lay_out()
	var w := PortWarm.new()
	(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(w)


## A hidden picture of 16 x 16 with a camera; the smallest that makes the graphics card translate a shader.
func _init() -> void:
	size = Vector2i(16, 16)
	own_world_3d = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var eye := Camera3D.new()
	eye.position.z = 2
	add_child(eye)


## Lists everything: each shader of rooms and figures from both sides, shadows, particles, flat pictures, the blurs, the zoom into a fight, the soft glow.
func _ready() -> void:
	get_child(0).make_current()
	for base: Shader in [Room.SOLID, Room.CLEAR, Room.LIGHT, Room.DARK, Room.LIFT]:
		for two in [false, true]:
			var s := Room.shader(base, two)
			_kinds.append(_leaf.bind(s, false))
			if base == Room.SOLID or base == Room.CLEAR:
				_kinds.append(_leaf.bind(s, true))
	for two in [false, true]:                            # what fades, of rooms and of figures
		for bones in [false, true]:
			_kinds.append(_leaf.bind(Room.fading(Room.shader(Room.SOLID, two)), bones))
			_kinds.append(_leaf.bind(Room.deep(Room.shader(Room.CLEAR, two)), bones))
	for base: Shader in [Room.CLEAR, Room.LIGHT, Room.DARK]:         # opacity above 1: signs, marks, missiles
		for two in [false, true]:
			_kinds.append(_leaf.bind(Room.over(Room.shader(base, two)), false))
	for front in [false, true]:                          # what shows the picture behind it: the chameleon and the ray
		_kinds.append(_leaf.bind(Room.glassy(front), true))
	_kinds.append(_leaf.bind(Room.SOLID, false, true))   # Godot has a shader of its own for shapes, and another one when there are no bones
	_kinds.append(_leaf.bind(preload("res://shade.gdshader"), false))
	for way: int in PortParticles.BLENDS:                # fires, sparks and spells
		_kinds.append(_leaf.bind(PortParticles.BLENDS[way], false))
		_kinds.append(_leaf.bind(PortParticles.over_shader(way), false))
	for over: bool in [false, true]:                     # sparks in a live portrait, and the sheet it is drawn on
		_kinds.append(_leaf.bind(PortParticles.on_nothing(over), false))
	_kinds.append(_sheet.bind(PortBusts.over_nothing()))
	_kinds.append(_leaf.bind(PortLens.shader(), false))  # the blur by distance of scenes
	_kinds.append(_leaf.bind(PortWarp.shader(), false))  # hot air
	_kinds.append(_flat_one)
	_kinds.append(_bright_one)
	_kinds.append(PortGlow.trial)                        # the whole chain: the spark of the first blow that lands was the first thing that glows in most games
	_kinds.append(_sheet.bind(PortLensFlare.looks()))    # the sun
	_kinds.append(_sheet.bind(PortKeptPicture.shader()))
	_kinds.append(_sheet.bind(PortFightZoom.shader()))   # the picture that grows while a fight begins
	_kinds.append(func() -> Node:                        # what somebody blind sees
		var b := PortBlindSight.new()
		b.visible = true
		return b)
	_kinds.append(func() -> Node:
		var r := ColorRect.new()
		r.material = PortResultPage.soft()
		r.size = Vector2(16, 16)
		return r)
	_all = _kinds.size()


## One leaf with this shader; bones = it hangs on a skeleton and has a second face, as figures do; shape = it has a second shape without a skeleton, as some things of rooms do (PortRoomShapes).
func _leaf(shader: Shader, bones: bool, shape := false) -> Node:
	var o := MeshInstance3D.new()
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, -1, 0), Vector3(1, 1, 0), Vector3(1, -1, 0)])
	all[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	all[Mesh.ARRAY_COLOR] = PackedColorArray([Color.GRAY, Color.GRAY, Color.GRAY])
	all[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ONE, Vector2.RIGHT])
	var m := ArrayMesh.new()
	var faces := []
	if bones:
		all[Mesh.ARRAY_BONES] = PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
		all[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array([1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0])
	if bones or shape:
		m.add_blend_shape("other")
		var face := []
		face.resize(Mesh.ARRAY_MAX)
		face[Mesh.ARRAY_VERTEX] = all[Mesh.ARRAY_VERTEX]
		face[Mesh.ARRAY_NORMAL] = all[Mesh.ARRAY_NORMAL]
		faces = [face]
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all, faces)
	o.mesh = m
	var look := ShaderMaterial.new()
	look.shader = shader
	o.material_override = look
	if shape:
		o.set_blend_shape_value(0, 0.5)
	if not bones:
		return o
	var s := Skeleton3D.new()
	s.add_bone("one")
	s.add_child(o)
	o.skeleton = NodePath("..")
	o.skin = s.create_skin_from_rest_transforms()
	o.set_blend_shape_value(0, 0.5)
	return s


## A flat sheet over the whole small picture with this shader.
func _sheet(shader: Shader) -> Node:
	var r := ColorRect.new()
	var look := ShaderMaterial.new()
	look.shader = shader
	r.material = look
	r.size = Vector2(16, 16)
	return r


## Bars, letters and papers.
func _flat_one() -> Node:
	var f := PortFlat.new()
	f.set_anchors_preset(Control.PRESET_TOP_LEFT)
	f.size = Vector2(16, 16)
	f.draw.connect(func() -> void: f.draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(16, 0), Vector2(16, 16)]), Color.WHITE))
	return f


## The same for sprites that are added to the picture of a scene.
func _bright_one() -> Node:
	var f := _flat_one() as PortFlat
	f.material = PortLayers.bright(f)
	return f


## One kind after another, each for a few pictures; then it removes itself.
func _process(_delta: float) -> void:
	took.append((Time.get_ticks_usec() - _last) / 1000.0)
	_last = Time.get_ticks_usec()
	_left -= 1
	if _left > 0:
		return
	if _now:
		_now.queue_free()
		_now = null
	if not _kinds:
		working = false
		queue_free()
		return
	share = 1.0 - float(_kinds.size()) / _all
	_now = _kinds.pop_front().call()
	add_child(_now)
	_left = LOOKS
