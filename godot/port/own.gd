class_name PortOwn
extends RefCounted
## The movement that belongs to a figure itself and runs without end over whatever else it does: wings that shimmer, water that runs over a body, rings that turn.
## Movement 1 of kind 6 in place 7 of the original (Actor_LoadModel); another one laid over takes its place for good (Player_StartSecond).
## What stands still in it (a track with one key) is only written when it begins: the running movement wins over it wherever it names the same value.
## Seen in the original's memory: figure 2050, flames round whoever strikes, is made invisible by such a track and shown by each of its movements.
## Also the colours that single movements give to a part of a mesh. own_moves.json of tools/export_own.py.

const ITS_NAME := {"colour": "colour", "colour a": "clear", "opacity": "solid"}      # a track here -> the same in the list of a mark

static var _all := {}
static var _folder := ""
static var _blend_folder := ""
var _source_tints := {}
static var _blends: Variant = null  # blend_moves.json of tools/export_blend_moves.py, once read

var _length := 0.0
var _once := false                 # it stands still at its end instead of running without one
var _time := 0.0
var _was := 0.0
var _tracks := {}                  # node -> [[what, axis, PortTrack]]
var _tints := {}                   # movement -> node -> the same
var _angles := {}
var _tint := {}                    # node -> the colour its marked batches have
var _colour := {}
var _slide := {}
var _marked := {}                  # node -> does it have such batches?
var _over := {}                    # node -> [[number of a blend, PortTrack]]: colours of its pictures that go over into others by themselves
var _figure: Person
var films: PortFigureFilms         # pictures its movements play like a film or shift in whole texels; null = none


## Reads own_moves.json once; without the file nobody has a movement of his own.
static func _known(data: String) -> void:
	if not _all or _folder != data:
		_folder = data
		var path := data.path_join("own_moves.json")
		_all = PortKnown.json(path) if FileAccess.file_exists(path) else {own = {}, tints = {}}
		path = data.path_join("scripts/figures.json")
		var worn: Dictionary = PortKnown.json(path) if FileAccess.file_exists(path) else {}
		for who: String in worn:                         # the file counts clothes by their number, 1, 3, 5, and figures one after the other
			for n: String in worn[who]:
				var by_number := "%s_%d" % [str(worn[who][n]).get_slice("_", 0), int(n) - 1]
				if _all.own.has(by_number) and not _all.own.has(worn[who][n]):
					_all.own[worn[who][n]] = _all.own[by_number]


## Whether the data say the colours of the marked surfaces of rooms, too; older ones do not.
static func knows_rooms() -> bool:
	return _all.has("rooms")


## node -> tint of the meshes of a room that can be tinted, before any movement.
static func of_room(folder: String) -> Dictionary:
	_known(folder.path_join("../..").simplify_path())
	var out := {}
	var from: Dictionary = _all.get("rooms", {}).get(folder.get_file(), {})
	for n: String in from:
		out[int(n)] = Vector4(from[n][0], from[n][1], from[n][2], from[n][3])
	return out


## null = the figure has nothing of the kind.
static func open(data: String, file: String, figure: Person) -> PortOwn:
	if not figure or not file:
		return null
	_known(data)
	var number := file.get_slice("_", 0) + "_"
	var mine: Array = _all.own.get(file, [])
	var first: Dictionary = _all.get("first", {}).get(file, {})
	var goes := _going_over(data, file)
	var plays := PortFigureFilms.open(data, file, figure)
	if not plays and not mine and not first and not goes and not _all.tints.keys().any(func(s: String) -> bool: return s.begins_with(number)):
		return null
	var o := PortOwn.new()
	o._figure = figure
	o._source_tints = _all.tints
	o.films = plays
	if mine:
		o._length = maxf(mine[0], 1)
		o._tracks = o._opened(mine[1])
	if goes:
		o._length = maxf(o._length, goes[0])
		for n: String in goes[1]:
			o._over[figure.info["nodes"].find(n)] = goes[1][n].map(func(t: Array) -> Array: return [int(t[0]), PortTrack.open(t[1])])
	for i: int in figure.nodes_with_mesh():
		o._marked[i] = figure.has_own(i)
	for n: String in first:
		o._tint[figure.info["nodes"].find(n)] = Vector4(first[n][0], first[n][1], first[n][2], first[n][3])
	return o


## What a figure needs for a movement laid over it by somebody: a new one with what `first` has of colours and films, and without its movement; first: null = it had none.
static func over_all(first: PortOwn, figure: Person) -> PortOwn:
	var o := PortOwn.new()
	o._figure = figure
	if first:
		o._source_tints = first._source_tints
		o.films = first.films
		o._tint = first._tint.duplicate()
		o._marked = first._marked
	return o


