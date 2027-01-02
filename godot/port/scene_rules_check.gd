extends SceneTree
## Orders of scenes, each against what the functions of the original do with them: godot --headless -s port/scene_rules_check.gd -- [POINT ..]
## Points 159 to 175 of docs/differences.md; each line fails with the rule as it was before.

const PLACED := 16                 # rounds after coming into a room until everybody stands
const SWORD := 101                 # a weapon for two hands
const SCRIPT := 21255749           # how every script begins
const FREE_VARIABLE := 1000        # the first of the script's own

var wrong := 0                     # how many lines differ
var _cases := 0                    # and how many were tried
var field: PortField               # the game
var p: PortPeople                  # its people
var here: Array[PortPeople.One] = []      # who is in the room
var r: PortScripts.Run             # a script that asks and orders


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## Every part, one after the other.
func _run() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.set_process(false)
	field.start(data, Mods.new("", true), "1f8", 1)
	field.hand = Vector2.ZERO
	p = field.people
	_play(PLACED)
	for one: PortPeople.One in p.ones.values():
		if one.actor and one.id > 1 and one.id <= 304:
			here.append(one)
	print("%d people here" % here.size())
	r = PortScripts.Run.new()
	r.vars.resize(10)
	r.who = here[0].id
	if _asked("159"):
		_doubles()
	if _asked("163"):
		_noted_turn()
	if _asked("168"):
		_hung()
	if _asked("175"):
		_cast()
	if _asked("164"):
		_worn()
	if _asked("169"):
		_ways()
	if _asked("166"):
		_loaded()
	if _asked("171"):
		_mark()
	if _asked("173"):
		_room()
	if _asked("167"):
		_flight()
	if _asked("174"):
		_cure()
	print(preload("res://port/verdict.gd").line("scene_rules_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Is this point asked for? Without any all are.
func _asked(point: String) -> bool:
	var args := OS.get_cmdline_user_args()
	return args.is_empty() or point in args


## So many rounds go by.
func _play(rounds: int) -> void:
	for i in rounds:
		field._physics_process(1 / 60.0)


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	_cases += 1
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## The bits of a number with a point, as they stand in a script.
func _bits(x: float) -> int:
	return PackedFloat32Array([x]).to_byte_array().decode_u32(0)


## The leader's double is not the leader (159).
func _doubles() -> void:
	var paint := PortPaint.new()
	paint.order(PackedInt64Array([0x80000001, 0]), 0, "", -1)
	paint.set_out(PortPaint.COLOUR, 1, [], Vector3.ONE, Vector3.ZERO, 10, false, false)
	var after_stop := PortPaint.of_copy(paint).fades.size()
	paint.order(PackedInt64Array([0x80000040, 0, 0]), 0, "", 10)
	var after_start := PortPaint.of_copy(paint).fades.size()
	tell("only a newly ordered inheritable fade reaches the double", [after_stop, after_start], [0, 1])
	tell("159 the leader and his first double", [p.scripts.actor(0x26ac, r), p.scripts.actor(0x126ac, r)], [1, 0x10001])


## A question about a turn leaves it beside the noted place (163).
func _noted_turn() -> void:
	here[0].actor.heading = 2.0
	p.command(0x36, 0, PackedInt64Array([1 << 16 | FREE_VARIABLE]), r)
	p.command(0x36, 0, PackedInt64Array([8 << 16 | FREE_VARIABLE]), r)
	tell("163 degrees in the variable", r.vars[0], 114)
	tell("163 place 1011 looks the same way", snappedf(p._spot(1011, r)[1], 0.01), 2.0)
	tell("163 place 1013 is the turn", p._spot(1013, r)[0].snappedf(0.01), Vector3(0, 2, 0))
	p.scripts._reckon(PackedInt64Array([0x1 << 8 | 5 << 4, 1 << 24 | 1013, FREE_VARIABLE]), r)
	tell("163 it is set in degrees", snappedf((r.get("turn") as Vector3).y, 0.01), snappedf(deg_to_rad(114), 0.01))
	p.scripts._reckon(PackedInt64Array([5 << 8 | 1 << 4, FREE_VARIABLE, 1 << 24 | 1013]), r)
	tell("163 and read in whole radians", r.vars[0], 1)


## What hangs on somebody goes and comes with him if the order says so (168).
func _hung() -> void:
	var on := here[1].actor
	on.hung_on = here[0].id
	p.command(0x22, 0x80, PackedInt64Array([]), r)
	tell("168 without bit 6 only he is hidden", [here[0].actor.shown, on.shown], [false, true])
	p.command(0x22, 0xc0, PackedInt64Array([]), r)
	tell("168 with it both", [here[0].actor.shown, on.shown], [false, false])
	p.command(0x22, 0x40, PackedInt64Array([]), r)
	tell("168 and back", [here[0].actor.shown, on.shown], [true, true])
	on.hung_on = 0


## Who is not on the list goes at once or fades (175).
func _cast() -> void:
	var a := here[1].actor
	a.shown = true
	var original := a.copy_of
	a.copy_of = here[0].actor
	p.command(0x39, 1 | 1 << 5, PackedInt64Array([here[0].id]), r)
	p.call("_step_cast")
	tell("a model double is exempt from the cast list", [a.staged, p.on_stage(here[1].id)], [1.0, true])
	p.command(0x39, 0x80, PackedInt64Array([]), r)
	a.copy_of = original
	p.command(0x39, 1 | 1 << 5, PackedInt64Array([here[0].id]), r)
	p.call("_step_cast")
	tell("175 way 1: gone at once", [a.get("staged"), p.on_stage(here[1].id), p.on_stage(here[0].id)], [0.0, false, true])
	p.command(0x39, 0x80, PackedInt64Array([]), r)
	p.call("_step_cast")
	p.command(0x39, 1, PackedInt64Array([here[0].id]), r)
	p.call("_step_cast")
	tell("2017 no way said: gone at once", a.get("staged"), 0.0)
	p.command(0x39, 0x80, PackedInt64Array([]), r)
	tell("2017 and there at once", [a.get("staged"), a.get("seen")], [1.0, 1.0])
	p.command(0x39, 1 | 2 << 5, PackedInt64Array([here[0].id]), r)
	for i in 6:
		p.call("_step_cast")
	tell("175 way 2: half gone after 6 rounds", [snappedf(float(a.get("staged")), 0.01), p.on_stage(here[1].id)], [0.5, true])
	for i in 7:
		p.call("_step_cast")
	tell("175 way 2: gone after 12", p.on_stage(here[1].id), false)
	p.command(0x39, 0x80, PackedInt64Array([]), r)
	for i in 5:
		p.call("_step_cast")
	tell("2017 whose list faded comes back so, too", snappedf(float(a.get("staged")), 0.01), 0.5)
	p.call("_step_cast", true)
	a.marks |= 8
	p.command(0x39, 1 | 1 << 5, PackedInt64Array([here[0].id]), r)
	for i in 20:
		p.call("_step_cast")
	tell("who must not be talked to stays, and his script goes on", [a.get("staged"), p.stands_still(here[1].id)], [1.0, false])
	a.marks &= ~8
	for i in 6:
		p.call("_step_cast")
	tell("after that he fades, even without fading", snappedf(float(a.get("staged")), 0.01), 0.5)
	p.command(0x39, 0x80, PackedInt64Array([]), r)
	p.call("_step_cast", true)


## Weapons are seen outside of fights when a scene says so (164).
func _worn() -> void:
	var s := field.state
	PortBag.add(s, field.data, 1, SWORD, 1)
	p.days.wear(1, 2, SWORD | 1 << 16)
	var order := func(how: int, group: int) -> void: p.command(0x1a, how << 6 | 1, PackedInt64Array([1, group << 24]), r)
	order.call(2, 1)
	tell("164 the weapon in use is seen, and nothing else", (p.led.get("held") as Dictionary).keys(), [SWORD])
	order.call(3, 1)
	tell("164 hidden", (p.led.get("held") as Dictionary).keys(), [])
	order.call(2, 0)
	tell("164 all that is in use", (p.led.get("held") as Dictionary).keys(), s.worn_by(1))
	p.days.wear(1, 2, SWORD)
	p.call("_look_after_worn")
	tell("164 what is taken off is gone", (p.led.get("held") as Dictionary).has(SWORD), false)
	order.call(1, 0)
	tell("164 all off", (p.led.get("held") as Dictionary).keys(), [])


## Bit 2 of command 22: the way in his movements does not move him (169).
func _ways() -> void:
	p.command(0x22, 4, PackedInt64Array([]), r)
	tell("169 not moved by a movement", here[0].actor.get("goes_by_motion"), false)
	p.command(0x22, 0, PackedInt64Array([]), r)
	tell("169 moved again", here[0].actor.get("goes_by_motion"), true)


## Which room is loaded in a place, asked by somebody who is in another one (166).
func _loaded() -> void:
	var mine := r.who
	var room := p.room
	for one: PortPeople.One in p.ones.values():
		if one.room not in [field.people.room, PortPeople.NOWHERE]:
			r.who = one.id
			tell("166 he is elsewhere", p.scripts.holds(12, 0, p.room, r), false)
			break
	tell("166 the room in place 0, another one", [0x1f8, 0x56].map(func(n: int) -> bool: return p.scripts.holds(12, 0, 1 << 29 | n, r)), [true, false])
	var asked := []
	for kind: String in ["people", "wild", "scenes", "rooms", ""]:
		for file in DirAccess.get_files_at(p.data.path_join("scripts").path_join(kind)):
			if kind or file == "nights.json":
				_find_loaded(JSON.parse_string(FileAccess.get_file_as_string(p.data.path_join("scripts").path_join(kind).path_join(file))), asked)
	var right := asked.filter(func(w: Array) -> bool:
		return [w[1] & 0xffff, 0x7ff].map(func(n: int) -> bool:
			p.room = n
			return p.scripts.holds(12, w[0], w[1], r)) == [true, false])
	p.room = room
	tell("166 all uses in the scripts, word for word: right in their room and in another one", [asked.size(), right.size()], [27, 27])
	r.who = mine


## Collects from a file of scripts, however deep they lie, the two words of every condition 12 that asks for the room loaded in a place.
func _find_loaded(o: Variant, out: Array) -> void:
	if o is Dictionary:
		for x: Variant in (o as Dictionary).values():
			_find_loaded(x, out)
	elif o is Array and o.size() > 3 and (o[0] is float or o[0] is int) and int(o[0]) == SCRIPT:
		var pc := 3
		while pc < (int(o[2]) if o[2] else o.size()):
			var word := int(o[pc])
			if word & 255 >= 0xf0:
				pc += 1
				continue
			if word >> 8 & 255 > 2 and word & 255 in [1, 2, 3, 4] and int(o[pc + 1]) >> 24 & 127 == 12 and (int(o[pc + 2]) | int(o[pc + 3])) >> 29 & 7:
				out.append([int(o[pc + 2]), int(o[pc + 3])])
			pc += 1 + (word >> 8 & 255)


## The mark in the party (171).
func _mark() -> void:
	var s := field.state
	s.party.assign([[1, false], [2, false], [3, true]])
	p.command(0x18, 3, PackedInt64Array([3]), r)
	tell("171 the third has the mark, and nobody leads otherwise", [s.get("marked"), s.leads], [3, 1])
	p.command(0x18, 3, PackedInt64Array([5]), r)
	tell("171 somebody who is not with us takes it from all", s.get("marked"), 0)
	p.command(0x18, 3, PackedInt64Array([2]), r)
	p.command(0x18, 0, PackedInt64Array([3]), r)
	tell("1208 another one leaves: the mark stays, but he who must stay is still there", [s.marked, s.party.size()], [2, 3])
	p.command(0x18, 0, PackedInt64Array([2]), r)
	p.command(0x18, 1, PackedInt64Array([2]), r)
	tell("1208 who leaves and comes back has the mark no more", [s.marked, s.party.size()], [0, 3])
	s.party.assign([[1, false]])


## The room is taken away until the next one (173).
func _room() -> void:
	p.command(0x43, 0, PackedInt64Array([]), r)
	tell("173 no room is seen", p.whole, false)
	field.enter("11c", 1)
	tell("173 until the next", p.whole, true)


## A flight of a camera that lies in the room (167).
func _flight() -> void:
	field.enter("11c", 1)
	p.command(0x50, 2, PackedInt64Array([0x20002]), r)
	p.shot.camera = "AnimCam02"
	p.command(0x53, 0xc0, PackedInt64Array([]), r)
	var begins := p.shot.eye
	var rounds := 0
	while p.shot.busy() and rounds < 1000:
		p.shot.step(func(_who: int, _off: Vector3, _turns: bool) -> Vector3: return Vector3.INF)
		rounds += 1
	tell("167 the flight of the totem's camera takes 145 rounds and one to end", rounds, 146)
	tell("167 and has moved it", p.shot.eye.distance_to(begins) > 100, true)


## Effect 9013 heals ailments, but nobody who is down (174).
func _cure() -> void:
	var out := []
	for ill: int in [3, PortUse.DOWN]:
		PortRecords.of(field.state, field.data, 45)["ailment"] = ill
		p.command(0xd5, 3, PackedInt64Array([0x9013, 45, 45, 0]), r)
		out.append(PortRecords.of(field.state, field.data, 45)["ailment"])
	tell("174 healed, and still down", out, [0, PortUse.DOWN])
	var one := PortRecords.of(field.state, field.data, 45)
	var days := p.days
	var before := days.fight
	days.fight = {order = [], against = [], by = -1}     # stays noted when the fight is over
	days.fighting = false
	one["ailment"] = 3
	one["atk"] = one.get("atk", 1)
	one["atk_bonus"] = 777
	p.command(0xd5, 3, PackedInt64Array([0x9013, 45, 45, 0]), r)
	tell("174 healed after a fight too, and what he gains is counted anew", [one["ailment"], one["atk_bonus"]], [0, 0])
	days.fight = before
