extends SceneTree
## Movements a script orders without "at once" wait for the end of the round that runs; what a script waits for; and what the body of somebody who hangs on something no longer does:
## godot --headless -s port/queue_check.gd

const FILE := "1084"
const MANY := 400                  # rounds after which something should have come

var wrong := 0
var data := ProjectSettings.globalize_path("res://").path_join("../data")


## Every part, one after the other.
func _init() -> void:
	_behind_standing()
	_just_there()
	_behind_walking()
	_repeats()
	_on_his_way()
	_not_there()
	_waits()
	_hangs()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## Somebody who stands, some rounds into it.
func _stands(rounds: int) -> PortActor:
	var a := PortActor.new()
	a.moves = PortMoves.open(data, FILE)
	a.usual(1)
	for i in rounds:
		a._advance()
	return a


## Rounds until this movement runs.
func _until(a: PortActor, number: int) -> int:
	for i in MANY:
		if a.moves.now == number:
			return i
		a._advance()
	return -1


## Standing is played to the end of its round first; with "at once" it is not (Player_Advance).
func _behind_standing() -> void:
	var a := _stands(10)
	var left := int(ceilf(a.moves.moves[1].length - a.moves.time))
	a.play(9, 0, 0, 0, false)
	tell("behind standing: the round goes on, the order waits", [a.moves.now, a.waiting.size(), a.has_motion()], [1, 1, true])
	tell("and begins at its end", _until(a, 9), left)
	tell("then it is the order that runs", [a.order, a.waiting.size()], [9, 0])
	a = _stands(10)
	a.play(9, 0, 0, 0, true)
	tell("at once: it runs in the same round", a.moves.now, 9)
	a = _stands(10)
	a.play(9, 0, 0, 0, false)
	a.usual(3, 1.0, true, false)
	for i in MANY:
		a._advance()
	tell("the usual one behind both", [a.order, a.moves.now in [3, 4]], [0, true])


## A scene brings somebody and tells him at once what to do: nothing runs yet, so nothing is waited for; a second order waits.
func _just_there() -> void:
	var a := _stands(0)
	a.untold = true
	a.play(9, 0, 0, 0, false)
	a.play(10, 0, 0, 0, false)
	tell("just brought: the first order runs, the second waits", [a.moves.now, a.waiting.size()], [9, 1])


## The half step he is in is ended, no other one begins.
func _behind_walking() -> void:
	var a := _stands(5)
	a.usual(3)
	_until(a, 3)
	a._advance()
	a.play(9, 0, 0, 0, false)
	var seen := []
	for i in MANY:
		if not a.moves.now in seen:
			seen.append(a.moves.now)
		a._advance()
	tell("behind walking: out of the half step he was in", seen, [3, 9])


## An order that is to be played three times is, before the next has its turn.
func _repeats() -> void:
	var a := _stands(5)
	a.play(9, 0, 0, 2)
	a.play(10, 0, 0, 0, false)
	var length: float = a.moves.moves[9].length
	var rounds := _until(a, 10)
	tell("three times, then the next", roundi(rounds / length), 3)


## Who is given an order on his way does it to its end, also past a point of the way, and then walks on; at the last point he stands afterwards (Mover_WalkRoute).
func _on_his_way() -> void:
	var a := _stands(5)
	a.ground = PortGround.new()
	a.go([[Vector3.ZERO, 1.0, 5.0, 3, 0, 0], [Vector3(0, 0, 20), 1.0, 5.0, 3, 0, 0], [Vector3(0, 0, 900), 1.0, 5.0, 3, 0, 0]], true, 8)
	a.set_out(0, true)
	for i in 5:
		a._walk_route(a._advance())
	a.play(9, 0, 0, 0)
	var rounds := int(ceilf(a.moves.moves[9].length))
	var past := -1
	var ran := 0
	for i in MANY:
		a._walk_route(a._advance())
		if a.moves.now != 9:
			break
		ran += 1
		if a.to == 2 and past < 0:
			past = i
	tell("on his way: he passed a point while the order ran", past >= 0 and past < rounds, true)
	tell("the order was played to its end", absi(ran - rounds) <= 1, true)
	tell("then he walks on", [a.order, a.moves.now in [3, 4]], [0, true])


## A script orders a movement the set does not have (Motion_Order): who stands stops in his pose, what is ordered goes on, and a usual one ordered in the same round is taken.
func _not_there() -> void:
	var people := PortPeople.new()
	var run := PortScripts.Run.new()
	var missing := PackedInt64Array([7, 4 << 24 | 9])
	var a := _stands(10)
	a.moves.sets[3] = "none"
	people._motion(a, 0, missing, run)
	var at := a.moves.time
	for i in 5:
		a._advance()
	tell("not there: he stops where he is", [a.moves.halted, a.moves.time == at], [true, true])
	a.usual(1)
	a._advance()
	tell("until he is told to stand", [a.moves.halted, a.moves.now], [false, 1])
	a = _stands(10)
	a.moves.sets[3] = "none"
	people._motion(a, 0, missing, run)
	people._motion(a, 0, PackedInt64Array([0, 1]), run)
	at = a.moves.time
	a._advance()
	tell("told to stand in the same round: he stands on", [a.moves.halted, a.moves.time > at], [false, true])
	a = _stands(10)
	a.moves.sets[3] = "none"
	a.play(9, 0, 0, 0)
	a._advance()
	people._motion(a, 0, missing, run)
	a._advance()
	tell("what is ordered goes on", [a.order, a.moves.halted], [9, false])
	people.free()


## Wait 6 with bit 1 (Wait_GoesOn).
func _waits() -> void:
	var a := _stands(20)
	tell("nobody waits for standing", a.has_motion(), false)
	a.usual(3)
	_until(a, 3)
	tell("but for walking", a.has_motion(), true)
	a.usual(1)
	var rounds := 0
	while a.has_motion() and rounds < MANY:
		rounds += 1
		a._advance()
	tell("until he stands again", a.moves.now, 1)
	a = _stands(5)
	a.play(1, 8, 0, 0)
	var glides := a.has_motion()
	for i in 10:
		a._advance()
	tell("standing by order: only while it glides in", [glides, a.has_motion()], [true, false])
	a = _stands(5)
	a.play(9, 0, 0, -1)
	tell("nobody waits for what has no end", a.has_motion(), false)


## Cmd26_Attach and Cmd27_Detach.
func _hangs() -> void:
	var a := _stands(1)
	a.can_be_kicked = false
	a.hang(5, "")
	tell("who hangs is in nobody's way and starts nothing", [a.bumps, a.walls, a.starts_areas], [false, false, false])
	a.hang(6, "")
	a.let_go_of(false)
	tell("and is as before when he is let go, also after a second one", [a.bumps, a.walls, a.starts_areas, a.can_be_kicked], [true, true, true, false])
