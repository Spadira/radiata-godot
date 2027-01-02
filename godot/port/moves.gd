class_name PortMoves
extends RefCounted
## All movements of one figure out of data/moves/<file>.json, and playing them: Player_Advance and Player_Next of the game.

var _second: Move                  # a movement laid over the one that runs
var _second_number := 0            # and its number
var _second_time := 0.0  # where it is; below 0 it glides in
var _second_shown := 0.0           # the time this round shows: the one before its clock went on (Player_Advance)
var _second_over := false          # this round shows its last pose, then it is gone
var _second_from := 0.0  # the stretch that is played
var _second_until := 0.0  # its end
var _second_times := 0  # repeats left, -1 = for ever
var _second_speed := 1.0  # rounds of it in one round
var _second_glide := 0.0  # rounds it glides in
var _second_place: Array[Vector3] = []  # pose at the beginning of that glide
var _second_turn: Array[Quaternion] = []  # and the turns
var _second_size: Array[Vector3] = []  # and the sizes
var halted := false                # a script stopped it: he stays as he is until the next movement
const WAY := "MoveBox"             # what moves this node is the way over the ground

## One movement: its tracks by the node they move, and the way it makes over the ground.
class Move:
	var length := 0.0  # rounds
	var places := {}               # number of the node -> PortTrack
	var turns := {}  # the same for turns
	var sizes := {}  # and for sizes
	var faces := {}                # node of the mesh -> [[which change of its face, PortTrack]]: how strong it is, percent
	var hangs := {}                # node -> PortHangs: what it hangs on, for the few parts that change hands
	var way: PortTrack  # over the ground, null = it makes none
	var turns_way: PortTrack  # the turn of the same node; it is no part of the figure and goes to whoever makes the movement (turned)
	var leads: Variant = null      # [[which hair of the figure, PortTrack], ..]: how strictly it follows this movement; null = not looked up
	var _sorted := false  # the four lists below are made
	var _placed: Array = []        # [node, PortTrack] of what moves
	var _turned: Array = []  # the same for turns
	var _still_places: Array = []  # and [node, value] of what has only one key
	var _still_turns: Array = []  # and here

	## Parts what moves from what stands, so that a pose only works out what changes.
	func _sort() -> void:
		_sorted = true
		for i: int in places:
			if places[i].still():
				_still_places.append([i, places[i].place(0)])
			else:
				_placed.append([i, places[i]])
		for i: int in turns:
			if turns[i].still():
				_still_turns.append([i, turns[i].turn(0)])
			else:
				_turned.append([i, turns[i]])

	## It begins anew: tracks whose times are jumbled look for their keys from the first one on again.
	func forget() -> void:
		for of: Dictionary in [places, turns]:
			for t: PortTrack in of.values():
				t.forget()

	var _pack: Pack                # it still lies packed; which of its tracks, for whose nodes
	var _first := 0  # first track in the pack
	var _count := 0  # how many
	var _nodes := {}  # name -> node of the figure

	## Unpacks its tracks, when it is played for the first time.
	func open() -> void:
		if not _pack:
			return
		var p := _pack
		_pack = null
		for n in range(_first, _first + _count):
			var o := n * 9
			var name: String = p.names[p.tracks[o]]
			var i: int = _nodes.get(name, -1)
			if i < 0:
				continue
			var track := PortTrack.packed(p.tracks[o + 2], p.tracks[o + 3], p.tracks[o + 4], p.floats, p.tracks[o + 5], p.tracks[o + 6], p.tracks[o + 7])
			match p.tracks[o + 1]:
				0:
					if name == WAY:
						way = track
					places[i] = track
				1:
					if name == WAY:
						turns_way = track
					else:
						turns[i] = track
				2: sizes[i] = track
				3: faces.get_or_add(i, []).append([p.tracks[o + 8], track])

	## How far the node of the way has turned at time t, radians, positive towards +x of the game like a heading. 0 for a movement whose way does not turn;
	## a track with one key is none (docs/motions.md of radiata-decomp, "The way over the ground").
	func turn_at(t: float) -> float:
		open()
		if not turns_way or turns_way.still():
			return 0.0
		var q := turns_way.turn(t)                       # kept the other way round, as the files have it
		return -2 * atan2(q.y, q.w)

	## Where the way over the ground has got to at time t.
	func way_at(t: float) -> Vector3:
		open()
		return way.place(t) if way else Vector3.ZERO

## A file of tools/pack_moves.py.
class Pack:
	var names: Array = []  # of nodes
	var tracks: PackedInt32Array  # nine numbers each: name, what, how it goes on, keys and where they begin
	var floats: PackedFloat32Array  # times and values of all keys

