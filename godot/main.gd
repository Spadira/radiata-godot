extends Node3D
## Walks a stand-in figure through rooms of the original disc.
## After "--":  walk=a3  the port: Jack with the game's own movements, floor and camera (port/field.gd)      room=a3  original (no mods)  test=a3,b4
##   title=1  the port from its start (port/title.gd)
##   persons=1083,1084  who walks (first) and who stands beside; 1083 Jack is the normal one      people=1083,1084  tests figures
##   bridge  shows what the running game sends (docs/bridge.md); bridge=FILE.png after=N saves the Nth picture and ends
##   press=ACTION:SECONDS holds a direction like a player would (ui_down:2), then prints the room and place
##   shots=ROOM:VIEW:FILE.png;...  VIEW = yaw,pitch,distance (",alone" behind it: without the room) or "game" (the room's own camera)

const SPEED := 3.2  # metres a second

var data := PortHome.data()  # folder of the converted data
var mods_folder := PortHome.folder().path_join("mods")  # what players change
var mods: Mods  # read from it
var _live: Bridge                       # when the real game sends the pictures
var room: Room  # that is shown
var hero := Node3D.new()  # his feet are here
var camera := Camera3D.new()  # behind him
var label := Label.new()  # room and keys
var yaw := 0.0  # of the camera, radians
var pitch := -0.5  # radians, below 0 = looks down
var distance := 7.0  # metres
var door_wait := 0.0  # seconds until doors work again
var note := ""  # a word about a door


## The program is left, by the title, the menu, the closing of the window or the end of a test: the figures kept in reserve go as well, and what only
## the walk through a3 and the bridge put into the tree.
func _exit_tree() -> void:
	PortStock.clear()
	PortProgram.end()
	for o: Node in [hero, camera, label]:
		if not o.get_parent():
			o.free()


## Does what stands behind "--"; without anything the plain walk through room a3.
func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	if PortHome.packed() and not args.has("walk"):          # somebody has opened the program itself: the title, nothing for makers
		args["title"] = "1"
	if PortHome.packed() and not args.has("scene-map"):
		PortProgram.begin(self)
	data = args.get("data", data)
	mods_folder = args.get("mods", mods_folder)
	mods = Mods.new(mods_folder, args.has("original"))
	if args.has("scene-map"):
		set_process(false)
		mods.mount(data)
		var destination := ProjectSettings.globalize_path("user://scene-map.html")
		if not preload("res://scene_map.gd").new().save(data, destination):
			push_error("Could not write " + destination)
			get_tree().quit(1)
			return
		print("Scene map saved to ", destination)
		if args["scene-map"] == "open":
			OS.shell_open(destination)
		get_tree().quit()
		return
	if args.has("title") or args.has("walk"):
		mods.mount(data)
	if args.has("people"):
		set_process(false)
		get_tree().quit(_test_people(args["people"].split(",")))
		return
	if args.has("catalog"):
		set_process(false)
		var catalog := preload("res://catalog.gd").new()
		add_child(catalog)
		var list: String = args.get("only", "")
		await catalog.run(data, args["catalog"], FileAccess.get_file_as_string(list).split("\n", false) if list.ends_with(".txt") else list.split(","))
		get_tree().quit()
		return
	if args.has("models"):
		set_process(false)
		get_tree().quit(_test_models(args["models"].split(",")))
		return
	if args.has("test"):
		set_process(false)
		var failed := _test(args["test"].split(","))
		if not args.has("shots"):
			get_tree().quit(failed)
			return
	if args.has("bridge"):
		_bridge(args["bridge"], int(args.get("after", "30")))
		return
	if args.has("title"):                            # title=1  the port from its start: new game, continue, load; card=FOLDER saved games of the original, saves=FOLDER own ones elsewhere
		set_process(false)
		PortSave.cards = args.get("card", PortSave.cards)
		PortSave.folder = args.get("saves", PortSave.folder)
		PortTitle.open(self, data, mods)
		return
	if args.has("walk"):
		set_process(false)
		await _walk(args)
		return
	var persons: PackedStringArray = args.get("persons", "1083").split(",")
	for i in persons.size():
		var who: Node3D = Person.open(data, persons[i], mods)
		if not who:
			who = _stand_in()
		who.position.x = ceili(i / 2.0) * (1.0 if i % 2 else -1.0)       # hero.position is where the feet are
		hero.add_child(who)
	add_child(hero)
	camera.fov = 50
	camera.far = 1500
	add_child(camera)
	var layer := CanvasLayer.new()
	add_child(layer)
	label.position = Vector2(16, 12)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)
	if not _enter(args.get("room", "a3"), int(args.get("door", "1"))):
		label.text = "No room data in %s\nRun setup first (see README.md)." % data
		set_process(false)
	if args.has("press"):
		Input.action_press(args["press"].get_slice(":", 0))
		await get_tree().create_timer(float(args["press"].get_slice(":", 1))).timeout
		Input.action_release(args["press"].get_slice(":", 0))
		print("now in %s at %s, %d fps" % [room.id, hero.position, Engine.get_frames_per_second()])
		if not args.has("shots"):
			get_tree().quit()
	if args.has("shots"):
		await _shots(args["shots"].split(";"))


