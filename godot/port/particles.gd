class_name PortParticles
extends Node3D
## Fire, smoke, dust, halos, leaves and spray of a room or a figure: the sources the disc has for them (data/particles of tools/export_particles.py), brought to life as the game does it
## (Emitter_Update 001fed00, Emitter_Emit 001f9220, Particles_Update 00200f70). A source only throws the dice when a particle is born; what becomes of it is a matter of its age, and
## particles.gdshaderinc works that out while it draws.

const STEP := 1.0 / 60.0           # seconds of a round
const NEVER := 1e9                 # rounds: a particle without an end
const LONGEST := 36000             # rounds that are followed to find a particle's end
const BLENDS := {0x44: preload("res://port/particles_mix.gdshader"), 0x48: preload("res://port/particles_add.gdshader"), 0x42: preload("res://port/particles_sub.gdshader")}  # way of blending on the console -> shader
static var _lamps := {}            # particle_lamps.json: colours of the lamps of each room, and which lamps count for a source
static var _reach := 0             # bits of all lamps of the room that is shown
static var _light_at := Callable()                # place, bits -> what those lamps give there (PortShadows.light_at)
static var _over := {}             # way of blending -> its shader for opacity above 1 (over.gdshaderinc)
const LAYERS := [-1, 2, 0, 1]      # +6e of the file: drawing layer 1, 5, 2, 3
const GLOWS := 0x1000              # mark of a source: drawn with the soft glow (glow.gd)

## What draws: a store with places for particles and, for each layer of its picture, a mesh.
class Store:
	extends RefCounted
	var row: Dictionary            # of the source it belongs to
	var most := 0                  # places; when all are taken nothing is born
	var wide := 8                  # numbers of four a particle has
	# What each was born with, read by the shader, in fours: place and round of birth, speed and first frame, acceleration and life in rounds, colour, its change, the change of that,
	# turn (angle, a second) and size, growth and whether it is left out far away, then what the circle needs, or where its tail was laid.
	var rows := PackedFloat32Array()
	var ends := PackedFloat32Array()       # round in which each one is over; a place is free from then on
	var next := 0                  # where the search for a free place begins
	var now := 0.0                 # rounds since it began; stands still while it rests
	var fresh := true              # something was born since the last picture
	var texture: ImageTexture      # rows, for the shader
	var image: Image
	var paints: Array[ShaderMaterial] = []         # one for each layer of the picture
	var shapes: Array[MeshInstance3D] = []         # the same
	var home := Transform3D.IDENTITY       # from its own space to the room, as the game counts
	var home_was := Transform3D.IDENTITY           # a round before
	var inverse := Transform3D.IDENTITY            # of home
	var times := PackedFloat32Array()      # when each frame of its picture is over
	var stays := false             # after the last frame that one stays
	var reach := 100.0             # metres round home in which its particles may be
	var away := false              # nobody sees it
	var calls := {}                # what each living one has born from another source, again and again; {} = nothing
	var ways := PackedInt32Array() # how each layer of its picture is blended (BLENDS)
	var bits := 0                  # which lamps count for it, 0 = none (+5c of the piece)
	var lamps := Vector3.ZERO      # what they gave in the last picture
	var over := false              # some of its particles have an opacity above 1, so it has the shaders for that
	var every := 1                 # far away only every second, fourth .. is drawn
	var clear := 1.0               # opacity a script gave it; below one half its sources rest (EmitterInModel_Update)

## Where particles are born; several can share one store.
class Source:
	extends RefCounted
	var row: Dictionary            # its numbers, named as in particles.py of radiata-decomp
	var node := 0                  # in the tree of the room or figure
	var store: Store
	var rest := 0.0                # what is left of a particle not born yet
	var time := 0.0                # seconds since it is there
	var up: Array = []             # [node, from its rest to this source] : the first that moves carries it
	var fixed := Transform3D.IDENTITY      # its place in the room at rest, as the game counts
	var at := Transform3D.IDENTITY         # and now
	var was := Vector3.INF         # where it was in the round before, INF = this is its first
	var way := Vector3.ZERO        # from here back to there; what is born in this round is spread along it if its row says so
	var on := true                 # false: nothing is born by itself

## A ball that particles bounce off (WallBall of the original).
class Ball:
	extends RefCounted
	var node := 0
	var fixed := Transform3D.IDENTITY      # its place in the room at first, as the game counts
	var radius := 0.0              # cm; does not grow with what carries it
	var friction := 0.0            # share of the speed that is lost at each touch
	var bounce := 0.0              # share that is given back
	var was := Vector3.INF         # its middle a round before, INF = this is its first
	var speed := Vector3.ZERO      # its own, cm a second, already times 1 + bounce

## A mesh that particles are born on.
class MeshShape:
	extends RefCounted
	var fixed := Transform3D.IDENTITY      # its place in the room at first, as the game counts
	var up: Array = []             # [[node, where it is seen from that one], ..]: itself, then those it hangs on
	var places: Array[PackedVector3Array] = []     # the corners of each piece, cm, in its own axes
	var normals: Array[PackedVector3Array] = []    # the same for their normals
	var marked: PackedInt32Array = []      # pieces that sources with marked_only may use

static var _files := {}            # name -> what its file holds
static var _pictures := {}         # key -> texture
static var _born_on := {}          # file -> node (text) of a mesh -> its place and corners; particle_meshes.json, read once
static var _timed := {}            # file -> node (text) -> what its living particles have born: node of the other source, every so many seconds, count, gives, speed; particles_timed.json, read once
static var _widths := {}           # file -> node (text) -> half the width of its lines or streaks, cm; particles_widths.json, read once

var sources := {}                  # node -> Source
var stores: Array[Store] = []
var rate_now := Callable()          # node -> how many a second its motion says, NAN if nothing
var where := Callable()            # node -> Transform3D as the game counts, or null if it has not moved
var of_figure := false              # they belong to a figure, a mark or a missile, not to a room
var tone := Color.WHITE            # colour and opacity of all of them
var _balls: Array[Ball] = []       # what the particles of stores that bounce (work 4) are thrown back by
var _meshes := {}                  # node -> MeshShape: what sources of shape 11 are born on
var _calls := 0                    # how deep emit() has called itself: sources that wake each other


