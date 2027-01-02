extends SceneTree
## A new game played by a robot:  -s port/story_check.gd -- LIST SECONDS [SIDE] [FILE]     LIST = docs/scenes.csv of radiata-decomp
## With FILE it goes on where the last run stopped. No voices.
## With RELOAD=1 (and FILE) it saves and loads after every scene, in the first round in which the player could do it: then the whole story is played out of saved games.
## Between two scenes FILE holds a real saved game (PortSave), which the next run loads and compares; while a scene is on, only what the robot notes itself.
## With SAVES=FOLDER every autosave the game makes on the way is kept there, numbered, and list.txt says which scene came next: for story_saves_check.gd.
## With UNTIL=SCENE the run ends as soon as that scene (757.3) is done.
## Between two scenes it does what the list says the next one waits for: into a room, through a door, onto a piece of floor, a word with somebody, a night.

var _given_back := 0                    # where a script gave Jack back to the player
var _shut := 0                      # and how many of them he could not leave by a step
var field: PortField  # the game that runs
var list: Array = []  # scenes: [file, script, how each begins]
var done := {}  # scenes that were played
var began := 0  # ms, since when time counts
var time := 45000  # ms it may take
var rounds := 0  # played in all
var failed := {}                   # ways tried in vain
var slept := 0                      # nights in a row for which the story asks
var visits := 0                    # to the guild
var _kept := ""  # file of the state
var _reload := OS.has_environment("RELOAD")
var _free_in := {}                 # scene and word -> true: the player could open the menu there
var side := 0                      # 1 the humans, 2 the others
var _in_fight := false  # a fight runs
var _fought := 0                   # rounds
var robot := PortLessonRobot.new()  # plays the lessons
var making := 0                    # ms for new rooms

var _saves := OS.get_environment("SAVES")  # folder for the autosaves, "" = none are made
var _saved := 0                     # autosaves kept there so far
var _began_last := ""              # the scene noted last in list.txt


## Starts the run; the work is in _go, because it waits for pictures and rooms.
func _initialize() -> void:
	_go()


## Reads the list of scenes, begins a new game or goes on from FILE, and plays until the time is over, the story stands still or the title comes.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	time = int(args[1]) * 1000 if args.size() > 1 else 45000
	var file := FileAccess.open(args[0], FileAccess.READ)
	var top := file.get_csv_line()
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() == top.size() and row[2] == "scene" and int(row[0]) >= 400 and row[11] == "yes":
			list.append([int(row[0]), int(row[1]), row[5]])
	# Gerald (437) is on the road to Cross. Trying 759.7 first jumps past his trigger in Dysett.
	list.sort_custom(func(a: Array, b: Array) -> bool:
		var job_a: bool = a[0] < 500 and a[0] != 437
		var job_b: bool = b[0] < 500 and b[0] != 437
		return a < b if job_a == job_b else not job_a)
	if _saves:
		DirAccess.make_dir_recursive_absolute(_saves)
		PortSave.folder = _saves                             # never the places of the player
		PortAuto.on = true
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = OS.has_environment("SHOTS")
	field.fights = OS.has_environment("FIGHTS")          # else they count as won at once
	field.set_physics_process(false)
	field.set_process(OS.has_environment("SHOTS"))
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		quit(1)
		return
	began = Time.get_ticks_msec()
	field.people.message.sound = null
	field.ended.connect(func() -> void:
		print("THE END: back at the title")
		time = 0)
	if args.size() > 2:                                  # which way the choice goes, set beforehand
		side = int(args[2])
	field.new_game()
	var place := args[3] if args.size() > 3 else ""
	_kept = place
	if place and (FileAccess.file_exists(place) or FileAccess.file_exists(place + ".old")):
		_load(place)
	while Time.get_ticks_msec() - began < time:
		if not await _play():
			break
		if place:
			_save(place)
			if _reload:
				_load(place)
				await process_frame
				if _rounds(60) or field.state.flags[0]:      # does the next one begin by itself?
					continue
		if done.has(OS.get_environment("UNTIL")):
			print("UNTIL %s: the run ends" % OS.get_environment("UNTIL"))
			break
		if not await _next():
			break
	if _keys:
		print("questions answered by presses, by number of lines: ", _answered)
	print("not moved over: ", field.people.scripts.unknown)
	print("%d places where he was given back, shut in at %d" % [_given_back, _shut])
	print("%d rounds; %.1f s to load, %.1f s for rooms of %.1f s" % [rounds, began / 1000.0, making / 1000.0, (Time.get_ticks_msec() - began) / 1000.0])
	print("party ", field.state.party, "  day %d %s" % [field.state.clock / PortState.DAY, field.state.hour_text()])
	field.free()
	OS.kill(OS.get_process_id())                         # quit() takes half a minute after so many rooms


## One round of the game. If the game has saved by itself in it, the file is kept under a number of its own.
func _step() -> void:
	field._physics_process(1.0 / 60)
	_counts_shut()
	if not _saves:
		return
	var run := field.people.scripts.running(1, -1)
	var now := "%d.%d" % [field.people.scene, run.number] if run else ""
	if now and now != _began_last:
		_note("scene %s in %s" % [now, field.room.id])
	_began_last = now
	if PortAuto._writes >= 0:
		PortAuto.finish()
		_saved += 1
		var file := "%04d.json" % _saved
		var wrong := DirAccess.copy_absolute(PortSave.path_of(PortSave.AUTO), _saves.path_join(file))
		_note("save %s in %s, day %d %s%s" % [file, field.room.id, field.state.clock / PortState.DAY, field.state.hour_text(), ", NOT KEPT: " + error_string(wrong) if wrong else ""])


## One line more in the list of the kept autosaves.
func _note(what: String) -> void:
	var path := _saves.path_join("list.txt")
	var file := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(what)
	file.close()


