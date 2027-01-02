extends SceneTree
## Rooms with rules of their own, walked through with the stick and the buttons as in play (docs/_rooms.md): godot --headless -s port/rooms_check.gd -- [parts, separated by commas]
## Parts: warp (the way behind the lair of the dragons), lifts (8f and bd), caps (mushroom lifts of 123 to 126), finds (a chest is opened), chests (emptied, in all rooms), fights (the four chests with one),
## doors (that open for anybody), shade, time (of a round, with ALONE=1), ways (the moving ways of 29d and 29e), kind (value 20h).

const ROUND := 1 / 60.0
const GRID := 20.0                 # cm between two places of the way that is looked for
const CROSS := 0x4000              # as people.pressed counts the buttons
const Ear := preload("res://port/things_check.gd").Ear
const LONGEST := 160000            # places looked at for one way

var wrong := 0  # how many tests failed
var _cases := 0                    # and how many were tried
var field: PortField  # the game
var data := ""  # folder of the converted data
var rounds := 0  # played so far
var seen_rooms: Array = []  # every room he has been in, in order


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints what came out, and what should have.
func tell(what: String, here: Variant, there: Variant) -> void:
	_cases += 1
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## All parts that were asked for.
func _go() -> void:
	await process_frame                                  # before that there is no window to measure
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	var parts: PackedStringArray = args[0].split(",") if args else PackedStringArray(["warp", "lifts", "caps", "finds", "chests", "fights", "doors", "shade"])
	for part in parts:
		if preload("res://port/verdict.gd").missing(self, part):
			wrong += 1
			continue
		await call("_" + part)
	print(preload("res://port/verdict.gd").line("rooms_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## A game that stands in this room. flags: set before he enters; rest: rounds to wait then.
func open(id: String, way_in: int, flags: Array = [], hour := 12.0, rest := 90) -> bool:
	if field:
		field.queue_free()
		await process_frame
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	PortField.silent = true
	if not field.start(data, Mods.new(data.path_join("../mods"), false), id, way_in):
		tell("room %s opens" % id, false, true)
		return false
	for f: int in flags:
		field.state.flags[f] = 1
	field.state.clock = int(hour * PortState.HOUR)
	field.enter(id, way_in)
	seen_rooms = [id]
	await play(rest)
	return true


var no_creatures := false          # they are taken out of the room: one that wanders up to him gets the kick that was meant for a thing
var stands: Array = []              # [actor, place]: he is held there


## So many rounds, or until `until` says so. Returns whether it did.
func play(most: int, until := Callable()) -> bool:
	for i in most:
		field.people.wild.calm = 60                      # creatures let him pass and stand in nobody's way: it is about the rooms
		for one: PortPeople.One in field.people.ones.values():
			if one.actor is PortBeast:
				one.actor.bumps = false
				if no_creatures:
					field.people._leave(one)
		if stands:
			stands[0].at = stands[1]
		field._physics_process(ROUND)
		rounds += 1
		if field._busy or PortLookGoes.running() or i % 60 == 59:  # Window 24 waits for its slide in _process.
			await process_frame
		if field.room.id != seen_rooms[-1]:
			seen_rooms.append(field.room.id)
		if until.is_valid() and until.call():
			return true
	return not until.is_valid()


## The stick so that he walks this way (rad), seen from the camera.
func push(way: float) -> void:
	var look := field.rails.target - field.rails.eye
	var a := way - atan2(look.x, look.z)
	field.hand = Vector2(sin(a), -cos(a))


## Is there something at a place he must not walk over on his way: a door, or ground that starts a script when it is stepped on (100 to 199)?
func _taboo(p: Vector3) -> bool:
	field.ground.under(p)
	var door := field.ground.word >> 16 & 255 if field.ground.word >= 0 else 0
	for i in 3:
		var n := field.ground.event >> 8 * i & 255
		if n >= 100 and n < 200:
			return true
	return field._doors.any(func(d: Array) -> bool: return int(d[0]) == door)


## Does the floor let him go straight from one place to the other? Returns the place he comes to, or INF.
func _step(from: Vector3, to: Vector3) -> Vector3:
	var g := field.ground
	var at := from
	for k in range(1, 3):
		g.under(at)
		var on := g.piece
		var goal := from.lerp(to, k / 2.0)
		var made: Array = g.move(at, Vector3(goal.x, at.y, goal.z), on)
		var p: Vector3 = made[0]
		if not made[1] or Vector2(p.x - goal.x, p.z - goal.z).length() > 1 or p.y - at.y > 60 or at.y - p.y > 60:
			return Vector3.INF
		at = p
	return at


## The way from where he stands to a place where `there` is true, over the floor as it is now; [] = none.
func way_to(there: Callable) -> Array:
	var start := field.jack.at
	var from := {Vector2i.ZERO: Vector2i.ZERO}
	var at := {Vector2i.ZERO: start}
	var open_: Array[Vector2i] = [Vector2i.ZERO]
	var i := 0
	while i < open_.size() and i < LONGEST:
		var c := open_[i]
		i += 1
		if there.call(at[c]):
			var out := []
			while c != Vector2i.ZERO:
				out.push_front(at[c])
				c = from[c]
			return out
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var n := c + d
			if from.has(n):
				continue
			var p := _step(at[c], Vector3(start.x + n.x * GRID, at[c].y, start.z + n.y * GRID))
			if p.is_finite() and (there.call(p) or not _taboo(p) or p.distance_to(start) < 150):      # where he has just come in he may stand on such ground
				from[n] = c
				at[n] = p
				open_.append(n)
	var low := start
	var high := start
	for p: Vector3 in at.values():
		low = Vector3(minf(low.x, p.x), minf(low.y, p.y), minf(low.z, p.z))
		high = Vector3(maxf(high.x, p.x), maxf(high.y, p.y), maxf(high.z, p.z))
	print("       %d places looked at, %s to %s" % [at.size(), low.round(), high.round()])
	return []


## Walks to the nearest place where `there` is true. False = no way, or he does not get there, or something has taken him.
func walk(there: Callable, most := 5000) -> bool:
	var id := field.room.id
	for i in 5:                                          # a creature may stand in the way: then he looks for another one
		if await _walk_once(there, most):
			return true
		if field.room.id != id:
			return false
		await play(60)
	return false


## See walk().
func _walk_once(there: Callable, most: int) -> bool:
	var way := way_to(there)
	if not way and not there.call(field.jack.at):
		field.ground.under(field.jack.at)
		print("       no way from %s on piece %d, event %x" % [field.jack.at.round(), field.ground.pieces[field.ground.piece].number if field.ground.piece >= 0 else -1, field.ground.event])
		return false
	var id := field.room.id
	for k in way.size():
		var spot: Vector3 = way[k]
		if way.size() > 12 and k % 2 and k < way.size() - 1:      # every second place is enough
			continue
		var got := false
		for i in 240:
			most -= 1
			var d := spot - field.jack.at
			if there.call(field.jack.at) or k < way.size() - 1 and Vector2(d.x, d.z).length() < (25 if way.size() > 12 else 12):
				got = true
				break
			if field.room.id != id or field._busy or most < 0:
				break
			push(atan2(d.x, d.z))
			await play(1)
		if not got:
			break
	field.hand = Vector2.ZERO
	if not there.call(field.jack.at) and field.room.id == id:
		field.ground.under(field.jack.at)
		print("       stopped at %s on piece %d, event %x, of %s" % [field.jack.at.round(), field.ground.pieces[field.ground.piece].number if field.ground.piece >= 0 else -1, field.ground.event, way.map(func(v: Vector3) -> Vector3: return v.round())])
	return there.call(field.jack.at) or field.room.id != id or field._busy


## Is this place on ground with this number of a floor script?
func on_event(n: int) -> Callable:
	return func(p: Vector3) -> bool:
		field.ground.under(p)
		return n in [field.ground.event & 255, field.ground.event >> 8 & 255, field.ground.event >> 16 & 255]


## Is this place in door n?
func in_door(n: int) -> Callable:
	return func(p: Vector3) -> bool:
		field.ground.under(p)
		return field.ground.word >= 0 and field.ground.word >> 16 & 255 == n


## Puts him on open ground where somebody hears him: before him if possible, else beside or behind him, up to 2 m away. false = nowhere.
func stand_before(one: PortPeople.One) -> bool:
	for far: float in [100.0, 130.0, 160.0, 200.0]:
		for i in 24:
			var way := one.actor.heading + ceilf(i / 2.0) * (1 if i % 2 else -1) * TAU / 24
			var at := one.actor.at + Vector3(sin(way), 0, cos(way)) * far
			field.ground.under(at)
			if not field.ground._open():
				continue
			at.y = field.ground.y
			field.jack.enter(field.ground, at, way + PI)
			field.jack.wish_heading = way + PI
			if field.people.whom_to_talk_to() == one:
				return true
	return false


## Within so many cm of a place.
func near(spot: Vector3, far := 40.0) -> Callable:
	return func(p: Vector3) -> bool: return Vector2(p.x - spot.x, p.z - spot.z).length() < far and absf(p.y - spot.y) < 100


## Nobody has him: the player may go on.
func at_leisure() -> bool:
	return not field._busy and not field._led and not field.people.leaving and field.people.dark == 0 and not field.people.message.up


## Answers the question that is up with its n-th answer (1 = first). Returns the answers it had.
func answer(n: int) -> String:
	if not await play(600, func() -> bool: return field.people.message.up):
		return ""
	var m := field.people.message
	await play(30)
	var said: String = m._pages[-1]["text"]
	for i in 12:
		if m._choice == n:
			break
		field._talk_way = signi(n - m._choice)         # the hand stops at both ends of such a list
		await play(12)
	field._talk = true
	await play(3)
	await play(60, func() -> bool: return not m._slides_out)      # the script hears it when the paper is gone
	return said


## Through a door by walking into it. Returns the room he is in then.
func through(n: int) -> String:
	var id := field.room.id
	if not await walk(in_door(n)):
		return "no way to door %d of %s, at %s" % [n, id, field.jack.at.round()]
	await play(900, func() -> bool: return field.room.id != id)
	await play(900, at_leisure)
	return field.room.id


## The lair of the dragons with all four beaten and the last one too: the statue place asks, the warp leads to 226, and the first part of the corridor can be walked to its end.
func _warp() -> void:
	if not await open("2f9", 1, [0x1f2, 0x1f3, 0x1f4, 0x1f5, 0x1fc, 0x63c]):
		return
	await play(600, at_leisure)
	tell("2f9: he gets to the statue place", await walk(on_event(100)), true)
	tell("2f9 asks", await answer(3), "Leave?\nProceed?\nCancel")
	await play(900, at_leisure)
	tell("cancel: he is free in", [field.room.id, field.state.flags[0]], ["2f9", 0])
	await play(120)
	tell("he gets there again", await walk(on_event(100)), true)
	tell("2f9 asks again", await answer(2), "Leave?\nProceed?\nCancel")
	tell("the warp leads on", await play(1500, func() -> bool: return field.room.id == "226" and at_leisure()), true)
	for way: Array in [["226", 3, "227"], ["227", 3, "228"], ["228", 3, "226"], ["226", 2, "229"], ["229", 2, "226"], ["226", 2, "229"], ["229", 3, "22a"], ["22a", 3, "22b"], ["22b", 2, "22c"], ["22c", 3, "2b4"]]:
		tell("door %d of %s" % [way[1], way[0]], [field.room.id, await through(way[1])], [way[0], way[2]])


## Both lifts to every floor and back: he goes to the door of the lift, turns to it, presses the button, chooses, and is let out in the hall of that floor.
func _lifts() -> void:
	var halls := {1: ["8e", 1], 2: ["9d", 2], 3: ["a8", 2], 4: ["b9", 2]}
	await _ride_all(halls, "8f", {1: [4, 3, 2], 2: [4, 3, 1], 3: [4, 2, 1], 4: [3, 2, 1]}, [1, 2, 1, 3, 1, 4, 2, 3, 2, 4, 3, 4, 1, 1])
	for ride: Array in [[4, 1, "c9"], [5, 1, "bc"], [4, 2, "bc"], [5, 2, "c9"]]:      # both doors to this one are refused in the game (the first of their two records always holds), so he begins inside
		if not await open("bd", 1, [0x39e] if ride[0] == 4 else [0x39f]):
			continue
		var said := await answer(ride[1])
		await play(2500, func() -> bool: return field.room.id != "bd" and at_leisure())
		tell("bd from floor %d, answer %d (%s)" % [ride[0], ride[1], said.replace("\n", ", ")], field.room.id, ride[2])


## halls: floor -> [room, door]; lists: floor -> floors in the order of the question; tour: floors one after the other, the same twice = cancel.
func _ride_all(halls: Dictionary, lift: String, lists: Dictionary, tour: Array) -> void:
	if not await open(halls[tour[0]][0], halls[tour[0]][1]):
		return
	for i in range(1, tour.size()):
		var here: int = tour[i - 1]
		var to: int = tour[i]
		var hall: Array = halls[here]
		await play(300, at_leisure)
		var there := await walk(in_door(hall[1]))
		var spot := field.ground.entry(hall[1])
		push(spot[1] + PI)
		await play(8)
		field.hand = Vector2.ZERO
		await play(2)
		field.press_talk()
		var inside := await play(1500, func() -> bool: return field.room.id == lift)
		var said := await answer(lists[here].find(to) + 1 if here != to else lists[here].size() + 1)
		await play(2500, func() -> bool: return field.room.id != lift and at_leisure())
		tell("%s from floor %d to %d (%s)" % [lift, here, to, said.replace("\n", ", ")], [there, inside, field.room.id], [true, true, halls[to][0]])
		if field.room.id != halls[to][0]:
			return


const CAPS := [                    # room, number of the piece of floor, of the event on the cap, of the ring that is kicked (0 none), its upper end
	["123", 3, 201, 206, Vector3(757, -401, -851)], ["123", 6, 212, 207, Vector3(-1506, -645, -1142)], ["123", 7, 210, 0, Vector3(-2314, -361, -2612)],
	["123", 4, 211, 0, Vector3(-3583, -381, -2588)], ["124", 3, 201, 206, Vector3(-4338, 22, -3368)], ["125", 4, 201, 207, Vector3(-9736, -417, -3367)], ["126", 3, 209, 208, Vector3(748, -402, -842)]]


## The piece of floor a cap is.
func _cap(number: int) -> Dictionary:
	for p: Dictionary in field.ground.pieces:
		if p.layer == 0 and p.number == number:
			return p
	return {}


## Height of the middle of a cap now, cm downwards.
func _height(cap: Dictionary) -> float:
	return (cap.box[1] + cap.box[4]) / 2 + cap.shift.y


## Every mushroom lift down and up again. Those that rest above: step on, down; off; kick the ring; step on, up. Those that rest below: up, stay on, down again, up, and off.
func _caps() -> void:
	no_creatures = true
	for c: Array in CAPS:
		if not await open(c[0], 1):
			continue
		await play(300, at_leisure)
		var cap: Dictionary = _cap(c[1])
		if not cap:
			tell("%s cap %d exists" % [c[0], c[1]], false, true)
			continue
		var middle := Vector3((cap.box[0] + cap.box[3]) / 2, 0, (cap.box[2] + cap.box[5]) / 2)
		var rests := _height(cap)
		var name_: String = "%s cap %d" % [c[0], c[1]]
		var start: Vector3 = c[4]
		if not c[3]:
			start = _beside(middle, rests)
		field.jack.enter(field.ground, start, 0)
		await play(2)
		if not c[3]:                                     # rests below
			tell(name_ + " carries him up", [await walk(on_event(c[2])), await _carried(cap, -1)], [true, true])
			tell(name_ + " carries him down again when he stays", await _carried(cap, 1), true)
			await play(1)
			tell(name_ + " and up once more", await _carried(cap, -1), true)
			if c[1] != 7:                                # there is no floor at the upper end of this one: one only looks out and is carried back
				tell(name_ + ": he steps off above", await _off(cap, c[1]), true)
			continue
		tell(name_ + " carries him down", [await walk(on_event(c[2])), await _carried(cap, 1)], [true, true])
		tell(name_ + ": he steps off below", await _off(cap, c[1]), true)
		await play(400, func() -> bool: return absf(_height(cap) - rests) < 1)
		await play(200)
		tell(name_ + " has gone back empty", absf(_height(cap) - rests) < 1, true)
		var at_ring := await walk(func(p: Vector3) -> bool: return _before(p, middle, c[3]))
		push(atan2(middle.x - field.jack.at.x, middle.z - field.jack.at.z))
		await play(3)
		field.hand = Vector2.ZERO
		await play(20)
		field._kick = true
		tell(name_ + " comes when its stem is kicked", [at_ring, await play(600, func() -> bool: return _height(cap) > rests + 200)], [true, true])
		var low := -INF
		for i in 200:
			await play(1)
			if _height(cap) == low:
				break
			low = _height(cap)
		await play(3)
		tell(name_ + " carries him up", [await walk(on_event(c[2]), 300), await _carried(cap, -1)], [true, true])
		tell(name_ + ": he steps off above", await _off(cap, c[1]), true)
	no_creatures = false


## A place on open floor two metres or so beside a cap at rest, as high as it.
func _beside(middle: Vector3, high: float) -> Vector3:
	for far: float in [150.0, 180.0, 210.0, 240.0, 280.0]:
		for k in 32:
			var p: Vector3 = middle + Vector3(sin(k * TAU / 32), 0, cos(k * TAU / 32)) * far
			p.y = high
			field.ground.under(p)
			if field.ground._open() and absf(field.ground.y - high) < 60:
				return Vector3(p.x, field.ground.y, p.z)
	return Vector3.INF


## Would a kick from here towards the stem strike its ring, without his standing in it?
func _before(p: Vector3, middle: Vector3, ring: int) -> bool:
	var way := Vector3(middle.x - p.x, 0, middle.z - p.z).normalized()
	return on_event(ring).call(p + way * 55) and on_event(ring).call(p + way * 65) and not on_event(ring).call(p + way * 15)


## Waits until the cap has gone up (-1) or down (1) and stands, and says whether he went with it.
func _carried(cap: Dictionary, way: int) -> bool:
	var began := _height(cap)
	var his := field.jack.at.y
	if not await play(700, func() -> bool: return (_height(cap) - began) * way > 200):
		return false
	var last := INF
	for i in 200:
		await play(1)
		if _height(cap) == last:
			break
		last = _height(cap)
	return absf(field.jack.at.y - his - (_height(cap) - began)) < 40


## He walks off the cap to floor that stays.
func _off(cap: Dictionary, number: int) -> bool:
	var high := field.jack.at.y
	var there := func(p: Vector3) -> bool:
		field.ground.under(p)
		return field.ground.piece >= 0 and field.ground.pieces[field.ground.piece].number != number
	var gone := await walk(there, 200)
	return gone and absf(field.jack.at.y - high) < 80 and cap != {}


## The first word of an argument of the n-th command of a script, for the few that are looked into here.
func _flag_of(words: Array) -> int:
	return int(words[8]) & 0xffff


## Every chest of the game whose find has been taken: coming back one finds its lid open. In rooms with several all are looked at, and one that was not opened stays shut.
func _chests() -> void:
	var rooms := Array(DirAccess.get_files_at(data.path_join("scripts/rooms")))
	var chests := 0
	var bad := []
	var held := {}                                       # rounds until the player has him, before and after
	for file: String in rooms:
		var id := file.get_basename()
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/rooms/" + file)))
		var of := []
		var first: Array = all.get("0", [])
		for n: String in all:
			var w: Array = all[n]
			if not range(3, first.size() - 1).any(func(i: int) -> bool: return int(first[i]) & 0xff0fffff == 0x80030104 & 0xff0fffff and int(first[i + 1]) & 0xffff == int(n) or int(first[i]) & 0xff == 4 and int(first[i + 1]) == int(n)):
				continue                                 # rooms 8 and a: their script 0 forgets the chest, so there it is shut again in the original too
			if w.size() > 20 and int(w[3]) & 0xff == 2 and int(w[4]) >> 24 == 0x81 and int(w[5]) & 0xffff == 0x63 and int(w[7]) & 0xff == 2 and int(w[11]) & 0xff == 0x45:
				of.append([n, int(w[9]) & 0xffff, PortPeople._name(PackedInt64Array(w.slice(13, 17)))])
		if not of or not FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % id)):
			continue
		for taken: bool in [true, false]:
			var flags := []
			if taken:
				for c: Array in of:
					flags.append(c[1])
					flags.append(c[1] + 1)
			if not await open(id, 1, flags, 12.0, 0):
				continue
			for c: Array in of:
				var order: PortMotion.Order
				for i: int in field.motion.orders:
					if str(field.motion._names[i]).begins_with(c[2]):
						order = field.motion.orders[i]
				chests += int(taken)
				if (order != null and order.begin == order.end) != taken:
					bad.append("%s:%s %s taken %s" % [id, c[0], c[2], taken])
			held[field.state.flags[0x63]] = held.get(field.state.flags[0x63], 0) + 1
	tell("%d chests emptied and left shut, faults" % chests, bad, [])
	tell("flag 63 after coming in", held.keys(), [0])


