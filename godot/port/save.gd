class_name PortSave
## Saved games: everything the port knows of a game, in a file of its own (JSON with a version number), one for each place.
## What comes back and what the room makes anew is as in the original (Save_Fill, Save_Apply, Field_Begin): flags, variables, clock, party, things, what is noted
## of everybody and whose plan they follow. Where people stand is not kept: their plan says it, from the hour.

const FORMAT := "Radiata Stories, Godot port"  # first line of a file, to know it by
const VERSION := 1  # grows when an old file cannot be read as a new one
const PLACES := 36                 # as many as the original has
const AUTO := 0  # the place of the autosave (auto.gd), beside those 36; nobody can save into it by hand
const BED := 60  # variable: number of the bed or flag he saves at, 0 to 21, for the title in the list
const NONE := -1  # no place at all
const LOCKED := "The file is write-protected or in use."      # it, or its folder; Windows does not tell which
const TRIES := 6                   # so often a file is moved: a virus scanner or a cloud folder holds a new one for a moment
const BETWEEN := 30                # ms from one of them to the next
const UNSURE := "The saved file could not be verified."  # what is in the file is not what was written
const FLEETING := 0x61             # flags 1 to this one are forgotten in loading, as in the original: marks of doors in use (1 to 1f) and knocked at (32 to 47). The scripts that would clear them are gone, so a kept one would leave its door dead

const NEEDED := ["flags", "vars", "clock", "party", "leads", "things", "worn", "records"]  # of PortState: without these it is no saved game
const OF_PEOPLE := ["things", "worn", "marks", "worn_slots", "records", "chosen", "lent"]  # of PortState: person -> a list of its own

const COPY := 0x10000               # person + COPY * n is their nth copy

static var fell_back: Array[int] = []      # places whose file could not be read when they were last asked for, with a backup that can: mend() puts it there
static var folder := "user://saves"  # checks put their own in
static var cards := "user://card"  # saved games of the original: BASLUS-21262-01 and so on, files or folders as on the card


## The person of whom this is a copy; themselves for everybody else, and nobody stays nobody.
static func person(who: int) -> int:
	return who % COPY if who > 0 else who


## In older saved games of the port five people (83, 84, 85, 238, 239) have their things as copies, where nobody looks for them. What such a copy has goes to the person, if they have none of their own.
static func _give_back(state: Dictionary) -> void:
	var all: Dictionary = state.things
	for copy: int in all.keys():
		if copy < COPY or all.get(person(copy), {}):
			continue
		for name: String in ["things", "worn", "marks", "worn_slots", "lies"]:
			var of: Dictionary = state.get(name, {})
			if of.has(copy):
				of[person(copy)] = of[copy]
				of.erase(copy)


## File of this place, 1 to 36, or of the autosave. Below NONE lie the autosaves of earlier games (aside_of): NONE - 1 is the first of them.
static func path_of(place: int) -> String:
	if place < NONE:
		return aside_of(NONE - place)
	if place == AUTO:
		return folder.path_join("autosave.json")
	return folder.path_join("save%02d.json" % place)


# ---- the state of a game as plain values

## Everything of a running game as plain values. Plans of guests of a scene are left out, a scene brings them itself.
static func take(field: PortField) -> Dictionary:
	var people := field.people
	var state := {}
	for name: String in _kept(field.state):
		state[name] = JSON.from_native(field.state.get(name))
	var left := _without_scripts(field)
	state.flags = JSON.from_native(left.flags)
	state.clock_stands = JSON.from_native(left.clock_stands)
	var plans := {}
	for one: PortPeople.One in people.ones.values():
		if not one.guest:
			plans[str(one.id)] = [one.number, one.weight, one.giver, one.clothes]
	return {
		format = FORMAT, version = VERSION, date = Time.get_datetime_string_from_system(false, true), mark = field.save_mark, game = field.game,
		room = field.room.id, at = [field.jack.at.x, field.jack.at.y, field.jack.at.z], heading = field.jack.heading,
		by_bed = PortMenu.at_bed(field), level = level_of(field.state, field.data), music = [people.sound.place_heard(), people.sound.places[2].number],
		state = state, plans = plans, book = JSON.from_native(people._book),
		days = JSON.from_native({last_fight = people.days.last_fight, fight_room = people.days.fight_room, back = people.days.back}),
	}


