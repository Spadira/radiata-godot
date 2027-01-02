extends SceneTree
## Small rules about people, walls and heads, each against what the functions of the original say: godot --headless -s port/people_rules_check.gd
## Each line fails with the rule as it was before.

const GO := 1 << 31  # top bit of a command: the next one in the same turn

var wrong := 0  # how many lines differ


## People who only hand out the scripts of this check.
class Stage:
	extends PortPeople
	var files := {}                # [kind, number] -> words

	## The words of a script, [] = there is none.
	func words_of(kind: int, number: int, _who: int) -> Array:
		return files.get([kind, number], [])


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## Every part, one after the other.
func _run() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_waits()
	_stops()
	_sprites(data)
	_ordered()
	_scene_ends(data)
	_listed()
	_heads()
	_walls()
	_zones()
	_people(data)
	_plans(data)
	_feet(data)
	_field_flags(data)
	_seen(data)
	_near(data)
	_kicked(data)
	await _door(data)
	_flies(data)
	_notes(data)
	_guards()
	_fright(data)
	_hidden(data)
	_drifts(data)
	_ended(data)
	_from_camera(data)
	_party(data)
	_bodies_by_clothes(data)
	_turn_of_movement()
	_script_values(data)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Whom a scene has brought into a room when the order to change it lets go whom nobody needs: people come along, also those without a day of their own; creatures and copies do not (Room_SwitchUpdate).
func _brought(f: PortField) -> void:
	var p := f.people
	var r := PortScripts.open([0, 0, 3], 1, 0, 1)
	p.scripts.runs.append(r)
	var all := [266, 1012, 20 | 100 << 16]
	var came := all.map(func(n: int) -> bool: return p._bring(n, 255) != null)
	p.loose_go = true
	f.enter("1fb", 1)
	tell("a scene's guests, a person, a creature, a copy: brought, and still there in the next room", [came, all.map(func(n: int) -> bool: return p.ones.has(n) and p.ones[n].actor != null)], [[true, true, true], [true, false, false]])
	p.scripts.runs.erase(r)
	f.enter("1f8", 1)


## Command 32 with bit 31 reaches the copies of command d3 and nobody else with the same number, with bit 29 everybody below him.
func _dyed(f: PortField) -> void:
	var p := f.people
	var r := PortScripts.open([0, 0, 3], 1, 0, 1)
	var all := [20 | 100 << 16, 20 | 101 << 16, 20 | 102 << 16, 1012, 266]
	for n: int in all:
		p._bring(n, 255)
	var them := all.map(func(n: int) -> PortActor: return p.ones[n].actor)
	them[2].copy_of = them[0]
	them[3].hung_on = all[0]
	them[4].hung_on = all[3]
	var found := []
	for flags: int in [0x20000, 0x80020000, 0x20020000]:
		p.command(0x32, 1, PackedInt64Array([all[0], flags, 0, 0]), r)
		found.append(them.map(func(a: PortActor) -> bool: return a.clear < 0.5))
		for n: int in all:
			p.command(0x32, 1, PackedInt64Array([n, 0x20000, 0, 0x3f800000]), r)
	tell("made away: him, one of the same number, his copy, who hangs on him, who hangs on that; alone, with copies, with all below", found, [[true, false, false, false, false], [true, false, true, false, false], [true, false, false, true, true]])
	for n: int in all:
		p._leave(p.ones[n])
		p.ones.erase(n)


## Command 32 that ends what runs: which bit and which number belong to what (Cmd32_ActorColour, ActorFade_StopColourOne 0028f950, ActorFade_StopAlphaOne 0028fd90).
func _stops() -> void:
	var found := []
	for how: int in [0x01, 0x09, 0x101, 0x20, 0x220, 0x30]:
		var p := PortPaint.of_tree([["a", -1]])
		for kind: int in [PortPaint.COLOUR, PortPaint.OPACITY]:
			for n in 3:
				p.set_out(kind, n, [], Vector3.ONE, Vector3.ZERO, 10, false, false)
		p.order(PackedInt64Array([how, 0]), 0, "", -1)
		found.append("".join(p.fades.map(func(x: PortPaint.Fade) -> String: return "co"[x.kind] + str(x.slot))))
	tell("what still runs after an order to end: opacities, opacity 1, opacities, colours, colour 2, colours", found, ["c0c1c2", "c0c1c2o0o2", "c0c1c2", "o0o1o2", "c0c1o0o1o2", "o0o1o2"])


## Command 6a, round by round: from the value there was, in whole steps, colours from 0 to 255; its last round is one after the last value has come (SpriteMove_Step 00308f90, Animation_Advance 00309990).
func _sprites(data: String) -> void:
	var l := PortLayers.open(data, Mods.new("", true))
	var p: PortFlat.Piece = l._all[0][0]
	p.colours[0].r = 200 / 128.0
	var seen := []
	for v: float in [100.0, -100.0]:
		seen.append(_moved(l, 1, 0, v, 10, 1, 0, func() -> int: return roundi(p.colours[0].r * 128)))
	tell("a colour of 200 and 100 more, then 100 less, in 10 rounds", seen, [[200, 210, 220, 230, 240, 250, 255, 255, 255, 255, 255], [255, 245, 235, 225, 215, 205, 195, 185, 175, 165, 155]])
	p.at = Vector2(5, 0)
	tell("a place, 10 more in steps of 4; backwards; one that should come again", [_moved(l, 2, 0, 10, 5, 4, 0, func() -> int: return int(p.at.x)), _moved(l, 2, 0x2000, 10, 5, 1, 0, func() -> int: return int(p.at.x)), _moved(l, 2, 0x4000, 10, 5, 1, 3, func() -> int: return int(p.at.x))], [[5, 5, 9, 9, 13, 13], [21, 19, 17, 15, 13], [13, 15, 17, 19, 21]])
	l.free()


## The values in each round of one change of sprite 0.
func _moved(l: PortLayers, kind: int, how: int, by: float, rounds: float, steps: int, times: int, value: Callable) -> Array:
	var real := func(x: float) -> int: return PackedFloat32Array([x]).to_byte_array().decode_u32(0)
	l.command(0x6a, kind << 4, PackedInt64Array([how << 16, real.call(rounds), real.call(by), times << 16 | steps]))
	var out := []
	while l._changes and out.size() < 40:
		l.step()
		out.append(value.call())
	return out


## A size a script gives to all of a figure (ObjectFade_SizeByName): the pig of 0.85 in the wild has every bone of that size and not each smaller than the one it hangs on,
## since the size above does not count for a bone (Object_UpdateMatrix). The root brings its hips down by as much, so it stands on the ground. A thing that hangs on something large keeps its own size.
func _sized(f: PortField) -> void:
	var p := f.people
	var a := p._bring(1056, 255).actor
	var m := a.moves
	var hips := m.numbered("Bip01")
	var head := m.numbered("Bip01 Head")
	var before := m.matrices(Vector3.ZERO, 0)
	var real := func(x: float) -> int: return PackedFloat32Array([x]).to_byte_array().decode_u32(0)
	p._colour(a, 1056, PackedInt64Array([0x800, 0, real.call(0.85), real.call(0.85), real.call(0.85)]), 0, "", 0.0)
	var after := m.matrices(Vector3.ZERO, 0)
	tell("a pig of 0.85: the size of its root, hips and head", [0, hips, head].map(func(i: int) -> float: return snappedf(after[i].basis.get_scale().x, 0.001)), [0.85, 0.85, 0.85])
	tell("and how high its hips are, as a part of before", snappedf(after[hips].origin.y / before[hips].origin.y, 0.001), 0.85)
	tell("how far its head is from the hips", snappedf(after[head].origin.distance_to(after[hips].origin) / before[head].origin.distance_to(before[hips].origin), 0.001), 0.85)
	var hand := Transform3D(Basis.from_scale(Vector3.ONE * 3), Vector3(1, 0, 0))
	var hangs := m.matrices(Vector3(0, 0, -10), 0, Vector3.ZERO, hand)[0]
	tell("on something three times as large: its size, and its place with that size", [snappedf(hangs.basis.get_scale().x, 0.001), hangs.origin.snappedf(0.001)], [0.85, Vector3(1, 0, 0.3)])
	p._leave(p.ones[1056])
	p.ones.erase(1056)


