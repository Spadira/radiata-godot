extends SceneTree
## The way into a fight (fight_zoom.gd) and the order of what is see-through (room_order.gd). Needs a picture:
##   Godot --rendering-driver opengl3 --path godot -s port/zoom_check.gd
## A fight begins in the field, then a lesson: how long the old picture lasts, that nobody acts meanwhile, that bars come back and nothing is left over.
## Then every see-through part of some rooms: where Godot will sort it is compared with the nearest point of its ball, worked out here another way.

const ALL := 144                   # rounds of the original from the last picture to the room alone: 15 + 90 + 24 + 15
const ACTS: int = PortFightZoom.HOLDS + PortFightZoom.RUNS_OUT + PortFightOpening.LASTS      # and until everybody acts: 255, the last part is the flight of the camera
const ROOMS := ["3e7", "54", "30e", "dc", "3de"]

var _wrong := 0


## Begins; the rest has to wait for pictures.
func _init() -> void:
	_go.call_deferred()


## One line for each thing that is not as it should be.
func _hold(right: bool, what: String) -> void:
	if not right:
		_wrong += 1
		print("WRONG: ", what)


## All of it, one after the other.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortTitle.as_played(true)                            # as the player has it: once only tests saw the zoom, since they asked for it
	PortAuto.on = false
	for scene: int in [PortFightScene.USUAL, PortFightScene.LESSONS[0]]:
		var field := PortField.new()
		root.add_child(field)
		field.fights = true
		field.start(data, Mods.new("", true), "1", 1)
		field.people.sound.noting = true
		field.state.clock = 12 * 216000
		field.hand_out()
		for i in 60:
			await physics_frame
		await _into_fight(field, scene)
		field.process_mode = Node.PROCESS_MODE_DISABLED
		field.queue_free()
		await process_frame
	await _order(data)
	_moving(data)
	await _figures(data)
	print("zoom_check: %d WRONG" % _wrong)
	PortStock.clear()  # Standalone checks bypass main._exit_tree().
	quit()


## A fight against 1019 begins, with the script of this scene file beside it: rounds are counted until the old picture is gone. A script goes on as soon as the room comes, so then not all is still to the end.
func _into_fight(field: PortField, scene: int) -> void:
	var plays := scene in PortFightScene.LESSONS
	var days := field.people.days
	days.back = field.people.room
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = [], scene = scene}
	days.against(1019, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	for i in 300:
		await physics_frame
		if field.fight:
			break
	_hold(field.fight != null and is_instance_valid(field.zoom), "no fight, or it began without the zoom")
	if not field.fight or not is_instance_valid(field.zoom):
		return
	var places := {}
	for f in field.fight.fighters:
		places[f] = f.actor.at
	var rounds := 0
	var stood := 0                                       # rounds in which the old picture did not move yet: it waits for PortFightZoom.SETTLES pictures, and the first ones of a new room last several rounds
	var clock := 0.0
	var seen := 0                                        # round in which the bars came back
	var least: int = PortFightZoom.HOLDS + PortFightZoom.RUNS_OUT if plays else ACTS      # a script shows and hides them itself from when the room comes
	while is_instance_valid(field.zoom) and rounds < 400:
		if rounds > 2 and not seen and field.fight_show.flat.visible:
			seen = rounds
		await physics_frame
		rounds += 1
		if is_instance_valid(field.zoom) and field.zoom.visible:
			stood += int(field.zoom._time == clock)
			clock = field.zoom._time
		if is_instance_valid(field.zoom) and rounds < PortFightZoom.HOLDS + PortFightZoom.RUNS_OUT:
			_hold(field.fight.still > 0, "the fight does not wait in round %d" % rounds)
		if is_instance_valid(field.zoom) and not plays:
			for f in places.keys():
				if Vector2(f.actor.at.x - places[f].x, f.actor.at.z - places[f].z).length() > 1:
					_hold(false, "%d went on behind the zoom, round %d" % [f.actor.id, rounds])
					places.erase(f)
					break
	var all := ALL if plays else ACTS
	_hold(absi(rounds - stood - all) <= 3, "the zoom lasted %d rounds without the %d it stood, instead of %d" % [rounds - stood, stood, all])
	_hold(seen == 0 or seen >= least, "bars were seen in round %d of the zoom, not before %d" % [seen, least])
	for i in 3:
		await physics_frame
	if plays:
		_hold(field.fight_scene != null, "no script plays beside the lesson")
		for i in 200:
			await physics_frame
		_hold(field.people.message.up or field.fight_scene.scripts.runs.any(func(r: PortScripts.Run) -> bool: return r.pc > 0), "the lesson does not begin")
	else:
		_hold(field.fight_show.flat.visible, "the bars did not come back")
		_hold(field.fight.still < 1, "the fight stands still after the zoom")
	var opened := field.people.sound.notes.filter(func(n: Array) -> bool: return str(n[0]) == "0" and n[1] == PortField.ROOM_COMES[0]).size()
	_hold(plays or opened == 1, "the noise of the room that opens was heard %d times" % opened)
	print("zoom: ", rounds, " rounds, ", stood, " of them standing, bars in round ", seen, ", then a lesson" if plays else "")


## Pictures that slide or are films: do they still belong to what is drawn once the room has its order? 100 and 192 have them on parts of other layers than 2.
func _moving(data: String) -> void:
	for id: String in ["100", "192"]:
		var room := Room.open(data, id, Mods.new("", true))
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id)))
		var pictures := PortPictures.open(data, id, room, info, Mods.new("", true))
		PortRoomOrder.open(data, id, room)
		var drawn := {}
		for m: MeshInstance3D in room.objects.find_children("*", "MeshInstance3D", true, false):
			for s in m.get_surface_override_material_count():
				drawn[m.get_surface_override_material(s)] = true
		var held := 0
		for m in pictures._moving:
			for one: Array in m.on:
				held += one.size()
				_hold(one.all(func(how: Material) -> bool: return drawn.has(how)), "room %s: a picture of node %d moves that nobody draws" % [id, m.node])
		_hold(held > 0, "room %s has no moving pictures" % id)
		room.free()


