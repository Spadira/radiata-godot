extends "res://port/joins_check.gd"
## Effects as the pages and the numbers over the heads show them in a fight:  godot --headless -s port/menu_fight_check.gd
## The menu counts what commands have added for a time (Effect_RecordOf); a gain of 0 HP is shown as 0 (Fighter_GainHp); each thing that heals every second shows its own number (EffectOf_AutoCure_Tick);
## in a fight without consequences an ability chosen in the menu reaches the fighter all the same.

const FOE := 1020                  # any creature
const POWER := 26                  # effect: ATK
const NO_DEFENCE := 89             # effect: DEF 0
const LONG := 1200                 # rounds
const COMMANDED := 40              # ATK the command adds
const AUTO_CURE := 22              # ability: 10 HP a second at level 5
const STRENGTH := 1                # ability: ATK, 20 at level 5
const SUIT := 3                    # HP a second of the Recruitment Suit


## All of it.
func _run() -> void:
	var made := _fight(FOE)
	var f: PortFight = made[0]
	var jack: PortFighter = made[1]
	var s := f._state
	_shown(s, jack)
	_nothing(jack)
	_each(jack)
	_without(f, s)
	f.free()
	tell("with the fight gone: the menu takes the record alone", PortMenu.values_of(s, data, 1).bonus, {})
	print("menu_fight_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Attack, defence and HP on a page, before and after two commands.
func _shown(s: PortState, jack: PortFighter) -> void:
	var before := PortMenu.values_of(s, data, 1)
	jack.effects._begin(POWER, LONG << 16 | COMMANDED, PortEffects.COMMAND)
	var after := PortMenu.values_of(s, data, 1)
	tell("40 more ATK by a command: on the page", after.attack - before.attack, COMMANDED)
	tell("  the page and the fighter", after.attack, jack.values.attack)
	jack.effects._begin(NO_DEFENCE, LONG << 16, PortEffects.COMMAND)
	tell("DEF 0 by a command: on the page before, now", [PortShopPage.worn_defence(before) > 0, PortShopPage.worn_defence(PortMenu.values_of(s, data, 1))], [true, 0])


## A gain of 0, and what the last blow took: 0 counts, -1 is no blow at all.
func _nothing(jack: PortFighter) -> void:
	jack.news.clear()
	jack.effects.gain(0)
	tell("a gain of 0 is told", jack.news.map(func(d: Dictionary) -> int: return d.damage), [0])
	jack.news.clear()
	for pain: int in [-1, 0, 7]:
		jack.effects.pain = pain
		jack.effects._start([90, 0, 0], jack, 0, 0)
	tell("HP of the last blow: none yet, 0, 7", jack.news.map(func(d: Dictionary) -> int: return d.damage), [0, 7])


## The suit and the ability: two numbers each second, one after the other.
func _each(jack: PortFighter) -> void:
	var suit := 0
	for n in range(1, 1000):
		var t := jack.values.data.thing(n)
		if t and int(t["effect"]) == PortEffects.WORN << 12 | PortEffects.HEALS and int(t["whole"]) == SUIT:
			suit = n
	var worn := jack.values.worn
	jack.values.worn = [suit]
	jack.values.record["ability"] = AUTO_CURE
	jack.values.record["ability_level"] = 5
	jack.effects.renew()
	jack.news.clear()
	for i in 60:
		jack.effects.tick()
	tell("suit and ability heal: two numbers", jack.news.map(func(d: Dictionary) -> int: return d.damage), [SUIT, 10])
	jack.values.worn = worn


## The fighter has a record of his own; the ability is chosen in that of the game.
func _without(f: PortFight, s: PortState) -> void:
	var field := PortField.new()
	field.state = s
	field.data = data
	field.fight = f
	var own := s.records[1] as Dictionary
	own["ability"] = 0
	own["ability_level"] = 0
	PortBonus.renew(s, data, 1, true)
	f.led.values.record = own.duplicate()
	f.led.values.record["hp"] = 5
	f.led.values.reckon()
	var before := f.led.values.attack
	own["ability"] = STRENGTH
	own["ability_level"] = 5
	PortBonus.renew(s, data, 1, true)
	PortFightPause.renew(field, f.led)
	tell("no consequences: ATK by an ability chosen now, which ends the same effect of the command; his HP stay, those of the game do not count", [f.led.values.attack - before, f.led.values.record["hp"]], [20 - COMMANDED, 5])
	tell("  the page shows the HP of the fighter", int(PortMenu.values_of(s, data, 1).record["hp"]), 5)
	field.free()
