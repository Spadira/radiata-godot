class_name PortSteps
extends RefCounted
## The sound of feet: Steps_Update of the game. Boxes under the feet are watched; one that was in the air and is on the ground now makes a step.
## Which sound: 12 for each kind of ground in the room's own set, 6 slow and 6 fast, by the shoes.

const FEET := ["FootBox_L1", "FootBox_R1", "FootBox_L2", "FootBox_R2"]      # animals have four
const LOUD := 32.0                 # of 127
const FAST := 8.0                  # way in a round
const HEARD := 4000.0              # nobody listens to what is farther away

## What is remembered of somebody's feet from one round to the next.
class Walker:
	var feet := PackedInt32Array()  # nodes of the boxes, -1 = he has none there
	var spots: Array[PackedInt32Array] = []      # what each stood on last
	var up := 0                    # bits: this foot is in the air

var sound: PortSound  # makes the noise
var tread: PortTread               # shows what the feet leave; null = only heard
var seen: PortSeenGround         # the seen ground of rooms where it is not where one walks, null = it is
var made := 0                      # for tests
var last: Array = []               # [person, number, place]
var _all := {}                     # actor -> Walker


## A new room: nobody has stood anywhere.
func clear() -> void:
	_all.clear()
	if tread:
		tread.clear()


## One round for somebody whose places are known. shoes = [has steps, kind, silent].
func step(who: int, w: PortJack, now: Array[Transform3D], ground: PortGround, shoes: Array) -> void:
	if not shoes or not shoes[0] or not ground or not now:
		return
	var one: Walker = _all.get(w)
	if not one:
		one = Walker.new()
		for n: String in FEET:
			var i := w.moves.numbered(n)
			if i >= 0 and i < now.size():
				one.feet.append(i)
				one.spots.append(PackedInt32Array([-1, -1]))
		_all[w] = one
	var gone := w.moves._last                                # the way he wants to go: against a wall he runs as loud as before
	if w.at.distance_to(sound.ear()) > HEARD:
		return
	var kind := -1
	if w.in_air():                                       # whoever falls or is thrown makes no steps
		one.up = 0
		return
	for k in one.feet.size():
		var o := now[one.feet[k]].origin * 100
		var foot := Vector3(o.x, -o.y, -o.z)
		var near := maxf(10, gone.y)                      # so far from the ground the foot is in the air; more when he drops fast
		var high := (seen.below(foot, near) if seen else ground.below(foot, one.spots[k])) - 1 - foot.y
		if high > near:
			one.up |= 1 << k
		elif one.up & 1 << k and absf(high) < 3:
			one.up &= ~(1 << k)
			if kind < 0:
				ground.under(w.at)
				kind = ground.word & 15 if ground.word >= 0 else 0
			if tread:
				tread.foot(w, Vector3(foot.x, foot.y + high, foot.z), w.moves.size[one.feet[k]], gone.length(), ground)
			if kind and not shoes[2]:
				var n := int(shoes[1]) + (kind - 1) * 12 + (0 if gone.length() < FAST else 6)
				sound.noise(8, n, LOUD, 0x40000000, func() -> Vector3: return foot)
				made += 1
				last = [who, n, foot]
