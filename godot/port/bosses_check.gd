extends SceneTree
## Fights against bosses with rules of their own: the Archdemon, whom nobody can hit, and the Trap Octopus, whose arms come back.
##   -s port/bosses_check.gd -- rules                       their rules one by one, in a real room, nobody thinks
##   -s port/bosses_check.gd -- rails                       the three fights whose camera runs on the rails of the room: the stick goes by the picture
##   -s port/bosses_check.gd -- play FILE:SCRIPT [lose] [alone] [trace] [auto] [herbs] [LEVEL] [seed=N]     the scene that begins the fight, the fight, and what comes behind it. The robot strikes twelve rounds after twelve, and with a full gauge asks for the volty attack, which he only knows in the last fights; the others think for themselves.
##   auto = the computer leads Jack too, as with "Battle control: Auto"; lose = his side has no defence and he does nothing;
##   hits = every hit is listed; alone = without companions; trace = every new movement of an enemy and what flies is told;
##   herbs = he has ten herbs and gives one to whoever of his side has less than 40 percent, or to himself below 60, as a player would
## With PIC=beginning of a file name and a window: a picture every PIC_EVERY seconds of the fight (default 10).

const DEMON := 1089                # the Archdemon
const BALL := 1152                 # a Crystal Ball
const OCTOPUS := 1127              # the Trap Octopus: variant 0 its head, 1 an arm
const PARTIES := {424: [168, 229, 201], 760: [187, 226, 181]}      # file of the scene -> companions of the nonhuman side: 424 those the scene itself would give, 760 strong ones as a player has by the end; else WITH
const ROOMS := {"408.1": "55", "660.3": "189", "760.11": "189", "430.3": "77"}      # where the scenes begin; the others in ea, the Summoning Room
const CAVE := "5c"                 # the octopus's room
const WITH := [36, 37, 19]         # companions of the robot: level 27, 25, 26
const WORN := [91, 328, 584, 586]  # what Jack wears: a sword of 75 strength (Hatred Edge) and clothes of 67 (Dragon Scale); shops sell a sword of 68 and clothes of 61 by then
const WORN_LAST := [100, 331, 584, 586]      # in the last fights: Storm Bringer (104) and Alefstrain (87), the best of the shops
const LAST := [660, 760]           # files of the last fights
const HERB := 825                  # Herb Extract DX
const HERBS := 10                  # so many he has
const HERBS_LAST := 20             # and in the last fights
const EVERY := 12                  # rounds between two strikes of the robot
const LONGEST := 36000             # rounds a fight may last: ten minutes
const TOLD_AFTER := 600            # rounds after which it is told what somebody is doing who does not move
const STILL := 1800                # rounds in which somebody has to move or do something
const AFTER := 9000                # rounds for the scenes behind the fight

var data := ProjectSettings.globalize_path("res://").path_join("../data")  # folder of the converted data
var wrong := 0                     # how many tests failed
var _cases := 0                    # and how many were tried
var field: PortField               # the game that runs
var title := false                 # the game has asked for the title
var _last := false                 # is this one of the last fights
var _herbs := 0                    # left to the robot
var _counted := {}                 # fighter -> hits taken that were told
var _before := {}                  # fighter -> his movement in the round before
var _stands := {}                  # fighter -> round since when he stood the last time that was told
var _spent := {}                   # movement of the one who is led -> rounds
var _told := {}                    # fighter -> movement the trace has told last
var _flew := {}                    # what flies and has been told
var _with: Array = []              # companions of this play
var _pictures := 0                 # taken so far


## Begins; the rest has to wait for the tree.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	_cases += 1
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## One test that is only right or wrong.
func say(right: bool, what: String) -> void:
	_cases += 1
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## Runs what the command line asks for and ends the program.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	seed(1)
	for x in args:
		if x.begins_with("seed="):
			seed(int(x.substr(5)))
	if args.has("play"):
		await _play(args)
	elif args.has("rails"):
		await _rails()
	else:
		_demon()
		_octopus()
		_rooted()
	print(preload("res://port/verdict.gd").line("bosses_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## A fight against these: [who, variant] each. thinks: they follow their scripts, else nobody does anything.
func _fight(foes: Array, thinks := false) -> PortFight:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var order := [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0], worn = WORN}]
	for i in foes.size():
		order.append({who = foes[i][0], copy = i, words = [1 + i % 4 | (1 if thinks else PortFight.NO_SCRIPT) << 16, 0, 1 | int(foes[i][1]) << 16]})
	var s := PortState.new()
	s.party = [[1, false]]
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, [1], 1, {}, false, s)
	for o in f.fighters:
		if not thinks or o.side == 0:
			(o.actor as PortFighter).brain = null
	return f