## playing: the scene that has just begun; it begins again from what is noted here.
func _save(path: String, playing := []) -> void:
	var s := field.state
	var on: Array = []
	for i in s.flags.size():
		if s.flags[i]:
			on.append(i)
	var plans := {}
	for one: PortPeople.One in field.people.ones.values():
		plans[one.id] = [one.number, one.weight]
	var real := {} if playing else PortSave.take(field)
	keep(path, {real = real, playing = playing, flags = on, vars = Array(s.vars), clock = s.clock, party = s.party, pockets = JSON.from_native([s.lies, s.marks, s.worn_slots, s.lent]), things = s.things, worn = s.worn, records = s.records, room = field.room.id, done = done.keys(), back = field.people.days.back, plans = plans})


## Writes what the robot notes: beside the last one first, read again, and only then put in its place. The one before stays as .old, unless it is damaged. false = it could not; the reason is told.
static func keep(path: String, what: Dictionary) -> bool:
	var fresh := path + ".new"
	var file := FileAccess.open(fresh, FileAccess.WRITE)
	var wrong := OK if file else FileAccess.get_open_error()
	if file:
		file.store_string(JSON.stringify(what))
		file.flush()
		wrong = file.get_error()
		file.close()
	if not wrong and _noted(fresh) == null:
		wrong = ERR_FILE_CORRUPT
	if not wrong and _noted(path) != null:
		if FileAccess.file_exists(path + ".old"):
			DirAccess.remove_absolute(path + ".old")
		wrong = DirAccess.rename_absolute(path, path + ".old")
	elif not wrong and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if not wrong:
		wrong = DirAccess.rename_absolute(fresh, path)
	if wrong:
		print("NOT WRITTEN: %s, %s" % [path, error_string(wrong)])
	return not wrong


## What keep() wrote; if that is damaged or missing, the one before it. {} = neither can be read. Which file is damaged is told.
static func kept(path: String) -> Dictionary:
	for file: String in [path, path + ".old"]:
		var all: Variant = _noted(file)
		if all != null:
			if file != path:
				print("%s is read in its place" % file)
			return all
		if FileAccess.file_exists(file):
			print("DAMAGED: %s" % file)
	return {}


## null = the file is missing or damaged.
static func _noted(path: String) -> Variant:
	var json := JSON.new()
	if not FileAccess.file_exists(path) or json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return null
	return json.data


## Takes up what _save wrote: a real saved game between scenes, else the robot's own notes and the beginning of the scene that was running.
func _load(path: String) -> void:
	var was := kept(path)
	if not was:                                          # not from the beginning: that would write over what is left of it
		print("WRONG: nothing can be read of what was noted in %s; the run ends" % path)
		time = 0
		return
	if was.get("real", {}):
		_load_real(was)
		return
	var s := field.state
	field.people.scripts.runs.clear()
	field.people.scene_over()
	s.flags.fill(0)
	for i: float in was.flags:
		s.flags[int(i)] = 1
	s.vars = PackedInt32Array(was.vars)
	s.clock = int(was.clock)
	s.party.clear()
	for p: Array in was.party:
		var member := [int(p[0]), p[1]]
		if p.size() > 2:
			member.append(int(p[2]))
		s.party.append(member)
	s.things.clear()
	var pockets: Array = JSON.to_native(was.pockets) if was.has("pockets") else [{}, {}, {}, {}]
	s.lies = pockets[0]
	s.marks = pockets[1]
	s.worn_slots = pockets[2]
	s.lent = pockets[3]
	for who: String in was.things:
		s.things[int(who)] = {}
		for k: String in was.things[who]:
			s.things[int(who)][int(k)] = int(was.things[who][k])
	if was.has("worn"):
		s.worn = {}
		for who: String in was.worn:
			s.worn[int(who)] = {}
			for k: String in was.worn[who]:
				s.worn[int(who)][int(k)] = int(was.worn[who][k])
	for who: String in was.get("records", {}):
		s.records[int(who)] = was.records[who]
	for x: String in was.done:
		done[x] = true
	field.people.days.new_day()
	field.people.begin_day()
	for who: String in was.get("plans", {}):
		var one: PortPeople.One = field.people.ones.get(int(who))
		if one:
			one.weight = 0
			field.people.give_plan(one, int(was.plans[who][0]), int(was.plans[who][1]))
	field.enter(was.room, 1)
	if was.get("playing", []):
		field.people.play_scene(int(was.playing[0]), int(was.playing[1]), false, 1)      # not as the developers began it, with flags and companions of its own


## The game as the page for saving wrote it, into a new field; what comes out of it once more has to be the same.
func _load_real(was: Dictionary) -> void:
	for x: String in was.done:
		done[x] = true
	var old := field
	var mods := Mods.new(field.data.path_join("../mods"), false)
	field = PortSave.go_on(root, was.real, old.data, mods, old)
	if not field:
		print("WRONG: the saved game cannot be loaded")
		field = old
		return
	_quiet()
	var again: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(field)))
	var other := differences(was.real, again)
	print("SAVED GAME loaded in %s, day %d %s: %s" % [field.room.id, field.state.clock / PortState.DAY, field.state.hour_text(), other if other else "the same"])


