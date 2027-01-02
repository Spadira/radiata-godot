extends SceneTree
## The clouds round the answers of a talk (clouds.gd): places, order, colours, choosing with real presses of controller, stick, keyboard and mouse, also while they have just come; that every question of the disc fits in;
## and that questions of window 9 keep their paper.  --headless --fixed-fps 60 -s port/clouds_check.gd
## With a FOLDER and not headless it makes pictures:  --resolution 1280x960 -s port/clouds_check.gd -- FOLDER

const TEXTS := ["Yes, let's go", "I'd rather stay\nhere for a while", "What was that\nagain?", "Goodbye"]
const DEAF := 18                   # rounds in which no button counts

var _wrong := 0                    # results that are not as they should be
var _m: PortMessage
var _field: PortField
var _of_the_game: Callable          # how the game finds the side of the leader's portrait


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## All of it.
func _go() -> void:
	PortField.silent = true
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_field = PortField.new()
	root.add_child(_field)
	_field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	_field.hand_out()
	for i in 3000:                                       # what begins with the game, a change of room or a scene, would take the message away
		if i > 90 and _field.may_open_menu():
			break
		await physics_frame
	_m = _field.people.message
	_of_the_game = _m.leader_right
	var folder := OS.get_cmdline_user_args()
	if folder:
		await _pictures(folder[0])
	else:
		var flat := PortFlat.new()
		var clouds := PortClouds.new(flat)
		var answers := PackedStringArray(["", ""])
		flat._moves = {"3": [24, 1, 1, [], 0]}
		_tell("missing bubble uses fallback", clouds.can(answers), false)
		flat._moves["4"] = [27, 1, 1, [], 0]
		flat._moves["3"][0] = 0
		_tell("zero cloud duration uses fallback", clouds.can(answers), false)
		flat.free()
		_places()
		_shops()
		var room := _field.people.room
		_field.state.flags[0] = 1                        # a script has him, as in every talk of the game (Jack_Update). Without it the stick that chooses an answer also walks him, and once through a door, which closes the message
		await physics_frame
		var stood := _field.jack.at
		await _presses()
		_tell("he stood still meanwhile, in the same room", [_field.people.room, _field.jack.at.distance_to(stood) < 1], [room, true])
		_field.state.flags[0] = 0
		_all_fit(data)
		_paper()
	print("clouds_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## A question of a talk with the first n of TEXTS as answers; more: of its page.
func _ask(n: int, right := false, more := {}, asked := "") -> void:
	var each := {}
	var texts := TEXTS.slice(0, n)
	each["0"] = texts.map(func(t: String) -> int: return t.count("\n") + 1)
	_m.leader_right = func(_page: int) -> bool: return right
	_m.ask_with(0, 0, 0)
	_m.start(1, [[0], [{who = 1, text = "\n".join(([asked] if asked else []) + texts), wait = -1, key = true, choices = n}.merged(more, true)]], func(_n: int) -> String: return "Jack", 1, [], [], each)


## Where they stand: numbers of the original's table, 320 and 240 taken off, and the other way round when the leader is at the right.
func _places() -> void:
	const FIRST := {2: Vector2(-119, -154), 3: Vector2(-146, -199), 4: Vector2(-167, -230)}
	const LAST := {2: Vector2(-90, -44), 3: Vector2(-68, 6), 4: Vector2(-49, 62)}
	for n in [2, 3, 4]:
		for right in [false, true]:
			_ask(n, right)
			var c := _m._look._clouds
			var what := "%d answers%s" % [n, ", from the right" if right else ""]
			_tell(what + ": clouds", c._clouds.size(), n)
			if c._clouds.size() != n:
				continue
			for x: Array in [["first", 0, FIRST[n]], ["last", n - 1, LAST[n]]]:
				var want: Vector2 = Vector2(-256 - x[2].x, x[2].y) if right else x[2]
				_tell("%s: the %s" % [what, x[0]], c._clouds[x[1]].place, want)
			for i in n:                                      # the letters: in the middle of 256 x 139, before their own cloud and behind the next
				var p := c._letters[i]
				var middle := c._at[i] + Vector2(c._wide(p.text), 44 * (p.text.count("\n") + 1) - 20 * p.text.count("\n")) / 2
				_tell("%s: letters %d in the middle, 4 higher, without a shadow" % [what, i + 1], middle.distance_to(Vector2(128, 65.5)) <= 1 and p.shadow == Vector2.ZERO, true)
				_tell("%s: letters %d before their cloud" % [what, i + 1], p.order, c._clouds[i].part(1).order - 1)
			_tell(what + ": clouds and bubbles are seen", (c._clouds + c._bubbles).filter(func(t: PortFlat.Thing) -> bool: return not t.part(1).bits & PortFlat.HIDDEN and _m._look._marks._sheet(t.part(1), t.part(1).kind, 0) != null).size(), n + 2)
			_tell(what + ": order", c._clouds.map(func(t: PortFlat.Thing) -> int: return t.part(1).order), range(0x37, 0x37 + 2 * n, 2))
			_tell(what + ": opacity", c._clouds.map(func(t: PortFlat.Thing) -> float: return t.part(1).colours[0].a), [1.0] + range(n - 1).map(func(_i: int) -> float: return 0.5))
			var far := 0.0
			var arrives := []                                # rounds at which a bubble is there
			for i in 400:
				var was := c._share[0]
				c.step()
				if c._share[0] < was:
					arrives.append(i)
				for k in n:
					far = maxf(far, maxf(absf(c._letters[k].at.x - c._at[k].x), absf(c._letters[k].at.y - c._at[k].y)))
			_tell(what + ": letters tremble, up to 4 dots", far > 0 and far <= 4, true)
			_tell(what + ": rounds between two bubbles", arrives.size() >= 3 and arrives[2] - arrives[1] in [33, 34], true)
	_ask(4)
	var c := _m._look._clouds
	c.choose(3)                                              # behind each other now: 3, 1, 2, 4
	c.choose(2)                                              # 2, 3, 1, 4
	_tell("the order stays when another comes to the front", c._order, [2, 0, 1, 3])
	_m.close()
	_tell("they go with the message", _m._look._marks.things.size(), 0)


## The choice of shops and smiths through their own scripts, first with Jack's place at the one side, then at the other: the clouds stand on the side of the portrait that this very page orders,
## with the original's numbers; so do the four of a smith with our "Forge".
func _shops() -> void:
	const PLACES := {3: [Vector2(-146, -199), Vector2(-84, -102), Vector2(-68, 6)], 4: [Vector2(-167, -230), Vector2(-82, -144), Vector2(-96, -44), Vector2(-49, 62)]}
	var people := _field.people
	people.message.leader_right = _of_the_game
	var jack: PortActor = people._walker(1)
	for x: Array in [[112, 27, 3], [126, 24, 3], [112, 27, 4]]:
		var said: Array = _text(x[0], x[1])
		if x[2] == 4:
			said = said.duplicate(true)
			said[1][0].text = "Buy\nSell\nForge\nQuit"
			said[1][0].choices = 4
		for right in [false, true]:
			people.busts.away()
			var look: Vector3 = people.shot.target if people.shot.on else people.rails_eye[1]
			var from: Vector3 = people.shot.eye if people.shot.on else people.rails_eye[0]
			var is_right: bool = PortBusts._beside(jack.at, from, look) < 0      # where he stands decides alone, since the line has nobody else who is there
			people.busts.line("p%d:1" % x[0], x[1])
			if is_right != right:                        # the other side: ordered by the page itself (14.0 with 2 or 3)
				people.busts.orders = [[3 if right else 2]]
			_m.ask_with(0, 0, 0)
			_m.start(1, said, func(_n: int) -> String: return "Jack", 0)
			var what := "person %d, %d answers, portrait at the %s" % [x[0], x[2], "right" if right else "left"]
			_tell(what, _m._look._clouds._clouds.map(func(t: PortFlat.Thing) -> Vector2: return t.place), PLACES[x[2]].map(func(p: Vector2) -> Vector2: return Vector2(-256 - p.x, p.y) if right else p))
			people.busts.step(_m, people._walker, from, look)
			_tell(what + ": there it is", people.busts._all[int(right)] != null and people.busts._all[int(right)].who == 1, true)
			_m.close()
	people.busts.away()


## A line of a person's first script as the game has it.
func _text(who: int, line: int) -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(_field.data.path_join("scripts/people/%d.json" % who)))["1"]["text"][str(line)]