## The Archdemon and eight balls: nobody aims at him or hurts him, a ball that breaks takes 666 of his HP, the eighth his last.
func _demon() -> void:
	var foes := [[DEMON, 0]]
	for i in 8:
		foes.append([BALL, [0, 1, 3, 2][i % 4]])
	var f := _fight(foes)
	var demon: PortFighter = null
	var balls: Array[PortFighter] = []
	for o in f.fighters:
		if o.id == DEMON:
			demon = o.actor as PortFighter
		elif o.id == BALL:
			balls.append(o.actor as PortFighter)
	var jack := f.led.actor as PortFighter
	tell("effects the Archdemon starts on himself", [demon.effects.has(PortEffects.NO_AIM), demon.effects.stops(0), demon.effects.stops(2), demon.effects.stops(9)], [true, true, true, false])
	tell("a Crystal Ball has none of them", [balls[0].aimable(), balls[0].effects.stops(0)], [true, false])
	var hp := func() -> int: return int(demon.values.record["hp"])
	for i in 60:
		f.step()
	say(jack.target != null and jack.target != demon, "Jack aims at a ball, not at him")
	var blow: Dictionary = {}
	for a: Dictionary in jack.blows.attacks.values():
		if a.get("hits", []) and int(a["hits"][0]["damage"]) == 1:
			blow = a
			break
	var before: int = hp.call()
	demon.take(jack, blow["hits"][0], blow)
	tell("a blow of Jack's costs him", before - int(hp.call()), 0)
	tell("lasting look at full HP, question 16", [demon.look_now, PortBrain.new()._answer(16, demon)[0]], [1, 0])
	var mind := PortBrain.new()
	mind.me = demon
	mind.all.assign(f.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor))
	mind._search(10, BALL, -1)
	tell("balls his script counts", PortBrain._list.size(), 8)
	mind._search(15, 0, 0)
	tell("enemies his script finds", PortBrain._list.size(), 1)
	mind.me = jack
	mind._search(15, 0, 0)
	tell("enemies a companion's script finds, without him", PortBrain._list.size(), 8)
	for i in balls.size():
		before = hp.call()
		balls[i].values.record["hp"] = 1
		balls[i].take(jack, _sure(blow["hits"][0]), blow)
		var n := 0
		while int(hp.call()) == before and n < 400:
			f.step()
			n += 1
		tell("ball %d breaks and costs him" % (i + 1), before - int(hp.call()), 666)
		if i == 0:
			tell("rounds from the last hit to the missile's", n > 60 and n < 130, true)
	say(demon.defeated, "the eighth defeats him")
	f.free()


