extends SceneTree
## Rules of fights that are read out of the original, one by one, in a real room without figures:  -s port/fight_rules_check.gd
## What the whole fight is told at its beginning, whoever leads, stealing, how fast one walks, blows on somebody who has no HP left, the leave some creatures take, landing and bouncing, what may break off what, paralysis.

const GOBLIN := 1020               # an enemy who can do all that people can
const SOLDIER_WITH_GAUGE := 1153     # one of the 25 records with a point in the gauge
const BIG := 1089                  # his body reaches far from where he stands
const POWDER := 856                # things a thief may take,
const RECORD := 723
const LEFTOVER := 673              # and one he may not: it is only usable outside of fights
const CELL := 1146                 # one that cannot fall and has a movement for its defeat
const BODY := {"kind": 1, "x": 0.0, "z": 0.0, "radius": 40.0, "high": 170.0}      # his shape for the marks on the ground


## Attacks that touch one person wherever he stands.
class Reaches:
	extends PortBlows
	var whom: PortFighter          # that one

	## As in blows.gd, but the two parts lie before each other already.
	func meets(_who: PortActor, _bit: int, other: PortFighter) -> Array:
		return [Transform3D(), Transform3D(Basis(), Vector3(0, 0, -1))] if other == whom else []


var data := ProjectSettings.globalize_path("res://").path_join("../data")  # folder of the converted data
var wrong := 0  # how many tests failed


## Begins; the rest has to wait for the tree.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## Jack, a companion and enemies who do nothing by themselves; an enemy as [who, figure, things worn] has the movements of that figure. surprise: they are caught from behind; state: what is known before, null = a new game.
func _fight(foes: Array = [GOBLIN], surprise := false, state: PortState = null) -> PortFight:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var order := [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0], worn = [81, 584, 586, 339]}, {who = 2, copy = 0, words = [PortFight.JACKS_PLACES + 1, 20, 0]}]      # a weapon first
	for i in foes.size():
		var foe: Array = foes[i] if foes[i] is Array else [foes[i], 0]
		order.append({who = foe[0], copy = i, words = [1 + i | PortFight.NO_SCRIPT << 16, foe[1] << 16, 1]})
		if foe.size() > 2:
			order[-1].worn = foe[2]
	var s := state if state else PortState.new()
	f.surprise = surprise
	s.party = [[1, false], [2, false]]
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, [1, 2], 1, {}, false, s)
	for o in f.fighters:
		(o.actor as PortFighter).brain = null
	return f


## The fighter with this number.
func _one(f: PortFight, who: int) -> PortFighter:
	for o in f.fighters:
		if o.id == who:
			return o.actor as PortFighter
	return null


## [hit, attack]: a blow of his that hurts and cannot miss, with these bits beside.
func _blow_of(me: PortFighter, bits := 0) -> Array:
	for a: Dictionary in me.blows.attacks.values():
		for h: Dictionary in a.get("hits", []):
			if int(h["damage"]) > 0:
				var hit := h.duplicate(true)
				hit["bits"] = PortHarm.SURE | bits
				hit["effects"] = []
				return [hit, a]
	return []


## Battle script points and directions.
func _script_points() -> void:
	var old_point := PortBrain.point
	var old_result: Variant = PortBrain.r[0]
	var b := PortBrain.new()
	b.me = PortFighter.new()
	b.ground = PortGround.new()
	b.ground.spots = {"0": [90, 0, 0, 0], "2": [20, 0, 30, 0]}
	b._data.resize(20)
	b._data.encode_float(0, -12.5)
	b._data.encode_float(4, 1.5)
	b._data.encode_float(8, 9.0)
	b._do(0x1008, 63, 0, 20)
	b._do(0x100a, 3, 0, 20)
	var absolute := float(PortBrain.r[0])
	b._data.encode_s32(0, 0)
	b._do(0x2002, 0x17d, 0, 20)
	var free: Vector3 = b.me._goes.get("place", Vector3.ZERO)
	b._data.encode_s32(12, 2)
	b._do(0x2002, 0x17d, 0, 20)
	var marker: Vector3 = b.me._goes.place
	b._data.encode_s32(12, 3)
	b._do(0x2002, 0x17d, 0, 20)
	var missing := b.fault
	b.fault = false
	b._data.encode_s32(0, -2)
	b.me.at = Vector3(2, 4, 6)
	b._data.encode_float(4, 10)
	b._data.encode_float(8, 90)
	b._do(0x2013, 61, 0, 20)
	b.guards = true
	b._do(0x2010, 0, 0, 20)
	var result := [absolute, free, marker, missing, PortBrain.point.round(), PortBrain.r[0]]
	tell("script point, marker, missing marker, world offset and guard", result, [12.5, Vector3(-12.5, 1.5, 9), Vector3(20, 0, 30), true, Vector3(12, 4, 6), 1])
	var foe := PortFighter.new()
	foe.id = 88
	foe.at = b.me.at + Vector3.LEFT
	b.all.append(foe)
	b._data.encode_s32(0, 88)
	var old_second: Variant = PortBrain.r[1]
	b.me.heading = 0
	b._do(0x201c, 1, 0, 20)
	tell("direction wraps west", roundi(PortBrain.r[0]), 270)
	b._do(0x201e, 1, 0, 20)
	tell("back to target", [roundi(PortBrain.r[0]), roundi(PortBrain.r[1])], [90, -90])
	for pair: Array in [[0, 180, 180], [180, 0, -180], [350, 10, 20]]:
		b._data.encode_s32(0, pair[0])
		b._data.encode_s32(4, pair[1])
		b._do(0x100b, 5, 0, 20)
		tell("signed turn %s" % [pair], roundi(PortBrain.r[1]), pair[2])
	PortBrain.r[1] = old_second
	PortBrain.r[0] = old_result
	PortBrain.point = old_point


func _missile_lengths() -> void:
	var one := PortShapeTree.of_figure("user://shape_one", 77777, [["left", 1, 1, 2, 2, 2, 0, 0, 0]])
	var two := PortShapeTree.of_figure("user://shape_two", 77777, [["right", 1, 1, 2, 2, 2, 0, 0, 0]])
	tell("missile parts follow the active folder", [one[1].name, two[1].name], ["left", "right"])
	var actor_one := PortShapeTree.of_person("user://shape_one", 77, 77, [["arm", 1, 1, 2, 2, 2, 0, 0, 0]])
	var actor_two := PortShapeTree.of_person("user://shape_two", 77, 77, [["leg", 1, 1, 2, 2, 2, 0, 0, 0]])
	tell("fighter parts follow the active folder", [actor_one[1].name, actor_two[1].name], ["arm", "leg"])
	var missiles := PortMissiles.new()
	var original := Mods.content
	Mods.content = preload("res://content_mods.gd").new()
	var motion := PortMoves.new()
	motion.sets[0] = "test"
	motion.now = 1
	Mods.content.layers["user://test_lengths/moves_numbers.json"] = [["test", {"test": {"1": {"node": ["line", 0, 0, [[0, 9]]]}}}]]
	tell("script movement values follow data", [roundi(motion.held("user://test_lengths", "node")), motion.held("user://other_lengths", "node")], [9, 0.0])
	missiles._folder = "user://test_lengths"
	Mods.content.layers["user://test_lengths/moves/test.json"] = [["base", {"1": {"length": 7}, "2": {"length": 4}}]]
	Mods.content.layers["user://test_lengths/moves/test_5_1.json"] = [["extra", {"1": {"length": 19}}]]
	var first := missiles._lengths_of("test")
	missiles._folder = "user://other_lengths"
	var second := missiles._lengths_of("test")
	Mods.content = original
	missiles.free()
	tell("missile lengths respect overrides and data folder", [first.get(1, -1), first.get(2, -1), second.is_empty()], [19.0, 4.0, true])


func _auto_aim() -> void:
	var f := PortFight.new(data)
	var p := PortPlayed.new()
	p._fight = f
	f.played = p
	f.led = PortFight.Fighter.new()
	var caster := PortFighter.new()
	caster.moves = PortMoves.new()
	f.led.actor = caster
	var ally := PortFight.Fighter.new()
	ally.actor = PortFighter.new()
	var foe := PortFighter.new()
	caster.shown = true
	ally.actor.shown = true
	foe.shown = true
	caster.target = ally.actor
	p._aim = [caster, foe, ally, 0.0]
	p.auto = true
	for i in 500:
		p.step()
	var stale := p.helps(caster) != null

	tell("support target expires during auto battle", [stale, caster.target == foe], [false, true])
	p._aim = [caster, foe, ally, 0.0]
	var next := PortFighter.new()
	caster.target = next
	p.step()
	tell("new AI target survives old support aim", [p.helps(caster) == null, caster.target == next], [true, true])
	f.free()


