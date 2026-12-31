class_name PortWalker
extends RefCounted
## For tests: the legs of an honest player. It moves Jack with the stick and the buttons only: a way over the floor of the room, a way from room to room by the doors,
## up to a person, onto a piece of floor. Nothing here sets a place. Lengths in cm, angles in radians, times in rounds of 1/60 s.

const FINE := 40.0                 # side of a square of the net laid over the floor, in small rooms
const COARSE := 90.0               # and in the largest
const PART := 20.0                 # between two squares the floor is looked at this often
const CLIMB := 90.0                # a step up higher than this is no way; down he jumps
const THERE := 22.0                # so near counts as arrived at a point of the way
const WAGON := 0x19e                # flag: the wagon is under way
const GOAT := 1017                 # who draws it
const LEAD := 480.0                # cm he may be ahead of the goat
const CLOSE := 330.0               # cm at which he goes on
const STUCK := 100                 # rounds without getting on, then another way is looked for
const MOST := 60000                # squares looked at for one way

const KICK := 50.0                 # cm from him to the area his foot shall strike; it reaches 55
var _crossing := false             # on the way to a door that leads across the room
var _crossed := {}                 # those he has used since he came into this room, and visit -> which coming it was
var _back := {}                    # those that lead back to where he was before
var _waiting := false              # he waits for the wagon
var field: PortField               # the game that is played; the check sets it anew after loading
var tick: Callable                 # plays one round; true = something else has begun (a scene), the way is given up
var shut := {}                     # "room:door" -> day * 24 + hour in which it did not open
var walked := 0.0                  # cm in all
var why := ""                      # why the last way failed
var heard := ""                    # what was last said to him while he walked
var _net := {}                     # square -> squares beside it: [square, place, cost]; of one room and one state of its floor
const SEES := 800.0                # cm a creature sees and follows him, about (creatures.csv)
const GATE := 900.0                # as near as this to the goal something shut may be in the way, cm
const AWAY := 8.0                  # beside a creature a step counts so many times more
const PATIENCE := 45               # so many new ways round creatures (40 rounds each), then he goes on and takes the fight
var _turned := 0                   # how many there were on this walk
var _almost := Vector3.INF          # the place nearest to the goal that the last search has reached
var _gate := false                 # he stands before something that may open
var _talks: PortPeople.One = null    # whom he goes to for a word: from another floor he stops where the game lets him talk
var seeks := 0                     # the creature he wants to fight
var _net_of := []                  # which that is
var _edges := {}                   # room -> ways out of it: [kind "door" or "area", number, room behind]


## Size of the squares for the room he is in.
func _side() -> float:
	var all := 0.0
	for p: Dictionary in field.ground.pieces:
		if p.layer == 0:
			all += (p.box[3] - p.box[0]) * (p.box[5] - p.box[2])
	return clampf(sqrt(all) / 90, FINE, COARSE)


## The square of a place: column, height of a storey, row.
func _square(at: Vector3, side: float) -> Vector3i:
	return Vector3i(floori(at.x / side), roundi(at.y / 200), floori(at.z / side))


## Can he go straight from a to b? Gives the place where he ends, or INF. The floor in between is looked at with the rule he walks by (PortGround.move).
func _straight(a: Vector3, b: Vector3) -> Vector3:
	var g := field.ground
	g.under(a)
	var on := g.piece
	var at := a
	var n := ceili(Vector2(b.x - a.x, b.z - a.z).length() / PART)
	for i in range(1, n + 1):
		var goal := a.lerp(b, float(i) / n)
		goal.y = at.y
		var to: Array = g.move(at, goal, on)
		if not to[1] or absf(to[0].x - goal.x) > 1 or absf(to[0].z - goal.z) > 1 or at.y - to[0].y > CLIMB:
			return Vector3.INF
		at = to[0]
		on = g.piece
	return at


