extends SceneTree

func _initialize() -> void:
	call_deferred("check")

func check() -> void:
	var mods := Mods.new("user://none", true)
	mods.mount(PortHome.data())
	var show := PortSceneShow.open(PortHome.data(), mods)
	show._longs.clear()
	show.data = "user://test-%d" % Time.get_ticks_usec()
	var folder := show.data.path_join("films")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	root.add_child(show)
	FileAccess.open(folder.path_join("pending"), FileAccess.WRITE).close()
	show.command(0x7c, 0, PackedInt64Array([9]))
	await process_frame
	if not paused or show.film != 9:
		quit(1)
		return
	var duration := FileAccess.open(folder.path_join("long.json"), FileAccess.WRITE)
	duration.store_string('{"9":256.8}')
	duration.close()
	FileAccess.open(folder.path_join("9.ogv"), FileAccess.WRITE).close()
	await create_timer(0.6).timeout
	if paused or show.film != 9 or not is_equal_approx(show._film_long, 256.8):
		quit(2)
		return
	show.end_film()
	show.queue_free()
	for item in ["pending", "9.ogv", "long.json"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(item)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(show.data))
	await process_frame
	print("PROGRESSIVE FILM PASS")
	quit()
