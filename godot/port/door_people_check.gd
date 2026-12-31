extends SceneTree
## Doors other people go through on their way through the day: their script starts that of the door for themselves (Cmd04_Start 002cd630), which opens it with their movement (Cmd45_RoomMotion 002d5770).
## godot --headless -s port/door_people_check.gd -- [ROOM ROOM ..]
## Every room: the first who comes and the first who goes by today's plans. Then, in the Blue Town: two in a row, Jack in the doorway, Jack through the same door behind them, a door locked for him.

const ROUND := 1 / 60.0
const LONGEST := 5400              # rounds until somebody has to be at the door; a real second is a minute of the day
const ROOMS := ["3ac", "1f5", "281", "a9", "8c", "107", "14", "302", "328", "1"]
const TOWN := "3ac"

var data := ""
var field: PortField
var wrong := 0
var cases := 0
var most := {}                     # door -> how far it has turned (degrees) or gone (cm) from where it rests
var rest := {}                     # door -> where it rests
var opened := {}                   # door -> how often it began to move
var _moves := {}                   # door -> does it now?


## Begins; the rest has to wait for a picture.
func _initialize() -> void:
	_go()


## One case: prints what came out and what should have.
func tell(what: String, here: Variant, there: Variant) -> void:
	cases += 1
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## Everything, one after the other.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	var args := OS.get_cmdline_user_args()
	await open("1f", 12 * 3600)
	var today := passings()
	for id: String in args if args else PackedStringArray(ROOMS):
		for comes: bool in [true, false]:
			var of := today.filter(func(p: Array) -> bool: return p[0] == id and p[2] == comes)
			if of:
				await _pass(of[0])
	if not args:
		await _together(today)
	print(preload("res://port/verdict.gd").line("door_people_check", cases, wrong))
	quit()


## The commands of a script: [its first word, number, bits, arguments].
static func commands(words: Array) -> Array:
	var out := []
	var i := 3
	var end := int(words[2]) if int(words[2]) > 0 else words.size()
	while i < end:
		var w := int(words[i])
		var n := w >> 8 & 255 if w & 255 < 0xf0 else 0
		out.append([w, w & 255, w >> 16 & 255, words.slice(i + 1, i + 1 + n)])
		i += 1 + n
	return out


## Whoever goes through a door today: [room, script of the door, comes?, person, second of the day at which that part of his day begins].
func passings() -> Array:
	var out := []
	for one: PortPeople.One in field.people.ones.values():
		var plan: Array = field.people._plans.get(str(one.id), {}).get(str(one.number), []) if one.plan else []
		var own: Dictionary = field.people._file_of(one.id).get(str(one.number), {})
		var room := 0
		var from := -1
		for c: Array in commands(plan) if plan else []:
			if c[1] == 0xf0 and c[0] >> 28 & 7 == 1:
				from = c[0] >> 8 & 0x1ffff
			elif c[1] == 0xc1 and c[3]:
				room = int(c[3][-1]) & 0xffff
			elif c[1] == 4 and from >= 0:
				var walks := false
				var words: Array = own.get(str(c[2] & 15), {}).get(str(int(c[3][0]) & 0xffff), [])
				for d: Array in commands(words) if words else []:
					walks = walks or d[1] == 0x28
					if d[1] == 4 and d[2] & 15 == 3:
						out.append(["%x" % room, int(d[3][0]) & 0xffff, not walks, one.id, from])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[4] < b[4])
	return out


## The parts of the room this script moves.
func doors_of(script: int) -> Array:
	var out := []
	for c: Array in commands(field.people._of_room.get(str(script), [])):
		if c[1] == 0x45 and c[2] >> 3 & 3 == 1:
			var called: String = field.people._name(c[3].slice(1))
			if not called in out:
				out.append(called)
	return out


