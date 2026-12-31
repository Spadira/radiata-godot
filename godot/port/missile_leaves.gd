class_name PortMissileLeaves
extends RefCounted
## What the movement that has sent off a missile still says about it. A fire, a beam or an arrow that is still held goes when that movement is left, at its end or because the sender was hit; what has been
## let go before flies on. Some are told to play another movement at a later moment, or to stay with nobody any more.
## The end part (label 7) of the scripts beside movements, Cmd32_ActorColour with Cmd35_LeaveWhen, Cmd21_ActorRemove of the game; battle/missile_leaves.json of tools/export_missile_leaves.py.

var _left := {}                    # set of movements -> movement -> [[place in its list, from, until, what]]
var _later := {}                   # the same -> [[place, time, what]]
var _seen := {}                    # fighter -> [set, movement, time, how many movements he had begun] of the round before


## Reads what is known of all sets, once for a fight. Without the file every figure flies on until it ends by itself.
static func open(folder: String) -> PortMissileLeaves:
	var l := PortMissileLeaves.new()
	var path := PortKnown.tried(folder.path_join("battle/missile_leaves.json"))
	if FileAccess.file_exists(path):
		var d: Dictionary = PortKnown.json(path)
		l._left = d["left"]
		l._later = d["later"]
	return l


## A missile sent by row n of the movement he is in now.
func note(m: PortMissiles.Missile, a: PortFighter, n: int) -> void:
	m.row = n
	m.of_movement = a.moves.begun


## After a fighter's round, also of one who is hurt. own: [set, movement] he is in.
func watch(a: PortFighter, own: Array, all: PortMissiles) -> void:
	var now: Array = [own[0], str(int(own[1])), a.moves.time, a.moves.begun]
	var was: Array = _seen.get(a, now)
	_seen[a] = now
	if was[3] != now[3]:
		for r: Array in _left.get(was[0], {}).get(was[1], []):
			if was[2] >= r[1] and (r[2] == null or was[2] < r[2]):
				_tell(a, was[3], int(r[0]), r[3], all)
		return
	for r: Array in _later.get(now[0], {}).get(now[1], []):
		if r[1] > was[2] and r[1] <= now[2]:
			_tell(a, now[3], int(r[0]), r[2], all)


## Tells it to the one that row has sent in that movement, if it is still there.
func _tell(a: PortFighter, begun: int, n: int, what: Dictionary, all: PortMissiles) -> void:
	for m: PortMissiles.Missile in all.all.duplicate():
		if m.owner != a or m.of_movement != begun or m.row != n:
			continue
		if what.has("free"):
			m.stays_with = null
		if what.has("play"):
			if m.state == PortMissiles.ENDS and not m.end:   # its first movement was over, but particles of it were still to be seen: that kept it there
				m.state = PortMissiles.FLIES
				m.left = true
			all._play(m, int(what["play"]))
		if what.has("gone"):
			all._remove(m)
		elif what.has("fades") and m.goes < 0:
			m.goes = int(what["fades"])
			m.goes_from = m.goes