## The octopus as scene 408.1 orders it, six arms around the head: which effects they have, the head guards while four arms are up, an arm lies for 30 seconds with 1 HP, nobody aims at it, and it comes back full.
func _octopus() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % CAVE)))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[8, 0], [5, 0], [0, 0]])
	var order := [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0], worn = WORN}, {who = OCTOPUS, copy = 0, words = [160 | 1 << 16, 20 | 1 << 16, 17]}]
	for i in 6:
		order.append({who = OCTOPUS, copy = i + 1, words = [161 + i | 2 << 16, 20 | 3 << 16, 1 | 1 << 16 | i % 3 << 12]})
	var s := PortState.new()
	s.party = [[1, false]]
	f.begin(data, Mods.new("", false), PortGround.open(info), order, [1], 1, {}, false, s)
	var jack := f.led.actor as PortFighter
	jack.unhurt = true
	var head: PortFighter = null
	var arms: Array[PortFighter] = []
	for o in f.fighters:
		if o.id == OCTOPUS and o.variant == 0:
			head = o.actor as PortFighter
		elif o.id == OCTOPUS:
			arms.append(o.actor as PortFighter)
	tell("the head's effects 76 and 78, an arm's 96", [head.effects.much(76), head.effects.much(78), arms[0].effects.has(96)], [100.0, 100.0, true])
	tell("figures of head and arm", [head.model, arms[0].model], [1, 3])
	var up := func() -> int: return int(PortBrain._shared.get(Vector2i(1, 0), [0])[0])
	tell("arms counted before the first round, so the head never begins with a blow", up.call(), 6)
	for i in 120:
		f.step()
	tell("arms up, as the scripts count them", up.call(), 6)
	tell("the head guards", head.brain.guards, true)
	for i in 160:
		f.step()
	var stands: Vector3 = f.spot_of(160)[0]
	tell("and has sunk, cm", roundi(head.at.y - stands.y), 200)
	var blow: Dictionary = {}
	for a: Dictionary in jack.blows.attacks.values():
		if a.get("hits", []) and int(a["hits"][0]["damage"]) == 1:
			blow = a
			break
	var strong := _sure(blow["hits"][0])
	strong["power"] = 1000.0
	var first := arms[0]
	first.take(jack, strong, blow)
	tell("a blow far too strong leaves an arm", int(first.values.record["hp"]), 1)
	for i in 200:
		f.step()
	tell("it lies, nobody aims at it, one walks through it", [first.state(), first.aimable(), first.lets_through], [10, false, true])
	tell("arms up", up.call(), 5)
	for i in range(1, 3):
		arms[i].take(jack, strong, blow)
	for i in 240:
		f.step()
	tell("three arms up: the head guards", [up.call(), head.brain.guards], [3, false])
	for i in 80:
		f.step()
	tell("it has come up again, cm", roundi(head.at.y - stands.y), 0)
	var n := 440
	while first.state() == 10 and n < 4000:
		f.step()
		n += 1
	say(n > 1700 and n < 2100, "it rises after %.1f s" % (n / 60.0))
	for i in 400:
		f.step()
	tell("it stands with all its HP and can be aimed at", [int(first.values.record["hp"]), first.aimable(), first.lets_through], [first.values.most_hp(), true, false])
	say(int(up.call()) >= 4 and head.brain.guards, "four or more are up again (%d) and the head guards" % up.call())
	head.values.record["hp"] = 1
	head.effects.end_own(76)
	head.brain.guards = false
	head.moves.begin(PortFighter.STAND)
	head.take(jack, strong, blow)
	for i in 400:
		f.step()
	tell("the head is defeated: how the fight stands (0 = it goes on)", [head.defeated, f.end.step(f) != 0], [true, true])
	f.free()


## An arm of the octopus has no movement to walk with: it turns to Jack and strikes all the same.
func _rooted() -> void:
	var f := _fight([[OCTOPUS, 1]], true)
	var arm: PortFighter = null
	for o in f.fighters:
		if o.id == OCTOPUS:
			arm = o.actor as PortFighter
	var jack := f.led.actor as PortFighter
	jack.unhurt = true
	jack.at = arm.at + Vector3(sin(arm.heading + 0.6), 0, cos(arm.heading + 0.6)) * 400        # 34 degrees to its side
	var began := 0
	var struck := false
	for i in 7200:                                       # when it strikes is left to chance, in some half minutes only twice
		f.step()
		if arm.striking and not struck:
			began += 1
		struck = arm.striking
		if began > 3:
			break
	say(not arm.moves.has(PortActor.LEFT) and began > 3, "an arm cannot walk and has begun %d attacks" % began)
	f.free()


## The same hit so that it never misses.
func _sure(hit: Dictionary) -> Dictionary:
	var h := hit.duplicate(true)
	h["bits"] = int(h["bits"]) | PortHarm.SURE
	return h


## A game with a party of this level in which all that is asked is the scene.
func _new(level: int) -> void:
	field = PortField.new()
	field.fights = true
	root.add_child(field)
	field.people.show_figures = OS.has_environment("PIC")
	field.set_physics_process(false)
	field.set_process(OS.has_environment("PIC"))
	field.start(data, Mods.new("", false), "a3", 1)
	field.people.message.sound = null
	field.ended.connect(func() -> void: title = true)
	field.hand_out()
	var s := field.state
	for who: int in [1] + _with:
		var r := PortRecords.of(s, data, who)
		var there := PortRecords.needs(data, int(r["curve"]), level)
		if int(r["level"]) < level:
			PortRecords.give(s, data, who, there - int(r["experience"]))
		r["hp"] = PortRecords.most_hp(r)
	var worn := WORN_LAST if _last else WORN
	for n: int in worn:
		s.things.get_or_add(1, {})[n] = 1
	s.worn[1] = {}
	for n in range(1, 5):
		s.flags[PortVolty.LEARNED + n] = int(_last)       # by the end he has learned the volty attack with each kind of weapon
	for n: int in worn:
		s.worn[1][n] = 1
	print("       Jack has level %d and wears %s" % [PortRecords.of(s, data, 1)["level"], s.worn_by(1)])
	s.party = [[1, false]]
	for who: int in _with if not "alone" in OS.get_cmdline_user_args() else []:
		s.party.append([who, false])


