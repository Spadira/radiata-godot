class_name PortCloak
extends RefCounted
## Two fighters make themselves hard to see and come out again, over and over, with waits by chance: Zerotone and Skypulsar. A second skin that shows what is behind them (Room.glassy) grows
## over their body and goes. Their own script lays two lasting movements over them in turn
## (script 3 of set 20, which runs from the moment they are shown). battle/beside_fights.json of tools/export_beside_fights.py.

const PICTURE := 2                 # rounds in one picture of the game: its scripts count pictures

var _all := {}                     # file of a fighter -> {wait, looks}
var _waits := {}                   # PortFighter -> [rounds until the next one, which of the looks that is]


## Reads who does it.
func _init(folder: String) -> void:
	_all = PortKnown.json(PortKnown.tried(folder.path_join("battle/beside_fights.json"))).get("cloaks", {})


## One round of a fighter with this file.
func step(a: PortFighter, file: int) -> void:
	var one: Dictionary = _all.get(str(file), {})
	if not one or not a.own:
		return
	if not _waits.has(a):
		_waits[a] = [_wait(one), 0]
	var w: Array = _waits[a]
	w[0] -= 1
	if w[0] > 0:
		return
	var look: Array = one["looks"][w[1]]
	a.own.change(look, true)
	_waits[a] = [float(look[0]) + _wait(one), 1 - int(w[1])]      # the next wait begins behind the end of this one


## Rounds to wait, by chance.
static func _wait(one: Dictionary) -> int:
	return PICTURE * (int(one["wait"][0]) + PortHarm.dice(int(one["wait"][1])))
