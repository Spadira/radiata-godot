extends SceneTree
## Saving and loading everywhere: does every door open after loading as it did before, and is everybody still there?
## In each room that has doors, with states of the story in turn: he comes in, the game is saved as soon as the player could do it (every other time a while later, when others are at
## doors), then he goes to the door. The saved game is loaded and he goes to the same door: the same has to happen. Behind the door it is saved in the first moment he is free, and loaded again.
## What differs is tried twice more from the same saved game, since people walk about by chance; only what differs each time is told.
## Run: --headless --fixed-fps 60 -s port/reload_check.gd -- FROM TO [say]   (numbers in the list of rooms, 0 to 751) or -- ROOM .. ; "say" writes down every door.

const FREE := 600                  # rounds until the player has to have him
const TRIES := 260                 # rounds at a door
const FIGHTS := 5                  # so many fights on the way to one door
const AWAY := 500.0                # so far from the door he has been put somewhere else
const STAYS := 30                  # rounds after loading, then all have to be there

var data := ""                     # folder of the exported data
var mods: Mods
var f: PortField                   # the game that runs
var states: Array = []             # files of the robot of the story
var says := false
var wrong := 0
var count := {}                    # what happened -> how often
var dice := RandomNumberGenerator.new()


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Every room with doors, those from FROM to TO, or those named; each with one of the saved states of data/hunt.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://reload_settings.json"
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	var hunt := data.path_join("hunt")
	for name in DirAccess.get_files_at(hunt) if DirAccess.dir_exists_absolute(hunt) else PackedStringArray():
		var path := hunt.path_join(name)
		var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if saved is Dictionary and saved.get("playing", []) == []:
			states.append(path)
	if states.is_empty():
		_wrong("no idle story states in " + hunt)
		quit(1)
		return
	var args := Array(OS.get_cmdline_user_args())
	says = "say" in args
	args.erase("say")
	var rooms := []
	for id in DirAccess.get_directories_at(data.path_join("rooms")):
		var path := data.path_join("rooms/%s/walk.json" % id)
		if FileAccess.file_exists(path) and (JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary).get("doors", []):
			rooms.append(id)
	rooms.sort_custom(func(a: String, b: String) -> bool: return a.hex_to_int() < b.hex_to_int())
	var from := 0
	if args.size() == 2 and args[1].is_valid_int() and args[0].is_valid_int():
		from = int(args[0])
		rooms = rooms.slice(from, int(args[1]))
	elif args:
		rooms = args
	for i in rooms.size():
		await _room(rooms[i], from + i)
	print("%d rooms; %s" % [rooms.size(), count])
	if not count.get("doors", 0):
		_wrong("no door was tried")
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One round after the other; the engine gets a frame now and then for what it has to clear away.
func _rounds(n: int) -> void:
	PortHuntWatch.bound("reload_check")
	for i in n:
		f._physics_process(1 / 60.0)
		if f._busy or f.people.leaving or i % 30 == 29:  # on the way through a door the picture has to go on
			await process_frame


## This saved game in place of the one that runs. false = it cannot be loaded.
func _load(d: Dictionary) -> bool:
	var old := f if is_instance_valid(f) else null
	var next := PortSave.go_on(root, JSON.parse_string(JSON.stringify(d)), data, mods, old)
	if not next:
		return false
	f = next
	f.set_physics_process(false)
	f.set_meta("pages", true)
	await process_frame
	return true


## Until the player has him; talk and pages are read. false = he does not get him.
func _free() -> bool:
	for i in FREE:
		if f.may_open_menu():
			return true
		if f.page:
			f.page.close(null)
			await process_frame
		if f.people.message.up and i % 6 == 0:
			f.press_talk()
		await _rounds(1)
	return false


## Those who are in the room, without what somebody has with him: it goes where he goes.
func _there() -> Array:
	return f.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null and o.id != 1 and not o.owner).map(func(o: PortPeople.One) -> int: return o.id)


## To the door; when a creature that walks about there catches him first, the fight counts as won here and he goes once more.
func _door(n: int) -> String:
	var how := ""
	for i in FIGHTS:
		how = await _to_door(n)
		if how != "fight" or not await _free():
			break
	return how


## He is put before the door and lets himself be taken in; after a while he presses the button.
func _to_door(n: int) -> String:
	var at := f.ground.at_door(n)
	if not at.is_finite():
		return "no place"
	var room := f.room.id
	f.jack.enter(f.ground, at, 0.0)
	f._left_door = true                                  # as if he had walked up to it
	for i in TRIES:
		await _rounds(1)
		if f.room.id != room:
			return "to " + f.room.id
		if f.page:
			f.page.close(null)
			await process_frame
			return "page"
		if f.fight or f.people.days.fighting or not (f._busy or f._led or f.people.leaving) and f.jack.at.distance_to(at) > AWAY:
			return "fight"                                   # one that counted as won at once has put him to the way in
		if f.people.message.up:
			return "talk"
		if f.state.flags[0]:
			return "scene"
		if i in [60, 120, 180]:
			f.press_talk()
		if i == TRIES - 1 and (f._busy or f._led or f.people.leaving):
			return "on the way"
	return "nothing"


## The same, with what the state of the game says about the door, for a line of the report.
func _marks() -> String:
	var on := []
	for i in range(1, 0x64):
		if f.state.flags[i]:
			on.append("%x" % i)
	return "flags %s, led %s, busy %s, dark %.1f" % [on, f._led, f._busy, f.people.dark]


