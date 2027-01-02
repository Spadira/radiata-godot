class_name PortMissileShapes
extends RefCounted
## Where the striking shapes of a missile or a light are within its figure. They hang on parts of the figure, and those move with its movement: the beam of the Archdemon sweeps far ahead of where it was made.
## (Shapes_HitShapes takes the matrices of both figures as they are posed; for fighters fighter.gd does the same.)

static var _known := {}            # battle/shape_sizes.json of tools/export_shape_sizes.py; {} without the file: then all shapes are as large as the figure's file says
static var _tracks := {}           # [file, movement] -> {[which shape, which number]: PortTrack}
static var _figures := {}          # file -> PortMoves of the figure with its movements, null = it has none
static var _places := {}           # [file, movement, time in whole pictures, movements before] -> {name of a part: Transform3D within the figure, in metres as Godot has it}


## The file. PORT_SHAPE_SIZES=file tries another one.
static func known(folder: String) -> Dictionary:
	var path := PortKnown.tried(folder.path_join("battle/shape_sizes.json"))
	return PortKnown.json(path) if FileAccess.file_exists(path) else {}


## Takes it for a new fight.
static func read(folder: String) -> void:
	_known = known(folder)
	_tracks.clear()


## Another part of that file: "second", "acts" (whom they are of) or {}.
static func part(what: String, whose: Variant) -> Dictionary:
	return _known.get(what, {}).get(str(whose), {})


## Half sides of shape number i of a figure now, a ball has its radius three times: what the movement says (kinds 324 to 331, Motion_SetValues), else as the figure's file has it.
## over: a movement that is laid over the running one, 0 = none.
static func half_sides(file: int, i: int, s: Array, over: int, movement: int, time: float) -> Vector3:
	var out := Vector3(s[3], s[4], s[5])
	for n: int in [movement, over]:
		var all := _tracks_of(file, n)
		if s[2] and all.has([i, 3]):
			out = Vector3.ONE * (all[[i, 3]] as PortTrack).number(time)
		elif not s[2]:
			for k in 3:
				if all.has([i, k]):
					out[k] = (all[[i, k]] as PortTrack).number(time)
	return out


## The tracks of one movement that change sizes.
static func _tracks_of(file: int, movement: int) -> Dictionary:
	var key := [file, movement]
	if not _tracks.has(key):
		var all := {}
		for t: Array in part("sizes", file).get(str(movement), []):
			all[[int(t[0]), int(t[1])]] = PortTrack.open(t[2])
		_tracks[key] = all
	return _tracks[key]


## The sizes of all striking shapes that the movement changes: number -> half sides.
static func sizes(file: int, balls: Array, over: int, movement: int, time: float) -> Dictionary:
	var out := {}
	if part("sizes", file):
		for i in balls.size():
			out[i] = half_sides(file, i, balls[i], over, movement, time)
	return out


## The parts of its tree of shapes at this time of this movement; movement 0 or one it does not have = as those before have left it, or as the figure is made. before: [[movement, picture
## it was left at], ..] in their order; what a later one does not name stays as they put it. Every one that is asked for has its own pose, although all of a file share one figure here. balls: the shapes of missiles.json. Without a file of the figure {}: then they stand where the figure stands.
static func at(folder: String, file: int, balls: Array, movement: int, time: float, before: Array = []) -> Dictionary:
	var key := [folder, file, movement, int(time), before.duplicate()]
	if _places.has(key):
		return _places[key]
	var out := {}
	var moves := _moves_of(folder, file)
	if moves and balls:
		moves.rest()
		for x: Array in before + [[movement, int(time)]]:
			if moves.has(x[0]):
				moves.begin(x[0])
				moves.time = minf(x[1], moves.moves[x[0]].length)
				moves.pose()
		var all := moves.matrices(Vector3.ZERO, 0.0)
		for name: String in PortShapeTree.of_figure(folder, file, balls).map(func(p: PortShapeTree.Part) -> String: return p.name):
			var n := moves.numbered(name)
			if n >= 0:
				out[name] = all[n]
	_places[key] = out
	return out


## The figure's parts and movements, opened once.
static func _moves_of(folder: String, file: int) -> PortMoves:
	var key := [folder, file]
	if not _figures.has(key):
		var m: PortMoves = null
		if FileAccess.file_exists(folder.path_join("persons/%d/person.gltf" % file)):      # most have no movements of their own, only those of a missile (set 5.1)
			m = PortMoves.open(folder, str(file))
			if m and FileAccess.file_exists(folder.path_join("moves/%d_5_1.json" % file)):
				m.add(folder, 0, "%d_5_1" % file)
		_figures[key] = m
	return _figures[key]
