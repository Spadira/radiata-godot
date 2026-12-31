extends SceneTree
## What the memory of a running room is made of:  godot --headless -s port/memory_look.gd -- ROOM|all:N MINUTES
## all:12 = every twelfth room, ten seconds of game time in each, so six rooms a minute, and round again when they are through.
## One line for each minute of game time: static memory, objects, nodes, and how much the caches that are never emptied hold.
## At the beginning, the middle and the end also the objects by class and the variable that holds them, the most first.

var _seen := {}                    # number of an object -> true: counted already
var _many := {}                    # class or script, and the variable it was found by -> how many


## One room, or a new one every ten seconds, for so many minutes of the game; what is held is counted at the beginning, in the middle and at the end.
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms"))).filter(func(id: String) -> bool: return FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % id)))
	rooms = range(0, rooms.size(), maxi(a[0].get_slice(":", 1).to_int(), 1)).map(func(i: int) -> String: return rooms[i])
	var tour := a[0].begins_with("all")
	print("rooms: %d" % rooms.size())
	var next := 0                                        # room of the tour
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3" if tour else a[0], 1)
	field.hand_out()
	for m in int(a[1]) + 1:
		var moves := 0
		for k: Variant in PortMoves._read:
			var v: Variant = PortMoves._read[k]
			moves += v.size() if v is Dictionary or v is Array else 1
		print("minute %d: %.1f MB, %d objects, %d nodes, %d without a parent, %d resources | sets of movements %d with %d moves, trees %d, held %d, files known %d, bodies %d, being read %d, noises %d" % [m, OS.get_static_memory_usage() / 1e6,
			Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
			PortMoves._read.size(), moves, PortMoves._trees.size(), PortMoves._held.size(), PortKnown._all.size(), PortStock._bodies.size(), PortStock._tasks.size(), field.people.sound._streams.size()])
		if m in [0, int(a[1]) / 2, int(a[1])]:
			_seen.clear()
			_many.clear()
			_walk(field, "field")
			for held: Array in [[PortStock._tasks, "being read"], [PortStock._bodies, "bodies"], [PortMoves._read, "movements"], [PortMoves._tasks, "movements being read"], [PortKnown._tasks, "files being read"], [PortKnown._all, "files"]]:
				_walk(held[0], held[1])
			var keys := _many.keys()
			keys.sort_custom(func(x: String, y: String) -> bool: return _many[x] > _many[y])
			print("   ", keys.slice(0, 14).map(func(k: String) -> String: return "%s %d" % [k, _many[k]]))
		for i in 3600:
			field._physics_process(1 / 60.0)
			if tour and i % 600 == 0:
				field.enter(rooms[next % rooms.size()], 1)
				next += 1
			if i % 600 == 0:
				await process_frame
	OS.kill(OS.get_process_id())


## Counts an object and everything it holds, each once. by: the variable it was found in.
func _walk(first: Variant, by: String) -> void:
	var left := [[first, by]]
	while left:
		var x: Array = left.pop_back()
		var v: Variant = x[0]
		if v is Array:
			for e: Variant in v:
				if e is Object or e is Array or e is Dictionary:
					left.append([e, x[1]])
		elif v is Dictionary:
			for k: Variant in v:
				if v[k] is Object or v[k] is Array or v[k] is Dictionary:
					left.append([v[k], x[1]])
		elif is_instance_valid(v) and not _seen.has(v.get_instance_id()):
			_seen[v.get_instance_id()] = true
			var s: Script = v.get_script()
			var kind: String = "%s in %s" % [s.get_global_name() if s and s.get_global_name() else str(v.get_class()) + ("*" if s else ""), x[1]]
			_many[kind] = _many.get(kind, 0) + 1
			if s:
				for p: Dictionary in v.get_property_list():
					if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
						left.append([v.get(p.name), p.name])
