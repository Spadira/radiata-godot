class_name PortGlow
extends CanvasLayer
## The soft glow of what is marked for it: fires, lava, magic circles, lamps (BrightGlow_Draw 001e0210). The picture is taken small, only where something marked is seen, less a grey, doubled;
## then halved again and again, and all of it added to the picture. Marked things stand on a layer of their own (the bridge's glow.gd); two small views show the room with and without them, and
## where these differ something marked is seen. Both sleep while nothing marked is before the camera.

const LAYER := 2                   # what is marked stands on this drawing layer, all else on 1
const SIDE := 256                  # points of the small picture
const COPIES := 4                  # each half as large as the one before
const ADDED := [[], [2], [2, 3], [1, 2, 3, 4]]      # level 1 to 4 of the room: which copies are added, 1 = half as large as the small picture (table 328d80; it stops at the number of the level)
const STRENGTH := 0.3              # of nearly every room; by the hour in 9 and 1f8 (air.gd)
const USUAL := [STRENGTH, 0.5, [0x8c, 0x8c, 0x8c], 4, 1]       # what a room says of it: strength; so much more each smaller copy counts than the one before; taken off each colour, so only what is brighter glows; level; on. 21 rooms say something else (surface_more.gd), above all the sewers 1d6 to 1e8

static var _shaders := {}          # the text of a step -> its shader: one for all, or each chain stops the picture for its own
static var here: PortGlow          # the one of the field; null = there is none, nothing glows

var strength := STRENGTH           # 0 = no glow
var _with := SubViewport.new()     # the room with what is marked
var _without := SubViewport.new()  # and without it
var _eyes: Array[Camera3D] = []    # their cameras
var _steps: Array[SubViewport] = []        # all small pictures, to put them to sleep together
var _sum: ShaderMaterial           # adds up the copies
var _first: ShaderMaterial         # takes the grey off
var _last: ShaderMaterial          # adds the glow to the large picture
var _sheet_ := ColorRect.new()     # covers the whole picture
var _marked: Array[VisualInstance3D] = []


## Under all menus and texts, above the room.
func _init() -> void:
	layer = -1
	here = self


## One for the list of warm.gd: it is drawn at once, whatever stands before it, and is not that of the field.
static func trial() -> PortGlow:
	var was := here
	var g := PortGlow.new()
	here = was
	g.ready.connect(g._wake.bind(true))
	return g


## The whole chain is drawn in each picture, or sleeps.
func _wake(on: bool) -> void:
	_sheet_.visible = on
	for v in _steps:
		v.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED


## Builds the chain once: two small views of the room -> less a grey, doubled, only where they differ -> COPIES smaller ones -> their sum -> the sheet over the picture.
func _ready() -> void:
	# A viewport is drawn before the one it hangs under: each step hangs under the one that needs it.
	var under: Node = self
	var names := "uniform sampler2D large : filter_nearest; uniform vec4 weights;"
	var add := ""
	for i in COPIES:
		names += "uniform sampler2D copy%d : filter_linear;" % i
		add += "c = min(c + texture(copy%d, UV).rgb * weights[%d], vec3(1.0));" % [i, i]
	var sum := _material("vec3 c = texture(large, UV).rgb;" + add + "COLOR = vec4(c, 1.0);", names)
	_sum = sum
	under = _step(under, SIDE, sum)
	var all := under as SubViewport
	var steps: Array[SubViewport] = []
	var paints: Array[ShaderMaterial] = []
	for i in range(COPIES, -1, -1):
		var m := _material("COLOR = vec4(texture(a, UV).rgb, 1.0);", "uniform sampler2D a : filter_linear;") if i else _material(
				"vec3 c = vec3(0.0); float seen = 0.0; for (int i = 0; i < 4; i++) { vec2 at = UV + (vec2(float(i & 1), float(i >> 1)) - 0.5) / 512.0;"
				+ "vec3 one = texture(a, at).rgb; vec3 off = abs(one - texture(without, at).rgb); seen = max(seen, step(0.002, max(off.r, max(off.g, off.b)))); c += one / 4.0; }"
				+ "COLOR = vec4(min(max(c - less, vec3(0.0)) * 2.0, vec3(1.0)) * seen, 1.0);",
				"uniform sampler2D a : filter_nearest; uniform sampler2D without : filter_nearest; uniform vec3 less;")
		under = _step(under, SIDE >> i, m)
		steps.push_front(under as SubViewport)
		paints.push_front(m)
	for i in range(1, COPIES + 1):
		paints[i].set_shader_parameter("a", steps[i - 1].get_texture())
		sum.set_shader_parameter("copy%d" % (i - 1), steps[i].get_texture())
	sum.set_shader_parameter("large", steps[0].get_texture())
	for v: SubViewport in [_with, _without]:
		v.size = Vector2i(512, 512)
		v.render_target_update_mode = SubViewport.UPDATE_DISABLED
		under.add_child(v)
		var eye := Camera3D.new()
		eye.cull_mask = (1 | LAYER if v == _with else 1) | PortWarp.BODY        # who shows what is behind him hides what glows there, like everybody
		v.add_child(eye)
		_eyes.append(eye)
		_steps.append(v)
	paints[0].set_shader_parameter("a", _with.get_texture())
	paints[0].set_shader_parameter("without", _without.get_texture())
	_first = paints[0]
	of_room([])
	_last = ShaderMaterial.new()
	_last.shader = _shader("shader_type canvas_item; render_mode unshaded, blend_add; uniform sampler2D a : filter_linear; uniform float strength; void fragment() { COLOR = vec4(min(texture(a, UV).rgb * 2.0, vec3(1.0)) * strength, 1.0); }")
	_last.set_shader_parameter("a", all.get_texture())
	_sheet_.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet_.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet_.material = _last
	_sheet_.visible = false
	add_child(_sheet_)


