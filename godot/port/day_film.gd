extends SceneTree
## A day in town as moving pictures, laid out on sheets:  -s port/day_film.gd -- OUT ORDER ORDER ..   (needs a window; run it with --fixed-fps 60)
## Two things on the sheets are no faults of the game: a head right before the small camera is cut open by its near edge (no nose, a hole for a mouth), and in= or at= in the middle of
## a talk takes the talk's black bars and its stopped clock along into the next rooms.
## The game stands before the choice of sides, with nothing of the story going on. Orders, one after the other:
##   name=TEXT          new sheets OUT/TEXT_00.jpg, .. and what they show in OUT/TEXT.txt
##   every=ROUNDS       a picture this often; 0 = none
##   at=HH:MM           another hour of the day
##   in=ROOM[:WAY]      into a room
##   sleep=HOW:HH:MM    a script lets the night pass until this hour (command c5): how 0 without its picture, 1 with it and a fade, 2 with it alone
##   by=WHO             beside somebody, wherever he is now
##   to=ROOM            he walks there through the doors
##   see=WHO            he walks up to somebody of this room
##   speak=WHO kick=WHO he walks to him, and speaks to him or kicks him
##   follow=WHO:SECONDS stays by somebody and goes after him through doors
##   tour=SECONDS       he walks from one person of this room to the next
##   wait=SECONDS
##   door=NUMBER        goes into this door of the room
##   on=AREA            walks onto this piece of the floor, which begins what it begins by itself (lifts, places to look at)
##   open=AREA          to a chest, a jar, a sign: stands there and presses the button to speak, or kicks it where nobody can stand
##   quick=STEP,STEP    several steps without a pause between them, for what waits only for a moment (gusts, caps of mushrooms): kick:AREA, on:AREA, door:NUMBER, stand:SECONDS;
##                      each is tried again until it is done
##   meet=KIND          walks into the nearest creature of this kind (0 = any that is awake) and fights, led by the computer
##   say=LINE,LINE      his answers to the next questions; without them he takes the last line of each
##   press=BUTTON,.. what he presses on the next pages of menus, one every three quarters of a second, each with a picture: yes no up down left right square triangle L1 R1 select;
##                      a page is closed when none is left. Without it a page is shown and closed
##   do=ORDER           what friend_robot.gd knows: "do=give 849", "do=night", "do=party 14"; the words of it are written down
##   scene=NUMBER.PART:SECONDS   a scene of the story, so much of it
##   begin=SIDE:MARK:FLAGS  another point of the story: side 0 before the choice, 1 human, 2 the others, the last mark that is set, further flags (all hexadecimal, with commas); everything before is forgotten
##   load=FILE          goes on from a saved game; the file is only read
##   chapter=NAME       no pictures: one night passes, and OUT/NAME.json holds what the scripts of the night could ask before it, which plan each has got, where he is every ten minutes,
##                      where each door with conditions leads at noon and what the sellers carry
##   what=X,Y           which parts of the room lie behind this point of a picture of 1600 x 900, the nearest first
##   shot=TEXT          one picture of the whole view as large as it is, OUT/TEXT.png
##   lying=LIST:FILE    no pictures: which movements of a list of people and scripts are those of somebody who lies
##   plans=FILE         no pictures: who does what where in each part of the day
##   reach=WHO,WHO      no pictures: from which hour on, and where, one gets near enough to each of them to speak; 0 = all who can become friends
## A picture is the whole view and beside it whoever it is about, by a camera of its own that stands near him. The text says for each picture the hour, the room, everybody whom the day has here and how he is seen.

const CELL := Vector2i(400, 225)   # the whole view
const NEAR := 225                  # width and height of the picture beside it
const COLUMNS := 3
const ROWS := 7
const SIDE := 260.0                # cm he keeps from whom he follows
const PATIENCE := {"to": 150, "see": 40, "speak": 45, "kick": 45, "door": 20, "on": 40, "open": 40, "meet": 60}      # seconds he tries it; fights on the way do not count