## The port itself: walk=ROOM, door=N the way in. hour=14.5 the time of day, near=N beside person N, talk=1 and talks to him. For tests: go=X,Y:SECONDS;... holds the stick (up = 0,-1; X,Y,1 also strikes, X,Y,2 holds guard, X,Y,0 lets go), then pic=FILE.png is saved and it ends.
func _walk(args: Dictionary) -> void:
	PortPad.for_tests = true
	PortPad.notes = true
	PortSettings.apply()
	var field := PortField.new()
	field.fights = true
	field.state.clock = int(float(args.get("hour", "12")) * PortState.HOUR)
	add_child(field)
	if not field.start(data, mods, args["walk"] if args["walk"] else "a3", int(args.get("door", "1"))):
		label.text = "Room %s cannot be walked in yet. Run SETUP.cmd first (see README.md)." % args["walk"]
		label.position = Vector2(16, 12)
		add_child(label)
		return
	if args.has("look"):                             # look=FOLDER: a picture of each of rooms=A,B,.. from the way in, then it ends
		for id: String in args["rooms"].split(","):
			if field.enter(id, int(args.get("door", "1"))):
				await get_tree().create_timer(0.15).timeout
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(args["look"].path_join(id + ".png"))
		get_tree().quit()
	if args.has("near"):                             # near=N: beside person N
		var who: PortPeople.One = field.people.ones[int(args["near"])]
		if who.actor:
			await get_tree().create_timer(0.2).timeout
			field.jack.enter(field.ground, who.actor.at + Vector3(sin(who.actor.heading + 0.7), 0, cos(who.actor.heading + 0.7)) * 130, who.actor.heading + PI + 0.7)
	if args.has("talk"):                             # with near=N: he turns to him and talks
		await get_tree().create_timer(0.3).timeout
		field.press_talk()
		for i in int(args["talk"]) - 1:                # further presses, one every 0.4 s
			await get_tree().create_timer(0.4).timeout
			field.press_talk()
	if args.has("kick"):                             # kick=X,Y,Z,DEGREES: he stands there and kicks
		await get_tree().create_timer(0.8).timeout
		var f: PackedFloat64Array = args["kick"].split_floats(",")
		field.jack.enter(field.ground, Vector3(f[0], f[1], f[2]), deg_to_rad(f[3]))
		await get_tree().create_timer(4).timeout
		field._kick = true
	if args.has("press"):                            # press=SECONDS: the button again and again
		var often := Timer.new()
		add_child(often)
		often.timeout.connect(field.press_talk)
		often.start(float(args["press"]))
	if args.has("story"):                            # story=1: a new game, from its first scene on
		field.new_game()
	if args.has("scene"):                            # scene=N:M script M of scene file N begins
		field.people.play_scene(int(args["scene"].get_slice(":", 0)), int(args["scene"].get_slice(":", 1)))
	if args.has("fight"):                            # fight=ROOM:1018,1023,1023  a fight there against these; with=2,3 who comes along
		field.hand_out()
		for who: String in args.get("with", "").split(",", false):
			field.state.party.append([int(who), 0])
		field.people.days.back = field.people.room
		field.people.days.fight = {room = args["fight"].get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
		var place := 160
		for who: String in args["fight"].get_slice(":", 1).split(","):
			field.people.days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
			place += 1
		for i in args.get("links", "").split(",", false).size():      # links=1,7: these are known and lie on the buttons left, up, ..
			var link := int(args["links"].split(",")[i])
			field.state.flags[PortLinksPage.KNOWN + link] = 1
			field.state.flags[PortLinkChoice.LOCK] = 0           # and the page of links is not locked
			field.state.set_flag(PortLinksPage.CROSS + 8 * i, 7, link)
		field.people.days.fighting = true
	if args.has("open"):                             # open=N: he goes to door N and presses the button
		await get_tree().create_timer(0.3).timeout
		var spot := field.ground.at_door(int(args["open"]))
		for i in 32:                                   # whichever way he has to look for it
			field.jack.enter(field.ground, spot, i * TAU / 32)
			field.press_talk()
			for k in 3:
				await get_tree().physics_frame
			if field.state.flags[0x63]:
				break
	if not args.has("go"):
		return
	var n := 0
	for one: String in args["go"].split(";"):
		var way := one.get_slice(":", 0).split_floats(",")
		field.hand = Vector2(way[0], way[1])
		if way.size() > 2 and field.fight:                # X,Y,1: and strikes
			field.fight.strike = way[2] == 1
			field.hand_guards = way[2] == 2
			if way[2] >= 10 and way[2] < 14:            # X,Y,10 to 13: the link on button left, up, right, down
				(field.fight.led.actor as PortFighter).gauge = 100
				field.link_choice.choose(int(way[2]) - 10)
			if way[2] >= 100 and field.fight.led:       # X,Y,100+N: the leader gives command N
				var everybody := field.fight.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
				(field.fight.led.actor as PortFighter).gauge = 100
				print("command %d given: %s" % [int(way[2]) - 100, (field.fight.led.actor as PortFighter).orders.start(int(way[2]) - 100, null, null, everybody)])
		await get_tree().create_timer(float(one.get_slice(":", 1))).timeout
		print("room %s at %s heading %.0f, movement %d, %d fps" % [field.room.id, field.jack.at.snappedf(0.1), rad_to_deg(field.jack.heading), field.jack.moves.now, Engine.get_frames_per_second()])
		if args.has("pic"):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s_%d.png" % [args["pic"].get_basename(), n])
		n += 1
	get_tree().quit()


## The window of the bridge. shot: a picture is saved here after so many pictures, then it ends; else it runs on.
func _bridge(shot: String, after: int) -> void:
	set_process(false)
	var bridge := Bridge.new()
	_live = bridge
	var glow := Bridge.Glow.new()
	add_child(glow)
	bridge.glow = glow
	bridge.mosaic = Bridge.Mosaic.new()              # over the glow, in the order of the game: 8, 9
	add_child(bridge.mosaic)
	bridge.flare = Bridge.Flare.new()
	add_child(bridge.flare)
	bridge.seats = Bridge.Seats.new()                # 10
	bridge.seats.scene = glow.scene
	add_child(bridge.seats)
	bridge.flat = Bridge.Flat.new()                  # last: 11
	add_child(bridge.flat)
	glow.scene.add_child(bridge)                      # the glow needs the finished picture, so everything is drawn one viewport further in
	glow.scene.add_child(camera)
	camera.far = 1500
	camera.cull_mask = 1 | Bridge.Glow.LAYER       # not the bodies that throw shadows
	if not bridge.start(data, mods):
		push_error("Port %d is taken: is the bridge already open?" % Bridge.PORT)
		get_tree().quit(1)
		return
	var asked := shot.ends_with(".png")
	if asked:                                         # a test starts the game when this file is there
		var ready := FileAccess.open(shot.get_basename() + ".ready", FileAccess.WRITE)
		if ready:
			ready.store_string("listening")
			ready.flush()
		if not ready or ready.get_error() != OK:     # it would wait for ever
			push_error("The file that says the bridge is listening cannot be written: %s.ready" % shot.get_basename())
			get_tree().quit(1)
			return
		ready.close()
	var began := Time.get_ticks_msec()
	var late: Array[float] = []
	var path := []                                    # where Jack was, every half second
	while true:
		await get_tree().process_frame
		var fresh := bridge.poll()
		if fresh:
			bridge.aim(camera)
			camera.fov = rad_to_deg(2 * atan(bridge.half.y))
			glow.follow(camera)
		if not asked:
			continue
		await RenderingServer.frame_post_draw
		if fresh:
			late.append((Time.get_unix_time_from_system() - bridge.sent) * 1000)
			if late.size() % 30 == 0:
				for who: String in bridge.places():
					var at: Vector3 = bridge.places()[who]
					if who.begins_with("1083") and (path.is_empty() or path[-1] != [bridge.room_id, at.x, at.z]):
						path.append([bridge.room_id, at.x, at.z])
		if bridge.pictures >= after:
			get_viewport().get_texture().get_image().save_png(shot)
			late = late.slice(late.size() / 4)              # loading the first room is not lag
			late.sort()
			print("bridge: room %x, %d figures, %d pictures; from the game to the finished picture %.1f ms, at worst %.1f; places %s; Jack's way %s; particles %s; %d views of their own; %d pieces of text and menus, %d without their picture; not known %s %s" % [bridge.room_id,
					bridge.people.size(), bridge.pictures, late[late.size() / 2], late[-1], bridge.places(), path, bridge.effects.values().map(func(e: Node) -> int: return e.count), bridge.seats.shown, bridge.flat.pieces, bridge.flat.unknown, bridge.unknown, Bridge.Effect.unknown])
			break
		if Time.get_ticks_msec() - began > 45000:
			print("bridge: only %d pictures came in 45 seconds" % bridge.pictures)
			break
	get_tree().quit()


## A capsule for somebody whose figure is missing.
func _stand_in() -> Node3D:
	var body := CapsuleMesh.new()
	body.radius = 0.22
	body.height = 1.6
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.85, 0.35, 0.08)
	body.material = m
	var figure := MeshInstance3D.new()
	figure.mesh = body
	figure.position.y = 0.8
	var whole := Node3D.new()
	whole.add_child(figure)
	return whole


