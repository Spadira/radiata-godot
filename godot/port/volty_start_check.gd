extends "res://port/link_rules_check.gd"
## When a volty attack may begin: by the pad only for who could strike now, by a script out of whatever he is doing, at once for Jack's side, 300 rounds after the sign of a full gauge for the others (Fight_CanBlast, Fighter_CanBreakOff, the end of
## Fighter_MindUpdate):  -s port/volty_start_check.gd

const MARK := 11  # the movement a set holds exactly when he has a volty attack
const WITH_ONE := 2  # a person with a volty attack, here as an opponent


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_sets()
	for what: String in ["stands", "strikes", "dodges", "flinches", "flies", "lies", "stands up"]:
		_out_of(what)
	_round_by_round()
	_untouched()
	_confused_asks()
	_just_full()
	_not_when_defeated()
	_held_from_before()
	_opponent()
	_asked_before_the_sign()
	_saves()
	_shared()
	_parts()
	print("ends: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Whoever has the attack has the movement the original asks for, and nobody else.
func _sets() -> void:
	var x := _linked(0)
	var same: Array = x.slice(2).map(func(f: PortFighter) -> bool: return PortBlast.has(f) == f.moves.has(MARK))
	tell("the movement %d goes with the attack" % MARK, same.count(false), 0)
	x[0].free()


## Brings the leader into something. true = he is in it.
func _bring(x: Array, what: String) -> bool:
	var me: PortFighter = x[2]
	match what:
		"strikes":
			x[6].at = me.at + Vector3(0, 0, 150)                 # near enough for a blow
			me.blows.combo = [0, 1, 2]                           # without a saved game he has none
			x[0].strike = true
			for i in 60:
				if me.striking:
					break
				x[0].step()
			return me.striking
		"dodges":
			me.dodge()
			x[0].step()
			x[0].step()
			return me.dodging or me._dodge != PortFighter.NONE
		"flinches":
			me._be_hurt(PortHarm.FLINCHES, 0, 0, false)
			x[0].step()
			return me.hurt == PortFighter.FLINCHES
		"flies":
			me.throw_with(12.0, 0.9, 0.0)
			for i in 8:
				x[0].step()
			return me.hurt == PortFighter.FALLS and me._high() > 1
		"lies", "stands up":
			me.throw_down(true)
			var wanted := PortFighter.LIES if what == "lies" else PortFighter.RISES
			for i in 400:
				if me.hurt == wanted:
					return true
				x[0].step()
			return false
	return me.hurt == PortFighter.WELL


## Square and cross with a full gauge while he is in it: standing the attack begins in that round, and afterwards he stands on the floor and can do everything again. In anything else
## the press is lost: PadBrain_Update passes it on only when Fighter_CanAttack says yes, although Fight_CanBlast would let it begin.
func _out_of(what: String) -> void:
	var x := _linked(0)
	for i in 5:
		x[0].step()
	_ready_to_blast(x)
	var me: PortFighter = x[2]
	var ready := _bring(x, what)
	x[0].cross = true
	x[0].square = true
	x[0].step()
	var began: bool = x[0].blast != null and x[0].blast.by == me
	x[0].cross = false
	x[0].square = false
	if what != "stands":
		var later := false
		for i in 200:
			x[0].step()
			later = later or x[0].blast != null
		tell("he %s: ready, the volty attack begins at once, later, the gauge" % what, [ready, began, later, int(me.gauge) >= 100], [true, false, false, true])
		x[0].free()
		return
	for i in PortBlast.LONGEST:
		if not x[0].blast:
			break
		x[0].step()
	x[0].step()
	tell("he %s: ready, begins at once, then well, on the floor, gauge" % what, [ready, began, me.hurt, absf(me._high()) < 0.5, me.push.flies(), int(me.gauge)], [true, true, PortFighter.WELL, true, false, 0])
	x[0].free()


## The table of the hands: square and cross so many rounds before or behind the end of what he does. Before it the press is lost and nothing of it is kept; from the first round on
## in which he could strike it begins at once. Only a square that still waits for its cross (6 rounds) may have been pressed before the end.
func _round_by_round() -> void:
	for what: String in ["a blow", "the second blow of a combo", "a dodge", "a guard"]:
		var ends := _asked(what, INF)[0] as int
		var row := []
		var right := []
		for off: int in [-12, -6, -3, -2, -1, 0, 1, 2, 6]:
			var got := _asked(what, ends + off)[0] as int
			row.append("%d: %s" % [off, "lost" if got < 0 else "begins in round %d of the press" % got])
			right.append(got == (1 if off >= 0 else -1))
		print("    %s, over after %d rounds; pressed at  %s" % [what, ends, ",  ".join(row)])
		tell("%s: pressed before its end lost, behind it at once" % what, right.count(false), 0)
		if what != "a guard":                            # cross comes last here, and the square before it is a press of its own
			tell("%s: square 4 rounds before the end, cross 1 behind it; both before it" % what, [_asked(what, ends + 1, 5)[0], _asked(what, ends - 2, 3)[0]], [1, -1])
	tell("on guard, cross stays down and square comes", _asked("a guard that is kept", 30)[0], -1)


## Lets him do it, and presses cross in round `when`, square `early` rounds before that. [rounds from cross to the volty attack, -1 = none in 120]; when INF: [rounds until he could strike again].
func _asked(what: String, when: float, early := 0) -> Array:
	var x := _linked(0)
	var f: PortFight = x[0]
	var me: PortFighter = x[2]
	for i in 5:
		f.step()
	_ready_to_blast(x)
	x[6].at = me.at + Vector3(0, 0, 150)
	x[6].untouchable = true                              # no blow makes the world stand still
	me.blows.combo = [0, 1, 2]
	var guards := what.begins_with("a guard")
	var began := false                                   # he is in it
	var twice := false                                   # the second blow has been asked for
	var out := -1
	if what == "a dodge":
		me.dodge()
	for n in range(1, 400):
		f.strike = n == 1 and what.ends_with("blow") or n == 1 and what.ends_with("combo")
		if what.ends_with("combo") and me.can_go_on() and not twice:
			f.strike = true
			twice = true
		f.cross = guards and (n <= 20 or what.ends_with("kept"))
		f.square = false
		if n >= when - early:
			f.square = n < when + 10
		if n >= when:
			f.cross = f.cross or n < when + 10
		f.step()
		if f.blast:
			out = n - int(when) + 1
			break
		began = began or not me.can_attack()
		if when == INF and began and me.can_attack() and (not guards or n > 20):
			out = n + 1                                  # the first round whose press is heard
			break
		if n > when + 120:
			break
	f.free()
	return [out]


## Shown as a film he himself is not touched: ready for it, he still does what he was doing.
func _untouched() -> void:
	var out := []
	for what: String in ["strikes", "dodges", "flinches", "flies", "lies"]:
		var x := _linked(0)
		for i in 5:
			x[0].step()
		_ready_to_blast(x)
		var me: PortFighter = x[2]
		_bring(x, what)
		var before := [me.hurt, me.striking, me.dodging, me.moves.now, me.moves.time, me.at]
		PortBlast.open(data, me, 1)
		out.append(before == [me.hurt, me.striking, me.dodging, me.moves.now, me.moves.time, me.at])
		x[0].free()
	tell("made ready for a film he goes on as before", out, [true, true, true, true, true])


## Who is confused gets anybody as his target when he asks for it, a friend too (PadBrain_ConfusedTarget).
func _confused_asks() -> void:
	var on := []
	for chance: float in [0.0, 0.99]:
		var x := _linked(0)
		for i in 5:
			x[0].step()
		_ready_to_blast(x)
		var me: PortFighter = x[2]
		me.effects._take(PortEffects.CONFUSED, INF)
		me.effects.lasted = 100
		PortHarm.luck = func() -> float: return chance
		x[0].cross = true
		x[0].square = true
		x[0].step()
		on.append(x[0].blast.on.side if x[0].blast else -1)
		PortHarm.luck = func() -> float: return 0.5
		x[0].free()
	tell("confused, square and cross: the side of whom it strikes, by two throws of the dice", on, [0, 1])


## Nobody of Jack's side waits after the gauge has become full.
func _just_full() -> void:
	var x := _linked(0)
	for i in 5:
		x[0].step()
	for f: PortFighter in [x[2], x[3]]:
		f.target = x[6]
	x[2].gauge = 0
	x[0].step()
	x[2].gauge = PortVolty.FULL
	x[0].step()
	tell("full since this round, Jack and a companion with the attack", [PortBlast.possible(x[2]), PortBlast.possible(x[3])], [true, PortBlast.has(x[3])])
	x[0].free()


## A defeated one begins none.
func _not_when_defeated() -> void:
	var x := _linked(0)
	_ready_to_blast(x)
	x[2].defeated = true
	tell("defeated", PortBlast.possible(x[2]), false)
	x[0].free()


## Square held in the last rounds of a flinch: its six rounds run on, and the volty blow comes when they are over (PadBrain_Update).
func _held_from_before() -> void:
	var me := PortFighter.new()
	var asked := []
	for i in 4:
		me.lead_hurt(true, false)
	for i in 12:
		asked.append(me.volty.read(true, false))
	tell("square held since the flinch: round of the volty blow", asked.find(PortVolty.ASKS_BLOW), 1)


## A fight of Jack against one with a volty attack, who has no script and a full gauge. [fight, Jack, opponent]
func _against() -> Array:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0], worn = [81, 584, 586, 339]}, {who = WITH_ONE, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}], [1], 1, {}, false)
	var foe: PortFighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != 0)[0].actor
	foe.brain = null
	foe.target = f.led.actor
	return [f, f.led.actor, foe]


