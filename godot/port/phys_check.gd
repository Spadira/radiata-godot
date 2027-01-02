extends SceneTree
## A robot that looks for faults of bodies outside fights, room by room, without pictures:
## -s port/phys_check.gd -- walk EVERY FIRST        Jack alone, from every entry in 16 directions
## -s port/phys_check.gd -- people EVERY FIRST      everybody at three hours; Jack runs at each of them in turn
## -s port/phys_check.gd -- lifts                   floors that move: is he carried?
## -s port/phys_check.gd -- doors                   every door of every room swings while Jack stands in its way: does it sweep through him?
## -s port/phys_check.gd -- replay FILE.json ..    the stick of a recording of the original again: where does he go, with which movements? PHYS_ALL=1 tells every round
## room=ID in the place of EVERY: only that one, with every case told.

const HOURS := [8, 13, 20]
const LONG := 45000                # msec of work, then the run stops and says how far it came
const THING := 0x10000              # from this number on it is a thing, not a person
var data := ""
var found := {}                    # kind -> [how many, rooms -> how many, the first cases]
var only := ""                     # the one room asked for
var rounds := 0                    # 1/60 s each, all rooms together


## Reads the arguments (above), goes through the rooms, prints each kind of fault with how often, where, and the first cases.


## Reads the arguments (what to try, then every nth room and the first, or room=A,B; replay: recordings) and tries room after room until LONG ms are over.
func _init() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms")))
	var every := 1
	var first := 0
	if args.size() > 1 and args[1].begins_with("room="):
		only = args[1].substr(5)
		rooms = Array(only.split(","))
	elif args.size() > 1:
		every = int(args[1])
		first = int(args[2]) if args.size() > 2 else 0
	if args.size() > 3 and args[0] != "replay":
		rooms = JSON.parse_string(FileAccess.get_file_as_string(args[3]))["stairs"]
	if args[0] == "replay":
		for file in args.slice(1):
			_replay(JSON.parse_string(FileAccess.get_file_as_string(file)))
		OS.kill(OS.get_process_id())
		return
	var began := Time.get_ticks_msec()
	var seen := 0
	if args[0] == "people" and not only:
		rooms = _lived_in()
	for k in range(first, rooms.size(), every):
		if Time.get_ticks_msec() - began > LONG:
			print("time is up at room %s (%d)" % [rooms[k], k])
			break
		var file := data.path_join("rooms/%s/walk.json" % rooms[k])
		if not FileAccess.file_exists(file):
			continue
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
		match args[0]:
			"walk": _walk(rooms[k], info)
			"people": _people(rooms[k], info)
			"lifts": _lifts(rooms[k], info)
			"doors": _doors(rooms[k], info)
		seen += 1
	print("%d rooms, %d rounds" % [seen, rounds])
	for kind: String in found:
		var f: Array = found[kind]
		var worst: Array = f[1].keys()
		worst.sort_custom(func(a: String, b: String) -> bool: return f[1][a] > f[1][b])
		print("%s: %d in %d rooms: %s" % [kind, f[0], f[1].size(), worst.slice(0, 12).map(func(r: String) -> String: return "%s %d" % [r, f[1][r]])])
		for x: String in f[2]:
			print("    ", x)
	OS.kill(OS.get_process_id())


## Counts one case of a kind of fault, and keeps the first of each room to print.
func _note(kind: String, room: String, what: String) -> void:
	var f: Array = found.get_or_add(kind, [0, {}, []])
	f[0] += 1
	f[1][room] = f[1].get(room, 0) + 1
	if f[2].size() < (40 if only else 5) and (only or f[1][room] == 1):
		f[2].append(room + " " + what)


# ---- Jack alone

