class_name PortRoomLamps
extends RefCounted
## Lamps of a room on its walls, its things and the people in it: each corner gets, beside the colour of the room, the colour of up to four lamps by how far it is turned towards them.
## Mesh_SetLight 0020c770, Lights_ForObject 001e55b0, Lights_Prepare 001e63e0, Lights_ForObjectPerCorner 001e4b40 of the game (docs/light.md of radiata-decomp). Which things a lamp reaches:
## data/room_lights.json of tools/export_room_lights.py. Places and strengths come from PortShadows, so a wall flickers in step with the shadows people throw. surface.gdshaderinc adds it up.
## Beside the lamps of the room those that people carry (carried_lamps.gd); the meshes only they reach are looked up when the first of them comes.
## Not here: the light from two sides, which no room of the disc has.

const PLACES := 4                  # lamps for one thing
const NEAR := 5                    # lamps worked out for every corner: three points and two spots
const NEAR_NAMES: Array[StringName] = [&"near_at", &"near_way", &"near_colour"]
const MARKS := &"lit_marks"        # group of the figures of spells, missiles and marks that have a mesh lamps can reach
const OFF := 0.0001                # a weaker lamp is off
const STIRS := 2.0                 # centimetres a mesh of somebody may move before its lamps are worked out again: breathing alone makes no other light

static var _all: Variant = null    # the file, once read
static var shines := false         # a lamp is on in the room that is there now: figures of spells built from now on get what light needs at once (made_ready)
static var _changes := 0           # counts every change of the lamps of any room, so that a number stands for one state of them

## A lamp as it is in this round, with everything about it that is the same for all things.
class Lamp:
	var who := 0                   # the bits it counts for
	var node := 0
	var kind := 0                  # 0 shines along its axis from everywhere, 1 a point, 2 a spot
	var from := Vector3.ZERO
	var axis := Vector3.ZERO
	var turned := false            # shines from its place towards the thing, else along its axis
	var strength := 0.0
	var colour := Vector3.ZERO
	var light := Vector3.ZERO      # that times its strength
	var along := Vector3.ZERO      # where the light comes from if it shines along its axis, for the shader
	var always := false            # counts before the others and asks for no least share
	var half := 0.0                # distance at which half is left
	var fade := 0
	var fades := false             # the thing's distance makes it weaker
	var fades_at_all := false      # the bit for it alone, which the end of one that always counts asks for
	var ends := false
	var stops := 0.0               # the share at its reach (PortShadows._least)
	var least := 0.0
	var edge := 0.0                # of the cone, as its squared cosine
	var steep := 0.0               # from there to where it is full


## One thing of the room, or one person, that lamps can reach.
class Part:
	var o: Node3D                  # as it is drawn, null for somebody
	var node := -1                 # of a mesh of somebody: its number in his figure
	var held: Node3D               # what he holds: this mesh as it is drawn
	var meshes: Array = []         # that mesh of somebody; its materials are asked for only from the first light on
	var bits := 0                  # which lamps count for it
	var ball := 0.0                # half its size in centimetres
	var middle := Vector3.ZERO     # of the ball round it, in its own metres; zero for somebody
	var lit := true                # false: only lamps worked out for every corner reach it (Mesh_SetLight, +3e of the head)
	var paints: Array = []         # its materials; for a thing only from the first light on
	var was: Array = []            # what they were told last
	var state := 0                 # the number of the state the lamps were in then, and of those for every corner; only for people
	var near := 0

var _shadows: PortShadows          # knows where the lamps are and how strong
var _turned := {}                  # node of a lamp -> does it shine from its place towards the thing? else along its own axis
var _parts: Array[Part] = []
var _state: Array = []             # lamps as they were in the round before
var _near: Array = []              # and those worked out for every corner
var _known := {}                   # number of a lamp -> it, as a Lamp
var _state_is := 0                 # numbers of these two states
var _near_is := 0
var _far_ones: Array[Lamp] = []    # all of this round but those for every corner
var _near_ones: Array[Lamp] = []   # those for every corner that are on
var _far_bits := 0                 # whom one of them that is on can reach
var _near_bits := 0
var _crowd := false                # more of them are on than one thing can have
var _alike: Array = []             # their sum, once worked out, where all shine alike everywhere
var _id := ""                      # the room
var _room: Room                    # as it is drawn, null for a test
var _carried: PortCarriedLamps     # null = nobody can carry one
var _more := false                 # the meshes only carried lamps reach are among _parts
var _ones: Array[Lamp] = []        # those that are on and do not go by corners
var _common := -1                  # bits all of them have, if they shine alike everywhere