## The live picture of somebody is a copy: colours as when it was made, and later only what is ordered for copies too (Mesh_CopyFrom 0020a380, ActorFades_OnCopy 00285050, TalkPortrait_FadeOut 002ef4f0).
func _pictured(f: PortField) -> void:
	var p := f.people
	var a := p._bring(1012, 255).actor
	var real := func(x: float) -> int: return PackedFloat32Array([x]).to_byte_array().decode_u32(0)
	var solid := func() -> Array:
		var on: Variant = p.busts._all[0].get("paint")
		return [snappedf(a.paint.tone(-1).w, 0.01), snappedf(on.tone(-1).w, 0.01) if on else 1.0]
	var order := func(how: int, to: float, rounds: float) -> void: p._colour(a, 1012, PackedInt64Array([how | 0x40, 0, real.call(to)]), 0, "", rounds)
	var found := []
	order.call(0, 0.8, 0.0)
	order.call(0x100, 0.0, 10.0)
	order.call(0x80000000 | 0x200, 0.5, 10.0)
	a.seen = 1.0
	p.busts.show_of(1012, 0, 0, p._walker)
	found.append(solid.call())
	for i in 11:                                           # the first round shows where it begins
		a.step_fades()
		p.busts.step(null, p._walker, Vector3.ZERO, Vector3.ONE)
	found.append(solid.call())
	order.call(0x100, 1.0, 0.0)
	order.call(0, 1.0, 0.0)
	found.append(solid.call())
	order.call(0x80000000, 0.6, 0.0)
	found.append(solid.call())
	tell("him and his picture: when it is made, after a fade of his own and one for copies, after two orders for him, after one for copies", found, [[0.8, 0.8], [0.0, 0.4], [0.5, 0.4 ], [0.3, 0.3]])
	p.busts.away()
	a.paint = null
	a.seen = 0.4
	p.busts.show_of(1012, 0, 0, p._walker)
	a.seen = 1.0
	a.paint = PortPaint.of_moves(a.moves)
	found = [solid.call()]
	p.busts.leave_of(1012, 5)
	for i in 3:
		p.busts.step(null, p._walker, Vector3.ZERO, Vector3.ONE)
	found.append(solid.call())
	tell("made while the camera lets him fade: it keeps that until it goes itself", found, [[1.0, 0.4], [1.0, 1.0]])
	p.busts.away()
	p._leave(p.ones[1012])
	p.ones.erase(1012)


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## One command with its words.
func _c(op: int, bits: int, a: Array) -> Array:
	return [GO | op | a.size() << 8 | bits << 16] + a


## A script out of commands. once: may it run only once (0 = as often as one likes, 3 = once for each person).
func _file(all: Array, once := 0) -> Array:
	var out := [0, once << 1, 0]
	for c: Array in all:
		out += c
	return out


## A new fight is described: how the last one went is forgotten, except while a fight is on, when its order is locked (Cmd16_FightSetup).
func _ordered() -> void:
	var stage := Stage.new()
	var days := stage.days
	days.people = stage
	days.state = PortState.new()
	var words := PackedInt64Array([0, 0, 0, 1, 0])
	var out := []
	for on in [0, 1]:
		days.last_fight = PortFightEnd.WON
		days.state.flags[PortState.FIGHT_ON] = on
		days.describe(words, PortScripts.Run.new())
		out.append(days.last_fight)
	tell("the result of the last fight after a new order, and after one while a fight is on", out, [0, PortFightEnd.WON])
	stage.free()


## Two people open the same door, one after the other: each waits for his own script (Cmd04_Start).
func _waits() -> void:
	var stage := Stage.new()
	stage.show_figures = false
	var s := PortScripts.new()
	s.stage = stage
	s.state = PortState.new()
	stage.scripts = s
	var sleeps := _c(3, 0, [1, 0x41200000])              # 10 rounds of time
	sleeps[0] &= ~GO
	stage.files = {[3, 5]: _file([sleeps, _c(0, 0, [])]), [4, 6]: _file([_c(4, 3 | 0x80, [5]), [0x0f], _c(0, 0, [])]),
		[3, 7]: _file([sleeps, _c(0, 0, [])], 3), [4, 8]: _file([_c(4, 3 | 0x80, [7]), [0x0f], _c(0, 0, [])])}
	var a := s.start(4, 6, 20)
	s.step()
	for i in 5:
		s.step()
	var b := s.start(4, 6, 21)
	s.step()
	var ends := [0, 0]
	for i in 60:
		s.step()
		for k in 2:
			if ends[k] == 0 and [a, b][k].pc == 0:
				ends[k] = i + 1
	tell("the first goes on before the second", ends[0] > 0 and ends[0] < ends[1], true)
	s.runs.clear()
	s.start(3, 7, 22)
	var c := s.start(4, 8, 22)
	s.step()
	tell("who asks for one that runs already and may not twice does not wait", c.waits.size(), 0)
	stage.free()


## A message of a scene's own text goes with the script that ordered it, whichever way that ends; one of another script stays (Cmd00_End).
func _scene_ends(data: String) -> void:
	var stage := Stage.new()
	stage.show_figures = false
	var s := PortScripts.new()
	s.stage = stage
	s.state = PortState.new()
	stage.scripts = s
	stage.busts = PortBusts.open(data, null)
	stage.add_child(stage.busts)
	var page := [[0], [{who = 0, text = "Well.", wait = -1, key = true}]]
	for n in [3, 4, 5, 6]:
		stage._of_scene[str(n)] = {text = {"0": page}}
	var says := _c(0x89, 0, [0])
	says[0] &= ~GO                                       # the turn ends here, the end comes in the next
	stage.files = {[1, 3]: _file([says, _c(0, 0, [])]), [1, 4]: _file([says, _c(5, 0, [0, 0])]), [1, 5]: _file([says, _c(1, 1, [6])]),
		[1, 6]: _file([_c(3, 0, [1, 0x42c80000]), [0x0f]]), [4, 7]: _file([_c(0, 0, [])])}
	for x: Array in [[3, "command 00"], [4, "command 05"], [5, "command 01"]]:
		s.runs.clear()
		s.start(1, x[0], 0)
		s.step()
		var up := stage.message.up
		s.start(4, 7, 20)                                # another one that ends meanwhile
		s.run(s.runs[-1])
		var still := stage.message.up
		s.step()
		tell("a scene's message by %s: up, up after the end of another script, up after its own" % x[1], [up, still, stage.message.up], [true, true, false])
	s.runs.clear()
	var r := s.start(1, 3, 0)
	s.step()
	s.stop(r)
	tell("and when the script is stopped from outside", stage.message.up, false)
	stage.files[[1, 3]] = _file([_c(0x89, 1 | 4, [30, 0]), _c(0, 0, [])])      # names 30, but is the script of 20
	s.runs.clear()
	s.start(1, 3, 20)
	s.step()
	tell("speaker 0 of a line is whose script it is, not the one named with it", stage.message._speakers, [20])
	stage.free()