const FINDS := [["54", 202, 0x808, 848], ["fa", 204, 0x7de, 156], ["1c4", 202, 0x810, 841]]      # room, area, flag, thing


## What an ordinary chest holds goes into the bag of whoever leads. With a full bag a page opens: he exchanges it for something of his own, or leaves it.
func _finds() -> void:
	for c: Array in FINDS:
		for how: String in ["", ", bag full, exchanged", ", bag full, left behind"]:
			if not await open(c[0], 1):
				return
			field.set_meta("pages", true)                # without a picture, too
			if how:
				for n in range(1, 900):
					if PortBag.thing(data, n) and PortBag.places(field.state, data, 1) < PortBag.PLACES and not PortBag.important(data, n) and n != c[3]:
						PortBag.add(field.state, data, 1, n, 1)
			var had := field.people.days.count(1, c[3])
			await play(300, at_leisure)
			var there := _put_before(c[1])
			field._kick = true
			var gone := 0
			for i in 900:
				field._talk = field.people.plate != null and field.people.plate.up and i % 30 == 0
				await play(1)
				if field.page is PortSwapPage and not gone:
					gone = await _swap(field.page as PortSwapPage, how.ends_with("exchanged"))
			tell("%s: a kick opens chest %d%s" % [c[0], c[1], how], [there, field.state.flag(c[2], 1), field.people.days.count(1, c[3]) - had, at_leisure()], [true, 3, 0 if how.ends_with("behind") else 1, true])
			if how:
				tell("       he was asked; places taken, and what he gave is gone", [gone != 0, PortBag.places(field.state, data, 1), field.people.days.count(1, gone)], [true, PortBag.PLACES, 0])


