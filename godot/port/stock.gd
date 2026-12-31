class_name PortStock
extends RefCounted
## Figures and rooms that are read ahead by other threads, while the picture still goes on or is just growing dark. Every figure is read once; who needs it gets a copy.

const MOST := 90                   # figures kept

const LAST_WAIT := 400  # milliseconds the end of the program waits for the threads, all together

const BREATH := 3  # milliseconds a thread rests after a picture
const AT_ONCE := 2                 # so many new pictures all threads together hand to the graphics card in one picture of the game; each costs the drawing up to 7 ms. One painted over another (PortPaints) costs next to nothing and does not count
const LONGEST_BREATH := 20         # rests, then it goes on in any case: the game may be standing still

static var hurry := false          # somebody waits
static var _turn := Mutex.new()    # for the next two
static var _sent := 0              # pictures handed over in this picture of the game
static var _sent_in := -1          # and which one that is
static var over := false           # the program is being left: nothing more is read, tasks that have not begun do nothing
static var _there := {}            # folder -> [number of the task, -1 = done, names in it]
static var _bodies := {}           # figure and mods -> [body as the file and the mods have it, never in the picture; pictures of mods; Person.info_of; true = somebody has worn it]
static var _tasks := {}            # what -> [number of the task, what it has read]; a task writes nowhere else


## Name of a task: what is read, which file, with which mods.
static func _key(what: String, file: String, mods: Mods) -> String:
	return "%s %s %d" % [what, file, mods.get_instance_id() if mods else 0]


## Has a thread do this. The shaders are made before, here, since threads must not. urgent: before the others.
static func _begin(key: String, how: Callable, urgent := false) -> void:
	for base: Shader in [Room.SOLID, Room.CLEAR, Room.LIGHT, Room.DARK, Room.LIFT]:      # they are kept in one place for all
		for one: Shader in [base, Room.shader(base, true)]:
			Room.over(one)
	for front: bool in [false, true]:
		Room.glassy(front)
	var out := []
	_tasks[key] = [WorkerThreadPool.add_task(func() -> void: out.append(null if over else how.call()), urgent), out]


## Waits for it if need be. null = it was not ordered.
static func _done(key: String) -> Variant:
	if not _tasks.has(key):
		return null
	var t: Array = _tasks[key]
	_tasks.erase(key)
	wait(t[0])
	return t[1][0] if t[1] else null


## Waits for a thread, at most until this moment, and answers meanwhile what it asks of the drawing (the corners of a mesh, for fur and second pictures: PortCoats). Only the main thread can,
## so if it just stood and waited, both would stand for ever.
## Everything read ahead is waited for with this, whatever it is: such threads share few places, one on a computer with four, and there a figure may stand in front of the file.
## No task may wait for another one: with all places taken nobody knows what becomes of them. None does today, so the first branch is only a guard for force_sync.
## Meanwhile the figures in front rest no longer between their pictures (breathe).
static func wait(task: int, until := INF) -> bool:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():      # only the main thread answers
		WorkerThreadPool.wait_for_task_completion(task)
		return true
	var hurried := hurry
	hurry = true
	while not WorkerThreadPool.is_task_completed(task):
		if Time.get_ticks_msec() >= until:
			hurry = hurried
			return false
		RenderingServer.force_sync()
		OS.delay_usec(200)
	hurry = hurried
	WorkerThreadPool.wait_for_task_completion(task)
	return true


## A picture was made by another thread. The graphics card takes them in between two pictures of the game, so not all at once unless somebody waits.
static func breathe() -> void:
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	for i in LONGEST_BREATH:
		if hurry:
			return
		OS.delay_msec(BREATH)
		if _my_turn():
			return


## May one more go out in this picture of the game? Each thread resting for itself is not enough: several at once left the main thread no end of pictures to hand on, and the game stood still.
static func _my_turn() -> bool:
	_turn.lock()
	if _sent_in != Engine.get_process_frames():
		_sent_in = Engine.get_process_frames()
		_sent = 0
	var may := _sent < AT_ONCE
	_sent += int(may)
	_turn.unlock()
	return may


