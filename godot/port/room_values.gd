class_name PortRoomValues
extends RefCounted
## What the own movement of a room changes beside places and colours: values of its particles, the strength of its wind, and pictures whose colours go over into others, like the falling stars
## of the last fight, what bends the picture (PortWarp), and things that change their shape (PortRoomShapes). data/room_values.json of tools/export_room_values.py (Motion_SetValues, WindEven_Force, PaletteBlend_Write). PortMotion tells the time, as it does for PortPictures.

const OWN := 0                     # goes with the motion of the room
const HOUR := 1                    # with the hour, for nodes named WLD_
const ORDER := 2                   # only while a script has it move

## One value.
class Change:
	var node := -1                 # of the room's tree
	var goes := OWN                # by which of the three times
	var track: PortTrack
	var put: Callable              # track, time -> the value goes where it belongs

static var _all: Variant = null    # the file, once read

var _changes: Array[Change] = []


## What changes in this room, null = nothing. id as in data/rooms; info: its walk.json; particles: those of the room, or null.
static func open(data: String, id: String, room: Room, info: Dictionary, particles: PortParticles) -> PortRoomValues:
	if _all == null:
		var path := data.path_join("room_values.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {}
	var warps := PortWarp.open(data, id, room)
	var shapes := PortRoomShapes.of(data, id)
	if not _all.has(id) and not warps and not shapes:
		return null
	var from: Dictionary = _all.get(id, {})
	var names: Array = info.get("tree", [])
	var v := PortRoomValues.new()
	var goes := func(n: int, alone: bool) -> int: return HOUR if n < names.size() and str(names[n][0]).begins_with("WLD_") else ORDER if alone else OWN
	for k: String in from.get("sources", {}):
		var n := int(k)
		if particles and particles.sources.has(n):
			var row := _own_row(particles.sources[n])
			for t: Array in from["sources"][k][1]:
				v._add(n, goes.call(n, from["sources"][k][0] != 0), t[1], PortMarkSparks.put.bind(row, t[0]))
	for n: int in warps:
		for t: Array in warps[n].tracks[1]:
			v._add(n, goes.call(n, warps[n].tracks[0] != 0), t[1], warps[n].put.bind(t[0]))
	for k: String in from.get("winds", {}):
		if int(k) < PortHair.winds.size():
			for t: Array in from["winds"][k]:
				v._add(-1, OWN, t[1], _blow.bind(PortHair.winds[int(k)], int(t[0])))
	for k: String in from.get("blends", {}):
		var n := int(k)
		for b: Array in from["blends"][k][1]:
			var on := Room.own_materials(room.part(n), str(b[0]))
			var goal := PortStock.blend_picture(str(b[1]), data) if on else null
			for m: ShaderMaterial in on:
				m.set_shader_parameter("goal", goal)
				m.set_shader_parameter("gone", b[2])         # so it stands until somebody has it move
			if b[3]:
				v._add(n, goes.call(n, from["blends"][k][0] != 0), b[3], _go_over.bind(on))
	for k: String in shapes.get("tracks", {}):
		var n := int(k)
		var on: Array[MeshInstance3D] = []                   # all that have this mesh change with the one that owns it
		for name_: String in shapes["tracks"][k][2] if room else []:
			var o := room.objects.get_node_or_null(NodePath(name_)) as MeshInstance3D
			if o:
				on.append(o)
		if not on:
			continue
		var limits: Array = PortRoomShapes.about(shapes["meshes"], shapes["tracks"][k][2][0])["shapes"]
		for i in limits.size():
			for o in on:
				PortRoomShapes.set_strength(o, i, limits[i], limits[i][1])
		for t: Array in shapes["tracks"][k][1]:
			v._add(n, goes.call(n, shapes["tracks"][k][0] != 0), t[1], _bend.bind(on, int(t[0]), limits[int(t[0])]))
	return v


## The values of a source as a copy of their own, for the file's are shared by all rooms opened from it.
static func _own_row(s: PortParticles.Source) -> Dictionary:
	var file_has := s.row
	s.row = file_has.duplicate(true)
	if s.store and is_same(s.store.row, file_has):
		s.store.row = s.row
	return s.row


## One more value; what needs no order has that of the beginning at once.
func _add(node: int, goes: int, track: Array, put: Callable) -> void:
	var c := Change.new()
	c.node = node
	c.goes = goes
	c.track = PortTrack.open(track)
	c.put = put
	_changes.append(c)
	if goes != ORDER:
		_let(c, 0)


## The motion of the room is at this time (1/60 s).
func own(time: float) -> void:
	for c in _changes:
		if c.goes == OWN:
			_let(c, time)


## The hour, as PortMotion counts it: 119 steps a day.
func by_hour(hour: float) -> void:
	for c in _changes:
		if c.goes == HOUR:
			_let(c, hour)


## An order has this node at this time.
func at(node: int, time: float) -> void:
	for c in _changes:
		if c.goes == ORDER and c.node == node:
			_let(c, time)


## The value of this time goes where it belongs.
func _let(c: Change, time: float) -> void:
	c.put.call(c.track, time)


## Strength (0) or random part (1) of a wind.
static func _blow(track: PortTrack, time: float, wind: Array, which: int) -> void:
	wind[which] = track.number(time)


## How far these objects have gone over into one of their other shapes.
static func _bend(track: PortTrack, time: float, on: Array[MeshInstance3D], which: int, limits: Array) -> void:
	for o in on:
		PortRoomShapes.set_strength(o, which, limits, track.number(time))


## How far the colours of a picture have gone over; the file has percent.
static func _go_over(track: PortTrack, time: float, on: Array) -> void:
	for m: ShaderMaterial in on:
		m.set_shader_parameter("gone", 0.01 * track.number(time))