## Works the page for exchanging (swap_page.gd): gives the first thing that can be given, or nothing. Returns what he gave, -1 for nothing.
func _swap(p: PortSwapPage, gives: bool) -> int:
	var given := -1
	await process_frame
	if gives:
		p.act("yes")
		for i in 100:
			if p.bag.texts[p.bag.at][2]:
				break
			p.act("down")
		given = p.own[p.bag.at][0]
		p.act("yes")
	p.act("no")
	p.act("yes")
	p.act("yes")
	for i in 3:
		await process_frame
	return given


var passed := 0                    # so many places are passed over in _put_before(), when somebody stands at the first


## Puts him so that a kick strikes the area with this number.
func _put_before(n: int) -> bool:
	for p: Dictionary in field.ground.pieces:
		if p.layer != 1 or not p.no.has(n) and not Array(p.no).any(func(x: int) -> bool: return x & 255 == n or x >> 8 & 255 == n or x >> 16 & 255 == n):
			continue
		for t: PackedFloat32Array in p.tri:
			var middle := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			for far: float in [60.0, 80.0, 100.0, 120.0, 150.0, 50.0, 40.0]:
				for k in 24:
					var at := middle + Vector3(sin(k * TAU / 24), 0, cos(k * TAU / 24)) * far
					field.ground.under(at)
					if field.ground._open() and absf(field.ground.y - middle.y) < 45:
						at.y = field.ground.y
						if _before(at, middle, n):
							if passed > 0:
								passed -= 1
								continue
							field.jack.enter(field.ground, at, atan2(middle.x - at.x, middle.z - at.z))
							field.jack.wish_heading = field.jack.heading
							return true
	return false