## The list of who is on stage, and value 41 (hexadecimal) of somebody (Cmd39_ActorGroup, SceneCast_Apply, ActorValue_NotListed).
func _listed() -> void:
	var stage := Stage.new()
	stage.show_figures = false
	stage.scripts.state = PortState.new()
	var r := PortScripts.open([0, 0, 0], 1, 0, 20)
	var seen := func() -> Array: return [20, 21].map(func(n: int) -> Array: return [stage.on_stage(n), stage.value(n, 0x41)])
	tell("no list: seen, value 41", seen.call(), [[true, 0], [true, 0]])
	stage.command(0x39, 1, PackedInt64Array([20]), r)
	tell("one is on it", seen.call(), [[true, 0], [false, 1]])
	stage.command(0x39, 0, PackedInt64Array(), r)
	tell("nobody named: nothing changes", seen.call(), [[true, 0], [false, 1]])
	stage.command(0x39, 0x81, PackedInt64Array([20]), r)
	tell("the last is taken off: all are seen", seen.call(), [[true, 0], [true, 0]])
	stage.free()


## A head follows: a goal that moves holds it still; up and side have a glide each (Head_Update).
func _heads() -> void:
	var f := PortFace.new()
	var none: Array[int] = []
	f._neck = none
	f._of = {up = -1.0, down = 1.0, side = 1.0}
	for i in 5:
		f.turn(Vector2(0, 0.1 * (i + 1)), true)
		f.bend(null, Vector3.ZERO, 0)
	tell("a goal that moves on in every round does not turn the head", snappedf(f.y, 0.001), 0.0)
	for i in 7:
		f.bend(null, Vector3.ZERO, 0)
	tell("then it turns by a fifteenth a round", snappedf(f.y, 0.001), snappedf(0.5 * 7 / 15, 0.001))
	f.turn(Vector2(0.3, 0.5), true)
	f.bend(null, Vector3.ZERO, 0)
	tell("a new goal downwards does not stop the way sideways", [snappedf(f.x, 0.001), snappedf(f.y, 0.001)], [0.0, snappedf(0.5 * 8 / 15, 0.001)])
	for i in 30:
		f.bend(null, Vector3.ZERO, 0)
	tell("both stop a fifteenth short", [snappedf(f.x, 0.001), snappedf(f.y, 0.001)], [0.28, snappedf(0.5 * 14 / 15, 0.001)])


## The ball in which walls vanish tips over with the camera (Follow_WorkOut).
func _walls() -> void:
	var w := PortWalls.new()
	w._place = Vector3(0, -50, 0)
	tell("level: 50 above the camera", w.ball(Vector3(0, -100, 0), Vector3(0, -100, 500)).snappedf(0.1), Vector3(0, -150, 0))
	tell("looking down by 45 degrees: ahead of it as well", w.ball(Vector3.ZERO, Vector3(0, 100, 100)).snappedf(0.1), Vector3(0, -35.4, 35.4))


func _sound_parts(p: PortPeople) -> void:
	var r := PortScripts.Run.new()
	r.who = 1
	r.part = "MissingNodeForTest"
	var before := p.sound
	p.sound = PortSound.new()
	p.sound._noises = {"sets": {}, "noises": {}}
	p.sound.noting = true
	var first := p.sound.notes.size()
	for kind in [0, 29]:
		p._noise(0x44, PackedInt64Array([kind << 16, 99999, 64]), r)
	tell("missing inherited actor part suppresses noise and speech", p.sound.notes.size() - first, 0)
	p._noise(0x40, PackedInt64Array([0, 99999, 64]), r)
	tell("root sound ignores the inherited part", p.sound.notes.size() - first, 1)
	p.sound.free()
	p.sound = before


## With the people of the game: who is out of the picture, the mark behind the clock, places in the bag, the menu in the air.
func _people(data: String) -> void:
	PortField.silent = true
	var f := PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.set_process(false)
	f.state = PortState.new()
	f.state.clock = 12 * PortState.HOUR
	f.start(data, Mods.new("", true), "1f", 1)
	f.hand = Vector2.ZERO
	for i in 20:
		f._physics_process(1 / 60.0)
	var p := f.people
	_sound_parts(p)
	var one: PortPeople.One = null
	for o: PortPeople.One in p.ones.values():
		if o.actor and o.actor.shown and o.actor.bumps and o.id != 1 and not one:
			one = o
	if one:
		var lists := func() -> bool: return p._others(1).any(func(o: Array) -> bool: return o[0] == one.id)
		var from: Vector3 = p.sight.view[0]
		p.sight.view[1] = Vector3(one.actor.at.x, -one.actor.at.y + 80, -one.actor.at.z) * 0.01
		p._away(one.id, one.actor, p.bodies.treading(one.id))
		var seen: bool = lists.call()
		p.sight.view[1] = from * 2 - p.sight.view[1]
		p._away(one.id, one.actor, p.bodies.treading(one.id))
		tell("in the picture he is in the way, behind the camera he is not", [seen, lists.call()], [true, false])
	else:
		tell("somebody to try it with", false, true)
	f.enter("1f8", 1)
	for i in 20:
		f._physics_process(1 / 60.0)
	_days(p)
	_made(f)
	_brought(f)
	_dyed(f)
	_pictured(f)
	_sized(f)
	f.enter("1f", 1)
	for i in 80:
		f._physics_process(1 / 60.0)
	var late: PortPeople.One = p.ones[20]
	late.lag = 1
	p._next_part(late)
	tell("a new part of the day takes back the mark that he is late", late.lag, 0)
	var asks := PortScripts.open([0, 0, 3], 1, 0, 1)
	late.weight = 1
	p.command(0xc0, 1, PackedInt64Array([20 | 1 << 16, 5 << 16]), asks)
	tell("a plan for a copy is one for the person: none, weight 5", [late.number, late.renewed], [0, true])
	p.led.clothes = 3
	p._bring(1 | 1 << 16, 255)
	tell("a double of Jack comes in the clothes he wears", p.ones[1 | 1 << 16].clothes, 3)
	f.state.things[1] = {}
	var cheap := 0
	for n in range(1, 400):                              # a thing of which many lie on one place, and one that takes a place each
		var t := PortBag.thing(data, n)
		if t and not PortBag.single(data, n) and not cheap:
			cheap = n
			f.state.things[1][n] = 5
		elif t and PortBag.single(data, n):
			f.state.things[1][n] = 3
			break
	tell("thing 0 counts places", p.days.count(1, 0), 4)
	var before := f.may_open_menu()
	f.jack.at.y -= 200
	f.jack.below = 200
	f.jack._jump()
	tell("the menu opens on the ground, not in the air", [before, f.jack.in_air(), f.may_open_menu()], [true, true, false])