## Flags and the standing clock as they are once the scripts beside the player are gone, for a saved game holds no script: a lift that is under way, a sand floor that is just sinking. What such a script
## would clear if the room were left is cleared in this copy (its part behind the mark of kind 7), and a clock that it has stopped runs. One cannot save at such a moment in the original.
## Scenes stay out of it: some leave the clock standing for a later one.
static func _without_scripts(field: PortField) -> PortState:
	var x := PortState.new()
	x.flags = field.state.flags.duplicate()
	x.clock_stands = field.state.clock_stands
	var by := field.people.clock_stopper
	if by and by.pc and by.kind != 1:
		x.clock_stands = false
	for r in field.people.scripts.runs:
		if r.kind in [2, 3, 4]:
			for c: Array in PortScripts.closing(r):
				if c[0] == 0x10 and c[2]:
					x.set_flag(int(c[2][0]) & 0xffff, c[1] & 15, int(c[2][0]) >> 16)
	return x


## Marks of the story (flags 3e8 to 42d) between which a scene leaves the clock standing for a later one: from the first until the second is set. 0 = from the beginning. Everywhere else it runs.
const STANDS := [[0, 0x3eb], [0x3ec, 0x3ed], [0x3f4, 0x3f5], [0x3f6, 0x3f7], [0x412, 0x417], [0x3fc, 0x3fd], [0x400, 0x401], [0x404, 0x418], [0x408, 0x42c], [0x41a, 0x41b], [0x425, 0x428]]
## Marks of the sand floors in room 18a while they sink: [first, how many]. Only the scripts of these floors ask for them, and none of those runs when a game is loaded.
const SINKS := [[0x107, 1], [0x109, 1], [0x24c, 19], [0x260, 27]]


## Games saved beside such a script before that was so: a clock that stands where the story leaves it running runs again, and the sand floors sink once more.
static func _set_going(state: Dictionary) -> void:
	var flags: PackedByteArray = state.flags
	if state.get("clock_stands", false) and not STANDS.any(func(m: Array) -> bool: return (m[0] == 0 or flags[m[0]]) and not flags[m[1]]):
		state.clock_stands = false
	for s: Array in SINKS:
		for i: int in s[1]:
			flags[s[0] + i] = 0
	state.flags = flags


## What PortState holds, whatever is added there later.
static func _kept(state: PortState) -> Array:
	return state.get_property_list().filter(func(p: Dictionary) -> bool: return p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE).map(func(p: Dictionary) -> String: return p.name)


## Level of the leader, for the list.
static func level_of(state: PortState, data: String) -> int:
	return int(PortMenu.values_of(state, data, state.leads).record.get("level", 1))


## Into a field that has not entered a room yet. false = the file does not hold what it should; then nothing has been changed, for everything is looked at first.
static func give(field: PortField, d: Dictionary) -> bool:
	var values := _values(d)
	if not values:
		return false
	var state := field.state
	for name: String in values.state:
		state.set(name, values.state[name])
	if state.vars[0] == 0:                               # saved before that number was kept
		state.vars[0] = PortState.draw()
	for i in FLEETING + 1:                               # and flag 0, a scene runs
		state.flags[i] = 0
	var people := field.people
	people._book = values.book
	if values.days:
		people.days.last_fight = values.days.last_fight
		people.days.fight_room = values.days.fight_room
		people.days.back = values.days.back
	for who: String in d.plans:
		var one: PortPeople.One = people.ones.get(int(who))
		var p: Array = d.plans[who]
		if one:
			one.weight = 0
			one.clothes = int(p[3])
			if not one.clothes:                          # a file from when only Jack's armour was noted
				for n: int in state.worn_by(one.id):
					one.clothes = maxi(one.clothes, PortDays.figure_with(field.data, n))
			people.give_plan(one, int(p[0]), int(p[1]))
			one.giver = int(p[2])
			if int(p[0]):                                # only who has a plan of the day (Field_Begin)
				(people._book.get_or_add(one.id, {}) as Dictionary)[PortPeople.JUST_LOADED] = 1
	PortWornDeeds.call_her(people)
	people.begin_day()
	return true


