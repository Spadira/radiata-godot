extends SceneTree
## Plays every script of every scene file and notes for each how it ends and what it asks for in vain:
##   -s port/sweep_check.gd -- RESULTS first|last SECONDS [FILE:SCRIPT,..  or a file with one in each line] [MARKS]
## With SCENES=docs/scenes.csv of radiata-decomp each scene begins in the room the list names; without it only those of BEGINS_IN do.
## MARKS = another text_marks.json than that in data/scripts.
## Scenes that have a way of their own to be begun by the developers (flag 1f40) go it first, which makes room, people and flags ready, and then play as in the game;
## those that only follow another one (SCENES) go it alone.
## RESULTS gets a line for each; what stands there already is not played again, so several runs one after another get through all of them. tools/sweep_report.py reads it.
## black = the longest time without light: [rounds, when it was over, where the scene stood]; dark = how dark it ends; dark_after = so many rounds it stays black behind the end, at most 420.
## first, last: which answer is chosen in questions; after the same question for the eighth time any.

const LONGEST := 60000             # rounds
const STILL := 2400                # rounds without anything new
## Where these scenes begin in the game (quests.csv of the decompile). Their way for developers ends in another room, on whose floor the places of the scene do not lie.
const BEGINS_IN := {"403:2": "15c", "404:1": "6f", "404:3": "6f", "405:1": "1b5", "410:1": "224", "411:2": "224", "412:3": "16", "412:4": "16"}

var _beside: Array = []            # scripts that run beside the scene
var field: PortField  # the game that runs
var _follows := {}                 # scenes that go on from another one: who is on stage comes from there
var _places := {}                  # scene -> the room it begins in, see _place
var _black := {}                   # how long it was black, see _watch_dark
var was := {}                      # the state every scene begins with


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## The room scene x begins in: the one whose door, floor or people start it, else the first it plays in; "" = not known.
func _place(x: String) -> String:
	if BEGINS_IN.has(x):
		return BEGINS_IN[x]
	if _places.is_empty():
		_places[""] = ""
		var path := OS.get_environment("SCENES")
		var file := FileAccess.open(path, FileAccess.READ) if path else null
		if not file:
			print("NO LIST OF PLACES: set SCENES to docs/scenes.csv of the decompilation; without it most scenes begin in the wrong room")
		var top := file.get_csv_line() if file else PackedStringArray()
		while file and not file.eof_reached():
			var row := file.get_csv_line()
			if row.size() != top.size() or row[2] != "scene":
				continue
			var way := row[top.find("starts")]
			if way.begins_with("follows"):
				_follows[row[0] + ":" + row[1]] = true
			_places[row[0] + ":" + row[1]] = (way.get_slice("room ", 1) if "room " in way else row[top.find("room")]).get_slice(" ", 0).get_slice(",", 0)
	var place: String = _places.get(x, "")
	return place if place.is_valid_hex_number() and FileAccess.file_exists(ProjectSettings.globalize_path("res://").path_join("../data/rooms/%s/room.gltf" % place)) else ""


## Makes the list, sets up one game for all of them and notes the state every scene begins with, then plays until the time is over.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	var last := args[1] == "last"
	var until := Time.get_ticks_msec() + int(args[2]) * 1000
	var done := {}
	if FileAccess.file_exists(args[0]):
		for line in FileAccess.get_file_as_string(args[0]).split("\n", false):
			done[JSON.parse_string(line)["scene"]] = true
	var todo: Array = []
	if args.size() > 3:
		todo.append_array(FileAccess.get_file_as_string(args[3]).split("\n", false) if FileAccess.file_exists(args[3]) else args[3].split(","))
	else:
		var files := Array(DirAccess.get_files_at(data.path_join("scripts/scenes"))).map(func(f: String) -> int: return int(f))
		files.sort()
		for f: int in files:
			for k: String in JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/scenes/%d.json" % f))):
				todo.append("%d:%s" % [f, k])
	todo = todo.map(func(x: String) -> String: return x.strip_edges()).filter(func(x: String) -> bool: return not x.is_empty())
	todo = todo.filter(func(x: String) -> bool: return not done.has(x))
	await process_frame
	Room.bare = true
	PortActor.blind = true
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		quit(1)
		return
	field.people.message.sound = null
	if args.size() > 4:
		field.people._text_marks = JSON.parse_string(FileAccess.get_file_as_string(args[4]))
	field.hand_out()
	field.ended.connect(func() -> void: pass)             # an end of the story leads to the title; without a listener the field would free itself there
	for p: Dictionary in field.state.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v: Variant = field.state.get(p.name)
			was[p.name] = v.duplicate(true) if v is Dictionary or v is Array else v.duplicate() if v is PackedInt32Array or v is PackedByteArray else v
	var out := FileAccess.open(args[0], FileAccess.READ_WRITE if FileAccess.file_exists(args[0]) else FileAccess.WRITE)
	out.seek_end()
	var many := 0
	for x: String in todo:
		if Time.get_ticks_msec() > until:
			break
		print("@ ", x)
		var got := await _play(x, last)
		if got and got.end == "hangs":                             # some wait for numbers of companions, who are there in the story by then
			got = await _play(x, last, [10, 32])
			if got:
				got["companions"] = true
		if not got:
			push_error("sweep_check: door transition timed out for %s. Leaving it pending." % x)
			out.close()
			quit(1)
			return
		out.store_line(JSON.stringify(got))
		out.flush()
		many += 1
	print("%d played, %d left" % [many, todo.size() - many])
	OS.kill(OS.get_process_id())