const SET := 1000                  # movement n of the set in place p has the number p * SET + n

const MOST := 150                  # sets kept; 60 rooms one after the other read about 75

static var _read := {}             # file of movements and figure -> its moves, so that each is read only once; the one used last stands last

static var _tasks := {}            # figure -> [number of the task, what it has read]
static var _none := {}             # sets there are no files of
static var _held := {}             # what movements hold for scripts: set -> movement -> node -> [form, before, after, keys] (tools/export_move_numbers.py)
static var _trees := {}            # figure -> [parent, numbers, place, turn, size] of its nodes, as its file has them

var moves := {}                    # number -> Move
var sets := {}                     # place -> name of the set that was added there
var _numbers := {}                 # name -> node
var _file := ""  # figure and clothes
var parent := PackedInt32Array()   # what every node of the figure hangs on now, -1 = nothing; a movement can change it
var line := PackedInt32Array()     # all nodes, each after the one it hangs on
var strengths := {}                # Vector2i(node of a mesh, number of a change of its face) -> percent, of all a movement has ever set; it stays when the movement is over
var place: Array[Vector3] = []     # of every node now, under its parent
var turn: Array[Quaternion] = []   # as the files have it: the inverse
var size: Array[Vector3] = []  # scale of every node now
var now := 0                       # the movement that runs, 0 = none
var lifts := false                 # up and down is left to whoever moves him, as his way over the ground is: those who fly, and who stands on the floor or is thrown in a fight
var time := 0.0                    # below 0: gliding in
var speed := 1.0  # rounds of the movement in one round
var fresh := false  # ordered in this round before anybody has moved: the next step only shows its start
var ended := false                 # set by step() when a movement came to its end and nothing repeats it
var end_at := INF                  # an order ends the running movement here, before its own end; rounds
var put := [0, 0.0]                # how often a script has set the time of a running movement, and to what the last time
var leaps_from := -1.0             # the time from which on this movement lifts its figure in a fight, -1 = as its keys stand
var _wound := -1                   # `begun` of the movement whose time was set back
var began_at := 0.0                # the time it began with, rounds; below 0 with a glide
var begun := 0                     # how many movements have begun; a script beside a movement starts anew when it changes
var left_at := 0.0                 # where the movement before was when this one began, at most its end; what was due until then in the script beside it still comes
var whole_loops := 0               # complete intervening passes for the timed script
var loop_from := 0.0
var loop_end := 0.0
var repeats := false               # the running one has only begun anew, by the same order
var jumped := 0                    # a script has put it to another time: 1 just now, 2 this round begins there instead of going on
var _glide := 0.0  # rounds it glides in
var _place: Array[Vector3] = []    # where the glide began
var _size: Array[Vector3] = []     # and how large each part was then
var _turn: Array[Quaternion] = []  # and turned
var _strengths := {}               # and how strong the changes of the face were
var _from := Vector3.ZERO          # way per 1/60 s at the beginning and at the end of the glide
var _to := Vector3.ZERO  # at its end
var _last := Vector3.ZERO          # way of the last round
var turned := 0.0                  # how far the movement itself has turned in the last round, radians; whoever takes his turn from it adds it to his heading
var own_laid: PortLaidMoves              # those of the figure itself that a script can lay over; null = it has none
var _stands: Move                  # the movement whose still parts are where they belong
var own_size := {}                 # nodes for which the size of what they hang on does not count (bits 6 to 8 of +20c are off); figures of effects fill this, others once a script gives them a size (bones_keep_size)
var _bones_free := false           # bones_keep_size has been asked for
var upright := {}                  # nodes that keep the axes of the room, however what they hang on is turned (CounterTurn_Add); only figures of effects fill this
var hair: PortHair                 # what hangs and swings on the figure; null = nothing
var _leading := {}                 # set -> movement -> node of a hair -> [form, before, after, keys]: how strictly it follows (tools/export_move_hair.py)


## The movements of one figure (data/persons/FILE): its nodes, and its own set in place 0. What a thread has read already is taken from there.
static func open(data: String, file: String) -> PortMoves:
	_finish(file)
	if not _trees.has(file):
		_trees[file] = _tree_of(data, file)
	var m := PortMoves.new()
	var t: Array = _trees[file]
	m.parent = t[0].duplicate()
	m._line_up()
	m._numbers = t[1]
	m.place.assign(t[2])
	m.turn.assign(t[3])
	m.size.assign(t[4])
	m._file = file
	m.own_laid = PortLaidMoves.open(data, file)
	m.hair = PortHair.open(data, file)
	m._leading = PortKnown.json(data.path_join("moves_hair.json")) if m.hair else {}
	m.add(data, 0, usual(data, file))
	return m


