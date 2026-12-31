extends SceneTree
## How people get from standing into walking and back, movement by movement, beside the table of the original; and talk, kick, their clock:
## godot --headless -s port/gait_check.gd

var wrong := 0  # how many lines differ


## Every part, one after the other.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	_ways(data)
	_orders(data)
	_waits(data)
	_climbs(data)
	_bends(data)
	_answers(data)
	_clocks(data)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## Movements somebody goes through: usual movements by number, each for so many rounds. Returns [movement, glide it began with], each once.
func _run(data: String, file: String, orders: Array) -> Array:
	var a := PortActor.new()
	a.moves = PortMoves.open(data, file)
	a.usual(1)
	var out := []
	var last := 0
	for o: Array in orders:
		if o[0] < 0:
			a.usual_now(-o[0], o[2] if o.size() > 2 else 0)
		else:
			a.usual(o[0], 1.0, true, false)
		for i in int(o[1]):
			var was := a.moves.now
			var time := a.moves.time
			a._advance()
			if a.moves.now != last or a.moves.now == was and a.moves.time < time and not a.moves.now % 30 in [1, 10]:
				last = a.moves.now
				out.append([last, int(a.moves._glide)])
	return out


## What waits for the end of a movement, what is waited for, and what ends with a way (Player_Advance, Wait_GoesOn, Mover_Hold, Cmd26_Attach).
func _waits(data: String) -> void:
	var a := PortActor.new()
	a.moves = PortMoves.open(data, "1083")
	a.usual(1)
	for i in 10:
		a._advance()
	tell("nobody waits for standing", a.has_motion(), false)
	var left := ceili(a.moves.end() - a.moves.time)
	a.play(8, 0, 0, 0, false)
	tell("an order that is not at once lets the round of standing end", [a.order, a.waiting.size(), a.has_motion()], [0, 1, true])
	a.usual(1, 1.0, true, false)
	var rounds := 0
	while not a.order and rounds < 1000:
		a._advance()
		rounds += 1
	tell("and begins with its end", [a.order, absi(rounds - left) <= 1], [8, true])
	while a.order and rounds < 2000:
		a._advance()
		rounds += 1
	a._advance()
	tell("then he stands, as ordered behind it", [a.moves.now, a.has_motion()], [1, false])
	a.usual(3)
	for i in 20:                                      # the glide into standing goes first
		a._advance()
	tell("who walks is waited for", a.has_motion(), true)
	var made := PortActor.new()
	made.moves = PortMoves.open(data, "1083")
	made.usual(1)
	made.untold = true
	made._advance()
	made.play(8, 0, 0, 0, false)
	tell("who was just made waits for nothing", made.order, 8)
	a.play(8, 0, 0, 0)
	tell("at once is at once", a.order, 8)
	a.play(1, 10, 0, 0)
	var glides := a.has_motion()
	for i in 12:
		a._advance()
	tell("standing that was ordered once counts while it glides in", [glides, a.has_motion()], [true, false])
	a.pull = PortPull.new()
	a.pull.push(PackedInt64Array([0, 0, 0, 0x40000000]))      # 2 cm a round
	a.pull.how = 2
	a.arc = PortArc.at_angle(0, 45, 5, 10, 0)
	var under_way := a.on_way()
	a.hold(2)
	tell("the end of a way ends a push and a throw, but not going with somebody", [under_way, a.on_way(), a.pull.how], [true, false, 2])
	a.pull = null
	a.bumps = true
	a.can_be_kicked = true
	a.hang(5, "")
	var hung := [a.bumps, a.can_be_kicked]
	a.hang(6, "")
	a.let_go_of(false)
	tell("who hangs is not bumped into or kicked, afterwards he is again", [hung, a.bumps, a.can_be_kicked], [[false, false], true, true])