## Plans taken away or followed after the clock was set: Person_SetPlan with 0, Cmd12_Clock, People_NewDay.
func _plans(data: String) -> void:
	PortField.silent = true
	var f := PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.set_process(false)
	f.state = PortState.new()
	f.state.clock = 12 * PortState.HOUR
	f.start(data, Mods.new("", true), "1f", 1)
	for i in 20:
		f._physics_process(1 / 60.0)
	var p := f.people
	var here: Array = p.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor and o.plan and not o.guest)
	tell("somebody with a plan to try it with", here.size() > 0, true)
	var one: PortPeople.One = here[0]
	var was := one.actor
	one.number = 0
	one.weight = 0
	one.renewed = true
	f._physics_process(1 / 60.0)
	var at := one.actor.at if one.actor else Vector3.INF
	for i in 30:
		f._physics_process(1 / 60.0)
	tell("without a plan he stays and stands still, and no script of his runs", [one.actor == was, one.plan == null, one.actor != null and one.actor.at.is_equal_approx(at), p.scripts.running(-1, -1, one.id) == null], [true, true, true, true])
	var event: PortPeople.One = p.ones[PortDays.EVENT]
	var of_event := func() -> Array: return p.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.pc and r.who == PortDays.EVENT)
	var sleeps := _c(3, 0, [1, 0x461c4000])              # 10,000 rounds of time
	sleeps[0] &= ~GO
	p.scripts.runs.append(PortScripts.open(_file([sleeps, _c(0, 0, [])]), 2, 1, PortDays.EVENT))
	var before: Array = of_event.call()
	f.state.clock -= PortState.HOUR
	p.follow_clock(true)
	f.state.clock += PortState.HOUR
	p.follow_clock(false)
	tell("the script of the story director goes on when the clock is set, and none begins beside it", [before.size() > 0, of_event.call() == before], [true, true])
	f.state.clock = 12 * PortState.HOUR
	for other: PortPeople.One in p.ones.values().filter(func(o: PortPeople.One) -> bool: return o.plan and o.piece and o.ends > 13 * PortState.HOUR and not o.actor and o.id != PortDays.EVENT).slice(0, 5):
		f.state.clock = 12 * PortState.HOUR
		other.room = p.room
		p._come(other)
		was = other.actor
		f.state.clock = other.ends + 60
		p.follow_clock(false)
		tell("the clock set beyond the end of his part: made anew, or gone to where the next part has him", [other.actor != was, (other.actor != null) == (other.room == p.room)], [true, true])
	var c1 := func(to: int, by: PortScripts.Run) -> void: p.command(0xc1, 3, PackedInt64Array([one.id, to]), by)
	p.give_plan(one, 1, 9)
	p._catch_up(one)
	one.room = p.room
	one.piece = maxi(one.piece, 1)
	p._come(one)
	var by := PortScripts.open(_file([_c(0, 0, [])]), 1, 1, 1)
	tell("he has a plan and stands here", [one.plan != null, one.actor != null], [true, true])
	c1.call(0x3f, by)
	tell("told to be in another room he is gone at once", [one.room, one.actor == null], [0x3f, true])
	var three := []                                      # Gob, Aesop and Monki behind their meeting: command c1 for each, and what cleans up behind the end gives them their next plan
	for who: int in [202, 210, 211]:
		var o: PortPeople.One = p.ones[who]
		p.give_plan(o, 2, 9)
		o.weight = 0
		o.room = p.room
		o.piece = 100
		p._make(o)
		three.append(o)
	var gob := p.scripts.start(2, 100, 202)
	var first := range(gob.words.size()).filter(func(k: int) -> bool: return int(gob.words[k]) & 255 == 0xc1 and int(gob.words[k]) >> 8 & 255 == 2)
	gob.waits.clear()
	gob.pc = first[0]
	p.scripts.run(gob)
	tell("Gob's script ends with his figure, and nobody of the three stands there", [gob.pc, three.map(func(o: PortPeople.One) -> bool: return o.actor != null)], [0, [false, false, false]])
	f._physics_process(1 / 60.0)
	tell("and none keeps the plan of the meeting", three.map(func(o: PortPeople.One) -> bool: return o.number != 2), [true, true, true])
	one.piece = maxi(one.piece, 1)
	c1.call(p.room, by)
	tell("told to be in this room he is there at once", [one.room == p.room, one.actor != null], [true, true])
	was = one.actor
	one.clothes = 2
	one.plan.pc = 0                                      # nothing behind this part, so he stays in this room
	one.ends = 1
	one.noted = f.state.second()
	p.scripts.stop_all_of(one.id)
	p._keep_time(one)
	tell("clothes noted for the next part do not make him anew in the room", [was != null, one.actor == was], [true, true])
	p.led.clothes = 5
	one.clothes = 3
	tell("a copy wears what the person wears", [p._bring(1 | 1 << 16, 255).clothes, p._bring(one.id | 1 << 16, 255).clothes], [5, 3])
	f.state.set_flag(0x305, 1, 1)
	event.number = 2
	event.weight = 5
	p.days.new_day()
	tell("the night gives the story director the plan of this side of the story", event.number, 3)
	f.free()


## What a movement turns him by itself is added to what he was ordered to turn, over the seam at half a turn as well; on a curve it is lost (Turner_Target).
func _turn_of_movement() -> void:
	var a := PortActor.new()
	a.moves = PortMoves.empty()
	a.takes_turn = true
	var told := []
	for x: Array in [[0.0, 0.5, 0.0], [3.1, 3.3, 0.0], [0.0, 0.5, 30.0]]:      # heading, wish, rounds of a curve
		a.heading = x[0]
		a._swing = [x[0], x[1], 0.0, x[2], false]
		a.moves.turned = 0.1
		a._take_turn()
		told.append([snappedf(a.heading, 0.001), snappedf(a._swing[1] - a.heading, 0.001)])
	tell("the turn of a movement: heading, and what is left of the ordered turn", told, [[0.1, 0.5], [snappedf(3.2 - TAU, 0.001), 0.2], [0.0, 0.5]])



## Parsec takes up 2 by 4 metres on his horse and as much as anybody on foot; a dragon is as wide as a man in the shape of one. Clothes that are not listed are as wide as the first.
func _bodies_by_clothes(data: String) -> void:
	var b := PortBodies.open(data)
	var told := []
	for x: Array in [[266, 1], [266, 3], [266, 1], [266 | 1 << 16, 3], [266, 9], [160, 1], [160, 3], [5, 1]]:
		b.dress(x[0], x[1])
		told.append(roundi(b.of(x[0])["radius"]))
	tell("how wide a body is goes by the clothes", told, [228, 31, 228, 31, 228, 281, 35, 25])
	b.dress(266, 3)
	b.dress(266 | 1 << 16, 1)
	tell("a copy in the shape of a dragon leaves the man his own", [266, 266 | 1 << 16].map(func(n: int) -> int: return roundi(b.of(n)["radius"])), [31, 228])
	b.size_of(266, 50, 50, 50)
	b.dress(266, 3)
	tell("the size a script gave him is over when he comes anew", roundi(b.shapes[266]["radius"]), 31)


## Floor_Move and Floor_Height distinguish missing plans, holes and overlapping zones.
func _zones() -> void:
	var src := Vector3(0, 100, 0)
	var dst := Vector3(10, 120, 0)
	var bare := PortGround.new()
	tell("no floor plan", [bare.move(src, dst, -1), bare.slope(), bare.word], [[dst, true], Vector3.DOWN, 0])
	var empty := PortGround.open({"spots": {}, "floor": []})
	tell("hole in a loaded plan", empty.move(src, dst, -1), [src, false])
	var floor_parts := []
	for x: Array in [[1, 1], [3, 0x81000002], [1, 4]]:
		floor_parts.append({"layer": x[0], "number": 1, "off": 0, "bytes": 7, "box": [0, 0, 0, 10, 0, 10], "tri": [[0,0,0, 10,0,0, 0,0,10]], "no": [x[1]], "walls": []})
	var g := PortGround.open({"spots": {}, "floor": floor_parts})
	for y: int in [-51, -50, 50, 51]:
		var pos := Vector3(1, y, 1)
		g.under(pos)
		var expected := 6 if absi(y) <= 50 else 0
		tell("zone overwrites earlier events at height %d" % y, [g.event & 0xffffff, g.areas(pos) & 0xffffff], [expected, expected])
	g.pieces[1].off = 1
	tell("hidden zone leaves both events", g.areas(Vector3.ONE), 5)