## The program is left: waits for the threads, then frees every figure and room that is kept here. Without it their nodes would be left over, since nothing in the tree owns them.
## What still stands in the queue comes back empty, and a figure being read stops at its next step. What a thread has not let go of after LAST_WAIT is left as it is: freeing
## it under the thread would crash, and the end must not feel slow. Called when the main scene goes (main.gd), so by every way out.
static func clear() -> void:
	over = true
	hurry = true
	PortFilmAhead.stop()
	var until := Time.get_ticks_msec() + LAST_WAIT
	for key: String in _tasks.keys():
		if not wait(_tasks[key][0], until):
			continue
		var got: Variant = _tasks[key][1][0] if _tasks[key][1] else null
		if got is Array and got:                         # a figure: [body, pictures of mods]
			got[0].free()
		elif got is Node:                                # a room
			got.free()
		_tasks.erase(key)
	for had: Array in _bodies.values():
		had[0].free()
	_bodies.clear()
	hurry = false


## Has a figure read, unless it is there, on its way, or replaced by a mod's model.
static func order_person(data: String, file: String, mods: Mods) -> void:
	if Room.bare or over:                                # nothing will be seen
		return
	var key := _key("person", file, mods)
	_gather()
	if file and mods and not _bodies.has(key) and not _tasks.has(key) and not mods.models("persons".path_join(file)):
		lists(data)
		_begin(key, _read_body.bind(data, file, mods))


## What the threads have read by now is kept with the other figures. So those of people who never came in count among the MOST as well; left as finished tasks they would pile up without end.
static func _gather() -> void:
	for key: String in _tasks.keys():
		if key.begins_with("person ") and WorkerThreadPool.is_task_completed(_tasks[key][0]):
			var had: Array = _done(key)
			if had:
				_keep(key, had, false)


## Keeps a figure as the newest. Is that one too many, the oldest that nobody has worn goes, else the oldest of all.
static func _keep(key: String, had: Array, worn: bool) -> void:
	_bodies.erase(key)
	_bodies[key] = [had[0], had[1], had[2], worn]
	if _bodies.size() <= MOST:
		return
	var goes: String = _bodies.keys()[0]
	for other: String in _bodies:
		if not _bodies[other][3] and other != key:
			goes = other
			break
	_bodies[goes][0].free()
	_bodies.erase(goes)


## The lists that every room and figure is looked up in are read here, once, or taken from the thread that read them while the title stood (PortKnown.order_game): two threads that both found
## one missing would write it at the same moment.
static func lists(data: String) -> void:
	PortFog.over_all(data)
	PortRoomOrder.of(data, "")
	PortFigureOrder.of(data, "")
	PortRoomShapes.of(data, "")
	PortSurfaceMore.of(data, "", "")


## The files beside a room's model: field.gd, motion.gd and particles.gd take them when he enters.
static func _beside(data: String, id: String) -> PackedStringArray:
	var folder := data.path_join("rooms").path_join(id)
	return [folder.path_join("walk.json"), folder.path_join("motion.json"), data.path_join("particles/%s.json" % id)]


## Has a room read. Rooms that were read for a door nobody went through are thrown away, but not those in `keep`.
static func order_room(data: String, id: String, mods: Mods, keep := []) -> void:
	if not over:
		for path in _beside(data, id):
			PortKnown.order_one(path)
	if Room.bare or over:                                # nothing will be seen
		return
	var key := _key("room", id, mods)
	if _tasks.has(key) or not there(data, "rooms", id):
		return
	for other: String in _tasks.keys():                  # a door he did not go through after all
		if other.begins_with("room ") and not keep.any(func(k: String) -> bool: return other == _key("room", k, mods)) and WorkerThreadPool.is_task_completed(_tasks[other][0]):
			var r: Variant = _done(other)
			if r:
				r.free()
			for path in _beside(data, other.get_slice(" ", 1)):
				PortKnown.drop(path)
	lists(data)
	_begin(key, Room.open.bind(data, id, mods), true)