## Rounds until he may begin, -1 = never within 1000.
func _until_possible(x: Array) -> int:
	for i in 1000:
		if PortBlast.possible(x[2]):
			return i
		x[0].step()
	return -1


## The opponent waits from the sign on, and anew after each fall; while he lies he does not wait.
func _opponent() -> void:
	var x := _against()
	var foe: PortFighter = x[2]
	tell("he has the attack", PortBlast.has(foe), true)
	foe.gauge = PortVolty.FULL
	x[0].step()
	x[0].step()
	tell("full at the start of the fight: the sign, possible", [foe.shows_full(), PortBlast.possible(foe)], [true, false])
	var first := _until_possible(x)
	tell("rounds until then, about 300", first >= 295 and first <= 301, true)
	foe.throw_down(true)
	for i in 400:
		if foe.hurt == PortFighter.LIES:
			break
		x[0].step()
	x[0].step()
	x[0].step()
	tell("he lies: the sign, possible", [foe.shows_full(), PortBlast.possible(foe)], [false, true])
	for i in 400:
		if foe.hurt == PortFighter.WELL:
			break
		x[0].step()
	x[0].step()
	x[0].step()
	tell("he stands again: the sign, possible", [foe.shows_full(), PortBlast.possible(foe)], [true, false])
	var again := _until_possible(x)
	tell("rounds until then after the fall, about 300", again >= 295 and again <= 301, true)
	x[0].free()


