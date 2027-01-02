extends SceneTree
## Looks for fights that never end:  -s port/freeze_check.gd -- SEED SECONDS [SCENES] [WAYS]
## SCENES: story scenes that lead into a fight, as "753.4,417.1" (default "-": duels a new game can come to, with Gawain, Jarvis, Elwen and others). A fifth word names a file with a saved game
## ("real" in the JSON the robot of the story writes) to begin from, for scenes that need the story so far, as 753.4. WAYS: letters of what is varied,
## default all: p places in corners and at walls, a ailments, t throws and broken guards, l who leads Jack (the robot of the story, a pad pressed at random, the computer), h how strong they are.
## A digit in WAYS fixes who leads Jack: 0 the robot of the story (circle every 12 rounds), 1 a pad at random, 2 the computer, 3 nobody.
## Not in the default, experiments: r gives Jack's side 9999 HP as the robot of the story does (more than he can have: a script that asks for his share of HP gets over 100 percent)
## and waits for a standstill however long the duel takes; w begins with the others at 1 HP of 100; x is the trial of the wall (the other one is held behind a wall, circle is pressed); n makes the heading of one fighter "no number" after some seconds and does not give up for that, to see what such a fight looks like.
## Every duel has fixed dice: the same SEED gives the same duels. A duel is given up, and all of its state written out, when
##  * a place, a heading or a time is no number any more (NAN),
##  * nobody has changed place, movement or HP for STILL rounds, those not counted in which an ailment that ends by itself holds somebody (STANDS),
##  * somebody has been in the air for FLIGHT rounds (IN AIR),
##  * somebody who is alive has been lying for LIES rounds (LIES),
##  * nobody was hit for IDLE rounds although both may fight (NO BLOW),
##  * the result is not there LONG rounds after one side was told to win (NO END), or its page does not close (NO LEAVE).
## The last line counts them: "0 WRONG" is a pass. docs/_freeze.md says what each of them has found.

const STILL := 1200                # rounds without any change: 20 s
const FLIGHT := 600                # rounds: no throw lasts ten seconds
const LIES := 1800                 # rounds one who is alive lies on the ground; the others may go on fighting meanwhile
const IDLE := 5400                 # rounds without a hit: 90 s
const LONG := 5400                 # rounds a decided fight may still take
const CALM := 1800                 # rounds at the beginning in which the check may still disturb, when the fight is to be decided from the start
const WHOLE := 6                   # every so many duels the whole game runs around the fight (bars, calls, sound, result page); the others only the fight itself
const KEEPS := 240                 # lines of the course kept for the dump, one every FIVE rounds
const FIVE := 5
const DUELS := "417.1,659.1,505.2,436.1,506.5,654.8"

var field: PortField               # the game that runs
var dice := RandomNumberGenerator.new()      # for what the check itself varies
var ways := "patlh"                # what is varied
var wrong := 0                     # duels given up
var duels := 0                     # duels fought
var rounds := 0                    # rounds of all fights
var ends := {}                     # result -> how often
var from_saved := false            # the game began from a saved one
var began_with := {}               # scene -> HP of its fighters at the beginning
var staged := {}                   # scene -> the fight it asks for
var _course: Array = []            # the last lines of the duel that runs
var longest_flight := 0            # rounds somebody was in the air at a stretch, the most of the run
var _told := {}                    # kind of fault -> true: its whole dump was printed once


## Starts the run; the work is in _go, because rooms take pictures to load.
func _initialize() -> void:
	_go()