## Pictures of rooms, as described above.
func _shots(list: PackedStringArray) -> void:
	set_process(false)
	for one in list:
		var p := one.split(":", true, 2)
		if not _enter(p[0], 1):
			push_error("No room " + p[0])
			continue
		_aim()
		var cams: Dictionary = room.info["cameras"]
		if p[1] == "game" and cams.has("RailCam01") and cams.has("RailCam01Target"):
			var a: Array = cams["RailCam01"]
			var b: Array = cams["RailCam01Target"]
			camera.look_at_from_position(Vector3(a[0], a[1], a[2]), Vector3(b[0], b[1], b[2]))
		elif p[1] != "game":
			var v := p[1].split(",")
			yaw = deg_to_rad(float(v[0]))
			pitch = deg_to_rad(float(v[1]))
			distance = float(v[2])
			room.visible = v.size() < 4
			_aim()
		for i in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(p[2])
	get_tree().quit()


## The camera behind him.
func _aim() -> void:
	var eye := hero.position + Vector3(0, 1.0, 0)
	camera.look_at_from_position(eye + Vector3(0, 0, distance).rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw), eye)


## Another room, by this door. false = it is not converted.
func _enter(id: String, door: int) -> bool:
	var next := Room.open(data, id, mods)
	if not next:
		return false
	if room:
		room.queue_free()
	room = next
	add_child(room)
	hero.position = room.entry(door)
	door_wait = 1.0
	note = ""
	return true


