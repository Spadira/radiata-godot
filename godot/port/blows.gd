class_name PortBlows
extends RefCounted
## What somebody can strike with: attacks, combo, the scripts of the movements (when a blow begins and ends, when the next may follow) and the shapes on the figure that strike and are struck.
## Movement_StepToAttackByBody, Target_NearestPart, Fighter_NextInCombo, Combo_NextAttack of the game; docs/motion-scripts.md of radiata-decomp.

const STRIKES := 4                 # bits of a shape
const IS_HIT := 32  # this shape can be struck
const FIRST := 25                  # attack n is movement 25 + n
const NEXT := 3                    # orders of the scripts: the next attack begins now, if it is attack k and was asked for
const BLOW := 11                   # blow k begins, 255 = ends
const FLOOR := 2                   # bit of a body: the floor holds it. A movement that leaps switches it off with command 2f until it lands
const BODY := 0x10000              # bit of a body: its shapes that can be struck are there
const THROUGH := 12                # hits pass through
const LEVEL := 0x360000            # what a jump of a script compares: the level of the big spell
const NEVER := 0                   # stands for "with no level"
## The hit of a blow that a movement begins and the attack does not have (BattleData_Construct): 3.5 m, 120 degrees, as strong as the striker, and it can be guarded.
const COMMON := {"index": -1, "m1": 0, "bits": 0, "m3": 1, "m4": 4001, "up": 45, "radius": 350, "arc": 120, "again": 65535, "me": 4, "damage": 1, "back": 1.0, "power": 1.0, "m18": 54, "m1a": 0, "effects": []}
const THROWN := 1                  # the push that was prepared begins; behind it the moments of the movement

var attacks := {}                  # movement -> reach, kind, hits
var combo: Array = []              # attacks in their order, -1 = none
var numbers: Array = []            # for the table below
var blend: Array = []              # how long one attack glides into another
var orders := {}                   # movement -> [time, order, on, k, numbers, levels] each
var tree: Array = []               # the same as they hang together (PortShapeTree); whoever makes him sets it
var _bodies := {}                  # movement -> when the shapes that can be struck come and go, _body_bits()
static var _known_bodies := {}     # the same for every set of movements that was read
var _floors := {}                  # movement -> when he leaps and lands again, _body_bits()
static var _known_floors := {}     # the same for every set
var shapes: Array = []  # of his figure: what strikes and what is struck
var length := 0.0                  # what the weapon adds to a blow: 20 less for a small one, 20 more for a big one
var size := 0.0                    # radius of the balls that strike, 0 = as the figure has it


static var _known := {}            # file of a set -> its orders
static var _tasks := {}            # file of a set -> [number of the task, what it has read]: order()


## folder: data, file: set of movements, set_: his attacks with this weapon (fight_data.gd, attacks), own: shapes of the figure, weapon: the thing in his hands or {}.
static func open(folder: String, file: String, set_: Dictionary, own: Array, weapon: Dictionary) -> PortBlows:
	var b := PortBlows.new()
	b.length = [-20.0, 0.0, 20.0, 0.0][int(weapon["weapon"]["size"])] if weapon else 0.0
	b.attacks = set_.get("attacks", {})
	b.combo = set_.get("combo", [])
	b.numbers = set_.get("numbers", [])
	b.blend = set_.get("blend", [])
	b.shapes = own
	var path := folder.path_join("battle/moves/%s.json" % file)
	if not _known.has(path):
		var got: Array
		if _tasks.has(path):
			PortStock.wait(_tasks[path][0])
			got = _tasks[path][1]
			_tasks.erase(path)
			PortKnown.give(path, got[3])
		else:
			got = _read(PortKnown.json(path))
		_known[path] = got[0]
		_known_bodies[path] = got[1]
		_known_floors[path] = got[2]
	b.orders = _known[path]
	b._bodies = _known_bodies[path]
	b._floors = _known_floors[path]
	return b


## Has another thread read a set of movements for open(); file as there.
static func order(folder: String, file: String) -> void:
	var path := folder.path_join("battle/moves/%s.json" % file)
	if _known.has(path) or _tasks.has(path) or not FileAccess.file_exists(path):
		return
	var out := []
	_tasks[path] = [WorkerThreadPool.add_task(func() -> void: out.append_array(_read(JSON.parse_string(FileAccess.get_file_as_string(path))))), out]


## What open() needs of the scripts of a set: [orders, when bodies can be struck, when the floor holds them, the scripts], the first three by movement.
static func _read(all: Dictionary) -> Array:
	var out := [{}, {}, {}, all]
	for k: String in all:
		var words := PackedInt64Array(all[k])
		out[0][int(k)] = _orders(words)
		for i in 2:
			var times := _body_bits(words, [BODY, FLOOR][i])
			if times:
				out[1 + i][int(k)] = times
	return out