## Plays duel after duel until the time is over.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var first := int(args[0]) if args.size() > 0 else 1
	var began := Time.get_ticks_msec()
	var until := began + 1000 * (int(args[1]) if args.size() > 1 else 40)
	var scenes: PackedStringArray = (args[2] if args.size() > 2 and args[2] != "-" else DUELS).split(",")
	ways = args[3] if args.size() > 3 and args[3] != "-" else ways
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	PortField.silent = true
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.fights = true
	field.set_physics_process(false)
	field.set_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		print("no data: 1 WRONG")
		OS.kill(OS.get_process_id())
	if args.size() <= 4:
		field.new_game()
	else:
		from_saved = true
		var was: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[4]))
		field = PortSave.go_on(root, was.real, data, Mods.new(data.path_join("../mods"), false), field)
		if not field:
			print("the saved game cannot be loaded: 1 WRONG")
			OS.kill(OS.get_process_id())
		field.people.show_figures = false
		field.fights = true
		field.set_physics_process(false)
		field.set_process(false)
	field.people.message.sound = null
	var n := first
	while Time.get_ticks_msec() < until:
		var scene := scenes[n % scenes.size()]
		if not staged.has(scene) and not await _stage(scene):
			scenes.remove_at(n % scenes.size())
			if scenes.is_empty():
				break
			continue
		_duel(scene, n, until)
		n += 1
		if n % 4 == 0:
			await process_frame
	print("%d duels from seed %d, %d rounds (%.0f minutes of fighting) in %.0f s; results %s" % [duels, first, rounds, rounds / 3600.0, (Time.get_ticks_msec() - began) / 1000.0, ends])
	print("longest time in the air: %d rounds; instructions of battle scripts that do nothing here: %s" % [longest_flight, PortBrain.unknown])
	print(preload("res://port/verdict.gd").line("freeze_check", duels, wrong, "duels"))
	field.free()
	OS.kill(OS.get_process_id())


## Plays a story scene until it asks for its fight, and keeps what it asks for. false = it does not come to one from a new game.
func _stage(scene: String) -> bool:
	var days := field.people.days
	if not staged.is_empty() or not from_saved:          # a saved game is in a room of its own; a new game still plays its opening
		field.people.scripts.runs.clear()
		field.people.scene_over()
	field.people.play_scene(int(scene.get_slice(".", 0)), int(scene.get_slice(".", 1)), false)
	for i in 12000:
		if field.fight:
			break
		if i % 5 == 0:
			field._talk = true
		field._physics_process(1 / 60.0)
		if i % 1000 == 999:
			await process_frame
	if not field.fight:
		var run := field.people.scripts.running(1, -1)
		print("scene %s does not come to its fight from here: room %x, its script at word %d waits for %s, message %s, page %s" % [scene, field.people.room, run.pc if run else -1, run.waits if run else [], field.people.message.up, field.page != null])
		return false
	staged[scene] = days.fight.duplicate(true)
	print("scene %s: room %x, %s, rules %s, beside it scene %d" % [scene, days.fight.room, days.fight.order.map(func(o: Dictionary) -> String: return "%d:%d" % [o.who, int(o.words[2]) & 15]), days.fight.get("rules", []), days.fight.get("scene", 1)])
	field._leave_fight()                                 # only what it asks for was wanted; _duel begins it anew
	field._between(0)
	field.people.scripts.runs.clear()
	field.people.scene_over()
	return true


