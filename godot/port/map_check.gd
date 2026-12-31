extends SceneTree
## Does the map open with its button, know every area of every room, show names and floors, and take one from statue to statue?
##   Godot --headless --path godot -s port/map_check.gd

var _wrong := 0  # how many tests failed


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## One test; says something only when it failed.
func _is(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_wrong += 1
		print("WRONG %s: %s instead of %s" % [what, got, want])


## A key goes down and up.
func _press(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.pressed = down
		root.push_input(e)


## So many pictures.
func _wait(n: int) -> void:
	for i in n:
		await process_frame


## In every area the hand begins on his own place, and a sign takes it from there only if it lies within the radius of that place. Then the hand between two signs of one sort: the later one in the table counts (MenuMap_Step).
func _hand_stays(field: PortField) -> void:
	var state := field.state
	var kept := state.flags.duplicate()
	for n in 0x25:
		state.flags[PortMap.REGION + n] = 1
	var taken := []                                      # areas in which a sign takes the hand
	var named := []                                      # areas in which the plate does not name the room
	var pairs := 0                                       # signs that overlap
	for room: String in PortMap._areas:
		for a: Array in PortMap._areas[room]:
			state.vars[PortMap.HERE] = int(a[0])
			var m := PortMap.of(field)
			root.add_child(m)
			if m.own and m.under_hand != m.own and PortMap._place(m.own).distance_to(PortMap._place(m.under_hand)) >= m.own[3]:
				taken.append(a[0])
			if m.own and m._on_own and m.name_under() != PortPage.said(field.data, "rooms", field.room.id, ""):
				named.append(a[0])
			m.free()
	_is("the hand is drawn away from his own place", taken, [])
	_is("the name on his own place is not that of the room", named, [])
	state.vars[PortMap.HERE] = -1
	for here: int in [0, 1000]:
		state.vars[PortMap.HERE] = here
		var m := PortMap.of(field)
		root.add_child(m)
		m.own = []
		var signs := m.places.filter(func(p: Array) -> bool: return p[5] == PortMap.SIGN and m._seen(p) and not m._secret(p))
		for i in signs.size():
			for k in range(i + 1, signs.size()):
				m.hand_at = ((PortMap._place(signs[i]) + PortMap._place(signs[k])) / 2).floor()
				var on := signs.filter(m._near)
				if on.size() == 2 and on == [signs[i], signs[k]]:
					pairs += 1
					m.under_hand = []
					m._look_under()
					_is("of two signs", m.under_hand[0], signs[k][0])
		m.free()
	_is("there are signs that overlap", pairs > 0, true)
	state.flags = kept


## All tests, one after the other.
func _go() -> void:
	Engine.max_fps = 60
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	PortPage.look(data, null)
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a6", 1)
	await process_frame
	for i in 120:
		field._physics_process(1 / 60.0)
	_is("there", PortMap.there(data), true)
	var state := field.state
	var areas := 0
	for room: String in PortMap._areas:                  # the middle of each area lies in it, or in one before it
		for a: Array in PortMap._areas[room]:
			var s: Array = a[1]
			var middle := Vector3(s[7] * s[1] + s[8] * s[2] + s[9] * s[3] + s[10], s[11] * s[1] + s[12] * s[2] + s[13] * s[3] + s[14], s[15] * s[1] + s[16] * s[2] + s[17] * s[3] + s[18])
			state.vars[PortMap.HERE] = -1
			PortMap.note_place(state, data, room, middle)
			if state.vars[PortMap.HERE] < 0 or not PortMap._maps["world" if a[0] < 1000 else "town" if a[0] < 2000 else "floors"].any(func(p: Array) -> bool: return p[0] == a[0]):
				_wrong += 1
				print("WRONG area %s in room %s" % [a[0], room])
			areas += 1
	state.vars[PortMap.HERE] = 2005
	_is("may open", field.may_open_menu(), true)
	_press(KEY_TAB)
	var m := field.page as PortMap
	_is("opened by the button", m != null, true)
	if not m:
		OS.kill(OS.get_process_id())
	await _wait(40)
	_is("which", m.which, "floors")
	_is("floor", m.level, int(m.own[7]))
	_press(KEY_UP)
	await _wait(30)
	_is("a floor up", m.level, 1 if m.own[7] == -1 else int(m.own[7]) + 1)
	for way: Array in [[JOY_BUTTON_DPAD_UP, 1], [JOY_BUTTON_DPAD_DOWN, -1]]:      # each short press on a controller, more often than there are floors: it goes round and back
		var floors := [-2, -1, 1, 2, 3, 4, 5, 6]
		var at := floors.find(m.level)
		for i in 9:
			for down: bool in [true, false]:
				var e := InputEventJoypadButton.new()
				e.button_index = way[0]
				e.pressed = down
				Input.parse_input_event(e)
				await _wait(2)
			await _wait(30)
			at = wrapi(at + way[1], 0, floors.size())
			_is("floor after a press on a controller", m.level, floors[at])
	_press(KEY_C)
	await _wait(40)
	_is("back", m.hand_at, PortMap._place(m.own))
	_press(KEY_TAB)
	await _wait(40)
	_is("closed", field.page, null)
	for which: String in ["world", "town", "floors"]:
		for p: Array in PortMap._maps[which]:
			if p[5] in [2, 3] and not PortMap._maps.names[which][int(p[0]) % 1000]:
				_wrong += 1
				print("WRONG no name for %s of the map %s" % [p[0], which])
	await _hand_stays(field)
	state.vars[PortMap.HERE] = 8
	state.flags[PortMap.NO_MAP] = 0
	for n in [1, 2, 7]:
		state.flags[PortMap.FOUND + n] = 1
	state.flags[PortMap.REFUSES + 1] = 1
	field.set_meta("pages", true)
	field._travel_page(7)
	m = field.page as PortMap
	await _wait(30)
	_is("known", m.known.map(func(p: Array) -> int: return int(p[9])), [2, 1, 7])
	_press(KEY_TAB)
	_is("chosen while the hand is on its way", m.chosen, [])
	await _wait(20)
	_is("the next that does not refuse", int(m.chosen[9]) if m.chosen else 0, 2)
	_press(KEY_ENTER)
	await _wait(40)
	_is("answer", field.people._windows.get(18), 4)
	print("%d areas; %d WRONG" % [areas, _wrong])
	OS.kill(OS.get_process_id())