## Reads the script of one movement (motion-scripts.md of radiata-decomp). Gives [round, order, on 1 or off 0, k, numbers, levels] each;
## levels: of the big spell for which the script gets there, [] = always. A word f0 with kind 3 sets the time of all that follows;
## kind 7 begins the part for the end, which does not matter here.
static func _orders(w: PackedInt64Array) -> Array:
	var out := []
	var end: int = w[2] if w[2] > 0 and w[2] < w.size() else w.size()
	var i := 3
	var t := 0.0
	var level_ways := {}                                 # place of a command -> levels, _by_level()
	while i < end:
		var op := w[i] & 255
		if op >= 0xf0:
			var kind := w[i] >> 28 & 7
			if op == 0xf0 and kind == 7:                 # behind it stands what is done at the end
				break
			if op == 0xf0 and kind == 3:
				t = float((w[i] >> 8 & 0xfffff) - ((w[i] >> 8 & 0x80000) << 1))
			i += 1
			continue
		if _asks_level(w, i) and not level_ways.has(i):
			_by_level(w, i, level_ways)
		if op == 0xa0:                                   # some have no numbers behind them
			var numbers_ := []
			for k in range(i + 1, i + 1 + (w[i] >> 8 & 255)):
				var b := PackedByteArray([0, 0, 0, 0])
				b.encode_u32(0, w[k] & 0xffffffff)
				numbers_.append(b.decode_float(0))
			out.append([maxf(t, 0), w[i] >> 16 & 63, w[i] >> 23 & 1, w[i + 1] & 255 if numbers_ else 0, numbers_, level_ways.get(i, [])])
		i += 1 + (w[i] >> 8 & 255)
	return out


## Is there a jump at place i that asks for the level of the big spell?
static func _asks_level(w: PackedInt64Array, i: int) -> bool:
	return w[i] & 255 == 2 and w[i] >> 8 & 255 == 3 and w[i + 1] >> 24 & 255 == 7 and w[i + 2] == LEVEL


## From the jump at place i until its ways meet again: notes in `ways` for which levels the script gets to each command. Only Franklin's big spell chooses its blow so, and level 1 has a weaker one.
static func _by_level(w: PackedInt64Array, i: int, ways: Dictionary) -> void:
	var until := i                                       # as far as the last of their jumps leads
	var at_ := i
	while at_ <= until and at_ < w.size():
		ways[at_] = [NEVER]
		if w[at_] & 255 == 2:
			until = maxi(until, _jump(w, at_) - 1)
		at_ = _behind(w, at_)
	for level in range(1, 4):
		at_ = i
		while at_ <= until and at_ < w.size():
			ways[at_].append(level)
			var jumps := w[at_] & 255 == 2 and (w[at_ + 1] >> 24 & 255 == 0 or _asks_level(w, at_) and w[at_ + 3] == level)
			at_ = _jump(w, at_) if jumps else _behind(w, at_)


## The place behind the command at i.
static func _behind(w: PackedInt64Array, i: int) -> int:
	return i + 1 + (w[i] >> 8 & 255 if w[i] & 255 < 0xf0 else 0)


## Where the jump at place i leads: it counts from behind the command.
static func _jump(w: PackedInt64Array, i: int) -> int:
	return _behind(w, i) + (w[i + 1] & 0xffffff)


## When the script of a movement switches this bit of the body: [round, 1 on or 0 off]. Command 2f. With BODY the shapes are taken away that can be struck; only Quasar and Aphelion do so (above the clouds) and 1372.
static func _body_bits(w: PackedInt64Array, bit: int) -> Array:
	var out := []
	var end: int = w[2] if w[2] > 0 and w[2] < w.size() else w.size()
	var i := 3
	var t := 0.0
	while i < end:
		var op := w[i] & 255
		if op == 0xf0 and w[i] >> 28 & 7 == 7:           # behind it stands what is done at the end: the bit is on again
			break
		if op == 0xf0 and w[i] >> 28 & 7 == 3:
			t = float((w[i] >> 8 & 0xfffff) - ((w[i] >> 8 & 0x80000) << 1))
		elif op == 0x2f and not w[i] >> 16 & 1 and w[i + 1] & bit:
			out.append([t, int(w[i + 2] & bit != 0)])
		i += 1 + (w[i] >> 8 & 255 if op < 0xf0 else 0)
	return out


## Whether his body can be struck now, by missiles: Fighters_KeepTouchedByMissileFilter asks this bit before it tests the shapes, the test for blows does not.
func body_on(movement: int, time: float) -> bool:
	return _is_on(_bodies.get(movement, []), time)


## Whether the floor holds him at this time of a movement. Not while he leaps: then whoever hits him throws him down (Fighter_TakeHit).
func on_floor(movement: int, time: float) -> bool:
	return _is_on(_floors.get(movement, []), time)


