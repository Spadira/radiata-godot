extends "res://port/jobs_run_check.gd"
## Can a player who closed the game in the middle of a job of the guild go on?   HELP=0 FIGHTS=1 -s port/job_saves_check.gd -- LIST SECONDS SIDE FOLDER JOB
## FOLDER holds the autosaves of a run of jobs_run_check.gd with SAVES=FOLDER. Of those made while he has the job the first, the middle and the last one are loaded, and the last one before he
## reports it. From each he does what is left, on foot, and gets his reward. SECONDS is for each save. EVERY=1 takes all of them, ONLY=0021,0030 those.

var _bad := 0  # saves from which the job could not be brought to its end


## Looks through the saves, chooses, and tries.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var folder := args[3]
	_saves = ""                                          # nothing is written
	side = int(args[2])
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	_quiet()
	var on: Array[String] = []
	var finished: Array[String] = []
	for file in DirAccess.get_files_at(folder):
		if not file.trim_suffix(".json").is_valid_int():       # autosave.json itself and its older copy
			continue
		var vars: PackedInt32Array = JSON.to_native(PortSave.read_file(folder.path_join(file)).state.vars)
		if vars[19] == _number:
			on.append(file)
		elif vars[20] == _number:
			finished.append(file)
	print("job %d: %d autosaves with it, %d before the report" % [_number, on.size(), finished.size()])
	var chosen := OS.get_environment("ONLY").split(",", false)
	if chosen:
		on.assign(on.filter(func(file: String) -> bool: return file.trim_suffix(".json") in chosen))
		finished.assign(finished.filter(func(file: String) -> bool: return file.trim_suffix(".json") in chosen))
	elif not OS.has_environment("EVERY"):
		var some: Array[String] = []
		for i: int in [0, on.size() / 2, on.size() - 1]:
			if on and not on[i] in some:
				some.append(on[i])
		on = some
		finished = finished.slice(-1)
	if not on and not finished:
		_bad += 1
		print("WRONG  no save was tried")
	for file in on + finished:
		await _try(folder, file, int(args[1]))
	print("job_saves_check: %d WRONG of %d saves" % [_bad, on.size() + finished.size()])
	OS.kill(OS.get_process_id())


## Loads one save and brings the job to its end.
func _try(folder: String, file: String, seconds: int) -> void:
	var old := field
	began = Time.get_ticks_msec()
	time = seconds * 1000
	done.clear()
	failed.clear()
	field = PortSave.go_on(root, PortSave.read_file(folder.path_join(file)), old.data, old.mods, old)
	_quiet()
	legs = PortWalker.new()
	legs.tick = _tick
	legs.field = field
	await process_frame
	var where := "%s in %s, day %d %s" % [file, field.room.id, field.state.clock / PortState.DAY, field.state.hour_text()]
	await _wait(60)
	if field.state.vars[19] == _number:
		await _job()
	var worked: bool = field.state.vars[20] == _number
	for i in 12:                                        # Thanos is away for up to seven hours of the night, one try is an hour
		if field.state.vars[20] != 0:
			await _desk(_number)
	var good: bool = worked and field.state.vars[20] == 0 and field.state.flag(OFFERS + 2 * (_number - 1), 1) == 2
	_bad += int(not good)
	print("%s  job %d out of %s: done %s, to report %d, its mark %d (%.0f s)%s" % ["right" if good else "WRONG", _number, where, worked, field.state.vars[20], field.state.flag(OFFERS + 2 * (_number - 1), 1),
			(Time.get_ticks_msec() - began) / 1000.0, "" if good else "; " + legs.why])