## Walks, turns and writes what stands above.
func _process(delta: float) -> void:
	var move := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	move += Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var pad := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if pad.length() > 0.2 and move == Vector2.ZERO:
		move = pad
	var turn := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if turn.length() > 0.2:
		yaw -= turn.x * 2.5 * delta
		pitch = clampf(pitch - turn.y * 1.5 * delta, -1.4, -0.05)
	door_wait = maxf(door_wait - delta, 0.0)
	if move.length() > 0.1:
		var way := Vector3(move.x, 0, move.y).limit_length().rotated(Vector3.UP, yaw) * SPEED * minf(delta, 0.1)
		hero.rotation.y = atan2(-way.x, -way.z)
		for i in ceili(way.length() / 0.05):                  # the floor of a door is only 0.1 deep
			if _step(way / ceilf(way.length() / 0.05)):
				break
	_aim()
	label.text = "Room %s   %d fps   mods: %s\nWASD or left stick: walk    mouse drag or right stick: turn    wheel: zoom    M: mods on/off%s" % [
			room.id, Engine.get_frames_per_second(), ", ".join(mods.active) if mods.active else "off", "\n" + note if note else ""]


## One small step, sliding along walls; true if it led through a door.
func _step(step: Vector3) -> bool:
	for s: Vector3 in [step, Vector3(step.x, 0, 0), Vector3(0, 0, step.z)]:
		var g := room.ground(hero.position + s)
		if s.length() > 0 and g:
			hero.position = Vector3(hero.position.x + s.x, g[0], hero.position.z + s.z)
			if g[1] > 0 and g[1] < 100 and door_wait == 0.0:
				_door(g[1])
				return true
			return false
	return false