var field: PortField  # the game that runs
var legs := PortWalker.new()  # moves him
var _out := ""  # folder of the sheets
var _name := "film"  # of the sheets that are made now
var _every := 15  # rounds from picture to picture
var _sheet: Image  # that is being filled
var _cells := 0  # pictures on it
var _sheets := 0  # done with this name
var _rounds := 0  # played
var _eye := Camera3D.new()  # looks at whom it is about
var _close := SubViewport.new()  # what it sees
var _side := 0.0  # the way it stands from him, in radians
var _side_of := 0  # for whom that was chosen
var _of := 0  # who the pictures are about, 0 = Jack
var _text: FileAccess  # what the pictures show
var _states := {}  # person -> what was last written about him
var _heard := ""  # what was said last
var _up := 0  # rounds a page has been up
var _was := {}  # person -> where he was in the picture before
var _answers: Array = []  # lines for the next questions
var _asked := ""  # the question that was answered last
var _robot: PortFriendRobot  # sets up what an errand presumes
var _in_fight := false  # one is played to its end
var _fought := 0  # so many were
var _until := 1 << 40  # round at which he gives up what he was told to do
var _last := []  # what the picture before showed of him
var _same := 0  # so many since were left out because nothing had changed
var _page_for := 0  # rounds a page of the menu has been open
var _presses: Array = []  # buttons for the pages of menus that come


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Makes the game, then carries out the orders.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	_out = args[0]
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortPad.for_tests = true
	PortSave.folder = "user://day_film"
	field = PortField.new()
	field.fights = true
	root.add_child(field)
	if not field.start(data, Mods.new("", true), PortFriendRobot.HOME, 1):
		print("the game does not start")
		OS.kill(OS.get_process_id())
		return
	var robot := PortFriendRobot.new()
	robot.take(field)
	field.people.show_figures = true
	robot.begin(0, PortFriendWays.LATE, [PortFriendWays.GATE])
	robot.play(10)
	_robot = robot
	_close.size = Vector2i(NEAR, NEAR) * 2
	_close.world_3d = root.world_3d
	_close.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_eye.cull_mask = field.camera.cull_mask
	_eye.fov = 42
	_close.add_child(_eye)
	root.add_child(_close)
	field.set_physics_process(true)
	field.set_process(true)
	field.remove_meta("pages")
	field.people.message.sound = field.people.sound
	field.people.sound.noting = true
	legs.field = field
	legs.tick = _tick
	for a in args.slice(1):
		await _order(a.get_slice("=", 0), a.substr(a.find("=") + 1))
	_end_sheets()
	OS.kill(OS.get_process_id())


## One order.
func _order(what: String, with: String) -> void:
	print("%s=%s  (%s, room %s)" % [what, with, field.state.hour_text(), field.room.id])
	var p := with.split(":")
	_until = _rounds + 60 * int(PATIENCE.get(what, 100000))
	match what:
		"name":
			_end_sheets()
			_name = with
			_sheets = 0
			_text = FileAccess.open(_out.path_join(with + ".txt"), FileAccess.WRITE)
			_states.clear()
		"every":
			_every = int(with)
		"at":
			_hour(int(p[0]) * PortState.HOUR + int(p[1]) * 3600)
		"sleep":
			field.people.days.wake(int(p[1]) << 8 | int(p[2]), int(p[0]))
			await _wait(2)
			while field.people.days.night:
				await _wait(1)
			await _wait(60)
		"in":
			if not field.enter(p[0], int(p[1]) if p.size() > 1 else 1):
				print("  no such room")
			_was.clear()
			_of = 0
			await _wait(30)
		"by":
			await _by(int(with))
		"to":
			_of = 0
			if not await legs.to_room(with):
				print("  not reached: ", legs.why)
		"see":
			_of = int(with)
			var one := _one(_of)
			if one:
				print("  way: ", await legs.go(one.actor.at, SIDE, 0, func() -> Vector3: return one.actor.at if one.actor else Vector3.INF), " ", legs.why)
			await _wait(90)
		"speak", "kick":
			_of = int(with)
			var one := _one(_of)
			if one:
				print("  he has: ", await legs.speak(one, what == "kick"), " ", legs.why)
			legs.let_go()
			await _wait(240)
		"follow":
			_of = int(p[0])
			await _follow(int(p[0]), int(float(p[1]) * 60))
		"tour":
			await _tour(int(float(with) * 60))
		"wait":
			await _wait(int(float(with) * 60))
		"scene":
			field.people.play_scene(int(with.get_slice(".", 0)), int(with.get_slice(".", 1).get_slice(":", 0)), false)
			await _wait(int(float(p[-1]) * 60))
		"what":
			_what(Vector2(float(with.get_slice(",", 0)), float(with.get_slice(",", 1))) * root.get_visible_rect().size / Vector2(1600, 900))
		"shot":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(_out.path_join(with + ".png"))
		"door":
			_of = 0
			print("  went: ", await legs.door(int(with)), " ", legs.why)
		"on":
			_of = 0
			var how := 2
			while how == 2 and _rounds < _until:      # a lift may have to come first
				how = await legs.onto(int(with))
				if how == 2:
					await _wait(20)
			print("  went: ", how, " ", legs.why)
			await _wait(60)
		"quick":
			_of = 0
			for step in with.split(","):
				await _quick(step.get_slice(":", 0), int(step.get_slice(":", 1)))
		"open":
			_of = 0
			await _open(int(with))
		"meet":
			await _meet(int(with))
		"say":
			_answers = Array(with.split(",")).map(func(x: String) -> int: return int(x))
		"press":
			_presses = Array(with.split(","))
		"do":
			_do(with)
		"plans":
			_plans(with)
		"lying":
			await _lying(with)
		"begin":
			_robot.begin(int(p[0]), p[1].hex_to_int(), Array(p[2].split(",")).map(func(x: String) -> int: return x.hex_to_int()) if p.size() > 2 else [])
			_robot.play(10)
			_start_again()
		"load":
			var to := PortSave.go_on(root, PortSave.read_file(with), field.data, field.mods, field)
			if not to:
				print("  it does not open")
				return
			field = to
			_robot.field = to
			legs.field = to
			_start_again()
			await _wait(30)
		"chapter": _chapter(with)
		"reach":
			await _reach(Array(with.split(",")).map(func(x: String) -> int: return int(x)))
	legs.let_go()
	_until = 1 << 40
	for i in 5400:                       # a scene or a change of room that has begun comes to its end first
		if not (field.state.flags[0] or field.people.leaving or field.people.days.fighting or field.people.days.night):
			break
		await _tick()


