class_name PortPictures
extends RefCounted
## Pictures in a room that slide in whole texels (river edges, waterfalls, chains) or are films (lava, rings in water). Which, and how they go: data/moving_pictures.json of
## tools/export_moving_pictures.py. PictureScroll_Build and PictureStrip_Choose of the game, moved by the tracks 30 to 36 of Motion_SetValues.
## PortMotion tells the time: the room's own motion, the hour for things named WLD_, and an order for those that wait for one.

const OWN := 0                     # goes with the motion of the room
const HOUR := 1                    # with the hour
const ORDER := 2                   # only while a script has it move

## One picture on one thing.
class Moving:
	var node := 0  # of the room's tree
	var goes := OWN  # by which of the three times
	var on: Array = []             # the materials that show it, a list for each palette
	var film := false  # else it slides
	var size := Vector2.ONE        # of the picture, texels
	var tracks: Array = []         # [axis, PortTrack] how far it has slid, texels
	var end := 0                   # of a film: 0 again from the start, 1 back, 2 stays
	var length := 1                # of a round, 1/60 s
	var steps: Array = []          # [lasts, [picture for each palette]]
	var time: PortTrack            # a film whose time has a track of its own, else null
	var now := Vector2i(-1, -1)    # what is shown: the step of the film, or how far it has slid

static var _all: Variant = null    # the file, once read
static var _faces: Variant = null  # the same for figures, face_films.json
static var _films := {}            # picture -> Texture2D

var _moving: Array[Moving] = []


## The moving pictures of a room, null = it has none. id as in data/rooms, info its walk.json.
static func open(data: String, id: String, room: Room, info: Dictionary, mods: Mods) -> PortPictures:
	if _all == null:
		var path := data.path_join("moving_pictures.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {}
	if not _all.has(id):
		return null
	var names: Array = info.get("tree", [])
	var p := PortPictures.new()
	for a: Array in _all[id]:
		var m := Moving.new()
		m.node = int(a[0])
		m.goes = HOUR if m.node < names.size() and str(names[m.node][0]).begins_with("WLD_") else ORDER if int(a[1]) else OWN
		m.film = a[3] == "film"
		for key: String in a[2]:
			m.on.append(Room.own_materials(room.part(m.node), key))
		if m.film:
			m.end = int(a[4])
			m.length = maxi(int(a[5]), 1)
			for s: Array in a[6]:
				m.steps.append([int(s[0]), s[1].map(func(key: String) -> Texture2D: return _picture(data, key, mods))])
			m.time = PortTrack.open(a[7]) if a[7] else null
		else:
			m.size = Vector2(a[4], a[5])
			for t: Array in a[6]:
				m.tracks.append([int(t[0]), PortTrack.open(t.slice(1))])
		p._moving.append(m)
		set_time(m, 0)
	return p


## The films a figure has in its face: number of the shape -> Moving; the strength of the shape is its time (Face_FindShapes). data/face_films.json of tools/export_face_films.py.
static func of_face(data: String, file: String, figure: Person) -> Dictionary:
	if _faces == null:
		var path := data.path_join("face_films.json")
		_faces = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	var out := {}
	var of: Dictionary = _faces.get(file, {})
	for k: String in of:
		var m := Moving.new()
		m.node = int(of[k][0])
		m.film = true
		m.end = 2                                            # it stays at the last picture
		m.length = maxi(int(of[k][2]), 1)
		for key: String in of[k][1]:
			m.on.append(Room.own_materials(figure.part(m.node), key))
		for s: Array in of[k][3]:
			m.steps.append([int(s[0]), s[1].map(func(key: String) -> Texture2D: return _picture(data, key, PortStock.with))])
		set_time(m, 0)
		out[int(k)] = m
	return out


## A picture of a film, from a mod if one has it.
static func _picture(data: String, key: String, mods: Mods) -> Texture2D:
	var path := data.path_join("textures/%s.png" % key)
	if mods:
		path = mods.texture_path(key, path)
	if not _films.has(path):
		_films[path] = PortPaints.of(path) if not Room.bare else null
	return _films[path]


## The room's own motion is at time t (1/60 s).
func own(t: float) -> void:
	for m in _moving:
		if m.goes == OWN:
			set_time(m, t)


## The hour, in the steps of what follows it: 119 a day.
func by_hour(t: float) -> void:
	for m in _moving:
		if m.goes == HOUR:
			set_time(m, t)


## An order moves this node; it counts for things of the room's own motion, too, and comes after it.
func at(node: int, t: float) -> void:
	for m in _moving:
		if m.node == node:
			set_time(m, t)


## Shows picture m as it is at time t.
static func set_time(m: Moving, t: float) -> void:
	var to := Vector2i.ZERO
	if m.film:
		to.x = step_of(m, roundi(m.time.number(t)) if m.time else int(t))
	else:
		for x: Array in m.tracks:
			to[x[0]] = roundi((x[1] as PortTrack).number(t))
		to = Vector2i(posmod(to.x, int(m.size.x)), posmod(to.y, int(m.size.y)))
	if to == m.now:
		return
	m.now = to
	for i in m.on.size():
		for how: ShaderMaterial in m.on[i]:
			if m.film:
				how.set_shader_parameter("picture", m.steps[to.x][1][i])
			else:
				how.set_shader_parameter("shift", Vector2(to) / m.size)


## Which step of a film is shown at a time in 1/60 s (PictureStrip_Choose).
static func step_of(m: Moving, t: int) -> int:
	# PictureStrip_Choose divides the unsigned clock, then adjusts the cycle for negative time.
	var clock := t & 0xffffffff
	var r := clock % m.length
	var round_ := clock / m.length - int(t < 0)
	if round_:
		if m.end == 1 and round_ & 1:
			r = m.length - r - 1
		elif m.end == 2:
			r = m.length - 1 if round_ > 0 else 0
	for i in m.steps.size():
		r -= m.steps[i][0]
		if r < 0:
			return i
	return m.steps.size() - 1


## What is shown now: node -> step of the film or texels it has slid (for checks).
func shown() -> Array:
	return _moving.map(func(m: Moving) -> Array: return [m.node, "film" if m.film else "shift", m.now, m.goes, m.on.map(func(l: Array) -> int: return l.size())])