## The particles of a room (name_ = its number in hex) or a figure (f_NUMBER), ready to be added to the tree. null if it has none, and without a screen.
static func open(data: String, name_: String, mods: Mods) -> PortParticles:
	if not _files.has(name_):
		var file := data.path_join("particles").path_join(name_ + ".json")
		_files[name_] = PortKnown.json(file) if FileAccess.file_exists(file) else null      # perhaps read ahead (ahead.gd)
	if not _widths and FileAccess.file_exists(data.path_join("particles_widths.json")):
		_widths = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("particles_widths.json")))
	if not _timed and FileAccess.file_exists(data.path_join("particles_timed.json")):
		_timed = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("particles_timed.json")))
	if not _born_on and FileAccess.file_exists(data.path_join("particle_meshes.json")):
		_born_on = PortKnown.take(data.path_join("particle_meshes.json"))
	var from: Variant = _files[name_]
	if not from or DisplayServer.get_name() == "headless":
		return null
	var p := PortParticles.new()
	p.of_figure = name_.begins_with("f_")
	for r: Dictionary in from["sources"]:
		var s := Source.new()
		s.row = r
		s.node = int(r["node"])
		s.fixed = _place(r["place"])
		s.at = s.fixed
		s.up = [[s.node, Transform3D.IDENTITY]]
		for a: Array in r["up"]:
			s.up.append([int(a[0]), _inverse(_place(a[1])) * s.fixed])
		if not int(r["shares"]):
			s.store = p._store(r, from["pictures"], data, mods, _widths.get(name_, {}).get(str(s.node), r["width"]))
			var own := _place(r["own"])
			s.store.home = s.fixed if int(r["follows"]) else Transform3D(own.basis, s.fixed.origin)
			s.store.home_was = s.store.home
			s.store.bits = int(lamps_of(data).get(name_, {}).get(str(s.node), 0))
			s.store.calls = _timed.get(name_, {}).get(str(s.node), {})
			s.store.inverse = _inverse(s.store.home)
		p.sources[s.node] = s
	for node: String in from.get("pushers", {}):
		var b: Dictionary = from["pushers"][node]
		if b["kind"] == "ball":
			var ball := Ball.new()
			ball.node = int(node)
			ball.fixed = _place(b["place"])
			ball.radius = b["numbers"][4]
			ball.friction = b["numbers"][5]
			ball.bounce = b["numbers"][6]
			p._balls.append(ball)
	for node: String in _born_on.get(name_, {}):
		p._meshes[int(node)] = _mesh(int(node), _born_on[name_][node])
	for s: Source in p.sources.values():
		if int(s.row["shares"]) and p.sources.has(int(s.row["carrier"])):
			s.store = p.sources[int(s.row["carrier"])].store
	return p


## Everything as open() has made it, but for the values of the sources, which belong to mark_sparks.gd. For a figure that is used again.
func as_new() -> void:
	for s: Source in sources.values():
		s.rest = 0.0
		s.time = 0.0
		s.at = s.fixed
		s.was = Vector3.INF
		s.way = Vector3.ZERO
		s.on = true
		if not s.store or int(s.row["shares"]):
			continue
		var t := s.store
		var own := _place(s.row["own"])
		t.home = s.fixed if int(s.row["follows"]) else Transform3D(own.basis, s.fixed.origin)
		t.home_was = t.home
		t.inverse = _inverse(t.home)
	for t in stores:
		t.rows.fill(0)
		t.ends.fill(-1)
		t.next = 0
		t.now = 0.0
		t.fresh = true
		t.away = false
		t.lamps = Vector3.ZERO
		t.every = 1
		t.over = false
		for i in t.paints.size():
			t.paints[i].shader = BLENDS.get(t.ways[i], BLENDS[0x44])
			for name_: String in ["now", "tint", "lamps", "every"]:      # as if nobody had set them; fog stays, it is set when it is built
				t.paints[i].set_shader_parameter(name_, null)
	tone = Color.WHITE
	_calls = 0
	transform = Transform3D.IDENTITY


## The mesh of node n from its entry in particle_meshes.json.
static func _mesh(n: int, from: Dictionary) -> MeshShape:
	var m := MeshShape.new()
	m.fixed = _place(from["place"])
	m.up = [[n, Transform3D.IDENTITY]]
	for a: Array in from["up"]:
		m.up.append([int(a[0]), _inverse(_place(a[1])) * m.fixed])
	for p: Array in from["pieces"]:
		if int(p[0]) & 4:
			m.marked.append(m.places.size())
		for k in 2:
			var all := PackedVector3Array()
			for i in range(0, p[k + 1].size(), 3):
				all.append(Vector3(p[k + 1][i], p[k + 1][i + 1], p[k + 1][i + 2]))
			(m.places if k == 0 else m.normals).append(all)
	return m


## Where something is now: up = [[node, its place seen from that node], ..]; the first of these nodes that has moved says it, else it stays at `fixed`.
func _where_now(up: Array, fixed: Transform3D) -> Transform3D:
	if where.is_valid():
		for a: Array in up:
			var now: Variant = where.call(a[0])
			if now != null:
				return now * a[1]
	return fixed


## A corner by chance of the mesh a source is born on: [place, normal, where the mesh is now]; [] = there is none. As the original, never one of the last piece unless it is the only one.
func _corner(r: Dictionary) -> Array:
	var m: MeshShape = _meshes.get(int(r["mesh_node"]))
	if not m:
		return []
	var many := m.marked.size() if int(r["marked_only"]) else m.places.size()
	if many == 0:
		return []
	var i := randi() % maxi(many - 1, 1)
	if int(r["marked_only"]):
		i = m.marked[i]
	var c := randi() % m.places[i].size()
	return [m.places[i][c], m.normals[i][c], _where_now(m.up, m.fixed)]


## Nodes whose place the particles need: those of the sources, of the meshes they are born on and of the balls they bounce off.
func nodes() -> Array:
	return sources.keys() + _meshes.keys() + _balls.map(func(b: Ball) -> int: return b.node)


## Where node n of `nodes` stands in the file, as the game counts.
func fixed_of(n: int) -> Transform3D:
	if sources.has(n):
		return sources[n].fixed
	return _meshes[n].fixed if _meshes.has(n) else _balls.filter(func(b: Ball) -> bool: return b.node == n)[0].fixed


