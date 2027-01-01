extends "res://port/chests_check.gd"
## Emptied chests and every other thing scripts move, seen again after each way back into a room: the picture itself (the nodes of the room), not only the order.
## godot --headless -s port/chests_back_check.gd [-- ways=duel,door ..] [ROOM ..]       without rooms: all with a chest (chests_check.gd)
## Ways: a door with the room read ahead, a fight, a fight with a person (scene 805 follows it), the night, an order of a script, a loaded game, a loaded game while another one with full
## chests was on.  pictures=FOLDER [copies] ROOM ..: pictures instead, needs a window.

const SETTLES := 240               # rounds after which nothing that a script sets up at the beginning still moves
const WAYS := ["door", "fight", "duel", "night", "order", "loaded", "other game"]
const NO_LID := ["8", "a"]         # room 1 under other numbers: their script 0 opens no lid, in the original neither
const NEXT := "1f"                 # where he goes in between

var _asked := WAYS                  # those that were asked for
var _out := ""                     # folder for pictures: then the first chest of each room is kicked open and looked at after each way (needs a window)


## The rooms that were asked for, one after the other.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	no_creatures = true
	var args := Array(OS.get_cmdline_user_args())
	if args and str(args[0]).begins_with("pictures="):
		_out = args.pop_front().substr(9)
	if args and str(args[0]).begins_with("ways="):
		_asked = Array(args.pop_front().substr(5).split(","))
	var rooms := {}
	for c: Array in CHESTS:
		if not args or c[0] in args:
			rooms.get_or_add(c[0], []).append(c)
	if args and args[0] == "copies":
		for id: String in args.slice(1):
			await _look_from_near(id)
	for id: String in rooms:
		if _out:
			await _look_at(id, rooms[id])
		else:
			await _room_back(id, rooms[id])
	print(preload("res://port/verdict.gd").line("chests_back_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Where the parts of the picture stand that move by order only: node -> place, turn, shown, solid. Turns to a tenth: the glow of the lifts in 123 and 125 leans by a degree.
func _stand() -> Dictionary:
	var out := {}
	field.motion.show(field.room, 1)
	field.room._know()
	for i: int in field.motion.parts:
		if field.motion.parts[i].by_order and field.room._live.has(i):
			var o: Node3D = field.room._live[i][0]
			var t := o.transform
			out[i] = [t.origin.snappedf(0.01), t.basis.get_euler().snappedf(0.1), o.visible, field.motion.colour(i).w > 0.5]
	return out


## Plays until he is free; how many rounds with light in them a lid was not where it is in the end. ways: node -> that place.
func _lids_on_the_way(parts: Array, open_at: Dictionary) -> int:
	var shut := 0
	for i in 400:
		field._talk = field.people.message.up and i % 30 == 0      # reads what a scene says
		await play(1)
		if field.people.dark < 0.95:
			var now := _stand()
			shut += int(parts.any(func(n: int) -> bool: return now.get(n) != open_at.get(n)))
		if i > 60 and at_leisure():
			break
	return shut


## Into the room by one of the ways. false = it did not work.
func _way_back(way: String, id: String, saved: String) -> bool:
	match way:
		"door":
			field._through(NEXT, 1)
			await play(600, func() -> bool: return field.room.id == NEXT)
			await play(400, at_leisure)
			PortStock.order_room(data, id, field.mods, [id])
			for i in 30:
				await process_frame
			field._through(id, 1)
			return await play(600, func() -> bool: return field.room.id == id)
		"fight", "duel":                                 # as it is when a fight is over (field.gd, _leave_fight and _between)
			field.state.after = [805, 1] if way == "duel" else [0, 0]
			field.people.note_here()
			field.people.days.fight = {scene = 1, room = 9, by = -1, makes_room = false, against = [], lesson = false, order = []}
			field.people.days.fighting = true
			field._home = [field.people.room, 1, 0.0, 0.0, true]
			field.people.days.back = field.people.room
			field.people.dark = 1
			field.people._dark_to = 1
			return field._between()
		"night":
			field.people.days.night = 1
			field.people.dark = 1
			return field._between()
		"order":
			field.people.ordered = NEXT.hex_to_int()
			field.people.way_in = 1
			field.people.leaving = true
			await play(600, func() -> bool: return field.room.id == NEXT)
			await play(400, at_leisure)
			field.people.ordered = id.hex_to_int()
			field.people.way_in = 1
			field.people.leaving = true
			return await play(600, func() -> bool: return field.room.id == id)
		"loaded", "other game":
			if way == "other game":
				for c: Array in CHESTS:
					field.state.set_flag(c[5], 1, 0)
			var next := PortSave.go_on(root, JSON.parse_string(saved), data, Mods.new(data.path_join("../mods"), false), field)
			if not next:
				return false
			field = next
			field.set_physics_process(false)
			return true
	return false


## One room: how it looks with its chests full and with them emptied, then all ways.
func _room_back(id: String, of: Array) -> void:
	if not await open(id, 1, of[0][6], 12.0, SETTLES):
		return
	await play(400, at_leisure)
	var full := _stand()
	var parts := []
	for c: Array in of:
		for i: int in field.motion.parts:
			if str(field.motion._names[i]).begins_with("EVA_treasure%02d" % c[2]):
				parts.append(i)
	for c: Array in of:
		field.state.set_flag(c[5], 1, 3)
	field.enter(id, 1)
	await play(SETTLES)
	await play(400, at_leisure)
	var empty := _stand()
	for i in 4:                                          # what sways or turns by itself is left out
		await play(37)
		var later := _stand()
		for n: int in later:
			if later[n] != empty.get(n):
				empty.erase(n)
	var turned := parts.filter(func(n: int) -> bool: return full.get(n) != empty.get(n)).size()
	tell("%s: lids that stand open, of %s" % [id, of.map(func(c: Array) -> int: return c[1])], turned, 0 if id in NO_LID else parts.size())
	var saved := JSON.stringify(PortSave.take(field))
	for way: String in _asked:
		if not await _way_back(way, id, saved):
			tell("%s: %s" % [id, way], "does not lead back", "")
			continue
		var shut := await _lids_on_the_way(parts, empty)
		await play(SETTLES)
		var now := _stand()
		var other := []
		for i: int in empty:
			if now.get(i) != empty[i]:
				print("       %s: %s, was %s" % [field.motion._names[i], now.get(i), empty[i]])
				other.append("%s%s" % [field.motion._names[i], " (lid)" if i in parts else ""])
		tell("%s: %s: rounds with a lid shut in the light, parts that stand otherwise, marks" % [id, way], [shut, other, of.all(func(c: Array) -> bool: return field.state.flag(c[5], 1) == 3)], [0, [], true])


## Pictures from the open ground nearest to a chest that no script opens, with every mark of a chest at "emptied".
func _look_from_near(id: String) -> void:
	if not await open(id, 1, [], 12.0, 60):
		return
	for c: Array in CHESTS:
		field.state.set_flag(c[5], 1, 3)
	field.enter(id, 1)
	field.set_process(true)
	await play(400, at_leisure)
	var lid := -1
	for i: int in field.motion.parts:
		if str(field.motion._names[i]).begins_with("EVA_treasure"):
			lid = i
	var info: Dictionary = field.room.info["live"][str(lid)]
	var to := Vector3(info.at[3], info.at[7], info.at[11])
	var spots := []
	for x in range(-30, 31):
		for z in range(-30, 31):
			var at := to + Vector3(x, 0, z) * 50.0
			field.ground.under(at)
			if field.ground._open() and absf(field.ground.y - to.y) < 300:
				spots.append([Vector2(at.x - to.x, at.z - to.z).length(), Vector3(at.x, field.ground.y, at.z)])
	spots.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var row: Array[Image] = []
	var taken: Array[Vector3] = []
	for s: Array in spots:
		if row.size() < 6 and not taken.any(func(t: Vector3) -> bool: return t.distance_to(s[1]) < 250):
			taken.append(s[1])
			field.jack.enter(field.ground, s[1], atan2(to.x - s[1].x, to.z - s[1].z))
			await play(60)
			await process_frame
			await RenderingServer.frame_post_draw
			row.append(root.get_texture().get_image())
			print("%s: %.1f m from the chest" % [id, s[0] / 100])
	var sheet := Image.create_empty(1200, 600, false, Image.FORMAT_RGB8)
	for i in row.size():
		row[i].convert(Image.FORMAT_RGB8)
		row[i].resize(400, 300, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(row[i], Rect2i(0, 0, 400, 300), Vector2i(i % 3 * 400, i / 3 * 300))
	sheet.save_png(_out.path_join("near_%s.png" % id))


## Pictures beside each other: full, kicked open, and after each way; the last after one more kick at the empty chest.
func _look_at(id: String, of: Array) -> void:
	var c: Array = of[0]
	if not await open(id, 1, c[6], 12.0, 60):
		return
	field.fights = true
	field.set_process(true)
	await play(400, at_leisure)
	var row: Array[Image] = [await _picture(c)]
	tell("%s: kicked" % id, await _kick_at(c), true)
	row.append(await _picture(c))
	var saved := JSON.stringify(PortSave.take(field))
	for way: String in ["door", "fight", "night", "order", "loaded"]:
		if way == "loaded":
			await _way_back("door", id, saved)
		await _way_back(way, id, saved)
		await play(400, at_leisure)
		row.append(await _picture(c))
	await _kick_at(c)
	row.append(await _picture(c))
	var sheet := Image.create_empty(row.size() * 300, 225, false, Image.FORMAT_RGB8)
	for i in row.size():
		row[i].convert(Image.FORMAT_RGB8)
		row[i].resize(300, 225, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(row[i], Rect2i(0, 0, 300, 225), Vector2i(i * 300, 0))
	sheet.save_png(_out.path_join("%s.png" % id))


## He stands beside the chest; the picture as the player has it.
func _picture(c: Array) -> Image:
	_put_before(c[1])
	await play(90)
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()