## The four chests with a fight inside: won, the thing comes by itself; fled, the lid shuts and the next kick begins the fight again.
func _fights() -> void:
	no_creatures = true                                  # one that comes by would begin another fight
	for c: Array in [["20", 206, 0x81a, 850], ["dd", 202, 0x816, 107], ["11c", 215, 0x7d8, 86], ["18a", 204, 0x7fc, 106]]:
		if not await open(c[0], 1):
			continue
		field.fights = PortKnown.fights_there(data)
		field.people.days.party(1, 1, false)
		await play(300, at_leisure)
		var had: int = field.people.days.count(1, c[3])
		var stand: Array = []
		for part in 2:                                   # he flees, comes back, and wins
			if part == 0:
				tell("%s: he stands before the chest" % c[0], _put_before(c[1]), true)
				stand = [field.jack.at, field.jack.heading]
			await play(20)
			field._kick = true
			var began := await play(400, func() -> bool: return field.fight != null)
			tell("%s: the kick begins a fight" % c[0], [began, field.state.flag(c[2], 1)], [true, 1])
			if began and not field.state.flag(c[2], 1):
				print("       it is a fight against ", field.fight.fighters.map(func(f: PortFight.Fighter) -> int: return f.id), ", the chest was ", field.jack.at.distance_to(stand[0]), " cm away")
			if not began:
				break
			await play(200)
			field._leave_fight()
			field.note = ""
			field._between(PortFightEnd.FLED | PortFightEnd.LOST if part == 0 else PortFightEnd.WON | 12)
			var black := 0
			var most := 1500
			while most > 0 and (field.state.flags[0] or field._led or field.people.dark > 0 or most > 1300):
				await play(1)
				black += int(field.people.dark > 0.9)
				field._talk = field.people.plate != null and field.people.plate.up and most % 30 == 0
				most -= 1
			tell("%s: %s" % [c[0], "fled: shut again, he is free, it is bright" if part == 0 else "won: the thing is his without another kick"], [field.state.flag(c[2], 1), field.people.days.count(1, c[3]) - had, most > 0, field.people.dark], [[0, 0, true, 0.0], [3, 1, true, 0.0]][part])
			print("       free after %d rounds, %d of them black, %.0f cm from where he stood" % [1500 - most, black, field.jack.at.distance_to(stand[0])])