## The rows of the table that people use, with a figure that has every movement (1084), one without a first step, and Jack.
func _ways(data: String) -> void:
	var full := ""
	for d in DirAccess.get_directories_at(data.path_join("persons")):
		var m := PortMoves.open(data, d) if FileAccess.file_exists(data.path_join("persons/%s/person.gltf" % d)) and d.length() == 4 and d < "1400" else null
		if m and [1, 2, 3, 4, 5, 6, 9, 10, 33, 34, 35, 36, 93, 94].all(func(n: int) -> bool: return m.has(n)):
			full = d
			break
	var stops := _run(data, full, [[1, 5], [3, 90], [1, 90]])
	var half := int(PortMoves.open(data, full).moves[3].length)
	print("figure %s, a half step has %d rounds" % [full, half])
	tell("stands, first step, walks", stops.slice(0, 4), [[1, 0], [2, 3], [3, 0], [4, 0]])
	tell("last step behind the half step he is in, then stands", stops.slice(-2), [[6 if stops[-3][0] == 3 else 5, 0], [1, 0]])
	tell("walks, then runs with the next step", _run(data, full, [[-3, 10], [4, half + 5]]), [[1, 0], [3, 0], [34, 4]].slice(1))
	tell("onto stairs at once", _run(data, full, [[-3, 10], [9, 5]]), [[3, 0], [94, 4]])
	tell("listens and goes on", _run(data, full, [[1, 5], [8, 40], [-3, 5, 10.0]]), [[1, 0], [10, 2], [3, 10]])
	tell("is kicked, then stands", _run(data, full, [[1, 5], [-7, 200]]), [[1, 0], [9, 0], [1, 0]])
	var ordered := PortActor.new()                       # an ordered movement whose number ends like that of being kicked, and the walk behind it
	ordered.moves = PortMoves.open(data, full)
	ordered.usual(1)
	ordered.play(9, 0, 0, 0)
	ordered.usual(3, 1.0, true, false)
	for i in 300:
		ordered._advance()
	tell("walks on behind an ordered movement", [ordered._mode, ordered.moves.now in [3, 4]], [PortJack.WALK, true])
	tell("Jack starts and stops at once", _run(data, "1083", [[1, 5], [3, 20], [1, 20]]), [[1, 0], [3, 4], [1, 10]])


## A movement ordered by a script stands at its start in the round of the order; by the script beside his own movement, which runs behind the step, it does so at once.
func _orders(data: String) -> void:
	var people := PortPeople.new()
	var words := PackedInt64Array([7, 1 << 24 | 9])      # at once, with way and turn: movement 9 of place 0
	for kind in [1, PortBeside.KIND]:
		var a := PortActor.new()
		a.id = 5
		a.moves = PortMoves.open(data, "1084")
		a.usual(1)
		for i in 5:
			a._advance()
		if kind == PortBeside.KIND:
			a._advance()
		people._motion(a, 0, words, PortScripts.open([0, 0, 0], kind, 0, 5))
		var seen := [a.moves.time] if kind == PortBeside.KIND else []
		while seen.size() < 3:
			a._advance()
			seen.append(a.moves.time)
		tell("ordered by a script of kind %d: movement %d, times" % [kind, a.moves.now], seen, [0.0, 1.0, 2.0])
	people.free()


## A bird on a route upwards tilts with it, by a fifth of the rest in each round, when the route says so; its nose points up. On one that does not say so it comes level again.
func _climbs(data: String) -> void:
	var a := PortActor.new()
	a.moves = PortMoves.open(data, "1084")
	a.usual(1)
	a.ground_bits(0, true)                               # held by the ground he would go level
	a.ground = PortGround.new()
	var up := [[Vector3.ZERO, 5.0, 1, 0, 0, 0.0], [Vector3(0, -2000, 2000), 5.0, 1, 0, 0, 0.0]]      # place, speed, how near, movement, mark, length
	a.go(up, false, 8 | 16)
	a.set_out(0, true)
	a.note(true)
	var seen := []
	for i in 40:
		a.live()
		a.note()
		seen.append(rad_to_deg(a._climb))
	tell("tilts on a route upwards, after one round, two and forty", seen.map(func(x: float) -> int: return roundi(x)).slice(0, 2) + [roundi(seen[-1])], [9, 16, 45])
	tell("with its nose up", (a._is[0].basis * Vector3(0, 0, -1)).y > 0.7, true)
	a.go([[a.at, 5.0, 1, 0, 0, 0.0], [a.at + Vector3(0, 0, 3000), 5.0, 1, 0, 0, 0.0]], false, 8)
	a.set_out(0, true)
	for i in 60:
		a.live()
		a.note()
	tell("level again on one that does not say so", roundi(rad_to_deg(a._climb)), 0)