## The name of the usual movements of a figure. Many outfits have their own, made for their bones (Actor_LoadModelKind); the others share those of the first one (tools/export_usual_moves.py).
static func usual(data: String, file: String) -> String:
	return PortKnown.json(data.path_join("scripts/usual_moves.json")).get(file, file.get_slice("_", 0))


## Has another thread read the nodes of this figure and these sets of movements.
static func order(data: String, file: String, names: Array) -> void:
	names = names.filter(func(n: String) -> bool: return not _read.has(n + " " + file))
	if not names or _tasks.has(file) and not WorkerThreadPool.is_task_completed(_tasks[file][0]):
		return
	_finish(file)
	PortHangs.read(data)
	names = names.filter(func(n: String) -> bool: return not _read.has(n + " " + file) and not _none.has(n))
	if not names:
		return
	var out := []
	var tree: Array = _trees.get(file, [])
	_tasks[file] = [WorkerThreadPool.add_task(func() -> void:
		var of := tree if tree else _tree_of(data, file)
		var all := {}
		for n: String in names:
			all[n] = _set_of(data, n, of[1])
		out.append_array([of, all])), out]


## Is another thread at this figure's nodes and movements? Then an order for it would be left out.
static func reading(file: String) -> bool:
	return _tasks.has(file) and not WorkerThreadPool.is_task_completed(_tasks[file][0])


## What was read so belongs to all from here on.
static func _finish(file: String) -> void:
	if not _tasks.has(file):
		return
	var t: Array = _tasks[file]
	_tasks.erase(file)
	PortStock.wait(t[0])
	if not _trees.has(file):
		_trees[file] = t[1][0]
	for n: String in t[1][1]:
		var all: Dictionary = t[1][1][n]
		if not all:
			_none[n] = true
		elif not _read.has(n + " " + file):
			_keep(n + " " + file, all)


## Keeps a set as the newest. Is that one too many, the one longest unused goes; who still moves by it holds it himself.
static func _keep(key: String, all: Dictionary) -> void:
	_read.erase(key)
	_read[key] = all
	if _read.size() > MOST:
		_read.erase(_read.keys()[0])


## The nodes of a figure in the numbers of the game: centimetres, y downwards, turns inverted. The model's file has them as Godot does.
static func _tree_of(data: String, file: String) -> Array:
	var parents := PackedInt32Array()
	var places: Array[Vector3] = []
	var turns: Array[Quaternion] = []
	var large: Array[Vector3] = []
	var gltf: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("persons/%s/person.gltf" % file)))
	var names: Array = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("persons/%s/person.json" % file)))["nodes"]
	var number := {}
	parents.resize(names.size())
	parents.fill(-1)
	for i in names.size():
		var n: Dictionary = gltf["nodes"][i]
		if not number.has(names[i]):
			number[names[i]] = i
		for c: float in n.get("children", []):
			if c < names.size():
				parents[int(c)] = i
		var p: Array = n.get("translation", [0, 0, 0])
		var q: Array = n.get("rotation", [0, 0, 0, 1])
		var s: Array = n.get("scale", [1, 1, 1])
		places.append(Vector3(p[0], -p[1], -p[2]) * 100)
		turns.append(Quaternion(-q[0], q[1], q[2], q[3]))
		large.append(Vector3(s[0], s[1], s[2]))
	return [parents, number, places, turns, large]


## What node n hangs on in the figure's file, whatever a movement hangs it on meanwhile; -1 = on nothing.
func parent_of(n: int) -> int:
	var all: Array = _trees.get(_file, [])
	return all[0][n] if all and n >= 0 and n < all[0].size() else -1


## Of a figure without anything to see: sounds and sparks of a scene hang on such ones.
static func empty() -> PortMoves:
	var m := PortMoves.new()
	m.parent = PackedInt32Array([-1])
	m.line = PackedInt32Array([0])
	m.place.append(Vector3.ZERO)
	m.turn.append(Quaternion.IDENTITY)
	m.size.append(Vector3.ONE)
	return m


## Another set of movements for one of the eight places. false = there is no such file.
func add(data: String, in_place: int, name: String) -> bool:
	for k: int in moves.keys():
		if in_place and k / SET == in_place and k != now:      # the one he is in stays until he leaves it; in place 0 the usual ones stay underneath: some sets have no standing
			moves.erase(k)
	var key := name + " " + _file
	if not _read.has(key):
		_finish(_file)
	if not _read.has(key):
		PortHangs.read(data)
		var all := _set_of(data, name, _numbers)
		if not all:
			return false
		_keep(key, all)
	return _add(key, in_place, name)