## Goes through a door of this room.
func _door(number: int) -> void:
	var d: Dictionary = room.info["doors"].get(str(number), {})
	if not d.has("room"):
		return
	var from := room.id
	if not _enter(d["room"], int(d["entry"])):
		note = "Door %d leads to room %s, which is not converted yet." % [number, d["room"]]
		door_wait = 1.0
	else:
		print("%s door %d -> %s" % [from, number, room.id])


## Mouse, wheel, and M for the mods.
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask:
		yaw -= e.relative.x * 0.006
		pitch = clampf(pitch - e.relative.y * 0.005, -1.4, -0.05)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(distance * 0.9, 1.5)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(distance * 1.1, 60.0)
	elif e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_M and _live:
		_live.change(Mods.new(mods_folder, not _live.mods.off))
	elif e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_M and room:
		mods = Mods.new(mods_folder, not mods.active.is_empty())
		var at := hero.position
		_enter(room.id, 1)
		hero.position = at


## Loads rooms without a window and compares them with what the converter wrote down.
func _test(rooms: PackedStringArray) -> int:
	var failed := 0
	for id in rooms:
		var r := Room.open(data, id, mods)
		if not r:
			print("FAIL %s: does not load" % id)
			failed += 1
			continue
		var tris := 0
		var bare := 0
		var objects := r.objects.find_children("*", "MeshInstance3D", true, false)
		for o: MeshInstance3D in objects:
			for s in o.mesh.get_surface_count():
				tris += o.mesh.surface_get_array_index_len(s) / 3
				var m := o.get_surface_override_material(s) as ShaderMaterial
				if not o.mesh.surface_get_material(s).resource_name.begins_with("plain") and not m.get_shader_parameter("picture"):
					bare += 1
		var lost: Array[String] = []
		for d: String in r.info["doors"]:
			if r.info["doors"][d].has("room") and r.info["doors"][d].has("pos") and not _reaches(r, int(d)):
				lost.append(d)
		var left: Array = r.info["skipped"].filter(func(why: String) -> bool: return not why.ends_with("placement is not a number"))       # 13 objects are like that on the disc
		var ok := objects.size() == int(r.info["objects"]) and tris == int(r.info["triangles"]) and bare == 0 and lost.is_empty() and left.is_empty()
		failed += int(not ok)
		print("%s %s: %d/%d objects, %d/%d triangles, %d without picture, doors out of reach: %s, mods: %d pictures, %d objects" % ["ok  " if ok else "FAIL", id,
				objects.size(), r.info["objects"], tris, r.info["triangles"], bare, ", ".join(lost) if lost else "none", r.modded_textures, r.changed_objects])
		r.free()
	print("%d of %d rooms ok" % [rooms.size() - failed, rooms.size()])
	return failed


## Loads figures without a window and compares them with what the converter wrote down.
func _test_people(files: PackedStringArray) -> int:
	var failed := 0
	for f in files:
		var p := Person.open(data, f, mods)
		var tris := 0
		var bare := 0
		var bones := 0
		var meshes: Array[Node] = p.find_children("*", "MeshInstance3D", true, false) if p else ([] as Array[Node])
		for o: MeshInstance3D in meshes:
			bones += o.skin.get_bind_count() if o.skin else 0
			for s in o.mesh.get_surface_count():
				tris += o.mesh.surface_get_array_index_len(s) / 3
				var m := o.get_surface_override_material(s) as ShaderMaterial
				if not o.mesh.surface_get_material(s).resource_name.begins_with("plain") and not m.get_shader_parameter("picture"):
					bare += 1
		var ok: bool = p != null and meshes.size() == p.info["meshes"].size() and tris == int(p.info["triangles"]) and bare == 0 and bones >= int(p.info["bones"]) and not p.info["skipped"]
		failed += int(not ok)
		if not ok:
			print("FAIL %s: %d meshes, %d triangles, %d bones, %d without picture%s" % [f, meshes.size(), tris, bones, bare, ", left out by the converter: %s" % [p.info["skipped"]] if p else ", does not load"])
		if p:
			p.free()
	print("%d of %d figures ok" % [files.size() - failed, files.size()])
	return failed