## In the picture in which the sign comes his script still finds it possible: it is asked before the sign is looked at.
func _asked_before_the_sign() -> void:
	var x := _against()
	var foe: PortFighter = x[2]
	for i in 4:
		x[0].step()
	foe.gauge = PortVolty.FULL
	tell("full, the sign not there yet", PortBlast.possible(foe), true)
	x[0].step()
	x[0].step()
	tell("and with it", PortBlast.possible(foe), false)
	x[0].free()


## Who pays half for a volty blow needs the whole 10 for it all the same (Fighter_Act, Fighter_BeginAttack).
func _saves() -> void:
	var x := _linked(0)
	for i in 5:
		x[0].step()
	var me: PortFighter = x[2]
	me.target = null                                     # then it begins at once
	me.effects._himself[112] = 50.0
	me.gauge = PortVolty.PRICE - 1
	var out := [me.attack(PortVolty.BLOW)]
	me.gauge = PortVolty.PRICE
	out.append(me.attack(PortVolty.BLOW))
	for i in 5:
		x[0].step()
	tell("half the price: with 9, with 10, what is left", out + [int(me.gauge)], [false, true, 5])
	x[0].free()


## Whose gauge counts: that of the leader of the party, or else of the first who leads the side; two leaders share one.
func _shared() -> void:
	var x := _linked(0)
	var f: PortFight = x[0]
	var jack: PortFighter = x[2]
	var two: PortFighter = x[3]
	var foes: Array = x.slice(6)
	jack.by_hand = false
	two.by_hand = true
	PortVolty.share(f.everybody)
	tell("the player leads a companion: the gauge of the leader of the party", [jack.volty.keeper == null, two.volty.keeper == jack.volty], [true, true])
	jack.head = false
	jack.leads = true
	PortVolty.share(f.everybody)
	tell("a party without him: that of the leader of the side", [jack.volty.keeper == null, two.volty.keeper == jack.volty], [true, true])
	foes[0].leads = true
	foes[1].leads = true
	PortVolty.share(f.everybody)
	tell("two leaders on one side share one gauge", [foes[0].volty.keeper == null, foes[1].volty.keeper == foes[0].volty], [true, true])
	f.free()


## Parts of a point are kept as the console keeps them; without any defence the gauge is full at once.
func _parts() -> void:
	var v := PortVolty.new()
	for i in 10:
		v.add(0.1)
	print("ten times 0.1: %d and %.9f" % [v.points, v._part])
	var by := _tenths(0.1)
	tell("ten times a tenth", [v.points, is_equal_approx(v._part, by[1])], [by[0], true])
	var x := _linked(0)
	var foe: PortFighter = x[6]
	foe.volty.put(10)
	foe.values.defence = 0
	PortVolty.earn(x[2], foe, 1, 0)
	tell("hit without any defence: the gauge is full", foe.volty.now(), 100)
	x[0].free()


## The same sum in floats of 32 bits, each step cut off: [points, rest].
func _tenths(x: float) -> Array:
	var part := 0.0
	var points := 0
	for i in 10:
		part = PortHarm.cut(PackedFloat32Array([x])[0] + part)
		points += int(part)
		part -= int(part)
	return [points, part]