## From every open entry and four more places 100 rounds in each of 16 directions, running.
func _walk(room: String, info: Dictionary) -> void:
	var ground := PortGround.open(info)
	var jack := PortJack.new()
	jack.moves = PortMoves.open(data, "1083")
	var starts := {}
	for n: String in ground.spots:
		var spot := ground.entry(int(n))
		ground.under(spot[0])
		if ground.word < 0:
			_note("entry without ground", room, n)
		elif not ground.word & 0x80:                     # on closed ground a door's script leads him out
			starts[n] = spot
	var open_ones := []
	for p: Dictionary in ground.pieces:
		if p.layer == 0 and not p.off:
			for t in p.tri.size():
				if not p.no[t] & 0x80:
					var c: PackedFloat32Array = p.tri[t]
					open_ones.append(Vector3(c[0] + c[3] + c[6], c[1] + c[4] + c[7], c[2] + c[5] + c[8]) / 3)
	for k in 4:
		if open_ones:
			starts["t%d" % k] = [open_ones[(k * 7919 + 13) % open_ones.size()], 0.0]
	for n: String in starts:
		var spot: Array = starts[n]
		for i in 16:
			jack.enter(ground, spot[0], spot[1])
			var way := i * TAU / 16
			var was := [jack.at, jack.at]
			var back := 0
			for r in 100:
				rounds += 1
				var from := jack.at
				var before := jack._piece
				jack.step(way, 90)
				_one_step(room, ground, jack, from, before, n, i, r)
				var a := Vector2(jack.at.x - from.x, jack.at.z - from.z)
				var b := Vector2(from.x - was[1].x, from.z - was[1].z)
				back = back + 1 if a.length() > 0.3 and b.length() > 0.3 and a.dot(b) < 0 else maxi(back - 1, 0)
				if back == 6:
					_note("trembles", room, "entry %s way %d round %d at %s" % [n, i, r, jack.at.snappedf(0.1)])
				was = [jack.at, from]


## What can be wrong with one step of Jack alone. n: entry, i: direction, r: round.
func _one_step(room: String, ground: PortGround, jack: PortJack, from: Vector3, _before: int, n: String, i: int, r: int) -> void:
	var where := "entry %s way %d round %d, %s -> %s" % [n, i, r, from.snappedf(0.1), jack.at.snappedf(0.1)]
	var far := Vector2(jack.at.x - from.x, jack.at.z - from.z).length()
	if far > 16:
		_note("leaps", room, where)
	if jack.at.y - from.y < -28.5:
		_note("lifted by more than 28", room, where)
	if jack.at.y - from.y > 100:
		_note("dropped by more than 100", room, where)
	if jack.falling:
		_note("falls (rounds)", room, where)
	ground.under(jack.at)
	if ground.word < 0:
		_note("no ground", room, where)
	elif ground.word & 0x80:
		_note("on closed ground", room, where)
	elif not jack.falling and absf(ground.y - jack.at.y) > 0.5:
		_note("not on the ground", room, where + " ground %.1f" % ground.y)
	if ground.word >= 0 and ground.word >> 8 & 255 == 1 and far > 1:
		var group := jack.moves.now / PortJack.GROUP
		_note("on stairs in set %d (rounds)" % group, room, where)


# ---- among people

## The rooms somebody is in at one of the hours.
func _lived_in() -> Array:
	var state := PortState.new()
	var people := PortPeople.new()
	people.show_figures = false
	people.leader = PortJack.new()
	people.open(data, null, state)
	var out := {}
	for hour: int in HOURS:
		state.clock = hour * PortState.HOUR
		people.begin_day()
		for one: PortPeople.One in people.ones.values():
			if one.room >= 0:
				out["%x" % one.room] = true
	people.free()
	var list := out.keys()
	list.sort()
	print(list.size(), " rooms with people")
	return list