## One duel with its own dice, from the order of the scene to the room the story goes on in.
func _duel(scene: String, n: int, until: int) -> void:
	var days := field.people.days
	seed(n)
	dice.seed = n
	field.people.scripts.runs.clear()
	field.state.after = [0, 0]
	field._home = []
	field._lost = false
	days.fight = (staged[scene] as Dictionary).duplicate(true)
	days.fighting = true
	field._between()
	var g := field.fight
	if not g:
		_fault("NO FIGHT", scene, n, 0, {})
		return
	duels += 1
	for f in g.fighters:
		var a := f.actor as PortFighter
		if a.brain:
			a.brain.dice.seed = n * 1000 + f.id + f.copy
	if not began_with.has(scene):                        # every duel of a scene begins with the HP its first one began with
		began_with[scene] = g.fighters.map(func(f: PortFight.Fighter) -> int: return int(f.values.record["hp"]))
	for k in mini(g.fighters.size(), began_with[scene].size()):
		g.fighters[k].values.record["hp"] = began_with[scene][k]
	var plan := _vary(g, n)
	var limits: Array = []                               # [record, hp_most, hp_limit as they were]
	for f in g.fighters:                                 # Jack's side can have the 9999 HP it is given, so that a script that asks for his share gets at most 100 percent
		if f.side == 0 and not "r" in ways and plan.lead != 3:
			limits.append([f.values.record, f.values.record["hp_most"], f.values.record["hp_limit"]])
			f.values.record["hp_most"] = 9999
			f.values.record["hp_limit"] = 9999
	if "w" in ways:                                      # the others nearly beaten: 1 HP of 100, where many a script only waits and guards
		for f in g.fighters:
			if f.side != 0:
				f.values.record["hp"] = maxi(f.values.most_hp() / 100, 1)
	var seen := {}                                       # fighter -> what he was like when something last changed
	var stands := 0
	var idle := 0
	var flies := {}                                      # fighter -> rounds he has been in the air
	var i := 0
	var whole := n % WHOLE == 0
	var result := 0
	_course.clear()
	while Time.get_ticks_msec() < until + 20000:
		i += 1
		rounds += 1
		_strong(g, plan, i)
		_press(g, plan, i)
		if "x" in ways:
			if _behind_wall(g, i):
				_fault("RUNS ON THE SPOT", scene, n, i, plan)
				break
			if i >= 900:
				result = -2
				break
		if ("a" in ways or "t" in ways) and i < maxi(plan.decide, CALM):
			_disturb(g, plan, i)
		var hp := g.fighters.map(func(f: PortFight.Fighter) -> int: return int(f.values.record["hp"]))
		if whole:
			field._physics_process(1 / 60.0)
			if not field.fight or field.showing or field._lost:      # lost: the one who is led has fallen and the game is over, an end too
				result = field._result if field.showing else PortFightEnd.DEFEATED
				break
		else:
			g.stick = Vector2(field.hand.x, -field.hand.y)
			g.cross = field.hand_guards
			g.square = field.hand_volty
			g.step()
			result = g.end.step(g)
			if result:
				break
		if "n" in ways and i == 600:
			(g.fighters[n % g.fighters.size()].actor as PortFighter).heading = NAN
		var bad := _not_a_number(g) if not "n" in ways else ""
		if bad:
			_fault("NAN in %s" % bad, scene, n, i, plan)
			break
		var changed := false
		var hit := false
		for k in g.fighters.size():
			var f := g.fighters[k]
			var a := f.actor as PortFighter
			var now := [a.at, a.moves.now, a.hurt, a.shown]
			if seen.get(f) != now or int(f.values.record["hp"]) != hp[k]:
				changed = true
			if seen.has(f) and (int(f.values.record["hp"]) != hp[k] or a.taken["time"] == PortFighter.clock):
				hit = true
			seen[f] = now
			if not g.blast:                                  # the film of a volty attack holds everybody where he is, also in the air
				flies[f] = flies.get(f, 0) + 1 if a.push.flies() and a.shown else 0
			longest_flight = maxi(longest_flight, flies.get(f, 0))
		if not g.fighters.any(_held_for_a_time):             # petrified for 30 s with nobody to strike him: long, but it ends by itself
			stands = 0 if changed else stands + 1
		idle = 0 if hit else idle + 1
		if i % FIVE == 0:
			_note(g, i)
		if flies.values().any(func(x: int) -> bool: return x >= FLIGHT):
			_fault("IN AIR", scene, n, i, plan)
			break
		if g.fighters.any(func(f: PortFight.Fighter) -> bool: return not (f.actor as PortFighter).defeated and (f.actor as PortFighter).lies_since >= LIES):
			_fault("LIES", scene, n, i, plan)
			break
		if stands >= STILL:
			_fault("STANDS", scene, n, i, plan)
			break
		if idle >= IDLE and plan.lead != 3 and not "r" in ways:
			_fault("NO BLOW", scene, n, i, plan)
			break
		if plan.lead != 1 and not "r" in ways and i > maxi(plan.decide, CALM) + LONG + plan.decide_more:        # a pad pressed at random may take any time
			_fault("NO END", scene, n, i, plan)
			result = -1
			break
	if field.showing:
		for j in 3600:
			field._talk = j % 6 == 0
			field._physics_process(1 / 60.0)
			if not field.fight:
				break
		if field.fight:
			_fault("NO LEAVE", scene, n, i, plan)
	ends["%x" % result] = ends.get("%x" % result, 0) + 1
	for l: Array in limits:
		var r: Dictionary = l[0]
		r["hp_most"] = l[1]
		r["hp_limit"] = l[2]
		r["hp"] = clampi(int(r["hp"]), 1, PortRecords.most_hp(r))
	if field.fight:                                      # given up, or only the fight itself ran: out of it
		g.close()
		field._leave_fight()
		field._between(maxi(result, 0))
	field.people.scripts.runs.clear()
	field.people.scene_over()
	if field.people.message.up:
		field.people.message.close()
	field._lost = false


var _wall := []                    # the trial at the wall: [where the other one is held, rounds Jack has walked up in one go, the most of them, rounds he struck in]