func _go() -> void:
	await process_frame
	_auto_aim()
	_missile_lengths()
	_script_points()
	var donor := PortPlayed._orders_file(data, "1083_3_1")
	tell("directly borrowed attack has orders before donor search", donor.has("25") and not PortBlows._orders(PackedInt64Array(donor["25"])).is_empty(), true)
	tell("other data has no borrowed attack", PortPlayed._orders_file("user://absent_donor", "1083_3_1").is_empty(), true)
	PortHarm.luck = func() -> float: return 1.0
	tell("inclusive engine endpoint stays inside the list", [PortHarm.dice(0), PortHarm.dice(1), PortHarm.dice(5), PortHarm.dice(100)], [0, 0, 4, 99])
	PortHarm.luck = func() -> float: return 0.5
	_scene_hp()
	_watch_ailments()
	_watch_departures()
	_passes()
	_lead_handed()
	_gauge()
	_surprised()
	_steals()
	_pace()
	_beaten()
	_combo()
	_leave()
	_bounce()
	_breaks_off()
	_paralysed()
	_halts()
	_shots()
	_tails()
	_round_the_fallen()
	_leaps()
	_as_high_as_thrown()
	_hovers()
	_once()
	_goes_on_striking()
	_by_level()
	_like_a_cloud()
	_commands_end()
	_link_abilities()
	_stops_without_luck()
	_forgets_orders()
	_floats()
	_hits_in_a_row()
	_saved_by_luck()
	_marks_the_order()
	_face_on_ice()
	_grows_stiff()
	_first_gauge()
	_backs_away_from_the_body()
	_spell_waits_in_ice()
	_camera_glides()
	_glide_leaves_control()
	_keeps_aim_while_dodging()
	_runs_on()
	_last_hit_counts()
	_drops_the_attack()
	_keeps_his_way()
	_nothing_behind_a_volty_blow()
	print("fight_rules_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Fighter_SetUntouchable: blows meet who falls only at first, and pass through him from the time his movement says until he stands. Whom a script has thrown down is met while he falls and lies.
func _passes() -> void:
	var f := _fight()
	var me := _one(f, 1)
	var foe := _one(f, GOBLIN)
	for i in 5:
		f.step()
	var meets := func() -> bool:                         # a blow of Jack's that stands right in him
		if not PortFight.picture():
			f.step()
		var before := foe.news.size()
		var was := [foe.values.record["hp"], foe.hurt, foe.moves.now, foe.moves.time, foe._hold, foe._comes, foe.passes]
		var at := me.at
		me.at = foe.at + Vector3(sin(foe.heading), 0, cos(foe.heading)) * 60
		me.heading = atan2(foe.at.x - me.at.x, foe.at.z - me.at.z)
		me.note(true)
		me.striking = true
		me.moves.now = PortBlows.FIRST
		me.blow = 0
		me._struck.clear()
		me.blows.size = 400
		me.strike_all([foe])
		me.striking = false
		me.moves.now = PortFighter.STAND
		me.blow = PortFighter.NONE
		me.at = at
		if foe.news.size() == before:
			return false
		foe.values.record["hp"] = was[0]
		foe.defeated = false
		foe.hurt = was[1]
		foe.moves.now = was[2]
		foe.moves.time = was[3]
		foe._hold = was[4]
		foe._comes = was[5]
		foe.passes = was[6]
		return true
	var blow := _blow_of(me, PortHarm.DOWN)
	blow[0]["damage"] = 1
	for thrown: bool in [false, true]:
		if thrown:
			foe.throw_down(true)
		else:
			foe.take(me, blow[0], blow[1])
		var seen := {}                                   # movement -> [met at first, met at last]
		var starts := -1.0                               # when he can no longer be met while he falls
		for i in 600:
			f.step()
			if foe.hurt == PortFighter.WELL:
				break
			var state := foe.hurt
			var met: bool = not foe.passed_through()
			if state == PortFighter.FALLS and not met and starts < 0:
				starts = foe.moves.time
			if not seen.has(state):
				seen[state] = [met, met]
			seen[state][1] = met
		print("    ", seen, " from ", starts)
		tell("thrown down by a script: met when he begins and ends to fall, lie, rise" if thrown else "struck down: the same", [seen.get(PortFighter.FALLS), seen.get(PortFighter.LIES), seen.get(PortFighter.RISES)],
			[[true, true], [true, true], [false, false]] if thrown else [[true, false], [false, false], [false, false]])
		tell("standing he is met again", meets.call(), true)
		foe._be_well(0)
	foe.take(me, blow[0], blow[1])
	while foe.hurt != PortFighter.LIES:
		f.step()
	tell("a real blow at him while he lies", meets.call(), false)
	f.free()


## EndByRule_Test asks the fighter the player leads: when the lead goes to a companion, what was noted goes along, and what happens to him counts.
func _lead_handed() -> void:
	var led := func(rule: Array) -> Array:
		var f := _fight()
		f.played = PortPlayed.open(f, f._state, data)
		f.end = PortFightEnd.new([[12, 0], [0, 0], rule])
		f.step()
		f.played.hand(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0])
		return [f, _one(f, 1), _one(f, 2)]
	var x: Array = led.call([37, 0])
	var before: int = x[0].end.step(x[0])
	x[1].at = x[2].at + Vector3(0, 0, 200)
	var foe := _one(x[0], GOBLIN)
	foe.target = x[2]
	PortBlast.open(data, foe, 1)
	tell("rule 37, a companion leads: before a volty attack on him, and behind it", [before, x[0].end.step(x[0])], [0, PortFightEnd.THIRD + 37])
	x[0].free()
	x = led.call([37, 0])
	for a: PortFighter in [x[1], x[2]]:
		a.values.record["hp"] = 0
		a.defeated = true
		a.gone = true
	tell("nobody is left to lead: the fight ends by its rule, not by game over", x[0].end.step(x[0]), PortFightEnd.THIRD + 37)
	x[0].free()
	x = led.call([22, 60])
	for i in 70:
		x[0].end.step(x[0])
	tell("a rule with a time ends by it", x[0].end.step(x[0]), PortFightEnd.THIRD + 22)
	x[0].free()


## ActorValue_VoltyPercent: a script sets the gauge somebody begins with, 0 to 100.
func _gauge() -> void:
	var s := PortState.new()
	var seen := []
	for x: int in [80, 250, -5]:
		PortRecords.set_value(s, data, 2, 0x3f, x)
		seen.append(PortRecords.value(s, data, 2, 0x3f))
	tell("gauge set to 80, 250, -5", seen, [80, 100, 0])
	var people := PortPeople.new()
	people.state = s
	people.data = data
	people.set_value(2, 0x3f, 80)
	tell("the same by an order of a scene", people.value(2, 0x3f), 80)
	people.free()
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0]}, {who = 2, copy = 0, words = [160 | PortFight.NO_SCRIPT << 16, 20, 1]}], [1], 1, {}, false, s)
	tell("and as an enemy he begins with it", _one(f, 2).volty.now(), 80)
	f.free()


## Fighter_BodyStart, Figure_FirstPicture, Fight_SetUpParty: caught from behind, everybody on Jack's side begins confused, if it can take hold.
func _surprised() -> void:
	var ill := func(f: PortFight) -> Array: return f.fighters.map(func(o: PortFight.Fighter) -> int: return (o.actor as PortFighter).effects.ailment)
	var f := _fight()
	var ways := [_one(f, 1).heading, _one(f, 2).heading]
	tell("no surprise: ailments of Jack, companion, enemy", ill.call(f), [0, 0, 0])
	f.free()
	PortHarm.luck = func() -> float: return 0.3
	var s := PortState.new()
	PortRecords.of(s, data, 2)["ailment"] = PortEffects.POISONED
	f = _fight([GOBLIN], true, s)
	tell("a surprise: both are confused, also instead of another ailment", ill.call(f), [PortEffects.CONFUSED, PortEffects.CONFUSED, 0])
	tell("the companion looks anywhere, Jack as always", [is_equal_approx(_one(f, 1).heading, ways[0]), is_equal_approx(_one(f, 2).heading, TAU * 0.3)], [true, true])
	tell("for as long as confusion lasts", _one(f, 1).effects.left, PortEffects.LENGTH[PortEffects.CONFUSED])
	f.free()
	s = PortState.new()                                  # an ability that calls surprises off with 100 percent
	var known: Dictionary = PortEffects._abilities
	PortEffects._abilities = known.merged({"250": [PortFight.NO_SURPRISE, 100, 100, 100, 100, 100]})
	PortRecords.of(s, data, 2).merge({ability = 250, ability_level = 1}, true)
	f = _fight([GOBLIN], true, s)
	tell("effect 115 of a companion calls it off for all", [ill.call(f), f.surprise], [[0, 0, 0], false])
	f.free()
	PortEffects._abilities = known
	PortHarm.luck = func() -> float: return 0.5