## Plays the scene, its fight and what follows.
func _play(args: PackedStringArray) -> void:
	var at := args.find("play")
	var file := int(args[at + 1].get_slice(":", 0))
	var script := int(args[at + 1].get_slice(":", 1))
	var lose := args.has("lose")
	var level := 28
	for x in args:
		if x.is_valid_int():
			level = int(x)
	if args.has("auto"):
		PortExtras.lead_others = true
		PortSettings.now["battle"] = 1
	_with = PARTIES.get(file, WITH)
	_last = file in LAST
	_new(level)
	field.state.flags[0] = 0
	field.enter(ROOMS.get("%d.%d" % [file, script], "ea"), 1)
	field.people.play_scene(file, script, false)         # the way the story comes to it, not a jump that makes a party of its own
	var i := 0
	while not field.fight and i < 20000:
		i += 1
		await _press(i)
	say(field.fight != null, "the fight of %d.%d begins after %.0f s, in room %s" % [file, script, i / 60.0, field.room.id])
	if not field.fight:
		return
	print("       on both sides: ", field.fight.fighters.map(func(f: PortFight.Fighter) -> String: return "%d side %d level %d HP %d" % [f.id, f.side, int(f.values.record["level"]), int(f.values.record["hp"])]))
	_herbs = (HERBS_LAST if _last else HERBS) if args.has("herbs") else 0
	await _fought(lose)
	var result := field.people.days.last_fight
	var n := 0
	var scenes := []
	while n < AFTER and not title:
		n += 1
		await _press(n)
		var run := field.people.scripts.running(1, -1)
		var now := "%d.%d" % [field.people.scene, run.number] if run else ""
		if now and not now in scenes:
			scenes.append(now)
		if not run and not field.fight and not field.state.flags[0] and not field.people.days.fighting and not field.people.days.night and n > 60:
			break
	if lose:
		say(title or scenes.size() > 0, "after the lost fight (%x): %s" % [result, "the title" if title else "scenes %s" % [scenes]])
	else:
		say(scenes.size() > 0 and (_last or n < AFTER and not title), "after the fight (%x) the story goes on: scenes %s, %s after %.0f s" % [result, scenes, "the title comes" if title else "the ending still runs" if n >= AFTER else "then Jack is free", n / 60.0])


## In the fights with a camera on rails the stick goes by what is seen, in the round it is pushed, and nothing turns the camera.
func _rails() -> void:
	for scene: String in ["404:2", "424:5", "811:2"]:
		_with = PARTIES.get(int(scene.get_slice(":", 0)), WITH)
		_new(28)
		field.state.flags[0] = 0
		field.enter("ea", 1)
		field.people.play_scene(int(scene.get_slice(":", 0)), int(scene.get_slice(":", 1)), scene == "811:2")      # that one is a show scene and brings its room itself
		var i := 0
		while not field.fight and i < 20000:
			i += 1
			await _press(i)
		var g := field.fight
		say(g != null and g.rails != null, scene + ": the camera is on its rails")
		if not g or not g.rails:
			continue
		for f in g.fighters:
			(f.actor as PortFighter).brain = null
		field._talk = false
		for k in 400:
			field._physics_process(1.0 / 60)
			if k % 60 == 0:
				await process_frame
		var me := g.led.actor as PortFighter
		var home := me.at
		for push: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, -1), Vector2(0, 1)]:
			me.at = home
			field.hand = Vector2.ZERO
			for k in 60:
				field._physics_process(1.0 / 60)
			field.hand = push
			var least := 1.0
			for k in 20:                                       # then he may meet something
				var ahead := Vector3(g.target.x - g.eye.x, 0, g.eye.z - g.target.z).normalized()      # as it is drawn: half a turn round x
				var right := ahead.cross(Vector3.UP)
				var from := me.at
				field._physics_process(1.0 / 60)
				var way := Vector3(me.at.x - from.x, 0, from.z - me.at.z)
				if k >= 6 and way.length() > 0.1:
					least = minf(least, way.normalized().dot(right * push.x - ahead * push.y))
			tell("%s: pushed %s he goes there in the picture" % [scene, push], [me.at.distance_to(home) > 50, least > 0.98], [true, true])
		field.hand = Vector2.INF
		me.at = home
		g.look()
		var was := g.angle
		g.turn_by_stick(Vector2(1, 1))
		g.turn_at_once(was + 1)
		g.look()
		tell(scene + ": nothing turns it", absf(angle_difference(g.angle, was)) < 0.001, true)
		g.camera_of(PortFightScene.USUAL, field.rails)
		var high := [roundi(-g.target.y)]
		g.camera_of(PortFightScene.STAR, field.rails)
		high.append(roundi(-g.target.y))
		say(g.rails == null and absi(high[0] - 100) <= 5 and absi(high[1] - 200) <= 5, "cm over the ground the usual camera looks, and that of the last fights: %s" % [high])
		field.free()
		await process_frame