## The numbers of the noises this script orders at the place of a part of the room (Cmd75_Sound, bits 6 and 7 = 2).
func noises_of(script: int) -> Array:
	return commands(field.people._of_room.get(str(script), [])).filter(func(c: Array) -> bool: return c[1] == 0x75 and c[2] >> 6 == 2).map(func(c: Array) -> int: return int(c[3][1]))


## The game in this room at this second of the day.
func open(room: String, second: int) -> void:
	if field:
		field.queue_free()
		await process_frame
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), room, 1)
	field.state.clock = second * 60
	field.people.begin_day()
	field.enter(room, 1)
	field.people.sound.noting = true
	most.clear()
	rest.clear()
	opened.clear()
	_moves.clear()


## Rounds of the game until something is so; false = it never was. Watches these parts of the room.
func play(longest: int, doors: Array, until := Callable()) -> bool:
	for i in longest:
		field._physics_process(ROUND)
		for d: String in doors:
			var n: int = field.motion._names.find(d)
			if not field.motion.parts.has(n):
				continue
			var w: Transform3D = field.motion.parts[n].world
			if not rest.has(d):
				rest[d] = w
			most[d] = maxf(most.get(d, 0.0), _off(rest[d], w))
			var now: bool = field.motion.moving(d)
			opened[d] = opened.get(d, 0) + int(now and not _moves.get(d, false))
			_moves[d] = now
		if i % 60 == 59:
			await process_frame
		if until.is_valid() and until.call():
			return true
	return not until.is_valid()


## How far a part is from its place: degrees or cm, whichever is more.
func _off(a: Transform3D, b: Transform3D) -> float:
	return maxf(rad_to_deg(a.basis.get_rotation_quaternion().normalized().angle_to(b.basis.get_rotation_quaternion().normalized())), a.origin.distance_to(b.origin))


## Runs this door's script for him?
func at(script: int, who: int) -> bool:
	return field.people.scripts.running(3, script, who) != null


## Is he to be seen in the room?
func seen(who: int) -> bool:
	var one: PortPeople.One = field.people.ones.get(who)
	return one != null and one.actor != null and one.actor.shown


## The state of the doors and of Jack after somebody has passed: "" = as it should be.
func behind(doors: Array, room: String, times: int) -> String:
	var out := PackedStringArray()
	for d: String in doors:
		var n: int = field.motion._names.find(d)
		if field.motion.moving(d) or field.motion.parts.has(n) and _off(rest[d], field.motion.parts[n].world) > 1:
			out.append("%s is not shut" % d)
	if doors and doors.map(func(d: String) -> int: return opened.get(d, 0)).max() < times:
		out.append("moved %s" % opened)
	if doors and doors.all(func(d: String) -> bool: return most.get(d, 0.0) < 20):
		out.append("not open %s" % most)
	if field.room.id != room or field._busy:
		out.append("Jack is taken to another room")
	if field.state.flags[0] or field.state.flags[0x63] or field._led:
		out.append("Jack is not free")
	return ", ".join(out)


## One person and one door, from before he is there until it has shut.
func _pass(p: Array) -> void:
	await open(p[0], (int(p[4]) + 86400 - 40) % 86400)
	var doors := doors_of(p[1])
	var what := "%s door %d %s, %d %s from %02d:%02d" % [p[0], p[1], doors, p[3], "comes" if p[2] else "goes", int(p[4]) / 3600, int(p[4]) / 60 % 60]
	var before := [false, false]                         # was he to be seen in the round before, and is he in this one
	if not await play(LONGEST, doors, func() -> bool:
		before.push_back(seen(p[3]))
		before.pop_front()
		return at(p[1], p[3])):
		tell(what, "never at the door", "")
		return
	var was: bool = before[0]
	opened.clear()
	field.people.sound.notes.clear()
	var ended := await play(1200, doors, func() -> bool: return not at(p[1], p[3]))
	var there := seen(p[3])
	await play(60, doors)
	var out := behind(doors, p[0], 1) if ended else "stays in the door"
	if p[2] and (was or not there):
		out += " he was%s there before, and is%s after" % ["" if was else " not", "" if there else " not"]
	elif not p[2] and seen(p[3]) and not field.people.ones[p[3]].room == field.people.room:
		out += " he has another room and is still seen"
	var due := noises_of(p[1])
	var noises: Array = field.people.sound.notes.filter(func(n: Array) -> bool: return int(n[1]) in due and n[3] == "")
	if not due or not noises:
		out += " the door is not heard, should be %s" % [due]
	tell(what, out, "")
	print("       opened %.0f, heard %s" % [most.values().max() if most else 0.0, noises.map(func(n: Array) -> int: return n[1])])


