extends "res://port/special_check.gd"
## Friends and guests in their own scenes and scripts, played with the buttons: godot --headless -s port/friends_play_check.gd -- [parts, separated by commas]
## Parts: scenes (Ganz and Ridley join in the story), plans (a scene takes somebody's plan and gives another), guests (whom a script of a room makes while their own day goes on),
## days (a way that ends before its hour, seen to its end and left before it), night (of Rocky, who asks which room is loaded), voice (of Cornelia, by day and in her other clothes).

const SECONDS := 100000            # ms one scene may take
const LONG := 24000                # rounds, too
const SIDE := 0x305                # 1 the humans, 2 the others
const JACK := [1, false]
const RIDLEY := [3, true]
const JOINED := [["752:6", [JACK], [JACK, RIDLEY], [3]], ["752:6", [JACK, [42, false]], [JACK, [42, false], RIDLEY], [3]],
	["752:6", [JACK, [42, false], [45, false], [47, false]], [JACK, [45, false], [47, false], RIDLEY], [3]],
	["752:6", [JACK, RIDLEY], [JACK, RIDLEY], [3]], ["756:10", [JACK, RIDLEY], [JACK, RIDLEY], [2, 3]]]      # scene, who is with Jack before and after, whose friend he is then
const PLANS := [["502:29", 1, 0, 9, 1, 1], ["753:8", 2, 1, 10, 3, 1]]      # scene, side, 1 = begun in play and not jumped into, person, his plan and its weight afterwards
const WAYS := [[149, "4c", 11.6], [199, "10a", 18.0]]      # who walks a way whose next part begins on the dot: room, hour
const ELSEWHERE := "a3"
const ROCKY := 9
const HIS_ROOM := "56"             # it is loaded, or not, when the night comes
const CORNELIA := 45
const LINES := [101, 201, 202, 204, 206]
const VOICES := {1: [[2], [3], [1], [0], [4]], 3: [[7], [8], [6], [5], [9]]}       # clothes -> of each line
const MADE := [["25c", 102, 20, 11.95, [], 3, -1], ["2e4", 109, 20, 11.95, [], 3, -1], ["25e", 101, 56, 12.1, [], 3, -1], ["3d", 102, 181, 11.5, [0x41d], 0, -1],
	["3d", 102, 181, 11.5, [0x41d], 3, -1], ["1fa", 102, 32, 12.0, [], 1, 90]]      # room, script, whom it makes, hour, flags, parts of his day that end meanwhile, where he looks as he knocks (-1 = begun without)