## Where Godot sorts the see-through parts of each room.
func _order(data: String) -> void:
	for id: String in ROOMS:
		var room := Room.open(data, id, Mods.new("", true))
		root.add_child(room)
		await process_frame
		var order := PortRoomOrder.open(data, id, room)
		_hold(not order._rows.is_empty(), "room %s has no order" % id)
		var eye := Transform3D(Basis.from_euler(Vector3(-0.3, 0.7, 0)), Vector3(2, 6, 9))
		order.look(eye)
		var last := INF                                  # of the sky: what stands later in the file comes later
		for r: Array in order._rows:
			if r[4] in PortFigureOrder.UNSORTED:
				var sky: float = -(eye.affine_inverse() * r[1][0].global_position).z - r[1][0].sorting_offset
				_hold(sky < last - 0.5 and sky > PortFigureOrder.BEHIND, "room %s, %s of an unsorted layer is sorted at %.2f m, after %.2f" % [id, r[0].name, sky, last])
				last = sky
				continue
			var at: Transform3D = r[0].global_transform
			var near: float = -(eye.affine_inverse() * (at * (r[2] as Vector3))).z - r[3] * maxf(at.basis.x.length(), maxf(at.basis.y.length(), at.basis.z.length()))
			for m: MeshInstance3D in r[1]:
				if m.is_visible_in_tree():
					var sorts: float = -(eye.affine_inverse() * m.global_position).z - m.sorting_offset
					_hold(absf(sorts - near) < 0.01 + absf(near) * 1e-4, "room %s, %s is sorted at %.2f m, not %.2f" % [id, r[0].name, sorts, near])
		room.queue_free()


## Where Godot sorts the see-through parts of figures, and whether the mixed surfaces of one mesh come in their order. A folder behind -- is asked for figure_order.json instead of data.
func _figures(data: String) -> void:
	if OS.get_cmdline_user_args():
		PortFigureOrder._all = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0].path_join("figure_order.json")))
		PortFigureOrder._all_of = data
		for cached: Array in PortStock._bodies.values():
			cached[0].free()
		PortStock._bodies.clear()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.look_at_from_position(Vector3(3, 2, 9), Vector3(0, 1, 0))
	camera.make_current()
	var ahead := -camera.global_basis.z
	# 1491 has four mixed surfaces in its file; the fifth is the second picture over its skin (coats.gd).
	for file: String in {"1491": 5, "1241": 3, "1323": 2, "2179": 1}:
		var figure := Person.open(data, file, Mods.new("", true))
		root.add_child(figure)
		await process_frame
		PortFigureOrder._look()
		_hold(not figure._turns.is_empty(), "figure %s has no order" % file)
		var most := 0
		for r: Array in figure._turns:
			most = maxi(most, r[1].size())
			if not r[5] or not r[0].visible:
				continue
			var at: Transform3D = r[2][0].global_transform * (r[2][0].get_bone_global_pose(r[2][1]) if r[2].size() > 1 else Transform3D.IDENTITY)
			var near := PortFigureOrder.distance(at, r[3], r[4], camera.global_position, ahead)
			for k: int in r[1].size():
				var m: MeshInstance3D = r[1][k]
				var sorts := (m.global_position - camera.global_position).dot(ahead) - m.sorting_offset
				_hold(absf(sorts - near + k * PortFigureOrder.NEARER) < 0.0001 + absf(near) * 1e-5, "figure %s, %s %d is sorted at %.4f m, not %.4f" % [file, r[0].name, k, sorts, near])
				for s in m.get_surface_override_material_count():
					_hold(m.get_surface_override_material(s).render_priority == PortRoomOrder.TURNS[r[5]], "figure %s, %s has another layer than %d" % [file, r[0].name, r[5]])
		_hold(most == {"1491": 5, "1241": 3, "1323": 2, "2179": 1}[file], "figure %s: %d mixed surfaces of one mesh have a turn of their own" % [file, most])
		figure.queue_free()
	camera.queue_free()