## Two in a row, Jack in the way, Jack behind them, a door that is locked for him.
func _together(today: Array) -> void:
	var of := today.filter(func(p: Array) -> bool: return p[0] == TOWN and not p[2])
	var p: Array = of[0]
	await open(TOWN, int(p[4]) - 40)
	var doors := doors_of(p[1])
	await play(LONGEST, doors, at.bind(p[1], p[3]))
	var other := field.people._bring(47, 0)
	other.guest = true
	other.room = field.people.room
	other.actor.at = field.people.ones[p[3]].actor.at + Vector3(80, 0, 80)
	other.actor.shown = true
	await play(20, doors)
	field.people.scripts.start(3, p[1], 47)
	var order := [0, 0, 0]                               # rounds the first is in the door, the second, and both
	await play(3000, doors, func() -> bool:
		var a := at(p[1], p[3])
		var b := at(p[1], 47)
		order[2] += int(a and b)
		order[0] += int(a)
		order[1] += int(b)
		return not a and not b)
	await play(60, doors)
	tell("two in a row, the second waits", [order[2] > 0 and order[1] > order[0], behind(doors, TOWN, 2)], [true, ""])
	print("       %d rounds the first, %d the second, %d of them both" % order)

	await open(TOWN, int(p[4]) - 40)
	await play(LONGEST, doors, at.bind(p[1], p[3]))
	var before := field.door_now(p[1])
	var spot := field.ground.at_door(p[1])
	field.jack.at = spot
	await play(1500, doors, func() -> bool: return not at(p[1], p[3]))
	var through := not at(p[1], p[3])
	await play(60, doors)
	tell("Jack in the doorway: the other gets through, Jack stays in the room", [through, behind(doors, TOWN, 1)], [true, ""])
	print("       Jack is %.0f cm from where he stood" % field.jack.at.distance_to(spot))
	tell("the door leads Jack where it did", field.door_now(p[1]), before)

	field.jack.at = spot
	var began := false
	for i in 32:
		field.jack.heading = i * TAU / 32
		field.people.pressed = 0x2000
		field.people.scripts.start(3, p[1], 1)
		if at(p[1], 1):
			began = true
			break
	field.people.pressed = 0
	await play(1500, doors, func() -> bool: return field.room.id != TOWN)
	tell("Jack through the same door right behind", [began, field.room.id], [true, before[2] if before else ""])

	# who has the key goes in although Jack's door says no: his script is his own, Jack's comes from the list of doors
	for q: Array in today:
		if q[2]:
			continue
		await open(q[0], int(q[4]) - 40)
		var now := field.door_now(q[1])
		if now and int(now[1]) == int(q[1]) or not field._doors.any(func(d: Array) -> bool: return int(d[0]) == int(q[1])):
			continue
		doors = doors_of(q[1])
		var there := await play(LONGEST, doors, at.bind(q[1], q[3]))
		await play(1200, doors, func() -> bool: return not at(q[1], q[3]))
		await play(60, doors)
		var after := field.door_now(q[1])
		tell("%s door %d, locked for Jack at %02d:%02d, %d goes through it" % [q[0], q[1], int(q[4]) / 3600, int(q[4]) / 60 % 60, q[3]], [there, behind(doors, q[0], 1), after[1] if after else -1], [true, "", now[1] if now else -1])
		break
