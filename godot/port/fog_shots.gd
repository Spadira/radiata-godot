extends SceneTree
## Pictures of rooms with fog, and Jack with his shadow before the camera:  -s port/fog_shots.gd -- FOLDER ROOM...      RADIATA_FOG=0 in the environment: without the fog of fog.gd
## The same chance every time, so that two copies of the project, or with and without that fog, can be laid side by side.


## Begins; pictures have to be waited for.
func _initialize() -> void:
	_go()


## One room after the other, from its first way in.
func _go() -> void:
	var words := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", true)
	PortField.silent = true
	await process_frame
	for room: String in words.slice(1):
		seed(1)
		var field := PortField.new()
		field.state.clock = 12 * PortState.HOUR
		root.add_child(field)
		field.start(data, mods, room, 1)
		field.hand_out()
		for i in 150:
			await physics_frame
		field.set_physics_process(false)
		field.set_process(false)
		for i in 4:
			await process_frame
		root.get_texture().get_image().save_png("%s/%s.png" % [words[0], room])
		print("%s: fog %s" % [room, PortFog.over_all(data)])
		field.queue_free()
		for i in 4:
			await process_frame
	print("done")
	OS.kill(OS.get_process_id())