## {} = there is no such file. What is set one axis at a time stands in a file of its own (port/axes.gd), and so does what parts hang on (port/hangs.gd).
static func _set_of(data: String, name: String, numbers: Dictionary) -> Dictionary:
	var all := _whole_of(data, name, numbers)
	if all:
		PortAxes.add_to(all, data, name, numbers)
		PortHangs.add_to(all, name, numbers)
	return all


## The set without those tracks, packed or not.
static func _whole_of(data: String, name: String, numbers: Dictionary) -> Dictionary:
	var path := data.path_join("moves/%s.json" % name)
	var words := ""
	var packed := {} if Mods.content.has(path) else _packed(data.path_join("moves_packed/%s.moves" % name), path, numbers)
	if packed:
		return packed
	if FileAccess.file_exists(path):
		words = FileAccess.get_file_as_string(path)
	elif FileAccess.file_exists(path + ".gz"):           # those of fights
		words = FileAccess.get_file_as_bytes(path + ".gz").decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	elif not Mods.content.has(path):
		return {}
	var all: Variant = Mods.content.read(path, words)
	if not all is Dictionary:
		return {}
	var out := {}
	for k: String in all:
		out[int(k)] = _move(all[k], numbers)
	return out


## The moves of a packed file, each opened when it is needed. {} = there is none, or what it was made of is newer.
static func _packed(path: String, from: String, numbers: Dictionary) -> Dictionary:
	var made := FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
	if not made or FileAccess.file_exists(from) and FileAccess.get_modified_time(from) > made or FileAccess.file_exists(from + ".gz") and FileAccess.get_modified_time(from + ".gz") > made:
		return {}
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 24 or b.slice(0, 4).get_string_from_ascii() != "MOV1":
		return {}
	var head := b.slice(4, 24).to_int32_array()
	var p := Pack.new()
	p.names = JSON.parse_string(b.slice(24, 24 + head[4]).get_string_from_utf8())
	var at := 24 + head[4]
	var lengths := b.slice(at, at + head[1] * 8).to_float64_array()
	at += head[1] * 8
	var list := b.slice(at, at + head[1] * 16).to_int32_array()
	at += head[1] * 16
	p.tracks = b.slice(at, at + head[2] * 36).to_int32_array()
	p.floats = b.slice(at + head[2] * 36).to_float32_array()
	var out := {}
	for i in head[1]:
		var one := Move.new()
		one.length = lengths[i]
		one._pack = p
		one._first = list[i * 4 + 1]
		one._count = list[i * 4 + 2]
		one._nodes = numbers
		out[list[i * 4]] = one
	return out


## Lays a set that has been read into its place.
func _add(key: String, in_place: int, name: String) -> bool:
	sets[in_place] = name
	var all: Dictionary = _read[key]
	_keep(key, all)
	for k: int in all:
		moves[in_place * SET + k] = all[k]
	return true


## One movement of a file that is not packed; tracks for nodes this figure does not have are left out.
static func _move(from: Dictionary, numbers: Dictionary) -> Move:
	var one := Move.new()
	one.length = from["length"]
	for t: Array in from["tracks"]:
		var i: int = numbers.get(t[0], -1)
		if i < 0:
			continue
		var track := PortTrack.open(t.slice(2))
		match t[1]:
			"place":
				if t[0] == WAY:
					one.way = track
				one.places[i] = track
			"turn":
				if t[0] == WAY:
					one.turns_way = track
				else:
					one.turns[i] = track
			"size": one.sizes[i] = track
			"face": one.faces.get_or_add(i, []).append([int(t[6]), track])
	return one


## Number of the node with this name, -1 = there is none.
func numbered(name: String) -> int:
	return _numbers.get(name, -1)


## The number the running movement holds for scripts at this moment, for one node; 0 = none (Player_AskNumber).
func held(data: String, node: String) -> float:
	if not _held.has(data):
		_held[data] = PortKnown.json(data.path_join("moves_numbers.json"))
	var t: Array = _held[data].get(sets.get(now / SET, ""), {}).get(str(now % SET), {}).get(node, [])
	return PortTrack.open(t).number(maxf(time, 0)) + 0.01 if t else 0.0


## Where the camera of a live picture hangs: at the node BustupBase, stands = all nodes in the room. While the movement holds 1 or more for that node it has the height of Bip01, so that who sits down or bows stays in his picture;
## and it stands straight unless the movement turns it (TalkPortrait_HoldBody 002ef650). Without such a node it is the figure itself.
func bust_base(data: String, stands: Array[Transform3D]) -> Transform3D:
	var base := numbered("BustupBase")
	if base < 0 or base >= stands.size():
		return stands[0].orthonormalized()
	var under := stands[parent[base]] if parent[base] >= 0 else Transform3D.IDENTITY
	var own := under.affine_inverse() * stands[base]
	if held(data, "BustupBase") >= 1:
		var body := maxi(numbered("Bip01"), 0)
		own.origin.y = (stands[parent[body]].affine_inverse() * stands[body] if parent[body] >= 0 else stands[body]).origin.y
	if moves.has(now) and not moves[now].turns.has(base):
		own.basis = Basis.IDENTITY
	return (under * own).orthonormalized()