## Effect_Start, case 21: who steals from whom, what, and how often.
func _steals() -> void:
	var s := PortState.new()
	var story := 1                                       # belongs to the story
	var can_be := POWDER
	s.things[1] = {story: 1, can_be: 2}
	var f := _fight([GOBLIN], false, s)
	var me := _one(f, 1)
	var friend := _one(f, 2)
	var foe := _one(f, GOBLIN)
	var steal := [PortEffects.FROM_STRIKER << 12 | 21, 0, 9.0]      # so strong that it always works
	friend.effects.start(steal, foe)
	tell("from a companion nothing is stolen", s.things[1], {story: 1, can_be: 2})
	me.effects.start([steal[0], 0, 0.0], foe)
	tell("too weak: nothing", s.things[1], {story: 1, can_be: 2})
	for i in 3:
		me.effects.start(steal, foe)
	tell("from Jack all that can be, piece by piece, never what belongs to the story", [s.things[1], me.stolen], [{story: 1}, [can_be, can_be]])
	s.things[1] = {POWDER: 1, RECORD: 1}
	for i in 2:
		me.effects.start(steal, foe)
	tell("powders and records can be stolen, too", s.things[1], {})
	s.things[1] = {LEFTOVER: 1}
	me.effects.start(steal, foe)
	tell("what is only usable outside of fights cannot", s.things[1], {LEFTOVER: 1})
	me.stolen.clear()
	s.things[1] = {can_be: 1}
	var blow := _blow_of(foe)
	blow[0]["effects"] = [steal]
	me.take(foe, blow[0], blow[1])
	tell("by a real blow, and told for the spark", [s.things[1], me.news[-1].get("stolen")], [{}, true])
	s.things[1] = {can_be: 1}
	me.effects._own[PortTheft.PROTECTS] = 100.0
	me.effects.start(steal, foe)
	tell("effect 75 protects", s.things[1], {can_be: 1})
	me.effects._own.erase(PortTheft.PROTECTS)
	s.worn[1] = {can_be: 1}
	me.effects.start(steal, foe)
	tell("what is in use stays", s.things[1], {can_be: 1})
	s.worn[1] = {}
	s.things[1] = {}
	foe.values.record["leaves"] = [[can_be, 1, 2.0]]
	foe.values.record["leaves_chance"] = 100
	foe.has_along = can_be  # Match the replacement creature loot in this fixture.
	var r := PortRewards.new(s, data)
	for i in 2:
		foe.effects.start(steal, friend)
	tell("a companion takes what the enemy has, once", [s.things[1], friend.stolen, foe.robbed], [{can_be: 1}, [can_be], true])
	foe.defeated = true
	foe.gone = true
	r.collect(f)
	tell("and then it leaves nothing by chance", r.things, [])
	f.free()


## Motion_Walk: effect 57 counts at once, instead of the leader's fifth, up to 50 percent, and ends with its time.
func _pace() -> void:
	var f := _fight()
	var me := _one(f, 1)
	var friend := _one(f, 2)
	var from := me.at
	var goes := func(rounds: int) -> float:              # cm he comes in so many rounds, from the same place
		me.at = from
		me._find_ground()
		for i in rounds:
			f.stick = Vector2(0, 1)
			f.step()
		return Vector2(me.at.x - from.x, me.at.z - from.z).length()
	goes.call(30)
	var usual: float = goes.call(20)
	tell("times the usual speed: leader, companion", [me.walk_pace(), friend.walk_pace()], [1.2, 1.0])
	var quick := [57 | PortEffects.COMMAND << 12, 60 << 16 | 50, 0]
	me.effects.start(quick)
	friend.effects.start(quick)
	tell("with Fast Speed", [me.walk_pace(), friend.walk_pace()], [1.5, 1.5])
	goes.call(4)
	tell("he goes a quarter farther in the same time", snappedf(float(goes.call(20)) / usual, 0.05), 1.25)
	me.effects._own[57] = 30.0                           # shoes
	tell("with shoes for 30 percent as well: 50 at most", me.walk_pace(), 1.5)
	goes.call(40)
	tell("when its time is over", [me.walk_pace(), friend.walk_pace()], [1.3, 1.0])
	f.free()


## Fighter_TakeHit and Fighter_LoseHp: who has no HP left is struck like anybody, but loses nothing, is not defeated twice and pays once. His end is not put off by it.
func _beaten() -> void:
	var f := _fight([GOBLIN, GOBLIN])
	var me := _one(f, 1)
	var friend := _one(f, 2)
	var foe := _one(f, GOBLIN)
	var likes := int(PortRecords.of(f._state, data, 2)["affection"])
	me.values.weapon = f.data.thing(81)
	for i in 5:
		f.step()
	var r := PortRewards.new(f._state, data)
	var blow := _blow_of(me, PortHarm.DOWN)
	for a: PortFighter in [foe, friend]:
		a.values.record["hp"] = 1
		a.take(me, blow[0], blow[1])
		r.collect(f)
	var once := r.practice.duplicate()
	tell("defeated", [foe.defeated, foe.hurt, foe.taken["kind"]], [true, PortFighter.FALLS, 4])
	var news := foe.news.size()
	var rounds := 0
	while foe.hurt != PortFighter.LIES and rounds < 300:
		f.step()
		rounds += 1
	for a: PortFighter in [foe, friend]:                 # as by one of the few blows that meet also who lies
		a.take(friend if a == foe else me, blow[0], blow[1])
		r.collect(f)
	tell("struck again while he lies: numbers, HP, falls anew", [foe.news.size() - news, foe.news[-1].damage > 0, foe.values.record["hp"], foe.hurt, foe.taken["kind"]], [1, true, 0, PortFighter.FALLS, 4])
	tell("no second practice, and no reward as long as he is there", [r.practice, r.dagols, r.experience], [once, 0, 0])
	tell("and he was beaten by the first", foe.beaten_by == me, true)
	tell("25 less friendship, once", int(f._state.records[2]["affection"]) - likes, -25)
	rounds = 0
	while not foe.gone and rounds < 400:
		f.step()
		r.collect(f)
		rounds += 1
	tell("he fades 10 and 30 rounds after he first lay", [foe.gone, foe.shown, absi(rounds - 40) <= 2], [true, false, true])
	r.collect(f)
	var pays := f.data.record(GOBLIN)
	tell("and now he has paid, once", [r.dagols, r.experience], [int(pays["dagols"]), int(pays["experience"])])
	f.free()


## A whole combo at somebody with one HP: the blows behind the first meet him only as long as anybody who falls.
func _combo() -> void:
	var f := _fight()
	var me := _one(f, 1)
	var foe := _one(f, GOBLIN)
	_one(f, 2).shown = false
	me.blows.combo = [0, 1, 2]
	me.heading = PI
	me.wish_heading = PI
	foe.push.weight = 0.0                                # he stays where he is
	foe.values.record["hp"] = 1
	for i in 5:
		f.step()
	me.at = foe.at + Vector3(0, 0, 110)
	me.target = foe
	var wrong_ones := 0                                   # blows that met him though his fall lets them pass
	var blows := 0
	for i in 240:
		f.strike = i % 8 == 0
		var had := foe.news.size()
		var lets_pass := foe.passed_through()
		f.step()
		blows = maxi(blows, me.made)
		wrong_ones += foe.news.size() - had if lets_pass else 0
	tell("defeated by the first blow; the combo goes on, and passes through him once his fall says so", [foe.defeated, blows > 1, wrong_ones], [true, true, 0])
	f.free()


## Motion_Defeated: movement 19 instead of fall, last words and fading; nothing breaks it off, and with it he is gone.
func _leave() -> void:
	for poison: bool in [false, true]:
		var f := _fight([CELL])
		var me := _one(f, 1)
		var foe := _one(f, CELL)
		for i in 5:
			f.step()
		foe.values.record["hp"] = 1
		var blow := _blow_of(me, PortHarm.DOWN)
		if poison:
			foe.effects._hurts(5)
		else:
			foe.take(me, blow[0], blow[1])
		f.step()
		tell("%s: movement and state" % ("poison" if poison else "the last blow"), [foe.moves.now, foe.state(), foe.shown], [PortFighter.DEFEAT, 12, true])
		foe.take(me, blow[0], blow[1])
		var rounds := 1
		while foe.shown and rounds < 400 and foe.moves.now == PortFighter.DEFEAT and foe.clear == 1:
			f.step()
			rounds += 1
		tell("whole until it is over, then gone at once", [foe.gone, foe.shown, absi(rounds - int(foe.moves.moves[PortFighter.DEFEAT].length) - 5) <= 2, f.won()], [true, false, true, true])
		f.free()


## Throw_Update and Steps_Update: a cloud and a thud where he comes down and bounces, and again where he comes to rest; none more while the fight stands still.
func _bounce() -> void:
	var f := _fight()
	var foe := _one(f, 2)
	for i in 5:
		f.step()
	var tread := PortTread.new()
	root.add_child(tread)
	tread.open(data, Mods.new(data.path_join("../mods"), false), null)
	foe.push.prepare(200, PI / 4, 0)
	foe._be_hurt(PortHarm.FALLS, 0, 0, false)
	var thuds := func() -> int: return tread.made.get("noise %d" % (PortTread.THUD + 1), 0)
	var told := []
	var bounced := 0
	for i in 200:
		var was := foe.push.state
		f.step()
		tread.body(foe, foe.ground, BODY, false)
		tread.body(foe, foe.ground, BODY, false)         # as when nothing goes on for a round
		if was == PortThrow.FALLS and foe.push.state == PortThrow.BOUNCES:
			bounced = i
			told.append(thuds.call())
	told.append(thuds.call())
	print("    movement: %s, %s" % [foe.moves.now, foe.blows.orders.get(PortFighter.FALL)])
	tell("he bounced; thuds then, and in all", [bounced > 0, told], [true, [1, 2]])
	tread.free()
	f.free()


