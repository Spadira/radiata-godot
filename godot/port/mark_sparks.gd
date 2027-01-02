class_name PortMarkSparks
extends Node3D
## The particles of a figure that only shows something (mark.gd): a blow's white balls, fire and dust of spells. Its movement says from round to round how many a source gives and with what
## speed, size and colour new ones are born; what is born already is not touched by it (Motion_SetValues 002203f0). Also how far the pictures of its parts are shifted.
## battle/marks_more.json (tools/export_marks_more.py), particles/f_FILE.json (tools/export_particles.py).

static var _all := {}              # marks_more.json, read once
static var _bodies := {}           # figure_sparks.json and story_sparks.json, read once: set of movements -> movement -> node -> tracks

var particles: PortParticles       # null = it has none, or there is no window
var _tracks := {}                  # movement -> node -> [[what, PortTrack], ..]
var _always := {}                  # node -> tracks of the movement that runs with a living figure all the time
var _set := ""                      # name of the set the figure's own movements come from: FIGURE_6_1
var _laid := {}                    # number -> node -> tracks: those of that set a script has laid over him (laid_moves.gd)
var _key := ""                     # set and movement whose tracks stand in _tracks, for a living figure
var _rows := {}                    # node -> values of its source as the file has them
var _rates := {}                   # node -> how many a second its movement says now
var stretched := {}                # node -> how many times as large its particles are born, and grow, as the movement says
var _places := {}                  # node of a source -> where it is now, as the game counts


## file: number of the figure. null = nothing of it is known and it has no particles.
static func open(data: String, mods: Mods, file: String) -> PortMarkSparks:
	if not _all and FileAccess.file_exists(PortKnown.tried(data.path_join("battle/marks_more.json"))):
		_all = PortKnown.json(PortKnown.tried(data.path_join("battle/marks_more.json"))).duplicate()
		if FileAccess.file_exists(data.path_join("battle/marks_films.json")):               # those of the volty attacks, by the same exporter
			_all.merge(PortKnown.json(data.path_join("battle/marks_films.json")))
	var found := PortParticles.open(data, "f_" + file, mods)
	if not found and not _all.has(file):
		return null
	var s := PortMarkSparks.new()
	for movement: String in _all.get(file, {}):
		var nodes := {}
		for node: String in _all[file][movement]:
			nodes[int(node)] = _all[file][movement][node].map(func(t: Array) -> Array: return [t[0], PortTrack.open(t[1])])
		s._tracks[int(movement)] = nodes
	s.particles = found
	if found:
		for n: int in found.sources:
			var source: PortParticles.Source = found.sources[n]
			s._rows[n] = source.row
			source.row = source.row.duplicate(true)              # each figure has values of its own
			if source.store and is_same(source.store.row, s._rows[n]):
				source.store.row = source.row
		found.where = func(n: int) -> Variant: return s._places.get(n)
		found.rate_now = func(n: int) -> float: return s._rates.get(n, NAN)
		s.add_child(found)
	return s


## The particles of a living figure: flames of a burning creature, breath, dust of wings. null = it has none. Its movements come from many sets, so what they say about the particles is looked up
## by the name of the set (body_step). data/figure_sparks.json, for things of the story data/story_sparks.json (tools/export_figure_sparks.py).
static func of_body(data: String, mods: Mods, file: String) -> PortMarkSparks:
	if not knows(data, file):
		return null
	var s := open(data, mods, file)
	if not s:
		return null
	if not s.particles:
		s.free()  # open() can return a tracks-only node. No body will adopt it.
		return null
	if not _bodies:
		_bodies = PortKnown.json(data.path_join("figure_sparks.json")).duplicate()
		_bodies.merge(PortKnown.json(data.path_join("story_sparks.json")))      # things of the story
	s._tracks = {}
	s._set = file.get_slice("_", 0) + "_6_1"
	s._always = _opened(_bodies.get(s._set, {}).get("1", {}))
	return s


## These belong to a copy of a figure: sources and store of its own, empty, with the values the first one has now. By slips of the original some come from the wrong place (Emitter_CopyFrom 001f8c80)
## and the lamps of the room count for nothing (Particles_CopyFrom 00200240). was: those of the first, null = as in the file.
func copied(was: PortMarkSparks) -> void:
	for n: int in _rows:
		var from: Dictionary = was._rows[n] if was and was._rows.has(n) else _rows[n]
		if was and was.particles and was.particles.sources.has(n):
			from = was.particles.sources[n].row
		_rows[n] = slipped(from)
		particles.sources[n].row.merge((_rows[n] as Dictionary).duplicate(true), true)
	if was:
		_rates = was._rates.duplicate()


