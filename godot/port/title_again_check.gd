extends SceneTree
## Game over and back to the title as a player does it, over and over in one program:  --headless --fixed-fps 60 -s port/title_again_check.gd -- [TIMES]      (a window works as well)
## The field and the pages run by themselves and hear only keys. Three ways to the title: a fight on the road is lost, a fight ordered by a scene is lost (416.16), the menu is opened in a fight and
## "Back to the title" taken. From the title he goes on in turn with "Continue" and "New game", and the new game is played for a while.
## Each time one title may open and the lost game has to be gone, with everything in it; nothing may be freed twice or used when it is freed, and the memory may not grow.
## At the end the title is asked for ten times in a row by a hand that steps the lost game on, as a robot did until the memory was full: one title still.

const PATIENCE := 5400             # pictures he waits for anything
const HERE := "1f5"                # where the saved game stands
const GROWS := 6.0                 # MB a round may leave behind, once the stores are filled

## Notes every error of the engine and of the scripts.
class Ears:
	extends Logger
	var heard := []

	## An error, a warning or a fault in a script.
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor: bool, kind: int, _traces: Array[ScriptBacktrace]) -> void:
		if kind != ERROR_TYPE_WARNING and not "rendering/dummy" in file:      # the renderer without a picture has no materials to ask
			heard.append("%s %s:%d %s %s" % [function, file, line, code, rationale])

var data := ""                     # folder of the exported data
var mods: Mods
var ears := Ears.new()
var wrong := 0                     # how many tests failed
var cases := 0                     # how many were tried
var titles := 0                    # opened since it was last set to 0


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it, counts it.
func _say(right: bool, what: String) -> void:
	cases += 1
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## A key goes down and, a picture later, up.
func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
		await process_frame


## The title or the game that is there now, null = none.
func _find(kind: Variant) -> Node:
	for n in root.get_children():
		if is_instance_of(n, kind) and not n.is_queued_for_deletion():
			return n
	return null


## Pictures until it is so; every half second this key is pressed. false = it never came.
func _until(what: Callable, code := KEY_NONE) -> bool:
	for i in PATIENCE:
		if what.call():
			return true
		if code and i % 30 == 29:
			await _key(code)
		else:
			await process_frame
	return false


## The page that is on top.
func _top(page: PortPage) -> PortPage:
	while page.above:
		page = page.above
	return page


## Leads the cursor of a list to this line with the direction keys and takes it.
func _take(page: PortPage, line: String) -> bool:
	for i in 40:
		var to: int = page._entries.find(line) if page is PortMenu else page.list.texts.find_custom(func(t: Array) -> bool: return t[0] == line)
		if to < 0:
			return false
		if page.list.at == to:
			for k in 30:                                 # a page is deaf while its hand still moves
				await process_frame
			await _key(KEY_ENTER)
			return true
		await _key(KEY_DOWN if to > page.list.at else KEY_UP)
		for k in 12:
			await process_frame
	return false


