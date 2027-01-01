class_name PortKept
extends Node3D
## Figures a fighter has beside him from the beginning of a fight and sends off later: the four swords that float round Nyx. A script of his own makes one whenever its place is empty and hangs it at a part
## of his body; it comes along with a lag, and the scripts beside his movements take it from there: attack 25 makes missiles of all four, while he falls beaten they fly to other parts and fade.
## Until one is sent it is no missile: it strikes nobody and no link counts it. Then missiles.gd flies it by its own script.
## Mover_UpdateFollow way 4, Turner_Update, Cmd20_Actor, Cmd14_Set (own values) and Cmdd0_FighterAct of the game; battle/kept_figures.json of tools/export_kept_figures.py.

const PICTURE := 2                 # rounds in a picture of the original: the share he catches up is one of a picture

## One such figure.
class One:
	var row: Dictionary            # what the script says of it
	var by: PortFighter            # whose it is
	var body: PortMissiles.Missile      # place, turn and what is seen of it; missiles.gd takes it over when it is sent
	var part := ""                 # at which part of his it belongs
	var pull := 1.0                # share of the way it catches up in a picture
	var pull_to := 1.0             # what that glides to
	var change := 0.0              # and by how much in a round; 0 = at once
	var turns := 0.0               # how far it turns in a round, radians
	var next := 0                  # which of its first movements comes next
	var leaves := false            # its last movement plays

var all: Array[One] = []           # all that hang on somebody, and those that fade
var made := 0                      # how many so far, for checks
var _of := {}                      # person -> what he keeps
var _moves := {}                   # set of movements -> movement -> what becomes of them
var _has := {}                     # fighter -> own number -> One
var _sent := {}                    # fighter -> own numbers his movement has sent off: free again when it is left
var _seen := {}                    # fighter -> [movement, time, rows of that movement] of the round before
var _missiles: PortMissiles        # flies what is sent


## missiles: those of the same fight.
static func open(folder: String, missiles: PortMissiles) -> PortKept:
	var k := PortKept.new()
	k._missiles = missiles
	var path := PortKnown.tried(folder.path_join("battle/kept_figures.json"))
	if FileAccess.file_exists(path):
		var d: Dictionary = PortKnown.json(path)
		k._of = d["of"]
		k._moves = d["moves"]
		missiles.knows(d["figures"])
	return k


## After a fighter's round: a figure for each empty place, and what his movement does with those that are there.
func watch(f: PortFight.Fighter) -> void:
	var rows: Array = _of.get(str(f.id), [])
	var a := f.actor as PortFighter
	if not rows or not a.blows:
		return
	if not _has.has(a):
		_has[a] = {}
		_sent[a] = []
	_order(f, a)
	if a.defeated or not PortFight.picture():            # the script that makes them ends when he is beaten
		return
	for r: Dictionary in rows:
		if not _has[a].has(int(r["own"])):
			_make(a, r)
			return                                       # one in each picture


## What the script beside his movement says between the time before and now, and what it says when the movement is left.
func _order(f: PortFight.Fighter, a: PortFighter) -> void:
	var own: Array = a.lent.get(a.moves.now, ["%d_3_%d" % [PortPeople.file_of(f.id), f.moves], a.moves.now])
	var rows: Array = _moves.get(own[0], {}).get(str(int(own[1])), [])
	var was: Array = _seen.get(a, [0, 0.0, []])
	_seen[a] = [a.moves.now, a.moves.time, rows]
	var begun: bool = was[0] != a.moves.now or was[1] > a.moves.time and not a.moves.wound()
	if begun:
		for r: Dictionary in was[2]:
			if r["t"] == null:
				_do(a, r)
		for n: int in _sent[a]:
			_has[a].erase(n)
		_sent[a].clear()
	var from: float = -INF if begun else minf(was[1], a.moves.time)
	for r: Dictionary in rows:
		if r["t"] != null and r["t"] <= a.moves.time and r["t"] > from:
			_do(a, r)


## One of those orders.
func _do(a: PortFighter, r: Dictionary) -> void:
	var one: One = _has[a].get(int(r["own"]))
	if not one or r.has("ill") and not a.defeated or int(r["own"]) in _sent[a]:
		return
	if r.has("part"):
		one.part = r["part"]
	if r.has("pull"):
		one.pull_to = r["pull"]
		one.change = r.get("change", 0.0)
	if r.has("turns"):
		one.turns = r["turns"]
	if r.has("sent"):
		_send(a, one, r["sent"])
	elif r.has("goes"):
		_leave(one, int(r["goes"]))
		_has[a].erase(int(r["own"]))


