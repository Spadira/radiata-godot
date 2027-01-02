class_name PortHangs
extends RefCounted
## What the parts of a figure hang on while a movement runs: a hat goes from the head to the hand and onto the table, a spear out of the hand into the air.
## Kinds 25 and 26 of a track (Motion_SetValues), out of data/moves_hangs.json (tools/export_hangs.py). Place and turn of such a part count under whatever it hangs on.
## PortMoves hangs the parts; here is only what the tracks say. Without the file every part stays where the figure's own file has it.

var times := PackedFloat32Array()  # of the keys, rounds
var on := PackedInt32Array()  # node it hangs on from that time on, -1 = one this figure does not have

static var _all := {}              # set -> movement -> node -> [before, after, keys]; {"": {}} = there is no file


## Reads the file, once. To be called before another thread asks for add_to, which only looks into what is there.
static func read(data: String) -> void:
	if not _all:
		var path := data.path_join("moves_hangs.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {"": {}}


## Gives the movements in `all` (number -> PortMoves.Move) of a set their tracks. numbers: name of a node -> its number.
static func add_to(all: Dictionary, name: String, numbers: Dictionary) -> void:
	var from: Dictionary = _all.get(name, {})
	for k: String in from:
		var m: PortMoves.Move = all.get(int(k))
		for node: String in from[k] if m else {}:
			var i: int = numbers.get(node, -1)
			if i <= 0:                                       # not there; and the first one stands for the whole figure
				continue
			var h := PortHangs.new()
			for key: Array in from[k][node][2]:
				h.times.append(key[0])
				h.on.append(numbers.get(key[1], -1))
			m.hangs[i] = h


## The node it hangs on at time t (rounds), -1 = it stays where it is. The last key at or before the time counts, before the first one the first: all tracks of the
## game have the rule 0 on both sides (CurveHangsOn_Value). Of two keys with the same time the later one counts, before it the first.
func at(t: float) -> int:
	if times.is_empty():
		return -1
	var i := times.size() - 1
	while i > 0 and t < times[i]:
		i -= 1
	return on[i]


## Motion_SetValues compares the parent before reassignment with next round's parent.
## Single-name tracks do not mark the following transforms for whole-time sampling.
func about_to(t: float, current := -2) -> bool:
	return times.size() > 1 and (at(t) if current == -2 else current) != at(t + 1)