## What is another in the second of two saved games: whoever or whatever only one of them has, too.
static func differences(was: Dictionary, again: Dictionary) -> Array:
	var other: Array = []
	for part: String in was.merged(again):
		if part in ["date", "music"]:
			continue
		if not was.has(part) or not again.has(part):
			other.append("%s %s" % [part, "added" if again.has(part) else "removed"])
			continue
		if again[part] == was[part]:
			continue
		if part == "state":
			for name: String in was.state.merged(again.state):
				if not was.state.has(name) or not again.state.has(name):
					other.append("%s %s" % [name, "added" if again.state.has(name) else "removed"])
					continue
				var x: Variant = JSON.to_native(was.state[name])
				var y: Variant = JSON.to_native(again.state[name])
				if x is PackedByteArray or x is PackedInt32Array:
					if typeof(x) != typeof(y):
						other.append("%s changed type" % name)
						continue
					if x.size() != y.size():
						other.append("%s length %d -> %d" % [name, x.size(), y.size()])
				if x is PackedByteArray:
					for i in mini(x.size(), y.size()):
						if x[i] != y[i]:
							other.append("flag %x %d -> %d" % [i, x[i], y[i]])
				elif x is PackedInt32Array:
					for i in mini(x.size(), y.size()):
						if x[i] != y[i]:
							other.append("variable %d %d -> %d" % [i, x[i], y[i]])
				elif x != y:
					other.append("%s %s -> %s" % [name, str(x).left(200), str(y).left(200)])
		elif again[part] is Dictionary and part == "plans":
			for k: String in was.plans.merged(again.plans):
				if again.plans.get(k) != was.plans.get(k):
					other.append("plan of %s %s -> %s" % [k, was.plans.get(k), again.plans.get(k)])
		elif part == "book":                             # who was loaded is noted there
			var x: Dictionary = JSON.to_native(was.book)
			var y: Dictionary = JSON.to_native(again.book)
			for who: int in x.merged(y):
				var before: Dictionary = x.get(who, {})
				var after: Dictionary = y.get(who, {})
				before.erase(PortPeople.JUST_LOADED)
				after.erase(PortPeople.JUST_LOADED)
				if before != after:
					other.append("book of %d %s -> %s" % [who, before, after])
		else:
			other.append("%s %s -> %s" % [part, str(was[part]).left(200), str(again[part]).left(200)])
	return other


## Makes a new field ready for the robot: it is stepped by hand, silent, and without figures if no pictures are wanted.
func _quiet() -> void:
	field.people.show_figures = OS.has_environment("SHOTS")
	field.fights = OS.has_environment("FIGHTS")          # else they count as won at once
	field.set_physics_process(false)
	field.set_process(OS.has_environment("SHOTS"))
	field.people.message.sound = null
	field.ended.connect(func() -> void:
		print("THE END: back at the title")
		time = 0)


const PAD := 7                     # number of a controller that is not there
const PATIENCE := 1500             # rounds a question may listen until it is told that the hand does not get to the answer
var _keys := OS.has_environment("KEYS")              # talks and questions outside of fights are answered by real presses
var _question := ""                # the one that is up
var _takes := 0                   # its line that he shall take
var _listens := 0                  # rounds it has listened
var _answered := {}                # number of lines -> how many such questions


## A button of the controller goes down or up; nothing is sent when it is so already.
func _button(b: JoyButton, on: bool) -> void:
	if Input.is_joy_button_pressed(PAD, b) == on:
		return
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = on
	e.device = PAD
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## One round of a player with a controller: cross for the next line, and at a question the direction buttons until the hand is on the line he wants, then cross.
func _presses(i: int) -> void:
	var m := field.people.message
	var talks: bool = not field.fight and (m.up or field.people.scripts.running(1, -1) != null)
	var part := i % 10
	if part == 5 or not talks:
		for b: JoyButton in [JOY_BUTTON_A, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN]:
			_button(b, false)
	if part or not talks:
		return
	var lines := m._choices() if m.up else 0
	if not lines:
		_question = ""
		_button(JOY_BUTTON_A, true)
		return
	var what := "%s %d" % [m._pages[m._page]["text"], lines]
	if what != _question:
		_question = what
		_listens = 0
		_takes = randi_range(1, lines)
		var run := field.people.scripts.running(1, 2)
		if field.people.scripts.running(13, 0, 197):      # as in _choose()
			_takes = 1
		elif side and run and field.people.scene == 516:
			_takes = 1 if side == 2 or run.pc > 2900 else lines
		_answered[lines] = _answered.get(lines, 0) + 1
	_listens += 10
	if _listens == PATIENCE:
		print("KEYS: the hand is at %d of %d and does not get to %d: %s" % [m._choice, lines, _takes, what.left(60).replace("\n", " ")])
	if m._choice == _takes:
		_button(JOY_BUTTON_A, true)
	else:
		_button(JOY_BUTTON_DPAD_DOWN if _takes > m._choice else JOY_BUTTON_DPAD_UP, true)


## The one question that decides the story, in 516.2: help the fairies (yes to the first) or stay with the humans (no, and yes to the second).
## Answers a question on the screen; where the story parts (516.2), by the side given at the start.
func _choose() -> void:
	var run := field.people.scripts.running(1, 2)
	var m := field.people.message
	if field.people.scripts.running(13, 0, 197) and m.up and m._choices():      # Coco in 752.8: off we go
		m._choice = 1
		field._talk_way = 0
	if side and run and field.people.scene == 516 and m.up and m._choices():
		m._choice = 1 if side == 2 or run.pc > 2900 else m._choices()
		field._talk_way = 0


## A script gives Jack back to the player: counts these places, and tells those from which no step is possible. A saved game made there would be moved when it is loaded (PortField._free_him).
func _handed_back() -> void:
	if field.state.flags[0] or field.state.flags[0x63]:      # a new room, and the scene goes on in it
		return
	_given_back += 1
	if field.ground.shut_in(field.jack.at):
		_shut += 1
		_stuck = [field.room.id, last_scene(), 0, 0]
		print("SHUT IN: no step is possible in %s at %s" % [field.room.id, field.jack.at])
		_doubt = true
	field.ground.under(field.jack.at)


var _stuck := []                   # where he was given back without a step: [room, scene, rounds since then, of these with a dark picture]


## The scene that was the last to begin.
func last_scene() -> String:
	return str(done.keys()[-1]) if done else ""


## Counts how long no step is possible after such a place, and tells how it ends.
func _counts_shut() -> void:
	if not _stuck:
		return
	_stuck[2] += 1
	_stuck[3] += int(field.people.dark > 0.9)
	var how := ""
	if field.room.id != _stuck[0]:
		how = "the room changes to %s" % field.room.id
	elif field._led:
		how = "a script has him again"
	elif not field.ground.shut_in(field.jack.at):
		how = "a step is possible"
	elif _stuck[2] < 600:
		field.ground.under(field.jack.at)
		return
	else:
		how = "still none"
	field.ground.under(field.jack.at)
	print("SHUT FOR %d rounds (%d of them dark) in %s after %s: %s" % [_stuck[2], _stuck[3], _stuck[0], _stuck[1], how])
	_stuck = []