## Names the parts of the room a ray through this point of the picture meets, with the distance in cm, the side one sees and the place.
func _what(point: Vector2) -> void:
	var from := field.camera.project_ray_origin(point)
	var way := field.camera.project_ray_normal(point)
	var met := []
	for o: MeshInstance3D in field.room.find_children("*", "MeshInstance3D", true, false):
		if not o.mesh or not o.is_visible_in_tree():
			continue
		var back := o.global_transform.affine_inverse()
		var a := back * from
		var d := (back.basis * way).normalized()
		var all := o.mesh.get_faces()
		for i in range(0, all.size(), 3):
			var hit: Variant = Geometry3D.ray_intersects_triangle(a, d, all[i], all[i + 1], all[i + 2])
			if hit != null:
				var at: Vector3 = o.global_transform * (hit as Vector3)
				met.append([at.distance_to(from) * 100, o.name, "front" if d.dot((all[i + 2] - all[i]).cross(all[i + 1] - all[i])) < 0 else "back", Vector3i(at * 100)])
	met.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	print("  behind %s: %s" % [point, met.slice(0, 8) if met else "nothing"])


## One step of a quick order, tried again until it is done or a minute is over.
func _quick(what: String, n: int) -> void:
	var here := field.room.get_instance_id()
	var from := _rounds
	var how := 2
	if what == "stand":
		await _wait(n * 60)
		return
	while _rounds < from + 3600:
		match what:
			"kick":
				var fights := _fought                    # one that begins on the way ends the walk as well
				how = 0 if await legs.strike(n) == 1 and _fought == fights else 2
			"on": how = 0 if await legs.onto(n) != 2 else 2
			"door": how = await legs.door(n)
		if how == 0 or field.room.get_instance_id() != here:
			break
		for i in 6:
			await _tick()
	_say("  %s %d: %s after %.1f s, Jack at %s in %s" % [what, n, "done" if how == 0 or field.room.get_instance_id() != here else "NOT done, " + legs.why, (_rounds - from) / 60.0, Vector3i(field.jack.at), field.room.id])
	print("  %s %d: %s %.1f s" % [what, n, how, (_rounds - from) / 60.0])


## Somebody who can be seen in this room; null and a line if he is not.
func _one(who: int) -> PortPeople.One:
	var one: PortPeople.One = field.people.ones.get(who)
	if one and one.actor and one.room == field.people.room:
		return one
	print("  %d is not here but in %x" % [who, one.room if one else 0])
	return null


## Stands on a piece of floor and looks round with the button to speak, or kicks it when nobody can stand there.
func _open(n: int) -> void:
	if not legs.places(n, true):
		print("  kicked: ", await legs.strike(n), " ", legs.why)
		await _wait(120)
		return
	if await legs.onto(n) == 2:
		print("  not reached: ", legs.why)
		return
	for i in 8:
		if await legs.face(i * TAU / 8):
			return
		field._talk = true
		for j in 12:
			if await _tick() or field.people.message.up:
				await _wait(120)
				return
	print("  nothing answers on ", n)