## The kind of the set the running movement comes from: 1 what everybody has, 2 his work, 5 and others what a scene or a script has added (ActorValue_MotionKind).
func kind_of_set() -> int:
	var name: String = sets.get(now / SET, "")
	return int(name.get_slice("_", 1)) if name.count("_") == 2 else 1


## Is there a movement with this number? n of the set in place p is p * 1000 + n.
func has(number: int) -> bool:
	return moves.has(number)


## Movement -> pictures it takes to get there when nobody says how many; what is not named begins at once. Only a lesson of the story asks for it (fight_scene.gd).
var eases := {}


## The next movement. glide = pictures it takes to get there from the present pose; over = time left from the one before; still = he makes no way during the glide.
func begin(number: int, glide := 0.0, over := 0.0, still := false) -> void:
	if not moves.has(number):
		return
	var next: Move = moves[number]
	next.open()
	if glide == 0 and number != now:
		glide = eases.get(number, 0.0)
	left_at = minf(time, end()) if moves.has(now) else 0.0      # the set of the one before may have been taken away
	repeats = false
	jumped = 0
	begun += 1
	end_at = INF
	_from = _last
	# As in the original: how fast the new way is gets asked at the time of the OLD movement, so it is mostly 0 and he stands during the glide.
	_to = next.way_at(time + 1) - next.way_at(time)
	if still:
		_from = Vector3.ZERO
		_to = Vector3.ZERO
	if number != now or glide:                       # the same one again without a glide keeps its curves (Player_Next)
		next.forget()
	if next.faces:
		_strengths = strengths.duplicate()
	now = number
	halted = false
	ended = false
	fresh = false
	_glide = glide
	_place = place.duplicate()
	_size = size.duplicate()
	_turn = turn.duplicate()
	time = over - glide
	began_at = time


## In fights (jump() below is that of rooms and scenes): its script sets the time of the movement that runs: it goes on from there, also when that is earlier. It does not begin anew, so what its script did at an earlier time is not done again (Cmd24_MotionSpeed, bit 2).
func go_to(t: float) -> void:
	if t < time:
		_wound = begun
	put = [put[0] + 1, t]
	time = t
	ended = false


## Has the time of the running movement been set back?
func wound() -> bool:
	return _wound == begun


## Puts the running movement to another time; it goes on from there in the next round, and the script beside it with it (command 24, bit 2; +c6 bit 0 of the player).
func jump(to: float) -> void:
	if now:
		time = to
		jumped = 1
		ended = false


## Lays another movement over the one that runs: what it names it moves, the rest stays (Player_StartSecond). until 0 = to its end; times -1 = for ever.
func lay_over(number: int, glide: float, from: float, until: float, times: int, speed_of: float) -> void:
	if not moves.has(number):
		return
	end_second()
	var m: Move = moves[number]
	m.open()
	var long := maxf(m.length, 1)
	_second = m
	_second_number = number
	_second_from = from
	_second_until = minf(until, long) if until > 0 else long
	_second_times = times
	_second_speed = speed_of
	_second_glide = 0.0 if from else absf(glide)
	_second_time = from - _second_glide
	_second_shown = _second_time
	_second_over = false
	_second_place = place.duplicate()
	_second_turn = turn.duplicate()
	_second_size = size.duplicate()


## Does the running movement say something of node i? what: place, turn or size.
func names(i: int, what: String) -> bool:
	var m: Move = moves.get(now)
	return m != null and ({"place": m.places, "turn": m.turns, "size": m.sizes}[what] as Dictionary).has(i) if what in ["place", "turn", "size"] else false


## Node -> its name, for all of the figure.
func node_names() -> Dictionary:
	var out := {}
	for n: String in _numbers:
		out[_numbers[n]] = n
	return out


## Does another movement lie over the one that runs?
func laid() -> bool:
	return _second != null and not _second_over or own_laid != null and own_laid.runs()


## Includes the terminal picture, even after the actor is free to continue.
func showing_second() -> bool:
	return _second != null or own_laid != null and own_laid.showing()


## Takes the laid-over movement away; the still parts of the one below are set anew.
func end_second() -> void:
	if own_laid:
		own_laid.end()
	if _second:
		_second = null
		_stands = null


