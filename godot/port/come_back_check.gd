extends SceneTree
## Where Jack stands when a scene or the end of a fight brings him into a room (command 1c Cmd1c_Return 002ca520, Room_Start 00274430, Field_AfterFight 00384b90, People_NewDay 00383720).
## Points 424 to 427 of docs/differences.md. Run: --headless -s port/come_back_check.gd

const PLACE := Vector3(145, 0, -6)  # cm; where scene 706.8 sets him free, in room 148
const TURN := -1.5708              # radians, which way he looks there
const HERE := "a3"                 # where the fight begins
const MARK := 0x1ffe               # flag nothing in the game uses; the script 0 made for this check takes it back

var wrong := 0                     # faults
var f: PortField


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## A new game that is moved by hand, not by the engine's rounds; then every case.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://come_back_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortTitle.open(root, data, Mods.new(data.path_join("../mods"), false))._new_game()
	for c in root.get_children():
		if c is PortField:
			f = c
	f.set_physics_process(false)
	f.set_process(false)
	f.people.show_figures = false
	_quiet()
	_command()
	_night()
	_map()
	await _scene("after a fight", true)
	await _scene("after a door", false)
	await _after_fight(false)
	await _after_fight(true)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Nothing runs and nobody leads him.
func _quiet() -> void:
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.state.clock = 12 * PortState.HOUR


## A line of the answer: right, or WRONG and counted.
func _say(good: bool, text: String) -> void:
	wrong += int(not good)
	print("%s  %s" % ["right" if good else "WRONG", text])


## A number with a fraction as the 32 bits of a script.
func _bits(x: float) -> int:
	var b := PackedByteArray([0, 0, 0, 0])
	b.encode_float(0, x)
	return b.decode_u32(0)


## Command 1c itself: bit 0 room, 1 way in, 2 place, 3 angles.
func _command() -> void:
	var p := f.people
	var r := PortScripts.open([0, 0, 0], 1, 0, 1)
	var cases := [                                       # [name, bits, words, room, way in, place, turn] afterwards; before: room 7, way 5, place (1, 2, 3), turn 1
		["room", 1, [0x148 | 9 << 16], 0x148, 5, Vector3(1, 2, 3), 1.0],
		["way", 2, [0x148 | 9 << 16], 7, 9, Vector3(1, 2, 3), 1.0],
		["way out of a variable", 2, [1003 << 16], 7, 12, Vector3(1, 2, 3), 1.0],
		["the script's own place", 2, [1011 << 16], 7, 0, Vector3(40, 50, 60), 0.0],
		["place alone", 4, [_bits(757), _bits(-401), _bits(-851)], 7, 5, Vector3(757, -401, -851), 0.0],
		["angles alone", 8, [_bits(0), _bits(1.5), _bits(0)], 7, 5, Vector3.ZERO, 1.5],
		["room, place and angles", 13, [0x148, _bits(145), _bits(0), _bits(-6), _bits(0), _bits(TURN), _bits(0)], 0x148, 5, PLACE, TURN]]
	for c: Array in cases:
		p.days.back = 7
		p.way_in = 5
		p.back_at = Vector3(1, 2, 3)
		p.back_turn = 1.0
		r.vars[3] = 12
		r.place = Vector3(40, 50, 60)
		p.command(0x1c, c[1], PackedInt64Array(c[2]), r)
		var good: bool = p.days.back == c[3] and p.way_in == c[4] and p.back_at.is_equal_approx(c[5]) and absf(p.back_turn - c[6]) < 0.001
		_say(good, "command 1c, %s: room %x, way in %d, %s, turn %.2f" % [c[0], p.days.back, p.way_in, p.back_at, p.back_turn])
	p.days.back = -1


## The map notes where he stands, as the menu does (Program_ToMenu).
func _map() -> void:
	f.people.way_in = 5
	f.people.back_at = Vector3(1, 2, 3)
	f.open_map()
	_say(f.people.way_in == 0 and f.people.back_at.is_equal_approx(f.jack.at), "the map: way in %d, he comes back to %s" % [f.people.way_in, f.people.back_at])
	if f.page:
		f.page.close(null)


## What everybody is doing now (value 11 hex) ends with the day.
func _night() -> void:
	f.people._book.get_or_add(0x72, {})[0x11] = 3
	f.people.days.new_day()
	_say(f.people._book[0x72].get(0x11, 0) == 0, "a new day: value 11 hex of person 72 is %d" % f.people._book[0x72].get(0x11, 0))


## Scene 706.8 to its end; then his place, and whether the stick moves him. fight = the place of a fight is noted before, else a way in.
func _scene(name: String, fight: bool) -> void:
	_quiet()
	f.enter("12f", 1)
	if fight:
		f.people.note_here()
	else:
		f.people.way_in = 0
		f.people._note_way_in(1, PortScripts.open([0, 0, 0], 1, 0, 1))
	f.people.play_scene(706, 8, false)
	var i := 0
	while i < 30000 and (f.state.flags[0] or f.people.scripts.running(1, -1)):
		i += 1
		await _round(i)
	for k in 180:
		await _round(1)
	var at := f.jack.at
	var end := f.room.id
	var right_place := at.distance_to(PLACE) < 5 and absf(wrapf(f.jack.heading - TURN, -PI, PI)) < 0.1
	var far := 0.0                                       # cm he gets to with the stick in eight directions
	for k in 8:
		f.hand = Vector2.from_angle(k * TAU / 8)
		for n in 30:
			await _round(1)
		if f.room.id != end:                             # he stood in a door and went through it
			far = INF
			break
		far = maxf(far, at.distance_to(f.jack.at))
	f.hand = Vector2.ZERO
	_say(end == "148" and (right_place or not fight) and far > 50, "scene 706.8 %s: after %d rounds in %s at %s, then walks %.0f cm" % [name, i, end, at.snappedf(1), far])


## One round of the game; every sixth time the button for talking.
func _round(i: int) -> void:
	f._talk = i % 6 == 0
	f._physics_process(1.0 / 60)
	if f._busy or i % 60 == 0:
		await process_frame


## A fight in room a3, won at once. With a scene waiting script 0 of the room is not run before it (its flag stays), without one it is.
## The room gets a script 0 of its own for that: what the real one takes back is taken back without it, too (Room_SetSkipFlags). He stands where he stood.
func _after_fight(scene: bool) -> void:
	_quiet()
	f.enter(HERE, 1)
	for i in 300:
		await _round(1)
	_quiet()
	var at := f.jack.at
	var days := f.people.days
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	f._between()
	f.state.after = [706, 8] if scene else [0, 0]
	var scripts := f.people.scripts_of_room(HERE.hex_to_int())
	var real: Array = scripts["0"]
	scripts["0"] = real.slice(0, 3) + [0x80000110, MARK, 0]      # takes the mark back and ends
	f.state.flags[MARK] = 1
	var began := f.fight != null
	f._leave_fight()
	f._between()                                         # the fight is over
	var kept := f.state.flags[MARK] == 1
	scripts["0"] = real
	f.state.flags[MARK] = 0
	_say(began and kept == scene and f.jack.at.distance_to(at) < 5, "after a fight %s: began %s, script 0 of the room %s, %.0f cm from where he stood" % ["with a scene waiting" if scene else "without a scene", began, "was left out" if kept else "ran", f.jack.at.distance_to(at)])