## Chooses the last answer of three and takes it, with everything a player may have in hand; then the same while the clouds have just come.
func _presses() -> void:
	for sort in 4:
		var name_of: String = (PortHands.NAMES + ["mouse"])[sort]
		var hands := PortHands.of(mini(sort, 2))
		var heard := []
		var note := func(n: int) -> void: heard.append(n)
		_m.answered.connect(note)
		if sort < 3:
			await _held(hands, sort, heard)
		_ask(3)
		await _take(hands, sort, false)                      # too early
		_tell("%s: a press in the first rounds does not count" % name_of, [heard, _m.up], [[], true])
		for i in DEAF:
			await physics_frame
		for k in 2:
			await _to(hands, sort, k + 2)
		_tell("%s: the third is chosen" % name_of, _m._choice, 3)
		await _take(hands, sort, true)
		_tell("%s: the third is taken" % name_of, heard, [3])
		if sort < 3:                                         # it goes round: up from the first is the last
			_ask(4)
			for i in DEAF + 2:
				await physics_frame
			hands.way("up")
			await physics_frame
			await physics_frame
			hands.way("")
			await physics_frame
			_tell("%s: up from the first of four" % name_of, _m._choice, 4)
		else:
			_ask(2)
			for i in DEAF + 2:
				await physics_frame
			await _click(Vector2(5, 5))
			_tell("mouse: a click beside the clouds does nothing", [heard, _m.up], [[3], true])
		hands.rest()
		_m.close()
		_m.answered.disconnect(note)