var _doubt := false                # he was given back where no step is possible


## Most such places last a few rounds only: the script still sets him somewhere, or the room changes. Waits, and tells when a player would really be walled in.
## true = a scene has begun meanwhile.
func _walled_in() -> bool:
	if not _doubt:
		return false
	_doubt = false
	if _rounds(150):
		return true
	if not field._led and not field.fight and field.ground.shut_in(field.jack.at):
		print("WALLED IN: he stays without a step in %s at %s" % [field.room.id, field.jack.at])
	return false


## Rounds until nobody but the player has Jack.
func _play() -> bool:
	var i := 0
	var free := 0
	var last := ""
	var named: PortScripts.Run = null
	var at := -1
	var fighting := field.fight != null
	var since := 0
	while Time.get_ticks_msec() - began < time:
		i += 1
		var fought := _in_fight
		_fights(i)
		if fought and not _in_fight:                      # a long fight is no standstill
			since = i
		var waits_for_picture: bool = OS.has_environment("SHOTS") and last and not _taken.has(last) and field.people.message.up and field.people.message.line >= 2 and not field.fight
		_still = _still + 1 if waits_for_picture else 0
		if _still > 130:
			_taken[last] = true
			for k in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s%s.png" % [OS.get_environment("SHOTS"), last])
			print("  eye %s looks at %s, numbers %s; %s" % [field.people.shot.eye, field.people.shot.target, field.people.shot.numbers, ([field.people.led] + field.people.ones.values()).filter(func(o: PortPeople.One) -> bool: return o != null and o.actor != null and field.people.on_stage(o.id)).map(func(o: PortPeople.One) -> String: return "%d%s at %s" % [o.id & 0xffff, "" if o.actor.shown else " (hidden)", Vector3i(o.actor.at)])])
			print("  picture of %s, line %d: %s" % [last, field.people.message.line, field.people.message._text.text.left(60).replace("\n", " ")])
		if i % 5 == 0 and field.page is PortMakeRoomPage:
			_makes_room(field.page)
		if field.people.show and field.people.show.film and field.people.show.film_at > 2:      # films run for up to four minutes; two seconds of each are enough here
			field.people.show.end_film()
		if not waits_for_picture and i % 5 == 0 and (not field.fight or field.showing or field._lost) and (field.fight or field.people.message.up or field.people.scripts.running(1, -1)):                                  # faster than anybody clicks, and people are not where the scene wants them
			if not _keys or field.fight:
				field._talk = true
				field._talk_way = randi_range(-1, 1)
				_choose()
			if field.people.plate and field.people.plate.up:     # a plate ("joins the party") goes away by the other button
				field._kick = true
		if _keys:
			_presses(i)
		rounds += 1
		var before := Time.get_ticks_msec()
		var was := field.room
		var had := field.state.flags[0]
		var led := field._led
		_step()
		if led and not field._led and not field.fight:
			_handed_back()
		if rounds % 60 == 0:                             # without a frame now and then the sounds that are over pile up, and the next one takes minutes to clear them away
			await process_frame
		if OS.has_environment("TRACE") and field.state.flags[0] != had:
			print("   flag 0 becomes %d in round %d, runs %s" % [field.state.flags[0], i, field.people.scripts.runs.map(func(x: PortScripts.Run) -> String: return "%d.%d/%d@%d" % [x.kind, x.number, x.who, x.pc])])
		if OS.has_environment("TRACE") and i < 60:
			print("  T %d leader %s order %s now %d mode %d route %s head %.2f led %s | %s" % [i, field.jack.at, field.jack.order, field.jack.moves.now, field.jack._mode, field.jack.to, field.jack.heading, field._led, field.people.scripts.runs.filter(func(x: PortScripts.Run) -> bool: return x.who == (1017 | 101 << 16)).map(func(x: PortScripts.Run) -> String: return "%d.%d@%d %s" % [x.kind, x.number, x.pc, x.waits])])
		if field.room != was:
			making += Time.get_ticks_msec() - before
		if field._busy:
			await process_frame
		var run := field.people.scripts.running(1, -1)
		if run:
			var name_of := "%d.%d" % [field.people.scene, run.number]
			if name_of != last and not (is_same(run, named) and last.ends_with(".%d" % run.number)):      # at its end a scene may already open the file of the next one
				named = run
				if last:
					print("     %d rounds" % i)
				var follows := last != ""                   # out of the one before: it takes over its room and its people, so it cannot begin alone
				last = name_of
				i = 0
				since = 0
				if _kept and not follows and field.people.scene != 800 and not field.fight and field.people.scripts.running(1, -1).pc < 40:
					_save(_kept, [field.people.scene, run.number])
				done[last] = true
				print("  %s in %s, day %d %s" % [name_of, field.room.id, field.state.clock / PortState.DAY, field.state.hour_text()])
		free = 0 if run or field.state.flags[0] or field.people.days.fighting or field.people.days.night else free + 1
		if free > 60 or _reload and free > 0 and field.may_open_menu():
			return true
		if run and field.may_open_menu():                    # he could save in the middle of it
			var told_as := "%s, word %d" % [last, run.pc]
			if not _free_in.has(told_as):
				_free_in[told_as] = true
				print("FREE IN A SCENE: %s, room %s, flag 0 is %d" % [told_as, field.room.id, field.state.flags[0]])
		if run and run.pc != at or field.people.show.film:       # a film may take minutes
			at = run.pc if run else -1
			since = i
		if (field.fight != null) != fighting:            # the time of a fight does not count for what comes after it
			fighting = field.fight != null
			since = i
		if i - since > ((9000 if field.fight_scene and field.people.days.fight.get("scene", 1) in [5, 6, 7] else 60000) if field.fight else 3000):      # 50 seconds at one word, with somebody pressing the button; a lesson with every topic takes longer
			for x: Array in run.waits if run else []:        # whoever it waits for
				var one := field.people._one(x[2]) if x[0] == 6 else null
				if one and one.actor:
					var b := one.actor
					print("   %d at %s, to point %d of %s, order %d again %d, movement %d ended %s, held %s, usual %s" % [x[2], b.at, b.to, b.route, b.order, b.again, b.moves.now, b.moves.ended, b.held, b._mode])
			for one: PortPeople.One in [field.people.led] + field.people.ones.values():
				if one.guest or one.id < 9 or one.actor and one.actor.order:
					print("   %d#%d in %x: %s" % [one.id & 0xffff, one.id >> 16, one.room, "movement %d at %.1f of sets %s, order %d, waiting %s, then usual %s, hurry %s speed %s held %s on stage %s ended %s again %s" % [one.actor.moves.now, one.actor.moves.time, one.actor.moves.sets, one.actor.order, one.actor.waiting, one.actor._then_usual, one.actor.hurry, one.actor.moves.speed, one.actor.held, field.people.on_stage(one.id), one.actor.moves.ended, one.actor.again] if one.actor else "no figure"])
			print("   flag 0 is %d, fighting %s, night %s, led %s; %s" % [field.state.flags[0], field.people.days.fighting, field.people.days.night, field._led, field.people.scripts.runs.filter(func(x: PortScripts.Run) -> bool: return x.kind in [1, 3] or x.who < 10).map(func(x: PortScripts.Run) -> String: return "%d.%d of %d at %d %s" % [x.kind, x.number, x.who, x.pc, x.waits])])
			print("   leader: movement %d of sets %s, order %d, figure %s" % [field.jack.moves.now, field.jack.moves.sets, field.jack.order, field._dressed])
			print("   on stage: ", field.people.cast)
			if field.fight_scene:
				var b := field.fight_scene
				print("   beside the fight: %s, forbidden %x, message %s page %d of %d, robot %s" % [b.scripts.runs.map(func(x: PortScripts.Run) -> String: return "%d.%d of %d at %d %s" % [x.kind, x.number, x.who, x.pc, x.waits]), field.fight.forbidden, b.message.up, b.message._page, b.message._pages.size(), robot.topics])
			var m := field.people.message
			print("   message %s, line %d, page %d of %d" % [m.up, m.line, m._page, m._pages.size()])
			print("STAYS: %s at word %d, waits for %s" % [last, run.pc if run else -1, run.waits if run else []])
			return false
	var r := field.people.scripts.running(1, -1)
	print("time over, at word %d of %s, waits for %s" % [r.pc if r else -1, last, r.waits if r else []])
	return false