## Puts the laid-over movement on the pose, gliding in at first. The way over the ground stays with the one below.
func _pose_second() -> void:
	var t := _second_shown
	var u := 1 + t / _second_glide if t < 0 and _second_glide > 0 else 1.0
	for i: int in _second.places:
		if i != _numbers.get(WAY, -1):
			place[i] = _second.places[i].place_in(_second_place[i], u) if u < 1 else _second.places[i].place(t)
	for i: int in _second.turns:
		turn[i] = _second.turns[i].turn_in(_second_turn[i], u) if u < 1 else _second.turns[i].turn(t)
	for i: int in _second.sizes:
		size[i] = _second.sizes[i].place_in(_second_size[i], u) if u < 1 else _second.sizes[i].place(t)
	if _second.hangs:
		_hand_on(_second, t)
	_stands = null


## `count` rounds of it, with its repeats. It shows the time it is at, and its clock goes on behind that; its last pose is shown for a round, then it goes (Player_Advance 0028cbb0).
func _step_second(count: float) -> void:
	if not count:                                        # the clock stands: nothing moves
		return
	if _second_over:
		_second = null
		_stands = null
		return
	_second_shown = _second_time
	if _second_time == _second_until and not _second_times:
		_second_over = true
		if own_laid:                                     # what lies over it in the same way ends with it (Player_EndSecond)
			own_laid.end()
		return
	_second_time += _second_speed * count
	if _second_time >= _second_until:
		if not _second_times:
			_second_time = _second_until
			return
		_second_time = repeat_time(_second_time, _second_from, _second_until)
		if _second_times > 0:
			_second_times -= 1


## Player_Advance wraps only past the endpoint, including on an exact multiple.
static func repeat_time(at: float, start: float, finish: float) -> float:
	if finish <= start or at == finish:
		return finish
	var rest := fmod(at - start, finish - start)
	return start + rest if rest > 0 else finish


## One round. count = how many 1/60 seconds. Gives the way he makes in it, in his own axes. The first round of a `fresh` movement leaves it at its start:
## the original adds the round to the movement before and only then takes the order (Player_Advance).
func step(count := 1.0) -> Vector3:
	whole_loops = 0
	if count == 0:  # Player_Advance leaves the clock, turn and glide velocity untouched.
		return Vector3.ZERO
	if own_laid:
		own_laid.step(count)
	if _second:
		_step_second(count)
	turned = 0.0
	if not now or halted:
		return Vector3.ZERO
	var m: Move = moves[now]
	if fresh:
		fresh = false
		_last = Vector3.ZERO
		ended = time >= minf(m.length, end_at)
		return Vector3.ZERO
	var was := time
	if jumped == 1:                                # this round shows the time that was set
		jumped = 2
	else:
		jumped = 0
		time += count * speed
	var gone := Vector3.ZERO
	if was < 0:                                    # the way while gliding: from the old speed to the new one
		var until := minf(time, 0.0)
		gone = (_speed_at(was) + _speed_at(until)) * 0.5 * (until - was)
		was = 0.0
	if time > 0:
		var limit := end()
		gone += _travel(m, minf(was, limit), minf(time, limit))
	ended = time >= minf(m.length, end_at)
	_last = gone / count
	return gone


## The displacement in a played interval, relative to the facing at its end.
func _travel(m: Move, start: float, finish: float) -> Vector3:
	if start == finish:
		return Vector3.ZERO
	var way := m.way_at(finish) - m.way_at(start)
	if m.turns_way:
		var angle := m.turn_at(finish)
		turned += wrapf(angle - m.turn_at(start), -PI, PI)
		way = way.rotated(Vector3.UP, -angle)
	return way


## Rounds by which the time has passed the end of the movement.
func over() -> float:
	return time - end()


## Where the running movement ends, in rounds: its own length, or before that if an order says so (+cc and +d0 of the order, Player_Advance).
func end() -> float:
	return minf(moves[now].length, end_at)


## Adds the way of a movement that began in the middle of this round (it has run for `time` already).
func carried() -> Vector3:
	if time <= 0:
		return (_speed_at(-_glide) + _speed_at(time)) * 0.5 * (time + _glide)
	return _travel(moves[now], 0, time)


## How many cm his movement has lifted him, when somebody else brings him down from there: the part that lifts goes back to where the figure has it, so that he is not that high twice.
func lands() -> float:
	var m: Move = moves.get(now)
	if not m or not m.way or lifts:
		return 0.0
	var i: int = _numbers[WAY]
	var home: Vector3 = _trees[_file][2][i]
	var up := home.y - place[i].y
	place[i].y = home.y
	return up


