extends SceneTree
## Pictures of moments of story scenes, without a player: `-s port/scene_shots.gd -- OUT_PREFIX FILE:SCRIPT@WHEN,..`; WHEN = line that is up (3, or 3.40 = 40 rounds later), or wN = N rounds after the start, or fN = N rounds into a film,
## or pN = 60 rounds after the script came to its word N (as `pc` in the lists of the sweep).
## ROOM/FILE:SCRIPT@WHEN (the room hexadecimal) plays it in that room, without what the developers put before it: some scenes have no room of their own there, only the one the story has led to (659:1 belongs into 187).
## A third word sets flags first: 34c+1=2 is the pair 34c, 34d.
## The scene is run through as fast as it goes until then.


## The tree has to stand before anything can be played.
func _init() -> void:
	_go.call_deferred()


## Every moment asked for; "NOT REACHED" when it did not come.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	for x: String in args[1].split(","):
		var room := x.get_slice("/", 0) if "/" in x else ""
		x = x.get_slice("/", x.get_slice_count("/") - 1)
		var scene := x.get_slice("@", 0)
		var field := PortField.new()
		root.add_child(field)
		field.set_physics_process(false)
		if not field.start(data, Mods.new(data.path_join("../mods"), false), room if room else "a3", 1):
			quit(1)
			return
		await process_frame
		_flags(field, args)
		field.people.play_scene(int(scene.get_slice(":", 0)), int(scene.get_slice(":", 1)), not room)
		var asked := x.get_slice_count("@") - 1
		var again: bool = field.people._of_scene.get(scene.get_slice(":", 1), {}).get("", []).has(float(0x1f40))
		var i := 0
		var since := 0
		for k in range(1, asked + 1):
			var when := x.get_slice("@", k)
			var there := false
			while i < 30000 and not there:
				i += 1
				if not field.people.scripts.running(1, -1):
					if not again:
						break
					again = false
					i = 0
					field.people.message.close()
					_flags(field, args)
					field._physics_process(1 / 60.0)            # so that the end of the first is seen
					field.people.play_scene(int(scene.get_slice(":", 0)), int(scene.get_slice(":", 1)), false)
				var m := field.people.message
				var wait := int(when.get_slice(".", 1)) if "." in when else 25
				if when[0] == "w":
					there = i >= int(when.substr(1)) and not again
				elif when[0] == "f":
					there = field.people.show.film > 0 and field.people.show.film_at * 60 >= int(when.substr(1))
				elif when[0] == "p":
					var on := false
					for r in field.people.scripts.runs:
						on = on or r.kind == 1 and r.pc >= int(when.substr(1)) and not again
					since = since + 1 if on else 0
					there = since >= 60
				elif m.up and m.line == int(when):
					since += 1
					there = since >= wait and not again
				else:
					since = 0
				if not there and i % 20 == 0 and since == 0:
					field._talk = true
					field._kick = i % 600 == 0
				field._physics_process(1 / 60.0)
				if i % 60 == 0 or field.people.show.film:
					await process_frame
			for k2 in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			var file := "%s%s_%s.png" % [args[0], scene.replace(":", "-"), when]
			root.get_texture().get_image().save_png(file)
			if OS.has_environment("WHERE"):
				print("eye %s looks at %s, numbers %s; %s" % [field.people.shot.eye, field.people.shot.target, field.people.shot.numbers, ([field.people.led] + field.people.ones.values()).filter(func(o: PortPeople.One) -> bool: return o != null and o.actor != null).map(func(o: PortPeople.One) -> Array: return [o.id, Vector3i(o.actor.at), o.actor.shown, field.people.on_stage(o.id)])])
			print("%s %s: round %d, line %d %s" % [scene, "there" if there else "NOT REACHED", i, field.people.message.line, field.people.message._text.text.left(50).replace("\n", " ")])
		field.queue_free()
		await process_frame
	OS.kill(OS.get_process_id())


## Sets the flags of the third word: number of the flag (hexadecimal), + how many more belong to it, = the value.
func _flags(field: PortField, args: PackedStringArray) -> void:
	for f in args[2].split(",") if args.size() > 2 else PackedStringArray():
		field.state.set_flag(f.get_slice("+", 0).get_slice("=", 0).hex_to_int(), int(f.get_slice("+", 1).get_slice("=", 0)) if "+" in f else 0, int(f.get_slice("=", 1)))