## A fight against one Hunterwolf, by the rules of the wild.
func _on_the_road(f: PortField) -> void:
	var days := f.people.days
	days.back = f.people.room
	f.state.after = [0, 0]
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	days.against(1023, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true


## The fight with Valkyrie: the room begins the scene, the scene the fight.
func _in_a_scene(f: PortField) -> void:
	f.state.set_flag(0x305, 2, 1)
	for n: int in [0x3f5, 0x404, 0x411, 0x203]:
		f.state.flags[n] = 1
	f.enter("266", 1)


## Goes one of the three ways from a running game to the title.
func _to_title(f: PortField, way: String) -> void:
	if way == "scene":
		_in_a_scene(f)
	else:
		_on_the_road(f)
	if not await _until(func() -> bool: return f.fight != null and not f.fight.fighters.is_empty() and f.fight.led != null and not f.fight_scene, KEY_SPACE):
		_say(false, "%s: the fight begins" % way)
		return
	if way == "left":
		await _until(func() -> bool: return PortFightPause.may_open(f))
		await _key(KEY_T)
		await _until(func() -> bool: return f.page is PortMenu)
		for i in 60:
			await process_frame
		_say(f.page is PortMenu and await _take(f.page, "Quit"), "left: the menu opens in the fight, Quit is taken")
		await _until(func() -> bool: return f.page.above != null)
		for i in 30:
			await process_frame
		await _take(_top(f.page), "Back to the title")
		return
	f.fight.led.values.record["hp"] = 1
	f.fight.led.values.record["def"] = 0
	var lost := await _until(func() -> bool: return not is_instance_valid(f) or f._lost)
	_say(lost, "%s: the fight is lost" % way)


## From the title into a game, by "Continue" or "New game".
func _from_title(title: PortTitle, line: String) -> PortField:
	for i in 60:
		await process_frame
	_say(await _take(title, line), "the title takes \"%s\"" % line)
	if line == "New game":
		await _until(func() -> bool: return title.above != null)
		for i in 60:
			await process_frame
		await _take(title.above, "Start game")
	await _until(func() -> bool: return _find(PortField) != null and _find(PortTitle) == null)
	return _find(PortField)


## Everything in its order.
func _go() -> void:
	await process_frame
	OS.add_logger(ears)
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new("", false)
	PortField.silent = true
	PortSave.folder = "user://title_again_check"
	PortSave.cards = "user://no_card"
	PortSettings.kept_in = "user://title_again_settings.json"
	root.child_entered_tree.connect(func(n: Node) -> void: titles += int(n is PortTitle))
	var f := PortField.new()
	f.fights = true
	root.add_child(f)
	f.start(data, mods, "a3", 1)
	f.hand_out()
	f.state.party = [[1, false]]
	f.state.set_flag(0x3f5, 0, 1)
	f.state.clock += 9 * PortState.HOUR
	f.enter(HERE, 1)
	_say(PortSave.write(1, PortSave.take(f)) == "", "a game is saved")
	var times := int(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args() else 9
	var had := []
	for i in times:
		var way: String = ["road", "scene", "left"][i % 3]
		var line: String = ["Continue", "New game"][i % 2]
		titles = 0
		var old: WeakRef = weakref(f)
		await _to_title(f, way)
		f = null
		await _until(func() -> bool: return _find(PortTitle) != null, KEY_SPACE)
		for k in 120:
			await process_frame
		_say(titles == 1 and _find(PortField) == null and old.get_ref() == null, "%s: %d title, the game before is gone: %s" % [way, titles, old.get_ref() == null])
		var title: PortTitle = _find(PortTitle)
		if not title:
			break
		f = await _from_title(title, line)
		if not f:
			_say(false, "%s: no game came" % line)
			break
		var began := f.state.rounds
		for k in 300:
			await process_frame
		had.append(OS.get_static_memory_usage() / 1048576.0)
		_say(f.state.rounds > began + 200 and (line == "New game" or f.room.id == HERE), "%s: the game runs in %s, %.0f MB, %d nodes without a parent" % [line, f.room.id, had[-1], Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
		if line == "New game":                           # its opening goes on for minutes: out of the way before the next fight
			f.people.scripts.runs.clear()
			f.people.scene_over()
			f.people.message.close()
			f.state.flags[0] = 0
			f.state.flags[0x63] = 0
			f.enter(HERE, 1)
			for k in 60:
				await process_frame
	if had.size() >= 9:                                  # six rounds bring every way with every line once
		_say((had[-1] - had[-3]) / 2 < GROWS, "the memory stays: %s MB" % [had.map(func(x: float) -> int: return int(x))])
	if f:
		titles = 0
		for i in 10:
			f.to_title()
		await process_frame
		_say(titles == 1, "ten times asked in one round: %d title" % titles)
	_say(ears.heard.is_empty(), "no error on the way: %s" % [ears.heard.slice(0, 6)])
	print(preload("res://port/verdict.gd").line("title_again_check", cases, wrong))
	OS.kill(OS.get_process_id())
