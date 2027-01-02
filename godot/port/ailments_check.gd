extends "res://port/hits_check.gd"
## What hits and things do to somebody for a time: ailments, death at once, Last Resort, critical hits, and what a hit of a volty attack leaves out.
## Each line holds what Effect_Start, Ailment_Works, Stats_Defence, Fighter_TakeHit, Fighter_MotionChanged and Fighter_Kill of the game do.

const SECOND := 60  # rounds
const HARD := 20000  # attack value with which death at once always works


## All of them.
func _go() -> void:
	await process_frame
	_dice(0.5)
	_same_again()
	_one_of_each_hit()
	_in_a_link()
	_last_resort()
	_critical()
	_cut_short()
	_volty_blast()
	_guard_left()
	_defeat_not_passed_on()
	_at_once()
	_at_once_in_combo()
	_largest_counts()
	_told_on_the_card()
	_doses()
	_status_cure()
	_halt()
	_changed_in_menu()
	_flight()
	_told_stronger()
	_without_damage()
	_clear_again()
	_copies()
	_back_again()
	_folders()
	print("ends: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Alternate data roots in one process. Use an unused item to avoid launching a battle effect.
func _folders() -> void:
	var x := _made()
	var f: PortFight = x[0]
	var original := f.missiles._folder
	for label: String in ["A", "B", "A"]:
		var folder := "user://audit_fight_" + label
		PortKnown._all[folder + "/battle/command_names.json"] = {"1": [label, "long"]}
		PortKnown._all[folder + "/battle/command_notes.json"] = {"1": label}
		PortKnown._all[folder + "/battle/rewards.json"] = {"words": [label]}
		PortKnown._all[folder + "/battle/used_things.json"] = {"attacks": {"831": {"target": 1, "label": label}}}
		PortKnown._all[folder + "/scripts/trade.json"] = {"abilities": {"1": [label]}}
		for file: String in ["own_effects", "own_glides", "feet_off"]:
			PortKnown._all[folder + "/battle/" + file + ".json"] = {"label": label}
		var tables := PortLasting.new(folder, f)
		tell("motion tables from " + label, [tables._all.get("label"), tables._glides.get("label"), tables._steps.get("label")], [label, label, label])
		f.missiles._folder = folder
		PortEffects.read(folder)
		var s := PortThingShow.open(f, x[1], x[1], 831, false)
		var line := PortFightMenu.said_of(folder, 1)
		tell("battle data from " + label, [PortFightMenu.word(folder, 0, ""), line, PortFightMenu.said_of(folder, 1), s._attack.get("label"), PortEffects._abilities["1"]], [label, [label, "long", label], [label, "long", label], label, [label]])
	f.missiles._folder = original
	PortEffects.read(original)
	f.free()


## All dice fall like this from now on, 0 to below 1.
func _dice(at: float) -> void:
	PortHarm.luck = func() -> float: return at


## Two blows of one combo that may kill at once: the stronger one is kept, whichever came first.
func _largest_counts() -> void:
	var x := _made()
	var got := []
	for two: Array in [[300, 900], [900, 300]]:
		x[1].effects.deadly = {}
		x[3].values.resist[PortEffects.DEFEATED - 1] = 0
		for attack: int in two:
			x[3].effects.start([20, 0, 0.0], x[1], 1, attack)
		got.append(x[1].effects.deadly.get(x[3]))
	tell("death at once, two blows of a combo: the attack value that counts", got, [900, 900])
	x[0].free()


## The card about an enemy: his weapon and an ability that takes HP stand on it beside what his blows do.
func _told_on_the_card() -> void:
	var x := _made()
	var foe: PortFighter = x[3]
	foe.values = foe.values.duplicate() if foe.values.has_method("duplicate") else foe.values
	var does := func() -> Array: return [", ".join(PortEnemyCard.can_do(foe)).contains("Steal HP"), ", ".join(PortEnemyCard.can_do(foe)).contains("Death")]
	var got := [does.call()]
	foe.values.record["ability"] = 30
	foe.values.record["ability_level"] = 3
	got.append(does.call())
	foe.values.weapon = {"effect": PortEffects.WEAPON << 12 | 20}
	got.append(does.call())
	foe.values.weapon = {"effect": PortEffects.WORN << 12 | 20}
	got.append(does.call())
	tell("the card, Steal HP and Death: as he is, with the ability, with a deadly weapon, with one that helps its bearer", got, [[false, false], [true, false], [true, true], [true, false]])
	x[0].free()


## What he has already does not begin anew; another one takes its place.
func _same_again() -> void:
	var x := _made()
	var foe: PortFighter = x[3]
	foe.effects.fall_ill(PortEffects.PARALYZED, -1.0)
	foe.effects.lasted = 100
	tell("the same ailment again: has it taken hold, how long he has it", [foe.effects.fall_ill(PortEffects.PARALYZED, -1.0), foe.effects.lasted], [false, 100.0])
	tell("another one", [foe.effects.fall_ill(PortEffects.POISONED, -1.0), foe.effects.ailment], [true, PortEffects.POISONED])
	x[0].free()


## Two ailments in one hit: the first that takes hold is the only one.
func _one_of_each_hit() -> void:
	var x := _made()
	var blow := _blow_of(x[1])
	blow[0]["effects"] = [[PortEffects.PARALYZED, 0, -1.0], [PortEffects.POISONED, 0, -1.0]]
	x[3].take(x[1], blow[0], blow[1])
	tell("two ailments in one hit", x[3].effects.ailment, PortEffects.PARALYZED)
	x[0].free()


## In a link at work half of what takes hold fails, death at once too.
func _in_a_link() -> void:
	var x := _made()
	var foe: PortFighter = x[3]
	var link := PortLinks.Link.new()
	foe.link = link
	foe.values.resist[PortEffects.DEFEATED - 1] = 0
	var got := []
	for at: float in [0.0, 0.5]:
		for begun in [false, true]:
			link.taken_in = begun
			_dice(at)
			x[1].effects.deadly = {}
			foe.effects.start([20, 0, 0.0], x[1], 1, HARD)
			got.append(x[1].effects.deadly.has(foe))
	tell("death at once in a link: low dice before and in its work, high dice", got, [true, false, true, true])
	_dice(0.5)
	foe.link = null
	x[0].free()


## Effect 89: no defence at all, whatever he wears; afterwards all of it is back.
func _last_resort() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var before := me.values.defence
	me.effects._begin(89, 10 << 16)
	tell("Last Resort: defence", me.values.defence, 0)
	for i in 10:
		me.effects.tick()
	tell("and afterwards", me.values.defence == before and before > 0, true)
	x[0].free()


## A missile makes no critical hit and leaves the one of the combo to him; 10 become 13.
func _critical() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	me.values.sharp = 500
	var blow := _blow_of(me)
	x[3].take(me, blow[0], blow[1], false, me.at)
	tell("a missile: critical, and the critical hit of his combo used up", [x[3].news[-1].critical, me.had_critical], [false, false])
	x[3].take(me, blow[0], blow[1])
	tell("a blow", [x[3].news[-1].critical, me.had_critical], [true, true])
	tell("a critical 10", int(10 * PortHarm.CRITICAL), 13)
	x[0].free()


## A blow of exactly 100 that is critical, or lessened by an element: the console counts in single floats and cuts, so that both end one point lower than on paper.
func _cut_short() -> void:
	var came := []
	for how: String in ["plain", "critical", "less"]:
		var x := _made()
		var me: PortFighter = x[1]
		var blow := _blow_of(me)
		blow[0]["damage"] = 5                                # by the attack alone
		blow[0]["power"] = 1
		blow[1] = blow[1].duplicate()
		blow[1]["element"] = 1
		me.values.attack = 100
		me.values.extra = 0
		me.values.sharp = 500 if how == "critical" else -500
		x[3].values.element_worn = 0
		if how == "less":
			x[3].effects._himself[PortFighter.ELEMENTS_LESS[1]] = 10.0
		x[3].take(me, blow[0], blow[1])
		came.append(x[3].news[-1].damage)
		x[0].free()
	tell("100 plain, critical, with 10 percent less", came, [100, 139, 89])


## A hit of a volty blast counts nowhere.
func _volty_blast() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var foe: PortFighter = x[3]
	var blow := _blow_of(me)
	me.effects.pain = 77777
	var notes := func() -> String: return str([foe.hits, foe.taken["count"], me.given["damage"], foe.counted, me.effects.pain, me.volty.points, foe.volty.points, me.met_open and foe.hits[0][0] > 0])
	var before: String = notes.call()
	foe.take(me, blow[0], blow[1], true)
	tell("a hit of a volty blast: what is noted", notes.call() == before, true)
	foe.take(me, blow[0], blow[1])
	tell("a blow is noted", notes.call() == before, false)
	x[0].free()


## Whoever leaves his guard has no guarded hits in a row any more.
func _guard_left() -> void:
	var x := _made()
	var foe: PortFighter = x[1]
	foe.moves.begin(PortFighter.GUARD)
	foe.slide([])
	foe.hits[1] = [2, 75.0]
	foe.slide([])
	var on_guard: int = foe.hits[1][0]
	foe.moves.begin(PortFighter.STAND)
	foe.slide([])
	tell("guarded hits in a row on guard and behind it", [on_guard, foe.hits[1][0]], [2, 0])
	x[0].free()


## Effect 74 passes his ailment on to the striker, but not his defeat.
func _defeat_not_passed_on() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var foe: PortFighter = x[3]
	var blow := _blow_of(me)
	foe.effects._own[74] = 100.0
	_dice(0.95)
	foe.effects.fall_ill(PortEffects.POISONED, -1.0)
	foe.take(me, blow[0], blow[1])
	tell("poison is passed on", me.effects.ailment, PortEffects.POISONED)
	me.effects.cure()
	foe.effects.cure()
	foe.values.record["hp"] = 1
	foe.take(me, blow[0], blow[1])
	foe.take(me, blow[0], blow[1])
	tell("defeat is not", [foe.effects.ailment, me.effects.ailment], [PortEffects.DEFEATED, 0])
	_dice(0.5)
	x[0].free()


## Death at once: no number, no fall, he stands still and fades; it counts for the one who did it.
func _at_once() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var foe: PortFighter = x[3]
	var told := foe.news.size()
	var was := foe.moves.now
	me.effects.deadly[foe] = HARD
	me.effects.kill()
	tell("death at once: defeated, numbers shown, by whom", [foe.defeated, foe.news.size() - told, foe.beaten_by == me], [true, 0, true])
	var time: float = foe.moves.time
	for i in 10:
		foe.suffer()
	tell("he does not fall, and stands still", [foe.moves.now, foe.moves.time], [was, time])
	var blow := _blow_of(me)
	foe.take(me, blow[0], blow[1])
	tell("a further blow does not throw him", foe.moves.now, was)
	for i in 3 * SECOND:
		foe.suffer()
	tell("he has faded", [foe.gone, foe.shown], [true, false])
	x[2].effects.deadly[me] = HARD
	x[2].effects.kill()
	for i in 3 * SECOND:
		me.suffer()
	tell("the one who is led stays to be seen", [me.defeated, me.gone, me.shown], [true, true, true])
	x[0].free()


## The combo is over where the movement asks for the next blow and none comes, not only when the movement ends.
func _at_once_in_combo() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var foe: PortFighter = x[3]
	var asks := -1.0
	for n: int in range(PortVolty.BLOW):                 # one of his attacks whose movement asks for whichever comes next
		for o: Array in me.blows.orders.get(PortBlows.motion(n), []):
			if asks < 0 and o[1] == PortBlows.NEXT and o[3] == 255 and o[0] > 0 and me.moves.has(PortBlows.motion(n)):
				asks = o[0]
				me._strike(n, 0)
	me.effects.deadly[foe] = HARD
	var was := maxf(asks - 1, 0)
	me.moves.time = asks
	me._blow_goes_on(was)
	tell("no next blow asked for: dead before the movement ends", [asks > 0, foe.defeated, me.moves.ended], [true, true, false])
	x[0].free()


## Effect 56 gives its first dose at once, nine in 180 rounds; effect 55 shows its number at full HP too.
func _doses() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	me.values.record["hp"] = 1
	me.effects.start([PortEffects.THING << 12 | 56, 180, 0.0])
	var first := me.news.size()
	me.effects.tick()
	var at_once := me.news.size() - first
	for i in 4 * SECOND:
		me.effects.tick()
	tell("effect 56: doses in the first round and in all", [at_once, me.news.size() - first], [1, 9])
	me.values.record["hp"] = me.values.most_hp()
	var doses := []
	for duration in [47, 23]:
		me.effects.start([PortEffects.THING << 12 | 56, duration, 0.0])
		var ticks := []
		for i in duration + 1:
			var prior := me.news.size()
			me.effects.tick()
			if me.news.size() > prior:
				ticks.append(i + 1)
		doses.append(ticks)
	tell("slow healing starts immediately regardless of duration", doses, [[1, 21, 41], [1, 21]])
	me.effects._own[55] = 5.0
	first = me.news.size()
	for i in SECOND + 1:
		me.effects.tick()
	tell("effect 55 at full HP: numbers", me.news.size() - first, 1)
	x[0].free()


## Status Cure (effect 54) is looked at in every round: chosen or lent while he is ill it cures as well, and once it is gone it no longer does (EffectOf_StatusCure_Tick).
func _status_cure() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var ill := func(rounds: int) -> Array:
		var seen := []
		for i in rounds:
			me.effects.tick()
			if me.effects.ailment == 0:
				seen.append(i)
				break
		return seen
	me.effects.fall_ill(PortEffects.CONFUSED, -1.0)
	ill.call(20)
	me.effects._own[54] = 100.0
	tell("effect 54 chosen while he is ill: the round he is well in", ill.call(150), [100])
	me.effects.cure()
	me.effects._own[54] = 100.0
	me.effects.fall_ill(PortEffects.CONFUSED, -1.0)
	ill.call(20)
	me.effects._own.erase(54)
	tell("effect 54 taken off while he is ill: never", ill.call(150), [])
	me.effects.cure()
	x[0].free()


## While the world halts for a blow the numbers and bars stand as well, and nothing slides between the pictures (Time_DrawStandstill, Animations_Update).
func _halt() -> void:
	var x := _made()
	var show := PortFightShow.open(ProjectSettings.globalize_path("res://").path_join("../data"), Mods.new("", false), x[0], PortSound.new())
	root.add_child(show)
	var got := []
	for still: bool in [true, false]:
		show.step(still)
		var p := show.flat.things[0].pieces[0]
		p.was[0] = p.at + Vector2(7, 7)                  # as if it had come from there in the round before
		show.step(true)
		got.append(p.was[0] == p.at and not show.flat._moved)
	tell("halt of a blow: nothing slides between the pictures", got, [true, true])
	var steps := []
	for t in show.flat.things:
		steps.append(t.runs.values().map(func(r: Variant) -> float: return r.time))
	show.step(true)
	var held := show.flat.things.map(func(t: PortFlat.Thing) -> Array: return t.runs.values().map(func(r: Variant) -> float: return r.time))
	tell("and no movement goes on", held == steps, true)
	show.free()
	x[0].free()


## Things and abilities changed in the menu of a fight: who is blind has his evasion and luck back after the cure, and a chosen ability does not add to the same effect of a command.
func _changed_in_menu() -> void:
	var state := PortState.new()
	var folder := ProjectSettings.globalize_path("res://").path_join("../data")
	var r := PortRecords.of(state, folder, 1)
	PortBonus.renew(state, folder, 1)
	var well := [r["eva_bonus"], r["luk_bonus"]]
	r["ailment"] = PortEffects.BLIND
	state.flags[PortState.FIGHT_ON] = 1
	PortBonus.renew(state, folder, 1)
	tell("blind, something changed in the menu of a fight: the record keeps its bonus, for the fight takes it off itself", [r["eva_bonus"], r["luk_bonus"]], well)
	state.flags[PortState.FIGHT_ON] = 0
	PortBonus.renew(state, folder, 1)
	tell("and behind the fight, still blind: he has neither", [r["eva_bonus"] < -900, r["luk_bonus"] < -900], [true, true])
	var x := _made()
	var me: PortFighter = x[1]
	var strong := 0                                      # an ability that raises the attack
	for n: String in PortEffects._abilities:
		if PortEffects._abilities[n] and int(PortEffects._abilities[n][0]) == 26:
			strong = int(n)
	var before: int = me.values.bonus.get("atk", 0)
	me.effects._begin(26, 60 << 16 | 40, PortEffects.COMMAND)
	var raised: int = me.values.bonus.get("atk", 0) - before
	me.effects.renew()
	var kept: int = me.values.bonus.get("atk", 0) - before
	me.values.record["ability"] = strong
	me.values.record["ability_level"] = 5
	me.effects.renew()
	tell("effect 26 of a command: at first, after a change of things, after an ability with the same effect was chosen", [strong > 0, raised, kept, me.values.bonus.get("atk", 0) - before], [true, 40, 40, 0])
	x[0].free()


## Only living enemies count for the way out, and without any there is none.
func _flight() -> void:
	var x := _made()
	x[1].values.record["level"] = 20
	x[3].values.record["level"] = 50
	x[4].values.record["level"] = 1
	var foe: PortFight.Fighter = x[0].fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor == x[3])[0]
	var number := foe.id
	foe.id = 2000
	tell("a helper does not raise the escape threshold", PortFightThing.chance_to_flee(x[0], x[1]), 100)
	foe.id = number
	var hp: int = x[3].values.record["hp"]
	x[3].values.record["hp"] = 0
	tell("zero HP before the defeat motion", PortFightThing.chance_to_flee(x[0], x[1]), 100)
	x[3].values.record["hp"] = hp
	var all := [PortFightThing.chance_to_flee(x[0], x[1])]
	x[3].defeated = true
	all.append(PortFightThing.chance_to_flee(x[0], x[1]))
	x[4].defeated = true
	all.append(PortFightThing.chance_to_flee(x[0], x[1]))
	tell("percent to flee: a strong one lives, only a weak one, nobody", all, [90, 100, 0])
	x[0].free()