## The time from which on the leap he is in counts: the way of the round in which the floor lets him go belongs to it. -1 = he is in none.
func leaps_from(movement: int, time: float) -> float:
	var from := -1.0
	for x: Array in _floors.get(movement, []):
		if x[0] <= time:
			from = -1.0 if x[1] else maxf(x[0] - 1, 0) if from < 0 else from
	return from


## A bit of the body after what the script has done to it up to this time.
static func _is_on(times: Array, time: float) -> bool:
	var on := true
	for x: Array in times:
		if x[0] <= time:
			on = x[1] != 0
	return on


## Touch_SetSize: the balls that strike get the size of blow k of this movement.
func take_size(movement: int, k := 0) -> void:
	var h := hit(movement, k)
	if h:
		var r := maxf(float(h["radius"]) + (length if int(h["bits"]) & 4 else 0.0), 0)
		if r > 0:
			size = r


## The movement of attack n: 25 to 34, then 75 to 84 and so on.
static func motion(n: int) -> int:
	return FIRST + n % 10 + 50 * (n / 10)


## Blow k of a movement: radius, angle, who can be hit, how much. An attack that lacks it has the common one (AttackSet_GetHitOrDefault). Empty = the movement is no attack.
func hit(movement: int, k: int) -> Dictionary:
	var own := hit_of(str(movement), k)
	return own if own or not attacks.has(str(movement)) else COMMON


## The same by the name of the attack, "20" for the volty attack for example. {} = there is none.
func hit_of(attack: String, k: int) -> Dictionary:
	for h: Dictionary in attacks.get(attack, {}).get("hits", []):
		if int(h["index"]) == k:
			return h
	return {}


## The first striking part of his with this bit that touches a body, and the part of that body: their places and turns as Godot has them; [] = none (Shapes_HitShapes).
func meets(who: PortActor, bit: int, other: PortFighter) -> Array:
	if not other.blows:
		return []
	var ours := PortShapeTree.pose(_parts(), bit, who)
	ours.radius = maxf(size, 0)
	ours.has_struck = size > 0
	var theirs := other.blows.body(other)
	var found := PortShapeTree.touch(ours, theirs)
	return [ours.where[found[0]], theirs.where[found[1]]] if found else []


## His body, for whoever strikes at him.
func body(who: PortActor) -> PortShapeTree.Pose:
	var out := PortShapeTree.pose(_parts(), IS_HIT, who)
	out.has_struck = size > 0
	return out


## His tree of shapes.
func _parts() -> Array:
	if not tree:
		tree = PortShapeTree.of_shapes(shapes)
	return tree


## The attack at this place of the combo, -1 = none.
func at(n: int) -> int:
	return int(combo[n]) if n >= 0 and n < combo.size() else -1


## Rounds attack `from` glides into attack `to` in the combo; 0 when the table does not hold one of them.
func glide(from: int, to: int) -> float:
	var a := numbers.find(float(motion(from)))
	var b := numbers.find(float(motion(to)))
	return blend[a][b] if a >= 0 and b >= 0 else 0.0


## Rounds the blow at this place of the combo takes to glide in: by the attacks that stand at the place before it and at this one, whatever is really struck. So a volty blow
## glides in like the blow it stands in for, and behind the last of the combo not at all (Combo_BlendTime, ComboLinks_BlendTime).
func glide_at(place: int) -> float:
	return glide(at(place - 1), at(place)) if place > 0 and at(place - 1) >= 0 and at(place) >= 0 else 0.0


## The point nearest to `from` on the shapes with this bit, and the middle of that shape; both as the game counts. Without shapes the feet.
func nearest(who: PortActor, bit: int, from: Vector3) -> Array:
	var best := [who.at, who.at]
	var far := INF
	for s: Array in shapes:
		var node := who.moves.numbered(s[0])
		if not int(s[1]) & bit or node < 0 or node >= who._is.size():
			continue
		var on: Transform3D = who._is[node]
		var middle := _back(on * (Vector3(s[6], -s[7], -s[8]) * 0.01))
		var point: Vector3
		if s[2]:
			point = middle + (from - middle).normalized() * (size if size > 0 and int(s[1]) & 12 else float(s[3]))
		else:
			var way := from - middle
			var k := INF
			for i in 3:
				var axis: Vector3 = on.basis[i]
				var along := absf(axis.normalized().dot(Vector3(way.x, -way.y, -way.z)))
				if along > 0:
					k = minf(k, s[3 + i] * axis.length() / along)
			point = middle + way * k
		var d := from.distance_squared_to(point)
		if d < far:
			far = d
			best = [point, middle]
	return best


## From metres of Godot to centimetres of the game, whose y and z point the other way.
static func _back(p: Vector3) -> Vector3:
	return Vector3(p.x, -p.y, -p.z) * 100
