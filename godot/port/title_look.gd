extends SceneTree
## Pictures of the title as it runs:  -s port/title_look.gd -- FOLDER/NAME SECOND,SECOND,..  ("menu" first: without what comes before)

## Everything is in _go, since it has to wait.
func _initialize() -> void:
	_go()


## Waits for each second named, takes a picture and prints where the script is. SECOND:ACTION presses something instead.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	var title := PortTitle.open(root, data, Mods.new(data.path_join("../mods"), false))
	var when := args[1].split(",")
	if when[0] == "menu":
		title.stage.at_once()
		when.remove_at(0)
	var t := 0
	for w in when:
		if ":" in w:                                     # SECOND:ACTION
			while t < float(w.get_slice(":", 0)) * 60:
				await physics_frame
				t += 1
			title.act(w.get_slice(":", 1))
			continue
		while t < float(w) * 60:
			await physics_frame
			t += 1
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s_%04d.png" % [args[0], int(float(w) * 10)])
		print(w, " word ", title.stage._run.pc if title.stage._run else -1, " time ", title.stage.motion.time, " dark ", title.stage.dark, " music ", title.stage.sound.piece)
	OS.kill(OS.get_process_id())