## Who sets out begins with walking, not with a first step, and gains speed while he glides in. In a bend his body follows his way; with too much left to turn he stays on the spot.
func _bends(data: String) -> void:
	var walk := [[Vector3.ZERO, 1.0, 1, 3, 0, 0.0], [Vector3(0, 0, 3000), 1.0, 1, 3, 0, 0.0]]      # place, speed, how near, movement, mark, length
	var gone := []
	for limit: float in [INF, PI / 4]:
		var a := PortActor.new()
		a.moves = PortMoves.open(data, "1096")
		a.ground = PortGround.new()
		a.on_ground = false
		a.usual(1)
		for i in 20:
			a.live()
		a.stops_from = limit
		a.go(walk, true)
		a.set_out(0, false)
		a.to = 1
		a.heading = PI
		a._begin_turn()
		a.live()
		tell("who sets out walks at once, gliding", [a.moves.now, a.moves.time < 0], [3, true])
		var feet := a.moves.time
		var before := a.at
		var still := 0                               # rounds with more than 45 degrees left, and how many of them without a way
		var far := 0
		for i in 16:
			var last := a.at
			a.live()
			if a._off >= PI / 4:
				far += 1
				still += int(a.at == last)
		gone.append([far > 3, still == far, a.at != before])
		tell("his feet go on in the bend", a.moves.time > feet, true)
		for i in 200:
			a.live()
		tell("behind it he looks where he goes", [absf(a.heading) < 0.02, a.at.z > 200], [true, true])
	tell("much is left to turn for some rounds; without a way in them; he gets on: who never stops, who stops from 45 degrees", gone, [[true, false, true], [true, true, true]])


## Puts people into a room at an hour; [people, ground].
func _room(data: String, room: int, hour: float) -> PortPeople:
	var people := PortPeople.new()
	people.show_figures = false
	people.leader = PortActor.new()
	people.leader.moves = PortMoves.open(data, "1083")
	people.open(data, null, PortState.new())
	people.state.clock = int(hour * PortState.HOUR)
	people.begin_day()
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%x/walk.json" % room)))
	people.enter(room, PortGround.open(info), info)
	return people


## Somebody is talked to and kicked: his movement, his head, and afterwards everything as before.
func _answers(data: String) -> void:
	var done := {}
	for room in [0x9f, 0xa3, 0xbf, 0x1f, 0x20, 0x6e]:
		if not FileAccess.file_exists(data.path_join("rooms/%x/walk.json" % room)):
			continue
		var people := _room(data, room, 12)
		for i in 60:
			people.step()
		for one: PortPeople.One in people.ones.values():
			var a := one.actor
			if not a or not a.shown or one.calm > 1 or one.id > 304 or a.order and one.calm == 0 or done.has([one.calm, a.to >= 0]):
				continue
			for how: String in ["talk", "kick"]:
				people._rest_from_talk = 0
				people.leader.at = a.at + Vector3(sin(a.heading + 1), 0, cos(a.heading + 1)) * 80
				people.leader.heading = a.heading + 1 + PI
				var before := [a.moves.now % 30, a.to >= 0]
				if not (people.kicked(one) if how == "kick" else people.scripts.start(13, 0, one.id) != null):
					continue
				if how == "talk":
					people._answers(one)
				var seen := {}
				var head := 0.0
				var long := 0
				while one.talk and long < 900:
					long += 1
					people.message.step(long % 20 == 0, 0, false)
					people.step()
					seen[a.moves.now % 30] = true
					if a.face:
						head = maxf(head, absf(a.face.y))
				done[[one.calm, a.to >= 0]] = true
				print("  room %x, person %d, calm %d, %s: before %s, then movements %s, head %.0f degrees, %d rounds, after %s, held %s" % [room, one.id, one.calm, how, before, seen.keys(), rad_to_deg(head), long, [a.moves.now % 30, a.to >= 0], a.held])
				if one.calm == 0 and long < 900:
					tell("    he %s" % ("listens" if how == "talk" else "plays being kicked"), seen.has(10 if how == "talk" else 9), a.moves.has(10 if how == "talk" else 9))
				tell("    he came back", one.talk == 0 and not a.held and one.answers == one.calm, true)
				for i in 60:
					people.step()
		people.free()


## A day of everybody without anybody looking: whose clock is behind catches up with the clock, and who is late in the room hurries.
func _clocks(data: String) -> void:
	var people := _room(data, 0xa3, 9)
	var one: PortPeople.One
	for o: PortPeople.One in people.ones.values():
		if o.plan and not o.actor and o.ends - o.clock > 2 * PortState.HOUR and not o.exact:
			one = o
			break
	one.clock -= 40 * 3600
	var rounds := 0
	while one.clock < people.state.second() - 3600 and rounds < 9000:
		people.state.step()
		people._keep_time(one)
		rounds += 1
	tell("person %d elsewhere, 40 minutes behind, has caught up after about 80 minutes of the clock" % one.id, rounds * 60 / 3600 in range(74, 82), true)
	people.free()
