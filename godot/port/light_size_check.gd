extends "res://port/joins_check.gd"
## Lights that heal are as large as the one they stand on, a flying one leaves a light round him, and the draining ball one round its sender (light_size.gd); and person 2 of a lesson
## glides into standing when his script says so (message 3 of command d6).  -s port/light_size_check.gd

const DRAINS := 4134
const DOG := 1022                  # a usual creature


## All of it.
func _run() -> void:
	_stays()
	_flies()
	_drains()
	_eases()
	_once()
	print("light_size_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## [fight, Jack, a creature whose part for it is twice as large as usual].
func _two() -> Array:
	var x := _fight(DOG)
	var a: PortFighter = x[2]
	a.moves.size[a.moves.numbered("AutoScaleAdjust")] = Vector3.ONE * 2
	return x


## The lights round somebody in this fight: [movement, size].
func _round(f: PortFight, who: PortFighter) -> Array:
	return f.missiles.all.filter(func(m: PortMissiles.Missile) -> bool: return m.figure == PortLightSize.HEALS and m.stays_with == who).map(
			func(m: PortMissiles.Missile) -> Array: return [m.now, m.large.x])


## Its own script sizes it; without one it stays as it is made.
func _stays() -> void:
	var x := _two()
	var got := []
	for n: int in PortLightSize.STAY:
		for script_: int in [1, 0]:
			var m: PortMissiles.Missile = x[0].missiles.put(x[1], n, script_, x[2], Vector3.ZERO, 1, 0, {})
			got.append(m.large.x)
	tell("sizes of 4043, 4058, 4063, each with a script and without", got, [2.0, 1.0, 2.0, 1.0, 2.0, 1.0])
	var jack: PortFighter = x[1]
	var m: PortMissiles.Missile = x[0].missiles.put(jack, PortLightSize.HEALS, 1, jack, Vector3.ZERO, 1, 0, {})
	tell("Jack has no such part, and is 25 to each side: his size, not that of his body in fights", [jack.moves.numbered("AutoScaleAdjust"), snappedf(m.large.x, 0.001), jack.wide], [-1, 0.833, 50.0])
	x[0].free()


## Each script of the flying light: what is round him once it has reached him.
func _flies() -> void:
	for script_: int in [1, 2, 3, 4, 5]:
		var x := _two()
		var all: PortMissiles = x[0].missiles
		var m := all.put(x[1], PortLightSize.FLIES, script_, x[2], Vector3.ZERO, 1, 0, {})
		var before := _round(x[0], x[2]).size()
		m.landed = 1
		all._end(m)
		var should := [[float(PortLightSize.ROUND_HIM[script_]), 2.0]] if script_ < 5 else []
		tell("script %d: lights before, behind the hit, its own size" % script_, [before, _round(x[0], x[2]).map(func(r: Array) -> Array: return [float(r[0]), r[1]]), m.large.x], [0, should, 2.0])
		x[0].free()
	var x := _two()
	var m: PortMissiles.Missile = x[0].missiles.put(x[1], PortLightSize.FLIES, 1, x[2], Vector3.ZERO, 1, 0, {})
	x[0].missiles._end(m)
	tell("it has reached nobody: lights, its size", [_round(x[0], x[2]).size(), m.large.x], [0, 1.0])
	x[0].free()


## The draining ball comes back to its sender and puts a light round him as it gives.
func _drains() -> void:
	var x := _two()
	var f: PortFight = x[0]
	var m := f.missiles.put(x[2], DRAINS, 1, x[1], Vector3.ZERO, 2, 0, {})
	m.landed = 1
	m.back = PortMissileBack.open(m, f.missiles)
	var seen := 0
	for n in 1500:
		if m.back.step(m, f.missiles) and m.back._step == PortMissileBack.FLIES:
			m.landed = 1
		m.time += 2
		seen = maxi(seen, _round(f, x[2]).size())
		if m.back._step == PortMissileBack.GIVES and m.back._since > int(m.way["back"]["holds"]) + 2:
			break
	tell("draining ball: lights round its sender", [seen, _round(f, x[2])[0][1] if seen else 0.0], [1, 2.0])
	f.free()


## Into standing at once, or within eight rounds.
func _eases() -> void:
	var x := _fight(DOG)
	var a: PortFighter = x[1]
	var got := []
	for on: bool in [false, true]:
		a.moves.eases = {PortFighter.STAND: PortFightScene.EASES} if on else {}
		a.moves.begin(PortFighter.DODGE)
		a.moves.begin(PortFighter.STAND)
		got.append(a.moves.time)
	a.moves.begin(PortFighter.STAND)
	got.append(a.moves.time)
	tell("time as he begins to stand: usually, when told, and when he stands already", got, [0.0, -8.0, 0.0])
	x[0].free()


## The light round somebody plays its movement once, in whichever round it begins: its picture must not start over before the figure is told that it is over.
func _once() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new(PortFightEnd.USUAL)
	f.begin(data, Mods.new("", false), PortGround.open(info), [{who = DOG, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}], [1], 1, {}, true, PortState.new())
	var jack := f.led.actor as PortFighter
	var again := []
	for late: int in 2:
		for w: Array in [[0, 1], [0, 2], [0, 4], [0, 5], [1, 1], [2, 1], [3, 1], [4, 1]]:      # its script and the movement without one
			f.step()
			if late == int(PortFight.picture()):
				f.step()
			var m := f.missiles.put(jack, PortLightSize.HEALS, w[0], jack, Vector3.ZERO, w[1], PortFighter.NONE, {})
			var last := 0.0
			for i in 400:
				f.step()
				if m not in f.missiles.all:
					break
				if m.mark._moves.time < last - 2:
					again.append([w, late])
				last = m.mark._moves.time
	tell("lights that begin a second time: script and movement, round", again, [])
	f.free()