## He says that he has become stronger only when it was so.
func _told_stronger() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var got := []
	for effect: int in [26, 89]:
		me.effects.felt = 0
		me.effects.start([effect, 10 << 16 | 5, 0.0], x[2])
		got.append(me.effects.felt)
	me.link = PortLinks.Link.new()
	me.effects.felt = 0
	me.effects.start([26, 10 << 16 | 5, 0.0], x[2])
	got.append(me.effects.felt)
	tell("stronger: by effect 26, by Last Resort, by 26 in a link", got, [PortEffects.STRONGER, 0, 0])
	me.link = null
	x[0].free()


## A hit without damage has met him and is counted, but is none in a row.
func _without_damage() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var foe: PortFighter = x[3]
	var blow := _blow_of(me)
	blow[0]["damage"] = 0
	foe.take(me, blow[0], blow[1])
	tell("a hit without damage: met, counted, in a row, noted", [me._met, foe.counted[0], foe.hits[0][0], foe.taken["count"]], [true, 1, 0, 0])
	x[0].free()


## No longer confused: a target of his own side is let go, an enemy stays.
func _clear_again() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var got := []
	for whom: PortFighter in [x[2], x[3]]:
		me.effects.fall_ill(PortEffects.CONFUSED, -1.0)
		me.target = whom
		me.effects.cure()
		got.append(me.target == whom)
	tell("confusion ends: does he keep his friend, his enemy as target", got, [false, true])
	x[0].free()


