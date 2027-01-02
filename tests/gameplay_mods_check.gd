extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var base := PortHome.folder()
	var data := PortHome.data()
	var folder := ProjectSettings.globalize_path("user://gameplay-%d" % Time.get_ticks_usec())
	var sample := folder.path_join("sample")
	DirAccess.make_dir_recursive_absolute(sample)
	DirAccess.copy_absolute(base.path_join("mods/off-example-gameplay/content.json"), sample.path_join("content.json"))
	var mods := Mods.new(folder)
	mods.mount(data)
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_V
	assert(PortPad.pressed(key) == "cross")
	assert(PortPad.BUTTONS.cross == [JOY_BUTTON_X])
	assert(PortAutoMind.new()._next == 12)
	var entries := PortMenu.entries().map(func(e: Array) -> String: return e[0])
	assert(entries.slice(0, 3) == ["Items", "Status", "Save"] and not entries.has("Links"))
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.set_process(false)
	PortField.silent = true
	assert(field.start(data, mods, "a3", 1))
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	var clock := field.state.clock
	field.state.step()
	assert(field.state.clock == clock + 30)
	var fight := PortFight.new(data)
	var rewards := PortRewards.new(field.state, data)
	rewards.dagols = 10
	rewards.experience = 10
	var result := rewards.hand_out(fight, 0x100)
	assert(result.dagols == 20 and result.experience == 15)
	fight.free()
	var people := field.people
	people.message.close()
	people.leader.at = people.ones[901].actor.at - Vector3(0,0,70)
	people.leader.heading = 0
	assert(people.talk())
	assert(people.message._pages.size() == 3)
	assert(people.message._pages[2].text.ends_with("See you outside!"))
	people.message.close()
	field._round_done()
	var eye: Vector3 = field.rails.target + (field.rails.eye - field.rails.target) * 1.15
	eye.y += 15
	assert(field._eye_is[0].is_equal_approx(eye * Vector3(0.01,-0.01,-0.01)))
	var report := preload("res://scene_map.gd").new()
	var nodes := report.build(data)
	assert(nodes["dialogue guide.welcome"].links[0][0] == "dialogue guide.directions")
	assert(nodes["visitor 901 · Guide"].links[0][0] == "dialogue guide.welcome")
	assert(nodes["room a3 / 0"].links[0][0] == "scene 505")
	report._node("test")
	report._scan("test", [0,0,0,0x106,9010,0x810104,12], "?")
	assert(nodes.test.links[1][0] == "scene 9010 / 12")
	Mods.content.dialogues["guide.farewell"].next = "guide.welcome"
	assert(Mods.content.sequence("guide.welcome").is_empty())
	Mods.content.dialogues["guide.farewell"].next = "missing"
	assert(Mods.content.sequence("guide.welcome").is_empty())
	field.queue_free()
	PortStock.clear()
	await process_frame
	await process_frame
	DirAccess.remove_absolute(sample.path_join("content.json"))
	DirAccess.remove_absolute(sample)
	DirAccess.remove_absolute(folder)
	Mods.new(folder).mount(data)
	assert(PortPad.pressed(key) == "square" and PortPad.BUTTONS.cross == [JOY_BUTTON_A])
	assert(PortMenu.entries() == PortMenu.ENTRIES)
	assert(PortAutoMind.new()._next == 20)
	print("GAMEPLAY MODS PASS")
	quit()