## Motion_MayBegin: what may break off what.
func _breaks_off() -> void:
	var f := _fight()
	var foe := _one(f, 2)      # he has all these movements
	for i in 5:
		f.step()
	var tries := func(now: int, act: int, spell := PortSpell.NONE, miracle := false) -> int:
		foe.hurt = now
		foe._comes = []
		foe.hits = [[0, 0.0], [0, 0.0], [0, 0.0]]
		foe.spell.state = spell
		foe.spell.miracle = miracle
		foe._be_hurt(act, 0, 0, false)
		return foe.hurt
	tell("getting up: a fall, a flinch, fire", [PortHarm.FALLS, PortHarm.FLINCHES, PortHarm.BURNT].map(func(act: int) -> int: return tries.call(PortFighter.RISES, act)), [PortFighter.FALLS, PortFighter.FLINCHES, PortFighter.SMARTS])
	tell("lying: a flinch, fire", [PortHarm.FLINCHES, PortHarm.BURNT].map(func(act: int) -> int: return tries.call(PortFighter.LIES, act)), [PortFighter.LIES, PortFighter.LIES])
	tell("fire: with a broken guard, flinching", [PortFighter.STAGGERS, PortFighter.FLINCHES].map(func(now: int) -> int: return tries.call(now, PortHarm.BURNT)), [PortFighter.SMARTS, PortFighter.FLINCHES])
	tell("fire while a big spell is prepared: he goes on with it", [tries.call(PortFighter.WELL, PortHarm.BURNT, PortSpell.COUNTS), foe.spell.state], [PortFighter.WELL, PortSpell.COUNTS])
	tell("a flinch breaks it off", [tries.call(PortFighter.WELL, PortHarm.FLINCHES, PortSpell.COUNTS), foe.spell.state], [PortFighter.FLINCHES, PortSpell.NONE])
	tell("and fire a miracle", [tries.call(PortFighter.WELL, PortHarm.BURNT, PortSpell.COUNTS, true), foe.spell.state], [PortFighter.SMARTS, PortSpell.NONE])
	f.free()


## Motion_SpeedOf: the paralysed get up at half the speed, but fall as fast as anybody.
func _paralysed() -> void:
	var took := []
	for ill: int in [0, PortEffects.PARALYZED]:
		var f := _fight()
		var foe := _one(f, GOBLIN)
		for i in 5:
			f.step()
		foe.effects.ailment = ill
		foe.effects.left = INF
		foe.push.prepare(0.01, PI / 4, 0)
		foe._be_hurt(PortHarm.FALLS, 0, 0, false)
		var in_state := {}
		for i in 600:
			f.step()
			in_state[foe.hurt] = in_state.get(foe.hurt, 0) + 1
			if foe.hurt == PortFighter.WELL:
				break
		took.append([in_state.get(PortFighter.FALLS, 0), in_state.get(PortFighter.RISES, 0)])
		f.free()
	print("    rounds falling and getting up: %s, paralysed %s" % took)
	tell("the fall takes the same time, getting up twice as long", [absi(took[1][0] - took[0][0]) <= 1, absi(took[1][1] - 2 * took[0][1]) <= 2], [true, true])


## How somebody comes to a halt out of either half of his step, by which of the two movements for it his set has (MotionRules_LeaveStop).
func _halts() -> void:
	var f := _fight()
	var a := _one(f, GOBLIN)
	a.moves.moves = a.moves.moves.duplicate()
	var some: Variant = a.moves.moves[PortFighter.STAND]
	for has: Array in [[], [PortFighter.HALT], [PortFighter.HALT + 1], [PortFighter.HALT, PortFighter.HALT + 1]]:
		for n: int in [PortFighter.HALT, PortFighter.HALT + 1]:
			a.moves.moves.erase(n)
			if n in has:
				a.moves.moves[n] = some
		var got := []
		for half: int in [PortFighter.LEFT, PortFighter.LEFT + 1]:
			a.moves.moves[half] = some
			a.moves.begin(half)
			a._coming = PortFighter.STAND
			a._take_wish()
			got.append(a.moves.now if a.moves.now != half else "waits for %d" % a._halt_after(half))
		tell("with %s he ends his step with" % [has], got, {0: [1, 1], 1: [5, 5], 2: ["waits for 6", "waits for 6"], 3: ["waits for 6", "waits for 5"]}[(1 if has.has(5) else 0) + (2 if has.has(6) else 0)])
	f.free()


## Fighter_TakeHit for a missile: who is hit guards against its place and is pushed away from it, wherever the one who shot stands; it never makes a critical hit and leaves no note with the one who shot.
func _shots() -> void:
	var f := _fight()
	var me := _one(f, 1)
	var foe := _one(f, GOBLIN)
	for i in 5:
		f.step()
	var blow := _blow_of(me, 0)
	var luck := PortHarm.luck
	PortHarm.luck = func() -> float: return 0.999        # certainly a critical hit, and never a miss
	blow[0]["bits"] = PortHarm.SURE
	foe.values.record["hp"] = foe.values.record["hp_most"]
	me.at = foe.at + Vector3(sin(foe.heading), 0, cos(foe.heading)) * 300      # before him
	var behind := foe.at - Vector3(sin(foe.heading), 0, cos(foe.heading)) * 100
	var told := []
	for shot: Vector3 in [Vector3.INF, behind]:
		foe._be_well(0)
		foe.values.record["hp"] = 1000
		foe.moves.begin(PortFighter.GUARD, 0, 0, true)
		foe.moves.now = PortFighter.GUARD                # a wolf has no such movement
		me.had_critical = false
		me.met_open = false
		me.given = {by = null, damage = -1, kind = 0, time = 0.0, count = 1}
		foe.take(me, blow[0], blow[1], false, shot)
		var d: Dictionary = foe.news[-1]
		told.append([d.how == PortHarm.GUARDED, me.given["kind"], me.met_open])
	tell("a blow from before is guarded and noted; a shot from behind him is not, though who shot stands before him: [guarded, note, open]", told, [[true, 1, false], [false, 0, false]])
	var critical := []
	for shot: Vector3 in [Vector3.INF, behind]:
		foe._be_well(0)
		foe.values.record["hp"] = 1000
		foe.moves.begin(PortFighter.STAND, 0, 0, true)
		me.had_critical = false
		foe.take(me, blow[0], blow[1], false, shot)
		critical.append(foe.news[-1].critical)
	tell("critical: a blow, a shot", critical, [true, false])
	PortHarm.luck = luck
	f.free()


## The angle of a blow counts from the part that strikes: a tail strikes who stands behind, and beside a large creature its bite meets nobody.
func _tails() -> void:
	for who: int in [1016, 1017, 1018, 1027, 1074, 1]:
		var f := _fight([who] if who != 1 else [GOBLIN])
		var me := _one(f, who)
		var foe := _one(f, 1 if who != 1 else GOBLIN)
		for i in 5:
			f.step()
		me.heading = 0.4
		var found := {}
		for movement: int in me.blows.orders:
			var hits: Array = me.blows.attacks.get(str(movement), {}).get("hits", [])
			for o: Array in me.blows.orders[movement]:
				if o[1] != PortBlows.BLOW or o[3] == 255 or not me.moves.has(movement) or movement < PortBlows.FIRST:
					continue
				var hit := me.blows.hit(movement, o[3])
				if not hits or not hit or hit["arc"] >= 360:
					continue
				me.moves.begin(movement)
				me.moves.time = o[0] + 1
				me.note(true)
				var own := PortShapeTree.pose(me.blows._parts(), int(hit["me"]), me)
				for n in own.parts.size():
					if int((own.parts[n] as PortShapeTree.Part).own) & int(hit["me"]) and own.there[n]:
						var z := own.where[n].basis.z
						var way := Vector2(-z.x, z.z).normalized().dot(Vector2(sin(me.heading), cos(me.heading)))
						var kind := "back" if way < -0.7 else "front" if way > 0.9 else ""
						if kind and not found.has(kind):
							found[kind] = [movement, o[0] + 1, o[3], hit, n]
		for kind: String in found:
			var x: Array = found[kind]
			var struck := []
			for turn: float in [0.0, PI, PI / 2]:
				me.moves.begin(x[0])
				me.moves.time = x[1]
				me.note(true)
				var own := PortShapeTree.pose(me.blows._parts(), int(x[3]["me"]), me)
				var part: Transform3D = own.where[x[4]]
				var ahead := Vector3(-part.basis.z.x, 0, part.basis.z.z).normalized()         # as the game counts
				me.blows.take_size(x[0], x[2])
				me.striking = true
				me.blow = x[2]
				me._struck.clear()
				me.target = foe
				foe.hurt = 0
				foe.at = Vector3(part.origin.x * 100, me.at.y, -part.origin.z * 100) + ahead.rotated(Vector3.UP, turn) * 60
				foe.note(true)
				while not PortFight.picture():
					PortFighter.clock += 1
				me.strike_all([foe])
				struck.append(foe in me._struck)
			var arc: float = x[3]["arc"]
			tell("%d, movement %d, %s part, angle %d: struck before it, behind it, beside it" % [who, x[0], kind, arc], struck, [true, false, arc >= 180])
		if who != 1:
			tell("%d has a blow that goes backwards: %s" % [who, found.keys()], found.has("back"), true)
		f.free()