## The person himself has his ability; a copy of him shares it beside him, but has none without him (Effect_AddAbility starts it for the first only, Fighter_HasEffect looks for the person).
func _copies() -> void:
	var x := _made()
	var foe: PortFighter = x[4]
	var number := ""
	for n: String in PortEffects._abilities:
		var of: Array = PortEffects._abilities[n]
		if of and not PortEffects.RAISES.has(int(of[0])) and PortEffects._of_level(of, 5):
			number = n
			break
	var effect := int(PortEffects._abilities[number][0])
	foe.values.record["ability"] = int(number)
	foe.values.record["ability_level"] = 5
	var got := []
	for there: Array in [[0], [1, 0], [1]]:                # who comes; the first of them is asked
		foe.copy = there[0]
		foe.effects._own = {}
		foe.effects.begin(foe, 0, 0, PortFight.is_bare(210, foe.copy, there.map(func(k: int) -> Dictionary: return {who = 210, copy = k}), null))
		got.append(foe.effects.has(effect))
	tell("an ability: the person, his copy beside him, his copy alone", got, [true, true, false])
	x[0].free()


## Defeated while blind and with his values raised, then brought back: he is as he was before all of it.
func _back_again() -> void:
	var x := _made()
	var me: PortFighter = x[2]
	var of := func() -> Array: return [me.values.with_bonus("eva"), me.values.with_bonus("luk"), me.values.with_bonus("atk"), me.values.defence]
	var was: Array = of.call()
	me.effects.fall_ill(PortEffects.BLIND, PortEffects.SURELY)
	me.effects._begin(26, 600 << 16 | 40)
	me.effects._begin(89, 600 << 16)
	tell("blind, ATK raised, Last Resort: are all four values others", range(4).map(func(i: int) -> bool: return of.call()[i] != was[i]), [true, true, true, true])
	me.die()
	tell("defeated: his ailment, his values", [me.effects.ailment, of.call()], [PortEffects.DEFEATED, was])
	me.come_back(10)
	tell("brought back: his ailment, his values, what still runs", [me.effects.ailment, of.call(), me.effects._for_a_time.size()], [PortEffects.WELL, was, 0])
	x[0].free()
