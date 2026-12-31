extends "res://port/joins_check.gd"
## The feet of the arms of the Trap Octopus (lasting.gd, command 37 of kind ff): switched off once one has been thrown down, on again while it rises.  -s port/feet_off_check.gd
## Needs data/battle/feet_off.json; another copy of it is taken with PORT_FEET_OFF=file.

const OCTOPUS := 1127
const ARMS_LOOK := 3               # its figure as an arm; the head never falls so
const FALLEN := 16
const RISES := 18


## All of it.
func _run() -> void:
	_feet()
	print("feet_off_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## The feet of an arm: on, off once it has fallen, still off when it begins to rise, on again at the time the script gives.
func _feet() -> void:
	var made := _fight(OCTOPUS, 1, false, "142", ARMS_LOOK)
	var f: PortFight = made[0]
	var a: PortFighter = made[2]
	var him: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == a)[0]
	var got := [a.no_steps]
	for x: Array in [[FALLEN, 1.0], [RISES, 0.0], [RISES, 169.0], [RISES, 171.0]]:
		if a.moves.now != x[0]:
			a.moves.begin(x[0])
		a.moves.time = x[1]
		f.lasting.watch(him)
		if x[0] == RISES:
			got.append(a.no_steps)
	tell("no steps: at first, as it begins to rise, just before the time, behind it", got, [false, true, true, false])
	f.free()
