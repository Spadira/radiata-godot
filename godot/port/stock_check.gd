extends SceneTree
## Rooms and figures with fur or second pictures are asked for while their threads are still at it, as at a door he runs through:  -s port/stock_check.gd
## The threads need the main one for the corners of a mesh; if that only waits, the game stands still for ever (PortStock._wait).

const STANDS := 8000                 # ms without anything new: it stands still
const FIGURES := 150                 # as many are enough

var _at := ""                        # what is being read
var _watch := Thread.new()           # looks whether it goes on


## Begins; the rest has to wait for the first picture.
func _initialize() -> void:
	_go()


## Everything once, each with another time between the order and the question.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", true)
	_watch.start(_look)
	var n := 0
	var failed := 0
	var rooms := _with_layers(data.path_join("rooms"))
	for id: String in rooms:
		_at = "room " + id
		PortStock.order_room(data, id, mods)
		OS.delay_msec(n % 7 * 5)
		var room := PortStock.room(data, id, mods)
		if not room:
			failed += 1
			print("WRONG  cannot load room ", id)
			continue
		room.free()
		n += 1
	print("right  %d rooms" % n if rooms else "WRONG  no room with second pictures is there")
	var figures := 0
	var people := _with_layers(data.path_join("persons")).slice(0, FIGURES)
	for file: String in people:
		_at = "figure " + file
		PortStock.order_person(data, file, mods)
		OS.delay_msec(figures % 7 * 5)
		var got := PortStock.body(data, file, mods)
		if not got:
			failed += 1
			print("WRONG  cannot load figure ", file)
			continue
		got[0].free()
		figures += 1
	print("right  %d figures" % figures if people else "WRONG  no figure with second pictures is there")
	print("%d WRONG" % (failed + int(rooms.is_empty()) + int(people.is_empty())))
	OS.kill(OS.get_process_id())


## The names in this folder that have a layers.json.
func _with_layers(folder: String) -> Array:
	return Array(DirAccess.get_directories_at(folder)).filter(func(f: String) -> bool: return FileAccess.file_exists(folder.path_join(f + "/layers.json")))


## Ends the program when nothing new has come for a while; the main thread can not do it then.
func _look() -> void:
	var was := ""
	while true:
		OS.delay_msec(STANDS)
		if was == _at:
			print("WRONG  it stands still at %s\n1 WRONG" % _at)
			OS.kill(OS.get_process_id())
		was = _at
