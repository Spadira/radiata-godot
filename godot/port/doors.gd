class_name PortDoors
extends RefCounted
## Keeps Jack out of the swing of a door that opens while he stands beside it. Jack_AvoidDoor, Jack_InDoorSwing of the game.
## Only parts named EVA_DOOR01 to EVA_DOOR50 count, only while an order moves them, and only the side to which they open.

const NEAR := 250.0                # cm from the hinge: farther doors do not matter
const REACH := 200.0               # cm: so far the leaf sweeps

var motion: PortMotion             # of the room
var _doors: Array = []             # [node, which way it looks when shut (radians)]
var _last := Vector2.INF           # x, z where he was pushed the last time
var _stuck := false                # the last push has not moved him


## The doors of a room just entered. Must be called while they are still shut: the way they look now is kept.
static func open(of: PortMotion) -> PortDoors:
	var d := PortDoors.new()
	d.motion = of
	for n in range(1, 51):
		var i := of._names.find("EVA_DOOR%02d" % n)
		if i >= 0 and of.parts.has(i):
			var ahead: Vector3 = of.parts[i].world.basis.z
			d._doors.append([i, atan2(ahead.x, ahead.z)])
	return d


## Jack's way of this round (cm), changed if it leads into a door that swings (Jack_AvoidDoor). From outside he goes round the hinge, who is in the way already
## is pushed out along the way the shut door looks: 1 cm a round, 8 near the hinge, 16 if he is stuck.
func step(at: Vector3, way: Vector3) -> Vector3:
	for d: Array in _doors:
		var hinge: Vector3 = motion.parts[d[0]].world.origin
		var far := at.distance_to(hinge)
		if far > NEAR:
			continue
		if not motion.orders.has(d[0]):                    # the first one near enough is the only one asked
			return way
		var wide: float = motion.orders[d[0]].time         # the moment its motion has got to stands for the degrees (Room_PartMotionValue 00277c90, third argument)
		var now := _swing(at, hinge, d[1], wide)
		if now != 1:
			_last = Vector2.INF
			_stuck = false
			if _swing(at + way, hinge, d[1], wide) != 1:
				return way
			if now == -1:                                    # from outside: along a circle around the hinge
				var off := Vector2(at.x + way.x - hinge.x, at.z + way.z - hinge.z).normalized() * (REACH + 1)
				return Vector3(hinge.x + off.x - at.x, way.y, hinge.z + off.y - at.z)
		if not _stuck:
			var here := Vector2(at.x, at.z)
			_stuck = here == _last
			_last = here if _last == Vector2.INF or _stuck else Vector2.INF
		var push := 16.0 if _stuck else 8.0 if far < 192 else 1.0
		var out := Vector3(sin(d[1]), 0, cos(d[1])) * push
		return way + out if _stuck else out + Vector3(0, way.y, 0)
	return way


## Where a place lies: 1 = in the way of the door, -2 = beside its swing, -1 = farther than 200 cm from the hinge (Jack_InDoorSwing).
## shut: the way the shut door looks, radians; wide: how far it has swung, counted as degrees.
func _swing(at: Vector3, hinge: Vector3, shut: float, wide: float) -> int:
	if at.distance_to(hinge) > REACH:
		return -1
	var off := wrapf(atan2(at.x - hinge.x, at.z - hinge.z) - shut, -PI, PI)
	return 1 if off > deg_to_rad(74 - minf(wide + 20, 90)) and off < PI / 2 else -2
