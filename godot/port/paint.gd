class_name PortPaint
extends RefCounted
## Colour, opacity and size that scripts give to single parts of a figure or of the room, at once or over a time (commands 32 and 4d; ObjectFade_* and ObjectFades_Update of the game).
## A part has three colours of its own that are multiplied, and beside them how solid it is as a whole.

enum {COLOUR, OPACITY, SIZE, WHOLE, OVER}      # OVER: how far the colours of its pictures have gone over into others (blushing, ice, stone); slot = which others

## One change of a colour, of the opacity or of the size over a time.
class Fade:
	var kind := COLOUR  # what is changed
	var slot := 0  # which of the three colours, or which others
	var nodes: Array[int] = []         # empty = all together
	var from := {}                     # node -> what it was
	var to := Vector3.ONE  # goal
	var time := 0.0  # rounds so far
	var rounds := 1.0  # rounds it takes
	var smooth := false  # slow at both ends
	var again := false  # back and forth without an end
	var handed := false                # a copy that is made while it runs gets it too: ordered with bit 31

const OURS := 3                    # behind the three colours: an opacity of the port's own, for a figure that goes or comes as a whole
const HALF := 0.5                  # below it a thing is not drawn
const NO_SIZE := ["object", "Physique", "SpC", "SpDef", "RailCam", "Camera"]      # beginnings of names of nodes no order gives a size: pieces of a mesh, hair, shapes that strike, cameras (kinds other than 0, 1, 8, 9 and a, ObjectFade_SizeByName 0026f3e0)

var names := []                    # of all nodes
var above := PackedInt32Array()  # node each hangs on, -1 = none
var fades: Array[Fade] = []  # those that run
var changed := {}                  # nodes whose colour is another one since the last picture; -1 = all
var sizes := {}                    # node -> size a script gave it
var _all := {}                     # [kind, slot] -> value of all parts that have none of their own
var _own := {}                     # [kind, slot] -> node -> value
var _handed := false               # what is ordered now has bit 31


## For a figure: names and parents of its nodes.
static func of_moves(m: PortMoves) -> PortPaint:
	var p := PortPaint.new()
	p.names.resize(m.parent.size())
	p.names.fill("")
	for n: String in m._numbers:
		p.names[m._numbers[n]] = n
	p.above = m.parent
	return p


## For a room: tree as rooms.json has it, [name, parent] each.
static func of_tree(tree: Array) -> PortPaint:
	var p := PortPaint.new()
	for t: Array in tree:
		p.names.append(str(t[0]))
		p.above.append(int(t[1]))
	return p


## What a copy of somebody begins with: the values of now, and of what runs only what is handed on (Mesh_CopyFrom 0020a380, ActorFades_OnCopy 00285050). null = nothing special.
static func of_copy(was: PortPaint) -> PortPaint:
	if not was:
		return null
	var p := PortPaint.new()
	p.names = was.names
	p.above = was.above
	p._all = was._all.duplicate(true)
	p._own = was._own.duplicate(true)
	p.sizes = was.sizes.duplicate()
	p.changed[-1] = true
	for f in was.fades:
		if f.handed:
			var g := Fade.new()
			for v: String in ["kind", "slot", "to", "time", "rounds", "smooth", "again", "handed"]:
				g.set(v, f.get(v))
			g.nodes = f.nodes.duplicate()
			g.from = f.from.duplicate()
			p.fades.append(g)
	return p


## All nodes whose name begins so, and with below what hangs on them; but = all others. No name: [] = all.
func named(called: String, below: bool, but: bool) -> Array[int]:
	var out: Array[int] = []
	var hit := {}
	for i in names.size():
		if str(names[i]).begins_with(called) or below and hit.has(above[i]):
			hit[i] = true
	for i in names.size():
		if hit.has(i) != but:
			out.append(i)
	return out


## What a node has now: its own, else that of all.
func value(kind: int, slot: int, node: int) -> Vector3:
	var own: Dictionary = _own.get([kind, slot], {})
	if kind == OVER:
		return own[node] if own.has(node) else _all.get([kind, slot], Vector3.ZERO)
	return own[node] if own.has(node) else sizes.get(node, Vector3.ONE) if kind == SIZE else _all.get([kind, slot], Vector3.ONE)


