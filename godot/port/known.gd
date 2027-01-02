class_name PortKnown
extends RefCounted
## Tables read once and kept, those of a fight by another thread before the first one begins. Nobody may change what comes from here.

const OF_FIGHTS := ["battle/persons.json", "battle/creatures.json", "battle/things.json", "battle/sets.json", "battle/radius.json", "battle/shapes.json", "battle/build.json", "battle/scripts.json", "battle/percents.json", "battle/missiles.json", "battle/marks.json", "battle/missile_marks.json", "battle/shape_sizes.json", "battle/held.json", "battle/parts.json", "flat/fight.json", "battle/marks_more.json", "battle/shown.json", "battle/signs.json", "battle/films.json", "battle/miracles.json", "flat/calls.json", "orders/figure_orders.json", "battle/feet_off.json", "battle/beside_fights.json", "battle/own_effects.json", "battle/own_glides.json", "battle/parts_more.json", "battle/parts_own.json", "battle/parts_story.json", "switched.json", "battle/marks_films.json", "battle/scenes.json", "battle/walls.json", "battle/attack_names.json", "battle/used_things.json", "battle/trails.json", "battle/kept_figures.json", "battle/link_figures.json", "battle/magic_points.json", "battle/mark_seen.json", "battle/mark_tones.json", "battle/missile_leaves.json", "battle/missile_sizes.json", "battle/parts_story_turn.json", "battle/missile_begins.json", "battle/looks.json"]  # what the first fight reads
const OF_GAMES := ["scripts/plans.json", "scripts/nights.json", "scripts/groups.json", "scripts/busts.json", "scripts/bodies.json", "scripts/body_bits.json", "scripts/text_marks.json", "sound/sound.json", "sound/noises.json", "sound/limits.json", "sound/voice_places.json", "sound/swells.json", "sound/borrowed.json", "sound/japanese.json", "lamps.json", "shadow_bodies.json", "scripts/heads.json", "scripts/laid_moves.json", "room_order.json", "wall_order.json", "seen_ground.json", "facing.json", "motion_more.json", "own_moves.json", "moves_hair.json", "particle_lamps.json", "particle_meshes.json", "moving_pictures.json", "blends.json", "moves_numbers.json", "figure_sparks.json", "story_sparks.json", "flat/menu.json", "flat/screens.json", "flat/save.json", "flat/icons.json", "scripts/menu.json", "scripts/menu_more.json", "scripts/trade.json", "scripts/plates.json", "scripts/maps.json", "scripts/areas.json", "scripts/figures.json", "scripts/wild_bodies.json", "scripts/clothes_bodies.json", "scripts/turning.json", "battle/feet.json", "battle/rewards.json", "battle/commands.json", "battle/known.json", "room_lights.json", "room_values.json", "warps.json", "moves_hangs.json", "orders/beside_moves.json", "orders/figure_films.json", "figure_order.json", "room_shapes.json", "surface_more.json"]      # what a new game, its first room, or its first question of a kind reads; read while the title stands
const NO_FIGHT_WITHOUT := ["battle/persons.json", "battle/creatures.json", "battle/things.json", "battle/sets.json", "battle/scripts.json", "battle/rewards.json"]  # an older data folder may lack others and still fight

const TABLES := ["", "battle", "scripts", "sound", "flat"]      # folders of data/ with tables for the whole game
const OF_ROOMS := ["walk.json", "room.json", "room.gltf", "motion.json"]      # what every room has; the last one only where something moves
const LAST := 16                   # bytes at the end of a file, more than there are line ends behind the last bracket

static var _all := {}              # path -> what it holds
static var _tasks := {}            # path -> [number of the task, what it has read]
static var _unwanted := {}         # path -> true: a thread still reads it, but nobody will ask for it; throw_away()
static var _begun := false         # OF_GAMES has been ordered; once for the whole program


## One sentence for the player about what is not there (in the project what SETUP.cmd has left out) or was damaged since, "" when all is there.
static func missing(data: String) -> String:
	if not any_there(data):
		return PortHome.nowhere(data) if PortHome.packed() else "The game's data is missing. Run SETUP.cmd first (see README.md)."
	if not fights_there(data):
		return "The data of fights and menus is missing, so every fight counts as won. " + ("See README.txt." if PortHome.packed() else "SETUP.cmd has not run to its end (see README.md).")
	var cut := damaged(data)
	if cut:
		return "Part of the game's data is damaged (%s). %s" % [cut[0] if cut.size() == 1 else "%s and %d more" % [cut[0], cut.size() - 1], PortHome.again()]
	return PortProgram.data_fault(data) if PortHome.packed() else ""


## The tables of the data folder that are empty or cut off. Those of single rooms and figures are not among them: room_fault().
static func damaged(data: String) -> PackedStringArray:
	var out := PackedStringArray()
	for folder: String in TABLES:
		if not DirAccess.dir_exists_absolute(data.path_join(folder)):
			continue
		for name in DirAccess.get_files_at(data.path_join(folder)):
			if name.ends_with(".json") and not whole(data.path_join(folder).path_join(name)):
				out.append("data".path_join(folder).path_join(name))
	return out