## Begins; the rest has to wait for pictures.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	Room.bare = true
	var args := OS.get_cmdline_user_args()
	for part in args[0].split(",") if args else PackedStringArray(["scenes", "plans", "guests", "days", "night", "voice"]):
		if preload("res://port/verdict.gd").missing(self, part):
			wrong += 1
			continue
		await call("_" + part)
	print(preload("res://port/verdict.gd").line("friends_play_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## What a player does while something is told: goes on, answers, puts notes away, and lets the first go who may.
func _press(i: int) -> void:
	var page := field.page as PortMakeRoomPage
	if page:
		if i % 12 == 0:
			page.act("yes" if page.above or PortMakeRoomPage.can_leave(field.state, page.party[page.list.at]) else "down")
		return
	if i % 12:
		return
	field._talk = true
	field._talk_way = randi() % 3 - 1
	if field.people.plate and field.people.plate.up:
		field._kick = true


## Is this person a friend by the mark the talks ask, and in the book of friends, where he is new?
func _friend(who: int) -> Array:
	return [PortRecords.value(field.state, data, who, 0x0d), PortRecords.value(field.state, data, who, 0x48)]


## Plays a scene with the buttons until its script is over. Returns [did it end, lines, notes that were shown, rounds].
func _scene(which: String, whole := true) -> Array:
	var number := int(which.get_slice(":", 1))
	var p := field.people
	p.play_scene(int(which.get_slice(":", 0)), number, whole)
	var began := Time.get_ticks_msec()
	var i := 0
	var said := 0
	var line := -1
	var notes := []
	while i < LONG and Time.get_ticks_msec() - began < SECONDS and p.scripts.running(1, number):
		i += 1
		_press(i)
		await play(1)
		if p.message.up and p.message.line != line:
			line = p.message.line
			said += 1
		if p.plate and p.plate.up and (not notes or notes[-1] != p._plate_of):
			notes.append(p._plate_of)
	return [p.scripts.running(1, number) == null, said, notes, i]


## The scenes in which two of the story join: they are friends after it, and Ridley comes along until the story takes her away again.
func _scenes() -> void:
	for x: Array in JOINED:
		if not await open("a3", 1, [], 12.0, 2):
			return
		field.state.set_flag(SIDE, 2, 2)
		field.state.party.assign(x[1].duplicate(true))
		field.set_meta("pages", true)
		var before: Array = x[3].map(_friend)
		var was := await _scene(x[0])
		tell("%s with %s: it ends" % [x[0], x[1]], was[0], true)
		tell("   friends before and after", [before, x[3].map(_friend)], [x[3].map(func(_w: int) -> Array: return [0, 0]), x[3].map(func(_w: int) -> Array: return [1, 1])])
		tell("   who is with him", field.state.party, x[2])
		print("       %d lines, notes %s, %.0f s" % [was[1], was[2], was[3] / 60.0])


## A scene takes the plan somebody has, and later gives him another of less weight: that one holds.
func _plans() -> void:
	for x: Array in PLANS:
		if not await open("a3", 1, [], 12.0, 2):
			return
		field.state.set_flag(SIDE, 2, x[1])
		var was := await _scene(x[0], x[2] == 0)
		var one: PortPeople.One = field.people.ones[x[3]]
		tell("%s: it ends, and person %d has the plan with its weight" % [x[0], x[3]], [was[0], one.number, one.weight], [true, x[4], x[5]])
		print("       %d lines, %.0f s; his room %x, renewed %s" % [was[1], was[3] / 60.0, one.room, one.renewed])


## Scripts that make a person who lives his own day meanwhile, played to their end. One part of that day after the other ends while he is made: he stays as long as none of them
## names a room, for only such a part has him come or go (Cmdc1_RoomOf).
func _guests() -> void:
	for x: Array in MADE:
		if not await open(x[0], 1, x[4], x[3], 60):
			return
		var p := field.people
		var one: PortPeople.One = p.ones.get(x[2])
		tell("%s:%d: %d lives his day elsewhere at this hour" % [x[0], x[1], x[2]], [one != null and one.plan != null, one != null and one.actor == null], [true, true])
		var run: PortScripts.Run
		if x[6] < 0:
			run = p.scripts.start(3, x[1], 1)
		else:                                            # he knocks
			_put_on(x[1], deg_to_rad(x[6]))
			await play(20)
			field.press_talk()
			await play(1)
			run = p.scripts.running(3, x[1])
		var said := []
		var parts := 0
		var gone := 0
		var with := 0
		var i := 0
		while i < 9000 and run and run.pc:
			i += 1
			_press(i)
			var was := [one.piece, one.begins, one.ends]
			var stood := one.actor != null
			if stood:
				with += 1
				if parts < x[5] and with > 3 and one.ends >= 0:      # the hour of the next part has come
					field.state.clock += maxi(one.ends - field.state.second(), 0) + 1
			await play(1)
			if was != [one.piece, one.begins, one.ends]:
				parts += 1
				gone += int(stood and not one.actor and run.pc > 0)
			if p.message.up and (not said or said[-1] != p.message.line):
				said.append(p.message.line)
		tell("   it ends, %d parts of his day were over meanwhile, and none of them took him away" % x[5], [run.pc if run else -1, parts, gone], [0, x[5], 0])
		print("       said %s, %d rounds, %d with him; afterwards here %s, his room %x" % [said, i, with, one.actor != null, maxi(one.room, 0)])


## Somebody walks a way of his day whose next part has its fixed hour. Jack watches: he comes to its end, stands, and goes on when that hour strikes.
func _days() -> void:
	for x: Array in WAYS:
		if not await open(x[1], 1, [], x[2], 5):
			return
		var p := field.people
		var one: PortPeople.One = p.ones[x[0]]
		p.give_plan(one, 1, 9)
		field.enter(ELSEWHERE, 1)
		field.state.clock = int(x[2] * PortState.HOUR)
		p.begin_day()
		await play(3)
		field.enter(x[1], 1)
		await play(5)
		var part := [one.kind, one.piece, one.ends]
		tell("%d in room %s walks, and what follows has its hour" % x.slice(0, 2), [one.actor != null, one.kind, one.exact], [true, 4, true])
		if not one.actor:
			continue
		var came := await play(4000, func() -> bool: return p.scripts.running(one.kind, one.piece, one.id) == null)
		var early: bool = field.state.second() < part[2]
		await play(5)
		tell("   his way is over before the hour: it is behind him, and he waits", [came, early, one.clock == one.ends, [one.kind, one.piece, one.ends] == part], [true, true, true, true])
		await play(4000, func() -> bool: return field.state.second() >= part[2])
		await play(5)
		tell("   at its hour the next part begins", [one.kind, one.piece, one.ends] != part, true)


## The night of Rocky: his part of the story goes on in one way when his room is loaded as it falls, and in another when Jack sleeps elsewhere, wherever he himself is.
func _night() -> void:
	for x: Array in [["a3", 4, 1], [HIS_ROOM, 5, 0]]:
		if not await open(x[0], 1, [], 12.0, 2):
			return
		var s := field.state
		s.set_flag(SIDE, 2, 1)
		s.set_flag(0x1d64, 1, 2)
		s.flags[0x1a4d] = 0 if x[2] else 1
		field.people.set_value(ROCKY, 0x12, 3)
		field.people.ones[ROCKY].room = HIS_ROOM.hex_to_int()
		field.people.days._play(ROCKY, ROCKY)
		tell("the night falls in room %s: his number and his mark" % x[0], [field.people.value(ROCKY, 0x12), int(s.flags[0x1a4d])], [x[1], x[2]])


## Every line of Cornelia's talk in the plan 20 is said with the voice of what she wears.
func _voice() -> void:
	for clothes: int in [1, 3]:
		if not await open("a3", 1, [], 12.0, 60):
			return
		var p := field.people
		p.sound.noting = true
		p.sound.notes.clear()
		var one := p._bring(CORNELIA, clothes)
		one.number = 20
		if not one.actor:
			tell("she is here", false, true)
			continue
		one.actor.enter(field.ground, field.jack.at + Vector3(80, 0, 0), 0)
		one.actor.shown = true
		await play(5)
		var heard := []
		for line: int in LINES:
			p.sound.notes.clear()
			var run := p.scripts.start(13, 0, CORNELIA)
			run.vars[0] = line                           # whoever begins this talk has chosen the line
			var i := 0
			while i < 600 and p.scripts.running(13, 0, CORNELIA):
				i += 1
				_press(i)
				await play(1)
			heard.append(p.sound.notes.map(func(n: Array) -> int: return n[1] / 10000 if n[1] % 10000 == CORNELIA else -1))
		tell("Cornelia in her clothes %d says the lines %s with the voices" % [clothes, LINES], heard, VOICES[clothes])