## Which figures or rooms there are (kind: "persons", "rooms"), looked up once by another thread. Asking the disc for a single one can take a second when it is busy, and the picture stands still.
static func order_names(data: String) -> void:
	for kind: String in ["persons", "rooms"]:
		var path := data.path_join(kind)
		if not _there.has(path) and not over:
			var out := {}
			_there[path] = [WorkerThreadPool.add_task(func() -> void:
				for name_of in DirAccess.get_directories_at(path):
					out[name_of] = true), out]


## Is there such a figure or room? The disc is asked only as long as the list is not there.
static func there(data: String, kind: String, name_of: String) -> bool:
	var t: Array = _there.get(data.path_join(kind), [])
	if t and t[0] >= 0 and WorkerThreadPool.is_task_completed(t[0]):
		WorkerThreadPool.wait_for_task_completion(t[0])
		t[0] = -1
	if t and t[0] < 0:
		return t[1].has(name_of)
	return FileAccess.file_exists(data.path_join(kind).path_join(name_of).path_join("person.gltf" if kind == "persons" else "room.gltf"))


## Is this figure still being read? Then who can wait asks again later.
static func reading(file: String, mods: Mods) -> bool:
	var key := _key("person", file, mods)
	return _tasks.has(key) and not WorkerThreadPool.is_task_completed(_tasks[key][0])


## The room, waited for or read now.
static func room(data: String, id: String, mods: Mods) -> Room:
	var r: Variant = _done(_key("room", id, mods))
	return r if r else Room.open(data, id, mods)


## A body of one's own and how many of its pictures come from mods; [] = there is no such figure.
static func body(data: String, file: String, mods: Mods) -> Array:
	_data = data
	with = mods
	var key := _key("person", file, mods)
	var had: Variant = _done(key)
	if had == null:
		had = _bodies.get(key)
		if had == null:
			had = _read_body(data, file, mods)
	if not had:
		return []
	_keep(key, had, true)                                # the one used last stands last
	return [had[0].duplicate(), had[1], had[2]]


## The model of a figure with its pictures and what the converter wrote down about it, as `body` keeps it.
static func _read_body(data: String, file: String, mods: Mods) -> Array:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(data.path_join("persons/%s/person.gltf" % file), state) != OK:
		return []
	if over:
		return []
	var made := doc.generate_scene(state)
	if over:                                             # the program is being left: nothing is painted any more
		return [made, 0, {}]
	PortSurfaceMore.flatten(made, data, "figures", file)
	PortCoats.lay(made, data.path_join("persons/%s/layers.json" % file))
	var modded := Room.paint(made, data, mods)
	PortFog.on_body(made, data, file)
	PortFigureOrder.prepare(made, data, file)
	return [made, modded, Person.info_of(data.path_join("persons").path_join(file))]


static var with: Mods              # the mods the figures were read with
static var _data := ""  # folder the pictures of blends() come from
static var _blends: Variant = null  # data/blends.json, null = not read
static var _goals := {}  # name -> picture


## Pictures of a figure that can go over into others: node -> [[number, picture, the other picture, ..], ..] (tools/export_blends.py).
static func blends(file: String) -> Dictionary:
	if _blends == null:
		var path := _data.path_join("blends.json")
		_blends = PortKnown.take(path) if FileAccess.file_exists(path) else {}
	return _blends.get(file, {})


## One of the pictures others go over into; null when it is missing.
static func blend_picture(name: String) -> Texture2D:
	if not _goals.has(name):
		_goals[name] = PortPaints.of(_data.path_join("blends/%s.png" % name))
	return _goals[name]