## Three hours of a room with everybody in it, 7 s each: one second Jack stands, then he runs at each of them for a second.
func _people(room: String, info: Dictionary) -> void:
	for hour: int in HOURS:
		var state := PortState.new()
		state.clock = hour * PortState.HOUR
		var people := PortPeople.new()
		people.show_figures = false
		var jack := PortActor.new()
		jack.id = 1
		jack.shown = true
		jack.moves = PortMoves.open(data, "1083")
		people.leader = jack
		people.open(data, null, state)
		people.begin_day()
		var ground := PortGround.open(info)
		var motion := PortMotion.open(data.path_join("rooms").path_join(room), info, state.clock)
		people.motion = motion
		var spots := ground.spots.keys()
		if not spots:
			people.free()
			return
		var spot := ground.entry(int(spots[0]))
		jack.enter(ground, spot[0], spot[1])
		people.enter(room.hex_to_int(), ground, info)
		var last := {}
		var still := {}
		var met := {}
		var goal := 0
		var here := people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null)
		if not here:
			people.free()
			continue
		for r in 420:
			rounds += 1
			var from := jack.at
			if r >= 60 and state.flags[0x63] == 0 and state.flags[0] == 0:       # by turns at everybody
				goal = (r - 60) / 60 % here.size()
				var one: PortPeople.One = here[goal]
				var way := atan2(one.actor.at.x - jack.at.x, one.actor.at.z - jack.at.z) if one.actor else 0.0
				jack.aside = people.leader_aside
				jack.step(way, 90)
				_person(room, ground, hour, r, 1, from, jack, people)
			else:
				jack.live()
			people.step()
			for one: PortPeople.One in people.ones.values():
				var a := one.actor
				if not a or not a.shown or a.hung_on or a.part or not a.on_ground:
					last.erase(one.id)
					continue
				if last.has(one.id):
					_person(room, ground, hour, r, one.id, last[one.id], a, people)
					var tries: bool = a.to >= 0 and not a.held
					still[one.id] = still.get(one.id, 0) + 1 if tries and a.at.distance_to(last[one.id]) < 0.05 else 0
					if still[one.id] == 90:
						_note("wants to go and stands", room, "%d at %d h round %d, %s, set %d" % [one.id, hour, r, a.at.snappedf(0.1), a.moves.now])
				last[one.id] = a.at
			_contacts(room, hour, r, jack, people, met)
		people.free()


## Notes each time somebody comes to stand in somebody else, and what let him: one of the two was on his way out of being stuck and went through everybody, one of
## them bumps into nobody, one stood in a third already and so may walk anywhere (Body_StepRoom), or they stood so from the start (a script put him there). Anything else is a fault. met: the pairs that touch now.
func _contacts(room: String, hour: int, r: int, jack: PortActor, people: PortPeople, met: Dictionary) -> void:
	var all := [[1, jack]]
	for one: PortPeople.One in people.ones.values():
		var a := one.actor
		if a and a.shown and not a.hung_on and not a.part and people.bodies.of(one.id).has("radius"):
			all.append([one.id, a])
	var now := {}
	var before := {}                                     # who stood in somebody before this round
	for pair: String in met:
		for x in pair.split(" and "):
			before[int(x)] = true
	for i in all.size():
		var a: PortActor = all[i][1]
		var mine: Dictionary = people.bodies.of(all[i][0])
		for j in range(i + 1, all.size()):
			var b: PortActor = all[j][1]
			var its: Dictionary = people.bodies.of(all[j][0])
			if not mine.has("radius") or int(mine["kind"]) != 1 or int(its["kind"]) != 1 or absf(a.at.y - b.at.y) > 100:
				continue
			var gap := Vector2(a.at.x - b.at.x, a.at.z - b.at.z).length() - float(mine["radius"]) - float(its["radius"])
			if gap > -0.01:
				continue
			var pair := "%d and %d" % [all[i][0], all[j][0]]
			now[pair] = true
			if met.has(pair):
				continue
			met[pair] = true
			var why := "FAULT, no reason"
			if a.stuck >= PortActor.HELPED or b.stuck >= PortActor.HELPED:
				why = "on the way out of being stuck"
			elif not a.bumps or not b.bumps:
				why = "one of them bumps into nobody"
			elif r < 3 or a.rounds < 3 or b.rounds < 3:
				why = "put there"
			elif before.has(all[i][0]) or before.has(all[j][0]):
				why = "one of them stood in somebody else already"
			_note("contact begins, " + why, room, "%s at %d h round %d, %.1f deep, %s and %s, stuck %d and %d" % [pair, hour, r, -gap, a.at.snappedf(0.1), b.at.snappedf(0.1), a.stuck, b.stuck])
	for pair: String in met.keys():
		if not now.has(pair):
			met.erase(pair)


