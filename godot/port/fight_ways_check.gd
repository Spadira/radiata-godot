extends SceneTree
## Small rules of a fight, one by one, in a real room without figures:  -s port/fight_ways_check.gd [-- FILE]
## The camera that comes closer in a combo, the stick that drops an attack, the wish to guard, the halt of the world, fire, hits in the air, rewards by what is worn.
## FILE: how far the camera's target lay before Jack in a recording of the original, [record, cm] each, a record is two rounds.

const WORN := [81, 584, 586, 339]  # what Jack wears: a weapon first

var data := ProjectSettings.globalize_path("res://").path_join("../data")  # folder of the converted data
var wrong := 0  # how many tests failed


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## Jack and one enemy who does nothing.
func _fight() -> PortFight:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0], worn = WORN}, {who = 1020, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}], [1], 1, {}, false, PortState.new())
	(f.led.actor as PortFighter).blows.combo = [0, 1, 2, 3, 4]
	return f


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_camera()
	_stick()
	_guard()
	_blows()
	_rewards()
	print("fight_ways_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A combo of five unguarded blows, 40 rounds apart, then its end: zoom and way ahead behind each, and how long it stays.
func _camera() -> void:
	var f := _fight()
	var me := f.led.actor as PortFighter
	var seen := []
	for blow in 5:
		me.made = blow + 1
		me.met_open = true
		for i in 40:
			f._turn()
			if i == 11:
				seen.append([snappedf(f.camera.zoom, 0.001), snappedf(f.camera.ahead, 0.1)])
	tell("zoom and cm ahead 12 rounds after each blow", seen, [[1.0, 0.0], [1.08, 15.0], [1.24, 40.0], [1.56, 70.0], [2.1, 120.0]])
	for i in 60:                                         # it glides there
		f.look()
	var flat := f.target - me.at
	tell("the camera looks before him", [snappedf(flat.x * sin(me.heading) + flat.z * cos(me.heading), 0.1), snappedf(flat.y, 0.1)], [120.0, -100.0])
	me.made = 0
	for i in 17:
		f._turn()
	tell("17 rounds after the combo", snappedf(f.camera.zoom, 0.001), 2.1)
	for i in 13:                                         # the first of them only ends the waiting
		f._turn()
	tell("and 13 later, half way back", snappedf(f.camera.zoom, 0.001), snappedf(lerpf(2.1, 1, 13 / 24.0), 0.001))
	for i in 12:
		f._turn()
	tell("all the way back 42 rounds after the combo", [snappedf(f.camera.zoom, 0.001), snappedf(f.camera.ahead, 0.1)], [1.0, 0.0])
	me.made = 1
	f._turn()
	tell("a guarded blow does not count", f.camera.zoom, 1.0)
	for blow in 3:
		me.made = blow + 1
		me.met_open = true
		for i in 12:
			f._turn()
	var before := f.camera.zoom
	f.led = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor != me)[0]
	for i in 12:
		f._turn()
	tell("another one is led: half way back after 12 rounds", [snappedf(before, 0.01), snappedf(f.camera.zoom, 0.01)], [1.24, 1.12])
	f.led = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == me)[0]
	if OS.get_cmdline_user_args():
		_beside(JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])))
	f.free()


## A recorded second blow of a combo: cm ahead (and the zoom, where it was recorded) in each record from the one before it began, up to the way back.
func _beside(rows: Array) -> void:
	var f := _fight()
	var me := f.led.actor as PortFighter
	me.made = 1
	me.met_open = true
	for i in 20:
		f._turn()
	me.made = 2
	me.met_open = true
	var worst := 0.0
	var off := 0.0
	for r: Array in rows:
		f._turn()
		if r != rows[0]:                       # the first record is one round after the blow, each later one two rounds on
			f._turn()
		worst = maxf(worst, absf(f.camera.ahead - r[1]))
		if r.size() > 2:
			off = maxf(off, absf(f.camera.zoom - r[2]))
		print("    record %d: %.1f cm ahead, the original %.1f" % [r[0], f.camera.ahead, r[1]])
	print("    worst: %.2f cm, zoom %.4f" % [worst, off])
	tell("no record more than 3 cm or a zoom of 0.002 apart", [worst < 3, off < 0.002], [true, true])
	f.free()


## Walks up to the enemy; a stick that is pushed far at once drops that, one that is pushed slowly does not.
func _stick() -> void:
	for slow: bool in [false, true]:
		var f := _fight()
		var me := f.led.actor as PortFighter
		var foe := f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x != f.led)[0].actor as PortFighter
		me.at = foe.at + Vector3(0, 0, 900)
		me.heading = PI
		me.wish_heading = PI
		me.target = foe
		for i in 4:
			f.step()
		f.strike = true
		for i in 10:
			f.step()
		var walked := me.plan
		for i in 30:
			f.stick = Vector2(0.03 * (i + 1) if slow else 1.0, 0)
			f.step()
			if not slow and i == 1:
				break
		tell("circle, then the stick %s: the plan before and behind" % ("slowly" if slow else "at once"), [walked, me.plan], [PortFighter.APPROACH, PortFighter.APPROACH if slow else PortFighter.NO_PLAN])
		f.free()


