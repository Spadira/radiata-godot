extends SceneTree
## How the figures an attack sends off or shows are turned, and how large and how fast some are: as their maker, as a part of his or as his weapon, by angles of their own, once or in every round (command 2d, kind 9:
## PortMissiles._turn_of, PortShown._turn). The parts are turned by hand here. Needs no window:
##   godot --headless -s port/turned_check.gd            PORT_MISSILES=file, PORT_SHOWN=file and PORT_OWN_EFFECTS=file try other data
## Also when some of them end, and how fighters grow dark while they fade (command 32).

const ENEMY := 1                   # side
const WOLF := 1003                 # somebody without any figures
const SLIMER := 1105               # movement 26: throws slime, cans and cogs out of a box he carries
const ARCHER := 238                # movement 28: three arrows of light from his left hand, each rolled by another third
const RAY := 1085                  # movement 28: a ray that stays before a part of his body
const TWISTER := 240               # movement 27: fans of wind that stand on edge
const CASTER := 33                 # movement 13: a ring at the point of the staff, turned as that is, once
const STAFF := 8                   # movement 25: the same in every round until 65 pictures
const QUEEN := 241                 # movement 25: a glow that goes with a part of her
const FIRE := 1027                 # movement 28: a fan of fire on its head
const GROWER := 1012               # movement 16 of his second set: a blast that runs twice as fast
const CRIER := 1019                # movement 26: the rings of a cry that go when its second movement is over
const PAWN := 1090                 # fades within movement 19, its leave when it is defeated
const TORTOISE := 1049             # movement 27: draws back into its shell, dark and clear
const POWDER_BAG := 856            # number of a powder
const BOXED := Vector3(0.3, -0.6, 0.4)      # how a part is turned here, as Godot counts
const ELSE := Vector3(-0.2, 1.1, 0.1)       # and how a round later

var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
var wrong := 0                     # faults found
var tests := 0                     # lines
var fight: PortFight               # the one of this part
var one: PortFight.Fighter         # who sends
var by: PortFighter                # the same
var jack: PortFighter              # his target


## The tree has to stand first; then _run().
func _initialize() -> void:
	_run.call_deferred()


## All of it.
func _run() -> void:
	_thrown()
	_rolled()
	_ray()
	_touches()
	_angles()
	_staff()
	_glow()
	_fits()
	_fast()
	_ends_sooner()
	_when_hit()
	_goes_when_told()
	_cry()
	_dark()
	_in_the_hand()
	print("turned_check: %d lines, %d WRONG" % [tests, wrong])
	OS.kill(OS.get_process_id())


## One line; false counts as a fault.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = str(got) == str(should)
	tests += 1
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## Jack against this one and a wolf of his side, all standing apart and without a will. The figures are made with their pictures.
func _begin(who: int) -> void:
	if fight:
		fight.free()
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/2bc/walk.json")))
	fight = PortFight.new(data)
	root.add_child(fight)
	fight.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var s := PortState.new()
	s.party = [[1, false]]
	var order := []
	for o: int in [who, WOLF]:
		order.append({who = o, copy = 0, words = [ENEMY | PortFight.NO_SCRIPT << 16, 0, 1]})
	fight.begin(data, Mods.new("", true), PortGround.open(info), order, [1], 1, {}, true, s)
	for f in fight.fighters:
		(f.actor as PortFighter).push.weight = 0
		(f.actor as PortFighter).values.record["hp"] = 5000
		if f.id == who:
			one = f
			by = f.actor
		elif f.id == 1:
			jack = f.actor
	by.at = jack.at + Vector3(0, 0, -900)
	by.heading = 0
	by.target = jack
	fight.step()