## Squares he can step to from this one, kept as long as the floor of the room stays as it is.
func _beside(key: Vector3i, at: Vector3, side: float) -> Array:
	if _net.has(key):
		return _net[key]
	var out := []
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			if dx or dz:
				var to := _straight(at, Vector3((key.x + dx + 0.5) * side, at.y, (key.z + dz + 0.5) * side))
				if to.is_finite():
					# a square with a door in it ends the way, whoever does not want to go there keeps off
					field.ground.under(to)
					var door := field.ground.word >> 16 & 255
					out.append([_square(to, side), to, side * (1.4142 if dx and dz else 1.0), door if door < 100 else 0])   # from 100 on it is the ground before a door
	_net[key] = out
	return out


## A way over the floor from where he stands to within `near` of a place, as points; empty = none. door: the door that may be stepped into (0 = none).
## Narrow paths slip through a wide net, so it is drawn twice more, finer each time, when nothing is found.
func way(goal: Vector3, near: float, door := 0) -> Array:
	var side := _side()
	for k in 3:
		var points := _way(goal, near, door, side)
		if points:
			return points
		side /= 1.8
	return []


## Where the creatures of the room are that would fight him, seen from afar as a player sees them; the one he seeks is none.
func _dangers() -> Array:
	var out := []
	if _turned > PATIENCE:
		return out
	for one: PortPeople.One in field.people.ones.values():
		var n := one.id & 0xffff
		if n > 1000 and n < 1200 and n != GOAT and n != seeks and one.actor and one.actor.shown:
			out.append(one.actor.at)
	return out


## The search itself, with squares of this side (A*).
func _way(goal: Vector3, near: float, door: int, side: float) -> Array:
	var floor_now := [field.room.id, side, field.ground.pieces.map(func(p: Dictionary) -> int: return p.off)]
	if floor_now != _net_of:
		_net_of = floor_now
		_net = {}
	var from := field.jack.at
	var first := _square(from, side)
	var place := {first: from}
	var before := {}
	var cost := {first: 0.0}
	var open := {0: [first]}                             # estimated length of the whole way / side -> squares
	var least := 0
	var end: Variant = null
	var best := INF
	var shut_off := {}
	var dangers := _dangers()
	var start_at := Vector2(from.x, from.z)
	_net.erase(first)                                    # he stands somewhere in it, not in its middle
	for guard in MOST:
		while not open.has(least):
			least += 1
			if open.is_empty() or least > 100000:
				break
		if open.is_empty():
			break
		var key: Vector3i = open[least].pop_back()
		if open[least].is_empty():
			open.erase(least)
		if shut_off.has(key):
			continue
		shut_off[key] = true
		var at: Vector3 = place[key]
		var left := Vector2(goal.x - at.x, goal.z - at.z).length()
		var off := at.distance_to(goal)                  # with the height: in a stairwell the floor above is no nearer (room 29a)
		if off < best:
			best = off
			_almost = at
		if left <= maxf(near, side * 0.75) and absf(goal.y - at.y) < 150:
			end = key
			break
		for x: Array in _beside(key, at, side):
			if shut_off.has(x[0]) or x[3] and x[3] != door:
				continue
			var c: float = cost[key] + x[2]
			for d: Vector3 in dangers:                   # a way round a creature may be long
				c += AWAY * maxf(0, 1 - x[1].distance_to(d) / SEES) * x[2]
			if c < cost.get(x[0], INF):
				cost[x[0]] = c
				place[x[0]] = x[1]
				before[x[0]] = key
				var f := maxi(int((c + Vector2(goal.x - x[1].x, goal.z - x[1].z).length()) / side), least)
				if not open.has(f):
					open[f] = []
				open[f].append(x[0])
	_net.erase(first)
	if end == null:
		why = "no way over the floor from %s to %s, %.0f cm are missing (%d squares)" % [from, goal, best, shut_off.size()]
		return []
	var points := [goal] if near < side else []
	var k: Vector3i = end
	while before.has(k):
		points.push_front(place[k])
		k = before[k]
	return points if points else [goal]


