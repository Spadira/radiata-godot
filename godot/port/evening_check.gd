extends "res://port/leak_check.gd"
## How much memory does a long evening take? The same round twice in one game that goes on: many rooms, ten fights, scenes, pages. The first time fills the stores; what the second one adds stays behind.
## Needs a picture, for only then pictures, meshes and noises are there:  --rendering-driver opengl3 --position 4000,4000 --resolution 640x480 --fixed-fps 60 -s port/evening_check.gd
## [-- short [turns=N] | all]        short: a third of it; turns: how often, else twice; all [from=N] [to=N]: once through every room there is instead, to see how large the stores become

const KEPT := {1: 8.0, 2: 50.0}     # MB the last round may add: of Godot's memory, of the graphics card. There one map of shadows more or less is 34 already (shade.gd)
const SCENES := [[413, 2], [502, 29], [753, 8], [500, 1], [800, 2]]      # file and number
const HEAD := "%-22s %8s %8s %8s %8s %8s %8s %8s"

var _against := [1012, 1039, 1022]     # whom the next fight is against


## The round twice, or all rooms once.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	PortField.silent = true
	PortSettings.kept_in = "user://evening_settings.json"
	PortMap.there(data)
	await _new_game()
	print(HEAD % ["", "process", "Godot", "video", "nodes", "alone", "objects", "resources"])
	_say("the game has begun")
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms"))).filter(func(id: String) -> bool: return FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % id)))
	if "all" in OS.get_cmdline_user_args():
		var first := 0
		for a in OS.get_cmdline_user_args():
			if a.begins_with("from="):
				first = int(a.trim_prefix("from="))
			elif a.begins_with("to="):
				rooms = rooms.slice(0, int(a.trim_prefix("to=")))
		for i in range(first, rooms.size()):
			await _room(rooms[i], 12)
			if i % (100 if not first else 10) == 9:
				_say("%d rooms" % (i + 1))
				_waiting()
				_card()
		_say("%d rooms" % rooms.size())
		_print_stores({})
		_how_large()
		await _new_game()
		_say("another game")
		OS.kill(OS.get_process_id())
		return
	var few := 3 if "short" in OS.get_cmdline_user_args() else 1
	var ends := []
	var stores := {}
	var turns := 2
	for a in OS.get_cmdline_user_args():
		if a.begins_with("turns="):
			turns = maxi(int(a.trim_prefix("turns=")), 2)
	for turn in turns:
		print("round %d" % (turn + 1))
		dice.seed = 1
		seed(1)
		f.state.clock = 12 * PortState.HOUR
		_link = 0
		_turn = 0
		var some := range(0, rooms.size(), rooms.size() / (66 / few)).map(func(i: int) -> String: return rooms[i])
		for i in some.size():
			await _room(some[i], 60)
			if i % 22 == 21 or i == some.size() - 1:
				_say("%d rooms" % (i + 1))
		await _round_of_fights(10 / few)
		for s: Array in SCENES.slice(0, SCENES.size() / few):
			await _scene_of(s[0], s[1])
		_say("scenes")
		for i in 3:
			await _pages()
		await _room("a3", 60)
		ends.append(_say("pages"))
		var had := _stores_now()
		if turn:
			_print_stores(stores)
		stores = had
	print("the process: the last round adds %.1f MB; the driver of the graphics card keeps and gives back as it likes, so this is no verdict" % (ends[-1][0] - ends[-2][0]))
	for i in [1, 2]:
		var more: float = ends[-1][i] - ends[-2][i]
		var bad: bool = more > KEPT[i]
		wrong += int(bad)
		print("%s  %s: the last round adds %.1f MB" % ["WRONG" if bad else "right", ["", "Godot", "graphics card"][i], more])
	await _new_game()
	_say("another game")
	print(preload("res://port/verdict.gd").line("evening_check", 2, wrong, "kinds of memory"))
	OS.kill(OS.get_process_id())