## Walks into a creature of this room; the fight itself is played by _tick().
func _meet(kind: int) -> void:
	var best: PortPeople.One = null
	for one: PortPeople.One in field.people.here():
		var n := one.id & 0xffff
		if one.actor and one.actor.shown and (n == kind or kind == 0 and n > 1000 and n < 1200 and n != legs.GOAT) and (not best or one.actor.at.distance_to(field.jack.at) < best.actor.at.distance_to(field.jack.at)):
			best = one
	if not best:
		print("  no such creature here")
		return
	_of = best.id
	legs.seeks = best.id & 0xffff
	var fought := _fought
	print("  %d at %s" % [best.id, best.actor.at])
	for i in 4:
		var how := await legs.go(best.actor.at, 40, 0, func() -> Vector3: return best.actor.at if best.actor else Vector3.INF)
		if how or _fought > fought or not best.actor or await legs.settle() or not best.actor:
			break
		field._kick = true
		await _wait(40)
	legs.seeks = 0
	_of = 0
	print("  fights: %d %s" % [_fought - fought, legs.why])
	await _wait(120)


## An order of the robot that wins friends; it plays with a clock of its own, so nothing of it is in the pictures.
func _do(order: String) -> void:
	var figures := field.people.show_figures
	print("  done: ", _robot.act(order), " ", _robot.log.slice(1))
	field.people.show_figures = figures
	_was.clear()


## Another hour of this day; everybody goes on in his plan.
func _hour(to: int) -> void:
	var s := field.state
	var back := to < s.second()
	s.clock += to - s.second()
	field.people.follow_clock(back)


## So many rounds go by.
func _wait(n: int) -> void:
	legs.let_go()
	for i in n:
		await _tick()


## A round of the game with what a player would press; true = something has begun that takes him from his way.
func _tick() -> bool:
	await physics_frame
	if not is_instance_valid(field):
		print("the game has gone to the title")
		_end_sheets()
		OS.kill(OS.get_process_id())
	_rounds += 1
	var m := field.people.message
	_up = _up + 1 if m.up else 0
	if m.up:
		var said := str(m._pages[m._page]["text"]) if m._pages else ""
		if said != _heard:
			_heard = said
			_up = 0
			_say("  %d says a page of %d letters" % [m.speaker(), said.length()])
		if m._choices() and said != _asked:
			_asked = said
			m._choice = clampi(_answers.pop_front(), 1, m._choices()) if _answers else m._choices()
		if _up > 100 and _up % 20 == 0:
			field._talk = true
	elif field.people.plate and field.people.plate.up and _rounds % 90 == 0:
		field._kick = true
	if field.page:
		_page_for += 1
		if _page_for == 1:
			_say("  a page opens: %s" % field.page.get_script().resource_path.get_file())
		if _page_for % 45 == 44:
			_last = []
			await _picture()
			if _presses:
				var button: String = _presses.pop_front()
				_say("  presses %s, has %d dagols" % [button, PortRecords.value(field.state, field.data, 1, 6)])
				_key(button)
			else:
				field.page.close(null)
	else:
		_page_for = 0
	if not m.up:
		_asked = ""
	if (field.fight or field.people.days.fighting) and not _in_fight:
		await _fight()
	_look_at_him()
	if _every and _rounds % _every == 0:
		await _picture()
	return field.state.flags[0] or field.people.leaving or _rounds > _until


## One press on a page of menus, as the key a player would press.
func _key(button: String) -> void:
	var key: Variant = PortPage.KEYS.find_key(button)
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = key if key else KEY_NONE
		e.pressed = down
		Input.parse_input_event(e)


## A fight from its beginning to the walk after it: the computer leads him, the results are pressed on.
func _fight() -> void:
	_in_fight = true
	_fought += 1
	var began := _rounds
	var hand := field.hand
	field.hand = Vector2.ZERO
	_say("  A FIGHT begins in %s at %s" % [field.room.id, Vector3i(field.jack.at)])
	var led := false
	for i in 12000:
		if not (field.fight or field.people.days.fighting):
			break
		if field.fight and not led:
			field.fight.played.set_auto(true, true)
			led = true
		if (field.showing or field._lost) and i % 20 == 0:
			field._talk = true
		if field.fight:      # his level is that of the late story, his things are those of the first day: so he is kept alive and strikes as hard as he would by then
			for f in field.fight.fighters:
				if f.side == 0 and not field.showing and not f.actor.defeated:
					f.values.defence = 999
					f.values.record["hp"] = maxi(int(f.values.record["hp"]), f.values.most_hp() / 2)
					if i > 600:
						f.values.attack = 999
		await _tick()
	_say("  the fight is over: %s, he is in %s at %s" % ["LOST" if field._lost else "won or left", field.room.id, Vector3i(field.jack.at)])
	field.hand = hand
	_in_fight = false
	_until += _rounds - began


