extends "res://port/fight_rules_check.gd"
## The leader of the party and the one the player leads are two when the lead has gone to a companion: which of them the story, the enemies and the pictures mean then:  -s port/heads_check.gd
## In the original they are always the same one. Story and enemies mean the leader of the party, buttons and pictures the one who is led.

const GANZ := 2                    # the companion
const STONE := 4025                # a missile that begins above the leader


## All of them, one after the other.
func _go() -> void:
	await process_frame
	_falls()
	_goes_on()
	_loses_hp()
	_stone()
	_friendship()
	_sight()
	_cheers()
	print("heads_check: %d WRONG" % wrong)
	quit(int(wrong > 0))


## A fight that has begun, with the lead at the companion: [fight, Jack, companion]. rules: how it ends.
func _led(rules: Array) -> Array:
	var f := _fight()
	f.played = PortPlayed.open(f, f._state, data)
	f.end = PortFightEnd.new(rules)
	f.step()
	f.played.hand(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == GANZ)[0])
	return [f, _one(f, 1), _one(f, GANZ)]


## He is defeated and has faded.
func _fall(a: PortFighter) -> void:
	a.values.record["hp"] = 0
	a.defeated = true
	a.gone = true
	a.shown = false


## The scenes 435 to 437 are won by 9 and lost by 3: when Jack falls it is a loss at once, whoever still stands. The same for the other rules that name the defeat of the player's fighter.
func _falls() -> void:
	for rule: Array in [[3, 0], [14, 9999], [15, 9999], [21, 9999], [22, 9999], [37, 0]]:
		var x := _led([[9, 0], rule, [0, 0]])
		var before: int = x[0].end.step(x[0])
		_fall(x[1])
		tell("Jack falls while a companion is led, rule %d: before, and then" % rule[0], [before, x[0].end.step(x[0])], [0, PortFightEnd.LOST + rule[0]])
		x[0].free()


## Against creatures there is no such rule: the companion fights on, and Jack can be brought back. When he falls too the game is over.
func _goes_on() -> void:
	var x := _led(PortFightEnd.WILD)
	_fall(x[1])
	var alone: int = x[0].end.step(x[0])
	_fall(x[2])
	tell("against creatures: Jack falls, then the companion who is led", [alone, x[0].end.step(x[0])], [0, PortFightEnd.DEFEATED])
	x[0].free()


## Rule 16: the leader has lost HP. Enemies aim at Jack, so his count, and those of the one who is led; those of a third do not.
func _loses_hp() -> void:
	var seen := []
	for who: int in [1, GANZ, GOBLIN]:
		var x := _led([[0, 0], [0, 0], [16, 0]])
		_one(x[0], who).effects.lose(1)
		seen.append(x[0].end.step(x[0]))
		x[0].free()
	tell("rule 16 after a loss of Jack, of the companion who is led, of an enemy", seen, [PortFightEnd.THIRD + 16, PortFightEnd.THIRD + 16, 0])


## The falling stone begins 1000 above the leader of the party.
func _stone() -> void:
	var x := _led(PortFightEnd.USUAL)
	x[1].at = Vector3(300, 0, 0)
	x[2].at = Vector3(-300, 0, 0)
	var m := PortMissiles.Missile.new()
	m.owner = _one(x[0], GOBLIN)
	m.target = x[2]
	m.way = {"turns": {"from": ["leader", [0.0, -1000.0, 0.0]]}}
	PortMissileFlight.begin(m, x[0])
	tell("missile %d begins above Jack" % STONE, m.at, Vector3(300, -1000, 0))
	x[0].free()


## Fighter_AddFriendship: a companion who is defeated minds it, also when the player has led him; the leader of the party has no friendship with himself.
func _friendship() -> void:
	var seen := []
	for who: int in [1, GANZ]:
		var x := _led(PortFightEnd.USUAL)
		var s: PortState = x[0]._state
		var r := PortRewards.new(s, data)
		r.start(x[0])
		var had: int = PortRecords.of(s, data, who)["affection"]
		_fall(_one(x[0], who))
		r.collect(x[0])
		seen.append(int(PortRecords.of(s, data, who)["affection"]) - had)
		x[0].free()
	tell("friendship after a defeat of Jack, of the companion who is led", seen, [0, -25])


## Only the blindness of the one who is led makes the picture coarse; it goes and comes with the lead, and does not stay behind.
func _sight() -> void:
	var x := _led(PortFightEnd.USUAL)
	var f: PortFight = x[0]
	var home := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 1)[0] as PortFight.Fighter
	var seen := []
	x[1].effects.ailment = PortSigns.BLIND
	f.signs.step()
	seen.append(f.signs.blinded)
	var companion := f.led
	f.played.hand(home)
	seen.append(f.signs.blinded)
	f.played.hand(companion)
	seen.append(f.signs.blinded)
	x[1].effects.ailment = 0
	f.signs.step()
	f.played.hand(home)
	seen.append(f.signs.blinded)
	tell("Jack is blind: a companion leads, Jack, the companion again, and Jack when he is cured", seen, [false, true, false, false])
	f.free()


## Fight_AfterScene: the player's own fighter stays and takes his pose even without HP. He has faded meanwhile, so he is there again.
func _cheers() -> void:
	var x := _led(PortFightEnd.USUAL)
	_fall(x[1])
	x[1].clear = 0.0
	x[0].played.close()
	var show := PortResultShow.new(x[0], data, {}, PortSound.new(), Mods.new(data.path_join("../mods"), false), false, x[0]._state, true)
	tell("the fight is over: Jack is seen again, and whole", [x[1].shown, x[1].clear], [true, 1.0])
	show.free()
	x[0].free()