## On the way to somebody he walks round whoever lies there until they have faded, and somebody far above him too, though he would not bump into either (Movement_SteerOthers).
## Celestial Nectar: a new fighter, who has not been in a link; not for somebody a scene has brought in (effect 124).
func _round_the_fallen() -> void:
	var f := _fight([GOBLIN, GOBLIN + 1])
	var me := _one(f, 2)
	var lies := _one(f, GOBLIN)
	var goal := me.at + Vector3(0, 0, 800)
	for o in f.fighters:
		o.actor.at = me.at + Vector3(3000, 0, 3000) if o.actor != me else me.at
	var mine: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == me)[0]
	var theirs: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == lies)[0]
	var turns := func() -> bool: return me._around(goal, f._to_walk_round(mine), null) != goal
	tell("a free way is straight", turns.call(), false)
	lies.at = me.at + Vector3(10, 0, 250)
	lies.defeated = true
	tell("he walks round one who has fallen, though he does not bump into him", [turns.call(), f._others(mine).any(func(o: Array) -> bool: return o[2] == lies)], [true, false])
	lies.at.y -= 700
	tell("and round one high above", turns.call(), true)
	lies.shown = false
	tell("no longer when he has faded", turns.call(), false)
	lies.at.y = me.at.y
	lies.was_linked = true
	theirs.joined = true
	f.bring_back(theirs)
	tell("who came in the middle of the fight stays away", lies.defeated, true)
	theirs.joined = false
	f.bring_back(theirs)
	tell("who comes back has not been in a link", [lies.defeated, lies.was_linked], [false, false])
	f.queue_free()


## A weak hit makes who stands flinch. In a leap of his own it throws him down, and he falls from as high as his movement has lifted him (Fighter_TakeHit asks whether the floor holds him).
func _leaps() -> void:
	for x: Array in [[1, 27, 8, 50], [1, 30, 9, 50], [3, 28, 60, 90], [2, 21, 30, 62]]:      # who, movement, a time in the leap, one after it
		for leaps: bool in [false, true]:
			var f := _fight([[x[0], 5]] if x[0] > 2 else [GOBLIN])
			var me := _one(f, x[0])
			var foe := _one(f, 1 if x[0] > 2 else GOBLIN)
			for i in 5:
				f.step()
			foe.at = me.at + Vector3(0, 0, 900)
			if not me.moves.has(x[1]):
				tell("%d has movement %d" % [x[0], x[1]], false, true)
				f.free()
				continue
			me.moves.begin(x[1], 0, 0, true)
			me.striking = x[1] >= PortBlows.FIRST
			me.hurt = PortFighter.SMARTS if not me.striking else PortFighter.WELL
			while me.moves.time < x[2 if leaps else 3] and me.moves.now == x[1]:
				f.step()
			var lifted := _lifted(me)
			var blow := _blow_of(foe)
			_hurts(foe, me, blow)
			me.values.record["hp"] = me.values.most_hp()
			me.take(foe, blow[0], blow[1])
			var act: int = me.news[-1].begun
			f.step()
			me.ground.under(me.at)
			var high := me.ground.y - me.at.y
			var most := high
			var rounds := 0
			while me.hurt == PortFighter.FALLS and rounds < 300:
				f.step()
				me.ground.under(me.at)
				most = maxf(most, me.ground.y - me.at.y)
				rounds += 1
			var what := "%d, movement %d at %d" % [x[0], x[1], x[2 if leaps else 3]]
			tell(what + ": what the hit does", act, PortHarm.FALLS if leaps else PortHarm.FLINCHES)
			if leaps and x[0] == 1:                          # recorded: three hits met Jack in these leaps
				tell(what + ": as high as in the original", snappedf(lifted, 0.1), {27: 216.0, 30: 191.7}[x[1]])
			if leaps:
				tell(what + ": lifted %.0f, falls from there (%.0f), and lies" % [lifted, high], [absf(high - lifted) < 25, me.hurt, me.ground.y - me.at.y < 1], [true, PortFighter.LIES, true])
			f.free()


## Makes a blow of _blow_of just strong enough to take a tenth of his HP, so that he flinches and lives.
func _hurts(by: PortFighter, on: PortFighter, blow: Array) -> void:
	blow[0]["power"] = 0.1
	while PortHarm.damage(by.values, on.values, blow[1], blow[0], PortHarm.OPEN, 0, 0, 0.0).damage < on.values.most_hp() * 0.1 and blow[0]["power"] < 1000:
		blow[0]["power"] *= 1.2


## Cm the part that carries the way of his movement stands above where his figure has it.
func _lifted(me: PortFighter) -> float:
	var i: int = me.moves._numbers[PortMoves.WAY]
	return PortMoves._trees[me.moves._file][2][i].y - me.moves.place[i].y


## Who is thrown is as high as the throw takes him: what his movement would lift him besides is not seen.
func _as_high_as_thrown() -> void:
	var f := _fight()
	var foe := _one(f, GOBLIN)
	for i in 5:
		f.step()
	foe.push.prepare(200, PI / 4, 0)
	foe._be_hurt(PortHarm.FALLS, 0, 0, false)
	var most := 0.0
	var own := 0.0
	while foe.hurt == PortFighter.FALLS:
		f.step()
		most = maxf(most, absf(_lifted(foe)))
		own = minf(own, foe.moves.moves[foe.moves.now].way_at(maxf(foe.moves.time, 0)).y - foe.moves.moves[foe.moves.now].way_at(0).y)
	tell("thrown: his movement has %.0f cm of its own, his figure shows of them" % -own, [own < -10, roundi(most)], [true, 0])
	f.free()


## Those who hover are in the air without being thrown: a weak hit only makes them flinch, and they stay up.
func _hovers() -> void:
	for who: int in [1019, 1133, 1158, 1135]:
		var f := _fight([who])
		var bird := _one(f, who)
		var me := _one(f, 1)
		for i in 5:
			f.step()
		if not bird.flight:
			tell("%d hovers" % who, false, true)
			f.free()
			continue
		me.at = bird.at + Vector3(0, 200, 900)
		var blow := _blow_of(me)
		_hurts(me, bird, blow)
		bird.take(me, blow[0], blow[1])
		var act: int = bird.news[-1].begun
		var low := INF
		for i in 40:
			f.step()
			bird.ground.under(bird.at)
			low = minf(low, bird.ground.y - bird.at.y)
		tell("%d hovers: a weak hit, and how low he gets" % who, [act, low > 150], [PortHarm.FLINCHES if bird.moves.has(PortFighter.FLINCH) else PortHarm.NOTHING, true])
		f.free()


## The times at which this attack meets somebody who stands before him all the time. from: only from this time on he stands there. Blows are looked at every second round: the more hits of both ways to begin count.
func _met(who: Variant, movement: int, glide: float, from := -INF) -> Array:
	var both := [0, 1].map(func(late: int) -> Array: return _met_from(who, movement, glide, from, late))
	return both[0] if both[0].size() > both[1].size() else both[1]


## The same, begun after this many rounds more.
func _met_from(who: Variant, movement: int, glide: float, from: float, late: int) -> Array:
	var f := _fight([who])
	who = who[0] if who is Array else who
	var me := _one(f, who)
	var foe := _one(f, 1)
	for i in 5 + late:
		f.step()
	if not me.moves.has(movement):
		print("    he has only %s" % [me.moves.moves.keys()])
		f.free()
		return [NAN, NAN, NAN, NAN]
	me.target = foe
	me.planned = movement - PortBlows.FIRST
	me._strike(me.planned, glide)
	var times := []
	while me.moves.now == movement and me.striking:
		foe.values.record["hp"] = 5000
		foe.hurt = PortFighter.WELL
		foe.push.state = PortThrow.GROUND
		foe.push.speed = Vector3.ZERO
		foe._comes = []
		foe._through = 0
		foe.untouchable = false
		foe.striking = false
		foe.at = me.at + Vector3(sin(me.heading), 0, cos(me.heading)) * (me.wide + foe.wide + 30 if me.moves.time >= from else 2000.0)
		foe.note(true)
		var now := me.moves.time
		foe.news.clear()
		f.step()
		for i in foe.news.size():
			times.append(int(now))
	f.free()
	return times


## An order at the very beginning of a movement is carried out once, whether it glides in or not; the next blow of a movement does not meet anew whom the one before has met, unless that has ended;
## and a blow the attack does not have is the common one.
func _once() -> void:
	for glide: float in [0.0, 4.0]:
		for x: Array in [[14, 25], [73, 27], [79, 26]]:
			tell("%d, movement %d, which strikes from the first moment on, glide %d: hits" % [x[0], x[1], glide], _met(x[0], x[1], glide).size(), 1)
	tell("77, movement 28, two blows without an end between them: hits", _met(77, 28, 4).size(), 1)
	var armed := [264, 1, [81]]
	tell("264, movement 31, three blows: hits", _met(armed, 31, 4).size(), 1)
	var late := _met(armed, 31, 4, 28)
	tell("264, movement 31, on somebody who comes when the second begins: hits", [late.size(), late.all(func(t: float) -> bool: return t >= 26 and t < 33)], [1, true])


## Who hangs on somebody strikes him at the end of each round of the movement, and that blow goes on in the next one.
func _goes_on_striking() -> void:
	var f := _fight([209])
	var me := _one(f, 209)
	for i in 5:
		f.step()
	if not me.moves.has(28):
		tell("209 has movement 28", false, true)
		f.free()
		return
	me.planned = 2
	me.striking = true
	me.hang_on()
	me.grab = PortGrab.new()
	var told := []
	for i in 130:
		var was := me.moves.begun
		me._round(false, [], Vector2.ZERO, INF)
		if me.moves.begun != was:
			told = [me.moves.now, me.blow]
			break
	tell("209 holds on: movement and blow after its first round", told, [28, 0])
	me.grab = null
	f.free()


