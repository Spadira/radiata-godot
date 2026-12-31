extends SceneTree
## How strictly hair and cloth follow a movement, against values read out of the running original:  -s port/hair_moves_check.gd   (headless)
## Each line: figure, set of movements, movement, time in it (1/60 s, below 0 = it glides in), length of that glide, which hair, what the original had there.
## Some movements go below 0 or above 1; the original takes that as it is. Ends with "N WRONG".

const NEAR := 0.0002               # so far apart is still the same
const SEEN := [
	["1443", "1443", 1, -8.0, 10.0, 0, 0.5],
	["1443", "1443", 5, 36.0, 0.0, 0, 0.9],
	["1408", "1408_3_1", 1, -4.0, 8.0, 0, 0.3977],         # bends away while it glides in: its first value is 0.5
	["1408", "1408_3_1", 1, 49.0, 0.0, 0, 0.5],
	["1408", "1408_3_1", 17, 19.0, 0.0, 0, 0.9],
	["1137", "1137_3_1", 18, 51.0, 0.0, 0, 1.0539],
	["1137", "1137_3_1", 18, 82.0, 0.0, 0, 0.562],
	["1151", "1151_3_1", 25, 49.0, 0.0, 1, 0.6772],
	["1491", "1491_3_1", 26, 171.0, 0.0, 0, 0.1057],
	["1491", "1491_3_1", 29, 150.0, 0.0, 0, 1.0293],
	["1083_1", "1083_5_3", 2, 55.0, 0.0, 1, 1.0],          # Jack in a scene
	["1083_1", "1083_5_3", 2, 55.0, 0.0, 2, 0.8],
	["1083_1", "1083_5_4", 1, 52.0, 0.0, 2, 0.6995],
]

var _wrong := 0  # lines that are not as they should be


## Plays each movement up to its time and looks at the hair; then one movement that says nothing about it.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	for s: Array in SEEN:
		var m := PortMoves.open(data, s[0])
		_play(m, data, s[1], s[2], s[3], s[4])
		_tell("%s, %s movement %d at %.0f, hair %d" % [s[0], s[1], s[2], s[3], s[5]], m.hair.chains[s[5]].stiff, s[6])
	var jack := PortMoves.open(data, "1083_1")
	_play(jack, data, "1083_5_3", 2, 55.0, 0.0)
	_play(jack, data, "1083_5_1", 1, 5.0, 0.0)             # it names no hair, so what was set stays
	_tell("Jack, a movement later that names no hair", jack.hair.chains[2].stiff, 0.8)
	_swing(data)
	_sizes(data)
	_wind(data)
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## Begins a movement of a set, puts it at that time and works out the pose, as a round does.
func _play(m: PortMoves, data: String, of: String, number: int, at: float, glide: float) -> void:
	var in_place := 0
	if m.sets[0] != of:
		in_place = m.sets.size()
		m.add(data, in_place, of)
	m.begin(in_place * PortMoves.SET + number, glide)
	m.time = at
	m.pose()


## A piece with a size of its own along the axes of its bone: with a size of 1 everywhere it is pushed as any other piece, with more along the way to the body it is pushed further.
func _sizes(data: String) -> void:
	var ends: Array[PackedVector3Array] = []
	for way in 3:                                        # as usual, by its axes with 1, with 3
		var m := PortMoves.open(data, "1477")
		m.begin(1, 0)
		m.pose()
		m.hair.step(m, Vector3.ZERO, 0.0)
		m.hair.give_back()
		m.hair._m = m                                    # it knows him only while it steps
		var c: PortHair.Chain = m.hair.chains[0]
		c.marks[0] = 1 if way == 0 else 9
		c.sizes[0] = Vector3.ONE * (3.0 if way == 2 else 1.0)
		var i := 0
		var o: int = c.to[0]
		c.fixed[i] = 0
		c.fixed[o] = 0
		var node: int = c.bodies[0]
		var reach: float = m.hair._bodies[node][1] + c.thick[0]
		var w: Transform3D = m.hair._w[node]             # the piece lies beside the body, a little too near
		var long := c.at[i].distance_to(c.at[o])
		var across := (m.hair._w_of(c.bone[i]).origin - w.origin).slide(w.basis.y.normalized()).normalized()
		c.at[i] = m.hair._w_of(c.bone[i]).origin
		c.at[o] = c.at[i] + w.basis.y.normalized() * long
		m.hair._w[node] = Transform3D(w.basis, c.at[i] - across * (reach * 0.8))
		m.hair._out_of_bodies(c, 0, 0)
		ends.append(PackedVector3Array([c.at[i], c.at[o]]))
	_tell("a size of 1 along every axis pushes as usual", ends[0][0].distance_to(ends[1][0]) + ends[0][1].distance_to(ends[1][1]), 0.0)
	_tell("a greater size pushes elsewhere", float(ends[1][0].distance_to(ends[2][0]) > 0.01), 1.0)