## The moving ways: he steps on, is carried, and comes out at the other side.
func _ways() -> void:
	# Script 100 takes him through the passage, out the opposite end.
	for w: Array in [["29d", 1, "291"], ["29d", 2, "297"], ["29e", 1, "291"], ["29e", 2, "298"]]:
		if await open(w[0], w[1]):
			var at := field.jack.at
			var to := ""
			await play(900, func() -> bool: return field.room.id != w[0])
			to = field.room.id
			tell("%s from way in %d" % [w[0], w[1]], [to, await play(600, at_leisure)], [w[2], true])
			print("       to %s, began at %s" % [to, at.round()])


## Somebody of the 304 people, held there with `stands`, put into the room as a script puts them there, on the area with this number.
func _stranger(who: int, n: int) -> PortActor:
	var one := field.people._bring(who, 0)
	one.guest = true                                     # or his own day calls him away meanwhile
	one.room = field.people.room
	for p: Dictionary in field.ground.pieces:
		if p.layer != 1:
			continue
		for i: int in p.no.size():
			var t: PackedFloat32Array = p.tri[i]
			var at := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			if on_event(n).call(at):
				one.actor.at = Vector3(at.x, field.ground.y, at.z)
				one.actor.shown = true
				stands = [one.actor, one.actor.at]
				return one.actor
	return null