## Is it a saved game at all, with everything in it that is needed, and each thing of the kind it should be?
static func sound(d: Dictionary) -> bool:
	return not _values(d).is_empty()


## The kept values of a saved game, ready to be set: {state, book, days}. {} = the file is not one, or something in it is damaged: a wrong kind, flags or variables
## that are too few or too many, a plan without its four numbers or of nobody, no room, music without its number. What a later version of the port added may be missing; it begins as in a new game.
static func _values(d: Dictionary) -> Dictionary:
	if not (d.get("format") == FORMAT and _number(d.get("version")) and d.version <= VERSION and d.get("room") is String and d.room and d.get("date", "") is String and _number(d.get("heading"))
			and d.get("at") is Array and d.at.size() == 3 and d.at.all(_number) and d.get("state") is Dictionary and d.get("plans") is Dictionary and d.has("book")
			and _number(d.get("level", 1)) and _number(d.get("bed", 0))):           # these two only the list shows
		return {}
	var state := {}
	var like := PortState.new()                          # what kind each value is
	for name: String in _kept(like):
		if d.state.has(name):
			var x: Variant = JSON.to_native(d.state[name])
			if typeof(x) != typeof(like.get(name)):
				return {}
			state[name] = x
		elif name in NEEDED:
			return {}
	if state.flags.size() != like.flags.size() or state.vars.size() != like.vars.size() or not state.party.all(_two) or not _two(state.get("after", [0, 0])):
		return {}
	for name: String in OF_PEOPLE:
		if not _of_people(state.get(name, {})):
			return {}
	# Old marks are booleans. New marks and wear positions contain occurrence numbers.
	for key: String in ["worn_slots", "marks"]:
		for items: Dictionary in state.get(key, {}).values():
			for slots: Variant in items.values():
				if key == "marks" and slots is bool:
					continue
				if not slots is Array or not slots.all(func(i: Variant) -> bool: return i is int and i >= 0 and i < PortBag.PLACES + PortBag.IMPORTANT):
					return {}
	if not state.get("lies", {}).values().all(func(x: Variant) -> bool: return x is Array):
		return {}
	for one: Array in state.party:                       # each joins anew, on the first free place: loading closes a gap (Save_Apply)
		one.resize(2)
	_give_back(state)
	_set_going(state)
	var music: Variant = d.get("music", [-1, 0])         # which place of the sound plays, and which piece
	if not (music is Array and music.size() >= 2 and music.slice(0, 2).all(_number)):
		return {}
	for who: Variant in d.plans:
		if str(who) != str(int(str(who))):               # no number, or one written in another way: it might be the second plan of the same person
			return {}
		var p: Variant = d.plans[who]
		if not (p is Array and p.size() >= 4 and p.slice(0, 4).all(_number)):
			return {}
	var book: Variant = JSON.to_native(d.book)
	if not (book is Dictionary and _of_people(book)):
		return {}
	var days := {}
	if d.has("days"):                                    # not in the first files
		var x: Variant = JSON.to_native(d.days)
		if not (x is Dictionary and _number(x.get("last_fight", 0)) and _number(x.get("fight_room", 0)) and _number(x.get("back", -1))):
			return {}
		days = {last_fight = int(x.get("last_fight", 0)), fight_room = int(x.get("fight_room", 0)), back = int(x.get("back", -1))}      # older files hold notes of creatures as well: those go with the figures, and are passed over
	return {state = state, book = book, days = days}


## A number: JSON makes every one a float, in a game that has not been through a file they are still whole.
static func _number(x: Variant) -> bool:
	return x is float or x is int


## Two numbers at least: somebody of the party with whether they must stay, a scene with its script.
static func _two(x: Variant) -> bool:
	return x is Array and x.size() >= 2 and (_number(x[0]) or x[0] is bool) and (_number(x[1]) or x[1] is bool)


## Something noted of people: number of the person -> a list of its own.
static func _of_people(x: Dictionary) -> bool:
	return x.keys().all(_number) and x.values().all(func(y: Variant) -> bool: return y is Dictionary)