## What can be wrong with one step of somebody among others. id 1 = Jack, r: round.
func _person(room: String, ground: PortGround, hour: int, r: int, id: int, from: Vector3, a: PortJack, people: PortPeople) -> void:
	var who := "Jack" if id == 1 else "somebody"
	var where := "%d at %d h round %d, %s -> %s" % [id, hour, r, from.snappedf(0.1), a.at.snappedf(0.1)]
	var far := Vector2(a.at.x - from.x, a.at.z - from.z).length()
	if far > 16 and r > 2:
		_note(who + " leaps", room, where)
	if absf(a.at.y - from.y) > 60 and r > 2:
		_note(who + " up or down by more than 60", room, where)
	ground.under(from)
	var stood_well := ground.word >= 0 and not ground.word & 0x80
	ground.under(a.at)
	if ground.word < 0:
		if stood_well:
			_note(who + " goes off the ground", room, where)
	elif ground.word & 0x80 and stood_well:
		var ignores_walls := a is PortActor and not (a as PortActor).walls
		_note(who + (" enters closed ground with walls disabled" if ignores_walls else " goes into closed ground"), room, where)
	elif absf(ground.y - a.at.y) > 0.5 and not a.falling and id < THING:     # things lie where a script put them
		_note(who + " is not on the ground (rounds)", room, where + " ground %.1f" % ground.y)
	if ground.word >= 0 and ground.word >> 8 & 255 == 1 and far > 0.3 and a.moves.now % PortJack.GROUP in [3, 4]:
		_note(who + " on stairs in set %d (rounds)" % (a.moves.now / PortJack.GROUP), room, where)
	var mine: Dictionary = people.bodies.of(id)
	if not mine.has("radius") or not (a as PortActor).bumps or (a as PortActor).stuck >= PortActor.HELPED:      # the last: he may go through everybody for a moment
		return
	for o: Array in people._others(id):
		var its: Dictionary = people.bodies.of(o[0])
		if its.has("radius") and int(its["kind"]) == 1 and int(mine["kind"]) == 1 and absf(o[1].y - a.at.y) < 100:
			var gap := Vector2(o[1].x - a.at.x, o[1].z - a.at.z).length() - float(mine["radius"]) - float(its["radius"])
			var was_gap := Vector2(o[1].x - from.x, o[1].z - from.z).length() - float(mine["radius"]) - float(its["radius"])
			if gap < -1 and gap < was_gap - 0.01:
				_note(who + (" goes deeper into a body he stands in (rounds)" if was_gap < 0 else " walks into a body (rounds)"), room, where + " %d: %.1f deep" % [o[0], -gap])


# ---- floors that move

## Plays everything that carries a floor, from beginning to end, and compares the ground with where the part has gone.
func _lifts(room: String, info: Dictionary) -> void:
	var tree: Array = info.get("tree", [])
	var ground := PortGround.open(info)
	var motion := PortMotion.open(data.path_join("rooms").path_join(room), info, 0)
	ground.fasten(tree, motion, info.get("parts", {}))
	var chain := {}
	for i in tree.size():
		if not str(tree[i][0]).begins_with("RLF_Normal"):
			continue
		var k := i
		while k >= 0:
			if motion.parts.has(k) and motion.parts[k].tracks.any(func(t: Array) -> bool: return t[0] == "place" and t[2].times.size() > 1):
				chain[i] = k
			k = int(tree[k][1])
	for i: int in chain:
		var number := int(str(tree[i][0]).substr(10, 2))
		var piece := -1
		for p in ground.pieces.size():
			if ground.pieces[p].layer == 0 and ground.pieces[p].number == number:
				piece = p
		if piece < 0:
			continue
		var t: PackedFloat32Array = ground.pieces[piece].tri[0]
		var middle := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
		var begin := middle.y                               # of this piece itself: another floor may lie over it at first
		var from: Vector3 = ground.pieces[piece].from if ground.pieces[piece].has("from") else Vector3.ZERO
		motion.play(tree[chain[i]][0], 6, 0, motion.length, 1, 0)
		var off := 0.0
		var way := 0.0
		for r in int(motion.length):
			rounds += 1
			motion.step(0)
			ground.follow(motion)
			if not motion.parts.has(i):
				break
			var d: Vector3 = motion.parts[i].world.origin - from
			ground.under(middle + d)
			way = maxf(way, d.length())
			if ground.piece == piece:                            # else another floor lies nearer there, as when a mushroom sinks into the ground
				off = maxf(off, absf(ground.y - (begin + d.y)))
		if way > 1:
			_note("floor that moves" + (", stays behind" if off > 1 else ", goes along"), room, "%s with %s: goes %.0f, ground at most %.1f off" % [tree[i][0], tree[chain[i]][0], way, off])


