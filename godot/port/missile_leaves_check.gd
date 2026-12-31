extends SceneTree
## A fire, beam or arrow still held goes when its sender's movement is left; what has been let go before flies on (missile_leaves.gd, tools/export_missile_leaves.py).
## godot --headless -s port/missile_leaves_check.gd      PORT_MISSILE_LEAVES=file tries another one; needs the missiles.json it was made for

const WHO := [38, 161, 180, 181, 182, 183, 185, 186, 241, 244, 1012, 1085, 1089, 1141]      # those who have such an attack; all 18 of them
const MANY := 18
const FADES := 12                  # rounds
const FAR := Vector3(0, 0, 20000)  # nobody is in the way

var data := ProjectSettings.globalize_path("res://").path_join("../data")
var wrong := 0
var tried := 0
var fight: PortFight
var one: PortFight.Fighter
var by: PortFighter


## The tree has to stand first.
func _initialize() -> void:
	_run.call_deferred()


## Every one of them, left while it is held, left later, and to its end.
func _run() -> void:
	var leaves := PortMissileLeaves.open(data)
	for who: int in WHO:
		_begin(who)
		for set_: String in leaves._left:
			if int(set_.get_slice("_", 0)) != PortPeople.file_of(who):
				continue
			one.moves = int(set_.get_slice("_", 2))
			by.moves.add(data, 0, set_)
			by.blows = PortBlows.open(data, set_, {}, [], {}) if not by.blows else by.blows
			for movement: String in leaves._left[set_]:
				tried += 1
				for r: Array in leaves._left[set_][movement]:
					_one(who, int(movement), r)
				for r: Array in leaves._later.get(set_, {}).get(movement, []):
					_told(who, int(movement), r)
	tell("attacks that hold something", tried, MANY)
	print("%d WRONG" % wrong)
	quit(wrong)


## Says what came out and what should have; the right ones only when there is something to read.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = str(got) == str(should)
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## He against Jack, who is far away.
func _begin(who: int) -> void:
	if fight:
		fight.free()
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/2bc/walk.json")))
	fight = PortFight.new(data)
	root.add_child(fight)
	fight.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var s := PortState.new()
	s.party = [[1, false]]
	fight.begin(data, null, PortGround.open(info), [{who = who, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}], [1], 1, {}, false, s)
	for f in fight.fighters:
		if f.id == who:
			one = f
			by = f.actor
	for f in fight.fighters:
		if f != one:
			by.target = f.actor
			f.actor.at = by.at + FAR


## Plays the movement up to a time; what flies moves on with it.
func _play(movement: int, to: float) -> void:
	fight.missiles.clear()
	by.moves.begin(movement, 0, 0, true)
	by.moves.time = -1
	fight.missiles.watch(one)
	for t in int(to) + 1:
		by.moves.time = t
		_round()


## One round of missiles, he does nothing else.
func _round() -> void:
	PortFighter.clock += 1
	fight.missiles.watch(one)
	fight.missiles.step(1)


## The figure of this row, null = it is gone.
func _it(n: int) -> PortMissiles.Missile:
	for m in fight.missiles.all:
		if m.owner == by and m.row == n:
			return m
	return null


## Left in the middle of the time in which it is held, and right behind it.
func _one(who: int, movement: int, r: Array) -> void:
	var name := "%d, movement %d" % [who, movement]
	var long: float = by.moves.moves[movement].length
	var at := lerpf(r[1], minf(r[2] if r[2] != null else long, long), 0.3) + 3
	at = minf(at, r[1] + _first(who, movement, int(r[0])) - 4)      # without pictures it goes when its first movement is over, with them when its last particle is gone
	_play(movement, at)
	var there := _it(int(r[0])) != null
	by.moves.begin(1, 0, 0, true)
	for i in FADES + 2:
		_round()
	if (r[3] as Dictionary).has("fades"):
		tell(name + " left at %d: it was there, then it is gone" % at, [there, _it(int(r[0])) == null], [true, true])
	else:
		var m := _it(int(r[0]))
		tell(name + " left at %d: it was there, then its last movement plays or is over" % at, [there, m == null or m.now == int(r[3]["play"])], [true, true])
	if r[2] == null:
		return
	_play(movement, r[2] + 2)
	there = _it(int(r[0])) != null
	by.moves.begin(1, 0, 0, true)
	_round()
	var m := _it(int(r[0]))
	tell(name + " left at %d, when it has been let go: it is not told to go" % (r[2] + 2), not there or m and m.goes < 0, true)


## The row of missiles.json that sends it.
func _row(who: int, movement: int, n: int) -> Dictionary:
	return fight.missiles._sent["%d_3_%d" % [PortPeople.file_of(who), one.moves]][str(movement)][n]


## How long its first movement lasts.
func _first(who: int, movement: int, n: int) -> float:
	var info: Dictionary = fight.missiles._figures[str(int(_row(who, movement, n)["figure"]))]
	return fight.missiles._lengths_of(str(int(info["file"]))).get(1, 0.0)


## What it is told at a later moment.
func _told(who: int, movement: int, r: Array) -> void:
	var what: Dictionary = r[2]
	var over: bool = float(_row(who, movement, int(r[0]))["t"]) + _first(who, movement, int(r[0])) <= r[1]
	_play(movement, r[1] - 1)
	if over:                                             # as if a particle of it were still to be seen
		var kept := fight.missiles._new(int(_row(who, movement, int(r[0]))["figure"]), 0, by)
		fight.missiles._begin(kept)
		fight.missiles.leaves.note(kept, by, int(r[0]))
		kept.state = PortMissiles.ENDS
		kept.now = 0
	for t in 3:
		by.moves.time = r[1] - 1 + t
		PortFighter.clock += 1
		fight.missiles.watch(one)
	var m := _it(int(r[0]))
	tell("%d, movement %d at %d: %s" % [who, movement, r[1], what], [m != null, m and (not what.has("play") or m.now == int(what["play"])), m and m.state == PortMissiles.FLIES and (not what.has("free") or m.stays_with == null)], [true, true, true])