## Is this JSON file there and does it end as it began? One that was cut off, is empty or full of zeros does not. Reads two small pieces, so it costs next to nothing.
static func whole(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() < 2:
		return false
	var first := file.get_buffer(1)[0]
	file.seek(maxi(file.get_length() - LAST, 0))
	var last := file.get_buffer(LAST)
	var i := last.size() - 1
	while i > 0 and last[i] in [0x20, 0x0a, 0x0d, 0x09]:
		i -= 1
	return first == 0x7b and last[i] == 0x7d or first == 0x5b and last[i] == 0x5d


## Why this room cannot be entered, for the player; "" = it can. id: its number in hex.
static func room_fault(data: String, id: String) -> String:
	var folder := data.path_join("rooms").path_join(id)
	if not FileAccess.file_exists(folder.path_join("walk.json")):
		return "Room %s is not in the game's data. %s" % [id, PortHome.again()]
	for name: String in OF_ROOMS:
		if (name != "motion.json" or FileAccess.file_exists(folder.path_join(name))) and not whole(folder.path_join(name)):
			return "The data of room %s is damaged (%s). %s" % [id, name, PortHome.again()]
	return ""


## Is there any data at all? Jack himself stands for it.
static func any_there(data: String) -> bool:
	return FileAccess.file_exists(data.path_join("persons/1083/person.gltf"))


## Are the tables there without which no fight can be?
static func fights_there(data: String) -> bool:
	return NO_FIGHT_WITHOUT.all(func(name: String) -> bool: return FileAccess.file_exists(data.path_join(name)))


## Lets other threads read all tables of fights.
static func order(data: String) -> void:
	for name: String in OF_FIGHTS:
		order_one(data.path_join(name))


## Lets other threads read what a new game will ask for, while the title stands.
static func order_game(data: String) -> void:
	if _begun:
		return
	_begun = true
	PortStock.order_names(data)
	for name: String in OF_GAMES:
		order_one(data.path_join(name))


## One more of them, for somebody who will be in the fight.
static func order_one(path: String) -> void:
	_unwanted.erase(path)
	if not _all.has(path) and not _tasks.has(path):
		var out := []                                    # the thread also asks whether there is such a file: on a busy disc that alone has stopped the game for a second
		_tasks[path] = [WorkerThreadPool.add_task(func() -> void: out.append(_read(path) if Mods.content.exists(path) else {})), out]


## Somebody else has read it for all.
static func give(path: String, what: Variant) -> void:
	if not _all.has(path):
		_all[path] = what


## What was ordered and will not be asked for: forgotten once it is read. While it is being read it stays, for whoever asks after all; throw_away() takes it later.
static func drop(path: String) -> void:
	if not _tasks.has(path):
		_unwanted.erase(path)
	elif WorkerThreadPool.is_task_completed(_tasks[path][0]):
		PortStock.wait(_tasks[path][0])
		_tasks.erase(path)
		_unwanted.erase(path)
	else:
		_unwanted[path] = true


## Once a round: what was dropped while a thread still read it goes as soon as it is read.
static func throw_away() -> void:
	for path: String in _unwanted.keys():
		drop(path)


## Can it be had without waiting?
static func have(path: String) -> bool:
	return _all.has(path) or _tasks.has(path) and WorkerThreadPool.is_task_completed(_tasks[path][0])


## What another thread has read of a file, only to look into it: it stays for whoever takes it. null = it is not there yet, or nobody has ordered it.
static func peek(path: String) -> Variant:
	if _all.has(path):
		return _all[path]
	return _tasks[path][1][0] if have(path) else null


## The file to read in place of this one: a new export is tried with PORT_ and its name before it replaces the old one, PORT_MISSILES=file for missiles.json.
static func tried(path: String) -> String:
	var other := OS.get_environment("PORT_" + path.get_file().get_basename().to_upper())
	return other if other else path


## What the file holds. If it is being read it waits for that, if nobody has asked for it it is read now; {} when there is no such file.
static func json(path: String) -> Variant:
	if not _all.has(path):
		if _tasks.has(path):
			PortStock.wait(_tasks[path][0])
			_all[path] = _tasks[path][1][0]
			_tasks.erase(path)
			_unwanted.erase(path)
		else:
			_all[path] = _read(path) if Mods.content.exists(path) else {}
	return _all[path]


## A reader rejected the cached table. Let the next request see a repaired file.
static func discard_invalid(path: String) -> void:
	_all.erase(path)


## What the file holds, for somebody who keeps it himself and may change it: another thread's reading if one was ordered, else it is read now. Nothing stays here. The file must be there.
static func take(path: String) -> Variant:
	if not _tasks.has(path):
		return _read(path)
	var t: Array = _tasks[path]
	_tasks.erase(path)
	_unwanted.erase(path)
	PortStock.wait(t[0])
	return t[1][0]


## The reading itself, in whatever thread.
static func _read(path: String) -> Variant:
	return Mods.content.read(path)