## Areas of shade: whoever stands in one gets darker, not only Jack, and bright again behind it.
func _shade() -> void:
	for s: Array in [["40", 201, Vector4(0.54, 0.84, 0.84, 1)], ["61", 200, Vector4(1.3, 1.45, 1, 1)]]:
		if not await open(s[0], 1):
			continue
		var a := _stranger(47, s[1])
		if not a:
			tell("%s:%d has a place" % [s[0], s[1]], false, true)
			continue
		await play(150)
		print("       at %s, area %x, scripts %s" % [a.at.round(), field.ground.areas(a.at), field.people.scripts.runs.map(func(x: PortScripts.Run) -> Array: return [x.kind, x.number, x.who, x.pc])])
		var dark: Vector4 = a.paint.tone(1) if a.paint else Vector4.ONE
		stands = [a, field.jack.at]
		await play(150)
		var again: Vector4 = a.paint.tone(1) if a.paint else Vector4.ONE
		stands = []
		tell("%s:%d colours somebody else, and lets him be as he was (%s, then %s)" % [s[0], s[1], dark, again], [dark.is_equal_approx(s[2]), again.is_equal_approx(Vector4.ONE)], [true, true])


const DOORS := [                   # room, script, part, piece of floor in the doorway (0 none)
	["14", 217, "EVA_DOORA02", 11], ["14", 218, "EVA_DOORA01", 0], ["31", 200, "EVA_DOORA01", 4], ["f0", 200, "", 0], ["297", 200, "", 0], ["3db", 214, "", 0]]


