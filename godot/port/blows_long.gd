extends SceneTree
## Long fights without a player, watched round by round for what a body must never do:  blows_long.gd -- RECORDING ROUNDS FIRST-LAST FOE..
## FIRST-LAST are the seeds of the dice: a run with the same seed is the same fight, so numbers before and after a change can be compared.
## (a recorded fight as h2.json gives the room and the places; the enemies are replaced by each FOE in turn; for the first half nobody loses HP, so that it lasts).
## Noted: places that are no numbers, leaps along the ground, standing below or above the floor, outside the floor, inside a wall, deep in another body, trembling, flights and falls that do not end.

const LEAP := 60.0                 # units in one round along the ground
const DEEP := 12.0                 # so far inside another body
const LONG_FLIGHT := 300  # rounds a flight may last
const LONG_FALL := 900  # rounds somebody may lie or fall

var _found := {}  # kind of fault -> [how often, the worst, where that was]
var _watch := -1
var _does := {}                    # "foes attack" and the like -> how often; "foes" and "party" -> the rounds they were up for it


## One fight for each creature named.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var seeds := args[2].split("-")
	for foe: String in args.slice(3):
		if foe == "recorded":                            # at the pace of the recordings
			PortFight.recorded_rate = true
			continue
		if foe.begins_with("watch="):                    # tells everybody's place around this round
			_watch = int(foe.get_slice("=", 1))
			continue
		var sum := {}
		for dice in range(int(seeds[0]), int(seeds[-1]) + 1):
			_found = {}
			_run(data, r, int(foe), int(args[1]), dice)
			for what: String in _found:
				sum[what] = sum.get(what, 0) + _found[what][0]
		print("against %d, seeds %s, rounds in all: %s" % [int(foe), args[2], sum])
		for side: String in ["foes", "party"]:               # what one fighter led by a script does in a minute
			var minutes: float = _does.get(side, 0) / 3600.0
			if minutes == 0.0:
				print("   %s: no scripted rounds" % side)
				continue
			print("   %s at %s pace, each in a minute: %.1f attacks (%.1f blows with their combos), %.1f guards, %.1f dodges; %.1f minutes" % [side, "the recordings'" if PortFight.recorded_rate else "the PS2's", _does.get(side + " attack", 0) / minutes, _does.get(side + " blow", 0) / minutes, _does.get(side + " guard", 0) / minutes, _does.get(side + " dodge", 0) / minutes, minutes])
		_does = {}
	OS.kill(OS.get_process_id())


## Counts a fault and keeps the worst of its kind. much: how bad.
func _note(what: String, much: float, text: String) -> void:
	var e: Array = _found.get(what, [0, -INF, ""])
	e[0] += 1
	if much > e[1]:
		e[1] = much
		e[2] = text
	_found[what] = e