## Goes through a door into this room, as a player does, and stays for some rounds. Scenes that begin there are cut off.
func _room(id: String, rounds: int) -> void:
	f._through(id, 1)
	for i in 200:
		if f.room.id == id:
			break
		await physics_frame
	await _rounds(rounds)
	if f.room.id != id:
		f.enter(id, 1)
	f.people.scripts.runs.clear()
	f.people.scene_over()


## Fights against creatures of all kinds, each with something else going on in it.
func _round_of_fights(many: int) -> void:
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/creatures.json")))
	var whom := all.keys().map(func(k: String) -> int: return int(k)).filter(func(n: int) -> bool: return n > 1000 and PortPeople.figure_of(data, n, 1) != "")
	for i in many:
		_against = range(3).map(func(k: int) -> int: return whom[(i * 3 + k) * whom.size() / (many * 3)])
		await _fight(["nothing", "film", "links", "ailments"][i % 4])
		if i % 5 == 4 or i == many - 1:
			_say("%d fights" % (i + 1))


## As in leak_check, but against whom this round wants.
func _begins() -> bool:
	var days := f.people.days
	for one: int in [1, 2, 47]:
		days.party(one, 1, false)
	days.back = f.people.room
	days.fight = {room = 0x16c, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = PortFightEnd.USUAL}
	for i in 3:
		days.against(_against[i], i, PackedInt64Array([160 + i, 20, 1]))
	days.fighting = true
	for i in 300:
		if f.fight:
			break
		await physics_frame
	await _rounds(60)
	if not f.fight:
		_bad("no fight against %s" % [_against])
		return false
	for o in f.fight.fighters:
		if not o.side:
			o.values.record["hp"] = o.values.most_hp()
	return true


## A scene from its beginning, talked through, for at most 2,500 rounds.
func _scene_of(file: int, number: int) -> void:
	f.enter("a3", 1)
	f.people.play_scene(file, number)
	for i in 2500:
		if not f.people.scripts.running(1, -1):
			break
		if i % 12 == 0:
			f.press_talk()
		await physics_frame
	f.people.scripts.runs.clear()
	f.people.days.fighting = false
	f.people.scene_over()
	f.enter("a3", 1)
	await _rounds(30)


## One line of what there is now: MB of the process, of Godot's own memory and of the graphics card, nodes, nodes without a parent, objects, resources.
func _say(what: String) -> Array:
	var said := []
	OS.execute("powershell", ["-NoProfile", "-Command", "(Get-Process -Id %d).PrivateMemorySize64" % OS.get_process_id()], said)
	var now := [int(str(said[0])) / 1048576.0 if said else 0.0, OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0]
	for k: int in [Performance.OBJECT_NODE_COUNT, Performance.OBJECT_ORPHAN_NODE_COUNT, Performance.OBJECT_COUNT, Performance.OBJECT_RESOURCE_COUNT]:
		now.append(Performance.get_monitor(k))
	print(HEAD % ([what] + now.map(func(x: float) -> String: return "%.0f" % x)))
	return now


## The rooms that were read ahead and wait, with the MB of their pictures, and the one he is in.
func _waiting() -> void:
	var line := PackedStringArray(["here %s %.0f MB" % [f.room.id, _sum([f.room])[1]]])
	for key: String in PortStock._tasks:
		if key.begins_with("room ") and PortStock._tasks[key][1]:
			line.append("%s %.0f MB" % [key.get_slice(" ", 1), _sum(PortStock._tasks[key][1])[1]])
	print("   rooms: %s; %d files read and not asked for, %d sets of movements, %d figures" % [", ".join(line), PortKnown._tasks.size(), PortMoves._tasks.size(), PortStock._tasks.size() - line.size() + 1])


## What the graphics card holds, MB: pictures and corners as Godot counts them; the pictures on everything that is in the tree; and every view of its own with its size.
func _card() -> void:
	var views := PackedStringArray()
	for v: SubViewport in root.find_children("*", "SubViewport", true, false):
		views.append("%s %s%s shadows %d" % [v.name if v.get_script() == null else v.get_script().resource_path.get_file(), v.size, " half floats" if v.use_hdr_2d else "", v.positional_shadow_atlas_size])
	print("   card: %.0f MB of pictures, %.0f of them on what is there, %.0f of corners; views: %s" % [Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
			_sum([root])[1], Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, ", ".join(views)])