## The way he really made, for the next glide.
func note_way(gone: Vector3) -> void:
	_last = gone


## Way per round during a glide: from that of the movement before to that of the new one.
func _speed_at(t: float) -> Vector3:
	return _from.lerp(_to, 1 + t / _glide) if _glide > 0 else Vector3.ZERO


## Puts every node back to where the figure's file has it, as if no movement had ever run.
func rest() -> void:
	var t: Array = _trees[_file]
	parent = t[0].duplicate()
	_line_up()
	place.assign(t[2])
	turn.assign(t[3])
	size.assign(t[4])
	now = 0
	_stands = null


## How large node i is as the figure's file has it.
func made_size(i: int) -> Vector3:
	return _trees[_file][4][i]


## Works out where every node is under its parent.
func pose() -> void:
	if not moves.has(now):
		if _second:                                      # it does not need one below it
			_pose_second()
		if own_laid:                                  # a thing that has only movements of its own, as the ring where one saves (figure 1781), still plays them
			own_laid.pose(self)
		return
	var m: Move = moves[now]
	m.open()
	if time < 0 and _glide > 0:
		var u := 1 + time / _glide
		for i: int in m.places:
			place[i] = m.places[i].place_in(_place[i], u)
		for i: int in m.turns:
			turn[i] = m.turns[i].turn_in(_turn[i], u)
		_stands = null
	else:
		if not m._sorted:
			m._sort()
		if _stands != m:                               # what does not move is put where it belongs once
			_stands = m
			for x: Array in m._still_places:
				place[x[0]] = x[1]
			for x: Array in m._still_turns:
				turn[x[0]] = x[1]
		for x: Array in m._placed:
			place[x[0]] = x[1].place(time)
		for x: Array in m._turned:
			turn[x[0]] = x[1].turn(time)
	for i: int in m.sizes:                           # they glide in like the places (Motion_GlideFromHere)
		size[i] = m.sizes[i].place_in(_size[i], 1 + time / _glide) if time < 0 and _glide > 0 else m.sizes[i].place(maxf(time, 0))
	if m.hangs:
		_hand_on(m, time)
	if m.faces:
		_change_faces(m)
	if m.way:                                      # whatever moves that part is the way and not the pose, also where it begins; the part itself stays where the figure has it (Player_Next, Motion_SetObjectByName)
		var i: int = _numbers[WAY]
		var home: Vector3 = _trees[_file][2][i]
		place[i] = Vector3(home.x, home.y if lifts else place[i].y if leaps_from < 0 else home.y + m.way_at(time).y - m.way_at(leaps_from).y, home.z)
	if _leading:
		_lead_hair(now, m, time, _glide)
	if _second:
		_pose_second()
		if _leading:
			_lead_hair(_second_number, _second, _second_shown, _second_glide)
	if own_laid and own_laid.showing():
		own_laid.pose(self)
		_stands = null


## A movement says how strictly the hair and cloth follow it at this time: 1 = as it was made, by hand, 0 = free (kinds 279 and 280, Motion_SetValues 002203f0).
## What it does not name keeps the value of the movement before. While it glides in (over `glide` rounds, `at` below 0) the way begins at its own first value and
## ends there, but with the slope into the first key: so it can bend away in between (Motion_GlideFromHere 00229b90).
func _lead_hair(number: int, m: Move, at: float, glide: float) -> void:
	if m.leads == null:
		m.leads = []
		var tracks: Dictionary = _leading.get(sets.get(number / SET, ""), {}).get(str(number % SET), {})
		for name: String in tracks:
			for k in hair.chains.size():
				if hair.chains[k].node == numbered(name):
					m.leads.append([k, PortTrack.open(tracks[name])])
	for x: Array in m.leads:
		var t: PortTrack = x[1]
		var stiff := t.number(maxf(at, 0))
		if at < 0 and glide > 0 and t.form == "curve" and not t.keys.is_empty():
			var u := 1 + at / glide
			stiff = t.keys[0][0] + (u - 1) * u * u * t.keys[0][1]
		hair.chains[x[0]].stiff = stiff


## Hangs the parts movement m names on what holds them at time t (rounds). They stay there when it is over, until another movement says something else; the next one
## glides from the place a part had under the one before, whatever it hangs on now, as in the original (Motion_GlideFromHere).
func _hand_on(m: Move, t: float) -> void:
	for i: int in m.hangs:
		var h: PortHangs = m.hangs[i]
		var whole := t > 0 and t != floorf(t) and h.about_to(t, parent[i])
		var on := h.at(t)
		if on >= 0 and on != parent[i]:
			var up := on                                     # nothing hangs on what hangs on it
			while up >= 0 and up != i:
				up = parent[up]
			if up < 0:
				parent[i] = on
				_line_up()
		if whole:
			if m.places.has(i):
				place[i] = m.places[i].place(floorf(t))
			if m.turns.has(i):
				turn[i] = m.turns[i].turn(floorf(t))
			if m.sizes.has(i):
				size[i] = m.sizes[i].place(floorf(t))