## Sets it at once. No nodes = all of them, and what single ones had of their own is forgotten.
func _put(kind: int, slot: int, nodes: Array[int], v: Vector3) -> void:
	if kind == SIZE:
		for i in nodes if nodes else range(names.size()):
			if not NO_SIZE.any(func(begins: String) -> bool: return str(names[i]).begins_with(begins)):
				sizes[i] = v
		return
	if nodes:
		var own: Dictionary = _own.get_or_add([kind, slot], {})
		for i in nodes:
			own[i] = v
			changed[i] = true
	else:
		_all[[kind, slot]] = v
		_own.erase([kind, slot])
		changed[-1] = true


## What is seen of a thing this solid (WHOLE): all of it or nothing (Model_SetOpacity 001ce870, MeshBase_Update 00219100). Only trails take the number itself.
static func there(solid: float) -> float:
	return float(solid >= HALF)


## from: INF = as it is. One that is there already begins nothing, and what it had stays (ObjectFade_Colour and the others).
func set_out(kind: int, slot: int, nodes: Array[int], from: Vector3, to: Vector3, rounds: float, smooth: bool, again: bool) -> void:
	end(kind, slot, nodes)
	if from.is_finite() and from == to:
		return
	if rounds <= 0:
		_put(kind, slot, nodes, to)
		return
	var f := Fade.new()
	f.kind = kind
	f.slot = slot
	f.nodes = nodes
	for i: int in nodes if nodes else [-1] as Array[int]:
		f.from[i] = from if from.is_finite() else value(kind, slot, i)
	f.to = to
	f.rounds = rounds
	f.smooth = smooth
	f.again = again
	f.handed = _handed
	fades.append(f)


## Whatever of this kind still runs for these nodes stays where it is. A change of all goes on for the others: the original has one for each part (ObjectFade_ColourByName 0026fb40, ObjectFade_Colour).
func end(kind: int, slot: int, nodes: Array[int] = []) -> void:
	for f: Fade in fades.duplicate():
		if f.kind != kind or f.slot != slot and slot >= 0:
			continue
		if nodes and not f.nodes:                        # from here on each part by itself; -1 stands for what is no part
			for i in range(0 if kind == SIZE else -1, names.size()):
				if not i in nodes:
					f.nodes.append(i)
					f.from[i] = f.from[-1]
			if f.nodes == ([-1] as Array[int]):          # these were all
				f.nodes.clear()
		if nodes and f.nodes:
			f.nodes.assign(f.nodes.filter(func(i: int) -> bool: return not i in nodes))
		if not nodes or not f.nodes:
			fades.erase(f)


## Does anything of this kind that a script has given still change?
func running(kind: int) -> bool:
	return fades.any(func(f: Fade) -> bool: return f.kind == kind and f.slot != OURS)


## Does the third colour or its opacity still change? The camera uses that place, too, and leaves whoever is being changed there alone (CameraFade_Update).
func third_runs() -> bool:
	return fades.any(func(f: Fade) -> bool: return f.slot == 2 and (f.kind == COLOUR or f.kind == OPACITY))


## One round: the value of the time each is at, then its time moves on. So the first round shows where it begins, and one that begins again shows
## its end and its beginning (ObjectFade_Step, Playing_Advance).
func step() -> void:
	for f: Fade in fades.duplicate():
		if f.time >= f.rounds:
			_put(f.kind, f.slot, f.nodes, f.to)
			if f.again:
				f.time = 0
			else:
				fades.erase(f)
			continue
		var u := f.time / f.rounds
		if f.smooth:
			u = u * u * (3 - 2 * u)
		if not f.nodes:
			_put(f.kind, f.slot, [], (f.from[-1] as Vector3).lerp(f.to, u))
		for i in f.nodes:
			_put(f.kind, f.slot, [i] as Array[int], (f.from[i] as Vector3).lerp(f.to, u))
		f.time += 1


## Is anything of this other than usual?
func plain() -> bool:
	return _all.is_empty() and _own.is_empty()


