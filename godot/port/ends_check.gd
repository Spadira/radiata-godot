extends SceneTree
## Fights with creatures, played to their end and back into the room: one for each of the 54 rooms where creatures are fought, with the kinds chosen so that most of all are met.
## fights_check.gd only begins them. Jack has two companions, begins links whenever he can, and is led by the computer in one fight and by an even beat of blows in the next.
## A fight counts as wrong, and the state of everybody is written out (freeze_check.gd), when nobody changes place, movement or HP for STILL rounds, nobody was hit for
## IDLE rounds, somebody is in the air for FLIGHT rounds or lies on the ground alive for LIES, there is a place that is no number, it takes longer than LONG rounds, or the room does not come back.
## long: nobody falls for HOLDS rounds, then only the foes do, so that it has to end; Jack runs to and fro at random (into walls and corners), strikes, guards.
## story: instead of these, fights in two rooms of the story, 11f and 2b9: against Cepheid, who comes up from below the field, and against creatures that walk and fly.
## Run: --headless --fixed-fps 60 -s port/ends_check.gd -- [FROM TO] | ROOM:WHO .. | story [say] [long]

const FIGHTS := "13a:1019 15c:1162 224:1165 27d:1170 76:1132 de:1005 222:1009 1f4:1042 72:1131 2f4:1160 1c6:1020 137:1019 199:1095 199:1022 56:1009 113:1023 11c:1145 71:1065 dc:1010 4d:1021 dd:1044 f9:1075 f8:1003 75:1132 127:1012 186:1166 31:1046 13b:1021 fa:1059 18a:1146 14b:1153 131:1153 2a7:1161 53:1014 2c2:1147 2d7:1146 2e:1136 2f3:1149 60:1004 78:1052 42:1017 22d:1169 123:1043 2a0:1027 ee:1047 54:1013 116:1076 1bf:1073 64:1135 2:1037 19f:1093 156:1084 1c1:1167 193:1041"
const STORY := "11f=159 2b9=159 11f=1012,1021 2b9=1053,1012 11f=1135,1135 2b9=1095,1021 11f=1022,1039 2b9=1135,1012"
const CEPHEID := {"11f": [0x100a1, 0x30000, 0x800011], "2b9": [0xa0, 0x30000, 0x8000011]}      # his words in the orders of the story: place, bits
const STILL := 1200                # rounds without any change, as in freeze_check.gd
const IDLE := 5400                 # rounds without a hit
const FLIGHT := 600                # rounds in the air
const LIES := 1800                 # rounds one who is alive lies on the ground; the others may go on fighting meanwhile
const LONG := 36000                # rounds of a fight: ten minutes
const HOLDS := 5400                # rounds in which nobody falls, with `long`
const BACK := 6000                 # rounds in which the result has to be read and the room be there again
const WITH := [1, 2, 47]           # Jack, whom the opening puts into the party, and two companions
const LINKS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]      # numbers of the links
const FreezeCheck := preload("res://port/freeze_check.gd")

var data := ""                     # folder of the exported data
var mods: Mods
var wrong := 0                     # faults
var rounds := 0                    # of all fights
var links := {}                    # number of a link -> how often it began
var ends := {}                     # how it ended -> how often
var longest := [0, 0, 0]           # rounds without a change, without a hit, in the air: the most of all fights
var flying := {}                   # creatures that flew
var says := false
var long := false                  # see above
var dice := RandomNumberGenerator.new()      # for Jack's stick


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Reads what is asked for (part of the list, "story", "long", "say", or single ROOM:FIGHTER), fights it all and adds up how the fights ended.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://ends_settings.json"
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	var args := Array(OS.get_cmdline_user_args())
	says = "say" in args
	args.erase("say")
	long = "long" in args
	args.erase("long")
	var all := Array(FIGHTS.split(" "))
	if "story" in args:
		all = Array(STORY.split(" "))
	elif args and ":" in args[0]:
		all = args
	elif args:
		all = all.slice(int(args[0]), int(args[1]))
	for i in all.size():
		var computer := all.size() == 1 or i % 2 == 0
		if "=" in all[i]:
			await _ordered(all[i].get_slice("=", 0), all[i].get_slice("=", 1).split(","), computer)
		else:
			await _one(all[i].get_slice(":", 0), int(all[i].get_slice(":", 1)), computer)
	print("%d fights, %.0f minutes of fighting; ends %s; links %s" % [all.size(), rounds / 3600.0, ends, links])
	print("the longest without a change %d rounds, without a hit %d, in the air %d; instructions of battle scripts that do nothing here: %s" % [longest[0], longest[1], longest[2], PortBrain.unknown])
	print("flying: %s" % [flying.keys()])
	print(preload("res://port/verdict.gd").line("ends_check", all.size(), wrong, "fights"))
	OS.kill(OS.get_process_id())