## The trial of the wall: the other one is held 5 m behind a wall, with no will of his own, Jack begins 150 cm before it and circle is pressed.
## The original lets him arrive when the wall is before him (Movement_WallBefore), so he strikes at it. True when he walks up for ten seconds in one go.
func _behind_wall(g: PortFight, i: int) -> bool:
	var jack := g.led.actor as PortFighter
	var other: PortFighter = null
	for f in g.fighters:
		if f.side != g.led.side:
			other = f.actor
	if i == 1:
		var from := Vector2(jack.at.x, jack.at.z)
		var met: Array = [0]
		for k in 16:
			met = jack._walls_between(from, from + Vector2.from_angle(k * TAU / 16 + 0.1) * 6000)
			if met[0] == 1:
				break
		if met[0] != 1:
			print("the trial of the wall finds no wall: 1 WRONG")
			return true
		var inwards := Vector2(met[2].y - met[3].y, met[3].x - met[2].x).normalized()
		if inwards.dot(from - met[2]) < 0:
			inwards = -inwards
		var before: Vector2 = met[1] + inwards * 150
		var behind: Vector2 = met[1] - inwards * 500
		jack.at = Vector3(before.x, jack.at.y, before.y)
		jack._good = jack.at
		other.brain = null
		_wall = [Vector3(behind.x, other.at.y, behind.y), 0, 0, 0]
	other.at = _wall[0]
	other._good = _wall[0]
	_wall[1] = _wall[1] + 1 if jack.plan == PortFighter.APPROACH else 0
	_wall[2] = maxi(_wall[2], _wall[1])
	_wall[3] += int(jack.striking)
	if i == 899:
		print("the trial of the wall: he walked up for at most %d rounds in one go and struck in %d of 900 rounds" % [_wall[2], _wall[3]])
	return _wall[1] >= 600


## What this duel varies, by its dice.
func _vary(g: PortFight, n: int) -> Dictionary:
	var plan := {lead = 0, strong = 0, decide = 0, decide_more = 0, next = 0}
	if "l" in ways:
		plan.lead = [0, 0, 1, 1, 2, 3][dice.randi() % 6]      # the story's robot, a pad at random, the computer, nobody
	for k in 4:
		if str(k) in ways:
			plan.lead = k
	if "x" in ways:
		plan.lead = 0
	if "h" in ways:
		plan.strong = dice.randi() % 3                   # 0 Jack's side strong from the start, 1 nobody loses HP for a while first, 2 as they are for a while
	plan.decide = 0 if plan.strong == 0 else 1200 + dice.randi() % 7200
	plan.decide_more = 3600 if plan.lead == 3 else 0     # nobody presses: it takes until the others have done it
	plan.next = 60 + dice.randi() % 600
	plan.stick = Vector2.ZERO
	plan.cross = 0
	plan.until = 0
	if plan.lead == 2 and g.played:
		g.played.set_auto(true, true)
		var a := g.led.actor as PortFighter
		if a.brain:
			a.brain.dice.seed = n * 1000 + 999
	if "p" in ways and dice.randi() % 4:
		_place(g, dice.randi() % 5)
	return plan


## Before each round: who cannot lose now. From `decide` on Jack's side is as strong as the story's robot makes it, so that the fight has to end.
func _strong(g: PortFight, plan: Dictionary, i: int) -> void:
	for f in g.fighters:
		var a := f.actor as PortFighter
		if a.defeated:
			continue
		if i >= plan.decide:
			if f.side == 0 and plan.lead != 3:
				f.values.record["hp"] = 9999
				f.values.attack = 999
				f.values.defence = 999
			elif f.side != 0:                            # nobody leads him: he is to lose, as he is
				f.values.attack = 999
		elif plan.strong == 1:
			f.values.record["hp"] = maxi(int(f.values.record["hp"]), f.values.most_hp() / 2)


## The buttons of this round.
func _press(g: PortFight, plan: Dictionary, i: int) -> void:
	field.hand = Vector2.ZERO
	field.hand_guards = false
	field.hand_volty = false
	match plan.lead:
		0:
			if i % 12 == 0:
				g.strike = true
		1:
			if i >= plan.until:                          # a new mood of the pad
				plan.until = i + 5 + dice.randi() % 120
				plan.stick = Vector2.from_angle(dice.randf() * TAU) * [0.0, 0.5, 1.0, 1.0][dice.randi() % 4]
				plan.cross = dice.randi() % 5                # 1 held, 2 tapped again and again
				plan.strikes = 3 + dice.randi() % 30
				plan.volty = dice.randi() % 9 == 0
			field.hand = plan.stick
			field.hand_guards = plan.cross == 1 or plan.cross == 2 and i % 8 < 3
			field.hand_volty = plan.volty
			if i % int(plan.strikes) == 0:
				g.strike = true
			if dice.randi() % 400 == 0:
				g.hold = true


