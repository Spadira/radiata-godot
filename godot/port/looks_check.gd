extends SceneTree
## Colours and laid-over movements of the figures attacks send off, leave behind and show (battle/looks.json, tools/export_looks.py; PortMark.look_so), and the ball that drains: which look it
## has on each way and what is heard of it. Needs no window:
##   godot --headless -s port/looks_check.gd            PORT_LOOKS=file and PORT_SHOWN=file try other data

const ENEMY := 1                   # side
const WOLF := 1003                 # somebody without any figures
const DEREK := 39                  # big spell: a ball of fire
const MORGAN := 35                 # the ball that drains
const HYDRA := 187                 # movement 26: five bolts of lightning
const DJINN := 290                 # movement 25: one bolt, of another colour
const ANT := 1009                  # movement 26: spits slime
const FAN := 301                   # movement 28: a wheel of wind that fades while he goes on
const GLOWS := {39: Vector3(1, 0.35, 0), 34: Vector3(0.35, 1, 0.3), 35: Vector3(0.1, 0, 0.15), 36: Vector3(0.3, 0.45, 2), 40: Vector3(0.45, 0.2, 2)}      # mage -> the glow in his hands while he makes a spell
const NOISES := 8                  # of the ball: one when it sets out, three when it has met somebody, two when it is back and one of the flash there, and that of the flash itself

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
	var looks: Dictionary = PortKnown.json(PortKnown.tried(data.path_join("battle/looks.json")))
	if not looks:
		print("WRONG: battle/looks.json is not there")
		OS.kill(OS.get_process_id())
		return
	_rows(looks)
	_colours(looks)
	_sent()
	_shot()
	_glow()
	_fades()
	_drains()
	print("looks_check: %d lines, %d WRONG" % [tests, wrong])
	OS.kill(OS.get_process_id())


## One line; false counts as a fault.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = str(got) == str(should)
	tests += 1
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## Every look belongs to a figure of the lists, and every movement it names is there.
func _rows(looks: Dictionary) -> void:
	var sent: Dictionary = PortKnown.json(data.path_join("battle/missiles.json"))
	var lists := {sent = sent["sent"], shown = PortKnown.json(data.path_join("battle/shown.json"))["sets"]}
	var lost := []
	var many := 0
	for what: String in lists:
		for set_: String in looks[what]:
			for n: String in looks[what][set_]:
				for i: String in looks[what][set_][n]:
					var rows: Array = lists[what].get(set_, {}).get(n, [])
					var look: Dictionary = looks[what][set_][n][i]
					many += 1
					if int(i) >= rows.size():
						lost.append([what, set_, n, i])
					elif look.has("over"):
						var file := str(int(sent["figures"][str(int(rows[int(i)]["figure"]))]["file"]))
						if not looks["laid"].get(file, {}).has(str(int(look["over"]))):
							lost.append([set_, n, i, look])
	tell("looks without a figure or a movement", lost, [])
	tell("there are looks", many > 100, true)


## Red, green, blue and opacity of a part as it is drawn, 64 = 1.
func _drawn(m: PortMark, part: String) -> Array:
	var word: int = m._figure._meshes[m._names.find(part)].get_meta("tint", 0)
	return [word & 255, word >> 8 & 255, word >> 16 & 255, word >> 24 & 255]


## The figure of this file with a look, some rounds into a movement.
func _figure(file: String, movement: int, look: Dictionary, laid: Dictionary, rounds := 10) -> PortMark:
	var m := PortMark.open(data, Mods.new("", true), file)
	root.add_child(m)
	m.look_so(look, laid.get(file, {}))
	m.play(movement)
	for i in rounds:
		m.step()
	m.show_between(1, Basis.IDENTITY)
	return m