## A material for one step. what = its fragment code, names = the uniforms it needs.
static func _material(what: String, names: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("shader_type canvas_item; render_mode unshaded, blend_disabled; %s void fragment() { %s }" % [names, what])
	return m


## The shader with this text, made once.
static func _shader(text: String) -> Shader:
	if not _shaders.has(text):
		_shaders[text] = Shader.new()
		_shaders[text].code = text
	return _shaders[text]


## A small picture of side x side points, painted by m, hung under `under` (so it is drawn before that one).
func _step(under: Node, side: int, m: ShaderMaterial) -> SubViewport:
	var v := SubViewport.new()
	v.size = Vector2i(side, side)
	v.disable_3d = true
	v.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.material = m
	v.add_child(r)
	under.add_child(v)
	_steps.append(v)
	return v


## Takes the settings of a room, [] = the usual ones, and returns how strong it glows there, 0 = not at all. Each copy that is added counts 1 / (level + 1), a further one 1 + weight times more; when
## little is left of the picture (a colour above 200 is taken off) every copy is made a little brighter than the one it comes from (BrightGlow_Draw 001e0210).
func of_room(says: Array) -> float:
	var of: Array = says if says else USUAL
	var level := clampi(int(of[3]), 1, COPIES)
	var brighter := 1.0 + maxi((int(of[2].max()) - 200) / 3, 0) / 128.0
	var w := Vector4.ZERO
	var counts := 1.0 / (level + 1)
	for copy: int in ADDED[level - 1]:
		w[copy - 1] = floorf(128 * counts) / 128 * pow(brighter, copy)
		counts *= 1.0 + of[1]
	_sum.set_shader_parameter("weights", w)
	_first.set_shader_parameter("less", Vector3(of[2][0], of[2][1], of[2][2]) / 255.0)
	return of[0] if of[4] else 0.0


## Another room.
func forget() -> void:
	_marked.clear()


## Marks what glows of figure `file` (mark 1000 of its entries, facing.json) and of its particles, if it has any.
static func add_figure(data: String, file: String, figure: Person, particles: PortParticles) -> void:
	if not is_instance_valid(here):
		return
	for n: int in PortFacing.glowing_of(data, file):
		if figure.mesh_of(n):
			here.add(figure.mesh_of(n))
	if particles:
		for s in particles.stores:
			if int(s.row["marks"]) & PortFacing.GLOWS:
				for o in s.shapes:
					here.add(o)


## This and all below it is marked for the glow.
func add(o: Node) -> void:
	for m: Node in [o] + o.find_children("*", "GeometryInstance3D", true, false):
		if m is GeometryInstance3D and (m as GeometryInstance3D).layers & 1:
			(m as GeometryInstance3D).layers = LAYER
			_marked.append(m)


## After the camera has been aimed.
func show_through(camera: Camera3D) -> void:
	var on := false
	if strength > 0:
		var planes := camera.get_frustum()
		for i in range(_marked.size() - 1, -1, -1):
			var m := _marked[i]
			if not is_instance_valid(m):
				_marked.remove_at(i)
			elif not on and m.is_visible_in_tree():
				on = _before(m, planes)
	if on != _sheet_.visible:
		_wake(on)
	if not on:
		return
	_last.set_shader_parameter("strength", strength)
	var size := camera.get_viewport().get_visible_rect().size
	for eye in _eyes:
		eye.global_transform = camera.global_transform
		eye.near = camera.near
		eye.far = camera.far
		eye.keep_aspect = camera.keep_aspect
		eye.fov = camera.fov
		eye.cull_mask = eye.cull_mask & ~PortFraming.LAYER | camera.cull_mask & PortFraming.LAYER
	var shape := Vector2i(roundi(512 * size.x / maxf(size.y, 1)), 512)       # the same piece of the room as the large picture
	if _with.size != shape:
		_with.size = shape
		_without.size = shape


## Is it in the camera's view (planes = its frustum)? Particles have no box of their own, for them 2 m round their place count.
static func _before(m: VisualInstance3D, planes: Array[Plane]) -> bool:
	var box := m.global_transform * m.get_aabb()
	if box.size.length() > 500:                              # particles: their place
		box = AABB(m.global_position - Vector3.ONE * 2, Vector3.ONE * 4)
	for p in planes:
		if p.distance_to(box.get_support(-p.normal)) > 0:
			return false
	return true
