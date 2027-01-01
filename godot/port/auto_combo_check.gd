extends "res://port/fight_rules_check.gd"
## The computer leads Jack: he strikes the combo the player has built to its end, with every kind of weapon, also when a blow meets nobody:  -s port/auto_combo_check.gd
## Before, a two-handed weapon and a spear never struck a third blow and an axe never a fifth, whatever was chosen.

const COMBOS := [[0], [5, 5], [8, 0, 1], [2, 4, 6, 8], [0, 1, 2, 3, 4], [9, 8, 7, 6, 5], [0, 0, 0, 0, 0]]
const LARGE := 1015                # not thrown over by every blow
const LONG := 1500                 # rounds for each combo
const FAR := 700.0                 # so far no blow of his reaches


## A fight in which the computer leads Jack against somebody who only stands there: [fight, Jack, the other].
func _led() -> Array:
	var f := _fight([LARGE])
	for o in f.fighters:
		if o.id == 2:                                        # nobody else shall help
			o.actor.shown = false
	PortExtras.lead_others = true
	f.played = PortPlayed.open(f, f._state, data)
	f.played.set_auto(true, true)
	return [f, f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 1)[0], f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 1)[0]]


## Puts this weapon into his hands and this combo into his head, with dice that repeat.
func _give(x: Array, weapon: int, combo: Array) -> void:
	var a := x[1].actor as PortFighter
	while a.striking:                                    # the combo of before
		x[0].step()
	x[1].values.dress([weapon])
	x[0].refit(x[1], data, Mods.new(data.path_join("../mods"), false), 0)
	a.blows.combo = combo + range(5 - combo.size()).map(func(_i: int) -> int: return -1)
	x[0].played.other_weapon(x[1])
	a.brain.dice.seed = hash([weapon, combo])
	seed(hash([weapon, combo]))


## Plays and gives [how often he struck it whole, how often he left off]. leaps: the other is out of reach once a combo has begun.
func _play(x: Array, combo: Array, leaps: bool) -> Array:
	var a := x[1].actor as PortFighter
	var b := x[2].actor as PortFighter
	var out := [0, 0]
	var place := b.at
	var last := []                                       # movement and time of the round before
	var made := 0                                        # blows of the combo at hand
	for i in LONG:
		for o: PortFight.Fighter in [x[1], x[2]]:
			o.values.record["hp"] = o.values.most_hp()
		a.volty.points = 0                               # none of his own blows behind it
		x[0].step()
		if a.striking:
			made = a.made
			last = [a.moves.now, a.moves.time]
			if leaps:
				b.at = a.at + Vector3(FAR, 0, 0)
		elif made:
			out[0] += int(made == combo.size())
			if made < combo.size() and not a.hurt:
				out[1] += 1
				print("  left off %s behind blow %d in round %d; no target at its beginning: %s, now: %s, guarded: %s, ailment %d, last movement %d at %.1f" % [combo, made, i, a.brain.struck_at == null, a.target == null, a._stopped, a.effects.ailment, last[0], last[1]])
			made = 0
			b.at = place
	return out


## All weapons with all combos.
func _whole() -> void:
	var weapons := []
	var all := PortFightData.new(data)
	for kind in [1, 2, 3, 4]:
		weapons.append(range(1, 700).filter(func(n: int) -> bool: return int(all.thing(n).get("weapon", {}).get("sort", 0)) == kind)[0])
	for leaps: bool in [false, true]:
		var x := _led()
		for kind in 4:
			var bad := []
			for combo: Array in COMBOS:
				_give(x, weapons[kind], combo)
				var got := _play(x, combo, leaps)
				if got[0] < 1 or got[1]:
					bad.append([combo, got])
			tell("weapon of kind %d, %s: combos he does not strike to their end" % [kind + 1, "blows that miss" if leaps else "blows that meet"], bad, [])
		x[0].free()


## The other has no HP left after the first blow: the combo ends there, without a volty blow into the air.
func _nobody_left() -> void:
	var x := _led()
	var a := x[1].actor as PortFighter
	_give(x, 106, [0, 1, 2, 3, 4])
	var most := 0
	for i in LONG:
		a.volty.points = 100
		if a.striking:
			x[2].values.record["hp"] = 0
		x[0].step()
		most = maxi(most, a.made)
		if most and not a.striking:
			break
	tell("the other has fallen: blows of the combo", most, 1)
	x[0].free()


## Everything, then the verdict.
func _go() -> void:
	await process_frame
	_whole()
	_nobody_left()
	print("auto_combo_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