## One room, entered in a saved state at another hour of the day; saved and loaded there for each of its doors. n: chooses state, hour and chance.
func _room(id: String, n: int) -> void:
	dice.seed = n
	seed(n)
	var d := {}
	for i in states.size():                              # a few of them cannot be read any more
		d = PortHuntWatch.of_robot(states[(n * 7 + i) % states.size()], data)
		if d:
			break
	if not await _load(d):
		_wrong("room %s: state %d cannot be loaded" % [id, n % states.size()])
		return
	f.state.clock = f.state.clock / PortState.DAY * PortState.DAY + (8 + n * 5 % 13) * PortState.HOUR
	var numbers := {}
	for x: Array in JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id)))["doors"]:
		numbers[int(x[0])] = true
	for door: int in numbers:
		f.fights = false
		if not f.enter(id, 1):
			count["no scenery"] = count.get("no scenery", 0) + 1
			return
		if not await _free() or f.room.id != id:
			count["not free"] = count.get("not free", 0) + 1
			if says:
				print("room %s: not free: %s" % [id, _marks()])
			await _load(d)
			continue
		if n % 2:                                        # until somebody else is at a door, else some time
			for i in 900:
				if i > 300 and f.may_open_menu() or f.may_open_menu() and range(1, PortSave.FLEETING).any(func(k: int) -> bool: return f.state.flags[k] != 0):
					break
				await _rounds(1)
			if not await _free() or f.room.id != id:
				await _load(d)
				continue
		await _one(id, door)


## Saved, on to the door; loaded, to the same door; behind it saved and loaded once more.
func _one(id: String, door: int) -> void:
	count["doors"] = count.get("doors", 0) + 1
	var kept := PortSave.take(f)
	var marks := _marks()
	var before := _there()
	var guests := before.filter(func(who: int) -> bool: return f.people.ones[who].guest or not f.people.ones[who].number)
	var live := await _door(door)
	var stay := []                                       # guests of a scene who are still there for one who has left the room and comes back
	if guests and f.enter(id, 1) and await _free():
		stay = guests.filter(func(who: int) -> bool: return who in _there())
	var again := ""
	var gone := []
	for turn in 3:
		if not await _load(kept):
			_wrong("room %s: the saved game cannot be loaded" % id)
			return
		if not await _free():
			again = "never free"
			if turn == 2:
				_wrong("room %s: after loading the player never gets him: %s; saved with %s" % [id, _marks(), marks])
			continue
		await _rounds(STAYS)
		var here := _there()
		gone = before.filter(func(who: int) -> bool: return not who in here)
		if gone and turn < 2:
			var was := gone
			if not await _load(kept):
				return
			await _free()
			gone = was.filter(func(who: int) -> bool: return not who in _there())
		again = await _door(door)
		if again == live:
			break
		if turn == 0 or turn == 1:                       # by chance the first time?
			f.enter(id, 1)
			if await _free():
				var other := await _door(door)
				if other == again:
					live = other
					break
	if says or again != live:
		print("room %s door %d: %s, after loading %s; saved with %s" % [id, door, live, again, marks])
	if gone and guests:
		count["guests of a scene are gone"] = count.get("guests of a scene are gone", 0) + 1
		if says:
			print("room %s: guests gone after loading %s, there for one who comes back %s" % [id, gone.filter(func(who: int) -> bool: return who in guests), stay])
	gone = gone.filter(func(who: int) -> bool: return who in stay or not who in guests and (not f.people.ones.has(who) or f.people.ones[who].room == id.hex_to_int()))      # others have gone on to the next room
	if gone:
		_wrong("room %s: missing after loading: %s" % [id, gone.map(func(who: int) -> String: return "%d#%d" % [who & 0xffff, who >> 16] + (": room %x, plan %d, part %d" % [f.people.ones[who].room, f.people.ones[who].number, f.people.ones[who].kind] if f.people.ones.has(who) else ", not known"))])
	if again != live:
		_wrong("room %s door %d: %s, after loading %s; now %s" % [id, door, live, again, _marks()])
	count[again.get_slice(" ", 0)] = count.get(again.get_slice(" ", 0), 0) + 1
	if again.begins_with("to "):
		await _behind(id)


## Behind the door: saved and loaded in the first moment, and back through the door that leads there.
func _behind(from: String) -> void:
	if not await _free():
		count["not free behind"] = count.get("not free behind", 0) + 1
		return
	var room := f.room.id
	var back := f._doors.filter(func(d: Array) -> bool: return d[2] == from)
	var kept := PortSave.take(f)
	var marks := _marks()
	if not await _load(kept):
		_wrong("room %s, behind %s: the saved game cannot be loaded" % [room, from])
		return
	if not await _free():
		_wrong("room %s, behind %s: after loading the player never gets him: %s; saved with %s" % [room, from, _marks(), marks])
		return
	if f.room.id != room:
		_wrong("room %s, behind %s: after loading he is in %s" % [room, from, f.room.id])
		return
	if not back:
		return
	var n := int(back[0][0])
	var how := await _door(n)
	if how != "to " + from:                              # is it so without loading?
		f.enter(room, 1)
		await _free()
		var other := await _door(n)
		if other != how and other == "to " + from:
			_wrong("room %s door %d back to %s: %s after loading, else %s; saved with %s" % [room, n, from, how, other, marks])
	count["back"] = count.get("back", 0) + 1


## A line that counts as wrong.
func _wrong(what: String) -> void:
	wrong += 1
	print("WRONG  ", what)
