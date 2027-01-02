extends SceneTree
## What single words of script commands do: `--headless -s port/scene_words_check.gd`
## Sprites with several values in one command, moving pictures that are stopped, a movement that stands still, one laid over another, colours of single parts, following with a pull that grows,
## a place that is not there, values scripts write, a driven part of the room, a swing that reaches 0, the turn of the camera of fights to a goal, the ways of the opening of a fight.

const FLAT := 5                    # place for a file of moving pictures
const FIGURE := 1020               # a creature, for command 25

var wrong := 0                     # how many lines differ
var f: PortField                   # a game in Jack's room


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## All parts.
func _run() -> void:
	f = PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", true), "a3", 1)
	f.hand_out()
	for i in 60:
		f._physics_process(1 / 60.0)
	_sprites()
	_moving_pictures()
	_stands()
	_second()
	_motion_end()
	_figure_tracks()
	_colours()
	_pull()
	_people()
	_driven()
	_swing()
	_ring()
	_ways()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One comparison; says it when the two differ.
func tell(what: String, is_: Variant, should: Variant) -> void:
	wrong += int(is_ != should)
	print("%s  %s%s" % ["ok   " if is_ == should else "WRONG", what, "" if is_ == should else ": %s, should be %s" % [is_, should]])


## A number with a point as scripts have it.
func _word(x: float) -> int:
	return PackedFloat32Array([x]).to_byte_array().decode_u32(0)


## Command 62 (Cmd62_Sprite): each value has a word of its own.
func _sprites() -> void:
	var l := PortLayers.open(f.data, f.mods)
	l.command(0x62, 0, PackedInt64Array([3 << 24 | 1 | 2 | 4 | 0x40 | 0x100, 0x1000, 17, 24 << 16 | 13, 30 << 16 | 40, _word(2), _word(0.5)]))
	var p: PortFlat.Piece = l._all[0][3]
	tell("sprites that cover and those that add light have a look of their own, in all three layers", range(3).map(func(i: int) -> bool: return l._mix[i].material != l._add[i].material), [true, true, true])
	tell("the strips of the four murals are all there", range(10, 19).filter(func(n: int) -> bool: return not FileAccess.file_exists(f.data.path_join("flat/scene_10_%d.png" % n))), [])
	tell("a sprite gets bits, order, place, size and scale from one command", [p.bits, p.order, p.at, p.size, p.scale], [0x1000, 17, Vector2(13, 24), Vector2(40, 30), Vector2(2, 0.5)])
	l.free()


## Commands 64 and 65 (Cmd64_FlatAnimation, Cmd65_FlatAnimationStop).
func _moving_pictures() -> void:
	var l := PortLayers.open(f.data, f.mods)
	l._files[FLAT] = 7
	for how: Array in [["its own number", FLAT << 2, 2, 0], ["another number of the file", FLAT << 2, 1, 1], ["a place without a file: all", 0, 2, 0], ["no number: all", FLAT << 2, 0, 0]]:
		l.clear()
		# File 7, animation 2 turns the second sprite at frames 0 and 12.
		var p: PortFlat.Piece = l._all[0][4]
		p.turn = 0.0
		var old := p.at
		l.command(0x62, 0, PackedInt64Array([1024, 1]))  # sprite 0 moves to the additive batch
		l.command(0x64, FLAT << 2 | 0x80, PackedInt64Array([3 << 16 | 2, 0xfffe]))
		tell("first sprite and signed shift", [l._all[0][2].at, p.at - old, p.place], [Vector2.ZERO, Vector2(-2, -2), FLAT])
		tell("a moving picture runs", [l._moving.size(), is_equal_approx(p.turn, 0.5236)], [1, true])
		l.command(0x65, how[1], PackedInt64Array([how[2]]))
		for i in 12:
			l.step()
		tell("stopped by " + how[0], [l._moving.size(), is_equal_approx(p.turn, 0.40143 if how[3] else 0.5236)], [how[3], true])
	l.clear()
	l.command(0x64, FLAT << 2, PackedInt64Array([48 << 16 | 2]))
	tell("one that would fill the layer to its last sprite does not begin", l._moving.size(), 0)
	l.free()