## How much of Godot's memory some stores take: they are emptied one after the other. Only at the very end.
func _how_large() -> void:
	for what: Array in [["files read and not asked for", PortKnown._tasks], ["movements not asked for", PortMoves._tasks], ["blows not asked for", PortBlows._tasks]]:
		for k: Variant in what[1]:
			PortStock.wait(what[1][k][0])
		var were := OS.get_static_memory_usage()
		var many: int = what[1].size()
		what[1].clear()
		print("   %s: %d, %.1f MB" % [what[0], many, (were - OS.get_static_memory_usage()) / 1048576.0])
	for what: Array in [["scripts of people of this game", [f.people._own]], ["particles", [PortParticles._files, PortKnown._all]], ["movements", [PortMoves._read]]]:
		var were := OS.get_static_memory_usage()
		for one: Dictionary in what[1]:
			for k: Variant in one.keys():
				if one != PortKnown._all or "/particles/" in k:
					one.erase(k)
		print("   %s: %.1f MB" % [what[0], (were - OS.get_static_memory_usage()) / 1048576.0])


## Every store of the game, the static ones and the noises of this game: name -> [values in it, MB of the pictures in it].
func _stores_now() -> Dictionary:
	var out := {"sound.gd _streams": [f.people.sound._streams.size(), 0.0], "people.gd _own": _sum(f.people._own)}
	for name: String in Array(DirAccess.get_files_at("res://port")).map(func(n: String) -> String: return "port/" + n) + Array(DirAccess.get_files_at("res://")):
		if name.get_extension() != "gd" or name.ends_with("_check.gd"):
			continue
		var from := load("res://" + name) as GDScript
		for v: Dictionary in from.get_property_list():
			var x: Variant = from.get(v.name)
			if x is Array or x is Dictionary:
				var n := _sum(x)
				if n[0] > 0:
					out["%s %s" % [name.get_file(), v.name]] = n
	return out


## How many values a list holds, all the way down, and how large the pictures in it are.
static func _sum(x: Variant) -> Array:
	var left: Array = [x]
	var n := 0
	var bytes := 0
	var seen := {}
	while left:
		var one: Variant = left.pop_back()
		n += one.size()
		for e: Variant in (one if one is Array else one.values()):
			if e is Array or e is Dictionary:
				left.append(e)
			elif e is Texture2D and not seen.has(e):
				seen[e] = true
				bytes += e.get_width() * e.get_height() * 4
			elif e is Node and is_instance_valid(e):
				for o: MeshInstance3D in e.find_children("*", "MeshInstance3D", true, false):
					for s in o.mesh.get_surface_count():
						var m := o.get_surface_override_material(s) as ShaderMaterial
						var p := m.get_shader_parameter("picture") as Texture2D if m else null
						if p and not seen.has(p):
							seen[p] = true
							bytes += p.get_width() * p.get_height() * 4
	return [n, bytes / 1048576.0]


## The stores that have become larger since then, or with nothing to compare with the largest.
func _print_stores(then: Dictionary) -> void:
	var now := _stores_now()
	var names := now.keys().filter(func(k: String) -> bool: return now[k][0] > then.get(k, [0, 0])[0] or now[k][1] > then.get(k, [0, 0])[1])
	names.sort_custom(func(a: String, b: String) -> bool: return now[a][0] - then.get(a, [0, 0])[0] > now[b][0] - then.get(b, [0, 0])[0])
	print("stores%s: values and MB of pictures" % (" that grew in this round" if then else ""))
	for k: String in names.slice(0, 45):
		print("   %-32s %9d (+%d) %7.1f (+%.1f)" % [k, now[k][0], now[k][0] - then.get(k, [0, 0])[0], now[k][1], now[k][1] - then.get(k, [0.0, 0.0])[1]])