## Pushes the stick so that he goes this way, 0 lets go. The stick counts from the camera (PortField), so its look is taken off.
func push(heading: float, how := 1.0) -> void:
	var look := field.rails.target - field.rails.eye
	var a := heading - atan2(look.x, look.z)
	field.hand = Vector2(sin(a), -cos(a)) * how


## Lets the stick go.
func let_go() -> void:
	field.hand = Vector2.ZERO


## Goes to within `near` of a place. moving: gives the place anew when it moves. Returns 0 arrived, 1 something has begun, 2 no way, 3 he is in another room now.
func go(goal: Vector3, near := 0.0, door := 0, moving := Callable()) -> int:
	var here := field.room.id
	var trial := 0
	_turned = 0
	while trial < 6:
		trial += 1
		if moving:
			var now: Vector3 = moving.call()
			if not now.is_finite():
				why = "the one he goes to is gone"
				return 2
			goal = now
		for i in 1200:                                   # on a lift that moves there is no way anywhere yet: it leads him off at its end (rooms 1be, 1c1)
			if not _rides() or field._led:
				break
			let_go()
			if await tick.call():
				return 1
			if field.room.id != here:
				return 3
		var points := way(goal, near, door)
		if not points:
			let_go()
			if _in_reach():
				return 0
			if _crossing:
				return 2
			var failed := why
			var before_it := _almost                         # the ways to other doors that are tried next leave their own
			_crossing = true
			var how := await _cross(door)
			_crossing = false
			if how == 0:
				continue
			if how == 2 and not _gate and before_it.is_finite() and before_it.distance_to(goal) < GATE:      # some gates open when one stands before them (room 31, script 200)
				var here_at := before_it
				_gate = true
				how = await go(here_at)
				for k in 160:
					if how != 0:
						break
					if await tick.call():
						how = 1
					elif field.room.id != here:
						how = 3
				_net_of = []
				var there := how == 0 and way(goal, near, door)
				if there:
					how = await go(goal, near, door, moving)
				elif how == 0:
					how = 2
				_gate = false
				if there or how != 2:
					return how
			why = failed
			return how
		var i := 0
		var best := INF
		var since := 0
		var rounds := 0
		var renew := false
		while i < points.size() and not renew:
			var at := field.jack.at
			var to: Vector3 = points[i]
			var left := Vector2(to.x - at.x, to.z - at.z)
			var last := i == points.size() - 1 and not near
			if left.length() < (THERE / 3 if last else THERE):
				i += 1
				best = INF
				since = 0
				continue
			if _waits():
				let_go()
				since = 0
			else:
				push(atan2(left.x, left.y), 0.4 if last and left.length() < 70 else 1.0)
			if await tick.call():
				let_go()
				return 1
			if field.room.id != here:
				let_go()
				return 3
			walked += Vector2(field.jack.at.x - at.x, field.jack.at.z - at.z).length()
			rounds += 1
			if _crossing and _in_reach():
				let_go()
				return 0
			if left.length() < best - 0.5:
				best = left.length()
				since = 0
			else:
				since += 1
			if field.jack.at.distance_to(at) > 150 and not field.jack.in_air():      # a fight or a script has put him elsewhere
				renew = true
			if since > STUCK:
				renew = true
				why = "held at %s on the way to %s in %s" % [field.jack.at, goal, here]
				if OS.has_environment("DOORS"):
					print("      ", why, "; next point %s, point %d of %d; near him: %s" % [to, i, points.size(), _near(400)])
			if moving and rounds % 90 == 89 and moving.call().distance_to(goal) > 60:
				renew = true
			if rounds % 40 == 39 and _dangers().any(func(d: Vector3) -> bool: return d.distance_to(field.jack.at) < 1.5 * SEES):      # they move
				renew = true
				trial -= int(rounds < 4000)
				_turned += 1
			if near and moving and Vector2(goal.x - at.x, goal.z - at.z).length() < near:
				break
		let_go()
		if not renew:
			return 0
		if since > STUCK:                                # a little to the side, whoever stands in the way
			push(randf() * TAU)
			for k in 25:
				if await tick.call():
					let_go()
					return 1
				if field.room.id != here:
					let_go()
					return 3
			let_go()
	return 2