## Puts the nodes in line, each after the one it hangs on. In a figure's file they stand so already; one that has changed hands may hang on a later one.
func _line_up() -> void:
	line.clear()
	var done := PackedByteArray()
	done.resize(parent.size())
	for i in parent.size():
		var chain := PackedInt32Array()
		var k := i
		while k >= 0 and not done[k]:
			done[k] = 1
			chain.append(k)
			k = parent[k]
		chain.reverse()
		line.append_array(chain)


## How strong the changes of the face are that movement m names (kinds 62 to 64 of a track, Face_SetStrength). While it glides in, from what they were to the first key.
func _change_faces(m: Move) -> void:
	for i: int in m.faces:
		for f: Array in m.faces[i]:
			var key := Vector2i(i, f[0])
			var track: PortTrack = f[1]
			strengths[key] = track.number_in(_strengths.get(key, 0.0), 1 + time / _glide) if time < 0 and _glide > 0 else track.number(maxf(time, 0))


## Shows them on the figure. A face that lives by itself keeps the shapes it moves: Face_Update writes them after the movement has. face: null = it has none.
func show_faces(figure: Person, face: PortFace) -> void:
	for key: Vector2i in strengths:
		if not face or not face.keeps(key.x, key.y):
			figure.change(key.x, key.y, strengths[key] * 0.01)


## Where the root is in the room, as Godot has it; the arguments as for matrices. The size of what a figure hangs on moves it, but does not count for the figure itself:
## its root has no bit for that (Scene_Build).
static func root_of(at: Vector3, heading: float, lean: Vector3, over: Transform3D, large: Vector3) -> Transform3D:
	var stands := over.basis * Basis.from_euler(Vector3(lean.x, -heading, lean.z))      # Quat_FromAngles
	if over.basis != Basis.IDENTITY:
		stands = Basis(stands.x.normalized(), stands.y.normalized(), stands.z.normalized())
	return Transform3D(stands.scaled_local(large), over * (Vector3(at.x, -at.y, -at.z) * 0.01))


## From now on every bone has its own size alone, as the files have it: all that is called Bip01, and the points Dummy01 and so on that hang on such a bone. 1403 figures
## were looked through; 12 such points in three of them are otherwise, and nothing is seen of those. No movement gives a size above a bone, so this is only asked for by an order.
func bones_keep_size() -> void:
	if _bones_free or not line:
		return
	_bones_free = true
	var names := {}                                      # node -> name
	for n: String in _numbers:
		names[_numbers[n]] = n
	for i in line:
		var called := str(names.get(i, ""))
		var point := called.trim_prefix("Dummy").trim_prefix("D").trim_suffix("o").is_valid_int() and called.begins_with("Dummy")      # DummyBox03 is none
		if called.begins_with("Bip") or point and own_size.has(parent[i]):
			own_size[i] = true


## The nodes in the room, as Godot has it. at: where he stands; heading: which way, in radians.
## lean: round x and z, for things; over: what it all hangs on; large: how many times as large as it is made (size +40 of the figure).
func matrices(at: Vector3, heading: float, lean := Vector3.ZERO, over := Transform3D.IDENTITY, large := Vector3.INF) -> Array[Transform3D]:
	if not large.is_finite():
		large = size[0] if size else Vector3.ONE
	var out: Array[Transform3D] = []
	out.resize(parent.size())
	var some_upright := not upright.is_empty()
	for i in line:
		var q := turn[i]
		var p := place[i]
		var up := parent[i]
		var own := Transform3D(Basis(Quaternion(-q.x, q.y, q.z, q.w)).scaled_local(size[i]), Vector3(p.x, -p.y, -p.z) * 0.01)
		if i == 0:
			own = root_of(at, heading, lean, over, large)
		var whole := own if up < 0 else out[up] * own
		if own_size.has(i):                              # Object_UpdateMatrix: the axes are brought back to length 1, then only his own size is laid on
			var b := (out[up].basis * Basis(Quaternion(-q.x, q.y, q.z, q.w)))
			whole.basis = Basis(b.x.normalized() * size[i].x, b.y.normalized() * size[i].y, b.z.normalized() * size[i].z)
		if some_upright and upright.has(i):
			whole.basis = Basis.from_scale(whole.basis.get_scale().abs())
		out[i] = whole
	return out