## [length, node -> tracks] of the blends in the figure's own movement, [] = none.
static func _going_over(data: String, file: String) -> Array:
	if _blends == null or _blend_folder != data:
		_blend_folder = data
		var path := data.path_join("blend_moves.json")
		_blends = JSON.parse_string(FileAccess.get_file_as_string(path))["own"] if FileAccess.file_exists(path) else {}
	return _blends.get(file, [])


## Do colours of its pictures go over by themselves?
func goes_over() -> bool:
	return not _over.is_empty()


## How far each blend of node i has gone, at u of the way between the last two rounds: number -> 0 to 1.
func over(i: int, u := 1.0) -> Dictionary:
	var out := {}
	for t: Array in _over.get(i, []):
		out[t[0]] = 0.01 * t[1].number(between(u))
	return out


## Another lasting movement takes the place of this one, from its beginning: [length in rounds, node -> tracks]. once: it stays at its end.
func change(one: Array, once := false) -> void:
	_length = maxf(one[0], 1)
	_once = once
	_time = 0
	_was = 0
	_angles.clear()
	_tracks = _opened(one[1])
	_over = {}


## Tracks out of the file, by the number of the node of this figure; nodes it does not have are left out.
func _opened(from: Dictionary) -> Dictionary:
	var out := {}
	for n: String in from:
		var i: int = _figure.info["nodes"].find(n)
		if i >= 0:
			out[i] = from[n].map(func(t: Array) -> Array: return [t[0], int(t[1]), PortTrack.open(t.slice(2))])
	return out


## For what has no other movement: weapons.
func at(rounds: float) -> void:
	_time = fmod(rounds, _length) if _length else 0.0
	_was = _time
	if films:
		films.at(rounds)


## A round in which it stands still.
func rest(moves: PortMoves) -> void:
	_was = _time
	lay(moves, _time)


## One round, after the pose of the movement that runs.
func step(moves: PortMoves, jumped := false) -> void:
	_was = _time
	if not jumped:
		_time += 1
		if _once:
			_time = minf(_time, _length)
		elif _time > _length:
			_time = fmod(_time, _length)
			_was = _time
	if films:
		films.step(moves, jumped)
	if moves.showing_second():
		_tracks = {}
	lay(moves, _time)


## Rounds of this movement at u (0 to 1) of the way between the last two rounds.
func between(u: float) -> float:
	return lerpf(_was, _time, u)


## Puts places, turns and sizes of this movement at `time` (rounds) over the pose the figure has.
func lay(moves: PortMoves, time: float) -> void:
	for i: int in _tracks:
		for t: Array in _tracks[i]:
			if (t[2] as PortTrack).still() and moves.names(i, t[0]):
				continue
			match t[0]:
				"place":
					if t[1] < 0:
						moves.place[i] = t[2].place(time)
					else:
						moves.place[i][t[1]] = t[2].number(time)
				"size":
					if t[1] < 0:
						moves.size[i] = t[2].place(time)
					else:
						moves.size[i][t[1]] = t[2].number(time)
				"turn":
					if t[1] < 0:
						moves.turn[i] = t[2].turn(time)
					else:
						var a: Vector3 = _angles.get(i, Vector3.ZERO)
						a[t[1]] = t[2].number(time)
						_angles[i] = a
						if t[1] == 2:  # Motion_SetValues cases 12/13 commit on Z only.
							moves.turn[i] = Quaternion(Vector3.DOWN, a.y) * Quaternion(Vector3.FORWARD, a.z) * Quaternion(Vector3.LEFT, a.x)


## Does the running movement say the same of node i as track t? named: what it says.
static func _names(named: Dictionary, i: int, t: Array) -> bool:
	return named.get(i, []).any(func(o: Array) -> bool: return o[0] == t[0] and (o[1] == t[1] or o[1] < 0 or t[1] < 0))