## The party is full and somebody joins: the first who may go is sent away. One press.
func _makes_room(p: PortMakeRoomPage) -> void:
	if p.above or PortMakeRoomPage.can_leave(field.state, p.party[p.list.at]):
		p.act("yes")
	else:
		p.act("down" if p.list.at < p.party.size() - 1 else "up")


## With SHOTS=beginning of a file name (and a window): a picture of the third line of every scene.
var _taken := {}                   # scene -> true: it has its picture
var _still := 0                    # rounds the robot has waited so that the line is written out


## In a fight: its side is strong, in here only, and strikes; nobody is spared the fight. In a lesson it asks for the way out.
func _fights(i: int) -> void:
	if not field.fight:
		if _in_fight:
			_in_fight = false
			for x: Array in _raised:                         # a level won in the fight stays
				x[0]["hp_most"] = int(x[0]["hp_most"]) - x[1]
				x[0]["hp_limit"] = x[2]
			_raised.clear()
			for n: Variant in field.state.records:
				var r: Dictionary = field.state.records[n]
				if int(r.get("hp", 0)) > PortRecords.most_hp(r):
					r["hp"] = PortRecords.most_hp(r)
			print("     the fight is over: %x after %.0f s" % [field.people.days.last_fight, _fought / 60.0])
		return
	if not _in_fight:
		_in_fight = true
		_fought = 0
		robot.topics = {5: [1, 2, 3, 4], 6: [1], 7: []}.get(int(field.people.days.fight.get("scene", 1)), []).duplicate()
		print("     fight: %s, scene %d, rules %s" % [field.fight.fighters.map(func(f: PortFight.Fighter) -> String: return "%d:%d" % [f.id, f.side]), field.people.days.fight.get("scene", 1), field.people.days.fight.get("rules", [])])
	_fought += int(field.showing == null)
	if int(_fought) % 3600 == 3599 or OS.has_environment("HEIGHTS") and int(_fought) % 60 == 1 and _fought < 900:
		for f in field.fight.fighters:
			print("       %d: HP %d of %d, at %s, movement %d, hurt %s" % [f.id, int(f.values.record["hp"]), f.values.most_hp(), f.actor.at, f.actor.moves.now, f.actor.hurt])
	_does_it_stand()
	var lesson := field.fight_scene != null and int(field.people.days.fight.get("scene", 1)) in [5, 6, 7]
	var weak := OS.has_environment("WEAK")               # as strong as he is; a story fight is lost then sooner or later
	for f in field.fight.fighters:
		if f.side == 0 and not lesson and not weak and not f.actor.defeated:
			_raise(f.values.record)
			f.values.record["hp"] = HELPED_HP
			f.values.attack = 999
			f.values.defence = 999
	if lesson:
		robot.step(field, i)
	elif i % 12 == 0:
		_leaves_guard()
		field.fight.strike = true


## Does he lie with the 1 HP that is left to those who cannot be defeated? An arm of the Trap Octopus does: blows on it are wasted, another one must fall.
func _down(a: PortFighter) -> bool:
	return a.hurt == PortFighter.LIES and int(a.values.record["hp"]) <= 1