## His movement up to this time, with a part of him held so. Nothing that is sent moves on.
func _plays(movement: int, until: int, part := "", so := BOXED) -> void:
	one.moves = maxi(one.moves, 1)                       # who has no weapon in the lists has no set of his own
	by.moves.begin(movement, 0, 0, true)
	by.moves.now = movement
	by.moves.time = -1
	fight.missiles.watch(one)
	fight.shown.watch(one)
	if part:
		_hold(part, so)
	for t in range(0, until):
		by.moves.time = t
		fight.missiles.watch(one)
		fight.shown.watch(one)
		fight.shown.step()


## Turns a part of his, or of somebody else, where it is.
func _hold(part: String, so: Vector3, who := by) -> void:
	var n := who.moves.numbered(part)
	who._is[n] = Transform3D(Basis.from_euler(so), who._is[n].origin)


## The figures of this number that are only shown.
func _shown(figure: int) -> Array:
	return fight.shown.all.filter(func(o: PortShown.One) -> bool: return int(o.row["figure"]) == figure)


## Whether something with this heading and lean is turned so.
func _is_so(heading: float, lean: Vector3, so: Basis) -> bool:
	return Basis.from_euler(Vector3(lean.x, -heading, lean.z)).is_equal_approx(so)


## What he throws flies the way the box points; the angles he gives it a pause later only turn the thing in the air.
func _thrown() -> void:
	_begin(SLIMER)
	_plays(26, 100, "DummyBox12", Vector3(0, -0.6, 0))
	var all := fight.missiles.all.filter(func(m: PortMissiles.Missile) -> bool: return m.thrown)
	var ways := {}
	var looks := {}
	for m: PortMissiles.Missile in all:
		ways[snappedf(atan2(m.speed.x, m.speed.z), 0.01)] = true
		looks[roundi(rad_to_deg(m.heading))] = true
	tell("%d things thrown, all the way the box points" % all.size(), [all.size() > 5, ways.keys()], [true, [0.6]])
	tell("and each lies in the air by its own angle from his: %s" % [looks.keys()], looks.size() > 2 and looks.keys().all(func(x: int) -> bool: return absi(x) <= 40 and x % 10 == 0), true)


## Three arrows, turned with the hand and rolled by a third each.
func _rolled() -> void:
	_begin(ARCHER)
	_plays(28, 90, "HandBox_L")
	var all := fight.missiles.all.filter(func(m: PortMissiles.Missile) -> bool: return m.figure == 4256)
	tell("three arrows as the hand is turned, rolled by 0, 120 and -120 degrees", range(all.size()).map(func(i: int) -> bool: return _is_so(all[i].heading, all[i].lean, Basis.from_euler(BOXED) * Basis(Vector3.BACK, [0, TAU / 3, -TAU / 3][i]))), [true, true, true])


## The ray goes on turning with the part, and what it is set off by does too.
func _ray() -> void:
	_begin(RAY)
	_plays(28, 12, "MorphObject")
	var m: PortMissiles.Missile = fight.missiles.all.filter(func(o: PortMissiles.Missile) -> bool: return o.figure == 4114)[0]
	var right := [_is_so(m.heading, m.lean, Basis.from_euler(BOXED))]
	for so: Vector3 in [ELSE, BOXED]:
		_hold("MorphObject", so)
		fight.missiles.step()
		right.append(_is_so(m.heading, m.lean, Basis.from_euler(so)))
		var o := Basis.from_euler(so) * Vector3(0, 7, -40)
		right.append((m.at - fight.missiles._node_of(by, "MorphObject")).distance_to(Vector3(o.x, -o.y, -o.z)) < 0.1)
	tell("the ray is turned as the part, and goes on so, 40 before it", right, [true, true, true, true, true])
	m.turns = ["", [0, 0, 0], 1, by.moves.time]
	fight.missiles.step()
	tell("from the time on at which that ends it keeps its turn", [m.turns, _is_so(m.heading, m.lean, Basis.from_euler(BOXED))], [[], true])