## An even wind pushes every point, also those the head holds: in a round they lie as far beside their bone as it blows.
func _wind(data: String) -> void:
	var ends: Array[Vector3] = []
	for blow: float in [0.0, 60.0]:
		var m := PortMoves.open(data, "1083_1")
		m.begin(1, 0)
		m.pose()
		PortHair.winds = [[blow, 0.0, Vector3.RIGHT]] if blow else []
		m.hair.step(m, Vector3.ZERO, 0.0)
		var c: PortHair.Chain = m.hair.chains.filter(func(o: PortHair.Chain) -> bool: return o.stiff < 0.9999 and o.fixed.has(1))[0]
		var held := c.fixed.find(1)
		c.stiff = 0.0
		ends.append(c.at[held] * (c.weight[held] if c.weight[held] > 0 else 1.0))
	PortHair.winds = []
	_tell("a held point in a wind of 60 a second, away from the same without wind", snappedf(ends[1].x - ends[0].x, 0.01), 1.0)


## In a fight one step of 1/30 s stands for two rounds: after the second he must look as after that step, after the first be half way, and outside of fights every round is a step.
func _swing(data: String) -> void:
	var a := PortMoves.open(data, "1083_1")
	var b := PortMoves.open(data, "1083_1")
	PortHair.in_fights = true
	b.hair.pace = 2.0
	var off := 0.0
	var uneven := 0.0
	var seen: Array = []                                 # turns of the bones in the last rounds
	var step: Array[Quaternion] = []
	for r in 120:
		var at := Vector3(200 * sin(r * 0.05), 0, r * 3.0)
		for m: PortMoves in [a, b]:
			if r == 0:
				m.begin(1, 0)
			m.time = r % 20
			m.pose()
		if r % 2 == 0:
			b.hair.step_at(b, Transform3D(Basis.IDENTITY, at))
			step.assign(Array(b.hair._bones).map(func(n: int) -> Quaternion: return b.turn[n]))
			for k in b.hair._bones.size():               # the motion's own come back
				b.turn[b.hair._bones[k]] = a.turn[b.hair._bones[k]]
				b.place[b.hair._bones[k]] = a.place[b.hair._bones[k]]
		a.hair.step(a, at, 0.0)
		seen.append(a.hair._shown_turn.duplicate())
		a.hair.give_back()
		if r % 2 and r > 10:
			for k in step.size():
				off = maxf(off, seen[r][k].angle_to(step[k]))
				uneven = maxf(uneven, absf(seen[r][k].angle_to(seen[r - 1][k]) - seen[r - 1][k].angle_to(seen[r - 2][k])))
	PortHair.in_fights = false
	_tell("hair in a fight after two rounds, away from one step of 1/30 s", snappedf(off, 0.01), 0.0)
	_tell("and how much longer one of the two halves is", snappedf(uneven, 0.01), 0.0)


## Counts and prints one comparison.
func _tell(what: String, is_now: float, should: float) -> void:
	var good := absf(is_now - should) <= NEAR
	_wrong += 0 if good else 1
	print("%s%s: %.4f, original %.4f" % ["" if good else "WRONG ", what, is_now, should])
