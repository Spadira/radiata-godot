extends SceneTree
## Does it get bright again?  godot --headless -s port/dark_check.gd -- [SECONDS]
## Every room entered without a scene, a room behind a door, a game that was loaded, and a scene that leaves the picture dark. The story scenes themselves, and what follows the fights they begin: sweep_check.gd, "black".

const SCENE := 600                 # and one in which a scene begins
const BRIGHT := 40                 # rounds in which a room has to be bright: ten of its own fade, the rest for its first script

var _wrong := 0
var _field: PortField


## One comparison.
func _say(ok: bool, what: String) -> void:
	print("%s %s" % ["right" if ok else "WRONG", what])
	_wrong += int(not ok)


## So many rounds.
func _rounds(field: PortField, many: int) -> void:
	for i in many:
		field._physics_process(1 / 60.0)


## All of it.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var mods := Mods.new(data.path_join("../mods"), false)
	await process_frame
	Room.bare = true
	var field := PortField.new()
	_field = field
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.fights = true
	field.start(data, mods, "a3", 1)
	field.hand_out()
	var people := field.people
	_rounds(field, 60)
	# a loaded game
	var again := PortSave.go_on(root, JSON.parse_string(JSON.stringify(PortSave.take(field))), data, mods)
	again.set_physics_process(false)
	_rounds(again, BRIGHT)
	_say(again.people.dark == 0, "a loaded game is bright")
	again.free()
	# a door, with pictures: dark and bright once
	var seen: Array = []
	field._through("a4" if DirAccess.dir_exists_absolute(data.path_join("rooms/a4")) else "14", 1)
	for i in 150:
		field._physics_process(1 / 60.0)
		field._dark.follow(people)
		var now := field._dark.modulate.a > 0.5
		if not seen or seen[-1] != now:
			seen.append(now)
	_say(seen == [false, true, false], "through a door it gets dark and bright once: %s" % [seen])
	# a scene that is over in the dark
	people.dark = 1
	people._dark_to = 1
	_rounds(field, PortField.DARK_ALONE + 30)
	_say(people.dark == 0, "darkness that nobody ends any more is ended")
	# every room
	var until := Time.get_ticks_msec() + 1000 * int(OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args() else "150")
	var rooms := 0
	var dark: Array = []
	for id in DirAccess.get_directories_at(data.path_join("rooms")):
		if Time.get_ticks_msec() > until:
			print("time over before room ", id)
			break
		people.dark = 1                                      # as behind a change ordered by a script
		people._dark_to = 1
		while field._busy:
			field._physics_process(1 / 60.0)
		if not field.enter(id, 1):
			continue
		var lit := false
		for i in SCENE:                                      # in some a scene begins at once, which has fades of its own
			_rounds(field, 1)
			lit = lit or people.dark == 0
			if lit or i > BRIGHT and not people.scripts.running(1, -1):
				break
		rooms += 1
		if not lit and field.room.id == id:
			dark.append(id)
		people.message.close()
		people.scripts.runs.clear()
		people.scene_over()
		people.days.fighting = false
		people.leaving = false
		field.state.flags[0] = 0
	_say(rooms > 0 and dark.is_empty(), "%d rooms entered out of the dark; still dark: %s" % [rooms, dark])
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())