## Angles of its own about all three axes.
func _angles() -> void:
	_begin(TWISTER)
	by.heading = 0.5
	_plays(27, 40)
	tell("fans of wind stand on edge", _shown(4071).map(func(o: PortShown.One) -> Array: return [snappedf(o.mark.heading, 0.01), snappedf(o.mark.lean.z, 0.01)]), [[0.5, -1.57], [0.5, -1.57]])
	_begin(FIRE)
	_plays(28, 113)
	tell("a fan of fire on its head", _shown(4067).map(func(o: PortShown.One) -> float: return snappedf(o.mark.lean.x, 0.01)), [3.14])


## The ring at a staff takes the turn of the staff: once while a spell is made, in every round until 65 in an attack of Conrad's kind.
func _staff() -> void:
	for x: Array in [[CASTER, 13, 3, 4, false], [STAFF, 25, 63, 68, true]]:
		_begin(x[0])
		var n := fight.missiles._part_of(by, "MagicPoint")
		by._is[n] = Transform3D(Basis.from_euler(BOXED), by._is[n].origin)
		_plays(x[1], x[2])
		var o: PortShown.One = _shown(4055)[0]
		var right := [_is_so(o.mark.heading, o.mark.lean, Basis.from_euler(BOXED))]
		by._is[n] = Transform3D(Basis.from_euler(ELSE), by._is[n].origin)
		fight.shown.step()
		right.append(_is_so(o.mark.heading, o.mark.lean, Basis.from_euler(ELSE)))
		by.moves.time = x[3]
		by._is[n] = Transform3D(Basis.from_euler(BOXED), by._is[n].origin)
		fight.shown.step()
		right.append(_is_so(o.mark.heading, o.mark.lean, Basis.from_euler(BOXED if not x[4] else ELSE)))
		tell("%d: the ring is turned as the staff; a round later; and in the end as before" % x[0], right, [true, x[4], true])


## A glow at a part of the Ethereal Queen: turned with it, and 145 above it in the axes of the part.
func _glow() -> void:
	_begin(QUEEN)
	_plays(25, 5, "iseria_weapon")
	var o: PortShown.One = _shown(4062)[0]
	var off := Basis.from_euler(BOXED) * Vector3(0, 145, 0)
	tell("the glow is turned as her weapon and lies in its axes", [_is_so(o.mark.heading, o.mark.lean, Basis.from_euler(BOXED)), (o.mark.at - fight.missiles._node_of(by, "iseria_weapon")).distance_to(Vector3(off.x, -off.y, -off.z)) < 0.1], [true, true])


## The blasts of her great attack are as wide as the one they stand under.
func _fits() -> void:
	_begin(QUEEN)
	var wide := PortLightSize.of(jack, data)
	_plays(28, 97)
	var all := fight.missiles.all.filter(func(m: PortMissiles.Missile) -> bool: return m.figure == 4129)
	tell("the blast under him is as large as he is: %.2f" % wide, all.map(func(m: PortMissiles.Missile) -> bool: return m.large.is_equal_approx(Vector3.ONE * wide)), [true])


## The blast of movement 16 runs twice as fast as the same one of movement 25.
func _fast() -> void:
	_begin(GROWER)
	one.moves = 2
	var times := []
	for movement: int in [16, 25]:
		_plays(movement, 3)
		var m: PortMissiles.Missile = fight.missiles.all.filter(func(o: PortMissiles.Missile) -> bool: return o.figure == 4078)[-1]
		m.waits = 0
		for i in 3:
			fight.missiles.step()
		times.append([m.time, m.mark._moves.speed])
	tell("the blast after three rounds", times, [[12.0, 2.0], [6.0, 1.0]])


