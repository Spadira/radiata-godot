class_name PortMissileFlight
## How a missile that flies turns, where its own script lets it begin, what ends it and what it does then: `turns`, `asks` and `ends` of its pattern in battle/missiles.json (tools/missile_ends.py).
## Turner_Target, Turner_Update, Turner_SetSpeed, Push_Step, Arc_Step, Arc_Bounce and Mover_Hold of the game.

const TOO_SLOW := 50.0             # units a second: what falls slower than this lies still
const PETRIFIED := 10              # ailment that a light for him does not reach


## What its script does with it before it flies: its own place, and how it is turned.
static func begin(m: PortMissiles.Missile, fight: PortFight) -> void:
	m.pushed = Vector3.ZERO
	m.moves_on = m.way.has("push") or m.way.has("throw")
	var turns: Dictionary = m.way.get("turns", {})
	if turns.has("level"):
		m.lean = Vector3.ZERO
	if turns.has("like"):
		var like: PortFighter = m.owner if turns["like"][0] == "me" else m.target
		var more: Array = turns["like"][1]
		if like:
			m.heading = like.heading + float(more[1])
			m.lean = Vector3(more[0], 0, more[2])
	if turns.has("from"):
		var head := fight.head()                         # 4025 falls on the leader of the party, whomever the player leads
		var who: PortFighter = m.target if turns["from"][0] == "target" else head.actor as PortFighter if head else null
		if not who:
			return
		if turns.has("looks"):
			m.heading = atan2(who.at.x - m.owner.at.x, who.at.z - m.owner.at.z)
		var o: Array = turns["from"][1]
		m.at = who.at + PortMissileNames.turned(Vector3(o[0], o[1], o[2]), m.heading)
		if turns.has("looks"):
			look(m, who.at, false, PI)


## One picture of its way: it turns, then it goes along its own axes or on in its arc.
static func fly(m: PortMissiles.Missile, all: PortMissiles) -> void:
	_home(m, all)
	m.flown += 1
	if not m.moves_on:
		return
	var step := m.speed
	if m.thrown:
		var falls := float(m.way["throw"][2]) / 3600
		step.y += falls * 0.5
		m.speed.y += falls
		m.at += step
		if m.speed.y > 0:
			_land(m)
	elif m.way.has("push"):
		var p: Dictionary = m.way["push"]
		var far := float(p.get("far", 0.0))
		if far > 0 and m.pushed.length() >= far:      # asked before the step, so the last one may go beyond it
			m.moves_on = false
			return
		var bits := int(p.get("bits", 0))
		if bits & 1:
			m.speed += _three(p["change"])
		if bits & 2:
			m.speed = m.speed.max(_three(p["least"]))
		if bits & 4:
			m.speed = m.speed.min(_three(p["most"]))
		m.pushed += m.speed  # Push_Step accumulates before rotation. A reversal cancels earlier travel.
		step = along(m, m.speed)
		m.at += step
	else:
		return
	m.gone += step.length()


## A way in its own axes (x to its right, y down, z ahead) as one of the room (Actor_ApplyWay).
static func along(m: PortMissiles.Missile, way: Vector3) -> Vector3:
	var out := PortMissiles.turned(m) * Vector3(way.x, -way.y, -way.z)
	return Vector3(out.x, -out.y, -out.z)


## A throw comes down: on the floor it goes up again with a share of its speed, or its way is over.
static func _land(m: PortMissiles.Missile) -> void:
	var floor_y := PortMissileNames.floor_under(m.owner, m.at, m.over_floor)
	if m.at.y < floor_y:
		return
	m.at.y = floor_y
	m.speed *= float(m.way["throw"][3])
	m.speed.y = -m.speed.y
	m.moves_on = -m.speed.y * 60 >= TOO_SLOW


## Its order to turn towards the one it is for. The speed may glide to another one, and to 0: then it goes straight on.
static func _home(m: PortMissiles.Missile, all: PortMissiles) -> void:
	var h: Array = m.way.get("turns", {}).get("homes", [])
	if not h or not m.target or m.target.defeated or m.flown < int(h[5]) or m.acts and m.act < int(h[7]):
		return
	var since := m.homed - m.homed % 2                   # its speed changes once in a picture of the original
	m.homed += 1
	if h[6] >= 0 and since >= h[6]:
		return
	var speed: float = lerpf(h[0], h[1], minf(since / float(h[2]), 1)) if h[2] > 0 else h[1]
	look(m, all._node_of(m.target, h[4]) if h[4] else m.target.at, h[3] != 0, speed)