## Command 25 (Cmd25_MotionStop): the movement of a creature stops too.
func _stands() -> void:
	var b := PortBeast.new()
	b.moves = f.jack.moves
	b.moves.halted = false
	b.stop_moving()
	tell("command 25 stops the movement of a creature", b.moves.halted, true)
	b.moves.halted = false
	b.halt()
	tell("the end of its turn does not", b.moves.halted, false)


## A movement laid over another one shows the time from before its clock goes on, and its last pose for a round (Player_Advance).
func _second() -> void:
	var m: PortMoves = f.jack.moves
	var number := 0
	for n: int in m.moves:
		if (m.moves[n] as PortMoves.Move).length > 5:
			number = n
			break
	m.lay_over(number, 0, 0, 3, 0, 1)
	var seen := []
	for i in 5:
		m.step()
		if m._second:
			seen.append(m._second_shown)
	tell("the rounds a laid-over movement shows", seen, [0.0, 1.0, 2.0, 3.0])
	tell("then it is gone", m.laid(), false)
	m.lay_over(number, 0, 0, 3, 0, 1)
	m.step(0)
	tell("it stands while the clock does", m._second_time, 0.0)
	m.end_second()
	var ring := PortMoves.open(f.data, "1781")
	var own := ring.own_laid
	own.play(2, 0, 3, 0, 1)
	var samples := []
	for i in 5:
		ring.step()
		ring.pose()
		if ring.showing_second():
			samples.append([own.time(), ring.laid()])
	tell("figure overlay releases the actor on its final picture", samples, [[0.0, true], [1.0, true], [2.0, true], [3.0, false]])
	own.play(2, 1, 3, -1, 1)
	samples.clear()
	for i in 6:
		ring.step()
		samples.append(own.time())
	tell("repeat keeps the endpoint", samples, [1.0, 2.0, 3.0, 2.0, 3.0, 2.0])
	ring.step(0)
	tell("paused figure keeps the sample", own.time(), 2.0)
	tell("whole multiples land on the endpoint", PortMoves.repeat_time(9, 1, 3), 3.0)
	tell("reversed interval cannot spin", PortMoves.repeat_time(5, 4, 3), 3.0)
	own.end()
	var actor := PortActor.new()
	actor.moves = ring
	actor.stop_moving()
	own.play(2, 0, 1, 0, 1)
	actor._advance()
	actor._advance()
	tell("stopped primary still advances its overlay", [ring.halted, own.time(), ring.laid()], [true, 1.0, false])
	actor._advance()
	tell("terminal overlay released while primary stays stopped", ring.showing_second(), false)


## Motion_SetValues commits Euler angles at Z, and handles both texture shifts.
func _figure_tracks() -> void:
	var m := PortMoves.empty()
	m.place.resize(256)
	m.size.resize(256)
	m.turn.resize(256)
	var before := Quaternion(Vector3.UP, 0.723)
	for row: Array in [["2206", [74, 75, 77, 78], false], ["2274", [7], false], ["1323", [38], true]]:
		var laid := PortLaidMoves.open(f.data, row[0])
		laid.play(1, 15)
		var own := PortOwn.new()
		own._tracks = laid._tracks
		m.turn.fill(before)
		own.lay(m, 15)
		for node: int in row[1]:
			tell("automatic rotation %s node %d" % [row[0], node], not m.turn[node].is_equal_approx(before), row[2])
		m.turn.fill(before)
		laid.pose(m)
		for node: int in row[1]:
			tell("scripted rotation %s node %d" % [row[0], node], not m.turn[node].is_equal_approx(before), row[2])
	var shifted := PortLaidMoves.open(f.data, "1243")
	shifted.play(1, 100)
	shifted.pose(m)
	tell("1243 second texture shift at its midpoint", shifted._slides.get(83, {}).get("stream"), Vector2(1, 0))