## Way, turn, touch: whoever only stands where the ray points now is met in the same round (Mover_Update, Turner_Update, then MissileTouch_Update).
func _touches() -> void:
	_begin(RAY)
	_plays(28, 60, "MorphObject")
	var m: PortMissiles.Missile = fight.missiles.all.filter(func(o: PortMissiles.Missile) -> bool: return o.figure == 4114)[0]
	m.target = jack
	m.time = 40                                          # its shapes strike from 23 on
	var now := Vector3(BOXED.x, 1.4, 0)                  # the ray is swung round by this much
	var asks := func(so: Vector3) -> bool:               # would it meet Jack if it were turned so, from where it is then?
		_hold("MorphObject", now)
		m.at = fight.missiles._stay_place(m)
		fight.missiles._face(m, [-so.y, Vector3(so.x, 0, so.z)])
		return fight.missiles._meets(m, jack)
	var stood := false
	var body := jack._is.duplicate()                     # his parts as they lie in the room; they have to be moved with him
	var home := jack.at
	for far in range(100, 1500, 50):
		for up in range(-600, 601, 50):
			for turn in 24:
				jack.at = by.at + Vector3(sin(TAU * turn / 24) * far, up, cos(TAU * turn / 24) * far)
				var by_much := jack.at - home
				for n in body.size():
					jack._is[n] = body[n].translated(Vector3(by_much.x, -by_much.y, -by_much.z) * 0.01)
				if asks.call(now) and not asks.call(BOXED):
					stood = true
					break
			if stood:
				break
		if stood:
			break
	_hold("MorphObject", BOXED)
	fight.missiles._face(m, fight.missiles._turn_of(by, m.turns))
	m.struck.clear()
	if not PortFight.picture():
		PortFighter.clock += 1
	_hold("MorphObject", now)
	fight.missiles.step(1)
	tell("Jack stands only where the ray points from now on; he is struck in this round", [stood, m.struck.has(jack)], [true, true])


## The blast of movement 24 is over after 30 pictures, though its movement has 100; that of movement 25 is not.
func _ends_sooner() -> void:
	_begin(GROWER)
	one.moves = 2
	var lasts := []
	for movement: int in [24, 25]:
		_plays(movement, 3)
		var m: PortMissiles.Missile = fight.missiles.all.filter(func(o: PortMissiles.Missile) -> bool: return o.figure == 4078)[-1]
		m.waits = 0
		var rounds := 0
		while m.state == PortMissiles.FLIES and rounds < 90:
			PortFighter.clock += 1
			fight.missiles.step(1)
			rounds += 1
		lasts.append(rounds)
		fight.missiles._remove(m)
	tell("rounds of the blast: %s" % [lasts], [absi(lasts[0] - 30) <= 2, lasts[1] == 90], [true, true])


## His flinch and his fall send the blast as well: it is in the script beside those movements. An attack that ends in this round because he was hit sends nothing more.
func _when_hit() -> void:
	_begin(GROWER)
	one.moves = 2
	var got := []
	for x: Array in [[PortFighter.FLINCHES, 24, []], [PortFighter.FALLS, 16, []], [PortFighter.FLINCHES, 25, [24, 6.0]]]:
		by.hurt = x[0]
		by._comes = x[2]
		var before := fight.missiles.sent
		_plays(x[1], 3)
		got.append(fight.missiles.sent - before)
	by.hurt = PortFighter.WELL
	by._comes = []
	tell("blasts from a flinch, a fall, an attack that is broken off", got, [1, 1, 0])