## The one who is led turns from an enemy who guards to the nearest who does not, as a player would. The head of the Trap Octopus guards against everything until three of
## its six arms lie at once, and an arm cannot rise where somebody stands: who only strikes the head never comes to an end.
func _leaves_guard() -> void:
	var me := field.fight.led.actor as PortFighter if field.fight.led else null
	if not me or not me.target or me.striking or not me.target.brain or not me.target.brain.guards and not _down(me.target):
		return
	var best := INF
	for f in field.fight.fighters:
		var a := f.actor as PortFighter
		if f.side != 0 and a.shown and not a.defeated and a.aimable() and not (a.brain and a.brain.guards) and not _down(a) and a.at.distance_to(me.at) < best:
			best = a.at.distance_to(me.at)
			me.target = a
			me.holds = true                                  # as with R1, else he looks for the nearest again ten rounds later


const HELPED_HP := 9999            # of those who are helped
var _raised := []                  # who is helped: [record, HP added to his most, his limit before]; a list, for a record that changes is no key


## The most HP goes up with the HP: a battle script that asks for the share of HP finds no state for more than 100 percent, and the fighter stands still.
func _raise(r: Dictionary) -> void:
	if _raised.any(func(x: Array) -> bool: return is_same(x[0], r)):
		return
	var by := HELPED_HP - PortRecords.most_hp(r)
	_raised.append([r, by, int(r["hp_limit"])])
	r["hp_limit"] = int(r["hp_limit"]) + by  # leave room for level gains before removing the temporary HP
	r["hp_most"] = int(r["hp_most"]) + by


var _places := []                  # where the fighters stood in the round before
var _stands := 0                   # rounds since one of them moved


## Tells once what a fight is waiting for when nobody in it has moved for ten seconds.
func _does_it_stand() -> void:
	var now := field.fight.fighters.map(func(f: PortFight.Fighter) -> Vector3: return f.actor.at)
	_stands = _stands + 1 if now == _places and not field.showing else 0
	_places = now
	if _stands != 600:
		return
	var g := field.fight
	print("     THE FIGHT STANDS STILL: still %s, links held %s, blast %s, thing %s, forbidden %x, page %s, message %s, lost %s, end timer %d" % [
			g.still, g.links.held, g.blast != null, g.thing != null, g.forbidden, field.page != null, field.people.message.up, field._lost, g.end.time])
	for f in g.fighters:
		var a := f.actor as PortFighter
		print("       %d: shown %s defeated %s returning %s hurt %s state %d scripted %s order %d movement %d at %.1f, brain %s, ailment %s" % [f.id, a.shown, a.defeated, a.returning, a.hurt, a.state(), g.scripted.has(f), a.order, a.moves.now, a.moves.time, a.brain.fault if a.brain else "none", [a.effects.ailment, a.effects.left, a.effects.lasted]])


## Speaks to Thanos across the counter of the guild (from floor area 203 of room 1f8) until he has done. The first time in a day he only greets. Takes job `wanted`, or the first of the list.
func _desk(wanted := 0) -> void:
	field.enter("1f8", 1)
	_rounds(60)
	var him: PortPeople.One = field.people.ones.get(32)
	if not him or not him.actor:
		print("      Thanos is not here: room %x, plan %d at %d, %s, %s" % [him.room if him else 0, him.number if him else -1, him.plan.pc if him and him.plan else -1, field.state.hour_text(), field.people.scripts.runs.map(func(r: PortScripts.Run) -> Array: return [r.kind, r.number, r.who, r.pc])])
	for i in 16:
		_onto(203)
		field.jack.enter(field.ground, field.jack.at, i * TAU / 16)
		field._talk = true
		_rounds(6)
		if field.state.flags[0]:
			break
	var heard := ""
	for i in 200:
		_rounds(15)
		var m := field.people.message
		if m.up and m._pages and str(m._pages[m._page]["text"]) != heard:
			heard = str(m._pages[m._page]["text"])
			print("      desk: ", heard.replace("\n", " / ").left(150))
		field._talk = field.people.message.up
		if field.people._jobs_shown:
			field.people.message._choice = maxi(field.people._jobs.find(wanted), 0) + 1
		if not field.state.flags[0] and not field.people.message.up and i > 4:
			break


## Whom Jack has to speak to before (docs/flags.md of radiata-decomp).
const GIVES := {0x119e: [0x1257, 89, "talk"]}      # flag -> [the one that has to be on, person, how]
const TALKS := {"506.3": ["506.12", 2], "752.8": ["752.6", 197], "753.4": ["753.3", 10]}         # scenes that begin with a word to somebody, after which other one; the list knows no flag for them
const WORDS := [2, 165, 170, 193, 189, 173, 195, 168, 197, 186, 179, 188, 177]      # in the fort, once each, before the march (757.6)
const FIRST := {"506.3": [76, 110, 111, 115]}  # whom to speak to before