## Player_Advance stops travel at the ordered end and carries excess time into a repeat.
func _motion_end() -> void:
	var a := PortActor.new()
	var m := PortMoves.empty()
	a.moves = m
	a.ground = PortGround.new()
	a.go([[Vector3(0, 0, 1), 1.0, 2, 0, 0, 0.0], [Vector3(100, 0, 1), 5.0, 1, 0, 0, 0.0]], false, 4 | 8)
	a.to = 0
	a._walk_route(Vector3.ZERO)
	tell("new waypoint speed with the approach direction", a.at, Vector3(0, 0, 5))
	a.to = -1
	var clip := PortMoves.Move.new()
	clip.length = 10
	clip.way = PortTrack.open(["line", 0, 0, [[0, 0, 0, 0], [10, 10, 0, 0]]])
	m.moves[2] = clip
	a.play(2, 0, 1, 0, true, true, true, {"from": 1.0, "until": 3.0, "speed": 3.0})
	tell("ordered cutoff limits travel", a._advance(), Vector3(2, 0, 0))
	m.turned = 0.5
	m.step(0)
	tell("paused tick preserves glide velocity and turn", [m._last, m.turned], [Vector3(2, 0, 0), 0.5])
	a.play(2, 0, 1, -1, true, true, true, {"from": 1.0, "until": 3.0, "speed": 3.0})
	tell("repeat carries the remaining distance from its own start", [a._advance(), m.time, a.again], [Vector3(3, 0, 0), 2.0, -1])
	a.motion_speed = 6
	tell("several repeats in one tick", [a._advance(), m.time, a.again], [Vector3(6, 0, 0), 2.0, -1])
	a.play(2, 0, 1, 2, true, true, true, {"from": 1.0, "until": 3.0, "speed": 9.0})
	tell("finite repeats stop at the last endpoint", [a._advance(), m.time, a.again, m.ended], [Vector3(6, 0, 0), 3.0, 0, true])
	a.play(2, 0, 0, -1, true, true, true, {"from": 0.0})
	a.play(2, 0, 0, 0, false)
	tell("script has another movement waiting", a.waiting.size(), 1)
	a.let_go()
	tell("control returned without a stale movement order", [a.under_orders(), a.again, a.with_order], [false, 0, {}])


## Command 32 (ObjectFade_Colour): a new colour for one part leaves the change of the others going.
func _colours() -> void:
	var p := PortPaint.of_tree([["a", -1], ["b", -1], ["c", 1]])
	p.set_out(PortPaint.COLOUR, 0, [], Vector3.ONE, Vector3.ZERO, 4, false, false)
	p.step()
	p.step()
	p.set_out(PortPaint.COLOUR, 0, [0] as Array[int], Vector3.INF, Vector3.ONE, 0, false, false)
	for i in 4:
		p.step()
	tell("a colour for one part: that one has it, the others and what is no part reach theirs", [0, 1, 2, -1].map(func(i: int) -> float: return p.value(PortPaint.COLOUR, 0, i).x), [1.0, 0.0, 0.0, 0.0])
	tell("and nothing runs any more", p.fades.size(), 0)


## Command 2a, way 4 (Mover_ClearFollow, Mover_UpdateFollow): the pull begins at 0.05 and glides to its goal.
func _pull() -> void:
	var p := PortPull.new()
	p.go_with((0x80 | 0x400) << 16 | 4, 1, PackedInt64Array([_word(0.5), _word(0.125)]))
	var a := PortActor.new()
	var goal := PortActor.new()
	goal.at = Vector3(0, 0, 100)
	p._follow(a, Vector3.ZERO, func(_who: int) -> PortActor: return goal)
	tell("the first round goes 17.5 of 100 cm", snappedf(a.at.z, 0.001), 17.5)
	p.go_with(0x80 << 16 | 4, 1, PackedInt64Array([_word(0.5)]))
	a.at = Vector3.ZERO
	p._follow(a, Vector3.ZERO, func(_who: int) -> PortActor: return goal)
	tell("without a rate the pull is there at once", snappedf(a.at.z, 0.001), 50.0)