## Bound transitions independently because the scene counter stops during a door fade.
func _through() -> bool:
	for i in STILL:
		if not field._busy:
			return true
		field._physics_process(1.0 / 60)
	return not field._busy


## Plays one scene from that state, pressing the buttons for the player. company: who is in the party. The answer is the line of the results: how it ended, rounds, lines, rooms, unknown commands, what was missing, and for one that stands still where its scripts wait.
func _play(x: String, last: bool, company := []) -> Dictionary:
	if not _through():
		return {}
	var people := field.people
	var state := field.state
	people.scripts.runs.clear()
	people.days.fighting = false
	people.days.night = 0
	people.days.back = -1
	people.message.close()
	people._windows.clear()
	people.scene_over()
	people.fade(0, 0)
	people.dark = 0
	for k: String in was:
		var v: Variant = was[k]
		state.set(k, v.duplicate(true) if v is Dictionary or v is Array else v.duplicate() if v is PackedInt32Array or v is PackedByteArray else v)
	_make_room(last)                                     # a page the scene before left open would hold up this one
	field.enter("a3", 1)
	for who: int in company:
		people.days.party(who, 1, false)
	people.show.clear()
	people.lacks.clear()
	people.scripts.unknown.clear()
	var number := int(x.get_slice(":", 1))
	var place := _place(x)
	var began := Time.get_ticks_msec()
	_black = {now = 0, most = 0, at = [], round = 0}
	var file := int(x.get_slice(":", 0))
	var path := field.data.path_join("scripts/scenes/%d.json" % file)
	var again: bool = JSON.parse_string(FileAccess.get_file_as_string(path)).get(str(number), {}).get("", []).has(float(0x1f40))      # it has a way for the developers
	if place and not again:
		field.enter(place, 1)
	again = again and not _follows.has(x)                # its developers' way makes the stage ready as the scene before does, and plays all of it: a second time the stage would be empty
	_beside.clear()
	people.play_scene(file, number)
	var lines := 0
	var rooms := []
	var windows := {}
	var asked := {}
	var said := -1
	var news := 0
	var seen := {}
	var i := 0
	var end := ""
	var begins := 0
	var went := ""                                       # how the way of the developers came to its end, "" = not by itself
	var room := field.room.id
	while true:
		if not _through():
			return {}
		if not people.scripts.running(1, -1):
			if not again:
				break
			again = false                                # the way of the developers only made everything ready
			went = went if went else "ends"
			people.message.close()
			people.fade(0, 0)                            # where that way ended is not where the game begins: neither its dark nor its order that the next room stays so
			people.dark = 0
			for f: int in [0x10e, 0x399]:
				state.flags[f] = 0
			people.lacks.erase("way of the leader")
			if not place and rooms:                      # nothing says where it begins: in the first room that way led to, not where it ended (604:3 ends in 2f2, and there nobody has the bow its script waits for)
				place = rooms[0]
			people.scene_over()                          # and who was on stage at its end: the others would stand still from the first word on
			if place and (field.room.id != place or people.ordered >= 0):      # or it has left the order for the next room
				people.ordered = -1
				field.enter(place, 1)
				room = field.room.id
			field.jack.shown = true                      # that way may have left him hidden, and who is hidden does not move: 507:5 waited for ever for him
			_beside.clear()
			people.play_scene(int(x.get_slice(":", 0)), number, false)
			begins = i
			news = i
			_black = {now = 0, most = 0, at = [], round = 0}
			seen.clear()
			said = -1
			continue
		i += 1
		_make_room(last)
		var m := people.message
		if m.up and i % 12 == 0:
			field._talk = true
			if m._choices():
				var times: int = asked.get_or_add(m._text.text, 0)
				if times > 8:
					m._choice = randi_range(1, m._choices())
				elif last:
					m._choice = m._choices()
				asked[m._text.text] = times + 1
		elif i % 12 == 0:
			field._talk = true
			if i - news > 300:                               # some wait for the other button
				field._kick = true
		field._physics_process(1.0 / 60)
		_watch_dark(i - begins)
		if m.up and m.line != said:
			said = m.line
			lines += 1
			news = i
		if field.room.id != room:
			room = field.room.id
			rooms.append(room)
			await process_frame
		for r in people.scripts.runs:
			if r.kind == 1 and not seen.has(r.pc):
				seen[r.pc] = true
				news = i
		if people.show.film:                                 # film 9 is longer than STILL
			news = i
		if people.days.fighting:
			end = "fight"
			break
		if people.scripts.running(1, -1) and not people.scripts.running(1, number) and people.scene != int(x.get_slice(":", 0)) or _goes_on(number):
			if again:
				went = "goes on"
				people.scripts.runs = people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind != 1)
				continue
			end = "goes on"                              # with the next scene, which has its own turn
			break
		if again and i - news > STILL:                       # the way of the developers does not come to its end: on without it
			for r in people.scripts.runs.duplicate():
				if r.kind == 1:
					people.scripts.runs.erase(r)
			continue
		if i > LONGEST or i - news > STILL:
			end = "hangs" if i <= LONGEST else "long"
			break
		if people.to_title:
			end = "title"
			people.to_title = false
			break
	var alone := end == "hangs" and went != ""           # begun as in the game it lacks whom the scene before brings (604:3, 513:7); the way of the developers brings them and has gone through the same body
	if alone:
		end = went if went == "goes on" else ""
	var out := {scene = x, end = end if end else "ends" if i > begins + 2 else "at once", rounds = i - begins, ms = Time.get_ticks_msec() - began, lines = lines, rooms = rooms, questions = asked.size(), unknown = {}, lacks = people.lacks.duplicate()}
	if alone:
		out.only_developers = true                       # its end is known from the way of the developers alone
	for k: Variant in people.scripts.unknown:
		out.unknown[k if k is String else "%02x" % k] = people.scripts.unknown[k]
	out.black = [_black.most, _black.round, _black.at]
	out.dark = people.dark
	if end in ["", "goes on", "fight"] and people.dark == 1: # is the picture bright again some time after the scene, in the next one, or behind the fight (which counts as won here)?
		out.dark_after = 0
		for k in 420:
			if not _through():
				return {}
			field._physics_process(1.0 / 60)
			if people.dark < 1:
				break
			out.dark_after = k + 1
	if end in ["hangs", "long"]:
		out.at = []
		if field.page or field._busy or field.fight:         # then it is not the scene that stands still, but the game behind something
			out.at.append("behind page %s, busy %s, fight %s" % [field.page.get_script().get_global_name() if field.page else "none", field._busy, field.fight != null])
		for r in people.scripts.runs:
			if r.kind in [1, 3]:
				for w: Array in r.waits:
					var one: PortActor = people._walker(int(w[2])) as PortActor if w[0] == 6 and w.size() > 2 else null
					if one:
						out.at.append("%d is at %s, goes to point %d of %d, %s, gait %d, movement %s" % [w[2], one.at, one.to, one.route.size(), one.route[one.to][0] if one.to >= 0 and one.to < one.route.size() else "nowhere", one._mode, one.moves.now if one.moves else "none"])
				out.at.append("%d/%d at %d (%02x) %s" % [r.kind, r.number, r.pc, int(r.words[r.pc]) & 255 if r.pc < r.words.size() else 0, r.waits])
	return out