## A new one, at its part at once.
func _make(a: PortFighter, r: Dictionary) -> void:
	var one := One.new()
	one.row = r
	one.by = a
	one.part = r["part"]
	one.pull = r["pull"]
	one.pull_to = one.pull
	one.turns = r["turns"]
	one.body = _missiles.kept(int(r["figure"]), a)
	if not one.body:
		return
	made += 1
	_has[a][int(r["own"])] = one
	one.body.at = _missiles._node_of(a, one.part)
	_turn(one, PI)
	_begin(one)
	all.append(one)


## Its next movement; the last one of the list again and again.
func _begin(one: One) -> void:
	var list: Array = one.row["begins"]
	var b: Array = list[mini(one.next, list.size() - 1)]
	one.next += 1
	_missiles._play(one.body, int(b[0]))
	if b.size() > 1:
		one.body.time = b[1]
		if one.body.mark:
			one.body.mark.stand_at(b[1])


## It is a missile from now on, with the attack its bearer plays. His place for it stays taken until he leaves the movement.
func _send(a: PortFighter, one: One, how: Dictionary) -> void:
	all.erase(one)
	_sent[a].append(int(one.row["own"]))
	var m := one.body
	m.blow = int(how["blow"]) + (a.blow if int(how["add"]) and a.blow != PortFighter.NONE else 0)
	_missiles.send_kept(m, int(how["script"]))


## It fades with the movement that script begins, still beside him, and is gone.
func _leave(one: One, script_: int) -> void:
	one.leaves = true
	_missiles._play(one.body, int(one.body.info["scripts"][str(script_)]["begins"]))


## One round of all of them.
func step() -> void:
	for one: One in all.duplicate():
		if not is_instance_valid(one.by) or one.by.defeated and not one.by.shown:      # he is gone, and no movement of his has said what becomes of it
			_remove(one)
			continue
		var m := one.body
		if one.by.shown:                                 # who is out of sight for a while leads nothing
			_follow(one)
		m.time += 1
		if m.time >= m.lengths.get(m.now, 0.0):
			if one.leaves:
				_remove(one)
				continue
			if one.next < (one.row["begins"] as Array).size():
				_begin(one)
		if m.mark:
			m.mark.at = m.at
			m.mark.heading = m.heading
			m.mark.lean = m.lean
			m.mark.step(not one.leaves and one.next >= (one.row["begins"] as Array).size())


## Mover_UpdateFollow, way 4: a share of the way to its part in each picture. The share glides only upwards; a smaller one counts at once.
func _follow(one: One) -> void:
	one.pull = minf(one.pull + one.change, one.pull_to) if one.change > 0 else one.pull_to
	var to := _missiles._node_of(one.by, one.part)
	one.body.at = one.body.at.lerp(to, 1 - pow(1 - one.pull, 1.0 / PICTURE))
	_turn(one, one.turns)


## Turner_Update with a fixed speed: towards the way his part is turned, by this angle at most.
func _turn(one: One, most: float) -> void:
	var n := one.by.moves.numbered(one.part)
	if n < 0 or n >= one.by._is.size():
		return
	one.by.posed()
	var goal := one.by._is[n].basis.orthonormalized().get_rotation_quaternion()
	var now := PortMissiles.turned(one.body).get_rotation_quaternion()
	var off := (now * Vector3.FORWARD).angle_to(goal * Vector3.FORWARD)      # as the original: between the two ways ahead, not of the whole turn
	var angles := (now.slerp(goal, minf(most / off, 1)) if off > 0 else goal).get_euler()
	one.body.heading = -angles.y
	one.body.lean = Vector3(angles.x, 0, angles.z)


## Between the last two rounds, u from 0 to 1. eye: how the camera is turned.
func show_between(u: float, eye: Basis) -> void:
	for one in all:
		if one.body.mark:
			one.body.mark.visible = one.by.shown
			one.body.mark.show_between(u, eye)


## Those somebody has now, by their own number; the ones he has sent and not yet replaced are not among them.
func of(a: PortFighter) -> Dictionary:
	var out := {}
	for one in all:
		if one.by == a and not one.leaves:
			out[int(one.row["own"])] = one
	return out


## It is gone.
func _remove(one: One) -> void:
	all.erase(one)
	if one.body.mark:
		one.body.mark.queue_free()