## The wagon he leads home (flag 19e, rooms 31 and d) drives only near him, and more than 600 cm ahead of it he is turned back; closer than 200 in front of it
## it stands (script 2 of the goat 1017). So he goes on until it is LEAD behind him and waits until it has come up to CLOSE.
func _waits() -> bool:
	if field.state.flags[WAGON]:
		for one: PortPeople.One in field.people.ones.values():
			if one.id & 0xffff == GOAT and one.actor and one.actor.shown:
				var off := one.actor.at.distance_to(field.jack.at)
				_waiting = off > (CLOSE if _waiting else LEAD)
				return _waiting
	_waiting = false
	return false


## Who stands within so many cm of him, for the log: [number, place].
func _near(cm: float) -> Array:
	var out := []
	for one: PortPeople.One in field.people.ones.values():
		if one.actor and one.actor != field.jack and one.actor.at.distance_to(field.jack.at) < cm:
			out.append([one.id, one.actor.at.round()])
	return out


const LANDING := 200.0             # cm from the floor of the door he comes out by, at most
const ACROSS := 120.0              # cm: so far a door through a wall leads at least (the closets of room 209: from 281 to 129)

## Doors that lead from one side of a room to the other (their entry names no room, and their script orders none): as soon as he stands in one and looks its way he
## is taken across. Tries those he has not used since he came in. 0 = he is on another side now, 1 something has begun, 2 none helps, 3 another room.
func _cross(but: int) -> int:
	var here := field.room.id
	var visit := field.room.get_instance_id()            # the same room a second time: all its doors may be tried again
	if _crossed.get("visit") != visit:
		_crossed = {visit = visit}
		_back = {}
	var ways := ways_out(here)
	for x: Array in ways.filter(func(w: Array) -> bool: return not _back.has(w[1])) + ways.filter(func(w: Array) -> bool: return _back.has(w[1])):
		if x[0] != "door" or x[2] or x[1] == but or _crossed.has(x[1]) or x[3]:
			continue
		var all := places(x[1], false)
		if not all:
			continue
		var how := await go(all[0], 0.0, x[1])
		if how == 1 or how == 3:
			return how
		if _in_reach():
			return 0
		var strip := how == 2                            # he has to go straight at it, and the way he looks then is the way through
		if strip:
			how = await _last_bit(all)
			if how == 1 or how == 3:
				return how
		if how == 2 and field.jack.door != x[1] and not field._led:
			continue
		_crossed[x[1]] = true
		var from := field.jack.at
		var taken := false                               # the door has led him
		var ahead := field.jack.heading if strip else 0.0
		for i in 900:
			taken = taken or field._led
			var spot: Array = field.ground.entry(x[1])
			if i == 120 and spot and not taken and not _rides():      # his first steps may have led him off a narrow door (12 of room 209): once more, first the way the place with its number looks
				how = await go(all[0], 0.0, x[1])
				ahead = spot[1]
				if how == 2:
					how = await _last_bit(all)
					ahead = field.jack.heading
				if how == 1 or how == 3:
					return how
			if i % 12 == 0 and not field._led:
				push(ahead + i / 12 * TAU / 8, 0.5)      # it asks which way he looks
			elif i % 12 == 8 and not field._led:
				field._talk = true                       # a ladder asks for the button as well
			if await tick.call():
				let_go()
				return 1
			if field.room.id != here:
				let_go()
				return 3
			if i > 20 and not field._led and not _rides() and field.jack.at.distance_to(from) > (ACROSS if taken else 250.0):
				taken = true
				break
		let_go()
		if taken and field.jack.at.distance_to(from) > ACROSS:
			_landed()
			return 0
		var through: Array = field.ground.entry(x[1])
		if through and not taken:                        # as a player does it: a step back, then the stick held straight at the door, with the button
			from = field.jack.at
			for i in 360:
				if not field._led:
					push(through[1] + (PI if i < 40 else 0.0))
				field._talk = i >= 40 and i % 20 == 0
				if await tick.call():
					let_go()
					return 1
				if field.room.id != here:
					let_go()
					return 3
				if i > 60 and not field._led and not _rides() and field.jack.at.distance_to(from) > ACROSS:
					let_go()
					_landed()
					return 0
			let_go()
	_crossed = {}                                        # the next walk may try them all again
	_back = {}
	return 2


