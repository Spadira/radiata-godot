extends SceneTree
## Somebody's own clock stands while he is spoken to and runs while he turns back after it (Person_Update 0038b2d0, Person_KeepTime 0038a770). Point 1560.
## Run: --headless -s port/talk_clock_check.gd

var wrong := 0                     # faults


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## The case, then the end.
func _go() -> void:
	_turns_back()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A line of the answer: right, or WRONG and counted.
func _say(good: bool, text: String) -> void:
	wrong += int(not good)
	print("%s  %s" % ["right" if good else "WRONG", text])


## A minute of the clock goes by: his own stands while he speaks, runs while he turns back and afterwards.
func _turns_back() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://talk_clock_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var f := PortField.new()
	root.add_child(f)
	f.start(data, Mods.new(data.path_join("../mods"), false), "a9", 1)
	f.set_physics_process(false)
	f.set_process(false)
	var who: PortPeople.One
	for one: PortPeople.One in f.people.ones.values():
		var stays := one.ends < 0 or one.ends > f.state.second() + 7200      # his part does not end meanwhile
		if one.actor and not one.made and one.plan and stays and f.people.scripts.running(one.kind, one.piece, one.id):
			who = one
			break
	if not who:
		_say(false, "nobody in a9 with a script of the day")
		return
	who.noted = f.state.second()
	for x: Array in [[1, 0], [2, 60], [3, 60], [0, 60]]:
		who.talk = x[0]
		who.passed = who.actor.to                          # no point of his way is behind him, which would set his clock
		var was := who.clock
		f.state.clock += 60
		f.people._keep_time(who)
		_say(who.clock - was == x[1], "person %d, talk %d: his clock went on by %d of 60, should be %d" % [who.id, x[0], who.clock - was, x[1]])
