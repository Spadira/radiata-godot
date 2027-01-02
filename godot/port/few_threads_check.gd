extends SceneTree
## Reading ahead on a computer with few threads: a figure with fur or second pictures asks the drawing for its corners while the main thread waits for a file that stands
## behind it. Needs a window, and four threads: write [threading] worker_pool/max_threads=4 into godot/override.cfg for the run (only in a copy) and take it away afterwards.
##   -s port/few_threads_check.gd      ; if it stands for ever, the fault is back


## Every figure with a layers.json is ordered, behind it the walk.json of a room, and that one is asked for at once.
func _initialize() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var mods := Mods.new(data.path_join("../mods"), false)
	var wrong := 0
	var threads := int(ProjectSettings.get_setting("threading/worker_pool/max_threads"))
	print("threads: %d" % threads)
	var files := Array(DirAccess.get_directories_at(data.path_join("persons"))).filter(func(f: String) -> bool: return FileAccess.file_exists(data.path_join("persons/%s/layers.json" % f)))
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms"))).filter(func(r: String) -> bool: return FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % r)))
	var longest := 0
	var count := mini(40, mini(files.size(), rooms.size()))
	if count < 40:
		wrong += 1
		print("WRONG  need 40 layered figures and 40 rooms, have %d and %d" % [files.size(), rooms.size()])
	for i in count:
		var path := data.path_join("rooms/%s/walk.json" % rooms[i])
		PortStock.order_person(data, files[i], mods)
		PortKnown.order_one(path)
		var from := Time.get_ticks_msec()
		var got: Variant = PortKnown.take(path)
		longest = maxi(longest, Time.get_ticks_msec() - from)
		if not got is Dictionary or not got:
			wrong += 1
			print("WRONG  %s behind %s: nothing read" % [rooms[i], files[i]])
		if i % 8 == 7:
			await process_frame
	print("%d files, each behind a figure: the longest wait %d ms" % [count, longest])
	if threads != 4:
		wrong += 1
		print("WRONG  not four threads: see the head of this file")
	PortStock.clear()
	print("few_threads_check: %d WRONG" % wrong)
	quit(int(wrong > 0))