## Turns it towards a place, by this angle at most. flat: only its heading counts, and it comes level on the way.
static func look(m: PortMissiles.Missile, to: Vector3, flat: bool, most: float) -> void:
	if most <= 0:
		return
	var way := to - m.at
	var up := 0.0 if flat else atan2(-way.y, Vector2(way.x, way.z).length())
	var goal := Quaternion.from_euler(Vector3(up, -atan2(way.x, way.z), 0))
	var now := PortMissiles.turned(m).get_rotation_quaternion()
	var off := (now * Vector3.FORWARD).angle_to(goal * Vector3.FORWARD)      # the angle between the two ways ahead, not of the whole turn
	if off == 0:
		return
	var angles := now.slerp(goal, minf(most / off, 1)).get_euler()
	m.heading = -angles.y
	m.lean = Vector3(angles.x, 0, angles.z)


## Which of its ends has come, -1 = none: its script asks one after the other, once in a picture.
static func asked(m: PortMissiles.Missile, all: PortMissiles) -> int:
	if m.way.has("late") and m.moves_on:
		return -1
	for a: Array in m.way.get("asks", []):
		var yes := false
		match a[0]:
			"hit": yes = m.landed >= int(a[1])
			"floor": yes = all.height_of(m) <= int(a[1])
			"way": yes = not m.moves_on
			"walked": yes = m.gone >= float(a[1])
			"gone": yes = not m.target or not m.target.shown or (m.target.effects.ailment == PETRIFIED if int(a[1]) == PETRIFIED else m.target.defeated)
		if yes:
			return int(a[2])
	return -1


## This end begins.
static func end(m: PortMissiles.Missile, all: PortMissiles, which: int) -> void:
	m.state = PortMissiles.ENDS
	m.end = m.way["ends"][which]
	if m.end.has("play"):
		all._play(m, int(m.end["play"]))
	if m.end.has("off"):
		m.solid = false
	if m.end.has("fades"):
		m.fades = int(m.end["fades"])
		m.fades_from = m.fades
	if m.end.has("floor"):
		m.at.y = PortMissileNames.floor_at(m.owner, m.at)
	if m.end.has("push"):
		m.way = m.way.merged({push = m.end["push"]}, true)
		m.speed = _three(m.end["push"]["speed"])
		m.pushed = Vector3.ZERO
		m.moves_on = true
	if m.end.get("stops", -1) == 0:
		m.moves_on = false
	if m.end.has("after"):
		return
	_leave(m, all)
	if m.end.has("gone"):
		m.now = 0


## What this end leaves behind.
static func _leave(m: PortMissiles.Missile, all: PortMissiles) -> void:
	m.left = true
	for i: float in m.end.get("leaves", []):
		all._leave_one(m, int(i), int(m.way["burst"][int(i)].get("waits", 0)))


## One picture behind that: it flies on until its script throws its way away, or stays with the one it is for.
static func go_on(m: PortMissiles.Missile, all: PortMissiles) -> void:
	if m.ended == int(m.end.get("stops", -1)):
		m.moves_on = false
	m.ended += 1
	if m.end.has("hangs") and m.target and m.target.shown:
		var to := all._node_of(m.target, m.end["hangs"][0]) if m.end["hangs"][0] else m.target.at
		m.at = m.at.lerp(to, 1 - sqrt(1 - float(m.end["hangs"][1])))      # the share counts for a picture of the original, which is two of these
	else:
		fly(m, all)
	if m.end.has("after") and not m.left and all._played(m):
		_leave(m, all)
		m.now = 0


## Is everything over that this end waits for?
static func over(m: PortMissiles.Missile, all: PortMissiles) -> bool:
	if m.end.has("fades"):
		return m.fades <= 0
	return all._played(m) and (m.left or not m.end.has("after"))


## A list of three numbers as a place.
static func _three(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
