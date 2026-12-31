extends "res://port/joins_check.gd"
## What scripts order beside a fight (tools/export_beside_fights.py): the poses behind it repeat their last stretch, leave one out and change the face (pose.gd); food is gone from the hand
## of who is struck while he eats (parts.gd); Zerotone and Skypulsar hide now and then (cloak.gd).  -s port/after_pose_check.gd
## Needs data/battle/beside_fights.json; another copy of it is taken with PORT_BESIDE_FIGHTS=file.

const GANZ := 2
const FACES := 13                  # his pose changes his face five times and leaves a stretch out
const EATER := 123                 # a rice ball, movement 27
const EATS := 27
const CLOAKS := {1074: "ParCame", 1158: "Bathyraja"}      # who -> the part that is laid over
const LONG := 1400                 # rounds: longer than any wait and what it brings


## Notes what a face is told, and does nothing else.
class Told extends PortFace:
	var words: Array = []          # first word of each order

	## An order of a script.
	func order(w: PackedInt64Array) -> void:
		words.append(w[0])

	## A round.
	func step() -> void:
		pass


## All of it.
func _run() -> void:
	_won()
	_lost()
	_eats()
	for who: int in CLOAKS:
		_cloaks(who, CLOAKS[who])
	print("after_pose_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Jack, Ganz and a third against a goblin, with figures; the fight is over.
func _party() -> PortFight:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new(PortFightEnd.USUAL)
	var s := PortState.new()
	s.party = [[GANZ, false], [FACES, false]]
	f.begin(data, Mods.new("", false), PortGround.open(info), [{who = BITES, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}], [1, GANZ, FACES], 1, {}, true, s)
	return f


## Plays the poses for so many rounds: who -> [number of the movement, how often the time went back, the times it jumped from and to, first words his face was told, is it still running].
func _poses(f: PortFight, show: PortResultShow, rounds: int) -> Dictionary:
	var out := {}
	for o in f.fighters:
		if o.side == 0:
			var told := Told.new()
			o.actor.face = told
			out[o.id] = [o.actor.moves.now % PortMoves.SET, 0, {}, told.words, true]
	for i in rounds:
		var was := {}
		for o in f.fighters:
			was[o.id] = o.actor.moves.time
		show.step(false)
		for o in f.fighters:
			var a := o.actor
			if out.has(o.id) and was[o.id] > 0 and absf(a.moves.time - was[o.id]) > 2:
				out[o.id][1] += int(a.moves.time < was[o.id])
				out[o.id][2][[roundi(was[o.id] + 1), roundi(a.moves.time)]] = true
				out[o.id][4] = not a.moves.ended
	return out


## A fight that was won: nobody stands still behind his pose.
func _won() -> void:
	var f := _party()
	var r := PortRewards.new(f._state, data)
	r.start(f)
	f.close()
	var show := PortResultShow.new(f, data, r.hand_out(f, PortFightEnd.WON | 12), PortSound.new())
	var got := _poses(f, show, 2000)
	print(got)
	for who: int in got:
		var x: Array = got[who]
		var rows: Array = PortKnown.json(PortKnown.tried(data.path_join("battle/beside_fights.json")))["poses"]["%d_4_%d" % [PortPeople.file_of(who), maxi(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == who)[0].moves, 1)]]["5"]
		var jumps := rows.filter(func(q: Array) -> bool: return q[1] == "to").map(func(q: Array) -> Array: return [roundi(q[0]), roundi(q[2])])
		tell("%d won: his movement, repeats, jumps from and to, goes on" % who, [x[0], x[1] > 5, x[2].keys(), x[4]], [PortResultShow.CHEERS % PortMoves.SET, true, jumps, true])
		tell("%d won: what his face was told" % who, x[3], rows.filter(func(q: Array) -> bool: return q[1] == "face").map(func(q: Array) -> int: return int(q[2])))
	show.free()
	f.free()


## A lesson that was lost: Jack hangs his head again and again.
func _lost() -> void:
	var f := _party()
	f.close()
	var show := PortResultShow.new(f, data, {}, PortSound.new(), Mods.new(data.path_join("../mods"), false), false, f._state, true)
	var x: Array = _poses(f, show, 1000)[1]
	tell("Jack lost: his movement, repeats, jumps", [x[0], x[1] > 3, x[2].size()], [PortResultShow.MOURNS % PortMoves.SET, true, 1])
	show.free()
	f.free()


## The rice ball: there while he eats, gone in the picture after he is struck, and gone when he begins to walk behind it.
func _eats() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new(PortFightEnd.USUAL)
	f.begin(data, Mods.new("", false), PortGround.open(info), [{who = EATER, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}], [1], 1, {}, true, PortState.new())
	var a := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == EATER)[0].actor as PortFighter
	var seen := []
	a.parts.show(a.moves, a.figure, 1.0)
	seen.append(a.parts._nodes["riceball"][1] > 0)
	a.moves.begin(EATS)
	var most := 0.0
	for t in range(0, 60, 4):
		a.moves.time = t
		a.parts.show(a.moves, a.figure, 1.0)
		most = maxf(most, a.parts._nodes["riceball"][1])
		if a.parts._nodes["riceball"][1] > 0.9:
			break
	seen.append(a.parts._nodes["riceball"][1] > 0)
	a.moves.begin(1)
	a.parts.show(a.moves, a.figure, 1.0)
	seen.append(a.parts._nodes["riceball"][1] > 0)
	tell("rice ball in his hand: before, while he eats, once something else begins", seen, [false, true, false])
	f.free()


## The part is unseen at first, whole after the first time, and unseen again behind the second; each comes 10 to 20 seconds behind the last.
func _cloaks(who: int, part: String) -> void:
	var made := _fight(who)
	var f: PortFight = made[0]
	var o: PortFight.Fighter = f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.id == who)[0]
	var a: PortFighter = made[2]
	a.figure = Person.open(data, str(PortPeople.file_of(who)), Mods.new("", false))
	a.own = PortOwn.open(data, str(PortPeople.file_of(who)), a.figure)
	var i: int = a.figure.info["nodes"].find(part)
	var turns := []
	var last: float = a.own._tint[i].w
	var since := 0
	for n in LONG * 3:
		f.lasting._cloak.step(a, PortPeople.file_of(who))
		a.own.step(a.moves)
		a.own.show(a.moves)
		var now: float = a.own._tint[i].w
		since += 1
		if now != last and now in [0.0, 1.0]:
			turns.append([now, since])
			since = 0
		last = now
	tell("%d: %s goes to and fro" % [who, part], turns.slice(0, 3).map(func(t: Array) -> float: return t[0]), [1.0, 0.0, 1.0])
	tell("%d: rounds between" % who, turns.slice(1, 3).all(func(t: Array) -> bool: return t[1] >= 600 and t[1] <= 1198 + 40), true)
	a.figure.free()
	a.figure = null
	f.free()
