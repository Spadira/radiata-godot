extends SceneTree
## What the player feels as in the original: when the stick is looked at, when a kick or a talk is refused, the middle pace, and how the camera of a fight gets going.
## godot --headless -s port/as_original_check.gd

const FULL := 90.0
var data := ProjectSettings.globalize_path("res://").path_join("../data")  # folder of the converted data
var wrong := 0  # how many lines differ


## Begins; the rest has to wait for the tree.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## Every part, one after the other.
func _go() -> void:
	await process_frame
	_stick()
	_waits()
	await _door()
	_pace()
	_camera()
	print("as_original_check: %d WRONG" % wrong)
	PortStock.clear()  # Standalone checks bypass main._exit_tree().
	quit()


## Jack alone in a wide room, standing.
func _jack() -> PortJack:
	var j := PortJack.new()
	j.moves = PortMoves.open(data, "1083")
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	j.enter(PortGround.open(info), Vector3.ZERO, 0)
	return j


## Lets him walk towards `from`, lets go for so many rounds, then points towards `to`. Returns the round from there on in which he sets out.
func _sets_out(from: float, gap: int, to: float) -> int:
	var j := _jack()
	for i in 40:
		j.step(from, FULL)
	for i in gap:
		j.step(from, 0)
	var stood := false
	for i in 40:
		j.step(to, FULL)
		stood = stood or j.moves.now == PortJack.STAND
		if stood and j.moves.now != PortJack.STAND:
			return i + 1
	return -1


## The stick and the glides.
func _stick() -> void:
	# Pad_Read filters all four axes. Reading twice within a round must not remove the pause.
	var first := PortPad._right_frame + 2
	tell("right stick begins", PortPad._right_sample(Vector2(80, 20), first), Vector2(80, 20))
	tell("right X reverses", PortPad._right_sample(Vector2(-80, 30), first + 1), Vector2(0, 30))
	tell("same round", PortPad._right_sample(Vector2(-80, 30), first + 1), Vector2(0, 30))
	tell("right Y reverses as X resumes", PortPad._right_sample(Vector2(-80, -20), first + 2), Vector2(-80, 0))
	tell("both axes resume", PortPad._right_sample(Vector2(-80, -20), first + 3), Vector2(-80, -20))
	tell("gap skips stale input", PortPad._right_sample(Vector2(80, 20), first + 5), Vector2(80, 20))
	PortPad._right_frame = -2
	PortPad._right_axes = Vector2.ZERO
	var j := _jack()
	j.step(0, FULL)
	var stops := -1
	for i in 30:
		j.step(0, 0)
		if stops < 0 and i > 0 and j.moves.now == PortJack.STAND:
			stops = i + 1
	tell("a push of one round: the round after it in which he begins to stand", stops, 5)
	# the glide of 10 rounds goes at the pace he will have, 1.2, as soon as the stick is pushed again (Player_Advance 0028cbb0, Jack_Pace): two rounds at 1, seven at 1.2, then he sets out
	tell("the same direction again after 2 rounds: the round in which he sets out", _sets_out(PI / 2, 2, PI / 2), 9)
	tell("left, middle for 2 rounds, right", _sets_out(PI / 2, 2, -PI / 2), 2)
	tell("left let go 5 rounds before right", _sets_out(PI / 2, 5, -PI / 2), 2)
	tell("exactly 45 degrees beside the last direction: counts as the same", _sets_out(0, 2, PI / 4), 9)
	tell("46 degrees beside it: another one", _sets_out(0, 2, deg_to_rad(46)), 2)
	j = _jack()
	for i in 40:
		j.step(0, FULL)
	var was := j.at
	j.step(PI / 2, FULL)
	tell("the stick held over to the side: he goes there in the same round", [absf(j.at.z - was.z) < 0.01, j.at.x > was.x], [true, true])
	j = _jack()
	j.step(0, 0, true)
	for i in 200:
		j.step(0, FULL)
		if j.moves.now != PortJack.KICK:
			break
	var after := 0
	while j.moves.now == PortJack.STAND and after < 40:
		j.step(0, FULL)
		after += 1
	tell("after a kick: the round in which he sets out (it ends without a glide, MotionRules_Next 002bcfa0)", after, 1)
	for walks: int in [1, 40]:                           # cross in the round after he set out, and after he let go: lost (MotionWish_Take); pressed again behind the glide it counts
		j = _jack()
		for i in walks:
			j.step(0, FULL)
		j.step(0, FULL if walks == 1 else 0.0)
		j.step(0, FULL if walks == 1 else 0.0, true)
		var kicks := false
		for i in 40:
			kicks = kicks or j.moves.now == PortJack.KICK
			j.step(0, FULL if walks == 1 else 0.0)
		var later := j.moves.time >= 0
		j.step(0, FULL if walks == 1 else 0.0, true)
		tell("cross in the first round of %s: [he kicks, no glide 40 rounds later, cross then: he kicks]" % ("setting out" if walks == 1 else "coming to a stand"), [kicks, later, j.moves.now == PortJack.KICK], [false, true, true])


## A field in a room, at noon.
func _field(id: String, way: int) -> PortField:
	PortField.silent = true
	var f := PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.set_process(false)
	f.state = PortState.new()
	f.state.clock = 12 * 216000
	f.start(data, Mods.new("", true), id, way)
	f.hand = Vector2.ZERO
	for i in 60:
		f._physics_process(1 / 60.0)
	return f