func _field_flags(data: String) -> void:
	var f := _field(data, "115", 1)
	f.hand = Vector2.UP
	f.jack.middle_only = true
	f.state.flags[0x14e] = 1
	f.state.flags[0x1fb] = 1
	f.state.flags[0x37c] = 1
	f._kick = true
	f._physics_process(1 / 60.0)
	tell("walk overrides equipment and kick is blocked", [f.jack._mode, f.jack._group, f.jack._pace], [PortJack.WALK, 0, 2.0])
	f.state.flags[0x37a] = 1
	f._physics_process(1 / 60.0)
	tell("block slow walking", f.jack._mode, PortJack.STAND)
	f.state.flags[0x14e] = 0
	f.state.flags[0x1fb] = 0
	f._physics_process(1 / 60.0)
	tell("middle pace is still allowed", [f.jack._mode, f.jack._group, f.jack._pace], [PortJack.WALK, 2, f.jack.own_pace])
	f.free()


## What a kick throws up from the ground, and the smoke behind who runs faster than usual (Steps_Update, Jack_CountRun).
func _feet(data: String) -> void:
	for x: Array in [["115", 1, "P_leaf01", 9], ["123", 1, "P_spore01", 12], ["186", 1, "P_sand01", 12], ["f0", 1, "P_splash01", 12], ["3a", 1, "", 0]]:
		var f := _field(data, x[0], x[1])
		var made: Dictionary = f.people.steps.tread.made
		f._kick = true
		var most := 0
		var of := ""
		var alive := 0
		for i in 25:                                     # 6 rounds until the kick begins for good, 15 for itself
			made.clear()
			f._physics_process(1 / 60.0)
			for what: String in made:                    # in one round, for the foot raises a few when it comes down again
				if what.begins_with("P_") and made[what] > most:
					most = made[what]
					of = what
			for s: PortParticles.Source in f.people.steps.tread._dust.sources.values() if f.people.steps.tread._dust else []:
				if s.row["name"] == x[2]:
					alive = maxi(alive, Array(s.store.ends).filter(func(end: float) -> bool: return end >= s.store.now).size())
		tell("a kick in room %s throws up" % x[0], [most, of], [x[3], x[2]])
		if x[2] and DisplayServer.get_name() != "headless":     # they are really in the air, also where nothing was thrown before; without a screen there are none
			tell("  most of them at once in the air", alive >= x[3], true)
		f.free()
	var f := _field(data, "f0", 1)
	var tread := f.people.steps.tread
	for x: Array in [[120, 8.0, 0], [121, 8.0, 5], [150, 12.0, 7], [150, 0.0, 0]]:      # one puff in 24 less the way, and one round more
		tread._of(f.jack).hurried = 0
		tread.made.clear()
		for i in 91:
			tread.hurry(f.jack, x[0], x[1])
			tread.body(f.jack, f.ground, {}, true)
		tell("puffs in 91 rounds at %d percent and %d a round" % [x[0], x[1]], tread.made.get("P_smoke01", 0), x[2])
	f.free()
	var smoke: Array[bool] = []
	for quick: float in [1.2, 1.5]:                      # as usual, and with things worn
		f = _field(data, "115", 1)
		f.jack.own_pace = quick
		for i in 60:
			f.hand = Vector2.from_angle(PI + int(i / 25.0) * PI / 2)      # away from the door
			f._physics_process(1 / 60.0)
		smoke.append(f.people.steps.tread.made.get("P_smoke01", 0) > 0)
		f.free()
	tell("smoke behind him as usual and at 150 percent", smoke, [false, true])


## Steps by the seen ground (Room_SurfaceHeight): none where its grid is far off the floor, as usual elsewhere.
func _seen(data: String) -> void:
	for x: Array in [["2b4", false], ["115", true]]:
		var f := _field(data, x[0], 1)
		var before := f.people.steps.made
		var from := f.jack.at
		var way := 0.0
		for i in 60:
			f.hand = Vector2.from_angle(PI + int(i / 25.0) * PI / 2)
			f._physics_process(1 / 60.0)
			way += f.jack.at.distance_to(from)
			from = f.jack.at
		tell("room %s: he walks, and is heard" % x[0], [way > 100, f.people.steps.made > before], [true, x[1]])
		f.free()


## Room 123: one of two creatures 1163 goes out of the picture and is seen again. Then it walks at Jack: no nearer than both radii, and the touch begins the fight.
func _near(data: String) -> void:
	var f := _field(data, "123", 1)
	var p := f.people
	f.fights = true
	var a: PortActor = null
	var its := 0
	for o: PortPeople.One in p.ones.values():
		if o.id & 0xffff == 1163 and o.actor and o.actor.shown and not a:
			a = o.actor
			its = o.id
	if not a:
		tell("creature 1163 is in room 123", false, true)
		f.free()
		return
	var both: float = p.bodies.shapes[1]["radius"] + p.bodies.shapes[1163]["radius"]
	var least := INF
	var listed := []
	for i in 600:
		if i % 50 == 4:                                   # before it, just out of its reach; it wanders, so again and again
			f.jack.enter(f.ground, a.at + Vector3(sin(a.heading), 0, cos(a.heading)) * (both + 6), a.heading + PI)
		var on := Vector3(f.jack.at.x, -f.jack.at.y + 80, -f.jack.at.z) * 0.01
		var eye := on + Vector3(0, 3, 6)
		p.wild.calm = 0 if i > 6 else 60                   # no fight before both have been asked
		p.sight.view = [eye, on if i > 3 else eye * 2 - on, 0.6, 0.0]    # first the camera looks the other way
		f._physics_process(1 / 60.0)
		if f.fight:
			break
		if i == 3 or i == 6:
			listed.append(p._others(1).any(func(o: Array) -> bool: return o[0] == its))
		if i > 4:
			least = minf(least, Vector2(f.jack.at.x - a.at.x, f.jack.at.z - a.at.z).length())
	print("  creature 1163 came as near as %.1f cm, both radii %.1f" % [least, both])
	tell("a creature that was out of the picture is in the way again when it is seen", listed, [false, true])
	tell("it comes no nearer than both radii, and the touch begins the fight", [least >= both - 0.1, f.fight != null], [true, true])
	f.free()


## Whom a kick hits: a person marked for no talk is hit and does not answer, a creature with that mark answers, thing 2126 is passed over and is in nobody's way.
func _kicked(data: String) -> void:
	for x: Array in [["1f", 0, true, false], ["123", 1000, true, true], ["105", 2126, false, false]]:
		var f := _field(data, x[0], 1)
		var p := f.people
		var one: PortPeople.One = null
		if x[1] == 2126:                                     # it comes only in some hours of the story: put there by hand
			one = p._bring(2126, 0)
			one.actor.enter(f.ground, f.jack.at, 0)
			one.actor.shown = true
		for o: PortPeople.One in p.ones.values():
			var n := o.id & 0xffff
			if o.actor and o.actor.shown and not one and (n == x[1] or x[1] == 1000 and n > 1000 and n < 2000 and int(p.bodies.shapes.get(n, {}).get("kind", 0)) == 1 and p.words_of(12, 0, o.id) and o.actor.on_ground and PortWild._may_be_kicked(o.actor) or not x[1] and o.id != 1 and o.id <= PortPeople.PEOPLE and o.actor.bumps):
				one = o
		if not one:
			tell("somebody to kick in room " + str(x[0]), false, true)
			f.free()
			continue
		var a := one.actor
		if x[1] == 2126:
			tell("2126 is in nobody's way", p._others(1).any(func(o: Array) -> bool: return o[0] == one.id), false)
		else:
			a.marks = 8
		f.jack.at = a.at - Vector3(0, 0, float(p.bodies.of(one.id)["radius"]) + 40)
		f.jack.heading = 0
		for o: PortPeople.One in p.ones.values():             # nobody else is in reach
			if o != one and o.actor and o.id != 1:
				o.actor.can_be_kicked = false
		p.struck = 0
		p.flash = 0
		var answers := p.wild.kick()
		tell("room %s, a kick at %d: hits, is answered" % [x[0], one.id & 0xffff], [p.struck > 0, answers], [x[2], x[3]])
		f.free()