## The lamps of this room, null = nothing is known of lamps. After PortShadows.enter. room: null for a test without things.
static func open(data: String, id: String, room: Room, shadows: PortShadows) -> PortRoomLamps:
	if _all == null:
		var path := data.path_join("room_lights.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {}
	if not _all:
		return null
	var r := PortRoomLamps.new()
	r._shadows = shadows
	r._id = id
	r._room = room
	if PortCarriedLamps.known(data):
		r._carried = PortCarriedLamps.new()
	if not _all.has(id):
		return r
	for n: String in _all[id]["lamps"]:
		r._turned[int(n)] = int(_all[id]["lamps"][n]) != 0
	for n: String in _all[id]["parts"]:
		r._add(int(n), int(_all[id]["parts"][n]), true)
	r.step()
	return r


## One more thing of the room that lamps can reach.
func _add(node: int, bits: int, lit: bool) -> void:
	var o := _room.part(node) if _room else null
	if not o:
		return
	var p := Part.new()
	p.o = o
	p.bits = bits
	p.lit = lit
	if o is MeshInstance3D:
		var box := (o as MeshInstance3D).get_aabb()
		p.ball = box.size.length() * 50 * o.transform.basis.get_scale().length() / sqrt(3)
		p.middle = box.get_center()
	_parts.append(p)


## Once a round before step(): the lamps people carry are where they are now. who: [figure as it is drawn, place in the game's numbers, PortActor] of everybody who is there.
func carry(who: Array) -> void:
	if not _carried or not _carried.step(who):
		return
	_shadows.carry(_carried.rows, _carried.first, _carried.colours)
	_turned.merge(_carried.turned)
	if _more or not _carried.rows:
		return
	_more = true
	var more: Dictionary = PortCarriedLamps._all["rooms"].get(_id, {})
	for how: String in more:
		for n: String in more[how]:
			_add(int(n), int(more[how][n]), how == "lit")


## Once a round, after everything has moved: only what has changed is told to the materials. The lamps for every corner are compared by themselves: when only a carried one has moved, the sums of the
## others stay, and a thing out of its reach is not told anything.
func step() -> void:
	var state := []
	var near := []
	_far_ones = []
	_near_ones = []
	_ones = []
	_alike = []
	_far_bits = 0
	_near_bits = 0
	_common = -1
	for l: Dictionary in _shadows._lamps:
		var one := _as_now(l)
		var on := absf(one.strength) >= OFF
		if int(l["corner"]):
			near.append([one.strength, one.from, one.axis, one.light])
			if on:
				_near_ones.append(one)
				_near_bits |= one.who
			continue
		state.append([one.strength, one.from, one.axis, one.light])
		_far_ones.append(one)
		if not on:
			continue
		_far_bits |= one.who
		_ones.append(one)
		_common &= one.who
		if one.fades or _turned.get(one.node, false):
			_common = 0
	_crowd = _ones.size() > PLACES
	if _crowd:
		_common = 0
	var same := state == _state
	var same_near := near == _near
	_state = state
	_near = near
	if not same or not _state_is:
		_changes += 1
		_state_is = _changes
	if not same_near or not _near_is:
		_changes += 1
		_near_is = _changes
	shines = _far_bits or _near_bits
	for p in _parts:
		var at := _back(p.o.transform.origin)
		var keeps: bool = same and p.was and p.was[0] == at
		if not (keeps and same_near):
			_tell(p, at, keeps)


## This row of the list as it is in this round.
func _as_now(l: Dictionary) -> Lamp:
	var node := int(l["node"])
	if not _known.has(node):
		_known[node] = _lamp(l)
	var one: Lamp = _known[node]
	one.from = _shadows._place(node, l["place"])
	one.axis = _axis(l, one.from)
	one.along = _godot(-one.axis)
	one.strength = _shadows._strength(l)
	one.colour = _shadows._colour(node)
	one.light = one.colour * one.strength
	one.always = _shadows._always.has(l["node"])
	return one


## What stays as it is of such a row.
func _lamp(l: Dictionary) -> Lamp:
	var one := Lamp.new()
	one.who = int(l["who"])
	one.node = int(l["node"])
	one.kind = int(l["kind"])
	one.turned = one.kind and _turned.get(one.node, false)
	one.half = float(l["half"])
	one.fade = int(l["fade"])
	one.fades = int(l["fades"]) and one.fade
	one.fades_at_all = int(l["fades"]) != 0
	one.ends = int(l["ends"]) != 0
	one.stops = PortShadows._least(l)
	one.least = float(l["least"])
	one.edge = cos(deg_to_rad(l["edge"] / 2)) ** 2
	one.steep = maxf(cos(deg_to_rad(l["full"] / 2)) ** 2 - one.edge, 0.00001)
	return one


## Before each picture: people, each mesh by its own zero point, as Mesh_SetLight asks for its lamps (+9c, +ac, +bc): that of Jack's body is 147 cm above his feet, so a lamp under the ceiling comes from
## further aside. What they hold is lit by itself in the same way. who: [figure as it is drawn, place in the game's numbers, PortActor, PortWeapons or null] each; without an actor the place counts.
## Whoever comes from another room still has its lamps, so all are told, also where no lamp is.
func show_people(who: Array) -> void:
	for w: Array in who:
		var figure: Person = w[0]
		if not is_instance_valid(figure):
			continue
		if not figure.has_meta("lamps"):
			figure.set_meta("lamps", _parts_of(figure))
		var a: PortActor = w[2] if w.size() > 2 else null
		for p: Part in figure.get_meta("lamps"):
			_tell_person(p, a.part_at(p.node, w[1]) if a else w[1])
		var arms: PortWeapons = w[3] if w.size() > 3 and is_instance_valid(w[3]) else null
		if arms and arms.is_visible_in_tree():
			if not arms.has_meta("lamps"):
				var all := []
				for arm: Array in arms._arms:
					for p: Part in _parts_of(arm[0]):
						p.held = (arm[0] as Person)._meshes[p.node]
						all.append(p)
				arms.set_meta("lamps", all)
			for p: Part in arms.get_meta("lamps"):
				_tell_person(p, _back(p.held.global_position))


## Can lamps reach a mesh of this figure? Known from the first room on.
static func reach(file: String) -> bool:
	return _all and _all.get("figures", {}).has(file) or PortCarriedLamps._all and PortCarriedLamps._all.get("people", {}).has(file)


## Before each picture, once everything is where it is seen: figures of spells, missiles and marks (mark.gd). They stand in the same scene as people, and each mesh asks for its lamps in the same way
## (Mesh_SetLight 0020c770). all: the group MARKS.
func show_marks(all: Array) -> void:
	var dark := not _far_bits and not _near_bits
	for m: PortMark in all:
		if not m.seen_at or not m.is_visible_in_tree():
			continue
		if not m._figure.has_meta("lamps"):
			if dark:                                     # nobody has lit it yet, and nothing would
				continue
			m._figure.set_meta("lamps", m.lit if m.lit else _parts_of(m._figure))
		for p: Part in m._figure.get_meta("lamps"):
			if p.meshes[0].visible:                      # one that comes back is told in the picture it is seen in again
				_tell_person(p, _back(m.seen_at[p.node].origin))


## The meshes of a new figure that lamps can reach, with materials of its own already: that is most of what the first light on it costs. mark.gd keeps them for its next use.
static func made_ready(figure: Person) -> Array:
	var out := _parts_of(figure)
	for p: Part in out:
		_own_paints(p)
	return out


## They were never told anything: the figure is as new, and so are its materials.
static func forget(parts: Array) -> void:
	for p: Part in parts:
		p.was = []
		p.state = 0
		p.near = 0


## One mesh of somebody, or of what he holds, that is at this place now.
func _tell_person(p: Part, at: Vector3) -> void:
	var keeps := false
	if p.was:
		var near_by: bool = at.distance_to(p.was[0]) < STIRS
		if near_by:
			at = p.was[0]
		keeps = near_by and p.state == _state_is
		if keeps and p.near == _near_is:
			return
	p.state = _state_is
	p.near = _near_is
	_tell(p, at, keeps)


## Meshes of a figure that lamps can reach. The half size is that of a person; it counts only for lamps with an end.
static func _parts_of(figure: Person) -> Array:
	var out := []
	var bits: Dictionary = _all.get("figures", {}).get(str(figure.info.get("file", "")), {})
	for n: String in bits:
		var o: Node3D = figure._meshes.get(int(n))
		if o:
			var p := Part.new()
			p.node = int(n)
			p.bits = int(bits[n])
			p.ball = 100.0
			p.meshes.append(o)
			out.append(p)
	var unlit: Dictionary = PortCarriedLamps._all.get("people", {}).get(str(figure.info.get("file", "")), {}) if PortCarriedLamps._all else {}
	for n: String in unlit:                                  # only a lamp for every corner reaches them
		if figure._meshes.get(int(n)):
			var p := Part.new()
			p.node = int(n)
			p.bits = int(unlit[n])
			p.ball = 100.0
			p.lit = false
			p.meshes.append(figure._meshes[int(n)])
			out.append(p)
	return out


## Works out the lamps for one thing at this place and tells its materials, if they are not the same as before. keeps: its usual lamps are, only those for every corner have changed.
func _tell(p: Part, at: Vector3, keeps := false) -> void:
	var now := [at, p.was[1] if keeps else _sum(at, p.bits, _ones if p.bits & _common else []) if p.lit else [[], []], _corners(at, p)]
	var before := p.was
	p.was = now
	if (before[1] == now[1] and before[2] == now[2]) if before else not (now[1][0] or now[2][0]):
		return
	if not p.paints:
		_own_paints(p)
	var far: bool = not before or before[1] != now[1]
	var from: Array = [_filled(now[1][0], PLACES, Vector3.ZERO), _filled(now[1][1], PLACES, Vector3.ZERO)] if far else []
	for m: ShaderMaterial in p.paints:
		if far:
			if not before or before[1][0].size() != now[1][0].size():
				m.set_shader_parameter(&"lamps", now[1][0].size())
			if not before or before[1][0] != now[1][0]:
				m.set_shader_parameter(&"lamp_from", from[0])
			if not before or before[1][1] != now[1][1]:
				m.set_shader_parameter(&"lamp_colour", from[1])
		if not before or before[2][0].size() != now[2][0].size():
			m.set_shader_parameter(&"near_lamps", now[2][0].size())
		for i in NEAR_NAMES.size():
			if now[2][i] and (not before or before[2][i] != now[2][i]):
				m.set_shader_parameter(NEAR_NAMES[i], _filled(now[2][i], NEAR, Vector4.ZERO))


## The materials it is drawn with, from now on nobody else's.
static func _own_paints(p: Part) -> void:
	for o: Node3D in p.meshes if p.meshes else [p.o]:
		p.paints.append_array(Room.own_materials(o, ""))


## [direction towards each lamp, its colour times its strength here] for a thing at this place. all: lamps that shine alike everywhere, when one sum serves for all (Lights_Prepare); then a spot
## has no cone and no end.
func _sum(at: Vector3, bits: int, all: Array) -> Array:
	if all:
		if not _alike:
			_alike = [all.map(func(l: Lamp) -> Vector3: return l.along), all.map(func(l: Lamp) -> Vector3: return l.light)]
		return _alike
	var out := [[], []]
	if not bits & _far_bits:
		return out
	for x: Array in _chosen(at, bits):
		var l: Lamp = x[0]
		if absf(x[1]) < OFF:
			continue
		out[0].append(_godot((l.from - at).normalized()) if l.turned else l.along)
		out[1].append(l.colour * float(x[1]))
	return out


## The lamps that count for a thing at this place, at most four (Lights_ForObject): [lamp, its strength here] each. The rule of PortShadows._chosen with what is the same
## for all things worked out before; room_lamps_check.gd holds both against each other.
func _chosen(at: Vector3, bits: int) -> Array:
	var on := []
	for l in _far_ones:
		if not l.who & bits:
			continue
		var way := at - l.from
		var cone := 1.0
		if l.kind == 2:
			var c := way.normalized().dot(l.axis)
			cone = clampf((c * c - l.edge) / l.steep, 0, 1) if c > 0 else 0.0
			if cone <= 0 if l.always else cone < l.least:
				continue
		var share := 1.0
		if l.fades or l.ends or _crowd or _far_ones.size() > PLACES:
			var far := way.length() if l.kind else way.dot(l.axis)
			var r := l.half
			share = r * r / (r * r + far * far) if l.fade == 2 else r / (far + r) if l.kind == 0 else r / sqrt(r + far * far)
			if l.ends and share <= l.stops and (not l.always or l.fades_at_all):
				continue
			if _crowd and not l.always and absf(l.strength * cone * share) < l.least:
				continue
		on.append([l, l.strength * cone * (share if l.fades else 1.0), absf(l.strength * cone * share)])
	if on.size() > PLACES:
		on.sort_custom(func(a: Array, b: Array) -> bool: return a[0].always and not b[0].always or a[0].always == b[0].always and (a[2] > b[2] if a[2] != b[2] and not a[0].always else a[0].node < b[0].node))
		on.resize(PLACES)
	return on


## [place and radius, axis and 1 for a spot, colour and the two numbers of the cone's edge ..] of the lamps that are worked out for every corner: three points and two spots, first those that always
## count, then the strongest (Lights_ForObjectPerCorner 001e4b40). What counts is half its strength's distance through the way to the near edge of the ball round the thing: that share has to be above
## the one at its reach, and with the strength not below the lamp's least.
func _corners(at: Vector3, p: Part) -> Array:
	var out := [[], [], []]
	if not p.bits & _near_bits:
		return out
	var many := [0, 0]
	var on := []
	var middle := at if not p.o else _back(p.o.transform * p.middle)
	for l in _near_ones:
		if not l.who & p.bits:
			continue
		var high := l.who & ~0xff
		if high and not high & p.bits:
			continue
		if l.always:
			on.append([INF, on.size(), l])
			continue
		if l.kind == 2 and (middle - l.from).dot(l.axis) + p.ball < 0:      # all of it lies behind the spot
			continue
		var share := l.half / maxf(middle.distance_to(l.from) - p.ball, 0.01)
		if l.ends and share <= l.stops or absf(l.strength * share) < l.least:
			continue
		on.append([absf(l.strength * share), on.size(), l])
	if on.size() > 1:
		on.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or a[0] == b[0] and a[1] < b[1])
	for x: Array in on:
		var l: Lamp = x[2]
		var spot := int(l.kind == 2)
		if many[spot] >= (2 if spot else 3):
			continue
		many[spot] += 1
		var g := _godot(l.from) * 0.01
		var way := _godot(l.axis)
		out[0].append(Vector4(g.x, g.y, g.z, l.half * 0.01))
		out[1].append(Vector4(way.x, way.y, way.z, l.edge if spot else -1.0))
		out[2].append(Vector4(l.light.x, l.light.y, l.light.z, 1 / l.steep))
	return out


## Which way a lamp shines by itself, in the game's numbers.
func _axis(l: Dictionary, from: Vector3) -> Vector3:
	if l["target"]:
		return (_shadows._place(int(l["looks_at"]), l["target"]) - from).normalized()
	return Vector3(l["axis"][0], l["axis"][1], l["axis"][2]).normalized()


## An array of the shader has always the same length.
static func _filled(a: Array, many: int, with: Variant) -> Array:
	var out := a.duplicate()
	while out.size() < many:
		out.append(with)
	return out


## Between the game's axes (y down, z ahead) and Godot's.
static func _godot(v: Vector3) -> Vector3:
	return Vector3(v.x, -v.y, -v.z)


## A place in Godot's metres in the game's centimetres.
static func _back(v: Vector3) -> Vector3:
	return Vector3(v.x, -v.y, -v.z) * 100