## Cross has just been pressed: a blow is guarded already, though the movement has not begun, and the movement stands at once.
func _guard() -> void:
	var f := _fight()
	var me := f.led.actor as PortFighter
	var foe := f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x != f.led)[0].actor as PortFighter
	for i in 10:
		f.step()
	foe.at = me.at + Vector3(sin(me.heading), 0, cos(me.heading)) * 100
	var attack: Dictionary = foe.blows.attacks.values().filter(func(a: Dictionary) -> bool: return a.get("hits", []).any(func(h: Dictionary) -> bool: return int(h["damage"]) > 0))[0]
	var hit: Dictionary = attack["hits"].filter(func(h: Dictionary) -> bool: return int(h["damage"]) > 0)[0].duplicate()
	hit["bits"] = PortHarm.SURE
	f.cross = true
	f.step()
	tell("one round after cross: movement and state", [me.moves.now, me.state()], [PortFighter.STAND, 5])
	me.take(foe, hit, attack)
	tell("the blow was guarded", me.news[-1].how, PortHarm.GUARDED)
	f.step()
	tell("and the guard stands at once", [me.moves.now, me.moves.time >= 0], [PortFighter.GUARD, true])
	f.cross = false
	for i in 30:
		f.step()
	f.cross = true
	f.step()
	f.cross = false
	var lasts := 0
	while me.state() == 5 and lasts < 20:
		f.step()
		lasts += 1
	tell("let go at once, the wish counts for so many rounds more", lasts, 4)
	f.free()


## Misses, fire, blows in the air, barriers.
func _blows() -> void:
	var f := _fight()
	var me := f.led.actor as PortFighter
	var foe := f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x != f.led)[0].actor as PortFighter
	for i in 5:
		f.step()
	var attack: Dictionary = {kind = 0, target = 3, power = 1}
	for a: Dictionary in me.blows.attacks.values():
		if a.get("hits", []).any(func(h: Dictionary) -> bool: return int(h["damage"]) > 0):
			attack = a
			break
	var hit: Dictionary = attack["hits"].filter(func(h: Dictionary) -> bool: return int(h["damage"]) > 0)[0].duplicate(true)
	hit["bits"] = PortHarm.SURE
	hit["effects"] = [[PortEffects.BLAZING, 3.0, 0]]
	foe.values.record["hp"] = 5000
	foe.values.record["hp_most"] = 5000
	foe.effects.ailment = PortEffects.BLAZING
	foe.effects.lasted = 0
	foe._be_hurt(PortHarm.BURNT, 0, 0, false)
	tell("fire: he shows it", [foe.hurt, foe._comes[0] if foe._comes else 0], [PortFighter.SMARTS, PortFighter.HURTS] if foe.moves.has(PortFighter.HURTS) else [PortFighter.WELL, 0])
	foe.effects.ailment = 0
	foe.hurt = PortFighter.WELL
	foe._comes = []
	foe.hits = [[0, 0.0], [0, 0.0], [0, 0.0]]
	foe._one_more_in_a_row(PortHarm.OPEN, true)
	foe._one_more_in_a_row(PortHarm.GUARDED, true)
	tell("a blow taken and one guarded in the air", foe.hits, [[1, 75.0], [1, 75.0], [1, INF]])
	foe.beaten_by = null
	foe.effects.lose(1)
	tell("who lives was beaten by nobody", foe.beaten_by, null)
	foe.values.record["hp"] = 1
	foe.take(me, hit, attack)
	tell("the last blow was the leader's", [foe.defeated, foe.beaten_by == me], [true, true])
	f.free()


## What is worn makes the reward larger.
func _rewards() -> void:
	tell("100 with 15, 100 and 0 percent more", [PortRewards.raised(100, 15), PortRewards.raised(100, 100), PortRewards.raised(100, 0)], [114, 200, 100])
	var f := _fight()
	var me := f.led.actor as PortFighter
	var foe := f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x != f.led)[0] as PortFight.Fighter
	var r := PortRewards.new(PortState.new(), data)
	me.effects._own[PortRewards.MORE_DAGOLS] = 50.0
	tell("percent more dagols", r._helps(PortRewards.MORE_DAGOLS, f), 50)
	f.led.joined = true
	tell("but not of somebody a scene has brought", r._helps(PortRewards.MORE_DAGOLS, f), 0)
	f.led.joined = false
	(foe.actor as PortFighter).effects._own[PortRewards.MORE_DAGOLS] = 20.0
	r._state.leads = f.led.id
	tell("an enemy with it: at a defeat he counts as well, when the reward is paid only the party does", [r._helps(PortRewards.MORE_DAGOLS, f), r._helps(PortRewards.MORE_DAGOLS, f, true)], [70, 50])
	(foe.actor as PortFighter).effects._own.erase(PortRewards.MORE_DAGOLS)
	var one := {before = {hp_most = 9700, atk = 2, def = 8, eva = 40, luk = 28, hp_bonus = 500, hp_limit = 9999, luk_bonus = 3, atk_bonus = -5, eva_bonus = -999}}
	tell("the card of a level: what he had with the bonus, not below 0 and so 0 for the evasion of who is blind; then what the level brought", PortResultShow._on_card(one, {level = 2, hp_most = 9800, atk = 3, def = 10, eva = 44, luk = 30}).values(), [2, 9999, 1, 10, 4, 33])
	(foe.actor as PortFighter).defeated = true
	(foe.actor as PortFighter).taken["by"] = me
	r.collect(f)
	tell("poison made an end of him: no practice", r.practice, [0, 0, 0, 0])
	f.free()