## Nothing is running: finds what begins the next scene (a talk, a room, a night, jobs, a word with somebody) and does it. false = nothing begins.
func _next() -> bool:
	if _walled_in():
		return true
	if field.state.flags[0x1137] and not field.state.flags[0x1138] and failed.get("1137", 0) < 3:      # in the morning, away from home, somebody begins to look for him there (516.3); a night takes it back
		failed["1137"] = failed.get("1137", 0) + 1
		await _night(7)
		await _to_room("1f5")
		if await _wait(600):
			return true
		print("a morning in the town: %s, flag 1138 is %d" % [field.state.hour_text(), field.state.flags[0x1138]])
	if field.state.flags[0x7ae] and field.state.flag(0x7b5, 4) and failed.get("words", 0) < 3:
		failed["words"] = failed.get("words", 0) + 1
		for who: int in WORDS:
			var before := field.state.flag(0x7b5, 4)
			var begins := await _do("talk to (%d" % who, "")
			print("   spoke to %d in %s: %d -> %d" % [who, field.room.id, before, field.state.flag(0x7b5, 4)])
			if begins:
				return true
		if await _wait(600):
			return true
	if done.has("753.4") and not done.has("753.8") and not field.state.flags[0x124c]:      # the duel with Gawain was lost: he is asked again
		done.erase("753.4")
		var jack := PortRecords.of(field.state, field.data, 1)
		jack["hp"] = PortRecords.most_hp(jack)               # as after a night
		print("753.4: once more")
	for name: String in TALKS:
		if done.has(TALKS[name][0]) and not done.has(name) and failed.get(name, 0) < 3:
			failed[name] = failed.get(name, 0) + 1
			print("%s: talk to %d" % [name, TALKS[name][1]])
			for who: int in FIRST.get(name, []):
				var before := field.state.flag(0x116c, 3)
				await _do("speak to (%d" % who, "")
				print("   spoke to %d in %s: %d -> %d" % [who, field.room.id, before, field.state.flag(0x116c, 3)])
			if await _do("talk to (%d" % TALKS[name][1], name) or field.fight or field.people.days.fighting:
				return true
	for row: Array in list:
		if done.has("%d.%d" % [row[0], row[1]]):
			continue
		for way: String in row[2].split(" | "):
			var on := true
			var asked := false
			var from := way.find("flag ")
			while from >= 0:
				asked = true
				on = on and field.state.flag(way.substr(from + 5).get_slice(")", 0).get_slice(",", 0).get_slice(" ", 0).hex_to_int()) != 0
				from = way.find("flag ", from + 5)
			var more := way.find("flags ")                   # several that hold a number: "flags 30e-30f = 2"
			if more >= 0 and " = " in way.substr(more) and "-" in way.substr(more).get_slice(" = ", 0):
				var which := way.substr(more + 6).get_slice(" = ", 0)
				var first := which.get_slice("-", 0).hex_to_int()
				on = on and field.state.flag(first, which.get_slice("-", 1).hex_to_int() - first + 1) == int(way.substr(more).get_slice(" = ", 1).get_slice(")", 0).get_slice(",", 0))
			if not asked or not on or "[" in way or failed.get(way, 0) > 1:
				continue
			print("%d.%d: %s" % [row[0], row[1], way.left(110)])
			failed[way] = failed.get(way, 0) + 0.5           # another scene may begin in its place
			if await _do(way, "%d.%d" % [row[0], row[1]]):
				return true
			failed[way] = failed.get(way, 0) + 1
	for row: Array in list:                              # somebody one has to speak to; the list knows no flag for it
		for way: String in row[2].split(" | "):
			var name := "%d.%d" % [row[0], row[1]]
			if way.begins_with("speak to") and not "flag" in way and not done.has(name) and list.any(func(x: Array) -> bool: return x[0] == row[0] and done.has("%d.%d" % [x[0], x[1]])):
				print("%s: %s" % [name, way.left(110)])
				for who: int in FIRST.get(name, []):
					var before := field.state.flag(0x116c, 3)
					await _do("speak to (%d" % who, "")
					print("   spoke to %d in %s: %d -> %d" % [who, field.room.id, before, field.state.flag(0x116c, 3)])
				if await _do(way, name):
					return true
	if field.state.flag(0x125b, 2) and visits < 12:          # jobs of the guild are asked for: to Thanos, for a new one or to report one
		visits += 1
		if not field.state.flag(0x1284, 1) and field.state.clock % PortState.DAY > 14 * PortState.HOUR:
			await _night(8)
		print("jobs asked for %d; open %s, has %d, to report %d" % [field.state.flag(0x125b, 2), field.people.days.jobs(), field.state.vars[19], field.state.vars[20]])
		await _desk()
		if field.state.vars[19]:                             # most jobs are fights and errands the robot cannot do: it counts as done, and is reported
			await _job()
			await _desk()
		print("   now open %s, has %d, to report %d, asked for %d, %s" % [field.people.days.jobs(), field.state.vars[19], field.state.vars[20], field.state.flag(0x125b, 2), field.note])
		return true
	if field.state.flags[0x116a]:                            # the jobs are reported: Thanos has news, between 7 and 15 o'clock
		if field.state.clock % PortState.DAY > 14 * PortState.HOUR:
			await _night(8)
		if await _do("speak to (32", ""):
			return true
	if not field.state.vars[19]:                             # jobs that belong to the story: 7 is the priest's (408), 16 Clive's
		for n: int in [7, 16]:
			if n in field.people.days.jobs():
				await _night(9)
				for i in 3:
					if not field.state.vars[19]:
						await _desk(n)
				print("job %d taken: %s" % [n, field.state.vars[19] == n])
				if field.state.vars[19] == n:
					return true
	if field.state.flag(0x698, 3) and slept < 9:             # days have to pass, away from home
		slept += 1
		await _pass_day()
		print("slept: day %d %s, days to wait %d" % [field.state.clock / PortState.DAY, field.state.hour_text(), field.state.flag(0x698, 3)])
		return true
	for flag: int in GIVES:                              # a word with somebody that is no scene, and opens the next one
		if not field.state.flags[flag] and field.state.flags[GIVES[flag][0]] and failed.get(flag, 0) < 3:
			failed[flag] = failed.get(flag, 0) + 1
			await _night(10)
			await _do("%s to (%d" % [GIVES[flag][2], GIVES[flag][1]], "")
			print("   %s to %d: flag %x is %d" % [GIVES[flag][2], GIVES[flag][1], flag, field.state.flags[flag]])
			if field.state.flags[flag] or field.people.scripts.running(1, -1):
				return true
	var on: Array = []
	for f in range(1, 0x1300):
		if field.state.flags[f] and (f in range(0xf0, 0x140) or f > 0x1140):
			on.append("%x" % f)
	print("NOTHING BEGINS. Flags on: ", " ".join(on), ", days to wait ", field.state.flag(0x698, 3))
	return false


