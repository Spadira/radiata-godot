extends SceneTree
## What is read earlier or looked up less often is still the same (docs/_speed.md):   -s port/same_check.gd
## Tables read by other threads against tables read here; the list of people in a room against the long way round, while they come, go, are doubled and change places; what warm.gd draws.

var _wrong := 0                    # how many tests failed


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints what came out, and what should have.
func _tell(what: String, here: Variant, there: Variant) -> void:
	_wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## The three parts.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_tables(data)
	await _people(data)
	_warm()
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## Every table of a new game: from the thread and as it stands in the file; whoever takes one twice has two of his own.
func _tables(data: String) -> void:
	PortKnown.order_game(data)
	var there := 0
	var other := []
	var size := 0
	for name: String in PortKnown.OF_GAMES:
		var path := data.path_join(name)
		if not FileAccess.file_exists(path):
			continue
		there += 1
		var text := FileAccess.get_file_as_string(path)
		size += text.length()
		var ordered := PortKnown._tasks.has(path)
		if not ordered or PortKnown.take(path) != JSON.parse_string(text) or PortKnown._tasks.has(path):
			other.append(name)
	_tell("%d tables, %d KB, read by other threads: those that differ" % [there, size / 1024], other, [])
	var path := data.path_join("lamps.json")
	var one: Dictionary = PortKnown.take(path)
	one["changed"] = 1
	_tell("who takes a table may change it: the next one does not see that", PortKnown.take(path).has("changed"), false)
	_dropped(data)
	PortKnown.order_one(data.path_join("battle/miracles.json"))
	_tell("what is shared stays shared", is_same(PortKnown.json(data.path_join("battle/miracles.json")), PortKnown.json(data.path_join("battle/miracles.json"))), true)


## A file that is let go of while a thread still reads it: gone once it is read; and whoever wants it after all has it whole.
func _dropped(data: String) -> void:
	var path := data.path_join("scripts/scenes/502.json")      # half a megabyte, so it takes a while
	var whole: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	for wanted: String in ["by nobody", "ordered again", "taken", "asked for"]:
		PortKnown.order_one(path)
		var early := not WorkerThreadPool.is_task_completed(PortKnown._tasks[path][0])      # else the case is not the one meant
		PortKnown.drop(path)
		var got: Variant = whole
		match wanted:
			"ordered again":
				PortKnown.order_one(path)
			"taken":
				got = PortKnown.take(path)
			"asked for":
				got = PortKnown.json(path)
		for i in 400:
			PortKnown.throw_away()
			if not PortKnown._tasks.has(path) or WorkerThreadPool.is_task_completed(PortKnown._tasks[path][0]):
				break
			OS.delay_msec(5)
		PortKnown.throw_away()
		_tell("let go of while it is read, then wanted %s: [early enough, whole, still kept, noted]" % wanted, [early, got == whole, PortKnown._tasks.has(path), PortKnown._unwanted.size()], [true, true, wanted == "ordered again", 0])
		PortKnown.drop(path)
		PortKnown._all.erase(path)


## Is the list of those who are here the same, in the same order, as when everybody is looked at?
func _same(people: PortPeople) -> bool:
	return Array(people.here()) == people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null)


## A day in a full room, and everything that changes who is there.
func _people(data: String) -> void:
	PortField.silent = true
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, Mods.new("", true), "1f5", 1)
	var people := field.people
	var bad := 0
	var most := 0
	var changed := 0
	var was := people.here()
	for hour in range(6, 24, 3):
		field.state.clock = hour * PortState.HOUR
		field.enter("1f5" if hour % 2 else "a5", 1)
		for i in 200:
			field._physics_process(1 / 60.0)
			bad += int(not _same(people))
			most = maxi(most, people.here().size())
			changed += int(not is_same(was, people.here()))
			was = people.here()
	_tell("1200 rounds in two rooms (up to %d people, the list made anew %d times): rounds with another list" % [most, changed], [bad, most > 2, changed < 600], [0, true, true])
	var double := people._bring(20 | 3 << 16, 1)
	_tell("a double has come", [double != null and double in people.here(), _same(people)], [true, true])
	var row := people.here()
	if row.size() > 1:
		people._behind(row[0].id, row[-1].id)
		_tell("one goes behind another: he is last", [people.here()[-1] == row[0], _same(people)], [true, true])
	people._leave(double)
	people.ones.erase(double.id)
	_tell("the double has gone", [double in people.here(), _same(people)], [false, true])


## Every kind that is drawn beforehand can be made, and the shaders are the very ones the game uses.
func _warm() -> void:
	var w := PortWarm.new()
	w._ready()
	var shaders := []
	var empty := 0
	var glow := PortGlow.here
	var chain := 0                                       # shaders of the soft glow
	for how in w._kinds:
		var n: Node = how.call()
		empty += int(n == null)
		if n is GeometryInstance3D and n.material_override:
			shaders.append(n.material_override.shader)
		elif n is CanvasItem and n.material:
			shaders.append((n.material as ShaderMaterial).shader)
		elif n is PortGlow:                              # a chain of pictures, built when it comes into the tree
			root.add_child(n)
			chain = PortGlow._shaders.size()
			for sheet: ColorRect in n.find_children("*", "ColorRect", true, false):
				shaders.append((sheet.material as ShaderMaterial).shader)
		n.free()
	var wanted: Array = PortParticles.BLENDS.values() + PortParticles.BLENDS.keys().map(func(way: int) -> Shader: return PortParticles.over_shader(way)) + [PortParticles.on_nothing(false), PortParticles.on_nothing(true), PortBusts.over_nothing(), PortLens.shader(), PortFightZoom.shader(), PortBlindSight._shader, PortWarp.shader(), PortLayers._bright.shader, PortLensFlare.looks()]
	wanted += PortGlow._shaders.values()
	_tell("%d kinds are drawn beforehand; empty ones, missing shaders" % w._kinds.size(), [empty, wanted.filter(func(s: Shader) -> bool: return not s in shaders).size()], [0, 0])
	_tell("the soft glow has its four shaders, and that of the field is still the same", [chain, is_same(PortGlow.here, glow)], [4, true])
	var lens := PortLens.new()
	_tell("the blur of a scene has the shader that was drawn", lens._look.shader == PortLens.shader(), true)
	lens.free()
	w.free()