## Franklin's big spell: level 1 has the narrow blow, 2 and 3 the wide one; the third is never used.
func _by_level() -> void:
	var f := _fight([49])
	var me := _one(f, 49)
	for i in 5:
		f.step()
	var told := []
	for level in range(1, 4):
		me.moves.begin(PortSpell.LET_GO, 0, 0, true)
		me.striking = true
		me.spell.level = level
		me.spell.state = PortSpell.GONE
		var blow := PortFighter.NONE
		while me.moves.now == PortSpell.LET_GO and me.striking and me.moves.time < 40:
			me._round(false, [], Vector2.ZERO, INF)
			if me.blow != PortFighter.NONE:
				blow = me.blow
		told.append(blow)
	tell("49, big spell, blows of levels 1 to 3", told, [0, 1, 1])
	f.free()


## Kelvin walks as a cloud and is whole again when he halts; Gobrey is half clear all the time.
func _like_a_cloud() -> void:
	var f := _fight([243, 207])
	var cloud := _one(f, 243)
	for i in 30:
		f.step()
	var told := [snappedf(cloud.clear, 0.1)]
	cloud.walk_to(null, 1.0, 0.0, cloud.at + Vector3(600, 0, 300), PortFighter.ROUND_OTHERS)
	var seen := {}
	for i in 100:
		f.step()
		if i > 20 and cloud.moves.now == PortFighter.LEFT:
			seen[snappedf(cloud.clear, 0.1)] = true
	told.append(seen.keys())
	cloud.halt()
	for i in 90:
		f.step()
	told.append([cloud.moves.now, snappedf(cloud.clear, 0.1)])
	tell("243: solid standing, walking, standing again", told, [1.0, [0.1], [PortFighter.STAND, 1.0]])
	tell("207: solid", snappedf(_one(f, 207).clear, 0.1), 0.6)
	f.free()


## A command gives him its effects, as its helper brings them.
func _commanded(who: PortFighter, command: int) -> void:
	who.orders._give(command, null)
	for h: Dictionary in PortOrders.info(command)["hits"]:
		for e: Array in h["effects"]:
			who.effects.start(PortOrders._of_command(e), who)


## What a command gave ends with its order, however that ends, and not before (TimedOrder_Update, OrderBase_End).
func _commands_end() -> void:
	const NAMES := {13: "Power Injection", 15: "Fast Speed", 16: "command 16", 18: "Last Resort"}
	for command: int in NAMES:
		var f := _fight()
		var me := _one(f, 2)
		var is_now := func() -> Array: return [me.values.attack, me.values.defence, me.values.bare, snappedf(me.walk_pace(), 0.01)]
		var before: Array = is_now.call()
		var rounds := int(PortOrders.info(command)["time"])
		_commanded(me, command)
		var with: Array = is_now.call()
		for i in rounds - 1:
			me.orders.tick([])
			me.effects.tick()
		var late: Array = is_now.call()
		me.orders.tick([])
		me.effects.tick()
		var told := [with != before, late == with, is_now.call() == before]
		for how in 3:                                    # another takes its place, it is carried out, he falls
			_commanded(me, command)
			match how:
				0:
					me.orders._give(PortOrders.ENDURANCE, null)
				1:
					me.orders.done(command)
				2:
					me.effects.fall()
			told.append(is_now.call() == before)
			me.orders.done(-1)
		tell("%s: works, still at its last round; as before when its time is over, another comes, it is done, he falls" % NAMES[command], told, [true, true, true, true, true, true])
		if command == 18:
			tell("Last Resort: without defence meanwhile, then not", [with[2], with[1], before[2]], [true, 0, false])
		f.free()


## In a link all have the abilities of all: King of Day only by day, King of Night only by night, Tri-emblem also raises the HP, with Berserker all strike their own side. Afterwards all is as before.
func _link_abilities() -> void:
	for x: Array in [[36, 12, 20, 0, false], [36, 0, 0, 0, false], [37, 12, 0, 0, false], [37, 0, 20, 0, false], [39, 12, 40, 40, false], [33, 12, 35, 0, true]]:
		var state := PortState.new()
		state.clock = x[1] * PortState.HOUR
		var f := _fight([GOBLIN], false, state)
		var me := _one(f, 1)
		me.values.record["ability"] = 0
		var is_now := func() -> Array:
			return ["atk", "def", "eva", "luk", "hp"].map(func(k: String) -> int: return me.values.bonus.get(k, 0)) + [int(me.values.record["hp"]), me.effects.strikes_all()]
		var before: Array = is_now.call()
		me.effects.share_abilities([[x[0], 4]])
		var inside: Array = is_now.call()
		me.effects.keep_to_himself()
		var after: Array = is_now.call()
		var more := range(6).map(func(i: int) -> int: return inside[i] - before[i])
		var others: int = 0 if x[0] == 33 else x[2]
		tell("ability %d at %d o'clock in a link: ATK, DEF, EVA, LUK, most HP, HP, strikes all; over again" % [x[0], x[1]], [more, inside[6], after == before], [[x[2], others, others, others, x[3], 0], x[4], true])
		f.free()


## The command Stop comes from nobody: the luck of the leader does not count (Fighter_CommandWorks).
func _stops_without_luck() -> void:
	var f := _fight()
	var me := _one(f, 1)
	var foe := f.fighters[2].actor as PortFighter
	me.values.ailing = 1000
	foe.values.resistance = 500
	me.orders.giving = PortOrders.STOP
	me.orders._works(me.around)
	tell("Stop, more resistance than its own strength, a leader with much luck: ailment", foe.effects.ailment, 0)
	foe.values.resistance = 0
	foe.effects.immune = false
	me.orders.giving = PortOrders.STOP
	me.orders._works(me.around)
	tell("Stop, no resistance: ailment", foe.effects.ailment, PortEffects.BOUND)
	f.free()


## Whom Celestial Nectar brings back is a new fighter without orders.
func _forgets_orders() -> void:
	var f := _fight()
	var friend := _one(f, 2)
	friend.orders._give(PortOrders.BACK_AWAY, null)
	friend.orders._give(PortOrders.ENDURANCE, null)
	friend.defeated = true
	friend.shown = false
	for o in f.fighters:
		if o.id == 2:
			f.bring_back(o)
	tell("brought back: stands again, orders, change to tell his script", [friend.defeated, friend.orders.lasting.size() + friend.orders.timed.size(), friend.orders.changed], [false, 0, false])
	f.free()


## Damage is reckoned in floats of the console, and the element is told for every kind of damage (Fight_WorkOutHit).
func _floats() -> void:
	var f := _fight()
	var a := f.led.actor as PortFighter
	var b := f.fighters[-1].actor as PortFighter
	a.values.attack = 125
	a.values.extra = 0
	b.values.defence = 50
	b.values.element_worn = 0
	var hit := {damage = 1, power = 1.0, bits = PortHarm.SURE}
	var attack := {kind = 2, element = 0}
	tell("attack 125, defence 50, six hits before", PortHarm.damage(a.values, b.values, attack, hit, PortHarm.OPEN, 6).damage, 52)
	tell("the same without hits before", PortHarm.damage(a.values, b.values, attack, hit).damage, 50)
	attack.element = 3
	hit.damage = 4
	hit.power = 100.0
	var fixed := PortHarm.damage(a.values, b.values, attack, hit)
	tell("fixed damage and its element", [fixed.damage, fixed.element], [100, 3])
	f.queue_free()
## BattleMenu_UpdatePeople: how many hits the target has taken in a row is shown from two on, but only once the leader has hit himself.
func _hits_in_a_row() -> void:
	var flat := PortFlat.open(data, "fight", Mods.new("", true))
	var row := PortHitCount.new(flat)
	var seen := []
	for r: Array in [[1, false], [2, false], [3, true], [3, false], [4, false], [3, false], [120, false], [0, false], [2, false], [0, false], [1, true], [2, false]]:
		if r[1]:
			row.note()
		row.step(r[0])
		seen.append(row.seen())
	tell("hits in a row on the screen: others only, he too, one more, a target with fewer, very many, none, others again, his from the first on", seen, [0, 0, 3, 3, 4, 3, 99, 0, 0, 0, 0, 2])
	row.leave()
	flat.free()
	var f := _fight([1159])
	var me := f.led.actor as PortFighter
	var foe := _one(f, 1159)
	foe.values.record["hp"] = 9999
	var hit: Dictionary = me.blows.attacks[me.blows.attacks.keys()[0]]["hits"][0].duplicate()
	hit["bits"] = int(hit["bits"]) | PortHarm.SURE
	var counts := []
	for i in 3:
		foe.take(me, hit, me.blows.attacks[me.blows.attacks.keys()[0]])
		counts.append(foe.hits[0][0])
	for i in 76:
		foe.slide([])
	tell("three hits, then nothing for a second and a quarter", counts + [foe.hits[0][0]], [1, 2, 3, 0])
	f.free()


## Stats_Init, Fighter_BodySetUp: a creature begins with the gauge of its record, also in a fight without consequences; there only persons have half of it.
func _first_gauge() -> void:
	var f := _fight([[SOLDIER_WITH_GAUGE, 0], [GOBLIN, 1 << 10]])
	var foes := f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.side != 0)
	if foes[0].values.record.has("volty"):               # data exported before hold no such field
		tell("the gauge of a creature that begins with a point", foes[0].actor.volty.points, 1)
	tell("the gauge of a creature in a fight without consequences", foes[1].actor.volty.points, 0)
	var v := PortVolty.new()
	v.begin({}, true)
	tell("and of a person", v.points, PortVolty.HALF)
	f.free()