## One long fight: the room, places and party of the recording r, every enemy replaced by foe, so many rounds of 1/60 s, dice begun with this number. Nobody is led; prints what was found.
func _run(data: String, r: Dictionary, foe: int, rounds: int, dice: int) -> void:
	seed(dice)
	var order := []
	var clothes := {}
	var copy := 0
	for k: String in r["who"]:
		var o: Dictionary = r["who"][k]
		var who := int(k.get_slice("#", 0))
		if who > 1000:
			order.append({who = foe, copy = copy, words = [int(o["place"]), 20, int(o["bits"])]})
			copy += 1
		else:
			order.append({who = who, copy = int(k.get_slice("#", 1)), words = [int(o["place"]), 20, int(o["bits"])]})
			clothes[who] = int(o["clothes"])
	var ground := PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"]))))
	var fight := PortFight.new(data)
	fight.begin(data, null, ground, order, [1], 1, clothes, false)
	var was := {}
	var ways := {}
	var flies := {}
	var falls := {}
	var thrown := 0
	var result := 0
	var n := 0
	for f in fight.fighters:
		(f.actor as PortFighter).unhurt = true
		if (f.actor as PortFighter).brain:
			(f.actor as PortFighter).brain.dice.seed = dice * 100 + fight.fighters.find(f)
	var clock := -1.0
	var did := {}
	while n < rounds and not result:
		n += 1
		if n == rounds / 2:
			for f in fight.fighters:
				(f.actor as PortFighter).unhurt = false
		fight.step()
		result = fight.end.step(fight)
		if _watch > 0 and absi(n - _watch) <= 3:
			for f in fight.fighters:
				var a := f.actor as PortFighter
				print("      %d: %d#%d at %.1f %.1f %.1f, state %d, movement %d at %.1f, touches %s, wall %s, throw %d %s, plan %d" % [n, f.id, f.copy, a.at.x, a.at.y, a.at.z, a.state(), a.moves.now, a.moves.time, a.touches, a.walls_met, a.push.state, a.push.speed, a.plan])
		if PortFighter.clock == clock:                       # a standstill, a volty attack or the sign of a link: nothing moves
			continue
		clock = PortFighter.clock
		for f in fight.fighters:
			var a := f.actor as PortFighter
			var name := "%d#%d" % [f.id, f.copy]
			if a.shown and a.brain and not a.defeated:           # counted: an attack begun, each blow of it, a guard begun, a dodge begun
				var side := "foes" if f.side else "party"
				var old: Array = did.get(a, [0, false, false, 0])
				var blows: int = a.given["count"]
				_does[side] = _does.get(side, 0) + 1
				if blows > old[0]:
					_does[side + " blow"] = _does.get(side + " blow", 0) + 1
					if a.made <= 1:
						_does[side + " attack"] = _does.get(side + " attack", 0) + 1
				if a.moves.now == PortFighter.GUARD and not old[1]:
					_does[side + " guard"] = _does.get(side + " guard", 0) + 1
				if a.dodging and not old[2]:
					_does[side + " dodge"] = _does.get(side + " dodge", 0) + 1
				did[a] = [blows, a.moves.now == PortFighter.GUARD, a.dodging, 0]
			if not a.shown:
				was.erase(a)
				continue
			if not a.at.is_finite() or is_nan(a.heading):
				_note("no number", 1, "%s in round %d" % [name, n])
				continue
			var linked := a.link != null or a.returning
			if was.has(a) and not linked:
				var way: Vector3 = a.at - was[a]
				var flat := Vector2(way.x, way.z)
				if flat.length() > LEAP:
					_note("leap", flat.length(), "%s %.0f in round %d, state %d, movement %d" % [name, flat.length(), n, a.state(), a.moves.now])
				var old: Array = ways.get(a, [])
				old.append(flat)
				if old.size() > 12:
					old.pop_front()
				ways[a] = old
				var turns := 0
				for i in range(1, old.size()):
					if old[i].length() > 0.5 and old[i - 1].length() > 0.5 and old[i].dot(old[i - 1]) < 0:
						turns += 1
				if turns >= 5:
					_note("trembling", turns, "%s %d turns in 12 rounds, round %d, state %d, at %s" % [name, turns, n, a.state(), a.at])
			was[a] = a.at
			ground.under(a.at)
			if not ground._open():
				_note("outside the floor", 1, "%s in round %d at %s, state %d" % [name, n, a.at, a.state()])
			else:
				var high := ground.y - a.at.y
				if high < -1.0 and not linked:
					_note("below the floor", -high, "%s %.1f in round %d, state %d" % [name, -high, n, a.state()])
				if high > 1.0 and not a.push.flies() and not a.flight and not linked and a.on_ground:
					_note("above the floor", high, "%s %.1f in round %d, state %d, movement %d" % [name, high, n, a.state(), a.moves.now])
			var here := Vector2(a.at.x, a.at.z)
			for p: Dictionary in ground.pieces:
				if p.layer or p.off:
					continue
				for w: PackedFloat32Array in p.walls:
					var near := Geometry2D.get_closest_point_to_segment(here, Vector2(w[0], w[1]), Vector2(w[2], w[3]))
					var out := Vector2(w[1] - w[3], w[2] - w[0])           # a wall counts from its front only
					if out.dot(here - Vector2(w[0], w[1])) > 0 and here.distance_to(near) < a.wide - 3.0 and not linked:
						_note("in a wall", a.wide - here.distance_to(near), "%s %.1f of %.0f in round %d, state %d" % [name, a.wide - here.distance_to(near), a.wide, n, a.state()])
			for g in fight.fighters:
				var b := g.actor as PortFighter
				if b == a or not b.shown or f.id > g.id or f.id == g.id and f.copy >= g.copy or linked or b.link:
					continue
				var deep := a.wide + b.wide - here.distance_to(Vector2(b.at.x, b.at.z))
				if deep > DEEP:
					_note("in each other", deep, "%s and %d#%d %.1f of %.0f in round %d, states %d %d" % [name, g.id, g.copy, deep, a.wide + b.wide, n, a.state(), b.state()])
			if a.push.flies():
				if not flies.has(a):
					thrown += 1
				flies[a] = flies.get(a, 0) + 1
				if flies[a] == LONG_FLIGHT:
					_note("a flight without end", 1, "%s in round %d, throw state %d, speed %s, high %.1f; hurt %d, movement %d at %.1f, defeated %s, held %s, in a link %s" % [name, n, a.push.state, a.push.speed, ground.y - a.at.y, a.hurt, a.moves.now, a.moves.time, a.defeated, a.effects.holds(), a.link != null])
			else:
				flies.erase(a)
			if a.hurt in [PortFighter.FALLS, PortFighter.RISES] or a.hurt == PortFighter.LIES and not a.defeated:
				falls[a] = falls.get(a, 0) + 1
				if falls[a] == LONG_FALL:
					_note("down without end", 1, "%s in round %d, hurt %d, movement %d" % [name, n, a.hurt, a.moves.now])
			else:
				falls.erase(a)
	var faults := 0
	for f in fight.fighters:
		if (f.actor as PortFighter).brain and (f.actor as PortFighter).brain.fault:
			faults += 1
	print("room %s against %d, seed %d: %d rounds, result %x, %d throws, %d scripts with a fault" % [r["room"], foe, dice, n, result, thrown, faults])
	for what: String in _found:
		print("   %s: %d rounds, worst: %s" % [what, _found[what][0], _found[what][2]])
	fight.free()