## Now and then somebody falls ill, is thrown, loses his guard or his gauge is full.
func _disturb(g: PortFight, plan: Dictionary, i: int) -> void:
	if i < plan.next:
		return
	plan.next = i + 120 + dice.randi() % 900
	var there := g.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor.shown and not (f.actor as PortFighter).defeated)
	if there.is_empty():
		return
	var a := (there[dice.randi() % there.size()] as PortFight.Fighter).actor as PortFighter
	var what := dice.randi() % 8
	var way := dice.randf() * TAU
	if what < 3 and "a" in ways:
		a.effects.fall_ill(1 + dice.randi() % 9, PortEffects.SURELY)
	elif what == 3 and "t" in ways:
		a.throw_with(20.0 + dice.randf() * 220.0, dice.randf() * PI / 2, way)
	elif what == 4 and "t" in ways:
		a.throw_down(dice.randi() % 2 == 0)
	elif what == 5 and "t" in ways and not a.hurt:
		a._be_hurt(PortHarm.GUARD_BROKEN, 0, way, false)
	elif what == 6:
		a.gauge = 100
	elif what == 7 and "p" in ways:
		_place(g, 1 + dice.randi() % 4)


## Puts them somewhere else: 0 anywhere, 1 Jack's side into a corner with the others before it, 2 the others into the corner, 3 both along one wall, 4 both into the same corner.
func _place(g: PortFight, how: int) -> void:
	var ground := g._ground
	var walls: Array = []
	for p: Dictionary in ground.pieces:
		if p.layer == 0 and not p.off:
			for w: PackedFloat32Array in p.walls:
				walls.append(w)
	if walls.is_empty():
		return
	var w: PackedFloat32Array = walls[dice.randi() % walls.size()]
	var e := Vector2(w[0], w[1])
	var f := Vector2(w[2], w[3])
	var inwards := Vector2(e.y - f.y, f.x - e.x).normalized()
	for o in g.fighters:
		var a := o.actor as PortFighter
		if not a.shown or a.defeated or a.link:
			continue
		var cornered := how == 4 or how == 1 and o.side == 0 or how == 2 and o.side != 0
		for tries in 30:
			var to := e + inwards * (a.wide + 1 + dice.randf() * (4 if cornered else 300)) + (f - e).normalized() * (a.wide + dice.randf() * (6 if cornered else 400))
			if how == 0:
				var any: PackedFloat32Array = walls[dice.randi() % walls.size()]
				to = Vector2(any[0], any[1]).lerp(Vector2(walls[0][0], walls[0][1]), dice.randf())
			elif how == 3:
				to = e.lerp(f, dice.randf()) + inwards * (a.wide + 1 + dice.randf() * 3)
			ground.under(Vector3(to.x, a.at.y, to.y))
			if ground._open():
				a.at = Vector3(to.x, ground.y if a.on_ground else a.at.y, to.y)
				a._good = a.at
				break


## True while an ailment that ends by itself keeps him from moving (frozen, bound, petrified). One without an end does not count: that would be a standstill.
func _held_for_a_time(f: PortFight.Fighter) -> bool:
	var ill := (f.actor as PortFighter).effects
	return ill.holds() and is_finite(ill.left) and ill.left > 0


## The first value of a fighter that is no number, "" = all are.
func _not_a_number(g: PortFight) -> String:
	for f in g.fighters:
		var a := f.actor as PortFighter
		if not a.at.is_finite():
			return "the place of %d" % f.id
		if not is_finite(a.heading) or not is_finite(a.wish_heading):
			return "the heading of %d" % f.id
		if not is_finite(a.moves.time) or not is_finite(a.moves.speed):
			return "the movement of %d" % f.id
		if not a.push.speed.is_finite():
			return "the push of %d" % f.id
	if not is_finite(g.angle) or not g.eye.is_finite():
		return "the camera"
	return ""