## Doors that open by themselves: for somebody who is not Jack, open as long as he stands there, and shut behind him.
func _doors() -> void:
	for d: Array in DOORS:
		if not await open(d[0], 1):
			continue
		var ear := Ear.new()
		field.people.sound = ear
		var a := _stranger(47, d[1])
		tell("%s:%d has a place" % [d[0], d[1]], a != null, true)
		if not a:
			continue
		var there := a.at
		var begins := await play(10, func() -> bool: return field.people.scripts.running(3, d[1]) != null)
		await play(400)
		var stays := field.people.scripts.running(3, d[1]) != null
		var way := _floor(d[3])
		stands = [a, field.jack.at]
		await play(10)
		var goes := await play(400, func() -> bool: return field.people.scripts.running(3, d[1]) == null)
		tell("%s:%d opens for somebody else, stays open, shuts" % [d[0], d[1]], [begins, stays, goes], [true, true, true])
		if d[3]:
			tell("       the doorway is free while he stands there, and shut again", [way, _floor(d[3])], [1, 0])
		stands = []
		if d[3]:
			tell("       and sounds once each way", ear.heard.keys().filter(func(k: String) -> bool: return k.ends_with(" 287")).map(func(k: String) -> int: return ear.heard[k]), [2])
		print("       at %s, noises %s" % [there.round(), ear.heard])


