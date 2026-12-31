extends SceneTree
## What reading people ahead costs and spares: -s port/ahead_near_check.gd [-- wide] [ROOMS] [SECONDS]; or -- stand MINUTES [wide]: he only stands in a3 (fast), and the memory is told.
## Goes through ROOMS doors (30), stays SECONDS (12) in every room, at the pace of the game, from 7 in the morning on, when most people change their place. Tells the memory, how much was read, the longest round
## and the longest picture, for doors and for all other rounds. Then into COMES rooms (40) a few seconds before somebody comes there, as the plans of the day say: how long the round in which he comes
## takes, and whether his figure and movements had been read. Seconds before: 1, 4 and 12 in turn.
## wide = the way it was before: everybody in the realm whose part of the day ends is read (1023). Without it nobody may come in unread, and no more may be held than the rooms and their neighbours need.

const DOOR := 45                   # rounds after a room was made that belong to the door
const COMES := 40                  # people waited for
const HELD := 90                   # sets of movements: with wide 150 are reached

var wrong := 0
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data


## Reads everybody whose part of the day is about to end, wherever he goes.
class Wide extends PortAhead:
	## Nobody is left out.
	func _comes_near(_field: PortField, _one: PortPeople.One) -> bool:
		return true


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## The whole walk.
func _go() -> void:
	await process_frame
	var asked := OS.get_cmdline_user_args()
	var numbers := Array(asked).filter(func(a: String) -> bool: return a.is_valid_int())
	var rooms := int(numbers[0]) if numbers else 30
	var seconds := int(numbers[1]) if numbers.size() > 1 else 12
	seed(4)
	if "stand" in asked:
		await _stand("wide" in asked, rooms)
		print("ahead_near_check: %d WRONG" % wrong)
		OS.kill(OS.get_process_id())
		return
	_plans()
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, Mods.new("", false), "a3", 1)
	field.hand_out()
	field.fights = false
	field.state.clock = 40 * PortState.DAY + 7 * PortState.HOUR
	field.people.begin_day()
	if "wide" in asked:
		field._ahead = Wide.new()
	for i in 60:                                         # the long pause for the plans is over, and the first room is there
		await process_frame
	var been := {"a3": 1}
	var longest := {door = 0, comes = 0, other = 0}
	var slow: Array[int] = []                            # rounds above 8 ms that belong to no door
	var picture := {door = 0, comes = 0, other = 0}
	var came := 0
	var unread := []
	var next := Time.get_ticks_usec()
	for r in rooms:
		var since := 0
		for i in seconds * 60:
			field.people.wild.calm = 60
			var there := {}
			for one: PortPeople.One in field.people.ones.values():
				if one.actor:
					there[one.id] = true
			var had := PortMoves._read.duplicate()
			had.merge(PortMoves._trees)
			had.merge(PortMoves._tasks)
			had.merge(PortStock._bodies)
			had.merge(PortStock._tasks)
			var from := Time.get_ticks_usec()
			field._physics_process(1.0 / 60)
			var took := Time.get_ticks_usec() - from
			since += 1
			var kind := "door" if since < DOOR else "other"
			for one: PortPeople.One in field.people.ones.values():
				if one.actor and not there.has(one.id) and since >= DOOR and one.id <= PortPeople.PEOPLE and one.plan:
					kind = "comes"
					came += 1
					var file := PortPeople.figure_of(data, one.id, maxi(one.clothes, 1))
					if file and not had.keys().any(func(k: Variant) -> bool: return str(k).contains(file)):
						unread.append([field.room.id, one.id, file])
			longest[kind] = maxi(longest[kind], took)
			if kind != "door" and took > 8000:
				slow.append(took / 1000)
			from = Time.get_ticks_usec()
			await process_frame
			picture[kind] = maxi(picture[kind], Time.get_ticks_usec() - from + took)
			next = maxi(next + 16667, Time.get_ticks_usec() - 50000)
			var rest := next - Time.get_ticks_usec()
			if rest > 0:
				OS.delay_usec(rest)
		if r % 5 == 4 or r == 0:
			print("  room %d, %s: %.1f MB, sets %d, trees %d, bodies %d, tasks %d" % [r + 1, field.room.id, Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6, PortMoves._read.size(), PortMoves._trees.size(), PortStock._bodies.size(), PortStock._tasks.size() + PortMoves._tasks.size()])
		var doors: Array = field._doors.filter(func(d: Array) -> bool: return d[2] and FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % d[2])))
		doors.shuffle()
		doors.sort_custom(func(a: Array, b: Array) -> bool: return been.get(a[2], 0) < been.get(b[2], 0))
		if doors:
			been[doors[0][2]] = been.get(doors[0][2], 0) + 1
			field._next = [doors[0][2], int(doors[0][3])]
			for i in 60:                                       # as while he walks up to the door
				field._physics_process(1.0 / 60)
				field._next = [doors[0][2], int(doors[0][3])]
				await process_frame
				OS.delay_msec(12)
			field.enter(doors[0][2], int(doors[0][3]))
			next = Time.get_ticks_usec()
	var held := PortMoves._read.size()
	await _comers("wide" in asked)
	print("  %d different rooms; %d people came in; longest round, ms: %s; longest picture, ms: %s; rounds above 8 ms: %s" % [been.size(), came, longest.values().map(func(x: int) -> int: return x / 1000),
			picture.values().map(func(x: int) -> int: return x / 1000), slow])
	print("       on the walk %d came unread: %s" % [unread.size(), unread.slice(0, 8)])
	_say(held <= HELD, "%d sets of movements were held at the end of the walk" % held)
	print("ahead_near_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Stands in a3 that many minutes of the player, from 7 o'clock on.
func _stand(wide: bool, minutes: int) -> void:
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, Mods.new("", false), "a3", 1)
	field.hand_out()
	field.fights = false
	field.state.clock = 40 * PortState.DAY + 7 * PortState.HOUR
	field.people.begin_day()
	if wide:
		field._ahead = Wide.new()
	for minute in minutes + 1:
		if minute in [0, 1, 5, 10, 15] or minute == minutes:
			print("  a3 after %d minutes: %.1f MB, sets %d, bodies %d" % [minute, Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6, PortMoves._read.size(), PortStock._bodies.size()])
		for i in 3600:
			field.people.wild.calm = 60
			field._physics_process(1.0 / 60)
			await process_frame
	_say(PortMoves._read.size() <= HELD, "%d sets of movements are held" % PortMoves._read.size())