## Puts him beside somebody, in his room, where there is floor and where he is not in his way.
func _by(who: int) -> void:
	_of = who
	var one: PortPeople.One = field.people.ones.get(who)
	if not one or one.room == PortPeople.NOWHERE:
		print("  %d is nowhere" % who)
		return
	if field.room.id != "%x" % one.room or not one.actor:
		if not field.enter("%x" % one.room, 1):
			return
		_was.clear()
		for i in 4:
			await physics_frame
	if not one.actor:
		print("  %d has no body in %x" % [who, one.room])
		return
	for far: float in [SIDE, 180.0, 350.0, 120.0, 500.0]:
		for k: int in [2, 6, 1, 7, 3, 5, 0, 4]:
			var turn := one.actor.heading + k * TAU / 8
			var at := one.actor.at + Vector3(sin(turn), 0, cos(turn)) * far
			field.ground.under(at)
			var on := field.ground.word >> 16 & 255 if field.ground.word >= 0 else 0
			if on and on <= 100:
				continue
			field.jack.enter(field.ground, at, turn + PI)
			if Vector2(field.jack.at.x - at.x, field.jack.at.z - at.z).length() < 5 and absf(field.jack.at.y - one.actor.at.y) < 150:
				return
	print("  no place beside %d" % who)


## Stays by somebody for so many rounds: walks after him, and is put into the next room when he has gone through a door.
func _follow(who: int, n: int) -> void:
	await _by(who)
	var one: PortPeople.One = field.people.ones.get(who)
	if not one:
		return
	var least := INF
	var since := 0
	for i in n:
		await _tick()
		if one.room == PortPeople.NOWHERE:
			_say("  %d is nowhere now" % who)
			return
		if field._busy or field.people.leaving:
			continue
		if one.room != field.people.room and not one.actor:
			_say("  he has gone from %s to %x" % [field.room.id, one.room])
			await _by(who)
		elif one.actor:
			var to := one.actor.at - field.jack.at
			if Vector2(to.x, to.z).length() > SIDE * 1.6:
				legs.push(atan2(to.x, to.z))
				since = 0 if to.length() < least - 1 else since + 1
				least = minf(least, to.length())
			else:
				legs.let_go()
				least = INF
				since = 0
			if since > 60 or to.length() > SIDE * 5:
				await _by(who)
				least = INF
				since = 0


## From one person of this room to the next, the nearest first, for so many rounds.
func _tour(n: int) -> void:
	var been := {}
	var from := _rounds
	await _wait(40)                  # people come to their places in the first rounds of a room
	while _rounds - from < n:
		var best: PortPeople.One = null
		for one: PortPeople.One in field.people.here():
			if one.actor and one.actor.shown and not been.has(one.id) and one.id < 4000 and (not best or one.actor.at.distance_to(field.jack.at) < best.actor.at.distance_to(field.jack.at)):
				best = one
		if not best:
			await _wait(maxi(n - (_rounds - from), 0))
			break
		been[best.id] = true
		_of = best.id
		var how := await legs.go(best.actor.at, SIDE, 0, func() -> Vector3: return best.actor.at if best.actor else Vector3.INF)
		_say("  walked to %d: %d %s" % [best.id, how, legs.why if how == 2 else ""])
		if how == 3:
			return
		await _wait(60)


## Writes a line to what belongs to these sheets.
func _say(line: String) -> void:
	if _text:
		_text.store_line(line)


## The view of now and beside it whom it is about, seldom while he only stands there; and what there is to say about everybody.
func _picture() -> void:
	var now := [field.room.id, field.jack.at.round(), field.jack.moves.now, _heard, _up > 0, _of, field.page, field.fight, _name, field.people.dark]
	_same = _same + 1 if now == _last else 0
	_last = now
	if _same % 8 and not (_of and _every < 60):
		return
	await RenderingServer.frame_post_draw
	var view := root.get_texture().get_image()
	view.convert(Image.FORMAT_RGB8)
	if not _sheet:
		_sheet = Image.create_empty((CELL.x + NEAR + 6) * COLUMNS, (CELL.y + 6) * ROWS, false, Image.FORMAT_RGB8)
	var corner := Vector2i(_cells % COLUMNS * (CELL.x + NEAR + 6), _cells / COLUMNS * (CELL.y + 6))
	view.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
	_sheet.blit_rect(view, Rect2i(Vector2i.ZERO, CELL), corner)
	var close := _close.get_texture().get_image()
	close.convert(Image.FORMAT_RGB8)
	close.resize(NEAR, NEAR, Image.INTERPOLATE_LANCZOS)
	_sheet.blit_rect(close, Rect2i(0, 0, NEAR, NEAR), corner + Vector2i(CELL.x, 0))
	_say("%s_%02d picture %d.%d: %s room %s, about %d, Jack at %s" % [_name, _sheets, _cells / COLUMNS + 1, _cells % COLUMNS + 1, field.state.hour_text(), field.room.id, _of, Vector3i(field.jack.at)])
	_everybody()
	_cells += 1
	if _cells == COLUMNS * ROWS:
		_end_sheet()