## Cross is pressed anew in every round: the round in which he kicks.
func _kicks_after(f: PortField) -> int:
	for i in 120:
		f._kick = true
		f._physics_process(1 / 60.0)
		if f.jack.moves.now == PortJack.KICK:
			for k in 60:
				f._physics_process(1 / 60.0)
			return i + 1
	return -1


## Puts him 70 cm before somebody, on any side from which he can be spoken to. false = there is none.
func _before(f: PortField, one: PortPeople.One) -> bool:
	for turn in 8:
		var way := turn * TAU / 8
		f.jack.enter(f.ground, one.actor.at - Vector3(sin(way), 0, cos(way)) * 70, way)
		if f.people.whom_to_talk_to() == one:
			return true
	return false


## The waiting times, and what is refused while it gets bright or he kicks.
func _waits() -> void:
	var f := _field("1f", 1)
	tell("a kick, nothing before it", _kicks_after(f), 1)
	var who: PortPeople.One = null
	for one: PortPeople.One in f.people.ones.values():
		if not who and one.actor and one.actor.shown and one.id > 1 and one.id <= PortPeople.PEOPLE and _before(f, one):
			who = one
	tell("somebody to talk to", who != null, true)
	if not who:
		return
	f.jack.enter(f.ground, f.jack.at - Vector3(sin(f.jack.heading), 0, cos(f.jack.heading)) * 200, f.jack.heading + PI)
	who.talk = 1                                         # his answer is over: the round of the people ends the talk, as in the game
	f._physics_process(1 / 60.0)
	tell("a kick after a talk: the round after its end in which it is done", _kicks_after(f), 48)
	f._show_unheard(PortPage.new())
	f.page.closed.emit(0)
	tell("a kick after menu or map", _kicks_after(f), 30)
	f.people.dark = 1.0
	f.people._dark_to = 0.0
	f.people._dark_step = 0.1
	tell("a kick while it gets bright in 10 rounds", _kicks_after(f), 11)
	f.people._rest_from_talk = 0
	tell("he can speak to him", _before(f, who), true)
	f.jack.moves.begin(PortJack.KICK)
	f._talk = true
	f._physics_process(1 / 60.0)
	tell("circle in the middle of a kick: does somebody answer", f.people.scripts.running(13, -1) != null, false)
	f.people._rest_from_talk = 0
	f.jack.moves.begin(PortJack.STAND)
	_before(f, who)
	f._talk = true
	f._physics_process(1 / 60.0)
	tell("  and when he stands", f.people.scripts.running(13, -1) != null, true)
	f.free()


## Pressed while it gets bright behind a door.
func _door() -> void:
	var f := _field("a3", 1)
	f.set_physics_process(true)
	f.set_process(true)
	for d: Array in f._doors:
		var spot := f.ground.at_door(int(d[0]))
		if int(d[1]) or not d[2] or spot == Vector3.INF:
			continue
		f.jack.enter(f.ground, spot, 0)
		f.jack.door = int(d[0])
		f._left_door = true
		break
	var pressed := false
	for i in 1200:
		await physics_frame
		var bright := f.room and f.room.id != "a3" and f._dark.modulate.a < 0.9
		if bright and not pressed:
			f._kick = true
			pressed = true
		if pressed and f._dark.modulate.a == 0:
			break
	var kicks := f._kick
	for i in 10:
		await physics_frame
		kicks = kicks or f.jack.moves.now == PortJack.KICK
	tell("cross while it gets bright behind a door: [pressed, he kicks]", [pressed, kicks], [true, false])
	f.queue_free()
	await process_frame


## The Leprechaun holds him at the middle pace.
func _pace() -> void:
	var f := _field("a3", 1)
	for worn: bool in [false, true]:
		if worn:
			f.state.things[1] = f.state.things.get(1, {})
			f.state.things[1][648] = 1
			f.state.worn[1] = f.state.worn.get(1, {})
			f.state.worn[1][648] = 1
			f._dress()
		var group := -1
		for i in 40:
			f.hand = Vector2(0, 1 if worn else -1)
			f._physics_process(1 / 60.0)
			if f.jack.moves.now % 30 in [3, 4]:
				group = f.jack.moves.now / 30
		tell("stick at its end, %s: the pace (1 runs, 2 between)" % ["with the Leprechaun" if worn else "as usual"], group, 2 if worn else 1)
	f.free()


## The camera of a fight: how it gets going by hand, and how it turns round by itself.
func _camera() -> void:
	var f := PortFight.new(data)
	root.add_child(f)
	f.angle = 0
	f.turning = 1
	var top := 0
	for i in 60:
		f._turn()
		if not top and f._speed > 0.0349:
			top = i + 1
	tell("R2 held: the round in which it turns at full speed", top, 9)
	print("       in 60 rounds it turned by %.0f degrees" % rad_to_deg(f.angle))
	f.turning = -1
	f._turn()
	f._turn()
	tell("L2 right after it: within a picture it turns the other way", f._speed < 0, true)
	f.turning = 0
	f._speed = 0
	f.angle = 0
	f.turn_to(2, PortFightCamera.BY_BUTTON)
	for i in 25:
		f._turn()
	f.turn_to(f.angle - 2, PortFightCamera.BY_BUTTON)
	var turned := 0
	for i in 60:
		f._turn()
		if f._speed < 0:
			turned = i + 1
			break
	tell("by itself, after 25 rounds the other way: the round in which it turns back", turned, 26)
	for i in 300:
		f._turn()
	tell("  and it comes to rest at its goal", [f.turns(), is_finite(f._goal)], [false, false])
	f.queue_free()