## A new game at noon, its opening cut off.
func _game(who: int) -> PortField:
	for c in root.get_children():
		if c is PortField or c is PortTitle:
			c.queue_free()
	await _wait(3)
	seed(who)
	dice.seed = who
	PortTitle.open(root, data, mods)._new_game()
	var f: PortField
	for c in root.get_children():
		if c is PortField and not c.is_queued_for_deletion():
			f = c
	f.people.show_figures = false
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.state.clock = 12 * PortState.HOUR
	return f


## A fight with these in that room, as an order of a script would have it.
func _ordered(in_room: String, who: PackedStringArray, computer: bool) -> void:
	var f := await _game(int(who[0]) + in_room.hex_to_int())
	f.enter("a3", 1)
	await _wait(30)
	for i in 1800:                                       # a scene at the door keeps everybody from a fight until it is over
		if not f.state.flags[0]:
			break
		if f.people.message.up and i % 6 == 0:
			f.press_talk()
		await physics_frame
	for one: int in WITH:
		f.people.days.party(one, 1, false)
	var days := f.people.days
	days.back = f.people.room
	days.fight = {room = in_room.hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = PortFightEnd.USUAL}
	for i in who.size():
		days.against(int(who[i]), i, PackedInt64Array(CEPHEID[in_room] if who[i] == "159" else [[180, 153][i], 0x70014 if who[i] == "1012" else 20, 0x8000001 if who[i] == "1012" else 1]))      # the bat needs its kind named
	days.fighting = true
	for i in 300:
		if f.fight:
			break
		await physics_frame
	if not f.fight:
		_wrong("no fight in %s" % in_room)
		return
	await _play(f, "a3", int(who[0]), computer)


## A new game, the creature's own script begins the fight, and it is played.
func _one(id: String, who: int, computer: bool) -> void:
	var f := await _game(who)
	var path := data.path_join("scripts/rooms/%s.json" % id)
	for words: Array in (JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary).values():
		for c: Array in PortFightsCheck.commands(words):
			if c[0] == PortFightsCheck.MARK and c[1]:
				f.state.flags[int(c[1][0]) & 0xffff] = 1
	f.enter(id, 1)
	await _wait(30)
	for one: int in WITH:
		f.people.days.party(one, 1, false)
	var whom: PortPeople.One
	for one: PortPeople.One in f.people.ones.values():
		if one.id & 0xffff == who and one.actor and PortFightsCheck.fights_in(f.people.wild._of(one.id)):      # another copy may only run about
			whom = one
			break
	if not whom:
		_wrong("room %s: %d is not there" % [id, who])
		return
	for i in 900:
		if f.fight:
			break
		if f.people.message.up and i % 6 == 0:           # somebody speaks at the door
			f.press_talk()
		if i == PortFightsCheck.ALONE:                   # neither has begun it by then
			for x: Array in PortFightsCheck.fights_in(f.people.wild._of(whom.id)):
				if not f.people.scripts.running(x[0], x[1], whom.id):
					f.people.scripts.start(x[0], x[1], whom.id)
		if i % 30 == 0 and is_instance_valid(whom.actor) and not f._busy:      # some only begin when he is near, or kicks them
			f.jack.enter(f.ground, whom.actor.at + Vector3(sin(whom.actor.heading), 0, cos(whom.actor.heading)) * 30, whom.actor.heading + PI)
		elif i % 30 == 2:
			f.people.wild.kick()
		await physics_frame
	if not f.fight:
		_wrong("room %s, %d: no fight (%s); room now %s, flag 0 is %d, his scripts %s, he is %s" % [id, who, f.note.left(60), f.room.id, f.state.flags[0],
				f.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.pc and r.who == whom.id).map(func(r: PortScripts.Run) -> String: return "%d:%d at %d waits %s" % [r.kind, r.number, r.pc, r.waits]),
				[whom.id & 0xffff, whom.id >> 16, whom.actor.at if whom.actor else Vector3.INF, whom.actor.shown if whom.actor else false]])
		return
	await _play(f, id, who, computer)