## The way back. Figures of some attacks begin with a part of size 0, from which there is none: then only the place is taken back.
static func _inverse(t: Transform3D) -> Transform3D:
	return t.affine_inverse() if absf(t.basis.determinant()) > 1e-20 else Transform3D(Basis.IDENTITY, -t.origin)


## 12 numbers row by row -> a transform, still in the game's units (cm, y down, z ahead).
static func _place(m: Array) -> Transform3D:
	return Transform3D(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10]), Vector3(m[3], m[7], m[11]))


## Three numbers of the file.
static func _three(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


## Four numbers of the file: a colour (128 = as painted) with its opacity (128 = whole).
static func _four(a: Array) -> Vector4:
	return Vector4(a[0], a[1], a[2], a[3])


## A picture by its key in data/textures, that of a mod first; null if there is none. Each is read once.
static func _picture(data: String, key: String, mods: Mods) -> Texture2D:
	if not _pictures.has(key):
		var file := mods.texture_path(key, data.path_join("textures").path_join(key + ".png"))
		var img := Image.load_from_file(file) if key and FileAccess.file_exists(file) else null
		_pictures[key] = ImageTexture.create_from_image(img) if img else null
	return _pictures[key]


## The store of source r with its meshes, one for each layer of its picture (Particles_SetPicture 002024a0): four corners for each place and piece of a tail; the shader puts them where they
## belong. If its picture was not found it has no mesh, but its particles still live and can wake other sources.
## half: half the width of a line or streak, cm, the same for each of them and for its whole length (+20 of the file, 00234340); their size does not count.
func _store(r: Dictionary, pictures: Array, data: String, mods: Mods, half: float) -> Store:
	var s := Store.new()
	s.row = r
	s.most = maxi(int(r["most"]), 1)
	s.wide = 13 if int(r["circles"]) and int(r["work"]) > 2 and int(r["work"]) != 4 else 9 if int(r["ahead"]) == 2 else 8
	s.rows.resize(s.most * s.wide * 4)
	s.ends.resize(s.most)
	s.ends.fill(-1)                                      # free from the first round on: a source may be told to throw before it has made one
	s.image = Image.create_empty(s.wide, s.most, false, Image.FORMAT_RGBAF)
	s.texture = ImageTexture.create_from_image(s.image)
	stores.append(s)
	var drawn := int(r["drawn"])
	var pieces := maxi(int(r["pieces"]), 1)
	var look: Dictionary = pictures[int(r["picture"])] if r["picture"] != null else {}
	if drawn > 2 and not look.has("frames"):
		return s                                             # its picture lies elsewhere or it has none
	var layers: Array = look["blend"] if look else [[0x44, 0x48, 0x44, 0x42][mini(int(r["blend"]), 3)]]
	var shape := _corners(s.most, pieces - 1 if drawn == 2 or drawn == 4 else pieces)
	if not shape:
		return s
	for l in layers.size():
		var m := ShaderMaterial.new()
		s.ways.append(int(layers[l]))
		m.shader = BLENDS.get(int(layers[l]), BLENDS[0x44])
		m.set_shader_parameter("born", s.texture)
		m.set_shader_parameter("drawn", drawn)
		m.set_shader_parameter("circles", s.wide > 9)
		m.set_shader_parameter("laid", s.wide == 9)
		m.set_shader_parameter("ahead", int(r["ahead"]) == 1)
		m.set_shader_parameter("lies", int(r["tail_lies"]))
		m.set_shader_parameter("tail_far", r["tail_far"])
		m.set_shader_parameter("pieces", pieces)
		m.set_shader_parameter("stretch", r["stretch"])
		m.set_shader_parameter("width", half)
		m.set_shader_parameter("lit", int(r["lit"]) != 0)
		m.set_shader_parameter("foggy", PortFog.over_all(data) and not int(r["marks"]) & PortFog.CLEAR)
		if int(r["tail_way"]) & 1:
			m.set_shader_parameter("own_colours", int(r["tail_way"]))
			m.set_shader_parameter("tail_from", _four(r["tail_colour"]))
			m.set_shader_parameter("tail_to", _four(r["tail_colour_end"]))
		if int(r["tail_way"]) > 1:
			m.set_shader_parameter("fade_per_piece", r["fade_per_piece"])
		if look:
			m.set_shader_parameter("picture", _picture(data, look["key"], mods))
			var frames := PackedVector4Array()
			var sum := 0.0
			s.times.clear()
			for f: Array in look["frames"]:
				var x: Array = f[l]
				frames.append_array([Vector4(x[1], x[2], x[3], x[4]), Vector4(x[5], x[6], x[7], x[8]), Vector4(x[9], x[10], x[11], x[12])])
				sum += maxf(x[0], 1) * STEP
				s.times.append(sum)
			frames.resize(96)
			m.set_shader_parameter("frames", frames)
			var until := s.times.duplicate()
			until.resize(32)
			m.set_shader_parameter("until", until)
			m.set_shader_parameter("many", look["frames"].size())
			m.set_shader_parameter("after", int(look["mode"]))
			s.stays = int(look["mode"]) == 2
		else:
			m.set_shader_parameter("full", 1.0)
		m.render_priority = 4 if int(r["marks"]) & GLOWS else LAYERS[int(r["layer"])]
		var o := MeshInstance3D.new()
		o.mesh = shape
		o.material_override = m
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		o.sorting_use_aabb_center = false
		o.sorting_offset = l * 0.001
		o.name = "%s_%d" % [r["name"], l]
		add_child(o)
		s.paints.append(m)
		s.shapes.append(o)
	return s


## A script shows or hides node n: a source stands for its store there, for its particles and all sources that fill it. A source that fills the store of another is passed over
## (Model_SetOpacityOf 003128e0, Model_SetOpacityTree 00312760).
func show_node(n: int, opacity: float) -> void:
	var s: Source = sources.get(n)
	if s and s.store and s.store.row == s.row:
		s.store.clear = opacity
		for o in s.store.shapes:
			o.visible = opacity > 0


static var _shapes := {}           # Vector2i(particles, pieces) -> the mesh below; every spell makes such stores anew, and nobody changes the mesh

## The mesh of a store: four corners for each of `most` particles and each of its `bands` pieces, which only hold their numbers. Made once for each size; null = nothing to draw.
static func _corners(most: int, bands: int) -> ArrayMesh:
	var size := Vector2i(most, bands)
	if _shapes.has(size):
		return _shapes[size]
	var at := PackedVector3Array()
	var order := PackedInt32Array()
	for n in most:
		for k in bands:
			var o := at.size()
			for c in 4:
				at.append(Vector3(n, c, k))
			order.append_array([o, o + 1, o + 2, o + 1, o + 3, o + 2])
	if at.is_empty():
		return null
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = at
	all[Mesh.ARRAY_INDEX] = order
	var shape := ArrayMesh.new()
	shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	shape.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	_shapes[size] = shape
	return shape


## One round. eye: the camera, to let rest what nobody sees.
func step(eye: Camera3D = null) -> void:
	for s: Source in sources.values():
		if not s.store:
			continue
		s.at = _where_now(s.up, s.fixed)
		if int(s.row["with_camera"]) and eye:
			s.at.origin.x = eye.position.x * 100
			s.at.origin.z = -eye.position.z * 100
	for t in stores:
		t.home_was = t.home
		t.now += 1
		if eye and int(t.row["rests"]) and t.now * STEP > t.row["rest_s"]:
			t.away = _unseen(t, eye)
			if t.away:
				t.now -= 1
	for s: Source in sources.values():
		if not s.store:
			continue
		var t := s.store
		if t.row == s.row and int(s.row["follows"]):
			t.home = s.at
			t.inverse = t.home.affine_inverse()
		if t.clear < 0.5:                                    # hidden: it is as if there were no time for it
			continue
		s.way = s.was - s.at.origin if s.was.is_finite() else Vector3.ZERO
		s.was = s.at.origin
		s.time += STEP
		if t.away or not s.on:
			continue
		var even: float = s.row["even"] * 0.01
		var rate: float = rate_now.call(s.node) if rate_now.is_valid() else NAN
		s.rest += (rate if is_finite(rate) else s.row["rate"]) * STEP * (1.0 if even >= 1 else even + (1 - even) * randf())
		if s.rest >= 1:
			var n := int(s.rest)
			s.rest -= n
			_calls = 0
			emit(s, n)
	if _balls:
		_bounce()
	for t in stores:
		if t.calls and not t.away:
			_call_while_alive(t)
		if int(t.row["at_death"]) and not t.away:
			for i in t.most:
				if t.ends[i] == t.now:                       # it is drawn in this round still
					_call_at_death(t, i)
		if int(t.row["far_less"]) and eye:
			var far := -(eye.global_transform.affine_inverse() * _godot(t.home.origin)).z * 100
			var d := int(far / maxf(t.row["far_step"], 1))
			var was := t.every
			t.every = 1 if d < 1 else 2 if d < 2 else 4 if d < 4 else 8 if d < 8 else 16
			if (t.every > 1 or was > 1) and not t.away:
				_thin_out(t)


## Far away only every second, fourth .. of the LIVING ones is drawn, in the order of their places, the first always (Particles_Update 00200f70).
static func _thin_out(t: Store) -> void:
	var living := 0
	for i in t.most:
		var o := i * t.wide * 4
		if t.ends[i] < t.now or t.now <= t.rows[o + 3]:
			continue
		var left_out := 1.0 if living % t.every else 0.0
		living += 1
		if t.rows[o + 30] != left_out:
			t.rows[o + 30] = left_out
			t.fresh = true


## Throws the living particles of all stores that bounce back from the balls they have come into in this round (WallBall_Update, WallBall_Bounce). One that is touched lies on the ball and has a new speed;
## its row is written anew so that the way the shader works out from it goes through that place with that speed, at the age it has. All else about it goes on.
func _bounce() -> void:
	for b in _balls:
		var middle := _where_now([[b.node, Transform3D.IDENTITY]], b.fixed).origin
		b.speed = (middle - b.was) / STEP * (1 + b.bounce) if b.was.is_finite() else Vector3.ZERO
		b.was = middle
	for t in stores:
		if int(t.row["work"]) != 4 or not int(t.row["bounces"]) or t.away or t.clear < 0.5:
			continue
		var middles: Array[Vector3] = []                     # in the space of the store
		for b in _balls:
			middles.append(t.inverse * b.was)
		for i in t.most:
			var o := i * t.wide * 4
			var age := t.now - t.rows[o + 3]
			if t.ends[i] < t.now or age < 1:
				continue
			var p := Vector3(t.rows[o], t.rows[o + 1], t.rows[o + 2])
			var v := Vector3(t.rows[o + 4], t.rows[o + 5], t.rows[o + 6])
			var a := Vector3(t.rows[o + 8], t.rows[o + 9], t.rows[o + 10])
			var gone := age * STEP
			var from := p + v * (gone - STEP) + a * (0.5 * (gone - STEP) * (gone - 2 * STEP))
			var to := p + v * gone + a * (0.5 * gone * (gone - STEP))
			var speed := v + a * gone
			var after := bounced(from, to, speed, middles, _balls)
			if after:
				v = after[1] - a * gone
				p = after[0] - v * gone - a * (0.5 * gone * (gone - STEP))
				for k in 3:
					t.rows[o + k] = p[k]
					t.rows[o + 4 + k] = v[k]
				t.fresh = true


## A particle that went from `from` to `to` and has this speed: [place, speed] after all balls, [] when it is in none. Out of a ball it goes in the direction halfway between old and new place, whether it was on its way
## out or not. As in the original each ball looks at the place the one before left but at the speed from before all of them, and only the last one's push counts; and the ball's own speed gets 1 + bounce twice.
static func bounced(from: Vector3, to: Vector3, speed: Vector3, middles: Array[Vector3], balls: Array[Ball]) -> Array:
	var push := Vector3.INF
	for i in balls.size():
		var b := balls[i]
		if to.distance_squared_to(middles[i]) > b.radius * b.radius:
			continue
		var n := (from + to - middles[i] * 2).normalized()
		to = middles[i] + n * b.radius
		push = n * ((b.speed - speed).dot(n) * (1 + b.bounce))
		push -= (speed + push) * b.friction
	return [to, speed + push] if push.is_finite() else []


## Is all of the store out of the camera's view? Then it may rest (+6d of the file).
func _unseen(t: Store, eye: Camera3D) -> bool:
	var at := _godot(t.home.origin)
	for p: Plane in eye.get_frustum():
		if p.distance_to(at) > t.reach:
			return true
	return false


## A place of the game (cm, y down, z ahead) in Godot (metres, y up).
static func _godot(v: Vector3) -> Vector3:
	return Vector3(v.x, -v.y, -v.z) * 0.01


## Once a picture, u = how far into the round (0 to 1): tells the shader the time and hands over what was born since the last picture.
func show_between(u: float) -> void:
	for t in stores:
		if t.shapes.is_empty():
			continue
		if t.fresh:
			t.fresh = false
			t.image.set_data(t.wide, t.most, false, Image.FORMAT_RGBAF, t.rows.to_byte_array())
			t.texture.update(t.image)
		var h := t.home if t.home == t.home_was else t.home_was.interpolate_with(t.home, u)
		var to := Transform3D(Vector3(h.basis.x.x, -h.basis.x.y, -h.basis.x.z) * 0.01, Vector3(h.basis.y.x, -h.basis.y.y, -h.basis.y.z) * 0.01, Vector3(h.basis.z.x, -h.basis.z.y, -h.basis.z.z) * 0.01, _godot(h.origin))
		if t.bits:
			_lamps_on(t, h.origin)
		for i in t.shapes.size():
			t.shapes[i].transform = to
			t.paints[i].set_shader_parameter("now", t.now if t.away else t.now - 1 + u)


## What the lamps of the room give to a store, worked out once for the place of its carrier and not for each particle (Particles_SetLight 00201a70). Lamps that are worked out for every
## corner (the second way) are left out: the four of them count for figures alone.
func _lamps_on(t: Store, at: Vector3) -> void:
	var now: Vector3 = _light_at.call(at, t.bits) * float(t.row["light_share"]) if _reach & t.bits and _light_at.is_valid() else Vector3.ZERO
	if now != t.lamps:
		t.lamps = now
		for m in t.paints:
			m.set_shader_parameter("lamps", now)


## particle_lamps.json, read once: name of a room or figure -> node of a source -> bits (tools/export_particle_lamps.py).
static func lamps_of(data: String) -> Dictionary:
	if not _lamps:
		var file := data.path_join("particle_lamps.json")
		_lamps = PortKnown.take(file) if FileAccess.file_exists(file) else {"colours": {}, "bits": {}}
	return _lamps["bits"]


## Colours of the lamps: room -> node -> red, green, blue.
static func lamp_colours(data: String) -> Dictionary:
	lamps_of(data)
	return _lamps["colours"]


## Another room: bits of all its lamps, and who says what they give at a place.
static func lamps_reach(bits: int, light_at: Callable) -> void:
	_reach = bits
	_light_at = light_at


var _alone := false                # drawn on a picture with nothing behind it
static var _bare := {}             # opacity above 1 -> light that is added on such a picture

## For a picture of its own, a live portrait: no lamp of the room reaches it (TalkPortrait_SetModel 002effe0), and light that is added leaves the ground of the picture see-through.
func alone() -> void:
	_alone = true
	for t in stores:
		t.bits = 0
		for m in t.paints:
			if m.shader == BLENDS[0x48]:
				m.shader = on_nothing(false)


## Added light that leaves the solidity of what is behind it as it is; warm.gd draws with it before the first portrait does.
static func on_nothing(over: bool) -> Shader:
	if not _bare.has(over):
		_bare[over] = Shader.new()
		_bare[over].code = (over_shader(0x48) if over else BLENDS[0x48] as Shader).code.replace("blend_add", "blend_premul_alpha").replace("ALPHA = c.a;", "ALBEDO *= c.a;\n\tALPHA = 0.0;")
	return _bare[over]


## Colour and opacity for all particles, over their own.
func colour(c: Color) -> void:
	if c != tone:
		tone = c
		for t in stores:
			for m in t.paints:
				m.set_shader_parameter("tint", c)


## a with chance: b wide, half to each side.
static func _spread(a: float, b: float) -> float:
	return a + b * randf() - 0.5 * b


## The same for three numbers, each with a chance of its own.
static func _spread3(a: Array, b: Array) -> Vector3:
	return Vector3(_spread(a[0], b[0]), _spread(a[1], b[1]), _spread(a[2], b[2]))


## 0 to 1 by chance, for places in a shape: evenly with b = 0; b = "towards the middle" of the file changes how they crowd.
static func _drawn_in(b: float) -> float:
	var r := randf()
	return r if b == 0 else 1 - exp(-b * r * r)


## -1 or 1 by chance.
static func _sign() -> float:
	return 1.0 if randi() & 1 else -1.0


## Brings count new ones to life (Emitter_Emit 001f9220); none if the store is full. given: what another particle passes on: "place", "speed", "acceleration" (in the room, as the game
## counts), "colour".
func emit(s: Source, count: int, given := {}) -> void:
	var t := s.store
	_calls += 1
	if not t or _calls > 8:
		return
	var r := s.row
	var work := int(t.row["work"])
	for i in count:
		var n := -1
		for k in t.most:
			var j := (t.next + k) % t.most
			if t.ends[j] < t.now:
				n = j
				break
		if n < 0:
			return
		t.next = (n + 1) % t.most
		# where
		var dir := Vector3.ZERO
		var normal := Vector3.UP
		var from := s.at
		var half := _three(r["size_of_shape"])
		var middle: float = r["towards_middle"]
		var shape := int(r["shape"])
		var a := TAU * randf()
		match shape:
			1:
				dir = Vector3(_drawn_in(middle) * _sign(), _drawn_in(middle) * _sign(), _drawn_in(middle) * _sign()) * half
			2, 3, 4, 6, 11:
				var far := _spread(1, middle) if shape == 3 or shape == 6 else _drawn_in(middle)
				var b := PI * randf()
				dir = Vector3(sin(b) * cos(a) * half.x, cos(b) * half.y, sin(b) * sin(a) * half.z) * far if half.y != 0 else Vector3(cos(a) * half.x, 0, sin(a) * half.z) * far
				if shape == 11:
					var found := _corner(r)
					if not found:
						continue
					normal = found[1]
					dir += (found[0] as Vector3) + normal * float(r["off_mesh"])
					from = found[2]                              # the mesh takes the place of the source, for the speed as well
			5:
				var h: float = half.z * randf()
				var far := h * tan(0.5 * half.x * _drawn_in(middle))
				dir = Vector3(far * cos(a), h, far * sin(a))
			7, 8, 9, 10:
				var far := _drawn_in(middle) if shape == 7 or shape == 9 else _spread(1, middle)
				dir = Vector3(cos(a) * half.x * far, half.y * randf() * _sign() if half.y != 0 else 0.0, sin(a) * half.z * far)
		var at: Vector3 = from * dir if not given.has("place") else from.basis * dir + given["place"]
		if int(r["fills_way"]):                              # so many rounds of the way of its source further on
			at -= s.way * float(r["fill"])
		if int(r["spreads"]):                                # so that a fast source leaves no gaps
			at += s.way * i / count
		# its colour
		var colour_ := _four(r["colour"])
		var far_from := dir.length()
		if int(r["colour_kind"]) == 1:
			var pm: Array = r["colour_pm"]
			colour_ = Vector4(_spread(colour_.x, pm[0]), _spread(colour_.y, pm[1]), _spread(colour_.z, pm[2]), _spread(colour_.w, pm[3]))
		elif int(r["colour_kind"]) == 2:
			colour_ += _four(r["colour_pm"]) * far_from * 0.01
		var weak: Array = r["weaker"]
		if int(weak[0]) or int(weak[1]):
			var w: float = r["weaker_at"]
			var k := w / (far_from + w) if int(weak[2]) == 0 else w * w / (far_from * far_from + w * w)
			if int(weak[3]) and far_from > 0:
				var full := cos(0.5 * float(r["weaker_angles"][0]))        # the file has the whole opening of the cone (Emitter_SetDimAngles)
				var none := cos(0.5 * float(r["weaker_angles"][1]))
				var c := maxf(dir.y / far_from, 0)
				k *= clampf((c * c - none * none) / maxf(full * full - none * none, 1e-6), 0, 1)
			colour_ *= Vector4(k if int(weak[0]) else 1.0, k if int(weak[0]) else 1.0, k if int(weak[0]) else 1.0, k if int(weak[1]) else 1.0)
		if given.has("colour"):
			var g: Vector4 = given["colour"]
			colour_ *= Vector4(g.x / 255, g.y / 255, g.z / 255, g.w / 128)
		# how it moves
		var v := Vector3.ZERO
		var acc := Vector3.ZERO
		var speed := Vector3.ZERO                            # in the room
		var push := Vector3.ZERO
		if work > 0:
			v = _speed(r, dir, normal)
			if given.has("speed"):
				v += given["speed"]
			match int(r["acc_kind"]):
				0: acc = _three(r["acceleration"])
				1: acc = _spread3(r["acceleration"], r["acceleration_pm"])
				2: acc = v * r["acc_share"]
			if given.has("acceleration"):
				acc += given["acceleration"]
			speed = v if int(r["room_speed"]) else from.basis * v
			push = acc if int(r["room_acceleration"]) else from.basis * acc
			if int(r["takes"]):                              # and a share of how fast its source goes
				speed -= s.way / STEP * float(r["takes_speed"])
		var p: Vector3 = t.inverse * at
		var vel := t.inverse.basis * speed if not int(r["stands"]) else Vector3.ZERO
		var pull := t.inverse.basis * push
		# change of colour
		var fade := Vector4.ZERO
		var fade_acc := Vector4.ZERO
		if work > 1:
			fade = _four(r["fade"])
			if int(r["fade_kind"][0]) == 1:
				var pm: Array = r["fade_pm"]
				fade = Vector4(_spread(fade.x, pm[0]), _spread(fade.y, pm[1]), _spread(fade.z, pm[2]), _spread(fade.w, pm[3]))
			elif int(r["fade_kind"][0]) == 2:
				fade += _four(r["fade_pm"]) * far_from * 0.01
			fade_acc = _four(r["fade_acc"]) * fade if int(r["fade_kind"][1]) else _four(r["fade_acc"])
		# the first step holds the colour between 0 and 255 and it goes on from there (ParticlesFadePic_Step); others are handed the unheld one
		var held := (colour_ + fade * STEP).clamp(Vector4.ZERO, Vector4.ONE * 255) - fade * STEP if work > 1 else colour_
		# circle
		var o := n * t.wide * 4
		var circle := []
		if t.wide > 9:
			var q := Vector2(_spread(r["circle"][0], r["circle_pm"][0]), _spread(r["circle"][1], r["circle_pm"][1]))
			var qs := Vector2(_spread(r["circle_speed"][0], r["circle_speed_pm"][0]), _spread(r["circle_speed"][1], r["circle_speed_pm"][1]))
			var qa := Vector2(_spread(r["circle_acc"][0], r["circle_acc_pm"][0]), _spread(r["circle_acc"][1], r["circle_acc_pm"][1]))
			var w := _spread3(r["radius"], r["radius_pm"])
			circle = [q, qs, qa, w, _spread3(r["radius_speed"], r["radius_speed_pm"]), _spread3(r["radius_acc"], r["radius_acc_pm"])]
			if shape in [4, 6, 9, 10]:
				p += _on_circle(q, w)
			var c := 32
			for x: Variant in [Vector4(q.x, q.y, qs.x, qs.y), Vector4(qa.x, qa.y, 0, 0), w, circle[4], circle[5]]:
				t.rows[o + c] = x.x
				t.rows[o + c + 1] = x.y
				t.rows[o + c + 2] = x.z
				t.rows[o + c + 3] = x.w if x is Vector4 else 0.0
				c += 4
		if int(r["ahead"]):                                  # moved on by so many rounds. The original takes the speed as the source counts it, not turned into the space of the store
			p += v * STEP * r["ahead_s"]
		if t.wide == 9:                                      # 2: the tail is laid so many cm from the middle of the store. The way there is that from the middle of the ROOM to the particle, a slip
			var laid := t.inverse.basis * ((from.basis.inverse() * at).normalized() * float(r["ahead_s"])) if int(r["ahead"]) == 2 and absf(from.basis.determinant()) > 1e-20 else p
			for k in 3:
				t.rows[o + 32 + k] = laid[k]
		# its picture
		var first := 0
		if t.times:
			first = int(r["first_picture"]) + (int(r["picture_step"]) * (randi() % (int(r["more_pictures"]) + 1)) if int(r["more_pictures"]) else 0)
			first = clampi(first, 0, t.times.size() - 1)
		var kinds: Array = r["turn_kind"]
		var turn := _spread(r["turn"][0], r["turn"][1]) if int(kinds[0]) else float(r["turn"][0])
		var spin := _spread(r["turn_speed"][0], r["turn_speed"][1]) if int(kinds[1]) else float(r["turn_speed"][0])
		var size := _size(r["size"], int(kinds[2]))
		var grows := _size(r["size_speed"], int(kinds[3]))
		if int(t.row["drawn"]) == 6:
			# With chance the original writes value and random part to the same place, so only the second is left and all leaves tilt alike (Emitter_SetKind6FirstRandom 001fe690, Emitter_SetKind6SecondRandom 001fe660)
			size.x = float(r["tilt"][int(r["tilt_kind"][0])])
			grows.x = float(r["tilt_speed"][int(r["tilt_kind"][1])])
		if of_figure and not t.over and _most(colour_.w, fade.w, fade_acc.w) * maxf(tone.a, 1) > 128:
			_goes_over(t)
		var life: float = _life(t, p, vel, pull, held.w, fade.w, fade_acc.w, first, circle)
		t.ends[n] = t.now - 1 + life
		var born := t.now - 1                                # it has made its first step when it is first seen
		for x: Array in [[p, born], [vel, first], [pull, life]]:
			var g: Vector3 = x[0]
			t.rows[o] = g.x
			t.rows[o + 1] = g.y
			t.rows[o + 2] = g.z
			t.rows[o + 3] = x[1]
			o += 4
		for x: Vector4 in [held, fade, fade_acc, Vector4(turn, spin, size.x, size.y), Vector4(grows.x, grows.y, 0, 0)]:
			t.rows[o] = x.x
			t.rows[o + 1] = x.y
			t.rows[o + 2] = x.z
			t.rows[o + 3] = x.w
			o += 4
		t.fresh = true
		t.reach = clampf(maxf(t.reach, dir.length() * 0.01 + 3), 3, 200)
		if int(r["at_birth"]) and sources.has(int(r["follow_node"])):
			var gives: Array = r["birth_gives"]
			var on := {}
			if int(gives[0]): on["place"] = at
			if int(gives[1]): on["speed"] = speed
			if int(gives[2]): on["acceleration"] = push
			if int(gives[3]): on["colour"] = colour_
			emit(sources[int(r["follow_node"])], int(r["birth_count"]), on)


## Place on the circle a particle flies on: q = its two angles (radians), w = its radii (cm).
static func _on_circle(q: Vector2, w: Vector3) -> Vector3:
	return Vector3(cos(q.x) * w.x * cos(q.y), w.y * sin(q.x), cos(q.x) * w.z * sin(q.y))


## The same so many seconds after its birth, from its rows at o; circle() of the shader.
static func _circle_after(t: Store, o: int, age: float) -> Vector3:
	var h := 0.5 * age * (age - STEP)
	var n := []
	for k in 5:
		n.append(Vector4(t.rows[o + 32 + 4 * k], t.rows[o + 33 + 4 * k], t.rows[o + 34 + 4 * k], t.rows[o + 35 + 4 * k]))
	var w: Vector4 = n[2] + n[3] * age + n[4] * h
	return _on_circle(Vector2(n[0].x + n[0].z * age + n[1].x * h, n[0].y + n[0].w * age + n[1].y * h), Vector3(w.x, w.y, w.z))


## Width and height by the kind in the file: 0 always the same, 1 each by chance, 2 by chance but square.
static func _size(a: Array, kind: int) -> Vector2:
	match kind:
		1: return Vector2(_spread(a[0], a[1]), _spread(a[0], a[1]))
		2: return Vector2.ONE * _spread(a[0], a[1])
	return Vector2.ONE * a[0]


## Speed at birth (cm a second, in the space of its source) by the ways of the file: 0 fixed, 1 with chance, 2 a cone, 6 a cone round the normal AGAINST it, 3 any direction, 4 away from the middle,
## 7 the same but its height by itself, 5 round the middle. dir = from the middle to where it is born.
static func _speed(r: Dictionary, dir: Vector3, normal: Vector3) -> Vector3:
	var s: Array = r["speed"]
	match int(r["way"]):
		0: return _three(s)
		1: return _spread3(s, r["speed_pm"])
		2, 6:
			var a := _spread(0, s[0])
			var b := _spread(0, s[2])
			var v := _spread(s[1], r["speed_pm"][1])
			if int(r["way"]) == 2:
				return Vector3(sin(a), cos(a) * cos(b), sin(b)) * v
			return Quaternion(Vector3.UP, -normal) * Vector3(sin(a), cos(a) * cos(b), sin(b)) * v if normal.length() > 0.5 else Vector3.ZERO
		3:
			var a := TAU * randf()
			var b := PI * randf() - PI / 2
			return Vector3(cos(a) * cos(b), sin(b), sin(a) * cos(b)) * _spread(r["way_speed"], r["way_speed_pm"])
		4, 7:
			var l := dir.length()
			var k: float = (1 / l + 0.01 * l * r["way_far"]) * _spread(r["way_speed"], r["way_speed_pm"]) if l > 1e-6 else 0.0      # right in the middle the console divides by 0
			return dir * k if int(r["way"]) == 4 else Vector3(dir.x * k, _spread(s[1], r["speed_pm"][1]), dir.z * k)
		5:
			var out := dir.normalized()
			var v := _spread(r["way_speed"], r["way_speed_pm"])
			return Vector3(-out.z * v, out.y, out.x * v)
	return Vector3.ZERO


## How many rounds a particle is seen, by the way it ends (+68 of the file): 0 after so many seconds, 1 so far from its start, 2 when its opacity falls below 1, 3 after so many turns of
## its pictures, 4 so deep in the room. p, v, a = place, speed, acceleration in the store's space; w, fade, fade_acc = opacity, its change a second and the change of that; first = its first
## frame; circle is not needed for any of them yet.
func _life(t: Store, p: Vector3, v: Vector3, a: Vector3, w: float, fade: float, fade_acc: float, first: int, circle: Array) -> float:
	var work := int(t.row["work"])
	var end: float = t.row["end_at"]
	match int(t.row["end"]) if work else -1:
		0: return maxf(ceilf(end * 60 - 0.01), 1)
		2:
			if work < 2:
				return NEVER
			if fade_acc == 0:
				if fade >= 0:
					return NEVER if w + fade * STEP >= 1 else 1.0
				return maxf(floorf((w - 1) / (-fade * STEP)) + 1, 1)
			for n in LONGEST:
				w = clampf(w + fade * STEP, 0, 255)
				fade += fade_acc * STEP
				if w < 1:
					return n + 1
		3:
			if not t.times:
				return NEVER
			var whole := t.times[-1]
			var gone := t.times[first - 1] if first else 0.0
			var last := t.times[-1] - (t.times[-2] if t.times.size() > 1 else 0.0)
			var further := last if t.stays else whole          # who stays on the last frame begins a turn each time that one is over
			return maxf(ceilf((whole - gone + int(end) * further) * 60 - 0.01), 1)
		1:
			var way := Vector3.ZERO
			for n in LONGEST:
				way += v * STEP
				v += a * STEP
				if way.length_squared() >= end * end:
					return n + 1
				if v == Vector3.ZERO and a == Vector3.ZERO:
					return NEVER
		4:
			for n in LONGEST:
				p += v * STEP
				v += a * STEP
				if (t.home * p).y >= end:
					return n + 1
				if v == Vector3.ZERO and a == Vector3.ZERO:
					return NEVER
	return NEVER


## The largest opacity a particle comes to: w = at birth, fade = its change a second, acc = the change of that (128 = 1).
static func _most(w: float, fade: float, acc: float) -> float:
	if acc > 0 or acc == 0 and fade > 0:
		return 255
	return minf(w + fade * fade / (-2 * acc) if fade > 0 else w, 255)


## Gives a store the shaders for opacity above 1. Only figures, marks and missiles have it; the fires of rooms stay as they are.
func _goes_over(t: Store) -> void:
	t.over = true
	for l in t.paints.size():
		t.paints[l].shader = on_nothing(true) if _alone and t.ways[l] == 0x48 else over_shader(t.ways[l] if BLENDS.has(t.ways[l]) else 0x44)


## The shader for opacity above 1 of a way of blending (BLENDS), made once; warm.gd draws with it before the first spell does.
static func over_shader(way: int) -> Shader:
	if not _over.has(way):
		_over[way] = Shader.new()
		_over[way].code = "#define OVER\n" + ("#define OVER_MIX\n" if way == 0x44 else "") + (BLENDS[way] as Shader).code
	return _over[way]


## Particle i of the store is over: the source noted for that gives new ones, with what it passes on (place, speed, acceleration, colour).
func _call_at_death(t: Store, i: int) -> void:
	var to: Source = sources.get(int(t.row["death_node"]))
	if to:
		_calls = 0
		emit(to, int(t.row["death_count"]), _of_particle(t, i, t.row["death_gives"], 1.0))


## Every living particle of the store has new ones born where it is: every so many seconds after its birth, for the last time in the round in which it is over
## (ParticlesFadePic_Step, ParticlesFadePic_CallTimed). Sparks that rising stars leave behind.
func _call_while_alive(t: Store) -> void:
	var to: Source = sources.get(int(t.calls["node"]))
	if not to:
		return
	var each := rounds_of(t.calls["every"])                          # rounds from call to call
	var gives: Array = t.calls["gives"].slice(0, 3) + [0]             # the colour is asked for but never handed on, a slip of the original
	for i in t.most:
		var age := roundi(t.now - t.rows[i * t.wide * 4 + 3])
		if t.ends[i] >= t.now and age > 0 and age % each == 0:
			_calls = 0
			emit(to, int(t.calls["count"]), _of_particle(t, i, gives, t.calls["speed"]))


## Rounds until a clock of so many seconds, less 1/60 in each, is at 0, counted in the console's numbers: 24 bits, one more in lining them up, the rest cut off.
static func rounds_of(seconds: float) -> int:
	var left := seconds
	var n := 0
	while left > 0:
		var step := PackedFloat32Array([STEP])[0]
		var grid := pow(2, maxf(floorf(log(left) / log(2)) - 24, floorf(log(step) / log(2)) - 23))
		left -= floorf(step / grid) * grid
		if left > 0:
			grid = pow(2, floorf(log(left) / log(2)) - 23)
			left = floorf(left / grid) * grid
		n += 1
	return maxi(n, 1)


## What particle i hands on to those born from it: gives = place, speed, acceleration, colour, each 1 or 0; share: how much of its speed.
func _of_particle(t: Store, i: int, gives: Array, share: float) -> Dictionary:
	var o := i * t.wide * 4
	var age := (t.now - t.rows[o + 3]) * STEP
	var h := 0.5 * age * (age - STEP)
	var p := Vector3(t.rows[o], t.rows[o + 1], t.rows[o + 2])
	var v := Vector3(t.rows[o + 4], t.rows[o + 5], t.rows[o + 6])
	var a := Vector3(t.rows[o + 8], t.rows[o + 9], t.rows[o + 10])
	var on := {}
	if t.wide > 9:                                           # with its circle (ParticlesCircle_CallTimed, _CallAtDeath)
		p += _circle_after(t, o, age) - _circle_after(t, o, 0)
	if int(gives[0]): on["place"] = t.home * (p + v * age + a * h)
	if int(gives[1]): on["speed"] = t.home.basis * (v + a * age) * share
	if int(gives[2]): on["acceleration"] = t.home.basis * a
	if int(gives[3]) and int(t.row["work"]) > 1:            # kinds that do not change their colour hand none on
		var c := Vector4(t.rows[o + 12], t.rows[o + 13], t.rows[o + 14], t.rows[o + 15])
		var d := Vector4(t.rows[o + 16], t.rows[o + 17], t.rows[o + 18], t.rows[o + 19])
		var e := Vector4(t.rows[o + 20], t.rows[o + 21], t.rows[o + 22], t.rows[o + 23])
		for i_ in roundi(age / STEP):                        # round by round, held between 0 and 255 in each
			c = (c + d * STEP).clamp(Vector4.ZERO, Vector4.ONE * 255)
			d += e * STEP
		on["colour"] = c
	return on