## BackAwayOrder_Doubt measures to the nearest part of his body (Target_NearestPart).
func _backs_away_from_the_body() -> void:
	var f := _fight([BIG])
	var me := _one(f, 1)
	var foe := f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.side != 0)[0].actor as PortFighter
	var doubt := PortOrderDoubt.new()
	var told := []
	for more: float in [-20.0, 20.0]:                    # a little nearer to his body than counts, and a little further off
		me.at = foe.at + Vector3(2000, 0, 0)
		for i in 60:
			var part: Vector3 = foe.blows.nearest(foe, PortBlows.IS_HIT, me.at)[0]
			me.at.x += PortOrderDoubt.NEAR + more - me.at.distance_to(part)
		var w := PortOrderDoubt.Watch.new()
		w.order = [PortOrders.BACK_AWAY, null]
		w.age = PortOrderDoubt.PATIENCE
		told.append([me.at.distance_to(foe.at) > PortOrderDoubt.NEAR, doubt._doubts(w, me, [me, foe])])
	tell("a big enemy is near when his body is, though he stands further off", told, [[true, true], [true, false]])
	var w := PortOrderDoubt.Watch.new()
	w.order = [PortOrders.BACK_AWAY, null]
	w.age = PortOrderDoubt.PATIENCE
	me.at = foe.at + Vector3(50, 0, 0)
	foe.defeated = true
	var fallen := doubt._doubts(w, me, [me, foe])
	foe.shown = false
	tell("who has fallen is near until he has faded", [fallen, doubt._doubts(w, me, [me, foe])], [true, false])
	f.free()


## Fighter_DropAction leaves a big spell that has gone off alone: in ice its movement waits and goes on behind it, one that is only prepared is lost. Who prepares turns twice as fast
## as he walks. And nobody grabs whom a volty attack is waiting for (Fighter_CanBeGrabbed).
func _spell_waits_in_ice() -> void:
	var told := []
	for state: int in [PortSpell.GONE, PortSpell.COUNTS]:
		var f := _fight([49])
		var me := _one(f, 49)
		me.brain = null
		for i in 5:
			f.step()
		me.moves.begin(PortSpell.LET_GO if state == PortSpell.GONE else PortSpell.PREPARE, 0, 0, true)
		me.striking = true
		me.spell.need = 1000                             # not ready by itself meanwhile
		me.spell.state = state
		for i in 4:
			f.step()
		me.effects.fall_ill(PortEffects.FROZEN, PortEffects.SURELY_FOREVER)
		while not me.effects.holds():                    # until the ice has grown everything goes on
			f.step()
		var was := me.moves.time
		for i in 60:
			f.step()
		var waited := me.moves.time == was
		me.effects.cure()
		f.step()
		told.append([me.spell.state, me.moves.now, waited and me.moves.time > was])
		f.free()
	tell("ice while a big spell is let go, and while it is prepared", told, [[PortSpell.GONE, PortSpell.LET_GO, true], [PortSpell.NONE, PortFighter.STAND, false]])
	var g := _fight([49])
	var he := _one(g, 49)
	he.spell.on = _one(g, 1)
	he.heading = atan2(he.spell.on.at.x - he.at.x, he.spell.on.at.z - he.at.z) + PI * 0.75
	var from := he.heading
	he.spell._turn(he)
	tell("he turns to the one his spell is for, times his own speed", snappedf(absf(angle_difference(from, he.heading)) / he.turns_by, 0.01), 2.0)
	var first := PortGrab.can_be_held(he)
	he.waits_for_blast = true
	tell("may be grabbed: before he has asked for a volty attack, and while it waits", [first, PortGrab.can_be_held(he)], [true, false])
	g.free()


## Freeze_Update, Bind_Update, Ailment_HoldStill: he stands and breathes until the ice has grown, then all of him is still, in bonds all but his face.
func _grows_stiff() -> void:
	for what: Array in [[PortEffects.FROZEN, 15, true], [PortEffects.BOUND, 26, false]]:
		var f := _fight()
		var me := _one(f, 2)
		for i in 10:
			f.step()
		me.effects.fall_ill(what[0], PortEffects.SURELY_FOREVER)
		var moved := 0
		for i in 60:
			var was := me.moves.time
			f.step()
			moved = i + 1 if me.moves.time != was else moved
		tell("ailment %d: rounds until he stands quite still, his face too, what he holds" % what[0], [absi(moved - int(what[1])) <= 1, me.numb, me.rests], [true, what[2], true])
		me.effects.cure()
		tell("and well again", me.numb or me.rests, false)
		f.free()


## Fighter_LoseHp with effect 73: he keeps one point, the sign of healing is seen at him, and the number 1 of HP gained rises 55 rounds later. Who comes back shows his HP after 50.
func _saved_by_luck() -> void:
	var f := _fight()
	var me := _one(f, 2)
	me.values.record["hp"] = 5
	me.effects._for_a_time.append([73, 100.0, PortEffects.FOREVER, {}, null, PortEffects.FROM_HIT])
	var died := me.effects.lose(400)
	var told: Dictionary = me.news[-1] if me.news else {}
	tell("saved by luck: died, HP, signs, number, gained, waits", [died, me.values.record["hp"], me.signs_due, told.get("damage"), told.get("gain"), told.get("wait")], [false, 1, ["healed"], 1, true, 55])
	me.news.clear()
	me.come_back(100)
	tell("alive again: number, waits", [me.news[-1].damage, me.news[-1].wait], [100, 50])
	f.free()


## OrderMark_Whom: the second mark is only there when somebody else leads the party and has given an order that names somebody.
func _marks_the_order() -> void:
	var f := _fight()
	var me := f.led.actor as PortFighter
	var foe := _one(f, GOBLIN)
	var seen := []
	me.orders._give(1, foe)
	seen.append(PortFightShow.ordered_against(f))        # he leads himself
	for o in f.fighters:
		if o.side == 0:
			o.leads = o != f.led
			(o.actor as PortFighter).leads = o.leads
	seen.append(PortFightShow.ordered_against(f))
	me.orders.forget()
	seen.append(PortFightShow.ordered_against(f))
	tell("whom the mark of an order stands at: he leads, another leads, no order", seen.map(func(x: PortFighter) -> bool: return x == foe), [false, true, false])
	f.free()


## Freeze_Update: the face on the ice looks at the camera, but at most 80 degrees beside where the head looks. Seen as headings in degrees, and how far up or down.
func _face_on_ice() -> void:
	var seen := []
	for way: Vector3 in [Vector3(0, 0, 500), Vector3(500, 0, 500), Vector3(-500, 0, 0), Vector3(10, 0, -500), Vector3(0, -500, 500)]:
		var front := PortBlows._back(-PortSigns.ice_face(Vector3(100, -150, 0), Vector3(100, -150, 0) + way, Basis.IDENTITY).z).normalized()
		seen.append([roundi(rad_to_deg(atan2(front.x, front.z))), roundi(rad_to_deg(asin(-front.y)))])
	tell("the face on the ice, camera before it, beside, more so, behind, above", seen, [[0, 0], [45, 0], [-80, 0], [80, 0], [0, 45]])


## The target of the camera makes two fifths of the way that is left in each picture, and is never more than 2 m above the zero of the room (command 55 of the scene script, Camera_StepTarget).
func _camera_glides() -> void:
	var f := _fight()
	var me := f.led.actor as PortFighter
	me.at.y = 0
	for i in 60:
		f.look()
	var from := f.target
	me.at += Vector3(500, 0, 0)
	var way := []
	for i in 6:
		f.look()
		if i % 2:
			way.append(roundi(f.target.x - from.x))
	tell("500 to one side: how far the camera has come after 1, 2, 3 pictures", way, [200, 320, 392])
	me.at.y = -600
	for i in 60:
		f.look()
	tell("thrown 6 m up: how high it looks", f.target.y, -200.0)
	f.camera.let_go()
	me.at = Vector3(-700, 0, 0)
	f.look()
	tell("it comes back from somebody else at once", f.target, Vector3(-700, -100, 0))
	f.free()


## The camera that glides takes nothing from the player: with the stick and the right stick he goes exactly as with one that sticks to him. While R1 holds the target it turns by
## the point it looks at (BattleCamera_TowardsEnemy 20389430), and the stick is meant as seen from it: there he may go elsewhere.
func _glide_leaves_control() -> void:
	var ways := []
	for sticks: bool in [true, false]:
		var f := _fight()
		var me := f.led.actor as PortFighter
		var foe := _one(f, GOBLIN)
		foe.brain = null
		for o in f.fighters:
			if o != f.led:
				(o.actor as PortFighter).brain = null
		me.target = foe
		var way := []
		var behind := 0.0
		for i in 240:
			if sticks:
				f.camera.let_go()                            # at him at once, each round
			f.stick = Vector2.from_angle(i / 30 * 1.1) if i % 60 < 50 else Vector2.ZERO
			if i > 80 and i < 120:
				f.turn_by_stick(Vector2(0.7, 0.2))
			f.hold = i > 150
			f.step()
			f.look()
			behind = maxf(behind, Vector2(f.target.x - me.at.x, f.target.z - me.at.z).length())
			way.append([me.at, me.heading, me.moves.now, f.angle])
		ways.append(way)
		tell("the camera %s: is it ever behind him" % ("sticks to him" if sticks else "glides"), behind > 5, not sticks)
		f.free()
	var differs := range(240).filter(func(i: int) -> bool: return ways[0][i] != ways[1][i])
	tell("rounds without R1 in which he goes, looks or is seen from elsewhere because the camera glides", differs.filter(func(i: int) -> bool: return i <= 150), [])
	tell("with R1 the angle goes by what the camera looks at", differs.is_empty(), false)


