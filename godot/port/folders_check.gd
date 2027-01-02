extends SceneTree
## Files of the converted data that are missing, damaged or come from another folder, and files that cannot be written:  -s port/folders_check.gd
## Needs no data: it makes small folders of its own under the user folder of the program.

const STORY := "res://port/story_check.gd"

var failed := 0  # how many tests failed


## Begins; the rest has to wait for the first picture.
func _initialize() -> void:
	_go.call_deferred()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## A file of one of the folders.
func _put(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


## All tests, one after the other.
func _go() -> void:
	await process_frame
	var here := OS.get_user_data_dir().path_join("folders_check")
	_two_folders(here)
	_quick(here)
	_pages(here)
	_story(here)
	print("folders_check: %d WRONG" % failed)
	quit(int(failed > 0))


## Words, names and the order of see-through parts belong to the folder that is asked, also the second one, and the first one again.
func _two_folders(here: String) -> void:
	for key: String in ["a", "b"]:
		_put(here.path_join(key + "/scripts/menu.json"), JSON.stringify({labels = [key, "last"], beds = {"3": "bed " + key}}))
		_put(here.path_join(key + "/names.json"), JSON.stringify({str(PortPeople.file_of(1)): key}))
		_put(here.path_join(key + "/room_order.json"), JSON.stringify({key: []}))
	for key: String in ["a", "b", "a"]:
		var at := here.path_join(key)
		PortRoomOrder.open(at, "unused", null)
		_say(PortPage.said(at, "labels", 0) == key and PortMenu.name_of(at, 1) == key and PortRoomOrder._all.keys() == [key], "folder %s: word %s, name %s, rooms %s" % [key, PortPage.said(at, "labels", 0), PortMenu.name_of(at, 1), PortRoomOrder._all.keys()])
	var at := here.path_join("a")
	for x: Array in [[-1, "none"], [2, "none"], [1, "last"], ["0", "a"], ["1", "last"], ["9", "none"], ["x", "none"], ["", "none"]]:
		var got: Variant = PortPage.said(at, "labels", x[0], "none")
		_say(got == x[1], "word %s of a list of two: %s" % [var_to_str(x[0]), got])
	_say(PortPage.said(at, "beds", 3, "none") == "bed a" and PortPage.said(at, "beds", "3", "none") == "bed a" and PortPage.said(at, "beds", -1, "none") == "none", "words with a name are found by number and by name")


## What lets people walk faster: a file that is missing or damaged at first counts as soon as the right one is there.
func _quick(here: String) -> void:
	var state := PortState.new()
	state.things[1] = {7: 1}
	state.worn[1] = {7: 1}
	_say(7 in state.worn_by(1), "he wears thing 7: %s" % [state.worn_by(1)])
	for first: String in ["", "[]", "{ damaged", "{\"7\": 5}"]:
		var at := here.path_join("quick%d" % first.hash())
		var file := at.path_join("battle/things.json")
		DirAccess.remove_absolute(file)
		if first:
			_put(file, first)
		var before: Variant = PortGoods.quicker(state, at, 1)
		_put(file, JSON.stringify({"7": {effect = PortGoods.QUICKENS, whole = 20}}))
		var after: Variant = PortGoods.quicker(state, at, 1)
		_say(before == 0 and after == 20, "things.json %s: %s percent, then the right file: %s" % [first if first else "missing", before, after])


## The list of a page that cannot be written is told.
func _pages(here: String) -> void:
	var page := PortPage.new()
	_put(here.path_join("file"), "in the way")
	var lists: Script = load("res://port/page_list.gd")
	var told: Variant = lists.call("write", page, here.path_join("file/list.json"))
	_say(told is String and told != "", "a list that cannot be written: %s" % [told])
	told = lists.call("write", page, here.path_join("list.json"))
	_say(told is String and told == "" and FileAccess.get_file_as_string(here.path_join("list.json")) == "[]", "one that can: %s" % [told])
	page.free()


## The story robot: what it notes is never lost, and it sees every difference after loading.
func _story(here: String) -> void:
	var robot: Script = load(STORY)
	var path := here.path_join("tale.json")
	for end: String in ["", ".old", ".new"]:
		DirAccess.remove_absolute(path + end)
	_say(robot.kept(path) == {}, "no file: nothing")
	_say(robot.keep(path, {n = 1}) and robot.keep(path, {n = 2}) and robot.kept(path).get("n") == 2 and robot.kept(path + ".old").get("n") == 1, "written twice: the last is read, the one before is beside it")
	_put(path, "{\"n\": 3, \"more\": [1, 2")
	_say(robot.kept(path).get("n") == 1, "cut off: the one before is read")
	_say(robot.keep(path, {n = 4}) and robot.kept(path).get("n") == 4 and robot.kept(path + ".old").get("n") == 1, "written over a damaged one: the last good one stays")
	DirAccess.remove_absolute(path)
	_say(robot.kept(path).get("n") == 1, "lost between two steps of writing: the one before is read")
	_put(path, "")
	_put(path + ".old", "[]")
	_say(robot.kept(path) == {}, "both damaged: nothing")
	_say(not robot.keep(here.path_join("file/tale.json"), {n = 1}), "it cannot be written: that is told")
	var was := {room = "a3", plans = {"2": [1, 0, 0, 0]}, book = JSON.from_native({2: {5: 1}, 3: {}})}
	_say(robot.differences(was, was) == [], "nothing is another")
	var fewer := {state = {flags = JSON.from_native(PackedByteArray([1])), vars = JSON.from_native(PackedInt32Array([3]))}}
	var more := {room = "a3", state = {extra = true, flags = JSON.from_native(PackedByteArray([1, 2])), vars = JSON.from_native(PackedInt32Array([4, 5]))}}
	_say(robot.differences(fewer, more).size() == 5, "new fields, longer arrays and a changed variable")
	_say(robot.differences(more, fewer).size() == 5, "missing fields, shorter arrays and a changed variable")
	_say(robot.differences(fewer, {state = {flags = fewer.state.vars, vars = fewer.state.vars}}).size() == 1, "changed array type")
	for x: Array in [
			["a plan more", {plans = {"2": [1, 0, 0, 0], "3": [1, 0, 0, 0]}}], ["a plan less", {plans = {}}], ["another plan", {plans = {"2": [2, 0, 0, 0]}}],
			["a person less in the book", {book = JSON.from_native({3: {}})}], ["a person more", {book = JSON.from_native({2: {5: 1}, 4: {1: 1}})}], ["another value", {book = JSON.from_native({2: {5: 2}})}],
			["another room", {room = "a5"}]]:
		var other: Array = robot.differences(was, was.merged(x[1], true).merged(was))
		_say(other.size() == 1, "%s: %s" % [x[0], other])
	var loaded: Variant = JSON.from_native({2: {5: 1, PortPeople.JUST_LOADED: 1}, 7: {PortPeople.JUST_LOADED: 1}})
	_say(robot.differences(was, was.merged({book = loaded}, true)) == [], "that somebody was loaded is no difference")