## What is drawn: a movement laid over colours the ball; a colour given to the whole figure is that of the parts whose movement names none; an extra one is multiplied with all.
func _colours(looks: Dictionary) -> void:
	var laid: Dictionary = looks["laid"]
	var m := _figure("2008", 2, {over = 2}, laid)
	tell("ball of fire: its light", _drawn(m, "lightF01").slice(0, 3), [64, 54, 32])
	tell("the ball itself", _drawn(m, "fireball01").slice(0, 3), [44, 35, 12])
	m.begin_new()
	m.play(2)
	m.step()
	m.show_between(1, Basis.IDENTITY)
	tell("used again without a look", _drawn(m, "fireball01").slice(0, 3), [64, 64, 64])
	m = _figure("2008", 2, {over = 3}, laid)
	tell("the dark one", _drawn(m, "lightF01").slice(0, 3), [96, 19, 16])
	m = _figure("2122", 1, {over = 4}, laid, 40)
	tell("the green beam", _drawn(m, "light01").slice(0, 3), [19, 64, 9])
	m = _figure("2011", 1, {over = 4}, laid)
	tell("the great blast is twice as large", m._moves.size[m._names.find("ScaleDummy01")], Vector3(2, 2, 2))
	m = _figure("2016", 2, {own = [0.7, 0.15, 0.9]}, laid)
	tell("a bag of its own colour", _drawn(m, "MedicineBag").slice(0, 3), [44, 9, 57])
	var plain := _figure("2125", 1, {}, laid, 30)
	m = _figure("2125", 1, {own = [2.0, 1.0, 0.0]}, laid, 30)
	tell("a part whose movement names a colour keeps that", _drawn(m, "light01"), _drawn(plain, "light01"))
	tell("one whose movement names none has the given one", [_drawn(plain, "Sphere01").slice(0, 3), _drawn(m, "Sphere01").slice(0, 3)], [[64, 64, 64], [128, 64, 0]])
	plain = _figure("2047", 1, {}, laid, 30)
	m = _figure("2047", 1, {extra = [0.5, 0.7, 0.7, 1.2]}, laid, 30)
	var a := _drawn(plain, "ka_poisn02")
	var b := _drawn(m, "ka_poisn02")
	tell("an extra colour is multiplied, its opacity too", [absf(b[0] - a[0] * 0.5) < 2, absf(b[1] - a[1] * 0.7) < 2, absf(b[3] - a[3] * 1.2) < 2], [true, true, true])


## Jack against this one and a wolf of his side, all standing apart and without a will. pictures: the figures are made too.
func _begin(who: int, pictures := false) -> void:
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
	fight.begin(data, Mods.new("", true) if pictures else null, PortGround.open(info), order, [1], 1, {}, pictures, s)
	for f in fight.fighters:
		(f.actor as PortFighter).push.weight = 0
		(f.actor as PortFighter).values.record["hp"] = 5000
		if f.id == who:
			one = f
			by = f.actor
		elif f.id == 1:
			jack = f.actor
	for i in fight.fighters.size():
		(fight.fighters[i].actor as PortFighter).at = jack.at + Vector3(0, 0, 400 * i)
	by.at = jack.at + Vector3(0, 0, -400)
	by.heading = 0
	by.target = jack
	fight.step()


## What the movement in which a spell is let go sends off at this level.
func _sends(level: int) -> Array:
	by.spell.level = level
	fight.missiles.all.clear()
	by.moves.begin(PortSpell.LET_GO, 0, 0, true)
	by.moves.time = -1
	fight.missiles.watch(one)
	for t in 200:
		by.moves.time = t
		fight.missiles.watch(one)
	return fight.missiles.all.duplicate()


## The sender's rows bring their looks along.
func _sent() -> void:
	_begin(DEREK)
	for level in [1, 3]:
		var all := _sends(level)
		tell("Derek, level %d: all of his figures have the colour of fire" % level, all.size() > 0 and all.all(func(m: PortMissiles.Missile) -> bool: return int(m.look.get("over", 0)) == 2), true)


## The attack of this movement from its first round to round `until`; each is called behind every round.
func _attacks(who: int, movement: int, until: int, each: Callable) -> void:
	_begin(who, true)
	by.moves.begin(movement, 0, 0, true)
	for t in range(-1, until):
		by.moves.time = t
		fight.missiles.watch(one)
		fight.shown.watch(one)
		fight.shown.step()
		each.call(t)


