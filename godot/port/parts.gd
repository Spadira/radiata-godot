class_name PortParts
extends RefCounted
## Parts of somebody that are only there for a while: the stone and the star of a healing, food in a hand. A movement says how solid they are; what it does not name stays as it was.
## battle/parts.json of tools/export_parts.py, and parts_own.json of tools/export_parts_own.py for the movements of a figure's own file: wings of beetles;
## switched.json of tools/export_switched.py has those that no movement ever shows. parts_story.json of tools/export_parts_story.py: effects that scenes and rooms bring as somebody.

static var _all := {}  # battle/parts.json, read once

var _data := ""                     # folder of the game's data
var _nodes := {}                   # name -> [node, there or not, colour, clear, how it turns to the camera]
var _hides := {}                   # set of movements -> movement -> parts that are gone once it is left (beside_fights.json)
var _under := {}                   # name -> names of what it hangs on whose opacity counts for it too
var _turning := {}                 # node -> how it turns to the camera, of effects that scenes bring as somebody; what hangs on it goes along (turn)
var _last := ["", "", -1]          # set, movement and how often one was begun, of the last picture
var _tracks := {}                  # set and movement -> name -> what -> PortTrack


## null = he has no such parts.
static func open(data: String, file: String, figure: Person) -> PortParts:
	if not _all:
		var path := data.path_join("battle/parts.json")
		_all = PortKnown.json(path) if FileAccess.file_exists(path) else {first = {}, turn = {}, sets = {}}
		_all = _all.duplicate()
		if FileAccess.file_exists(data.path_join("battle/parts_more.json")):
			var more: Dictionary = PortKnown.json(data.path_join("battle/parts_more.json"))
			for k: String in ["first", "turn"]:
				_all[k] = _all[k].merged(more[k])
			_all.more = more.more
		if FileAccess.file_exists(data.path_join("battle/parts_story.json")):
			var story: Dictionary = PortKnown.json(data.path_join("battle/parts_story.json"))
			_all.sets = _all.sets.merged(story.sets)
			_all.first = _all.first.duplicate()
			for of: String in story.first:                   # the lists for fights have some of these figures too, with fewer parts or none
				var there: Array = _all.first.get(of, [])
				_all.first[of] = there + story.first[of].filter(func(n: String) -> bool: return not n in there)
			_all.under = story.under
			_all.story = story.sets
		var turning := data.path_join("battle/parts_story_turn.json")
		_all.turning = PortKnown.json(turning) if FileAccess.file_exists(turning) else {}
		_all.own = PortKnown.json(data.path_join("battle/parts_own.json")) if FileAccess.file_exists(data.path_join("battle/parts_own.json")) else {}
		_all.off = PortKnown.json(data.path_join("switched.json")).get("figures", {}) if FileAccess.file_exists(data.path_join("switched.json")) else {}
	var number := file.get_slice("_", 0)
	if not figure or not _all.first.has(number) and not _all.own.has(number) and not _all.off.has(file) and not _all.get("story", {}).has(number + "_5_1"):
		return null
	var p := PortParts.new()
	p._data = data
	p._under = _all.get("under", {}).get(number, {})
	for n: String in _all.turning.get(number, {}):
		p._turning[figure.info["nodes"].find(n)] = int(_all.turning[number][n])
	p._hides = PortKnown.json(PortKnown.tried(data.path_join("battle/beside_fights.json"))).get("hides", {})
	for n: String in _all.first.get(number, []):
		p._know(n, figure, number, 0.0)
	for n: String in _all.off.get(file, []):                 # what the file of this very outfit hides (mark 8 of the node and an opacity below one half)
		if not p._nodes.has(n):
			p._know(n, figure, number, 0.0)
	return p


## Notes a part of the figure by its name n: its node, how solid it is (0 to 1), its colour, how clear, and how it turns to the camera (as PortFacing.towards). number = file of the figure.
func _know(n: String, figure: Person, number: String, solid: float) -> void:
	_nodes[n] = [figure.info["nodes"].find(n), solid, Vector3.ONE, 1.0, 0 if _turning else int(_all.turn.get(number, {}).get(n, 0))]


## Gives the parts that turn to the camera its angles as their OWN turn (Object_FaceCamera 001ce5a0), so that what hangs on them goes along: the gleam of a knife hangs on a plane that is never seen.
## What such a part hangs on keeps the axes of the room if it hangs on something itself (CounterTurn_Add 0026ded0). Returns node -> its turn by the movement, to be put back.
func turn(moves: PortMoves, figure: Person) -> Dictionary:
	var before := {}
	var eye := figure.get_viewport().get_camera_3d() if _turning and figure.is_inside_tree() else null
	if not eye:
		return before
	var angles := eye.global_basis.get_euler()
	for i: int in _turning:
		if i < 0 or i >= moves.turn.size():
			continue
		var on := moves.parent[i]
		if on >= 0 and moves.parent[on] >= 0:
			moves.upright[on] = true
		var t := moves.turn[i]
		before[i] = t
		var own := Basis(Quaternion(-t.x, t.y, t.z, t.w).normalized()).get_euler()
		var q := Basis.from_euler(PortFacing.towards(own, angles, _turning[i])).get_rotation_quaternion()
		moves.turn[i] = Quaternion(-q.x, q.y, q.z, q.w)
	return before