## Puts the second camera near whoever the pictures are about, on the side of the game's camera and as far towards his face as walls leave free there.
func _look_at_him() -> void:
	var who: PortActor = field.jack
	if field.fight and field.fight.led and field.fight.led.actor:
		who = field.fight.led.actor
	var one: PortPeople.One = field.people.ones.get(_of)
	if one and one.actor:
		who = one.actor
	if who._is.is_empty():
		return
	var middle := who._is[0].origin
	for t in who._is:
		if t.origin.distance_to(middle) > 1.5:
			continue
		middle = middle.lerp(t.origin, 0.1)
	middle += Vector3.UP * 0.3
	var front := PortBlows._back(Vector3(sin(who.heading), 0, cos(who.heading)))
	var ahead := atan2(front.x, front.z)
	var back := field.camera.global_position - middle          # rooms are open on the side of the game's camera
	var from := atan2(back.x, back.z)
	from += clampf(wrapf(ahead - from, -PI, PI), -0.7, 0.7)     # as far round to his face as that allows
	_side = lerp_angle(_side, from, 1.0 if _side_of != _of else 0.1)
	_side_of = _of
	_eye.look_at_from_position(middle + Vector3(sin(_side), 0.25, cos(_side)) * 3.0, middle)


## Everybody whom the day has in this room: where, what he does, how he is seen. Only what has changed since the picture before.
func _everybody() -> void:
	var people := field.people
	for one: PortPeople.One in people.ones.values():
		if one.room != people.room or one.id == PortDays.EVENT:
			continue
		var a := one.actor
		var line := "NO BODY"
		if a:
			var meshes := a.figure.find_children("*", "MeshInstance3D", true, false) if a.figure else []
			var seen := meshes.filter(func(m: MeshInstance3D) -> bool: return m.is_visible_in_tree() and m.transparency < 1)
			line = "%s%s move %d%s, parts seen %d of %d, talk %d%s%s" % ["" if a.shown else "HIDDEN ", "" if a.clear * a.seen * a.staged > 0.99 else "clear %.2f %.2f %.2f " % [a.clear, a.seen, a.staged], a.moves.now, " on ground" if a.on_ground else "", seen.size(), meshes.size(), one.talk, ", part " + a.part if a.part else "", ", hangs on %d" % a.hung_on if a.hung_on else ""]
			var gone := a.at - (_was.get(one.id, a.at) as Vector3)
			line += ", goes" if Vector2(gone.x, gone.z).length() > 3 else ", stays"
			if a.on_ground and a.shown:
				field.ground.under(a.at)
				if absf(field.ground.y - a.at.y) > 15:
					line += ", %d cm OFF THE GROUND" % int(field.ground.y - a.at.y)
			_was[one.id] = a.at
		line = "plan %d until %02d:%02d, does %d.%d: %s" % [one.number, one.ends / PortState.HOUR if one.ends > 0 else 0, one.ends % PortState.HOUR / 3600 if one.ends > 0 else 0, one.kind, one.piece, line]
		if _states.get(one.id) != line:
			_states[one.id] = line
			_say("    %d %s  at %s" % [one.id, line, Vector3i(a.at) if a else ""])
	if people.sound.notes:
		var heard := {}
		for x: Array in people.sound.notes:
			var k := "%s %s%s" % [x[0], x[1], " (%s)" % x[3] if x[3] else ""]
			heard[k] = heard.get(k, 0) + 1
		_say("    heard: %s" % heard)
		people.sound.notes.clear()


## The sheet is full, or there are no more pictures of this name.
func _end_sheet() -> void:
	if _sheet and _cells:
		_sheet.save_jpg(_out.path_join("%s_%02d.jpg" % [_name, _sheets]), 0.88)
		_sheets += 1
	_sheet = null
	_cells = 0