## Counts the rounds it is black without a fade or a film running: the longest stretch, when it was over and where the scene stood.
func _watch_dark(i: int) -> void:
	var people := field.people
	if people.dark == 1 and people._dark_to == 1 and not people.show.film:
		_black.now += 1
		if _black.now > _black.most:
			_black.most = _black.now
			_black.round = i
			_black.at = people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind == 1).map(func(r: PortScripts.Run) -> Array: return [people.scene, r.number, r.pc])
	else:
		_black.now = 0


## Answers who leaves the full party: the first or the last of those who may. Nothing goes on behind that page, and nobody is here to close it.
func _make_room(last: bool) -> void:
	var page := field.page as PortMakeRoomPage
	if page:
		var may := page.party.filter(func(p: Array) -> bool: return PortMakeRoomPage.can_leave(field.state, p))
		page.close(may[-1 if last else 0][0] if may else 0)


## Has the next scene of the same file begun behind this one? What a scene starts beside itself has begun while it still ran.
func _goes_on(number: int) -> bool:
	var runs := field.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind == 1)
	if runs.any(func(r: PortScripts.Run) -> bool: return r.number == number):
		_beside = runs.map(func(r: PortScripts.Run) -> int: return r.number)
		return false
	return not runs.is_empty() and not runs.any(func(r: PortScripts.Run) -> bool: return r.number in _beside)
