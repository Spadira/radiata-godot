extends SceneTree
## Pictures of the trails behind six missiles (data/battle/trails.json), each swung through a bow before the camera at noon and at night:  -s port/trail_shots.gd -- FOLDER


## Begins; pictures have to be waited for.
func _initialize() -> void:
	_go()


## One picture for each first trail of a figure.
func _go() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", true)
	var of: Dictionary = PortKnown.json(data.path_join("battle/trails.json"))["of"]
	PortField.silent = true
	await process_frame
	for hour: int in [12, 22]:
		var field := PortField.new()
		field.state.clock = hour * PortState.HOUR
		root.add_child(field)
		field.start(data, mods, "a3", 1)
		field.hand_out()
		for i in 90:
			await physics_frame
		field.set_physics_process(false)
		for figure: String in of:
			var one: Array = []
			for what: String in of[figure]:
				if of[figure][what] and of[figure][what][0] is Array:
					one = of[figure][what][0]
					break
			if not one:
				continue
			var band := PortBand.open(data, mods, PackedInt64Array(one[3]))
			if not band:
				print("%s: no trail" % figure)
				continue
			field.add_child(band)
			var eye := field.camera.global_transform
			for i in 24:
				var turn := eye * Transform3D(Basis(Vector3.BACK, 1.6 - i * 0.12), Vector3(0, -0.3, -4))
				var places: Array[Transform3D] = [turn.translated_local(Vector3(0, 0.3, 0)), turn.translated_local(Vector3(0, 1.1, 0))]
				band.b = 1
				band.step(places, 1.0)
			for i in 5:
				await process_frame
			root.get_texture().get_image().save_png("%s/%s_%d.png" % [out, figure, hour])
			print("%s at %d: %s" % [figure, hour, one[3]])
			band.free()
		field.queue_free()
		for i in 4:
			await process_frame
	print("done")
	OS.kill(OS.get_process_id())