## A door in rounds: how long it gets dark and stays so, when he can walk again, and when a press counts again (Room_SwitchUpdate, Jack_Update).
func _door(data: String) -> void:
	var f := _field(data, "1f", 1)
	f._through("1f", 1)
	var dark := 0
	while f._goes_in and dark < 200:
		f._physics_process(1 / 60.0)
		dark += 1
	var black := 0
	while f._busy and black < 200:
		f._kick = true                                   # pressed in the dark
		f._physics_process(1 / 60.0)
		black += 1
	var walks := -1
	var kicks := -1
	var spot := f.jack.at
	for i in 60:
		f.hand = Vector2(0, -1)
		f._kick = f._kick or i > 0
		f._physics_process(1 / 60.0)
		if walks < 0 and f.jack.moves.now % 30 in [3, 4]:
			walks = i
		if f.jack.moves.now == PortJack.KICK:
			kicks = i
			break
	tell("a door: rounds until it is dark, and in the dark: 5 of the change, 26 of the scripts 0 and 99 of room 1f (2 pauses, 3 for script 99, loading twice, times of 6 and 9)", [dark, black], [61, 31])
	tell("  bright again: the round in which he can walk, and that in which a kick is done", [walks, kicks], [3, 10])
	f.free()


## A creature that waits for the end of its way with "actor_bits & 64" flies it to the end: bat 1019 in room 13a never jumps back in the middle of it. The bits of who drops,
## and the turn a question leaves behind for place 1011, for a creature as well.
func _flies(data: String) -> void:
	var f := _field(data, "13a", 1)
	var p := f.people
	f.state.flags[0x1561] = 1                            # it is one of those drawn for the day, and flies by night
	f.state.clock = 22 * 216000
	f.enter("13a", 1)
	var was := {}
	var jumps := 0
	var ends := 0
	var way := {}
	var most := 0
	var lasts := 0
	for i in 3000:
		f._physics_process(1 / 60.0)
		for o: PortPeople.One in p.ones.values():
			if o.id & 0xffff != 1019 or not o.actor:
				continue
			var a := o.actor
			var on := p.value(o.id, 0x18) & 0x40 != 0
			if a.shown and was.has(o.id):
				var far: float = a.at.distance_to(was[o.id])
				jumps += int(far > 100 and way.get(o.id, false))
				ends += int(way.get(o.id, false) and not on)
			lasts = lasts + 1 if on else 0
			most = maxi(most, lasts)
			way[o.id] = on
			was[o.id] = a.at
	print("  1019 in 13a: %d ways ended, %d jumps in the middle of one, %d there; the longest %d rounds" % [ends, jumps, was.size(), most])
	tell("birds fly their way to its end", [ends > 0, jumps], [true, 0])
	f.jack.fall = PortThrow.new()
	f.jack.fall.state = PortThrow.FALLS
	tell("who drops is in the air", p.value(1, 0x18) & 1, 1)
	f.jack.fall = null
	tell("who stands is not", p.value(1, 0x18) & 1, 0)
	f.free()


## A bird that takes fright climbs, 30 degrees up, and turns towards +z of the room: sparrow 1036 in room 13a.
func _fright(data: String) -> void:
	var f := _field(data, "13a", 1)
	for n in range(0x1533, 0x1537):
		f.state.flags[n] = 1
	f.enter("13a", 1)
	for i in 60:
		f._physics_process(1 / 60.0)
	var b: PortBeast = null
	for o: PortPeople.One in f.people.ones.values():
		if o.id & 0xffff == 1036 and o.actor:
			print("  sparrow %d at %s, seen %s, on the ground %s, free %s" % [o.id >> 16, o.actor.at, o.actor.shown, o.actor.on_ground, (o.actor as PortBeast).free])
			if o.actor.shown and not o.actor.on_ground and not b:
				b = o.actor as PortBeast
	if not b:
		tell("a sparrow in room 13a", false, true)
		f.free()
		return
	var from := b.at
	b.heading = 2.0
	b.wish = 2.0
	for i in 240:
		if b.at == from:
			f.jack.at = from + Vector3(sin(b.heading), 0, cos(b.heading)) * 200
		f._physics_process(1 / 60.0)
		if b.at.distance_to(from) > 1500:
			break
	var gone := b.at - from
	print("  the sparrow went %s, nose %.1f, heading %.1f degrees" % [gone, rad_to_deg(b.lean.x), rad_to_deg(b.heading)])
	tell("a frightened bird climbs at 30 degrees, towards +z", [absf(rad_to_deg(atan2(-gone.y, Vector2(gone.x, gone.z).length())) - 30) < 4, absf(b.lean.x - PI / 6) < 0.02, absf(b.heading) < 0.02], [true, true, true])
	b.level()
	tell("level again when it is placed anew", b.lean, Vector3.ZERO)
	f.free()


## Whom a script has hidden stays where he vanished: a creature that wanders, and somebody on a way.
func _hidden(data: String) -> void:
	var f := _field(data, "123", 1)
	var far := []
	for seen: bool in [true, false]:
		var way := 0.0
		for o: PortPeople.One in f.people.ones.values():
			if o.id & 0xffff > 1000 and o.id & 0xffff < 2000 and o.actor and o.actor.shown:
				o.actor.set_meta("mine", true)
		for i in 400:
			var was := {}
			for o: PortPeople.One in f.people.ones.values():
				if o.actor and o.actor.has_meta("mine"):
					o.actor.shown = seen
					was[o.id] = o.actor.at
			f.people.wild.calm = 60
			f.people.step()
			for n: int in was:
				if f.people.ones.has(n) and f.people.ones[n].actor:
					way += f.people.ones[n].actor.at.distance_to(was[n])
		far.append(way)
	print("  creatures of room 123 went %.0f cm while seen, %.0f while hidden" % far)
	tell("who is hidden does not walk", [far[0] > 100, far[1]], [true, 0.0])
	f.free()


## Darksoul 1135 hovers, but walls hold it: pushed 1000 cm in 16 directions it always ends on open ground, at its height.
func _drifts(data: String) -> void:
	var f: PortField = null
	var b: PortBeast = null
	for again in 20:                                     # whether one is there is by chance, as in the original
		f = _field(data, "62", 1)
		for o: PortPeople.One in f.people.ones.values():
			if o.id & 0xffff == 1135 and o.actor and not b:
				b = o.actor as PortBeast
		if b:
			break
		f.free()
	if not b:
		tell("Darksoul in room 62", false, true)
		return
	var home := b.at
	var open := 0
	var held := 0
	for d in 16:
		b.at = home
		for i in 125:
			var from := b.at
			b.at += Vector3(sin(d * PI / 8), 0, cos(d * PI / 8)) * 8
			b.settle(from, false, func(_at: Vector3) -> bool: return true)
		b.ground.under(b.at)
		open += int(b.ground._open() and is_equal_approx(b.at.y, home.y))
		held += int(b.at.distance_to(home) < 990)
	print("  Darksoul: on the ground %s, %d of 16 ways end at a wall" % [b.on_ground, held])
	tell("walls hold who hovers", [open, held > 0], [16, true])
	f.free()