## The door beside which he has come out leads back: it is tried last. A closet of room 209 has no other.
func _landed() -> void:
	for x: Array in ways_out(field.room.id):
		if x[0] == "door" and not x[2] and places(x[1], false).any(func(p: Vector3) -> bool: return p.distance_to(field.jack.at) < LANDING):
			_back[x[1]] = true


## The floor of some doors is a strip narrower than a square of the net (door 12 of room 209, 10 cm), so no way ends on it: from the nearest square he goes straight at it.
## places: where the door is entered. 0 = he stands there or is led, 1 something has begun, 2 too far away, 3 another room.
func _last_bit(places_of: Array) -> int:
	if not _almost.is_finite():
		return 2
	var here := field.room.id
	var near_to: Vector3 = places_of[0]
	for p: Vector3 in places_of:
		if p.distance_to(_almost) < near_to.distance_to(_almost):
			near_to = p
	if near_to.distance_to(_almost) > FINE * 1.5:
		return 2
	var how := await go(_almost)
	if how:
		return how
	for i in 60:
		if field._led or field.jack.door:
			break
		push(atan2(near_to.x - field.jack.at.x, near_to.z - field.jack.at.z), 0.5)
		if await tick.call():
			let_go()
			return 1
		if field.room.id != here:
			let_go()
			return 3
	let_go()
	return 0 if field._led or field.jack.door else 2


## Whether a door of the room still has him in its script: on a lift he is free while it moves, and is led off it at the end (room 1be, script 100).
func _rides() -> bool:
	return field.people.scripts.runs.any(func(r: PortScripts.Run) -> bool: return r.kind == 3 and r.who == 1 and r.number < 200 and r.pc > 0)


## Stands still until a button counts: a kick pressed while he comes to a stand is lost (jack.gd, _read), so whoever kicks waits for that first, as a player does.
func settle() -> bool:
	for i in 40:
		if i >= 6 and field.jack.moves.time >= 0:
			break
		if await tick.call():
			return true
	return false


## Turns to a direction with the stick; that takes a few small steps.
func face(heading: float) -> bool:
	for i in 12:
		if absf(wrapf(heading - field.jack.heading, -PI, PI)) < 0.15:
			break
		push(heading, 0.3)
		if await tick.call():
			return true
	let_go()
	return await settle()


## Places on the floor of this room from which door n is entered, or that lie on area n of the events: one for each triangle, the nearest first.
func places(n: int, area: bool) -> Array:
	var out := []
	var at := field.jack.at
	for p: Dictionary in field.ground.pieces:
		if p.off or p.layer != (1 if area else 0):
			continue
		for i in p.tri.size():
			var word: int = p.no[i]
			if area:                                     # each of the three bytes can hold an area, the piece says which count (PortGround.under)
				var on := 0
				for k in 3:
					if p.bytes >> k & 1 and word >> 8 * k & 255 == n:
						on = n
				word = on
			if not area and (word >> 16 & 255 != n or word & 0x80) or area and word & 255 != n:
				continue
			var t: PackedFloat32Array = p.tri[i]
			var middle: Vector3 = Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3 + p.shift
			var tries: Array = [middle, middle.lerp(Vector3(t[0], t[1], t[2]) + p.shift, 0.6), middle.lerp(Vector3(t[3], t[4], t[5]) + p.shift, 0.6), middle.lerp(Vector3(t[6], t[7], t[8]) + p.shift, 0.6)]
			if area and maxf(t[3] - t[0], maxf(t[6] - t[3], maxf(t[0] - t[6], maxf(t[5] - t[2], maxf(t[8] - t[5], t[2] - t[8]))))) > 400:      # a large one lies partly over closed or lower ground
				for k in 100:
					var a := (k % 10 + 0.5) / 10
					var b := (k / 10 + 0.5) / 10
					if a + b < 1:
						tries.append(Vector3(t[0], t[1], t[2]) * a + Vector3(t[3], t[4], t[5]) * b + Vector3(t[6], t[7], t[8]) * (1 - a - b) + p.shift)
			for m: Vector3 in tries:
				field.ground.under(m + Vector3(0, -5, 0))
				if field.ground.word >= 0 and not field.ground.word & 0x80 and absf(field.ground.y - m.y) < 100:
					if not area or n in [field.ground.event & 255, field.ground.event >> 8 & 255, field.ground.event >> 16 & 255]:
						out.append(Vector3(m.x, field.ground.y, m.z))
	out.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(at) < b.distance_to(at))
	return out


