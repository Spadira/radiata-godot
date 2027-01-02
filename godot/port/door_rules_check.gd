extends SceneTree
## Doors with conditions: for each of them every condition is made to hold and not to hold, in all combinations, and the door has to lead where the first entry whose conditions all hold says.
## godot --headless -s port/door_rules_check.gd

const MOST := 10                   # conditions of one door that are combined; more would take too long

var field: PortField               # the game that is asked
var wrong := 0                     # how many answers were not as they should be


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## Goes through all rooms; it ends the program itself.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	PortField.silent = true
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	_buttons()
	var doors := 0
	var asked := 0
	var rooms := 0
	for id in DirAccess.get_directories_at(data.path_join("rooms")):
		var path := data.path_join("rooms/%s/walk.json" % id)
		var all: Array = PortKnown.json(path).get("doors", []) if FileAccess.file_exists(path) else []
		if all.all(func(d: Array) -> bool: return d[4].is_empty()):
			continue
		rooms += 1
		field._doors = all
		var seen := {}
		for d: Array in all:
			if d[4] and not seen.has(int(d[0])):
				seen[int(d[0])] = true
				doors += 1
				asked += _door(id, int(d[0]), all.filter(func(x: Array) -> bool: return int(x[0]) == int(d[0])))
	print("%d rooms, %d doors, %d cases, %d WRONG" % [rooms, doors, asked, wrong])
	OS.kill(OS.get_process_id())


## Cond_Buttons tests action locks separately from raw buttons.
func _buttons() -> void:
	var p := field.people
	p.dark = 0
	p.fade(0, 1)
	p.pressed = 0x6001
	for pair in [[0x37b, 4, 0x2000], [0x37c, 8, 0x4000]]:
		var old = field.state.flags[pair[0]]
		field.state.flags[pair[0]] = 1
		if p.scripts.holds(3, 0x20000, pair[1], field._asker) or not p.scripts.holds(3, 0x30000, pair[1], field._asker) or not p.scripts.holds(3, 0x20000 | pair[2], 0, field._asker):
			print("WRONG  action lock ", pair[0])
			wrong += 1
		field.state.flags[pair[0]] = old
	p.fade(1, 2)
	for i in 3:
		if p.scripts.holds(3, 0x26000, 0, field._asker) or not p.scripts.holds(3, 0x20001, 0, field._asker):
			print("WRONG  face buttons during fade ", i)
			wrong += 1
		p._go_dark()
	p.fade(0, 1)
	p._go_dark()
	p.pressed = 0


## One door in all its cases; gives how many.
func _door(id: String, number: int, entries: Array) -> int:
	var all := []                  # its conditions, each once
	for d: Array in entries:
		for c: Array in d[4]:
			if not c in all:
				all.append(c)
	if all.size() > MOST:
		wrong += 1
		print("WRONG  %s:%d has %d conditions" % [id, number, all.size()])
		return 0
	var cases := 0
	for bits in 1 << all.size():
		for i in all.size():
			if not _make(all[i], bits >> i & 1 == 1):
				print("       %s:%d asks %s, not tried" % [id, number, all[i]])
				return cases
		var fits := true           # two that ask the same flag for different things cannot both be as wanted
		for i in all.size():
			fits = fits and _is(all[i]) == (bits >> i & 1 == 1)
		if not fits:
			continue
		cases += 1
		var want := []
		for d: Array in entries:
			if d[4].all(_is):
				want = d
				break
		var got := field.door_now(number)
		if not is_same(got, want) and got != want:
			wrong += 1
			print("WRONG  %s:%d with %s: %s, should be %s" % [id, number, all.filter(_is), got, want])
	return cases


## Does this condition hold? Read once more from the state alone, without the scripts' own reading of it. Bits: flag, how many more, which way to compare; kind with 128 = turned round.
func _is(c: Array) -> bool:
	var a := int(c[1])
	var value := 0
	match int(c[0]) & 127:
		1:
			for i in (a >> 16 & 15) + 1:
				value += int(field.state.flags[(a & 0xffff) + i]) << i
		3: return (field.people.pressed & 0x2000 != 0) != (int(c[0]) & 128 != 0)
		7: value = field.people._book.get(a & 0xffff, {}).get(0x12, 0)
		13: value = field.people.ones[a & 0xffff].number
	return (value == int(c[2])) != (int(c[0]) & 128 != 0)


## Sets the game so that the condition holds or not. false = this check cannot.
func _make(c: Array, holds: bool) -> bool:
	var a := int(c[1])
	var equal := holds != (int(c[0]) & 128 != 0)
	match int(c[0]) & 127:
		1 when a >> 29 == 0:
			var more := a >> 16 & 15
			field.state.set_flag(a & 0xffff, more, int(c[2]) if equal else (int(c[2]) + 1) % (2 << more))
			return true
		3 when a == 0x20000 and int(c[2]) == 4:
			field.state.flags[0x37b] = 0
			field.people.pressed = 0x2000 if equal else 0
			return true
		7 when a == 0x120013:
			field.people.set_value(19, 0x12, int(c[2]) if equal else int(int(c[2]) == 0))
			return true
		13:
			field.people.ones[a & 0xffff].number = int(c[2]) if equal else int(c[2]) + 1
			return true
	return false
