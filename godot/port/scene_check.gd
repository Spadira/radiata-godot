extends SceneTree
## Plays scenes to their end with a button pressed now and then:  -s port/scene_check.gd -- FILE:SCRIPT,...  or  EVERY FROM [FIRST FILE]  of all story scenes

## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Every scene from room a3 with all flags at 0; stops by itself after 40 s of real time, or after N with `seconds=N`. A word "fights" has them fought.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args: Array = []
	var fights := false                                  # they are fought; else they count as won at once
	var limit := 40                                      # seconds of real time for all scenes together
	for x in OS.get_cmdline_user_args():
		if x == "fights":
			fights = true
		elif x.begins_with("seconds="):
			limit = int(x.get_slice("=", 1))
		else:
			args.append(x)
	var todo: Array = []
	if args and ":" in args[0]:
		for x in args[0].split(","):
			todo.append([int(x.get_slice(":", 0)), int(x.get_slice(":", 1))])
	else:
		var files := Array(DirAccess.get_files_at(data.path_join("scripts/scenes"))).map(func(f: String) -> int: return int(f))
		files.sort()
		var all: Array = []
		for f: int in files:
			if args.size() > 2 and f < int(args[2]):
				continue
			for k: String in JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/scenes/%d.json" % f))):
				all.append([f, int(k)])
		for i in range(int(args[1]), all.size(), int(args[0])):
			todo.append(all[i])
	await process_frame
	var field := PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.fights = fights
	field.set_physics_process(false)
	field.set_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		quit(1)
		return
	var ways := {}
	var began := Time.get_ticks_msec()
	for one: Array in todo:
		if Time.get_ticks_msec() - began > limit * 1000:
			print("time over before %d:%d" % one)
			break
		field.state.flags.fill(0)
		field.people.scripts.runs.clear()
		field.people.days.fighting = false               # of the scene before
		field.people.days.night = 0
		field.state.after = [0, 0]
		field.people.scene_over()
		field.enter("a3", 1)
		field.people.play_scene(one[0], one[1])
		if not field.people.scripts.running(1, one[1]):
			ways.get_or_add("only a few commands, or there is none", []).append("%d:%d" % one)
			continue
		var lines := 0
		var rooms := 0
		var was := field.room.id
		var said := -1
		var i := 0
		var run := field.people.scripts.running(1, one[1])
		while i < 20000 and Time.get_ticks_msec() - began < (limit + 2) * 1000 and field.people.scripts.running(1, -1):
			i += 1
			if i % 12 == 0:
				field._talk = true
				field._talk_way = randi() % 3 - 1             # up, down or neither: some ask again until it is the right answer, and at the ends of the list the hand stops
				if field.people.plate and field.people.plate.up:     # the note that somebody joins or leaves goes away by the other button
					field._kick = true
			field._physics_process(1.0 / 60)
			if field.people.message.up and field.people.message.line != said:
				said = field.people.message.line
				lines += 1
			if field.room.id != was:
				was = field.room.id
				rooms += 1
			if field._busy:
				await process_frame
		var left := field.people.scripts.running(1, -1)      # this scene or one it has begun
		var end := "ends" if not left else "stays at %d of script %d, waits %s%s" % [left.pc, left.number, left.waits, "" if i >= 20000 else ", time over"]
		if run and not run.pc and i < 2:
			end = "ends at once"
		ways.get_or_add(end.get_slice(" at ", 0) if not "once" in end else end, []).append("%d:%d (%d s, %d lines, %d rooms%s)" % [one[0], one[1], i / 60, lines, rooms, ", " + end if "stays" in end else ""])
	for k: String in ways:
		print("%s: %d %s" % [k, ways[k].size(), ways[k].slice(0, 14)])
	print("not moved over: ", field.people.scripts.unknown)
	OS.kill(OS.get_process_id())                         # quit() takes half a minute after many rooms