## For figures that colour their parts themselves (spells, missiles): node -> what -> value at u of the way between the last two rounds.
## what is colour (Vector3), clear or solid (opacity by the colour and of the object; both are multiplied); it takes the place of what the running movement says. Pictures slide at once.
## parts: node -> what the running movement says itself of its colours; moved: nodes whose picture it lets drift.
func look(moves: PortMoves, u: float, parts := {}, moved := {}) -> Dictionary:
	var out := {}
	var named := _of_now(moves)
	for i: int in named:
		for t: Array in named[i]:
			_note(i, t, maxf(moves.time, 0))
	var time := between(u)
	for i: int in _tracks:
		for t: Array in _tracks[i]:
			if (t[2] as PortTrack).still() and (t[0] == "drift" and moved.has(i) or parts.get(i, {}).has(ITS_NAME.get(t[0], "")) or _names(named, i, t)):
				continue
			match t[0]:
				"colour":
					var row: Dictionary = out.get_or_add(i, {})
					if t[1] < 0:
						row.colour = t[2].place(time)
					else:
						var c: Vector3 = row.get("colour", Vector3.ONE)
						c[t[1]] = t[2].number(time)
						row.colour = c
				"colour a": out.get_or_add(i, {}).clear = t[2].number(time)
				"opacity": out.get_or_add(i, {}).solid = t[2].number(time)
				_: _note(i, t, time)
	for i: int in _slide:
		for which: StringName in _slide[i]:
			_figure.slides(i, _slide[i][which], which)
	return out


## The colour that node i of such a figure gets: c (its colour and opacity, 1 = as it is) times the tint of its file and movements.
## If only some of its pieces have that tint, they are coloured here and c comes back as it was.
func tinted(i: int, c: Vector4) -> Vector4:
	if not _tint.has(i):
		return c
	if not _marked.get(i, false):
		return c * _tint[i]
	_figure.colour(i, Room.word(c * _tint[i]))
	return c


## The colours and sliding pictures, u of the way between the last two rounds. clear = how solid the whole figure is.
func show(moves: PortMoves, clear := 1.0, u := 1.0) -> void:
	var named: Dictionary = _of_now(moves) if moves else {}
	for i: int in named:
		for t: Array in named[i]:
			_note(i, t, maxf(moves.time, 0))
	var at := lerpf(_was, _time, u)
	for i: int in _tracks:
		for t: Array in _tracks[i]:
			if not (t[2] as PortTrack).still() or not _names(named, i, t):
				_note(i, t, at)
	for i: int in _colour:
		_put(i, _colour[i] * (Vector4.ONE if _marked.get(i, false) else _tint.get(i, Vector4.ONE)), clear)
	for i: int in _tint:
		if _marked.get(i, false):
			var whole: Vector4 = _colour.get(i, Vector4.ONE) * _tint[i]
			_figure.colour(i, Room.word(Vector4(whole.x, whole.y, whole.z, whole.w * clear)))
		elif not _colour.has(i):
			_put(i, _tint[i], clear)
	for i: int in _slide:
		for which: StringName in _slide[i]:
			_figure.slides(i, _slide[i][which], which)


## The colours the running movement gives to parts of the mesh, opened once for each movement.
func _of_now(moves: PortMoves) -> Dictionary:
	if not _tints.has(moves.now):
		var set_name: String = moves.sets.get(moves.now / PortMoves.SET, "")
		_tints[moves.now] = _opened(_source_tints.get(set_name, {}).get(str(moves.now % PortMoves.SET), {}))
	return _tints[moves.now]


## Puts the value of one track at this time into _tint, _colour or _slide. t: [what, axis (below 0 = all three), PortTrack].
func _note(i: int, t: Array, time: float) -> void:
	match t[0]:
		"tint", "colour":
			var all := _tint if t[0] == "tint" else _colour
			var c: Vector4 = all.get(i, Vector4.ONE)
			if t[1] < 0:
				var v: Vector3 = t[2].place(time)
				c = Vector4(v.x, v.y, v.z, c.w)
			else:
				c[t[1]] = t[2].number(time)
			all[i] = c
		"tint a", "colour a", "opacity":
			var all := _tint if t[0] == "tint a" else _colour
			var c: Vector4 = all.get(i, Vector4.ONE)
			c.w = t[2].number(time)
			all[i] = c
		"slide", "drift", "stream":
			var by: Dictionary = _slide.get_or_add(i, {})
			var s: Vector2 = by.get(StringName(t[0]), Vector2.ZERO)
			s[t[1]] = t[2].number(time)
			by[StringName(t[0])] = s


## Gives a part its colour, 1 = as it is, and how solid it is; clear: how solid the whole figure is.
func _put(i: int, c: Vector4, clear: float) -> void:
	var o := _figure.part(i)
	if o:
		var b := PackedByteArray([0, 0, 0, 0])
		b.encode_u32(0, Room.word(Vector4(c.x, c.y, c.z, c.w * clear)))
		Room.tint(o, b, 0)
		o.set_meta("faded", false)
