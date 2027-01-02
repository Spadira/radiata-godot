class_name PortWild
extends RefCounted
## What lives outside: the behaviour of creatures, and whoever else a room places by its script 99. What they do stands in scripts of their own files
## (data/scripts/wild, tools/export_wild.py); here is what those ask for: walls between two, who bumped into whom, the foot of a kick.
## Cond_WallBetween, Body_WallBetween, ActorValue_Touched, Kick_People, Body_HitByLine, Person_React of the game.

const LAST_WHO_ANSWERS := 0x8cb    # figures from this number on have nothing for a kick
const FOOT := [-14.0, 14.0, 28.0]  # three lines beside his middle
const REACH := 75.0  # centimetres before him

var people: PortPeople  # everybody in the room
var figures := {}                  # number -> shape, pace of turning (wild_bodies.json)
var calm := 0                      # rounds in which nobody counts as bumped into: just after loading, when one may stand on the place he was loaded at
var touched := {}                  # who bumped into the leader, or he into them, since the scripts ran last
var _sets := {}                    # number -> set -> kind -> number -> script


## Shapes of creatures and things are laid beside those of people.
static func open(with: PortPeople) -> PortWild:
	var w := PortWild.new()
	w.people = with
	var path := with.data.path_join("scripts/wild_bodies.json")
	if FileAccess.file_exists(path):
		var all: Dictionary = PortKnown.json(path)
		for k: String in all:
			w.figures[int(k)] = all[k]
			with.bodies.shapes[int(k)] = all[k]
	return w


## A figure for somebody who may get behaviour of his own: creatures and things, copies of people.
func figure_for(who: int) -> PortActor:
	if who & 0xffff <= 1000 and not who >> 16:
		return PortActor.new()
	var b := PortBeast.new()
	var f: Dictionary = figures.get(who & 0xffff, {})
	if f:
		b.turns_at = f["speed"]
		b.stops_at = f["stops"]
	return b


## Command 20 names the set of scripts he lives by.
func behave(one: PortPeople.One, number: int) -> void:
	var b := one.actor as PortBeast
	if b:
		b.behaviour = number
		b.free = true
		b.wish = b.heading


## A script of the set somebody lives by; [] = none.
func words_of(who: int, kind: int, number: int) -> Array:
	return _of(who).get(str(kind), {}).get(str(number), [])


## Which of its sets of behaviour somebody has, 0 = none.
func behaviour_of(who: int) -> int:
	var one: PortPeople.One = people.ones.get(who)
	var b := one.actor as PortBeast if one else null
	return b.behaviour if b else 0


## A line of its text.
func text_of(who: int, line: int) -> Array:
	return _of(who).get("text", {}).get(str(line), [])


## Scripts of somebody by kind and number, read when they are first needed; {} for those without behaviour.
func _of(who: int) -> Dictionary:
	var one: PortPeople.One = people.ones.get(who)
	var b := one.actor as PortBeast if one else null
	if not b or not b.behaviour:
		return {}
	var n := who & 0xffff
	if not _sets.has(n):
		var file := "scripts/%s/%d.json" % ["people" if n < 1000 else "wild", n]
		var path := people.data.path_join(file)
		_sets[n] = PortPageNames.put(people.data, file, PortKnown.take(path)) if Mods.content.exists(path) else {}
	return _sets[n].get(str(b.behaviour), {})


## Condition 11h: a wall between two of them, or between one and a point so far off at so many degrees from where he looks.
func wall_between(a: int, b: int, r: PortScripts.Run) -> bool:
	var one := people._walker(people.scripts.actor(a & 0xffffff, r))
	if not one or not people.ground:
		return false
	var goal := one.at
	if b >> 31 & 1:
		var way := one.heading + deg_to_rad(b >> 16 & 0x7fff)
		goal += Vector3(sin(way), 0, cos(way)) * (b & 0xffff)
	else:
		var other := people._walker(people.scripts.actor(b & 0xffffff, r))
		if not other:
			return false
		# Body_WallBetweenActors (002a2df0) uses both recorded floor pieces.
		var floor_map := people.ground
		if not floor_map._wall(one._piece, one.at, other.at).is_empty():
			return true
		return other._piece != one._piece and not floor_map._wall(other._piece, one.at, other.at).is_empty()
	return wall(one.at, goal, one._piece)


## A wall between two places. piece: the piece of floor the first one lies on; at another piece its walls count too, from there.
func wall(from: Vector3, to: Vector3, piece: int) -> bool:
	return people.ground.parts(from, to, piece)


## Walls and ground for somebody who walks by himself; at is where he wants to be, from where he was.
func settle(one: PortPeople.One, from: Vector3, bumped: bool) -> void:
	var b := one.actor as PortBeast
	if b:
		b.settle(from, bumped, func(at: Vector3) -> bool:
			return not b.bumps or not people.bodies.step(one.id, from, at, b.heading, false, people._others(one.id))[1])


## The foot of his kick is there: who is hit gets their script for it. true = somebody answers.
func kick() -> bool:
	var me := people.leader
	var way := Vector3(sin(me.heading), 0, cos(me.heading)) * REACH
	var side := Vector3(sin(me.heading + PI / 2), 0, cos(me.heading + PI / 2))
	for one: PortPeople.One in people.ones.values():
		var a := one.actor
		if not a or not a.shown or one.id == 1 or not _may_be_kicked(a):
			continue
		var s: Dictionary = people.bodies.of(one.id)
		if not s.has("radius"):
			continue
		var high := me.at.y - 5
		if a.at.y + 30 < high or high < a.at.y - float(s["high"]):
			continue
		if not FOOT.any(func(x: float) -> bool: return _crosses(s, a, me.at + side * x, me.at + side * x + way)):
			continue
		people.strike()
		if _react(one):
			return true
	return false


## Not whose body says no, nor who is in a usual movement of those in the air (Kick_People). The marks against talking and kicking are not asked: who has them is hit.
static func _may_be_kicked(a: PortActor) -> bool:
	return a.can_be_kicked and (a.order != 0 or a._group != PortGait.FLIES)


## Starts the script for a kick (kind 12); not while one like it runs. People with a day of their own have their own way, but not their copies. true = there is one.
func _react(one: PortPeople.One) -> bool:
	if one.id & 0xffff >= LAST_WHO_ANSWERS or people.scripts.running(12, 0) or people.scripts.running(13, 0):
		return false
	if one.id <= PortPeople.PEOPLE:
		return people.kicked(one)
	var r := people.scripts.start(12, 0, one.id)
	return r != null and r.pc != 0                       # one that was over at once is no answer (Script_Start gives -1)


## Does the line touch this shape? A ball by its distance, a rectangle by its corners.
static func _crosses(s: Dictionary, a: PortActor, from: Vector3, to: Vector3) -> bool:
	var middle := PortBodies._middle(s, a.at, a.heading)
	if int(s["kind"]) == 1:
		return PortGround.meets_circle(Vector2(from.x, from.z), Vector2(to.x, to.z), Vector2(middle.x, middle.z), float(s["radius"]))
	var u := (from - middle).rotated(Vector3.UP, -a.heading)
	var v := (to - middle).rotated(Vector3.UP, -a.heading)
	var x: float = s["wide"]
	var z: float = s["deep"]
	var corners := [Vector2(x, z), Vector2(-x, z), Vector2(-x, -z), Vector2(x, -z)]
	return range(4).any(func(i: int) -> bool: return PortGround.lines_meet(corners[i], corners[(i + 1) % 4], Vector2(u.x, u.z), Vector2(v.x, v.z)))