## What the corners of a part are multiplied with.
func tone(node: int) -> Vector4:
	var c := Vector3.ONE
	var a := there(value(WHOLE, 0, node).x) * value(OPACITY, OURS, node).x
	for slot in 3:
		c *= value(COLOUR, slot, node)
		a *= value(OPACITY, slot, node).x
	return Vector4(c.x, c.y, c.z, clampf(a, 0, 1))


## How much its three opacities leave of a node, and our own of the whole figure: who is defeated or called fades by one of the three, with all of his parts (Glow_Fade, ActorFade_Alpha).
## Beside them, whether it is seen at all is a switch at one half (Model_SetOpacity 001ce870).
func pale(node: int) -> float:
	return clampf(value(OPACITY, OURS, node).x * value(OPACITY, 0, node).x * value(OPACITY, 1, node).x * value(OPACITY, 2, node).x, 0, 1)


## How far each blend of its pictures has gone: number -> 0 to 1.
func over(node: int) -> Dictionary:
	var out := {}
	for key: Array in _all.keys() + _own.keys():
		if key[0] == OVER:
			out[key[1]] = value(OVER, key[1], node).x
	return out


## How solid what has no order of its own is.
func clear() -> float:
	return tone(-1).w


## The words of command 32 behind the one who is meant, or of 4d: bits, time, then name and values. script_part: of the script, "" = none. time: worked out already.
func order(w: PackedInt64Array, bits: int, script_part: String, time: float) -> void:
	var how := int(w[0])
	var k := 2
	var called := ""
	if bits >> 1 & 3 == 1:
		called = PortPeople._name(w.slice(k))
		k += 4
	elif bits >> 1 & 3 == 2:
		called = script_part
	var but := bits & 8 != 0
	if not called and but:
		return
	var nodes: Array[int] = []
	if called:
		nodes = named(called, how >> 30 & 1 == 1, but)
		if not nodes:
			return
	var again := how >> 28 & 1 == 1
	_handed = how >> 31 & 1 == 1
	if time < 0:                                         # ends what runs. Slip of the original: the bit of a colour ends an opacity and the other way round; number 0 = all three
		for x: Array in [[0, OPACITY, how >> 3 & 3], [5, COLOUR, how >> 8 & 3], [10, SIZE, 0], [13, OVER, 0], [16, WHOLE, 0]]:
			if how >> int(x[0]) & 1:
				end(x[1], x[2] if x[2] else -1)
		return
	if how & 2:
		var from := Vector3.INF
		if how & 1:
			from = _three(w, k)
			k += 3
		set_out(COLOUR, how >> 3 & 3, nodes, from, _three(w, k), time, how & 4 != 0, again)
		k += 3
	if how & 0x40:
		var from := Vector3.INF
		if how & 0x20:
			from = Vector3(PortPeople._real(w, k), 0, 0)
			k += 1
		set_out(OPACITY, how >> 8 & 3, nodes, from if from.x >= 0 else Vector3.INF, Vector3(PortPeople._real(w, k), 0, 0), time, how & 0x80 != 0, again)
		k += 1
	if how & 0x800:
		var from := Vector3.INF
		if how & 0x400:
			from = _three(w, k)
			k += 3
		set_out(SIZE, 0, nodes, from, _three(w, k), time, how & 0x1000 != 0, again)
		k += 3
	if how & 0x4000:
		var from := Vector3.INF
		if how & 0x2000:
			from = Vector3(PortPeople._real(w, k), 0, 0)
			k += 1
		set_out(OVER, int(w[k + 1]) if k + 1 < w.size() else 1, nodes, from if from.x >= 0 else Vector3.INF, Vector3(PortPeople._real(w, k), 0, 0), time, how & 0x8000 != 0, again)
		k += 2
	if how & 0x20000:
		var from := Vector3.INF
		if how & 0x10000:
			from = Vector3(PortPeople._real(w, k), 0, 0)
			k += 1
		set_out(WHOLE, 0, nodes, from if from.x >= 0 else Vector3.INF, Vector3(PortPeople._real(w, k), 0, 0), time, how & 0x40000 != 0, again)
	_handed = false


## Three numbers of a script, from word k on.
static func _three(w: PackedInt64Array, k: int) -> Vector3:
	return Vector3(PortPeople._real(w, k), PortPeople._real(w, k + 1), PortPeople._real(w, k + 2))