## The last sheet of a name.
func _end_sheets() -> void:
	_end_sheet()
	if _text:
		_text.close()
		_text = null


## Who does what where in each part of the day: person, plan, from, until, room, kind of script and its number.
func _plans(to: String) -> void:
	var f := FileAccess.open(_out.path_join(to), FileAccess.WRITE)
	var was := {}
	field.set_physics_process(false)
	_hour(0)
	for minute in range(0, 24 * 60, 10):
		_hour(minute * 3600)
		for one: PortPeople.One in field.people.ones.values():
			if not one.plan:
				continue
			var line := "%d,%d,%d.%d,%x" % [one.id, one.number, one.kind, one.piece, one.room]
			if was.get(one.id) != line:
				was[one.id] = line
				f.store_line("%02d:%02d,%s" % [minute / 60, minute % 60, line])
	f.close()
	field.set_physics_process(true)



## Another game or another point of the story: everything that robot and pictures knew of the old one is gone.
func _start_again() -> void:
	field.people.show_figures = true
	field.people.sound.noting = true
	field.people.message.sound = field.people.sound
	field.remove_meta("pages")
	field.set_physics_process(true)
	field.set_process(true)
	_was.clear()
	_states.clear()
	_of = 0
	_asked = ""


## What this point of the story makes of the next day, for a script that reads the original's own orders beside it.
func _chapter(name: String) -> void:
	var s := field.state
	var people := field.people
	field.set_physics_process(false)
	people.show_figures = false
	var x := {before = _known(), room = field.room.id}
	_robot.act("night")
	x.after = _known()
	x.day = {}
	_hour(0)
	for minute in range(0, 24 * 60, 10):
		_hour(minute * 3600)
		for one: PortPeople.One in people.ones.values():
			var now := [one.kind, one.piece, one.room] if one.plan else []
			var all: Array = x.day.get_or_add(str(one.id), [])
			if not all or all[-1][1] != now:
				all.append([minute, now])
	_hour(12 * PortState.HOUR)
	x.doors = {}
	var here := field._doors
	for id in DirAccess.get_directories_at(field.data.path_join("rooms")):
		var path := field.data.path_join("rooms/%s/walk.json" % id)
		field._doors = PortKnown.json(path).get("doors", []) if FileAccess.file_exists(path) else []
		for d: Array in field._doors:
			if d[4]:
				x.doors["%s:%d" % [id, int(d[0])]] = field.door_now(int(d[0]))
	field._doors = here
	x.noon = _known()
	x.things = s.things.duplicate(true)
	FileAccess.open(_out.path_join(name + ".json"), FileAccess.WRITE).store_string(JSON.stringify(x))
	people.show_figures = true
	field.set_physics_process(true)


## Flags that are on, variables, the party, and of everybody: plan, its weight and giver, own story, friend or not, level, room.
func _known() -> Dictionary:
	var s := field.state
	var people := field.people
	var flags := []
	for i in s.flags.size():
		if s.flags[i]:
			flags.append(i)
	var all := {}
	for one: PortPeople.One in people.ones.values():
		all[str(one.id)] = [one.number, one.weight, one.giver, people.value(one.id, 0x12), people.value(one.id, 0x0d), people.value(one.id, 0x43), one.room]
	return {flags = flags, vars = Array(s.vars), party = s.party.duplicate(true), leads = s.leads, level = PortSave.level_of(s, field.data), all = all, clock = s.clock}