## One round outside a fight, with the button every half second.
func _press(i: int) -> void:
	if i % 30 == 29:
		field._talk = true
		field._talk_way = 0
		if field.people.plate and field.people.plate.up:
			field._kick = true
	field._physics_process(1.0 / 60)
	if field._busy or i % 60 == 0:
		await process_frame


## The fight. lose: nobody of the party has any defence and the leader does nothing. Tells who won, how long it took, and who stood still for ever.
func _fought(lose: bool) -> void:
	var g := field.fight
	var i := 0
	var was := {}                                        # fighter -> [place, movement, HP, since when nothing has changed]
	var longest := {}                                    # who -> rounds he did nothing at all
	var held := {}                                       # fighter -> rounds an ailment has held him
	while field.fight and not title and i < LONGEST:
		i += 1
		if lose:
			for f in g.fighters:
				if f.side == 0:
					f.values.record["def"] = 0
					f.values.defence = 0
		elif i % EVERY == 0:
			var me := g.led.actor as PortFighter
			if not _helps(g):
				if PortBlast.possible(me):               # square and cross together: the volty attack
					me.asks_blast = true
				else:
					g.strike = true
		if field.showing or field._lost:
			field._talk = i % 30 == 0
		field._physics_process(1.0 / 60)
		if i % 60 == 0:
			await process_frame
		if not field.fight or title:
			break
		if field.showing or field._lost:
			continue
		for f in g.fighters:
			var a := f.actor as PortFighter
			var now := [a.at.snapped(Vector3.ONE), a.moves.now, int(f.values.record["hp"])]
			var old: Array = was.get(f, [[], i])
			if a.defeated or not a.shown or now != old[0] or not a.moves.has(PortActor.LEFT):      # who cannot walk may wait for somebody to come near
				was[f] = [now, i]
			elif g.film() or a.effects.holds():              # an ailment runs on only while the fight does (Ailment_Update), so a film makes it longer
				was[f][1] += 1
				if not g.film():
					held[f] = held.get(f, 0) + 1
			else:
				longest[f] = maxi(longest.get(f, 0), i - int(old[1]))
				if i - int(old[1]) >= TOLD_AFTER and int(old[1]) != _stands.get(f, -1):
					_stands[f] = int(old[1])
					_tell_stand(g, f)
		if "hits" in OS.get_cmdline_user_args():
			_list_hits(g, i)
		if "trace" in OS.get_cmdline_user_args():
			_trace(g, i)
		if i % 1200 == 0 or i == 1:
			print("       %3d s: %s" % [i / 60, g.fighters.map(func(f: PortFight.Fighter) -> String: return "%d:%d%s" % [f.id, int(f.values.record["hp"]), "x" if f.actor.defeated else ""])])
		if OS.has_environment("PIC") and i % (60 * int(OS.get_environment("PIC_EVERY") if OS.has_environment("PIC_EVERY") else "10")) == 0:
			await _picture()
	say(not field.fight or title, "the fight is over after %.0f s, %s" % [i / 60.0, "the title comes: lost" if title else "result %x" % field.people.days.last_fight])
	if not lose:
		say(not title and not field.fight and (field.people.days.last_fight & 0x7f00) == PortFightEnd.WON, "and it is won")
	var stood := []
	for f: PortFight.Fighter in longest:
		if longest[f] > STILL and f.id != BALL and not (lose and f.side == 0):
			stood.append("%d for %d s" % [f.id, longest[f] / 60])
	if "herbs" in OS.get_cmdline_user_args():
		print("       herbs left: %d" % _herbs)
	if held:
		print("       held by an ailment, without the films: %s" % [held.keys().map(func(f: PortFight.Fighter) -> String: return "%d for %d s in all" % [f.id, held[f] / 60])])
	say(not stood, "nobody stands still for longer than half a minute: %s" % [stood])


