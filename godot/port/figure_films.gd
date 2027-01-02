class_name PortFigureFilms
extends RefCounted
## Pictures on a figure that are films and that its movements play: the little men over somebody confused, what writhes on a monster, the smoke round Dwight.
## Tracks 33 to 36 of Motion_SetValues tell the time of the film, PictureStrip_Choose picks the picture. data/orders/figure_films.json of tools/export_figure_films.py.
## The same for pictures that movements shift in whole texels (tracks 30 to 32, PictureScroll_Build 0026a920): the clouds round Cepheid, the shine on Quasar's mane, running water. Those are in
## data/surface_more.json, `texels` (tools/export_surface_more.py); there a track is a list of [axis, PortTrack].
## PortOwn has them step, once a round after the pose. Lids and mouths that the face moves stay with PortFace: Face_Update writes them after the movement, so it always wins.

static var _all := {}  # the file, once read
static var _faces := {}  # scripts/heads.json: whose face moves

var _films := {}  # name of the film (its node and picture) -> PortPictures.Moving
var _shifts := {}  # sets of movements -> movement -> name of the picture -> its tracks as in the file
var _tracks := {}  # "set/movement" -> name of the film -> PortTrack, or null = the time of the movement itself
var _own := {}  # the same for the movement the figure makes all the time
var _length := 0.0  # of that one, rounds
var _time := 0.0  # where it is, rounds


## The films of a figure. file: figure and clothes, such as "1138_1". null = its movements play none.
static func open(data: String, file: String, figure: Person) -> PortFigureFilms:
	if not _all:
		var path := data.path_join("orders/figure_films.json")
		_all = PortKnown.json(path) if FileAccess.file_exists(path) else {films = {}, sets = {}, own = {}}
		path = data.path_join("scripts/heads.json")
		_faces = PortKnown.json(path) if FileAccess.file_exists(path) else {}
	if not figure:
		return null
	var texels: Dictionary = PortSurfaceMore.of(data, "figures", file).get("texels", {})
	if not _all.films.has(file) and not texels:
		return null
	var number := file.get_slice("_", 0)
	var face := not (_faces.get(file, _faces.get(number, {})).get("face", []) as Array).is_empty()
	var f := PortFigureFilms.new()
	for n: String in _all.films.get(file, {}):
		var of: Array = _all.films[file][n]
		if of[6] and face:
			continue
		var m := PortPictures.Moving.new()
		m.node = int(of[0])
		m.film = true
		m.end = int(of[2])
		m.length = maxi(int(of[3]), 1)
		for i: int in of[1].size():
			var on := Room.own_materials(figure.part(m.node), of[1][i])
			m.on.append(on if int(of[5][i]) < 0 else on.slice(int(of[5][i]), int(of[5][i]) + 1))      # several films can begin with the same picture
		for s: Array in of[4]:
			m.steps.append([int(s[0]), s[1].map(func(key: String) -> Texture2D: return PortPictures._picture(data, key, PortStock.with))])
		PortPictures.set_time(m, 0)
		f._films[n] = m
	for n: String in texels.get("of", {}):
		var of: Array = texels.of[n]
		var m := PortPictures.Moving.new()
		m.node = int(of[0])
		m.size = Vector2(of[2], of[3])
		for key: String in of[1]:
			m.on.append(Room.own_materials(figure.part(m.node), key))
		f._films[n] = m
	if not f._films:
		return null
	f._shifts = texels.get("sets", {})
	if _all.own.has(file):
		f._length = _all.own[file]
		var clothes := int(file.get_slice("_", 1)) if "_" in file else 0
		f._own = f._of("%s_6_%d" % [number, clothes + 1], 1)
	if texels:
		f._length = maxf(f._length, texels.length)
		f._own.merge(f._of(texels.own, 1))
	return f


## What movement n of a set says of films: name of the film -> its track, null = the time of the movement; and of shifted pictures: name -> [[axis, track], ..].
func _of(set_name: String, n: int) -> Dictionary:
	var out := {}
	var from: Dictionary = _all.sets.get(set_name, {}).get(str(n), {})
	for k: String in from:
		out[k] = PortTrack.open(from[k]) if from[k] else null
	from = _shifts.get(set_name, {}).get(str(n), {})
	for k: String in from:
		out[k] = from[k].map(func(t: Array) -> Array: return [int(t[0]), PortTrack.open(t.slice(1))])
	return out


## One round, after the pose. The movement the figure makes all the time comes last and wins, until another one is laid over it for good (Player_StartSecond).
## jumped: nothing is drawn between the last place and this, so no time goes by.
func step(moves: PortMoves, jumped := false) -> void:
	var key := "%s/%d" % [moves.sets.get(moves.now / PortMoves.SET, ""), moves.now % PortMoves.SET]
	if not _tracks.has(key):
		_tracks[key] = _of(key.get_slice("/", 0), moves.now % PortMoves.SET)
	_play(_tracks[key], maxf(moves.time, 0))
	if moves.showing_second():
		_own = {}
	if _own:
		if not jumped:
			_time = fmod(_time + 1, _length) if _length else 0.0
		_play(_own, _time)


## For what has no other movement, a weapon: the movement it makes all the time is at this round.
func at(rounds: float) -> void:
	_time = fmod(rounds, _length) if _length else 0.0
	_play(_own, _time)


## Sets the films that these tracks name to where they are at time t (rounds). The others stay as they were.
func _play(tracks: Dictionary, t: float) -> void:
	for n: String in tracks:
		if _films.has(n) and tracks[n] is Array:
			_films[n].tracks = tracks[n]
			PortPictures.set_time(_films[n], t)
		elif _films.has(n):
			var track: PortTrack = tracks[n]
			PortPictures.set_time(_films[n], roundi(track.number(t)) if track else t)