## Does he stand on area n of the events?
func stands_on(n: int) -> bool:
	field.ground.under(field.jack.at)
	var e := field.ground.event
	return n in [e & 255, e >> 8 & 255, e >> 16 & 255]


## Goes onto area n of the events of this room. As go().
func onto(n: int) -> int:
	var all := places(n, true)
	why = "area %d is not on the floor of room %s" % [n, field.room.id]
	for i in mini(all.size(), 8):
		var how := await go(all[i * all.size() / mini(all.size(), 8)], 0.0)
		if how != 2:
			return how
	if all:
		why = "none of %d places of area %d in room %s is reached from %v (the nearest %v)" % [all.size(), n, field.room.id, field.jack.at, all[0]]
	return 2


## Kicks area n of the events, which nobody can stand on (chests and the like lie on closed ground): goes to where his foot reaches it, turns to it and kicks.
## 1 = something has begun, 0 = nothing answers, 2 = no place for it is reached.
func strike(n: int) -> int:
	var g := field.ground
	var from := []                                       # [where he stands, heading]
	for p: Dictionary in g.pieces:
		if p.off or p.layer != 1:
			continue
		for i in p.tri.size():
			if not range(3).any(func(k: int) -> bool: return p.bytes >> k & 1 and p.no[i] >> 8 * k & 255 == n):
				continue
			var t: PackedFloat32Array = p.tri[i]
			var middle: Vector3 = Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3 + p.shift
			var feet := [middle]
			for c in 3:                                  # of a large piece only the edge can be reached
				feet.append(middle.lerp(Vector3(t[c * 3], t[c * 3 + 1], t[c * 3 + 2]) + p.shift, 0.8))
			for foot: Vector3 in feet:
				for k in 16:
					var a := k * TAU / 16
					g.under(foot - Vector3(sin(a), 0.1, cos(a)) * KICK)
					if g.word >= 0 and not g.word & 0x80 and absf(g.y - foot.y) < 60:
						from.append([Vector3(foot.x - sin(a) * KICK, g.y, foot.z - cos(a) * KICK), foot])
	var at := field.jack.at
	from.sort_custom(func(a: Array, b: Array) -> bool: return a[0].distance_to(at) < b[0].distance_to(at))
	why = "nobody can stand beside area %d of room %s" % [n, field.room.id]
	var reached := false
	for i in mini(from.size(), 8):
		var place: Array = from[i * from.size() / mini(from.size(), 8)]
		var how := await go(place[0], 0.0)
		if how == 2:
			continue
		if how:
			return how
		reached = true
		var to: Vector3 = place[1] - field.jack.at
		if await face(atan2(to.x, to.z)):
			return 1
		field._kick = true
		for k in 90:
			if await tick.call():
				return 1
			if field.people.scripts.running(3, n):
				return 1
	if reached:
		why = "area %d of room %s does not answer a kick" % [n, field.room.id]
	return 0 if reached else 2