## What somebody is doing who has not moved for a while, and all that could hold him.
func _tell_stand(g: PortFight, f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	var script := "script %d.%d step %d" % [a.brain.mode, a.brain.state, a.brain.step] if a.brain else "no script"
	print("       STANDS %d: %s, movement %d at %.0f, state %d, hurt %d, may rise %s, ailment %d, target %s, link %s, uses a thing %s, auto %s, leads %s, still %.0f, forbidden %x" % [f.id, script, a.moves.now, a.moves.time, a.state(), a.hurt,
			a.may_rise, a.effects.ailment, "%d at %.0f" % [a.target.id, a.at.distance_to(a.target.at)] if a.target else "none", a.link != null, g.thing != null and g.thing.by == a, g.played.auto if g.played else false, g.led == f, g.still, a.forbidden])


## One line for each hit: who, by which movement at which time of it, from how far, what it cost,
## what the one who was hit was doing. Every ten seconds, in which movements the one who is led has spent his rounds.
func _list_hits(g: PortFight, i: int) -> void:
	for f in g.fighters:
		var a := f.actor as PortFighter
		if int(a.taken["count"]) != _counted.get(f, 0):
			var by: PortFighter = a.taken["by"]
			print("       HIT %.1f s: %d by %d movement %d at %.0f, gap %.0f, height %.0f, costs %d, kind %d, he is in %d state %d, blows %d" % [i / 60.0, f.id, by.id, by.moves.now, by.moves.time, a.at.distance_to(by.at), by.at.y - a.at.y, a.taken["damage"], a.taken["kind"], _before.get(f, -1), a.state(), int(a.taken["count"]) - _counted.get(f, 0)])
			_counted[f] = int(a.taken["count"])
		_before[f] = a.moves.now
	var me := g.led.actor as PortFighter
	_spent[me.moves.now] = _spent.get(me.moves.now, 0) + 1
	if i % 600 == 0:
		print("       SPENT %d s: %s, target %s, step %s, state %d" % [i / 60, _spent, me.target.id if me.target else 0, "%d.%d.%d" % [me.brain.mode, me.brain.state, me.brain.step] if me.brain else "by hand", me.state()])
		_spent = {}


## One line for each new movement of an enemy, and for each thing that flies when it is new and when it is gone.
func _trace(g: PortFight, i: int) -> void:
	for f in g.fighters:
		var a := f.actor as PortFighter
		if f.side == 1 and f.id != BALL and _told.get(f, -1) != a.moves.now:
			_told[f] = a.moves.now
			print("       %.1f s: %d#%d movement %d, target %s at distance %.0f, look %d, state %d" % [i / 60.0, f.id, f.copy, a.moves.now, a.target.id if a.target else "none", a.at.distance_to(a.target.at) if a.target else 0.0, a.look_now, a.state()])
	for m: PortMissiles.Missile in g.missiles.all:
		if not _flew.has(m):
			_flew[m] = true
			print("         figure %d from %s at %s, target %s, solid %s" % [m.figure, m.owner.id if m.owner else 0, m.at.round(), m.target.id if m.target else 0, m.solid])


## The robot gives a herb to the weakest of his side, if one needs it and he can. true = he has.
func _helps(g: PortFight) -> bool:
	if not _herbs or g.thing:
		return g.thing != null
	var worst: PortFight.Fighter = null
	var least := 1.0
	for f in g.fighters:
		var share := float(f.values.record["hp"]) / f.values.most_hp() / (0.6 if f == g.led else 0.4)      # 1 = needs one; himself sooner, his defeat ends all
		if f.side == 0 and not f.actor.defeated and share < least:
			worst = f
			least = share
	if worst:
		g.thing = PortFightThing.open(g, HERB, g.led.actor as PortFighter, worst.actor as PortFighter)
		_herbs -= int(g.thing != null)
	return g.thing != null


## A picture of the fight as it is now.
func _picture() -> void:
	for k in 2:
		await process_frame
	await RenderingServer.frame_post_draw
	_pictures += 1
	root.get_texture().get_image().save_png("%s_%02d.png" % [OS.get_environment("PIC"), _pictures])