## The values of a source as its copy gets them: the chance of the speed is the size of the shape, and speed and acceleration of the circling are its angles and radii.
static func slipped(row: Dictionary) -> Dictionary:
	var r := row.duplicate(true)
	r["light_share"] = 0.0
	if int(row["shape"]):                                # a point has no size: what the original finds there nobody has set
		var size: Array = row["size_of_shape"]
		r["way_speed_pm"] = size[0]
		if not int(row["way"]) in [2, 6]:                    # a cone has its chance beside its speed, copied right
			r["speed_pm"] = [size[0], size[2], 0.0] if int(row["shape"]) == 5 else size.duplicate()
	for x: Array in [["circle_speed", "circle"], ["circle_acc", "circle"], ["radius_speed", "radius"], ["radius_acc", "radius"]]:
		r[x[0]] = (row[x[1]] as Array).duplicate()
		if (row[x[0] + "_pm"] as Array).any(func(v: float) -> bool: return v != 0):      # chance only where the file wants it
			r[x[0] + "_pm"] = (row[x[1] + "_pm"] as Array).duplicate()
	return r


## Has this figure particles?
static func knows(data: String, file: String) -> bool:
	return FileAccess.file_exists(data.path_join("particles").path_join("f_" + file + ".json"))


## Node -> tracks, out of the text of the file.
static func _opened(nodes: Dictionary) -> Dictionary:
	var out := {}
	for node: String in nodes:
		out[int(node)] = nodes[node].map(func(t: Array) -> Array: return [t[0], PortTrack.open(t[1])])
	return out


## One round of a living figure. moves: what it does; always: time in the movement that belongs to the figure itself; at: where its nodes are now; gives: something new is born.
func body_step(moves: PortMoves, always: float, at: Array[Transform3D], gives: bool) -> void:
	var set_name: String = moves.sets.get(moves.now / PortMoves.SET, "")
	var key := (set_name if "_" in set_name else set_name + "_1_1") + " %d" % (moves.now % PortMoves.SET)      # the usual movements of the first outfit are part 1, piece 1 of its file
	if key != _key:
		_key = key
		_tracks = {0: _opened(_bodies.get(key.get_slice(" ", 0), {}).get(key.get_slice(" ", 1), {}))}
	var over := _always
	if moves.showing_second():                                       # a script's one ends the endless one for good (Player_StartSecond); the last values stay
		_always = {}
		over = {}
		var laid := moves.own_laid
		if laid and laid.showing():
			always = laid.time()
			if not _laid.has(laid.number):
				_laid[laid.number] = _opened(_bodies.get(_set, {}).get(str(laid.number), {}))
			over = _laid[laid.number]
	for n: int in over:
		if _rows.has(n):
			for t: Array in over[n]:
				_give(n, t[0], t[1], always)
	var places := {}
	for n: int in nodes():                                 # those of the meshes that some are born on too: wings folded up small
		if n < at.size():
			places[n] = at[n]
		else:                                              # a figure without a body: nothing is known of its nodes but where they stand in the file
			places[n] = at[0] * in_figure(n)
	step(0, maxf(moves.time, 0), places, gives)


## The figure is there anew: its sources have the values of the file again and nothing of the last time is left.
func begin() -> void:
	_rates.clear()
	if not particles:
		return
	for n: int in _rows:
		var source: PortParticles.Source = particles.sources[n]
		source.row.merge((_rows[n] as Dictionary).duplicate(true), true)
		source.rest = 0
		source.time = 0
	for t in particles.stores:
		t.ends.fill(-1)
		t.rows.fill(0)
		t.fresh = true


## As it was opened, for another use of its figure (PortMark.as_new).
func as_new() -> void:
	begin()
	_places.clear()
	stretched.clear()
	_key = ""
	if not particles:
		return
	for n: int in _rows:                                 # also without what a movement has added to them
		var row: Dictionary = particles.sources[n].row
		row.clear()
		row.merge((_rows[n] as Dictionary).duplicate(true))
	particles.as_new()


