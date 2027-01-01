extends "res://port/window_wander.gd"
## Is anything of the game before still there after "Back to the title" and New Game, Continue or Load? A game is begun in the program that was just started, and everything it holds is written down;
## then somebody plays other games for a while, and the same game is begun again: both must hold the same.
##   --headless --fixed-fps 60 -s port/second_game_check.gd -- [new | saved | cards] [from=title | from=game] [rounds=N] [all]        one kind in one program: only the first game is fresh
## from=game: the second time it is loaded out of the running game. all: also tells what differs by chance.

const WAITS := 200                 # rounds after the beginning, then it is written down
const DEEP := 40                   # steps from the field to a value, at most
const MOST := 3000000              # values
## Stores: what they hold is read once for the whole program, so it only grows. In the last line what is not looked at before it is set anew: the numbers the scripts of fighters share
## and the clock of a fight (both new with PortBrain.begin_fight), the picture of the last press, how the camera of the last sign was turned, and the running number by which the drawing order knows who was made later (PortFigureOrder): figures kept from the game before have theirs, so it must not begin again.
const NOT_COMPARED := ["_kept", "_all", "_orders_of", "_dyes", "_none", "_trees", "_tasks", "_read", "_files", "_known", "_known_floors", "_known_bodies", "_records", "_first", "_places", "_figures", "_lengths", "_of", "_glides",
		"_pictures", "_abilities", "_shader", "_in_fights", "_held", "_start", "_more", "_names", "_words", "_words_of", "_levels", "_bodies", "_tracks", "_blends", "_goals", "_open", "_attacks", "_high", "_most", "_icons", "_maps",
		"_areas", "_texts", "_quick", "_infos", "_keys", "_timed", "_widths", "_born_on", "_faces", "_films", "_kinds", "_table", "_fixed", "_rooms", "_called", "_bright", "_blank", "_look", "_over", "_glassy", "_plain", "_fading", "_deep_shaders", "_shallow_shaders", "_two_sided",
		"known", "commands", "folder", "unknown", "spent", "stepped", "_heard", "_pressed", "_tapped", "_soft_shader", "_covers", "_node", "_panned", "_steps", "_seen_too", "_skins", "_have", "_by_file", "_joined", "_looked_in", "_joined_from", "_fights_ready", "_to_lay", "_alone", "made", "painted", "found", "_bytes", "_sent", "_sent_in", "_fields", "_there",
		"event", "r", "kept", "clock", "_button_in", "_looked", "_count"]

## Running numbers of one script only: another script may have a variable of that name that has to be the same.
const NUMBERS_OF := {"page.gd": ["_owed"], "room_lamps.gd": ["_changes", "_state_is", "_near_is"], "stage_ahead.gd": ["_here"]}

var _seen := {}                    # objects that are written down already
var _out := {}                     # way to a value -> the value
var _wrong := 0


## Begins, writes down, plays, begins again, compares.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	PortSave.folder = "user://second_game"
	PortSave.cards = data.path_join("hunt/card")
	PortSettings.kept_in = "user://second_game_settings.json"
	DirAccess.make_dir_recursive_absolute(PortSave.folder)
	for file in DirAccess.get_files_at(PortSave.folder):
		DirAccess.remove_absolute(PortSave.folder.path_join(file))
	watch = PortWindowWatch.of(self)
	var kind: String = args[0] if args else "new"
	var rounds := 6000
	for a in args:
		if a.begins_with("rounds="):
			rounds = int(a)
	p = PortByHand.of(self, 0)
	p.dice = dice
	dice.seed = 1
	PortTitle.open(root, data, mods)
	await p.round_(90)
	await _begins(kind, false)
	var fresh := await _written()
	var usual := PortSettings.now.duplicate()
	await _plays(rounds)
	var in_game := "from=game" in args and kind != "new"
	if not in_game:
		for i in 600:
			if p.field() and p.field().may_open_menu():
				break
			await p.goes_on()
		if p.field():
			p.field().to_title()
		await p.round_(90)
	PortSettings.now = usual                             # those are the player's, whatever game he plays, and he may have changed them meanwhile
	PortSettings.apply()
	await _begins(kind, in_game)
	var used := await _written()
	_compares(fresh, used, "all" in args)
	print("second_game_check %s%s: %d WRONG" % [kind, " out of the running game" if in_game else "", _wrong])
	OS.kill(OS.get_process_id())


