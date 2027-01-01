extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var base := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	var data := base.path_join("data")
	var folder := ProjectSettings.globalize_path("user://mods-%d" % Time.get_ticks_usec())
	var sample := folder.path_join("off-sample")
	DirAccess.make_dir_recursive_absolute(sample)
	DirAccess.copy_absolute(base.path_join("mods/off-example-content/content.json"), sample.path_join("content.json"))
	Mods.new(folder).mount(data)
	assert(Mods.content.guests.is_empty())
	DirAccess.rename_absolute(sample, folder.path_join("sample"))
	var extra := folder.path_join("z")
	DirAccess.make_dir_recursive_absolute(extra.path_join("data/sound/noises"))
	var file := FileAccess.open(extra.path_join("content.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"patches":{"rooms/a3/walk.json":{"floor":{"0":{"number":1234}}},"scripts/room_texts/a3.json":{"0":{"1":{"0":{"text":"Garden room"}}}},"scripts/trade.json":{"things":{"823":{"0":8}}},"moves/1083.json":{"777":{"length":12,"tracks":[]}},"scripts/scenes/9001.json":{"1":{"":[21255749,0,0,0]}}}}))
	file.close()
	var audio := "sound/noises/test.ogg"
	DirAccess.copy_absolute(data.path_join("sound/noises/005cadbf39d3.ogg"),extra.path_join("data/"+audio))
	var mods := Mods.new(folder)
	mods.mount(data)
	assert(Mods.content.wave(data.path_join(audio)) != null)
	assert(PortPage.said(data,"captions",0) == "Might")
	assert(PortBag.thing(data,823).name == "Village Tea")
	assert(PortGoods.price(data,823) == 8 and PortGoods.gets(data,823) == 3)
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.set_process(false)
	PortField.silent = true
	assert(field.start(data,mods,"a3",1))
	assert(field.jack.moves.has(777))
	assert(PortGoods.lines(field.state,data,PortGoods.BUY,112,1).size() == 2)
	var people := field.people
	assert(field.ground.pieces[0].number == 1234)
	assert(people._texts_of_room()["0"][1][0].text == "Garden room")
	assert(people.has_scene(9001))
	assert(people.ones[900].actor)
	people.message.close()
	people.leader.at = people.ones[900].actor.at - Vector3(0,0,70)
	people.leader.heading = 0
	field.state.flags[0] = 0
	for i in range(3):
		assert(people.talk())
		people.message.close()
		if i == 0:
			PortBag.add(field.state,data,1,823,1)
	assert(field.state.things[1][824] == 1)
	var saved := PortSave._values(JSON.parse_string(JSON.stringify(PortSave.take(field))))
	assert(saved.state.mod_quests["example.tea"] == 2)
	assert(field.enter("a5",1))
	assert(not people.ones.has(900))
	for path in ["sample/content.json","z/content.json","z/data/"+audio,"z/data/sound/noises","z/data/sound","z/data","z","sample"]:
		DirAccess.remove_absolute(folder.path_join(path))
	DirAccess.remove_absolute(folder)
	people.command(6, 0, PackedInt64Array([9001]), PortScripts.open([0, 0, 0], 1, 0, 1))
	assert(people.words_of(1, 1, 1).size() == 4)
	field.queue_free()
	PortStock.clear()
	await process_frame
	await process_frame
	print("CONTENT MODS PASS")
	quit()
