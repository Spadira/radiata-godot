class_name PortCarriedLamps
extends RefCounted
## Lamps that somebody carries about: they stand in the file of a figure, not of the room, and go into the same list behind those of the room (Scene_Build 0023a480, kind 2; Lights_Prepare 001e63e0
## walks over all of it in every picture). So Gobrey (207) with his lantern lights walls, things and people as he goes by, and the firework of scene 407 colours the street.
## data/carried_lamps.json of tools/export_carried_lamps.py. PortShadows holds the list, PortRoomLamps brings the light onto the meshes.
## How strong one is, and its colour, the movements say (Motion_SetValues 002203f0, kinds 48 to 55); what none has said stays. Being hidden puts no lamp out: only its strength is asked.

const FIRST := 100000              # numbers of these lamps, above all nodes of a room

static var _all: Variant = null    # the file, once read

## The lamps of one person.
class Carrier:
	var rows: Array = []           # as those of a room (lamps.json), moved along with him
	var colours: Array = []        # of each, as numbers
	var rest: Array = []           # of each: [place, target or null], as they are in the figure
	var nodes: Array = []          # of each, in the figure
	var key := ""                  # set and movement the tracks below belong to
	var tracks: Array = []         # [number of the lamp, what, axis or -1, PortTrack]
	var always: Array = []         # those of the movement that belongs to the figure itself


var rows: Array = []               # all lamps that are carried here now
var colours := {}                  # number of a lamp as text -> its colour
var turned := {}                   # number -> does it shine from its place towards the thing? else along its own axis
var first: Array = []              # numbers of those that count before all others
var _of := {}                      # PortActor -> Carrier
var _next := FIRST                 # number for the next lamp


## The file as it is; {} = there is none, and nobody carries a lamp.
static func known(data: String) -> Dictionary:
	if _all == null:
		var path := data.path_join("carried_lamps.json")
		_all = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	return _all


## Once a round, after everybody has moved. who: [figure as it is drawn, place in the game's numbers, PortActor] of everybody who is there. true = somebody with a lamp has come or gone.
func step(who: Array) -> bool:
	var figures: Dictionary = _all.get("figures", {})
	var here := {}
	for w: Array in who:
		var a := w[2] as PortActor
		if not is_instance_valid(w[0]) or not a or not a._is:
			continue
		var file := str((w[0] as Person).info.get("file", ""))
		if not figures.has(file):
			continue
		here[a] = _of[a] if _of.has(a) else _carrier(file, figures[file])
		_move(here[a], a)
	var other: bool = here.size() != _of.size() or not here.has_all(_of.keys())
	_of = here
	if other:
		rows = []
		first = []
		for c: Carrier in _of.values():
			rows.append_array(c.rows)
			first.append_array(c.rows.filter(func(l: Dictionary) -> bool: return int(l["first"]) != 0).map(func(l: Dictionary) -> int: return l["node"]))
	return other


## Somebody with a lamp has come: rows of his own for the list.
func _carrier(file: String, lamps: Array) -> Carrier:
	var c := Carrier.new()
	for l: Dictionary in lamps:
		var row := l.duplicate()
		row["node"] = _next
		row["looks_at"] = -1                                # its target goes along in the row
		turned[_next] = int(l["turned"]) != 0
		c.nodes.append(int(l["node"]))
		c.rest.append([_godot(l["place"]), _godot(l["target"]) if l["target"] else null])
		c.colours.append(Vector3(l["colour"][0], l["colour"][1], l["colour"][2]))
		c.rows.append(row)
		_next += 1
	c.always = _tracks(c, file.get_slice("_", 0) + "_6_1", "1")
	return c


## His lamps go where he is, and shine as his movement says at this time.
func _move(c: Carrier, a: PortActor) -> void:
	var name: String = a.moves.sets.get(a.moves.now / PortMoves.SET, "")
	var key := (name if "_" in name else name + "_1_1") + " %d" % (a.moves.now % PortMoves.SET)      # the usual movements are part 1, piece 1 of the file
	if key != c.key:
		c.key = key
		c.tracks = _tracks(c, key.get_slice(" ", 0), key.get_slice(" ", 1))
	for t: Array in c.always:
		_set_value(c, t, a.own._time if a.own else float(a.rounds))
	for t: Array in c.tracks:
		_set_value(c, t, maxf(a.moves.time, 0))
	for i in c.rows.size():
		var row: Dictionary = c.rows[i]
		var n: int = c.nodes[i]
		var at: Transform3D = a._is[n] if n < a._is.size() else a._is[0] * Transform3D(Basis(), c.rest[i][0])      # a figure without a body: its nodes stand as in the file
		row["place"] = _game(at.origin)
		if c.rest[i][1] != null:
			row["target"] = _game(a._is[0] * (c.rest[i][1] as Vector3))
		colours[str(row["node"])] = [c.colours[i].x, c.colours[i].y, c.colours[i].z]


## What a movement says about his lamps.
func _tracks(c: Carrier, set_name: String, movement: String) -> Array:
	var out := []
	var nodes: Dictionary = _all.get("moves", {}).get(set_name, {}).get(movement, {})
	for n: String in nodes:
		var i := c.nodes.find(int(n))
		if i >= 0:
			for t: Array in nodes[n]:
				out.append([i, t[0], int(t[1]), PortTrack.open(t[2])])
	return out


## One value of one lamp at this time.
static func _set_value(c: Carrier, t: Array, time: float) -> void:
	var track: PortTrack = t[3]
	if t[1] == "lamp":
		c.rows[t[0]]["strength"] = track.number(time)
	elif t[2] >= 0:
		c.colours[t[0]][t[2]] = track.number(time)
	else:
		c.colours[t[0]] = track.place(time)


## Three numbers of the file, centimetres with y down, in Godot's metres.
static func _godot(v: Array) -> Vector3:
	return Vector3(v[0], -v[1], -v[2]) * 0.01


## The other way round, as a row of the list has it.
static func _game(v: Vector3) -> Array:
	return [v.x * 100, -v.y * 100, -v.z * 100]