## Goes into door n. 3 = he is in the room behind it.
func door(n: int) -> int:
	var here := field.room.id
	var all := places(n, false)
	why = "door %d is not on the floor of room %s" % [n, here]
	heard = ""
	var tried: Array = []                                # places in it from which it did not open
	for at: Vector3 in all.slice(0, 12):
		if tried.size() > 2 or tried.any(func(x: Vector3) -> bool: return x.distance_to(at) < 20):
			continue
		var how := await go(at, 0.0, n)
		if how == 0:                                     # he stands in it. Some open by themselves, most ask for the button and for his looking at them (script of the door: "looks the same way as place 50")
			var ahead := field.jack.heading
			for turn: float in [0.0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4, PI]:
				if await face(ahead + turn):
					return 1
				if OS.has_environment("DOORS"):
					var r := field.people.scripts.running(3, -1)
					print("        door %d of %s: at %s looks %.2f, stands on door %d, script %s, its place looks %s or %s, flags 0 to 15 %s" % [n, here, field.jack.at, field.jack.heading, field.jack.door, [r.number, r.pc] if r else [], field.ground.entry(250 + n), field.ground.entry(n), field.state.flags.slice(0, 16)])
				field._talk = true
				for i in 400:
					if await tick.call():
						return 1
					if field.room.id != here:
						return 3
					if i > 30 and not field._led and not field.people.message.up and not field._busy:
						break
				if field.jack.door != n:                 # the steps for turning have taken him out of it
					how = await go(at, 0.0, n)
					if how == 1 or how == 3:
						return how
			why = "door %d of room %s does not open at %s%s" % [n, here, field.state.hour_text(), ": " + heard if heard else ", script %s" % [field._doors.filter(func(d: Array) -> bool: return int(d[0]) == n)]]
			tried.append(at)
			continue                                     # at its edge a turn takes him out of it: further in
		if how != 2:
			return how
	return 0 if tried else 2


## Ways out of a room: [kind, number, room behind or "", conditions]. Its doors, and floor and door scripts that order another room (command 40). For doors all entries
## of the room's list in its order; the first whose conditions hold counts (Doors_Update), and "" as the room behind means that he is refused.
func ways_out(id: String) -> Array:
	if _edges.has(id):
		return _edges[id]
	var out := []
	var file := field.data.path_join("rooms/%s/walk.json" % id)
	if FileAccess.file_exists(file):
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
		var by_script := {}                              # script of the room -> rooms it orders
		var scripts := field.people.scripts_of_room(id.hex_to_int())
		for number: String in scripts:
			var words: Array = scripts[number]
			var at := 3
			while at < words.size():
				var w := int(words[at])
				if w & 255 == 0x40 and not w >> 16 & 0x80 and at + 1 < words.size():
					by_script[int(number)] = by_script.get(int(number), []) + ["%x" % (int(words[at + 1]) & 0xffff)]
				at += 1 + (w >> 8 & 255 if w & 255 < 0xf0 else 0)
		for d: Array in info.get("doors", []):
			var to: Array = [d[2]] if d[2] else by_script.get(int(d[1]), [])
			out.append(["door", int(d[0]), to[0] if to else "", d[4]])
		var areas := {}
		for p: Dictionary in info["floor"]:
			if int(p.layer) == 1:
				for n: float in p.no:
					for k in 3:
						if int(p.bytes) >> k & 1:
							areas[int(n) >> 8 * k & 255] = true
		for n: int in areas:
			for to: String in by_script.get(n, []):
				out.append(["area", n, to, []])
	_edges[id] = out
	return out