## Begins this kind of game, always with the same chance.
func _begins(kind: String, in_game: bool) -> void:
	var title: PortTitle = null
	for c in root.get_children():
		if c is PortTitle and not c.is_queued_for_deletion():
			title = c
	seed(7)
	dice.seed = 7
	var d := {}
	if kind != "new":
		var all := PortSaveOriginal.files(PortSave.cards)
		d = JSON.parse_string(JSON.stringify(PortSaveOriginal.read(all[4 % all.size()], data)))
		if kind == "saved":                                  # a game of the port with everything
			d = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("user://used_first.json"))) if _out else await _made(title)
	if in_game:
		PortSave.go_on(root, d, data, mods, p.field())
	elif kind == "new":
		title._new_game()
	elif title:
		title._go_on(d)
	else:
		PortTitle.open(root, data, mods)._go_on(d)
	seed(7)
	await p.round_(WAITS)


## Not used yet by a game of its own: the first card, written and read as the port does it.
func _made(_title: PortTitle) -> Dictionary:
	var all := PortSaveOriginal.files(PortSave.cards)
	var d: Dictionary = PortSaveOriginal.read(all[all.size() - 1], data)
	var file := FileAccess.open("user://used_first.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(d))
	file.close()
	return JSON.parse_string(JSON.stringify(d))


## Another game with everything: fights, links, films, far rooms, pages, a night; it is left wherever it is.
func _plays(rounds: int) -> void:
	if p.field():
		p.field().to_title()
	await p.round_(60)
	for c in root.get_children():
		if c is PortTitle and not c.is_queued_for_deletion():
			(c as PortTitle)._new_game()
	var f := p.field()
	_rich = true
	f.set_meta("pages", true)
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.enter("a3", 1)
	knows_all(f)
	f.state.set_flag(0, 1, 0)
	var until := p.rounds + rounds
	while p.rounds < until:
		if p.field() and p.field().may_open_menu() and _chance(10):
			p.field()._through(["151", "18a", "24d", "a5", "86", "16c"][dice.randi() % 6], 1)
			await p.round_(80)
		await _one(p.field())
	p.hands.rest()
	PortTurbo.turn(false)
	await p.round_(5)
	print("played: %s; at the end %s" % [did, p.where()])


## Everything the running game holds, and what the program holds beside it.
func _written() -> Dictionary:
	await p.round_()
	_seen = {}
	_out = {}
	var f := p.field()
	_put("field", f)
	for name in Array(DirAccess.get_files_at("res://port")) + Array(DirAccess.get_files_at("res://")):
		if name.get_extension() != "gd" or name.ends_with("_check.gd"):
			continue
		var from := load(("res://port/" if FileAccess.file_exists("res://port/" + name) else "res://") + name) as GDScript
		for v: Dictionary in from.get_property_list():
			if v.name in ["script", "script/source"] or v.name in NOT_COMPARED or v.name in NUMBERS_OF.get(name, []):
				continue
			var x: Variant = from.get(v.name)
			if x is Dictionary or x is Array:                # what is read once and kept; its size at least
				_out["static %s %s" % [name, v.name]] = str(x).left(300) if _small(x) else "large"
			else:
				_out["static %s %s" % [name, v.name]] = _said(x)
	for i in AudioServer.bus_count:
		_out["bus %d" % i] = "%s %.1f dB, mute %s, to %s, %d effects" % [AudioServer.get_bus_name(i), AudioServer.get_bus_volume_db(i), AudioServer.is_bus_mute(i), AudioServer.get_bus_send(i), AudioServer.get_bus_effect_count(i)]
	_out["engine"] = "time scale %s, %d rounds a second, at most %d a picture, paused %s, mouse %d" % [Engine.time_scale, Engine.physics_ticks_per_second, Engine.max_physics_steps_per_frame, paused, Input.mouse_mode]
	_out["root"] = root.get_children().map(func(n: Node) -> String: return "%s %s" % [n.get_class(), n.get_script().resource_path.get_file() if n.get_script() else ""])
	for k: String in ["ambient_light_color", "background_color"]:
		if f and f.get_viewport().world_3d.environment:
			_out["world " + k] = str(f.get_viewport().world_3d.environment.get(k))
	print("written down: %d values, %s" % [_out.size(), p.where()])
	return _out


## A list short enough to be compared.
static func _small(x: Variant) -> bool:
	return x.size() < 20


## A value that is no list, in words.
static func _said(x: Variant) -> String:
	if typeof(x) == TYPE_OBJECT and not is_instance_valid(x):
		return str(null)                                 # what is gone counts as nothing: whoever reads it asks whether it is still there
	if x is Callable:
		return "call of " + str((x as Callable).get_method())
	if x is Object:
		return (x.get_script() as Script).resource_path.get_file() if x.get_script() else x.get_class()
	if x is float:
		return "%.2f" % x
	if x is Vector3 or x is Vector2 or x is Transform3D or x is Basis or x is Quaternion or x is Color:
		return str(x.snapped(Vector3.ONE * 0.1)) if x is Vector3 else str(x)
	return str(x).left(120)


## Writes down this and all it leads to, each object once, the nearest way first.
func _put(first: String, x0: Variant) -> void:
	var left: Array = [[first, x0, 0]]
	var at := 0
	while at < left.size() and _out.size() < MOST:
		var way: String = left[at][0]
		var x: Variant = left[at][1]
		var deep: int = left[at][2]
		left[at] = null
		at += 1
		if deep > DEEP:
			continue
		if x is Array and way.ends_with("_ahead._stage._coming"):      # which rooms wait has to be the same, not in which order: that hangs on when the disc was done with the scene
			x = x.duplicate()
			x.sort()
		if x is Array:
			_out[way + " size"] = x.size()
			for i: int in mini(x.size(), 400):
				left.append(["%s[%d]" % [way, i], x[i], deep + 1])
		elif x is Dictionary:
			_out[way + " size"] = x.size()
			var n := 0
			for k: Variant in x:
				n += 1
				if n > 1500:
					break
				left.append(["%s{%s}" % [way, _said(k)], x[k], deep + 1])
		elif x is Object and is_instance_valid(x):
			_out[way] = _said(x)
			if _seen.has(x.get_instance_id()) or x is Script or x is Mods or x is PortMoves or x is PortKnown:
				continue
			_seen[x.get_instance_id()] = true
			if x is CanvasItem or x is Node3D:
				_out[way + " seen"] = x.visible
			if x is CanvasItem:
				_out[way + " modulate"] = str(x.modulate)
			if x is Light3D:
				_out[way + " light"] = "%s %.3f" % [x.light_color, x.light_energy]
			if x is AudioStreamPlayer:
				_out[way + " plays"] = "%s %s %.1f" % [x.playing, x.bus, x.volume_db]
			if x is Node:
				_out[way + " children"] = x.get_child_count(true)
				if not x is Skeleton3D and not x is MeshInstance3D:
					for c in x.get_children(true):
						left.append(["%s/%s%d" % [way, _said(c), c.get_index(true)], c, deep + 1])
			if x.get_script():
				var numbers: Array = NUMBERS_OF.get((x.get_script() as Script).resource_path.get_file(), [])
				for v: Dictionary in x.get_property_list():
					if v.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and not v.name in numbers:
						left.append(["%s.%s" % [way, v.name], x.get(v.name), deep + 1])
		else:
			_out[way] = _said(x)


## Tells what differs, the shortest ways first: they are the nearest to the cause. A kind of value (numbers in the way left out) is told once.
func _compares(a: Dictionary, b: Dictionary, all: bool) -> void:
	var kinds := {}
	var number := RegEx.create_from_string("[0-9]+")
	for way: String in a.keys() + b.keys():
		if a.get(way) == b.get(way) and a.has(way) == b.has(way):
			continue
		if not all and (way.ends_with(".maker") or way.begins_with("field._ahead._stage._to_order") or way.begins_with("field._ahead._stage._seen") or way.begins_with("static pad.gd") or way.begins_with("bus ") or way.ends_with("._here_of") or way in ["field.game", "field._tell._left"] or way.ends_with(".seen") or "face._blink" in way or "face._shapes" in way or "._turns[" in way and way.ends_with("][6]")):
			# An own number of an object; who holds which controller; a free bus gets its volume when a sound takes it; a count of changes in the whole program; when the next blink comes is chance.
			# Whom to read ahead, and which scenes were looked at for it: a fresh program still waits for the disc there. The mark of a game has the time of day in it; a note on the screen and where a part was last drawn, between two rounds, go by the clock of the pictures.
			continue
		var kind := number.sub(way, "#", true)
		if not kinds.has(kind):
			kinds[kind] = [0, way, str(a.get(way, "not there")).left(110), str(b.get(way, "not there")).left(110)]
		kinds[kind][0] += 1
	var order := kinds.keys()
	order.sort_custom(func(x: String, y: String) -> bool: return x.length() < y.length())
	for k: String in order.slice(0, 400):
		print("  differs %d: %s | fresh: %s | used: %s" % kinds[k])
	_wrong += kinds.size()
