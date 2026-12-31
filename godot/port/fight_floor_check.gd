extends SceneTree
## The floor of a fight (people.gd bare_for_fight): fight_floor_check.gd -- [ROOM ..]. In a fight the areas of layers 1 and 3 with a number below 63 (hex) are off and nothing is
## drawn for them, also some rounds later, when the room's own scripts have run; the rest of the floor is as it was, and back in the room after the fight they are there again.

const FOE := 1020                  # whoever is fought

var _wrong := 0  # rooms that are not as they should be


## Begins; the rest is _go().
func _initialize() -> void:
	_go()


## All rooms named, or some that have such areas.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	for id: String in (args if args else PackedStringArray(["107", "114", "16f", "61"])):
		_room(id)
		await process_frame
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## [areas that have to be off and are not, areas of theirs that are seen, all of them, everything else as a text]
func _state(field: PortField) -> Array:
	var out := [0, 0, 0, ""]
	for p: Dictionary in field.ground.pieces:
		if not (p.layer in [1, 3] and p.number < 0x63):
			out[3] += "%d %d %d;" % [p.layer, p.number, p.off]
			continue
		out[2] += 1
		out[0] += int(not p.off)
		for i in field.people._tree.size():
			if field.people._tree[i][0] == "%s%02d" % [PortPeople.LAYERS[p.layer], p.number]:
				out[1] += int(field._seen.get(i, 1.0) > 0)
	return out


## A fight in this room, sixty rounds of it, and back.
func _room(id: String) -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var field := PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), id, 1)
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	for i in 5:
		field._physics_process(1 / 60.0)
	var before := _state(field)
	field.people.days.back = field.people.room
	field.people.days.fight = {room = id.hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	field.people.days.against(FOE, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 300:
		field._physics_process(1 / 60.0)
		if field.fight:
			break
	if not field.fight:
		_wrong += 1
		print("WRONG ", id, ": no fight")
		return
	for i in 60:
		field._physics_process(1 / 60.0)
	var inside := _state(field)
	field._leave_fight()
	field.enter(id, 1)
	var after := _state(field)
	print("room %s: %d areas; still on before, in and after the fight %s, seen in it %d, the rest the same %s" % [id, inside[2], [before[0], inside[0], after[0]], inside[1], inside[3] == before[3]])
	if inside[0] or inside[1] or not inside[2] or after[0] != before[0]:
		_wrong += 1
		print("WRONG ", id)
	field.free()