## Cross goes down on a page of text, which ends it, and stays down while the question behind it is up, with the repeats Windows sends for a key: nothing is chosen.
func _held(hands: PortHands, sort: int, heard: Array) -> void:
	_m.start(1, [[0], [{who = 0, text = "Listen.", wait = -1, key = true}, {who = 0, text = "One\nTwo\nThree", wait = -1, key = true, choices = 3, mark = 0}]], func(_n: int) -> String: return "", 1)
	for i in 40:
		await physics_frame
	hands.button("cross", true)
	for i in 90:
		if PortHands.NAMES[sort] == "keyboard":
			var e := InputEventKey.new()
			e.physical_keycode = PortPad.KEYS["cross"][0]
			e.keycode = e.physical_keycode
			e.pressed = true
			e.echo = true
			_send(e)
		await physics_frame
	_tell("%s: cross held from the page before for 90 rounds takes nothing" % PortHands.NAMES[sort], [_m._page, heard, _m.up], [1, [], true])
	hands.button("cross", false)
	await physics_frame
	await physics_frame
	_m.close()


## The hand goes on to answer n.
func _to(hands: PortHands, sort: int, n: int) -> void:
	if sort == 3:
		var e := InputEventMouseMotion.new()
		e.position = root.get_final_transform() * _middle(n)
		_send(e)
		await physics_frame
		return
	hands.way("down")
	await physics_frame
	await physics_frame
	hands.way("")
	await physics_frame
	await physics_frame


## Takes the chosen one: cross, or a click on it. far: on the third, else on the first.
func _take(hands: PortHands, sort: int, far: bool) -> void:
	if sort == 3:
		await _click(_middle(3 if far else 1))
		return
	for on: bool in [true, false]:
		hands.button("cross", on)
		await physics_frame
		await physics_frame


## A click of the left button there.
func _click(at: Vector2) -> void:
	for on: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = root.get_final_transform() * at
		e.global_position = e.position
		e.pressed = on
		_send(e)
		await physics_frame
		await physics_frame


## Sends one event as the window would.
func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## The middle of cloud n in points of the picture, a little below, where the next one does not cover it.
func _middle(n: int) -> Vector2:
	var c := _m._look._clouds
	return c._flat.size / 2 + (c._clouds[n - 1].place + Vector2(128, 74)) * c._flat.unit()


## Every question of a talk on the disc: does each answer fit into its cloud, so that none has to fall back on paper? The menus of the makers do not, and are no clouds in the original either (text command 15.2).
func _all_fit(data: String) -> void:
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/text_answers.json")))
	var count := 0
	var wide := []
	for of in ["people", "scenes", "room_texts"]:
		for file in DirAccess.get_files_at(data.path_join("scripts/" + of)):
			var all: Variant = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/%s/%s" % [of, file])))
			if not all is Dictionary:
				continue
			for script: String in all:
				if not all[script] is Dictionary or not all[script].get("text") is Dictionary:
					continue
				var key := "%s%s:%s" % [{people = "p", scenes = "", room_texts = "r"}[of], file.get_basename(), script]
				for line: String in all[script]["text"]:
					var said: Array = all[script]["text"][line]
					for n in (said[1] as Array).size():
						var p: Dictionary = said[1][n]
						if not p.get("choices", 0) or int(p["mark"]) >= str(p["text"]).length():
							continue
						count += 1
						_m.start(1, [[0], [p]], func(_n: int) -> String: return "", 1, [], [], {"0": rows.get(key, {}).get(line, {}).get(str(n), [])})
						if not _m._look._clouds.up():
							wide.append("%s %s: %s" % [key, line, " / ".join(_m.answers())])
						_m.close()
	_tell("%d questions in talks, those without clouds" % count, wide, [])


## Window 9 has paper and pen as before.
func _paper() -> void:
	_ask(3, false, {ends = true})
	_tell("window 9: no clouds", _m._look._clouds.up(), false)
	_tell("window 9: paper", _m._look._paper != null, true)
	_m.close()


## Pictures of 2, 3 and 4 answers, from both sides, with something asked on the same page, in the size of the window.
func _pictures(to: String) -> void:
	for x: Array in [[2, false, ""], [3, false, ""], [4, false, ""], [3, true, ""], [2, false, "What do you think?"]]:
		_ask(x[0], x[1], {}, x[2])
		for i in 70:
			await physics_frame
		await process_frame
		await process_frame
		root.get_texture().get_image().save_png(to.path_join("clouds_%d%s%s.png" % [x[0], "_right" if x[1] else "", "_asked" if x[2] else ""]))
		_m.close()


## One result: what is, and what it should be.
func _tell(what: String, got: Variant, want: Variant) -> void:
	_wrong += int(got != want)
	print("%s  %s%s" % ["right" if got == want else "WRONG", what, "" if got == want else ": %s, should be %s" % [got, want]])