## A night passes, and it is this hour of the next day. The robot orders it, instead of going to bed.
func _night(hour: int) -> void:
	field.people.days.wake(hour << 8, 0)
	_rounds(200)


## A day away from home, for scenes that wait for days.
func _pass_day() -> void:
	field.enter("1f5", 1)
	field.state.set_flag(0x34c, 1, 2)
	await _night(7)
	field.state.clock += 5 * PortState.HOUR
	_rounds(300)


## Into a room, the direct way.
func _to_room(id: String) -> void:
	field.enter(id, 1)


## Lets the game run for n rounds; true = a scene has begun.
func _wait(n: int) -> bool:
	return _rounds(n)


## The job of the guild he has taken counts as done: most are fights and errands the robot cannot do.
func _job() -> void:
	print("   job %d counts as done" % field.state.vars[19])
	field.state.set_flag(0x1d4c + 2 * (field.state.vars[19] - 1), 1, 2)
	field.state.vars[20] = field.state.vars[19]
	field.state.vars[19] = 0


## Does what the list says begins a scene (way, for instance "enter room 13d", "talk to Mikey (201)"). wanted = name of that scene, "" = any. true = a scene runs now.
func _do(way: String, wanted: String) -> bool:
	var place := way.get_slice("room ", 1).get_slice(" ", 0) if "room " in way else ""
	field.people.scripts.runs = field.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind == 1 or r.who == PortDays.EVENT)
	if way.begins_with("enter room"):
		field.enter(place, 1)
	elif way.begins_with("door"):
		field.enter(place, 1)
		_rounds(20)
		var at := field.ground.at_door(int(way.get_slice(" ", 1)))
		for i in 32:
			field.jack.enter(field.ground, at, i * TAU / 32)
			field._talk = true
			if _rounds(4):
				break
	elif way.begins_with("floor area"):
		field.enter(place, 1)
		_rounds(20)
		_onto(int(way.get_slice(" ", 2)))
	elif way.begins_with("talk to") or way.begins_with("speak to"):
		var who := int(way.get_slice("(", 1))
		var one: PortPeople.One = field.people.ones.get(who)
		if one and one.room != PortPeople.NOWHERE:
			field.enter("%x" % one.room, 1)
			_rounds(5)
			if one.actor:
				field.jack.enter(field.ground, one.actor.at + Vector3(sin(one.actor.heading), 0, cos(one.actor.heading)) * 90, one.actor.heading + PI)
				field._talk = true
				field._kick = way.begins_with("speak")
				var spoke := false
				for i in 40:                                 # a line of theirs may come first; for 48 rounds after a talk nobody answers
					if _rounds(30):
						return true
					if spoke and not field.people.talking():
						break
					spoke = spoke or field.people.talking()
					field._talk = true
	elif way.begins_with("story director"):
		for i in 9:
			if field.state.flag(0x698, 3) or "night" in way or i:
				field.state.set_flag(0x34c, 1, 2)            # as the bed does it (800.5): he has slept, a second for the story director to take over, and only then the night
				if _rounds(60):
					break
				field.people.days.wake(0x0700, 0)
			if _rounds(200):
				break
			var e: PortPeople.One = field.people.ones[265]
			print("   night %d: day %d %s, days to wait %d, plan %d, runs %s" % [i, field.state.clock / PortState.DAY, field.state.hour_text(), field.state.flag(0x698, 3), e.number, field.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.who == 265).map(func(r: PortScripts.Run) -> String: return "%d:%d at %d" % [r.kind, r.number, r.pc])])
			field.state.clock += 5 * PortState.HOUR
			if _rounds(200):
				break
	var began_now := _rounds(200)
	if not began_now and (way.begins_with("talk") or way.begins_with("speak")):
		var one: PortPeople.One = field.people.ones.get(int(way.get_slice("(", 1)))
		if one:
			var near := field.people.whom_to_talk_to()
			print("   he stands at %s, Jack at %s looks %.2f, led %s, reaches %s, scripts %s" % [one.actor.at if one.actor else null, field.jack.at, field.jack.heading, field._led, near.id if near else 0, field.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind in [3, 12, 13]).map(func(r: PortScripts.Run) -> String: return "%d.%d/%d@%d" % [r.kind, r.number, r.who, r.pc])])
			print("   plan %d weight %d room %x figure %s kind %d piece %d talk %d calm %d doing %d, runs %s" % [one.number, one.weight, one.room, one.actor != null, one.kind, one.piece, one.talk, one.calm, field.people.value(one.id, 0x11), field.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.who == one.id).map(func(r: PortScripts.Run) -> String: return "%d:%d at %d %s" % [r.kind, r.number, r.pc, r.waits])])
	if not began_now:
		print("   does not begin (in room %s, %s)" % [field.room.id, field.note])
	return began_now


## true = a scene has begun
## Lets the game run for n rounds of 1/60 s; stops and returns true as soon as a scene begins.
func _rounds(n: int) -> bool:
	for i in n:
		if Time.get_ticks_msec() - began > time:
			return false
		_choose()
		_step()
		if OS.has_environment("TRACE"):
			var r := field.people.scripts.running(13, 0)
			if r and i % 6 == 0:
				print("  T talk %d@%d %s message %s %d of %d, choices %d at %d, answer %d" % [r.who, r.pc, r.waits, field.people.message.up, field.people.message._page, field.people.message._pages.size(), field.people.message._choices(), field.people.message._choice, field.people.message.answer])
		if field.people.scripts.running(1, -1):
			return true
	return false


## Puts Jack onto the first piece of floor with this area number.
func _onto(area: int) -> void:
	for p: Dictionary in field.ground.pieces:
		if p.layer != 1 or p.off:
			continue
		for i in p.tri.size():
			var t: PackedFloat32Array = p.tri[i]
			var at := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			field.ground.under(at)
			for k in 3:
				if field.ground.event >> 8 * k & 255 == area:
					field.jack.enter(field.ground, at, 0)
					return
	print("   no such area")