## One round. movement at time (1/60 s); places: node -> Transform3D in Godot's room; gives: nothing is born any more when false.
func step(movement: int, time: float, places: Dictionary, gives := true) -> void:
	if not particles:
		return
	for n: int in nodes():
		if places.has(n):
			_places[n] = _as_the_game(places[n])
	for n: int in _rows:
		particles.sources[n].on = gives
	for n: int in _tracks.get(movement, {}):
		if _rows.has(n):
			for t: Array in _tracks[movement][n]:
				_give(n, t[0], t[1], time)
			if stretched.has(n):                         # after the movement, which says all four anew in each round, and before anything is born
				for what: String in ["size", "size_speed"]:
					particles.sources[n].row[what] = (particles.sources[n].row[what] as Array).map(func(x: float) -> float: return x * stretched[n])
	particles.step()


## Particles that are still seen.
func alive() -> bool:
	if particles:
		for t in particles.stores:
			for end in t.ends:
				if end >= t.now:
					return true
	return false


## How far the pictures of the figure's parts are shifted at this time: node -> Vector2, in widths and heights.
func shifts(movement: int, time: float) -> Dictionary:
	var out := {}
	for n: int in _tracks.get(movement, {}):
		for t: Array in _tracks[movement][n]:
			if (t[0] as String).begins_with("drift"):
				var by: Vector2 = out.get(n, Vector2.ZERO)
				by[int((t[0] as String).get_slice(".", 1))] = (t[1] as PortTrack).number(time)
				out[n] = by
	return out


## Nodes with a source, and those of the meshes that some are born on.
func nodes() -> Array:
	return particles.nodes() if particles else _rows.keys()


## Where node n stands in the figure by the file, in the axes of Godot.
func in_figure(n: int) -> Transform3D:
	var p := particles.fixed_of(n)
	return Transform3D(PortWindTube.FLIP * p.basis * PortWindTube.FLIP, Vector3(p.origin.x, -p.origin.y, -p.origin.z) * 0.01)


## One value of source n. The game keeps speed, its chance and the share by the distance in one vector for all ways of speed; the file has fields of their own for ways 3 to 5 and 7.
func _give(n: int, what: String, track: PortTrack, time: float) -> void:
	if what == "rate":
		_rates[n] = track.number(time)
	elif not what.begins_with("drift"):
		put(track, time, particles.sources[n].row, what)


## The same for the values of one source; also for those of a room (room_values.gd).
static func put(track: PortTrack, time: float, row: Dictionary, what: String) -> void:
	var field := what.get_slice(".", 0)
	var which := what.get_slice(".", 1) if what.contains(".") else ""
	var way := int(row["way"])
	if which == "all":                                       # the same for three; where it is a share of the speed, that
		var v := track.number(time)
		row["acceleration"] = [v, v, v]
		row["acc_share"] = v
	elif which:
		var v := track.number(time)
		if way in [3, 4, 5, 7] and what == "speed.0":
			row["way_speed"] = v
		elif way in [3, 4, 5, 7] and what == "speed_pm.0":
			row["way_speed_pm"] = v
		elif way in [4, 7] and what == "speed.2":
			row["way_far"] = v
		else:
			row[field][int(which)] = v
	elif row[field] is Array:
		var v := track.place(time)
		if field in ["speed", "speed_pm"] and way in [3, 4, 5]:
			row["way_speed" if field == "speed" else "way_speed_pm"] = v.x
			if field == "speed":
				row["way_far"] = v.z
		elif field in ["speed", "speed_pm"] and way == 7:    # only the height
			row[field][1] = v.y
		elif field == "size_of_shape" and int(row["shape"]) == 5:        # a cone: opening angle and height
			row[field] = [v.x, row[field][1], v.y]
		else:
			for i in 3:
				row[field][i] = v[i]
			if field == "acceleration":
				row["acc_share"] = v.x
			elif field == "colour_pm":                       # a slip of the original: the opacity itself becomes its chance
				row[field][3] = row["colour"][3]
	else:
		row[field] = track.number(time) if not field in ["first_picture", "more_pictures", "picture_step"] else floorf(track.number(time) + 0.5)


## A place in Godot's room as the game counts: cm, y down, z ahead.
static func _as_the_game(t: Transform3D) -> Transform3D:
	var b := t.basis
	return Transform3D(Vector3(b.x.x, -b.x.y, -b.x.z), Vector3(-b.y.x, b.y.y, b.y.z), Vector3(-b.z.x, b.z.y, b.z.z), Vector3(t.origin.x, -t.origin.y, -t.origin.z) * 100)