## Command 29 (Mover_Hold): 1 holds also a push and a way to a place, 2 ends every kind of way, and who has none under way is not held at all.
func _ended(data: String) -> void:
	var f: PortField = null
	var a: PortActor = null
	for again in 20:                                     # who is there is partly chance
		f = _field(data, "f0", 1)
		for o: PortPeople.One in f.people.ones.values():
			if o.actor and o.actor is not PortBeast and not a:
				a = o.actor
		if a:
			break
		f.free()
	if not a:
		tell("somebody in room f0", false, true)
		return
	a.let_go()
	a.on_ground = false
	a.hold(1)
	tell("who has no way is not held", a.held, false)
	for what: String in ["push", "arc", "drift"]:
		a.let_go()
		a.on_ground = false
		a.pull = PortPull.new()
		var home := Vector3(0, -5000, 0)
		a.at = home
		match what:
			"push": a.pull.push(PackedInt64Array([0, 0, 0x40a00000, 0]))      # 5 cm a round upwards or downwards, without end
			"arc": a.arc = PortArc.to_place(Vector3(300, 0, 0), true, 2.0, 0.5)
			"drift": a.drift_to(home + Vector3(300, 0, 0), 60)
		a.goes_by_motion = false
		a.fall = null                                       # else he drops as soon as nothing carries him
		a.live()
		a.live()
		var there := a.at
		var moved := there != home
		a.hold(1)
		a.live()
		var waits := a.at == there
		a.hold(0)
		a.live()
		var goes_on := a.at != there
		a.hold(2)
		there = a.at
		a.live()
		tell("%s: moves, waits, goes on, ends, free for the next" % what, [moved, waits, goes_on, a.at == there, not a.on_way()], [true, true, true, true, true])
	f.free()


## Command 2a with the camera: kind 8, towards it or away without leaving his place in the picture (Mover_StepDepth), and kind 4 with the camera as the one he goes with (Mover_FollowCamera).
func _from_camera(data: String) -> void:
	var f := _field(data, "a3", 1)
	var p := f.people
	var a: PortActor = f.jack
	var r := PortScripts.open([0, 0, 0], 1, 0, 1)
	var bits := func(x: float) -> int: return PackedFloat32Array([x]).to_byte_array().decode_u32(0)
	a.let_go()
	a.on_ground = false
	a.goes_by_motion = false
	a.fall = null
	a.pull = PortPull.new()
	p.sight.view = [Vector3(1, 2, 3), Vector3(1, 2, -7), 0.5, 0.0, 1.5]      # level, along -z: in the game's axes at (100, -200, -300), ahead is +z, right is +x
	var eye := Vector3(100, -200, -300)
	var home := eye + Vector3(100, 50, 1000)
	a.at = home
	var order := func(kind: int, words: Array) -> void: p.command(0x2a, kind << 4 | 1, PackedInt64Array([1] + words), r)
	order.call(8, [bits.call(4.0), bits.call(-200.0), bits.call(400.0), bits.call(5000.0)])
	var far := []
	var kept := true
	for i in 6:
		a.live()
		var from := a.at - eye
		far.append(roundi(from.z))
		kept = kept and absf(from.x / from.z - 0.1) < 0.001 and absf(from.y / from.z - 0.05) < 0.001
	tell("towards the camera, 200 cm a round for four rounds, no nearer than 400: how far off", far, [800, 600, 400, 400, 400, 400])
	tell("he stays where he is in the picture", kept, true)
	order.call(8, [bits.call(-1.0), bits.call(100.0), bits.call(0.0), bits.call(1000.0)])
	for i in 9:
		a.live()
	var out := roundi((a.at - eye).z)
	order.call(8, [0, 0, 0, 0])
	a.live()
	a.at = home
	a.live()
	tell("away without end, no farther than 1000; time 0 ends it", [out, a.at == home], [1000, true])
	order.call(4, [0x130001, 0, 0, bits.call(400.0)])
	a.live()
	var with := (a.at - eye).snappedf(1)
	p.sight.view = [Vector3(1, 2, 3), Vector3(11, 2, 3), 0.5, 0.0, 1.5]      # the camera turns to +x: the right is now -z of the game, down stays down
	order.call(4, [0x1300ff, bits.call(10.0), bits.call(20.0), bits.call(400.0)])
	a.live()
	tell("with the camera, 400 cm ahead of it; it turns: 10 to the right, 20 down", [with, (a.at - eye).snappedf(1)], [Vector3(0, 0, 400), Vector3(400, 20, -10)])
	order.call(4, [0])
	a.at = home
	a.live()
	tell("let go of by the camera", a.at, home)
	f.free()


## The note which flag stands for a creature goes with its figure.
func _notes(data: String) -> void:
	var f := _field(data, "123", 1)
	var who := 0
	var r := PortScripts.Run.new()
	r.vars.resize(10)
	for o: PortPeople.One in f.people.ones.values():
		if o.id & 0xffff == 1163 and o.actor:
			who = o.id
	r.who = who
	var a: PortActor = f.people.ones[who].actor
	a.heading = 1.25
	f.people.command(0x36, 0, PackedInt64Array([8 << 16 | 1000]), r)
	tell("a creature's turn stays beside its own place", snappedf(f.people._spot(1011, r)[1], 0.01), 1.25)
	f.people.days.mark(who, 5)
	f.people._leave(f.people.ones[who])
	tell("a note goes with the figure", f.people.days._marks.has(who), false)
	tell("notes are not saved", PortSave.take(f).days.contains("marks") if PortSave.take(f).days is String else str(PortSave.take(f).days).contains("marks"), false)
	f.free()


## Numbers no script of the disc uses: flags that are not there, and a clock past its end.
func _guards() -> void:
	var s := PortState.new()
	s.set_flag(8192 + 5, 0, 1)
	tell("a flag that is not there", [s.flag(5), s.flag(8192 + 5)], [0, 0])
	s.set_clock(61 | 61 << 6 | 61 << 12 | 25 << 18 | 366 << 23, false)
	tell("a clock past its end", s.clock, 1 + 60 * (1 + 60 * (1 + 60 * (1 + 24 * 1))))


## A room with Jack in it, some rounds after he came in; its rounds are made by hand.
func _field(data: String, id: String, way: int) -> PortField:
	PortField.silent = true
	var f := PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.set_process(false)
	f.state = PortState.new()
	f.state.clock = 12 * 216000
	f.start(data, Mods.new("", true), id, way)
	f.hand = Vector2.ZERO
	for i in 40:
		f._physics_process(1 / 60.0)
	return f