## PadBrain_PickTarget: a living target changes only while he stands, walks or guards.
func _keeps_aim_while_dodging() -> void:
	var f := _fight([GOBLIN, 1159])
	var me := f.led.actor as PortFighter
	var here := _one(f, GOBLIN)
	var there := _one(f, 1159)
	here.at = me.at + Vector3(0, 0, -300)
	there.at = me.at + Vector3(0, 0, 300)
	me.heading = 0
	var seen := []
	for dodges: bool in [true, false]:
		me.target = here
		me._kept = 0
		me.dodging = dodges
		me.pick([here, there])
		seen.append(me.target == there)
	tell("another one stands before him: he aims at that one while he dodges, while he stands", seen, [false, true])
	f.free()


## Who flees is gone for the rules after a second, but is seen running until it is white (FleeBrain_Update, Fight_Over).
func _runs_on() -> void:
	var f := _fight()
	f.end = PortFightEnd.new([[12, 0], [0, 0], [36, 0]])
	var me := _one(f, 1)
	f.step()
	f.end.flee(f, 0)
	var how := 0
	while not how and f.end.time < 200:
		f.step()
		how = f.end.step(f)
	var show := PortResultShow.new(f, ProjectSettings.globalize_path("res://").path_join("../data"), {}, PortSound.new(), null, true)
	var from := me.moves.time
	show.step(false)
	for i in 5:
		show.step(false)
	tell("fled: the result, he is seen, and goes on running", [how, me.shown, me.moves.now in [3, 4], me.moves.time != from], [PortFightEnd.THIRD + 36 + PortFightEnd.FLED, true, true, true])
	show.free()
	f.free()


## His first blow is out and touches this one; a hit of it stands the world still for so many rounds.
func _strikes_at(me: PortFighter, whom: PortFighter, halt: float) -> void:
	var b := Reaches.new()
	b.whom = whom
	b.attacks = me.blows.attacks.duplicate(true)
	b.combo = me.blows.combo
	b.orders = me.blows.orders
	b.shapes = me.blows.shapes
	me.blows = b
	var found := _blow_of(me)
	var attack: Dictionary = (found[1] as Dictionary).duplicate(true)
	found[0]["m1a"] = halt
	found[0]["index"] = 0
	attack["kind"] = 0
	attack["target"] = 3
	attack["hits"] = [found[0]]
	b.attacks["25"] = attack
	b.orders = {25: []}
	me._strike(0, 0)
	me.blow = 0


## Two hits in one round, one by Jack and one on him: how long the world stands is what the last of them says (Fighter_TakeHit writes over what the first has said).
func _last_hit_counts() -> void:
	var stands := []
	for halts: Array in [[10.0, 4.0], [4.0, 10.0]]:
		var f := _fight([GOBLIN, BIG])
		var me := _one(f, 1)
		var struck := _one(f, GOBLIN)
		var other := _one(f, BIG)
		for i in 5:
			f.step()
		_strikes_at(me, struck, halts[0])
		_strikes_at(other, me, halts[1])
		for i in 4:
			f.step()
			if f.still:
				break
		stands.append([struck.taken["by"] == me, me.taken["by"] == other, f.still])
		f.free()
	tell("two hits in one round, the first says 10 and the last 4, then the other way round: both met, the halt", stands, [[true, true, PortFight.halt_of(4)], [true, true, PortFight.halt_of(10)]])


## The stick pushed drops an attack he walks up for, but not when it was pushed while the world stood (PadBrain_Update compares the last two pictures of the pad).
func _drops_the_attack() -> void:
	var dropped := []
	for stops: bool in [false, true]:
		var f := _fight()
		var me := _one(f, 1)
		var foe := _one(f, GOBLIN)
		foe.at = me.at + Vector3(0, 0, 900)
		for i in 5:
			f.step()
		me.blows.combo = [0, 1, 2]
		me.target = foe
		me._wish_to_strike()
		f.step()
		var walked := me.plan == PortFighter.APPROACH
		if stops:
			f.still = 5
		f.stick = Vector2(1, 0)
		for i in 7:
			f.step()
		dropped.append([walked, me.plan == PortFighter.APPROACH])
		f.free()
	tell("he walks up to strike, the stick is pushed in the fight, in a halt: walked, still walks up", dropped, [[true, false], [true, true]])


## A blow at nobody keeps the way he looks when it begins, whatever way the stick had asked for (Fighter_Act).
func _keeps_his_way() -> void:
	var before := PortFighter.quick
	PortFighter.quick = false
	var turned := []
	for by_hand: bool in [true, false]:
		var f := _fight()
		var me := _one(f, 1 if by_hand else 2)
		_one(f, GOBLIN).at = me.at + Vector3(3000, 0, 0)
		for i in 5:
			f.step()
		me.blows.combo = [0, 1, 2]
		me.target = null
		me.heading = 0
		me.wish_heading = PI / 2
		if by_hand:
			me._wish_to_strike()
		else:
			me.attack(0)
		var began := me.striking
		for i in 12:
			f.step()
		turned.append([began, snappedf(me.heading, 0.01)])
		f.free()
	PortFighter.quick = before
	tell("a blow at nobody, by hand and by a script: begins at once, he looks", turned, [[true, 0.0], [true, 0.0]])


## Only Jack's five sets of movements and one more have a volty blow that can stand in a combo (movement 75), and none of them says that another may follow it.
func _nothing_behind_a_volty_blow() -> void:
	var follows := []
	for i in range(1, 6):
		var b := PortBlows.open(data, "1083_3_%d" % i, {}, [], {})
		follows.append([b.orders.has(75), b.orders.get(75, []).any(func(o: Array) -> bool: return o[1] == PortBlows.NEXT)])
	tell("a volty blow in Jack's sets: is there, lets another blow follow", follows, [[true, false], [true, false], [true, false], [true, false], [true, false]])


func _watch_departures() -> void:
	var f := _fight()
	var b := PortBrain.new()
	b.me = _one(f, 1)
	b.all = f.everybody
	var friend := _one(f, 2)
	b._watches = [[PortBrain.W_FALLEN, 0, 1, 0, false, false], [PortBrain.W_FALLEN, 0, 2, 0, false, false]]
	friend.defeated = true
	b._watch()
	tell("defeat before removal does not count", b._watches[0][4], false)
	friend.leaves()
	friend.leaves()
	b._watch()
	tell("one departure counts once", [b._watches[0][4], b._watches[1][4]], [true, false])
	friend.come_back(1)
	b._watch()
	tell("return does not erase departure", b._watches[0][4], true)
	friend.leaves()
	b._watch()
	tell("another removal counts even without defeat", b._watches[1][4], true)
	f.free()


func _watch_ailments() -> void:
	var f := _fight()
	var me := _one(f, 1)
	var foe := _one(f, GOBLIN)
	var b := PortBrain.new()
	b.me = me
	b.all.append(foe)
	foe.brain = PortBrain.new()
	foe.brain.me = foe
	foe.brain.marked = 0
	foe.shown = true
	b._watches = [[PortBrain.W_MARKED, 1, 0, 0, false, false]]
	var threshold := me.values.most_hp() * 3 / 10
	me.values.record.hp = threshold + 1
	b._watch()
	tell("watch above 30 percent", [b._watches[0][4], me.effects.ailment], [true, 0])
	me.values.record.hp = threshold
	me.effects.immune = true
	b._watch()
	tell("watch respects immunity", me.effects.ailment, 0)
	me.effects.immune = false
	b._watch()
	tell("watch confuses", me.effects.ailment, PortEffects.CONFUSED)
	me.effects.lasted = 5
	b._watch()
	tell("watch does not restart same ailment", me.effects.lasted, 5.0)
	b._watches[0][1] = 2
	b._watch()
	tell("watch binds", me.effects.ailment, PortEffects.BOUND)
	f.free()


## Battle scripts cannot change max HP or write through an absent copy to its base record.
func _scene_hp() -> void:
	var f := _fight()
	var scene := PortFightScene.new()
	scene.fight = f
	scene.state = f._state
	scene.data = data
	var me := _one(f, 1)
	var hp := me.values.most_hp()
	var absent := 1 | (88 << 16)
	me.values.record.hp = hp
	var record := PortRecords.of(scene.state, data, 1)
	record.volty = 63
	record.ailment = 4
	scene.set_value(absent, 0x3f, 91)
	tell("absent copy has no gauge or ailment and cannot write through", [scene.value(absent, 0x3f), scene.value(absent, 0xc), record.volty], [0, 0, 63])
	scene.set_value(absent, 0, 1)
	scene.set_value(1, 1, 1)
	tell("only actual fighters have HP and max HP is read-only", [scene.value(absent, 0), scene.value(absent, 1), scene.value(1, 0), scene.value(1, 1)], [0, 0, hp, hp])
	var seen := []
	for request: int in [2, 0, hp + 1, -1, 12]:
		scene.set_value(1, 0, request)
		seen.append(scene.value(1, 0))
	tell("zero request ignored, negative clamps to zero, cannot revive", seen, [2, 2, hp, 0, 0])
	scene._old.free()
	scene.message.free()
	scene.sound.free()
	scene.free()
	f.free()