## Lightning and slime as the attacks make them, their pictures too.
func _shot() -> void:
	for x: Array in [[HYDRA, 26, 260, 5, 2, [113, 105, 77]], [DJINN, 25, 60, 1, 3, [87, 81, 129]]]:
		_attacks(x[0], x[1], x[2], func(_t: int) -> void: pass)
		var bolts := fight.missiles.all.filter(func(m: PortMissiles.Missile) -> bool: return m.figure == 4094)
		tell("%d: bolts of lightning, and what is laid over them" % x[0], [bolts.size(), bolts.all(func(m: PortMissiles.Missile) -> bool: return int(m.look.get("over", 0)) == x[4])], [x[3], true])
		if bolts:
			var mark: PortMark = bolts[0].mark
			mark.play(1)
			for i in 5:
				mark.step()
			mark.show_between(1, Basis.IDENTITY)
			tell("%d: colour of a bolt" % x[0], _drawn(mark, "thunder2").slice(0, 3), x[5])
	_attacks(ANT, 26, 60, func(_t: int) -> void: pass)
	var slime := fight.missiles.all.filter(func(m: PortMissiles.Missile) -> bool: return m.figure == 4018)
	tell("%d: slime, its colour" % ANT, slime.map(func(m: PortMissiles.Missile) -> Vector3: return m.mark.tone), [Vector3(1.3, 1.1, 1.5)])
	if slime:
		var its: PortMark = slime[0].mark
		its.play(2)
		its.step()
		its.show_between(1, Basis.IDENTITY)
		tell("%d: its colour is multiplied with that of the movement" % ANT, _drawn(its, "Mucus01").slice(0, 3), [45, 38, 52])


## The glow in a mage's hands has the colour of his spells, and keeps it when the movement that lets the spell go takes it over. Morgan has none before round 133.
func _glow() -> void:
	for who: int in GLOWS:
		_attacks(who, PortSpell.PREPARE, 140, func(_t: int) -> void: pass)
		var own := fight.shown.all.map(func(o: PortShown.One) -> Array: return [int(o.row["figure"]), o.mark.own_tone])
		by.moves.begin(PortSpell.LET_GO, 0, 0, true)
		by.moves.time = 0
		fight.shown.watch(one)
		fight.shown.step()
		own.append(fight.shown.all[0].mark.own_tone if fight.shown.all else null)
		tell("%d: his glow, and that while he lets go" % who, own, [[4055, GLOWS[who]], GLOWS[who]])


## A figure that fades before the movement is left: from round 25 on, over 10 rounds, where all others take 12.
func _fades() -> void:
	var solid := {}                                      # round -> how solid it is, -1 = gone
	_attacks(FAN, 28, 45, func(t: int) -> void:
		var its := fight.shown.all.filter(func(o: PortShown.One) -> bool: return int(o.row["figure"]) == 4071)
		solid[t] = snappedf(its[0].mark.clear, 0.01) if its else -1)
	tell("%d: how solid the wheel of wind is in rounds 24, 25, 29, 33 and 34" % FAN, [solid[24], solid[25], solid[29], solid[33], solid[34]], [1.0, 0.9, 0.5, 0.1, -1])


## The ball that drains: another colour for its way back, and noises when it has met its goal on either way.
func _drains() -> void:
	_begin(MORGAN)
	var ball: PortMissiles.Missile = _sends(1)[0]
	fight.missiles.noises.done.clear()
	var way := [[ball.now, int(ball.look.get("over", 0))]]      # its movement, and which is laid over it
	for i in 500:
		fight.missiles.step(1)
		if way[-1] != [ball.now, int(ball.look.get("over", 0))]:
			way.append([ball.now, int(ball.look.get("over", 0))])
	tell("the ball: its movements and the one laid over", way.slice(0, 6), [[1, 2], [2, 2], [3, 2], [1, 3], [2, 3], [4, 3]])
	tell("noises it orders", fight.missiles.noises.done.get(PortFigureNoises.NOISE, 0), NOISES)