# ---- doors

## Each door is opened with Jack 100 cm from the hinge in front of its leaf. Counts rounds in which the leaf is less than his radius from him.
func _doors(room: String, info: Dictionary) -> void:
	for n in range(1, 51):
		var called := "EVA_DOOR%02d" % n
		var ground := PortGround.open(info)
		var motion := PortMotion.open(data.path_join("rooms").path_join(room), info, 0)
		var node: int = motion._names.find(called)
		if node < 0 or not motion.parts.has(node):
			continue
		var hinge: Vector3 = motion.parts[node].world.origin
		var shut := atan2(motion.parts[node].world.basis.z.x, motion.parts[node].world.basis.z.z)
		var spot := Vector3.INF
		for deg in [80, 70, 60]:                           # open ground in the swing
			var p := hinge + Vector3(sin(shut + deg_to_rad(deg)), 0, cos(shut + deg_to_rad(deg))) * 110
			ground.under(p)
			if ground.word >= 0 and not ground.word & 0x80:
				spot = Vector3(p.x, ground.y, p.z)
				break
		if spot == Vector3.INF:
			_note("no open ground in the swing", room, called)
			continue
		var gone := []
		for with in [false, true]:                         # without and with PortDoors
			var jack := PortJack.new()
			jack.moves = PortMoves.open(data, "1083")
			jack.enter(ground, spot, 0)
			var m := PortMotion.open(data.path_join("rooms").path_join(room), info, 0)
			var swings := PortDoors.open(m)                    # a Callable alone would not keep it
			if with:
				jack.swing = swings.step
			m.play(called, 0, 0, 0, 1, 0)
			for r in 60:
				rounds += 1
				jack.step(0, 0)
				m.step(0)
			gone.append(Vector2(jack.at.x - hinge.x, jack.at.z - hinge.z))
		var out: float = gone[1].distance_to(gone[0])
		_note("moved out of the swing" if out > 1 else "stays in the swing", room, "%s: %.0f cm" % [called, out])


# ---- against the original

## f: room, start [x, y, z, heading], input [[way in the room (radians), push 0 to 90]] and jack [[x, y, z, movement]], one each round, made from a recording of the original (no part of the repository).
## Prints where the two are every 20 rounds and how many rounds had the same set of movements (1 running, 2 slow, 3 up, 4 down the stairs).
func _replay(f: Dictionary) -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % f["room"])))
	var jack := PortJack.new()
	jack.moves = PortMoves.open(data, "1083")
	var s: Array = f["start"]
	jack.enter(PortGround.open(info), Vector3(s[0], s[1], s[2]), s[3])
	jack.at.y = s[1]                                       # a state in which he was lifted begins in the air
	var same := 0
	var far := 0.0
	for r in f["input"].size():
		jack.step(f["input"][r][0], f["input"][r][1])
		var o: Array = f["jack"][r]
		var d := Vector3(o[0], o[1], o[2]).distance_to(jack.at)
		far = maxf(far, d)
		same += int(int(o[3]) / PortJack.GROUP == jack.moves.now / PortJack.GROUP)
		if OS.get_environment("PHYS_ALL"):
			print("%d %s %d %.2f | %s %d %.2f state %d" % [r, Vector3(o[0], o[1], o[2]).snappedf(0.01), o[3], o[4], jack.at.snappedf(0.01), jack.moves.now, jack.moves.time, jack.fall.state if jack.fall else -1])
		if r % 20 == 0:
			print("%d: original %s movement %d, here %s movement %d, %.1f cm apart" % [r, Vector3(o[0], o[1], o[2]).snappedf(0.1), o[3], jack.at.snappedf(0.1), jack.moves.now, d])
	print("%d rounds, same set in %d, farthest apart %.1f cm" % [f["input"].size(), same, far])