## Is this piece of floor switched off? 1 = yes.
func _floor(number: int) -> int:
	return int(_cap(number).get("off", 0)) if number else 0


## What it costs that everybody starts the scripts of the floor: time of a round in full rooms, in turns with and without (ms). Nothing else may run beside this one.
func _time() -> void:
	for id: String in ["40", "61", "1f5", "1f4", "a9", "3ac", "3aa", "230", "106", "333", "2a8", "14"]:
		if not await open(id, 1, [], 12.0, 300):
			continue
		var took := [0, 0]
		for turn in 8:
			var on := turn % 2
			for one: PortPeople.One in field.people.ones.values():
				if one.actor:
					one.actor.starts_areas = on == 1
			await play(30)
			var t := Time.get_ticks_usec()
			for i in 200:
				field._physics_process(ROUND)
			took[on] += Time.get_ticks_usec() - t
		print("       %s: %d people, %.3f ms a round without, %.3f with" % [id, field.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null).size(), took[0] / 800000.0, took[1] / 800000.0])


## What scripts are told about the kind of the movement somebody is in: 1 the usual set, 2 one for work or doors, 0 nobody there.
func _kind() -> void:
	if not await open("40", 1):
		return
	var m := field.jack.moves
	tell("Jack stands: kind", field.people.value(1, 0x20), 1)
	var was := m.now
	m.now = m.moves.keys().filter(func(n: int) -> bool: return n / PortMoves.SET == 1)[0]
	tell("he is in a movement of the set for doors (%s): kind" % m.sets[1], field.people.value(1, 0x20), 2)
	m.now = was
	tell("nobody: kind", field.people.value(299, 0x20), 0)