# ---- files

## Written beside the old one first, read again, and only then put in its place; the one before stays as .old, if it can be read. A damaged one never takes the place of the
## last good one: it is laid aside as .damaged. "" = done, else what went wrong.
static func write(place: int, d: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(folder)
	var path := path_of(place)
	var fresh := path + ".new"
	if not _settle(path):
		return LOCKED
	var told := _set_aside(d) if place == AUTO else ""   # the last one of another game first: if that fails it is not written over
	if told:
		return told
	told = put(fresh, JSON.stringify(d, "\t"))
	if told:
		return told
	if not read_file(fresh):
		return UNSURE
	var wrong := OK
	if FileAccess.file_exists(path):
		var aside := path + (".old" if read_file(path) else ".damaged")
		wrong = move(path, aside)
		if wrong:
			return LOCKED
		wrong = move(fresh, path)
		if wrong and not FileAccess.file_exists(path):
			move(aside, path)                            # as it was
	else:
		wrong = move(fresh, path)
	return LOCKED if wrong else ""


## Before a place is written: a new file that a stopped program has left there whole is put in its place, for what is written now begins in that very file. false = not possible at the moment, or
## another program holds the saved game so that nobody can tell whether it is damaged: then nothing may be written.
static func _settle(path: String) -> bool:
	if not _opens(path):
		return false
	if read_file(path) or _is_later(path) or not read_file(path + ".new"):
		return true
	if FileAccess.file_exists(path) and move(path, path + ".damaged"):
		return false
	return move(path + ".new", path) == OK


## Can this file be read just now? One that is not there counts as well.
static func _opens(path: String) -> bool:
	for n in TRIES:
		if n:
			OS.delay_msec(BETWEEN)
		if not FileAccess.file_exists(path) or FileAccess.open(path, FileAccess.READ):
			return true
	return false


## Moves a file, over one that is there, also a write-protected one: whoever copies his saved games from a disc or a backup gets such files. It is tried again for a moment while somebody else holds it.
static func move(from: String, to: String) -> Error:
	for n in TRIES:
		if n:
			OS.delay_msec(BETWEEN)
		if not FileAccess.file_exists(from):
			break
		if FileAccess.file_exists(to):
			FileAccess.set_read_only_attribute(to, false)
		if DirAccess.rename_absolute(from, to) == OK:
			return OK
	return FAILED


## Which game a saved one belongs to: noted when it began. Those from before that was so belong to the saved game they were played from, so its autosave and what is loaded from it are one.
static func game_of(d: Dictionary) -> String:
	var own := str(d.get("game", ""))
	return own if own else "from " + mark_of(d)


## The autosave has one place for all games. Before another game (d) writes there, the last one of the game before is copied beside it, autosave-1.json and so on: a player who never saved by hand
## has nothing else. Nothing of that is ever deleted; a copy only gives way to a later one of the same game with at least as much time played. "" = done or not needed, else what went wrong.
static func _set_aside(d: Dictionary) -> String:
	var path := path_of(AUTO)
	var n := 1
	for end: String in ["", ".new", ".old"]:             # this version cannot read it, but the one that wrote it can; the latest of them, also if that version was stopped while it saved
		if _is_later(path + end):
			while FileAccess.file_exists(aside_of(n)):
				n += 1
			if move(path + end, aside_of(n)):
				return LOCKED
			break
	var was := read_file(path)
	if not was:
		was = read_file(_beside(path))
	if not was or game_of(was) == game_of(d):
		return ""
	n = 1
	while FileAccess.file_exists(aside_of(n)):
		var there := read_file(aside_of(n))
		if there and game_of(there) == game_of(was) and int(JSON.to_native(there.state.get("rounds", "i:0"))) <= int(JSON.to_native(was.state.get("rounds", "i:0"))):
			break
		n += 1
	var fresh := aside_of(n) + ".new"
	var told := put(fresh, JSON.stringify(was, "\t"))
	if told:
		return told
	return LOCKED if move(fresh, aside_of(n)) else ""


## File of the nth autosave that was set aside, from 1 on.
static func aside_of(n: int) -> String:
	return folder.path_join("autosave-%d.json" % n)


## The places of the autosaves of earlier games, as path_of() takes them, in the order of their numbers. They can be loaded and are never written by hand.
static func earlier() -> Array[int]:
	var out: Array[int] = []
	for f in DirAccess.get_files_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray():
		var n := f.trim_prefix("autosave-").trim_suffix(".json")
		if f.begins_with("autosave-") and f.ends_with(".json") and n.is_valid_int() and int(n) > 0:
			out.append(NONE - int(n))
	out.sort()
	out.reverse()
	return out


## What stands in for a file that is damaged or gone, "" = nothing: the new one if the program was stopped before that was in its place, else the one before it. A whole new one is always the later of
## the two, whatever their dates say: the clock may have been set back.
static func _beside(path: String) -> String:
	for end: String in [".new", ".old"]:
		if read_file(path + end):
			return path + end
	return ""


## Puts the backup in the place of every file that read() could not use: the damaged one is laid aside as .damaged, the backup itself stays. What the player should know, a line for each.
## A new file that only had to be put in its place is put there; nothing is lost then, and nothing told.
static func mend() -> PackedStringArray:
	var out := PackedStringArray()
	for place in fell_back:
		var path := path_of(place)
		var from := _beside(path)
		var d := read_file(from)
		if not d or not _opens(path) or read_file(path) or newer(place):      # held by another program, or written anew since
			continue
		var unfinished := from.ends_with(".new")
		if not unfinished and put(path + ".new", FileAccess.get_file_as_string(from)):
			continue                                         # no room: the backup is read where it lies
		var gone := not FileAccess.file_exists(path)
		if not gone and move(path, path + ".damaged"):
			continue
		if move(path + ".new", path) == OK and not (unfinished and gone):
			out.append("%s was damaged and has been\nreplaced by its backup (%s)." % ["The autosave" if place == AUTO else "Save No. %d" % place, str(d.get("date", "")).left(16)])
	fell_back.clear()
	return out


## Writes a file whole or not at all: what was written is compared with what is in the file, for Godot reports neither a full disk nor another program (a second game) that writes into the same
## file. What did not succeed is taken away again. "" = done, else what went wrong, for the player.
static func put(path: String, text: String) -> String:
	if FileAccess.file_exists(path):
		FileAccess.set_read_only_attribute(path, false)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return LOCKED
	file.store_string(text)
	file.close()
	if FileAccess.get_file_as_string(path) == text:
		return ""
	DirAccess.remove_absolute(path)
	var dir := DirAccess.open(path.get_base_dir())
	return why_not(text.to_utf8_buffer().size(), dir.get_space_left() if dir else -1)


## Why a file of so many bytes is not as it was written, with so many free bytes on the disk; below 0 = nobody knows how many.
static func why_not(size: int, free: int) -> String:
	return "The disk is full." if free >= 0 and free < size else UNSURE


## {} = there is none, or it is damaged. Whether it begins anew is no part of a file: again.gd notes there what the player has just answered.
static func read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	json.data.erase("anew")
	return json.data if sound(json.data) else {}


## Is the file of this place whole, but from a later version of the port, which this one cannot read?
static func newer(place: int) -> bool:
	return _is_later(path_of(place))


## The same of any file.
static func _is_later(path: String) -> bool:
	var json := JSON.new()
	if not FileAccess.file_exists(path) or json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return false
	return json.data.get("format") == FORMAT and _number(json.data.get("version")) and json.data.version > VERSION


## The game at this place; if its file is damaged or was lost while saving, the one before it.
static func read(place: int) -> Dictionary:
	if place == AUTO:
		PortAuto.finish()
	var d := read_file(path_of(place))
	if not d:
		d = read_file(_beside(path_of(place)))
		if d and not place in fell_back and not newer(place):
			fell_back.append(place)
	return d


## Is there a game in this place, or the one before it?
static func used(place: int) -> bool:
	if place == AUTO:
		PortAuto.finish()
	return FileAccess.file_exists(path_of(place)) or FileAccess.file_exists(path_of(place) + ".old") or not read_file(path_of(place) + ".new").is_empty()


## What the list shows of it.
static func head(d: Dictionary) -> Dictionary:
	var party: Variant = JSON.to_native(d.state.get("party"))
	var h := {room = d.room, date = d.get("date", ""), clock = int(JSON.to_native(d.state.get("clock"))), rounds = int(JSON.to_native(d.state.rounds)) if d.state.has("rounds") else 0, level = int(d.get("level", 1)),
			finished = PortAgain.finished(d), party = party.map(func(p: Array) -> int: return p[0]) if party is Array else []}
	if d.has("bed"):
		h.bed = int(d.bed)
	if PortWornDeeds.SHE in h.party:                     # her name in this game, whatever it is in the one that is played (PortWornDeeds.call_her)
		var hers: Variant = JSON.to_native(d.state.records).get(PortWornDeeds.SHE)
		h.her = str(hers.get("name", PortWornDeeds.LOOKS[1][0])) if hers is Dictionary else PortWornDeeds.LOOKS[1][0]
	return h


## The title of a saved game in the list, from its head: the bed or flag it was made at (SaveList_WriteLine), else the room.
static func name_of(h: Dictionary, data: String) -> String:
	var bed: String = PortPage.said(data, "beds", h.bed, "") if h.has("bed") else ""
	return bed if bed else PortPage.said(data, "rooms", h.room, "Room " + h.room)


## A mark for a game that is being written now, by which it is found again in the list (saved value +510; Save_NoteInList takes the checksum).
static func new_mark() -> String:
	return "%s %d" % [Time.get_datetime_string_from_system(false, true), randi()]


## The mark of a saved game; those from before it was kept have their date.
static func mark_of(d: Dictionary) -> String:
	return str(d.get("mark", d.get("date", "")))


## The place that still holds the game which is being played, so that saving does not begin on another one; else the one saved last (SavePage_FillLines).
static func place_for(field: PortField) -> int:
	if field.save_mark:
		for i in range(1, PLACES + 1):
			if used(i):
				var d := read(i)
				if d and mark_of(d) == field.save_mark:
					return i
	return newest(true)


## Where the list for loading begins in a running game: at the game he plays from, as in the original (SavePage_FillLines 003ad110). An autosave keeps the mark of the player's own game it comes
## from, so that one goes first; a game he never saved is found by its autosave, also by one that was set aside for another game. Else the newest.
static func plays_from(field: PortField) -> int:
	if field.save_mark:
		for i in range(1, PLACES + 1):
			if used(i) and mark_of(read(i)) == field.save_mark:
				return i
	for i: int in [AUTO] + earlier():
		var d := read(i) if used(i) else {}
		if d and field.game and game_of(d) == field.game:
			return i
	return newest()


## The place saved last, the autosave among them unless only those of the player count; NONE = there is none. In the same second the player's own goes first.
static func newest(own_only := false) -> int:
	var best := NONE
	var when := ""
	for i in range(1 if own_only else AUTO, PLACES + 1):
		if used(i):
			var d := read(i)
			if d and str(d.get("date", "")) >= when:
				when = d.get("date", "")
				best = i
	return best


## What the player reads when a game that could be read does not begin: the original's words, and what is wrong with the room if it is that.
static func not_loaded(d: Dictionary, data: String) -> String:
	return (PortPage.said(data, "save", 22, "Load failed.") + "\n" + PortKnown.room_fault(data, str(d.get("room", "")))).strip_edges()


## A new field that goes on with this game, in place of the old one. null = it could not be loaded; then nothing has changed.
static func go_on(parent: Node, d: Dictionary, data: String, mods: Mods, old: PortField = null) -> PortField:
	if not sound(d) or PortKnown.room_fault(data, d.room):
		return null
	var field := PortField.new()
	field.fights = old.fights if old else true
	var anew: bool = d.get("anew", false)                # a finished game begins again, strong from the start
	if not anew:
		field.saved = d
		field.game = game_of(d)
		field.save_mark = mark_of(d)
	parent.add_child(field)
	if not field.start(data, mods, PortTitle.FIRST_ROOM if anew else d.room, 1 if anew else 0):
		field.queue_free()
		if old:
			old.people.is_the_game()
		return null
	if anew:
		field.new_game(d)
	if old:
		old.queue_free()
	return field