## What becomes of the part of his day somebody is in: when he is spoken to, when its script is over early, and when Jack leaves him at the end of his way.
func _days(p: PortPeople) -> void:
	var one: PortPeople.One = null
	for o: PortPeople.One in p.ones.values():
		if o.actor and o.plan and o.piece > 0 and o.ends > 0 and p.scripts.running(o.kind, o.piece, o.id):
			one = o
			break
	if not one:
		tell("somebody whose day runs", false, true)
		return
	var own := p.scripts.running(one.kind, one.piece, one.id)
	var other := PortScripts.open([0, 0, 0, 0x0f, 0x0f, 0x0f, 0x0f], 2, one.piece + 100, one.id)      # one more script of his that only waits
	p.scripts.runs.append(other)
	p._pause(one, true)
	tell("spoken to: the script of his day waits, another one of his goes on", [own.paused, other.paused], [true, false])
	p._pause(one, false)
	tell("afterwards it goes on", own.paused, false)
	p.scripts.runs.erase(other)
	var clock := one.clock
	var shares := []
	for part: float in [0.0, 0.25, 0.995, 1.0]:
		one.clock = one.begins + int(part * (one.ends - one.begins))
		shares.append(p.value(one.id, 0x21))
	tell("how much of this part is over is worked out anew at each question", shares, [0, 25, 99, 100])
	one.clock = clock
	var kept := [one.exact, one.ends, one.breaks]
	one.exact = true
	one.breaks = false
	one.talk = 0
	one.ends = p.state.second() + 3600                   # a minute of the game is left
	p.scripts.stop(own)
	one.noted = p.state.second()
	p._keep_time(one)
	tell("its script is over early: he waits for the hour, but this part is behind him", [one.clock == one.ends, p.scripts.running(one.kind, one.piece, one.id)], [true, null])
	one.clock = p.state.second()
	tell("elsewhere an exact part lasts until its hour", p._time_elsewhere(one, p.state.second(), 0), false)
	one.change = PortPeople.OUT
	tell("but not when Jack left him on the last piece of his way", p._time_elsewhere(one, p.state.second(), 0), true)
	one.change = 0
	one.exact = kept[0]
	one.ends = kept[1]
	one.breaks = kept[2]


## Jarvis (20) is made by the script of a corridor while his own day has him somewhere else, in a part that does not end on the dot.
func _made(f: PortField) -> void:
	var p := f.people
	f.enter("25c", 1)
	f.state.clock = f.state.clock / PortState.DAY * PortState.DAY + 9 * PortState.HOUR + PortState.HOUR / 2
	p.begin_day()
	p.step()
	var one: PortPeople.One = p.ones[20]
	var home := one.room
	var part := [one.kind, one.piece, one.ends]
	tell("half past nine: Jarvis is elsewhere, and that part does not end on the dot", [home != p.room, one.actor == null, one.exact], [true, true, false])
	var r := PortScripts.open([0, 0, 0, 0x0f], 3, 102, 1)
	p.command(0x20, 1, PackedInt64Array([20, 1, 65793]), r)
	for i in 5:
		p.step()
	tell("made by a script he stays, and his day goes on as it was", [one.actor != null, one.room == home, [one.kind, one.piece, one.ends] == part], [true, true, true])
	f.state.clock += maxi(one.ends - p.state.second(), 0) + 60
	one.clock = one.ends
	p.step()
	tell("the next part of his day begins when this one is over", [one.kind, one.piece, one.ends] != part, true)
	if one.actor:
		p.command(0x21, 1, PackedInt64Array([20, 1]), r)
	tell("then he is gone from here and not noted here", [one.actor == null, one.room != p.room], [true, true])


## The party in order of level (ResolvePerson), a fifth one at the board of friends (PartyList_Apply), and whose script a scene is (Field_AfterFight, Cmd04_Start).
func _party(data: String) -> void:
	PortField.silent = true
	var f := PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.start(data, Mods.new("", true), "1f", 1)
	var s := f.state
	s.party.assign([[1, false], [2, false], [20, false], [13, false]])
	for x: Array in [[1, 9], [2, 30], [20, 9], [13, 4]]:
		PortRecords.of(s, data, x[0])["level"] = x[1]
	var r := PortScripts.open([0, 0, 0], 3, 0, 1)
	tell("the party by level, the empty place first", range(0x26b3, 0x26b8).map(func(n: int) -> int: return f.people.scripts.actor(n, r)), [0, 13, 1, 20, 2])
	tell("and by place", range(0x26ad, 0x26b2).map(func(n: int) -> int: return f.people.scripts.actor(n, r)), [1, 2, 20, 13, 0])
	s.party.assign([[1, false], [2, false], [20, false], [13, false], [47, false]])
	var choice := PortPartyChoice.of(s, data)
	choice.replace(PortPartyChoice.NOBODY, 13)
	choice.apply(f.people.days)
	var places := func() -> Array: return range(0x26ad, 0x26b2).map(func(n: int) -> int: return f.people.scripts.actor(n, r))
	tell("at the board with five along: who stands fifth stays there, with an empty place in front", [places.call(), s.first_four().size()], [[1, 2, 20, 0, 47], 3])
	var kept := JSON.stringify(PortSave.take(f))
	tell("a saved game closes the gap when it is loaded", PortSave._values(JSON.parse_string(kept)).get("state", {}).get("party"), [[1, false], [2, false], [20, false], [47, false]])
	f.people.days.party(20, 0, false)
	tell("one leaves by a script: all move up by one", places.call(), [1, 2, 0, 47, 0])
	f.people.days.party(13, 1, false)
	tell("the next one takes the empty place", [places.call(), s.party], [[1, 2, 13, 47, 0], [[1, false], [2, false], [13, false], [47, false]]])
	f.people.play_scene(401, 1, false)
	tell("a scene the program begins is nobody's script", f.people.scripts.running(1, 1).who, 0)
	f.free()

## Saved body flags, figure values, and clocks changed by script commands.
func _script_values(data: String) -> void:
	var stage := Stage.new()
	var a := PortActor.new()
	stage.leader = a
	stage.bodies = PortBodies.new()
	stage.bodies.shapes[1] = {"radius": 2.0}
	var r := PortScripts.open([0, 0, 0], 3, 0, 1)
	a.moves = PortMoves.empty()
	for value: int in [0, 79]:
		a.embody(value ^ 79, true)
		a.starts_areas = not bool(value)
		a.hang(2, "hand")
		stage.command(0x2f, 0, PackedInt64Array([79, value]), r)
		stage.command(0x27, 192, PackedInt64Array(), r)
		tell("keep both ties", a.hung_on, 2)
		stage.command(0x27, 0, PackedInt64Array(), r)
		var flags := int(a.bumps) + 2 * int(a.on_ground) + 4 * int(a.walls) + 8 * int(a.starts_areas) + 64 * int(a.can_be_kicked)
		tell("body flags restored after a script change", flags, value)
	stage.command(0x31, 0, PackedInt64Array([0x1800, 0x640064, 300]), r)
	stage.command(0x31, 0, PackedInt64Array([0xc00]), r)
	tell("new radius and unchanged silence", [stage.bodies.of(1).radius, a.footsteps], [3.0, 2])
	a.moves = PortMoves.open(data, "1781")
	a.moves.own_laid.play(2)
	stage.command(0x24, 64, PackedInt64Array([1, 0x40000000]), r)
	a.moves.step()
	a.moves.step()
	tell("figure overlay at twice the pace", a.moves.own_laid.time(), 2.0)
	stage.free()
	var b := PortBeast.new()
	var goal := func() -> float: return 2.5
	b.face_to(goal, 1, 0xffff, 0.04, 0.0)
	b.face_to(goal, 1, 0xffff, 0.0, 60.0)
	var matched := true
	for i in 63:
		var old := b.heading
		b._aim()
		matched = matched and absf(b.heading - old - 0.04 * maxf(0, 1 - i / 60.0)) < 0.00001
	tell("turn pace sampled from tick zero through full stop", matched, true)