## [how solid 0 to 1, colour, how clear 0 to 1] one of them has now; what is none of them is plainly there.
func tone(node: int) -> Array:
	for p: Array in _nodes.values():
		if p[0] == node:
			return [p[1], p[2], p[3]]
	return [1.0, Vector3.ONE, 1.0]


## The number of the figure these movements belong to, without its clothes.
static func figure_of(moves: PortMoves) -> String:
	return moves._file.get_slice("_", 0)


## Is that there on which part n hangs, 0 or 1? Only for those whose opacity counts for it (bit 9 of +14 of the node).
func _above(n: String) -> float:
	for on: String in _under.get(n, []):
		if _nodes.has(on) and _nodes[on][1] <= 0:
			return 0.0
	return 1.0


## Another movement begins: the end of the script beside the last one takes the food or the stone out of his hand, also if he was struck in the middle of it (command 32).
func _left(of: String, number: String, begun: int) -> void:
	if _last == [of, number, begun]:
		return
	for n: String in _hides.get(_last[0], {}).get(_last[1], []):
		if _nodes.has(n):
			_nodes[n][1] = 0.0
	_last = [of, number, begun]


## as it is at this moment of the movement; clear = of the whole figure; lent = [set, movement] if this one comes from somebody else
func show(moves: PortMoves, figure: Person, clear: float, lent := []) -> void:
	var of: String = lent[0] if lent else moves.sets.get(moves.now / PortMoves.SET, "")
	var number := str(int(lent[1])) if lent else str(moves.now % PortMoves.SET)
	var time := maxf(moves.time, 0)
	_left(of, number, moves.begun)
	if "_4_" in of:                                      # the poses after a fight: a healing the end of the fight cut off is over. Ours, not looked up in the original
		for n: String in _all.first.get(of.get_slice("_", 0), []):
			_nodes[n][1] = 0.0
	var named: Dictionary = _all.sets.get(of, {}).get(number, {})
	if not lent and moves.now < PortMoves.SET and not "_" in of:      # what stands in his own file; in a fight place 0 holds his set for fights instead
		of = figure_of(moves)
		named = _all.own.get(of, {}).get(number, {})
	var more: Dictionary = _all.get("more", {}).get(of, {}).get(number, {})
	if more:
		named = named.merged(more)
	for n: String in named:
		if not _nodes.has(n):
			_know(n, figure, of.get_slice("_", 0), 1.0)
		var key := of + number + n
		if not _tracks.has(key):
			_tracks[key] = {}
			for what: String in named[n]:
				_tracks[key][what] = PortTrack.open(named[n][what])
		var t: Dictionary = _tracks[key]
		if t.has("solid"):
			_nodes[n][1] = PortPaint.there(t["solid"].number(time))
		if t.has("colour"):
			_nodes[n][2] = t["colour"].place(time)
		elif t.has("solid"):
			_nodes[n][2] = Vector3.ONE
		_nodes[n][3] = t["clear"].number(time) if t.has("clear") else 1.0
	for n: String in PortPartSlides.parts(_data, of, number):
		if not _nodes.has(n):
			_know(n, figure, of.get_slice("_", 0), 1.0)
		_nodes[n][2] = PortPartSlides.put(PortPartSlides.of(_data, of, number, n), time, figure, _nodes[n][0], _nodes[n][2])
	var eye := figure.get_viewport().get_camera_3d()
	for n: String in _nodes:
		var p: Array = _nodes[n]
		if not figure._meshes.has(p[0]):
			continue
		var c: Vector3 = p[2] * 64
		var o: Node3D = figure._meshes[p[0]]
		Room.tint(o, PackedByteArray([clampi(int(c.x), 0, 255), clampi(int(c.y), 0, 255), clampi(int(c.z), 0, 255), clampi(int(p[1] * p[3] * _above(n) * clear * 64), 0, 255)]), 0)
		o.set_meta("faded", false)
		var part: Array = figure._parts[p[0]]
		if p[4] and o.visible and eye and part.size() == 1:
			var angles := eye.global_basis.get_euler()
			var own: Vector3 = part[0].transform.basis.get_euler()
			part[0].transform.basis = Basis.from_euler(PortFacing.towards(own, angles, p[4])).scaled_local(part[0].transform.basis.get_scale())