## Figures whose scripts have orders behind their beginning. The whirl and the shaking ask for no hits: they last as long as their movements and waits, struck somebody or not. Arrow and javelin end at the hit,
## and the ball that drains turns back at once, though both have more to do after it.
func _goes_when_told() -> void:
	_begin(ARCHER)
	var lasts := []
	for x: Array in [[4088, 1], [4088, 2], [4088, 3], [4088, 4], [4136, 1]]:
		for hits: int in [0, 1]:
			var m := fight.missiles.send(by, {figure = x[0], t = 0, angles = [0, 0, 0], blow = 0, add = 0, script = x[1], solid = 0})
			var should := 0.0
			for a: Array in m.acts:
				should += float(m.lengths[int(a[0])]) if a[1] < 0 else float(a[1])
			var rounds := 0
			while m.state == PortMissiles.FLIES and rounds < 400:
				PortFighter.clock += 1
				fight.missiles.step(1)
				rounds += 1
				if rounds == 5:
					m.landed = hits
			lasts.append(absf(rounds - should) <= 4)
			if absf(rounds - should) > 4:
				print("   %s, hits %d: %d rounds, its script says %.0f" % [x, hits, rounds, should])
			fight.missiles._remove(m)
	tell("whirl and shaking, without and with a hit: as long as the script says", lasts, [true, true, true, true, true, true, true, true, true, true])
	var ends := []
	for figure: int in [4019, 4041, 4134]:
		var m := fight.missiles.send(by, {figure = figure, t = 0, angles = [0, 0, 0], blow = 0, add = 0, script = 1, solid = 0})
		var rounds := 0
		while (rounds < 4 or m.act < m.flies_at) and rounds < 100:
			PortFighter.clock += 1
			fight.missiles.step(1)
			rounds += 1
		m.landed = 1
		for i in 3:
			PortFighter.clock += 1
			fight.missiles.step(1)
		ends.append([m.state == PortMissiles.ENDS, m.back != null])
		fight.missiles._remove(m)
	tell("a hit: the arrow ends, the javelin ends, the ball turns back", ends, [[true, false], [true, false], [false, true]])
	var noise: Array = PortFightShow._orders_in(PackedInt64Array(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/moves/1127_3_1.json")))["21"]))
	tell("the noise of movement 21 of 1127 is due when it begins", noise[0][0] < 0, true)


## The rings of the cry begin their second movement at 20 and go when that is over; who holds somebody goes on with his own, which is left just before its end here.
func _cry() -> void:
	_begin(CRIER)
	_plays(26, 21)
	var before := _shown(4079).size()
	var rounds := 21
	while rounds < 200 and _shown(4079):
		by.moves.time = minf(rounds, by.moves.moves[26].length - 1)
		fight.shown.watch(one)
		fight.shown.step()
		rounds += 1
	tell("the rings of the cry are there, and gone in round %d" % rounds, [before, rounds < 60], [1, true])


## Who grows dark as he fades: the pawn that is defeated, up to the end of its leave, and the tortoise in its shell.
func _dark() -> void:
	for x: Array in [[PAWN, 19, 40, 30], [TORTOISE, 27, 75, 10]]:
		_begin(x[0])
		if x[1] == PortFighter.DEFEAT:
			by.die()
		else:
			by.stop()
			by._strike(x[1] - 25, 0)
		var got := []
		for i in 400:
			fight.step()                                 # without a scene beside it the fight lets the colours go on
			if by.moves.now == x[1] and by.shown and by.moves.time in [float(x[2] - 1), float(x[2] + x[3] / 2)]:
				got.append([snappedf(by.clear, 0.01), snappedf(by.light().x, 0.01)])
			if got.size() == 2:
				break
		tell("%d, movement %d: how solid and how bright before and half way" % [x[0], x[1]], got, [[1.0, 1.0], [0.5, 0.5]])


## A powder he uses on himself lies as his hand does, once; the Flee Ball turns with it.
func _in_the_hand() -> void:
	_begin(WOLF)
	_hold(PortThingShow.HAND, BOXED, jack)
	for number: int in [POWDER_BAG, PortThingShow.FLEE_BALL]:
		var before := fight.missiles.all.size()
		PortThingShow.open(fight, jack, jack, number, false)
		if fight.missiles.all.size() == before:
			tell("%d: a figure" % number, false, true)
			continue
		var m: PortMissiles.Missile = fight.missiles.all[-1]
		var right := [_is_so(m.heading, m.lean, Basis.from_euler(BOXED))]
		_hold(PortThingShow.HAND, ELSE, jack)
		fight.missiles.step(1)
		right.append(_is_so(m.heading, m.lean, Basis.from_euler(ELSE)))
		tell("%d: turned as the hand; and a round later" % number, right, [true, number == PortThingShow.FLEE_BALL])
		_hold(PortThingShow.HAND, BOXED, jack)