## Doors from the room he is in to another, the fewest first found: [kind, number, room] each. Doors that did not open within the last three hours are left out.
func plan(to: String) -> Array:
	var from := field.room.id
	var came := {from: null}
	var line := [from]
	var hour := field.state.clock / PortState.HOUR
	while line:
		var id: String = line.pop_front()
		if id == to:
			break
		var known := {}                                  # doors whose entry has been found
		for x: Array in ways_out(id):
			if x[0] == "door":
				if known.has(x[1]) or x[3].any(func(c: Array) -> bool: return not field.people.scripts.holds(int(c[0]), int(c[1]), int(c[2]), field._asker)):
					continue
				known[x[1]] = true
			if not x[2] or came.has(x[2]) or hour - shut.get("%s:%d" % [id, x[1]], -99) < 3:
				continue
			came[x[2]] = [id, x]
			line.append(x[2])
	if not came.has(to):
		return []
	var out := []
	var at := to
	while came[at]:
		out.push_front(came[at][1])
		at = came[at][0]
	return out


## Walks to another room through all doors between. true = something has begun or he is there; look at the room.
func to_room(to: String) -> bool:
	for guard in 60:
		if field.room.id == to:
			return true
		var doors := plan(to)
		if not doors:
			why = "no doors lead from %s to %s; %s; shut: %s" % [field.room.id, to, why, shut]
			return false
		var x: Array = doors[0]
		var here := field.room.id
		var how: int = await door(x[1]) if x[0] == "door" else await onto(x[1])
		if how == 0 and x[0] == "area":
			for i in 200:
				if await tick.call():
					return true
				if field.room.id != here:
					break
		if how == 1:
			return true
		if field.room.id == here:                        # it is shut, or there is no way to it
			shut["%s:%d" % [here, x[1]]] = field.state.clock / PortState.HOUR
			print("      %s:%d to %s: %s" % [here, x[1], x[2], why])
		elif field.room.id != x[2]:                      # it led somewhere else than thought
			print("      %s:%d leads to %s, not to %s" % [here, x[1], field.room.id, x[2]])
			shut["%s:%d" % [here, x[1]]] = field.state.clock / PortState.HOUR
	return false


## Goes to a person of this room and speaks to him, or kicks. 1 = something has begun, 0 = he has spoken, 2 = not reached.
func speak(one: PortPeople.One, kick := false) -> int:
	_talks = null if kick else one
	var how := await _speak(one, kick)
	_talks = null
	return how


## Whether the one he goes to for a word can be talked to from here, standing.
func _in_reach() -> bool:
	return _talks != null and not field._led and field.people.whom_to_talk_to() == _talks


## The way there and the word itself, for speak().
func _speak(one: PortPeople.One, kick: bool) -> int:
	for trial in 5:
		if not one.actor:
			why = "%d is not in %s" % [one.id, field.room.id]
			return 2
		var place := func() -> Vector3: return one.actor.at if one.actor else Vector3.INF
		var how := await go(one.actor.at, 80.0 - 12 * trial if kick else 110.0, 0, place)      # a kick has to reach him
		if how == 2 and one.actor and not kick:              # behind a counter: from as far as he can still be talked to (PortPeople.whom_to_talk_to)
			how = await go(one.actor.at, float(field.people.bodies.of(one.id).get("talk", [300])[0]) - 30, 0, place)
		if how == 1 or how == 3:
			return how
		if not one.actor:
			continue
		var to := one.actor.at - field.jack.at
		if await face(atan2(to.x, to.z)):
			return 1
		if kick or field.people.whom_to_talk_to() == one:      # copies, like the statues one travels with, cannot be talked to, only kicked
			var spoke := false
			for i in 1500:
				if not spoke and i % 60 == 0:
					field._talk = not kick                   # both at once would be a word
					field._kick = kick
				if await tick.call():
					return 1
				if field.people.talking():
					spoke = true
				elif spoke:
					for k in 60:                          # a scene may follow, and nobody answers so soon
						if await tick.call():
							return 1
					return 0
				elif i > 200:
					break
		elif how == 2:
			var near := false
			for k in 200:                                 # he walks about: perhaps he comes nearer
				if await tick.call():
					return 1
			if near:
				return 2
	why = "%d is not reached in %s: he at %s, Jack at %s; %s" % [one.id, field.room.id, one.actor.at if one.actor else null, field.jack.at, why]
	return 2