## Goes through a day in steps of ten minutes and asks of everybody in the list whether the floor on which Jack can walk comes as near to him as speaking needs (whom_to_talk_to).
## The floor is followed from each door of the room; a door in a wall that is no way in for Jack is one of them too, so the doors are named.
func _reach(who: Array) -> void:
	if who == [0]:
		who = PortFriendWays.ALL.keys()
	var floors := {}                                     # room, state of its floor -> door -> places he gets to
	var never := {}                                      # person -> what kept him away, for those who are left at the end
	for step in 144:
		var minute := (step * 10 + 360) % 1440
		var rooms := {}
		_hour(minute * 3600)
		for n: int in who:
			var one: PortPeople.One = field.people.ones.get(n)
			if one and one.room != PortPeople.NOWHERE:
				rooms.get_or_add("%x" % one.room, []).append(n)
		for id: String in rooms:
			if not field.enter(id, 1):
				continue
			for i in 6:
				await physics_frame
			var state := [id, field.ground.pieces.map(func(p: Dictionary) -> int: return p.off)]
			if not floors.has(state):
				floors[state] = _floor_from_doors()
			for n: int in rooms[id]:
				var one: PortPeople.One = field.people.ones.get(n)
				if not one or not one.actor or not one.actor.shown or not field.people.words_of(13, 0, n):
					never.get_or_add(n, {})["%s not seen or silent" % id] = true
					continue
				var t: Array = one.actor.talk_from if one.actor.talk_from else field.people.bodies.shapes.get(n, {}).get("talk", [300, -120, 120, 0, 0])
				var spot := one.actor.at + Vector3(t[3], 0, t[4]).rotated(Vector3.UP, one.actor.heading)
				var doors := []
				var least := INF
				for d: int in floors[state]:
					for at: Vector3 in floors[state][d]:
						var high := at.y - one.actor.at.y
						if high < t[1] or high > t[2]:
							continue
						var off := Vector2(at.x - spot.x, at.z - spot.z).length()
						least = minf(least, off)
						if off < t[0]:
							doors.append(d)
							break
				if doors:
					print("  %d: %02d:%02d in %s, from doors %s, plan %d %d.%d" % [n, minute / 60, minute % 60, id, doors, one.number, one.kind, one.piece])
					who.erase(n)
					never.erase(n)
				else:
					never.get_or_add(n, {})["%s %d.%d at %s: %.0f cm of %d" % [id, one.kind, one.piece, Vector3i(one.actor.at), least, t[0]]] = true
	for n: int in who:
		print("  NEVER %d: %s" % [n, never.get(n, {"nowhere": true}).keys()])


## All places of this room he gets to on foot, from each of its doors.
func _floor_from_doors() -> Dictionary:
	var out := {}
	var side := legs._side()
	legs._net = {}
	legs._net_of = []
	var doors := {1: true}
	for d: Array in field._doors:
		doors[int(d[0])] = true
	for k: int in doors:
		if not field.ground.entry(k):
			continue
		field.jack.enter(field.ground, field.ground.entry(k)[0], 0)
		var from := field.jack.at
		var seen := {legs._square(from, side): from}
		var open: Array = seen.keys()
		while open and seen.size() < legs.MOST:
			var key: Vector3i = open.pop_back()
			for x: Array in legs._beside(key, seen[key], side):
				if not seen.has(x[0]) and not x[3]:
					seen[x[0]] = x[1]
					open.append(x[0])
		out[k] = seen.values()
	return out


const LIES := 50.0                     # degrees from upright, from here on somebody lies

## Who lies: with=LIST:RESULT. LIST has a line for each person and script, "who,script,room,kind.number kind.number", as its reader wrote the movements down; each is brought to its middle.
## Written are how he lies and which shapes of his face the movement itself sets.
## The trunk is from the first part 40 cm away from the head, on the way down the tree, to the head.
func _lying(with: String) -> void:
	var from := FileAccess.open(_out.path_join(with.get_slice(":", 0)), FileAccess.READ)
	var f := FileAccess.open(_out.path_join(with.get_slice(":", 1)), FileAccess.WRITE)
	while not from.eof_reached():
		var w := from.get_line().split(",")
		if w.size() < 4:
			continue
		var one: PortPeople.One = field.people.ones.get(int(w[0]))
		if not one or (not one.actor and not field.people._make(one)):
			f.store_line("%s,no figure" % ",".join(w))
			continue
		var m := one.actor.moves
		var said := ""
		for named in w[3].split(" "):
			var number := int(named.get_slice(".", 0)) + (1000 if named.ends_with(".2") else 0)
			if not m.has(number):
				said += " %d?" % number
				continue
			m.begin(number)
			m.time = m.end() / 2
			m.pose()
			var all := m.matrices(Vector3.ZERO, 0)
			var top := m.numbered("LOOK")
			var n := top
			while n >= 0 and all[n].origin.distance_to(all[top].origin) < 0.4:
				n = m.parent[n]
			var tilt := rad_to_deg((all[top].origin - all[n].origin).angle_to(Vector3.UP)) if n >= 0 else -1.0
			var eyes := []
			m._change_faces(m.moves[m.now])
			for key: Vector2i in m.strengths:
				if m.strengths[key] > 1:
					eyes.append("shape %d %.0f%%%s" % [key.y, m.strengths[key], " (his face's own)" if one.actor.face and one.actor.face.keeps(key.x, key.y) else ""])
			said += " %d:%.0f deg, head %.0f cm%s %s;" % [number, tilt, all[top].origin.y * 100, " LIES" if tilt > LIES else "", " ".join(eyes)]
			m.strengths.clear()
		f.store_line("%s,%s" % [",".join(w), said])
	f.close()