## The fight to its end, the result read, the room back.
func _play(f: PortField, id: String, who: int, computer: bool) -> void:
	var g := f.fight
	var name := "room %s, %d, in %s, led by %s" % [id, who, f.room.id, "the computer" if computer else "a beat"]
	var foes := g.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != 0)
	for o in g.fighters:                                 # as strong as the others: a blow of either side counts, and the fight lasts
		var a := o.actor as PortFighter
		if a.brain:
			a.brain.dice.seed = who * 1000 + o.id + o.copy
		if o.side == 0:
			var level := int((foes[0] as PortFight.Fighter).values.record["level"])
			while int(o.values.record["level"]) < level + 3 and PortRecords.give(f.state, data, o.id, 200):
				pass
			o.values.record["hp"] = o.values.most_hp()
			o.values.reckon()
		if a.flight:
			flying[o.values.record.get("name", o.id)] = true
	if computer and g.played:
		g.played.set_auto(true, true)
	var seen := {}
	var still := 0
	var idle := 0
	var air := {}
	var i := 0
	var fault := ""
	while is_instance_valid(f) and f.fight and not f.showing and not f._lost and not fault:
		i += 1
		if long:
			_hold(f, g, i, computer)
		if not computer and g.led and i % 12 == 0:
			g.strike = true                              # not press_talk(): in a fight that is the tests' way of winning at once
		if i % 240 == 0 and g.led:
			_link(g)
		var before := g.fighters.map(func(o: PortFight.Fighter) -> int: return int(o.values.record["hp"]))
		await physics_frame
		rounds += 1
		if not is_instance_valid(f) or not f.fight:
			break
		var changed := false
		var hit := false
		for k in g.fighters.size():
			var a := g.fighters[k].actor as PortFighter
			var now := [a.at, a.moves.now, a.hurt, a.shown]
			hit = hit or (k < before.size() and int(g.fighters[k].values.record["hp"]) != before[k]) or a.taken["time"] == PortFighter.clock
			changed = changed or hit or seen.get(k) != now
			seen[k] = now
			air[k] = air.get(k, 0) + 1 if a.push.flies() and a.shown else 0
			if not a.defeated and a.lies_since >= LIES:
				fault = "LIES"
			if not a.at.is_finite() or not is_finite(a.heading):
				fault = "NO NUMBER"
		still = 0 if changed else still + 1
		idle = 0 if hit else idle + 1
		longest = [maxi(longest[0], still), maxi(longest[1], idle), maxi(longest[2], air.values().max())]
		if still >= STILL:
			fault = "STANDS"
		elif idle >= IDLE:
			fault = "NO BLOW"
		elif air.values().max() >= FLIGHT:
			fault = "IN AIR"
		elif i >= LONG:
			fault = "NO END"
	if fault:
		_wrong("%s: %s in round %d" % [fault, name, i])
		print(FreezeCheck.state_of(f))
		ends[fault] = ends.get(fault, 0) + 1
		return
	if not is_instance_valid(f):
		_wrong("%s: the game went in round %d" % [name, i])
		return
	var lost := f._lost
	var how := "lost" if lost else "won" if f._result >> 8 & 0x7f == 1 else "%x" % f._result
	ends[how] = ends.get(how, 0) + 1
	var j := 0
	while not lost and j < BACK and is_instance_valid(f) and (f.fight or f.page or f.people.dark > 0 or f.room.id != id):
		if j % 6 == 0:
			f.press_talk()
		j += 1
		await physics_frame
	if says:
		print("%s: %s after %d rounds, back in %s after %d" % [name, how, i, "the title" if lost else f.room.id, j])
	if j >= BACK:
		_wrong("%s: the room does not come back (%s, page %s, dark %.2f)" % [name, f.room.id, f.page, f.people.dark])


## Refills whoever has little left, never beyond his most, and moves the stick of a Jack who is not led by the computer.
func _hold(f: PortField, g: PortFight, i: int, computer: bool) -> void:
	for o in g.fighters:
		if (o.side == 0 or i < HOLDS) and not (o.actor as PortFighter).defeated and int(o.values.record["hp"]) * 100 < 50 * o.values.most_hp():
			o.values.record["hp"] = o.values.most_hp()
	if not computer and i % 50 == 1:
		f.hand = Vector2.from_angle(dice.randf() * TAU) if dice.randi() % 3 else Vector2.ZERO
		f.hand_guards = dice.randi() % 5 == 0


## Jack begins the first link that can begin; a running one goes on.
func _link(g: PortFight) -> void:
	var a := g.led.actor as PortFighter
	if a.link:
		return
	var everybody: Array = g.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	for n in LINKS.size():
		var k: int = LINKS[(rounds / 240 + n) % LINKS.size()]
		if g.links.can(a, k, everybody) and g.links.begin(a, k, everybody):
			links[k] = links.get(k, 0) + 1
			return


## n rounds of the game.
func _wait(n: int) -> void:
	PortHuntWatch.bound("ends_check")
	for i in n:
		await physics_frame


## A line that counts as wrong.
func _wrong(what: String) -> void:
	wrong += 1
	print("WRONG  ", what)