## Condition 6 with a place that is not there (Cond_Near), and values 38 and 44 as scripts write them (ActorValue_IsWoman, ActorValue_Experience).
func _people() -> void:
	var r := PortScripts.open([0, 0, 0], 1, 1, 1)
	f.people.leader.at = Vector3.ZERO
	var missing := 240
	while f.people.ground.entry(missing):
		missing += 1
	tell("nobody is near a place that is not there", f.people.near((missing & 255) << 24 | 1, 1 << 30 | 300 << 16 | missing >> 8, r), false)
	var was := f.people.value(1, 0x38)
	f.people.set_value(1, 0x38, 1 - was)
	tell("value 38 keeps what a script wrote", f.people.value(1, 0x38), 1 - was)
	f.people.set_value(1, 0x38, was)
	var had := f.people.value(1, 0x44)
	f.people.set_value(1, 0x44, had - 1)
	f.people.set_value(1, 0x44, had + 10)
	f.people.set_value(1, 0x44, had + 20)
	tell("experience is only noted", f.people.value(1, 0x44), had)
	f._physics_process(1 / 60.0)
	tell("and given in the next round: the first amount", f.people.value(1, 0x44), had + 10)


## Command 4b (Room_SetTrackSpeed): a speed of its own takes a part away from the one who drives it.
func _driven() -> void:
	var m := PortMotion.new()
	var o := PortMotion.Order.new()
	o.driver = 7
	m._names = ["wheel"]
	m.orders[0] = o
	m.hurry("wheel", 0, 5)
	tell("a part with a speed of its own is driven by nobody", [o.speed, o.driver], [5.0, 0])


## Swing_Step: only the sign of the size ends it, and 0 has that of what is above it.
func _swing() -> void:
	var s := PortShot.Swing.new()
	s.bits = 1 | 0x40 | 0x80
	s.left = 5
	s.size = 1
	s.more = -1
	tell("a swing that comes to 0 is still seen with the size from before", [s.step().x, s.left], [1.0, 4.0])
	s.step()
	tell("below 0 it is over", s.left, 0.0)


## BattleCamera_Update: near its goal the turn gets the speed with which the brake ends there.
func _ring() -> void:
	var r := PortShotRing.new()
	r.limits = [1.0, -1.0, 0.01]
	r.speed = 0.1
	r._goal = 0.2
	r.step(Vector3.ZERO)
	tell("the first round of braking", snappedf(r.angle, 0.0001), 0.0632)
	for i in 40:
		r.step(Vector3.ZERO)
	tell("it arrives", [snappedf(r.angle, 0.0001), r.busy()], [0.2, false])


## The four ways of the camera at the beginning of a fight, in the scenes 1 to 4.
func _ways() -> void:
	for scene in [1, 2, 3, 4]:
		var ways: Array = PortFightOpening.ways_in(PortFightOpening.script_of(f.data, scene))
		tell("scene %d has four ways for the opening, each 180 rounds long" % scene, ways.map(func(w: Array) -> Array: return [w.size(), w[0][1], w[-1][1]]), [[2, 0, 180], [2, 0, 180], [2, 0, 180], [2, 0, 180]])
	f.enter("81", 1)
	var own: Array = PortFightOpening.ways_in(f.people.words_of(3, PortFightOpening.OWN_SCRIPT, 1))
	tell("room 81 has four of its own", own.map(func(w: Array) -> Array: return [w[0][0], w[-1][1]]), [[Vector3(-3, -203, 333), 180], [Vector3(2, -438, 330), 180], [Vector3(912, -615, 340), 180], [Vector3(912, -615, 340), 180]])