## Into the rooms where somebody is due, and what the round costs in which he is there.
func _comers(wide: bool) -> void:
	var due := _arrivals.filter(func(a: Array) -> bool: return a[2] >= 7 * PortState.HOUR and FileAccess.file_exists(data.path_join("rooms/%x/walk.json" % a[0])))
	var field: PortField
	var took_all := []                                  # [ms, room, person, seconds before, still being read]
	var late := []
	var came := 0
	for n in COMES:
		var a: Array = due[n * due.size() / COMES]
		var before: int = [1, 4, 12][n % 3]                # seconds of the player, each a minute of the game
		if field:
			field.free()
		PortStock.clear()                                  # nobody is remembered from the time before
		PortStock.over = false
		PortMoves._read.clear()
		PortMoves._trees.clear()
		field = PortField.new()
		root.add_child(field)
		field.set_physics_process(false)
		var here := "%x" % a[0]
		var doors: Array = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % here))).get("doors", []).filter(func(d: Array) -> bool: return d[2] and d[2] != here and FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % d[2])))
		field.start(data, Mods.new("", false), doors[0][2] if doors else "3e7" if a[0] == 0xa3 else "a3", 1)
		field.hand_out()
		field.fights = false
		if wide:
			field._ahead = Wide.new()
		field.state.clock = 40 * PortState.DAY + a[2] - (before + 6) * PortPeople.MINUTE
		field.people.begin_day()
		for i in (before + 9) * 60 + 60:
			if i >= 5 * 60 and i < 6 * 60:                   # he walks up to the door
				field._next = [here, 1]
			if i == 6 * 60:                                  # six seconds next door, or if it has no door somewhere else, before
				field.enter(here, 1)
			field.people.wild.calm = 60
			var one: PortPeople.One = field.people.ones[a[1]]
			var there := one.actor != null
			var file := PortPeople.figure_of(data, a[1], maxi(one.clothes, 1))
			var had := PortMoves._read.keys() + PortMoves._trees.keys() + PortMoves._tasks.keys() + PortStock._bodies.keys() + PortStock._tasks.keys()
			var busy: bool = PortMoves._tasks.has(file) or PortStock._tasks.keys().any(func(k: Variant) -> bool: return str(k).contains(file))
			var from := Time.get_ticks_usec()
			field._physics_process(1.0 / 60)
			var took := Time.get_ticks_usec() - from
			if i > 6 * 60 and one.actor and not there:
				came += 1
				took_all.append([took / 1000, "%x" % a[0], a[1], before, busy])
				if file and not had.any(func(k: Variant) -> bool: return str(k).contains(file)):
					late.append(["%x" % a[0], a[1], before])
				break
			await process_frame
			OS.delay_usec(maxi(16000 - took, 0))
	field.free()
	took_all.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	print("  somebody waited for %d times, came %d times; the round in which he came, ms: in the middle %d; the longest [ms, room, person, seconds before, still being read]: %s" % [COMES, came, took_all[took_all.size() / 2][0] if took_all else 0, took_all.slice(0, 8)])
	_say(came > COMES / 3 and late.is_empty(), "%d of them had not been read before: [room, person, seconds before] %s" % [late.size(), late.slice(0, 12)])

var _arrivals := []                # [room, person, time of the day]: who comes where, from the plans


## The room of the next part of the day, as read out of the plans, is the one the plan then really gives.
func _plans() -> void:
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.people.show_figures = false
	field.start(data, Mods.new("", false), "a3", 1)
	field.hand_out()
	field.fights = false
	field.state.clock = 40 * PortState.DAY + 6 * PortState.HOUR
	field.people.begin_day()
	var said := {}                                       # person -> [end of his part, the room it says comes then]
	var right := 0
	var bad := []
	for i in 6 * PortState.HOUR / 60:
		field.people.wild.calm = 60
		field._physics_process(1.0 / 60)
		for one: PortPeople.One in field.people.ones.values():
			if not one.plan or one.id > PortPeople.PEOPLE:
				said.erase(one.id)
				continue
			var before: Array = said.get(one.id, [])
			if before and before[0] == one.ends and before[2] == one.plan:
				continue
			if before and before[2] == one.plan and one.room != before[3] and one.room > 0 and one.room != PortPeople.NOWHERE:
				_arrivals.append([one.room, one.id, field.state.second()])
			if before and before[2] == one.plan:             # else a new day or another plan has begun
				if one.room == before[1]:
					right += 1
				else:
					bad.append("%d at %s: %x, not %x" % [one.id, field.state.clock / PortState.HOUR % 24, one.room, before[1]])
			said[one.id] = [one.ends, PortAhead.next_room(one), one.plan, one.room]
	_say(right > 100 and bad.is_empty(), "the next room as read out of the plans was right %d times, wrong %d times %s" % [right, bad.size(), bad.slice(0, 8)])
	field.free()


## One line of the check.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])