## One line of the course of the duel, for the dump.
func _note(g: PortFight, i: int) -> void:
	_course.append("%6d %s" % [i, " | ".join(g.fighters.map(func(f: PortFight.Fighter) -> String:
		var a := f.actor as PortFighter
		return "%d (%.0f %.0f %.0f) h%.2f s%d m%d t%.0f hp%d hurt%d plan%d ail%d%s" % [f.id, a.at.x, a.at.y, a.at.z, a.heading, a.state(), a.moves.now, a.moves.time, int(f.values.record["hp"]), a.hurt, a.plan, a.effects.ailment, " b%d.%d.%d" % [a.brain.mode, a.brain.state, a.brain.step] if a.brain else ""]))])
	if _course.size() > KEEPS:
		_course.pop_front()


## Counts a duel that was given up and writes out everything that could hold it; the whole course only the first time for each kind.
func _fault(kind: String, scene: String, n: int, i: int, plan: Dictionary) -> void:
	wrong += 1
	print("%s: scene %s, duel %d, round %d; Jack is led by %s, decided from round %d on" % [kind, scene, n, i, ["the robot", "a pad at random", "the computer", "nobody"][plan.get("lead", 0)], plan.get("decide", 0)])
	var g := field.fight
	if not g:
		return
	print(state_of(field))
	var key := kind.get_slice(" ", 0)
	if not _told.has(key):
		_told[key] = true
		for l: String in _course.slice(-60):
			print("   ", l)


## Everything that can hold a fight or one of its fighters, as text: the fight, the game around it, then each fighter.
static func state_of(field: PortField) -> String:
	var g := field.fight
	var lines: Array = []
	lines.append("  fight: clock %d, still %s, links held %s, blast %s, thing %s, forbidden %x, strike %s; rules %s, time %d, field result %x; page %s, message %s, showing %s, lost %s, beside %s, auto %s" % [
			PortFighter.clock, g.still, g.links.held, g.blast != null, g.thing != null, g.forbidden, g.strike, g.end.rules, g.end.time, field._result, field.page != null, field.people.message.up, field.showing != null, field._lost, field.fight_scene != null, g.played.auto if g.played else false])
	for f in g.fighters:
		var a := f.actor as PortFighter
		var b := a.brain
		lines.append("  %d#%d side %d%s: HP %d of %d, at %s heading %.3f wish %.3f, good %s, on ground %s, wide %.0f" % [f.id, f.copy, f.side, " LED" if f == g.led else "", int(f.values.record["hp"]), f.values.most_hp(), a.at, a.heading, a.wish_heading, a._good, a.on_ground, a.wide])
		lines.append("      shown %s defeated %s gone %s returning %s untouchable %s scripted %s alone %s | hurt %d state %d movement %d at %.1f of %.1f speed %.2f ended %s comes %s" % [a.shown, a.defeated, a.gone, a.returning, a.untouchable, g.scripted.has(f), a.alone, a.hurt, a.state(), a.moves.now, a.moves.time, a.moves.moves[a.moves.now].length if a.moves.moves.has(a.moves.now) else -1.0, a.moves.speed, a.moves.ended, a._comes])
		lines.append("      plan %d planned %d aimed %s target %s holds %s arrived %s detour %d wait %d turning %s | striking %s made %d blow %d follows %s may ask %s | dodging %s dodge %d guard in %d | goes %s faces %s asked %d coming %d later %s" % [a.plan, a.planned, a.aimed.id if a.aimed else -1, a.target.id if a.target else -1, a.holds, a._arrived, a._detour, a._wait, a._turning, a.striking, a.made, a.blow, a._follows, a._may_ask, a.dodging, a._dodge, a._guard_in, a._goes, a._faces, a._asked, a._coming, a._later])
		lines.append("      push state %d speed %s next %s parts %s | hold %.0f out %.0f faint %.1f may rise %s lies since %.0f thrown down %s | spell %d hold %s time %.0f of %.0f | ailment %d left %.0f lasted %.0f | link %s walls met %s touches %s" % [a.push.state, a.push.speed, a.push._next, a.push.parts, a._hold, a._out, a._faint, a.may_rise, a.lies_since, a.thrown_down, a.spell.state, a.spell.hold, a.spell.time, a.spell.need, a.effects.ailment, a.effects.left, a.effects.lasted, a.link != null, a.walls_met, a.touches])
		if b:
			lines.append("      script: mode %d state %d step %d fault %s guards %s timer %s since hit %s own %s handed %s watches %s, rolled %d" % [b.mode, b.state, b.step, b.fault, b.guards, b.timer, b._since_taken, b.own, b.handed, b._watches, b.rolled])
	return "\n".join(lines)
