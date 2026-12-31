extends SceneTree
## Things of rooms that change their shape (room_shapes.gd, data/room_shapes.json): has every one of the list its shapes, and do order, hour and the room's own motion set them at the right time?
## godot --headless -s port/room_shapes_check.gd        PORT_ROOM_SHAPES=FILE: another room_shapes.json

const Verdict := preload("res://port/verdict.gd")

var data := ""                     # folder of the game's data
var asked := 0                     # so many tests
var wrong := 0                     # how many of them failed


## One test; only a wrong one is told.
func tell(what: String, right: bool) -> void:
	asked += 1
	if not right:
		wrong += 1
		print("WRONG  " + what)


## Every room of the list, then a lift, a door of leaves and a flower that closes by the hour.
func _initialize() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortRoomShapes.of(data, "")
	for id: String in PortRoomShapes._all:
		var room := Room.open(data, id, Mods.new("", true))
		var those: Dictionary = PortRoomShapes.of(data, id)
		for n: String in those["meshes"]:
			var o := room.objects.get_node_or_null(NodePath(n)) as MeshInstance3D
			tell("%s: %s has its shapes" % [id, n], o != null and o.get_blend_shape_count() == PortRoomShapes.about(those["meshes"], n)["shapes"].size())
		var values := PortRoomValues.open(data, id, room, _info(id), null)
		tell("%s: something sets them" % id, values != null and values._changes.size() > 0)
		room.free()
	_lift()
	_together()
	_timed("f0", "DOORA01L", PortRoomValues.ORDER)
	_timed("f0", "WLD_hana07", PortRoomValues.HOUR)
	_timed("7b", "gobri_hat05", PortRoomValues.OWN)
	print(Verdict.line("room_shapes_check", asked, wrong, "tests"))
	quit(int(wrong > 0 or asked == 0))


## The walk.json of a room.
func _info(id: String) -> Dictionary:
	return PortKnown.json(data.path_join("rooms/%s/walk.json" % id))


## The stem of the lift in 126 stays under the cap wherever that is: up at rest, on its way, and below.
func _lift() -> void:
	var room := Room.open(data, "126", Mods.new("", true))
	var motion := PortMotion.open(data.path_join("rooms/126"), _info("126"), 0)
	motion.values = PortRoomValues.open(data, "126", room, _info("126"), null)
	var stem := room.objects.get_node("ere_kuki_k01") as MeshInstance3D
	var cap := room.objects.get_node("ere_k01") as MeshInstance3D
	motion.play("EVA_kinokoev01", 2, 30, 150, 1, 0)
	for k in 110:
		motion.step(0)
		motion.show(room, 1)
		if k % 10 == 0:
			tell("the stem ends below the top of the cap, round %d: %.2f and %.2f m" % [k, _top(stem), _top(cap)], _top(stem) <= _top(cap) + 0.02)
	tell("below, the stem is short: %.2f m" % _top(stem), _top(stem) < 2.0)
	room.free()


## All that have one mesh change with the one that owns it.
func _together() -> void:
	var room := Room.open(data, "7b", Mods.new("", true))
	var values := PortRoomValues.open(data, "7b", room, _info("7b"), null)
	values.own(6)
	var first := (room.objects.get_node("gobri_hat05") as MeshInstance3D).get_blend_shape_value(0)
	for n: String in ["gobri_hat02", "gobri_hat04"]:
		tell("%s goes with the first: %.2f" % [n, first], first > 0.1 and (room.objects.get_node(n) as MeshInstance3D).get_blend_shape_value(0) == first)
	room.free()


## How high the highest corner of an object is now, metres.
func _top(o: MeshInstance3D) -> float:
	var out := -INF
	for s in o.mesh.get_surface_count():
		var rest: PackedVector3Array = o.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		var shapes: Array = (o.mesh as ArrayMesh).surface_get_blend_shape_arrays(s)
		for i in rest.size():
			var at := rest[i]
			for k in shapes.size():
				at += (shapes[k][Mesh.ARRAY_VERTEX][i] - rest[i]) * o.get_blend_shape_value(k)
			out = maxf(out, (o.transform * at).y)
	return out


## Only this one of the three times moves the object, and it goes as far as its track says.
func _timed(id: String, called: String, goes: int) -> void:
	var room := Room.open(data, id, Mods.new("", true))
	var values := PortRoomValues.open(data, id, room, _info(id), null)
	var o := room.objects.get_node(called) as MeshInstance3D
	var node := -1
	for k: String in room.info["live"]:
		if room.info["live"][k]["name"] == called:
			node = int(k)
	var track: Array = PortRoomShapes.of(data, id)["tracks"][str(node)][1][0]
	var most := 0.0
	var at := 0.0
	for key: Array in track[1][3]:
		if key[1] > most:
			most = key[1]
			at = key[0]
	for way: Array in [[PortRoomValues.OWN, values.own], [PortRoomValues.HOUR, values.by_hour], [PortRoomValues.ORDER, values.at.bind(at)]]:
		var before := o.get_blend_shape_value(int(track[0]))
		way[1].call(node if way[0] == PortRoomValues.ORDER else at)
		var now := o.get_blend_shape_value(int(track[0]))
		tell("%s %s, time %d: %.2f" % [id, called, way[0], now], absf(now - most * 0.01) < 0.01 if way[0] == goes else now == before)
	room.free()