## The mods of tests/make_mod.py: what was changed in Blender must be here, and nothing else.
func _test_models(files: PackedStringArray) -> int:
	var failed := 0
	var none := Mods.new("", true)
	for f in files:
		var one := f.get_slice("/", 1)
		var room_too := f.begins_with("rooms")
		var a: Node3D = Room.open(data, one, none) if room_too else Person.open(data, one, none)
		var b: Node3D = Room.open(data, one, mods) if room_too else Person.open(data, one, mods)
		if not a or not b:
			print("FAIL %s: cannot load base or modded model" % f)
			failed += 1
			if a:
				a.free()
			if b:
				b.free()
			continue
		var was := {}
		var now := {}
		for o: MeshInstance3D in a.find_children("*", "MeshInstance3D", true, false):
			was[String(o.name)] = o
		for o: MeshInstance3D in b.find_children("*", "MeshInstance3D", true, false):
			now[String(o.name)] = o
		var new := now.keys().filter(func(n: String) -> bool: return not was.has(n))
		var other := []
		var gone := []
		var bad := []
		for n: String in was:
			if not now.has(n):
				bad.append(n + " is missing")
			elif not now[n].mesh.get_surface_count():
				gone.append(n)
			elif not now[n].get_aabb().is_equal_approx(was[n].get_aabb()):
				other.append(n)
				if now[n].mesh.get_blend_shape_count() != was[n].mesh.get_blend_shape_count():
					bad.append(n + " lost faces")
		for n: String in now:
			var o: MeshInstance3D = now[n]
			var bones := o.get_node_or_null(o.skeleton) as Skeleton3D
			for i in o.skin.get_bind_count() if o.skin else 0:
				if o.skin.get_bind_name(i) and (not bones or bones.find_bone(o.skin.get_bind_name(i)) < 0):
					bad.append("%s: no bone %s" % [n, o.skin.get_bind_name(i)])
			for s in o.mesh.get_surface_count():
				var m := o.get_surface_override_material(s) as ShaderMaterial
				if not m or o.mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_COLOR == 0 or n in new and not m.get_shader_parameter("picture"):
					bad.append(n + " cannot be painted")
		var hangs := []
		for n: String in new:
			var up: Node = now[n].get_parent()
			hangs.append(up.bone_name if up is BoneAttachment3D else String(up.name))
		var ok: bool = not bad and new.size() == 1 and other.size() == 1 and gone.size() == int(room_too) and hangs == (["Objects"] if room_too else ["Bip01 Head"])
		failed += int(not ok)
		print("%s %s: changed %s, new %s on %s, gone %s%s" % ["ok  " if ok else "FAIL", f, other, new, hangs, gone, ", wrong: %s" % [bad] if bad else ""])
		a.free()
		b.free()
	print("%d of %d changed models ok" % [files.size() - failed, files.size()])
	return failed


## Walks outwards from where one enters by a door until it steps on that door's own floor again.
func _reaches(r: Room, door: int) -> bool:
	var todo: Array[Vector3] = [r.entry(door)]
	var seen := {}
	while todo and seen.size() < 6000:
		var p: Vector3 = todo.pop_front()
		for d: Vector3 in [Vector3(0.08, 0, 0), Vector3(-0.08, 0, 0), Vector3(0, 0, 0.08), Vector3(0, 0, -0.08)]:
			var q := p + d
			var k := Vector2i(roundi(q.x / 0.08), roundi(q.z / 0.08))
			if seen.has(k):
				continue
			seen[k] = true
			var g := r.ground(q)
			if g and g[1] == door:
				return true
			if g:
				todo.append(Vector3(q.x, g[0], q.z))
	return false
