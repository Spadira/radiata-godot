extends SceneTree
## A played fight of four, by a made-up controller: a direction button opens the page of links, another begins one, and those whom the link gives something have its sign over their heads
## (737). Then whether somebody stands where a call would be shown, with his own height (744).
##   -s port/link_signs_check.gd [-- FOLDER]      with FOLDER and a window, a picture of each link

const PAD := 7                     # number of the made-up controller
const FIRST := 0x6b3               # flags: the four links of the buttons, 8 each
const WAYS := [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN]
const WANT := [[1, 2, 2], [4, 1, 1], [7, 0, 0], [8, -1, 0]]      # of each button: link, sign of the leader, sign of the others; -1 = none (Link_GiveEffect; the leader of the Kamikaze Link gets nothing)
const LONG := 900                  # rounds a link may take until its sign is over

var wrong := 0                     # what failed
var field: PortField               # the game


## The engine calls it at the start.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, got: Variant, want: Variant) -> void:
	var right: bool = str(got) == str(want)
	wrong += int(not right)
	print("%s  %s: %s%s" % ["right" if right else "WRONG", what, got, "" if right else ", should be %s" % [want]])


## A button goes down and up, as the engine hands it to the game.
func _tap(b: JoyButton) -> void:
	for on: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = on
		e.device = PAD
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await physics_frame


## So many rounds of the whole game.
func rounds(n: int) -> void:
	for i in n:
		await physics_frame


## Number of the sign over his head, -1 = none.
func over(a: PortFighter) -> int:
	var h := field.fight_show.heads
	return h._picture[a][0] if h.shown.has(a) else -1


## A fight of Jack and three companions, who follow their scripts, against one strong enemy.
func _open() -> void:
	PortField.silent = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new("", true), "a3", 1)
	field.hand_out()
	field.state.party.clear()
	for who in [1, 2, 47, 3]:
		field.state.party.append([who, 0])
	field.state.set_flag(PortLinkChoice.LOCK, 1, 0)       # as the lesson about links leaves it
	for i in 4:
		field.state.set_flag(FIRST + 8 * i, 7, WANT[i][0])
		field.state.flags[PortLinks.KNOWN + WANT[i][0]] = 1
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.USUAL, order = []}
	field.people.days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 900:
		await physics_frame
		if field.fight:
			for f in field.fight.fighters:               # from the first round on: it has 29 HP, and the companions strike before the links begin
				(f.actor as PortFighter).unhurt = f.side == 1
			if i > 200:
				break


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	await _open()
	var jack := field.fight.led.actor as PortFighter
	var party: Array = field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 0).map(func(f: PortFight.Fighter) -> PortFighter: return f.actor)
	for i in 4:
		await _link(i, jack, party)
	await _silent(jack, party)
	await _way(jack)
	print("link_signs_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## The link of one button: page, choice, sign over every head, and nothing over them when the same button has ended it.
func _link(i: int, jack: PortFighter, party: Array) -> void:
	for a: PortFighter in party:
		a.gauge = 100
		a.values.record["hp"] = a.values.most_hp()
		a.effects.cure()
	await rounds(30)
	await _tap(WAYS[0])
	var page := field.link_choice.up > 0
	await _tap(WAYS[i])
	var links := field.fight.links
	var began := links.leads(jack)
	var held := false                                    # the link's name and sign have stood: they hold the fight, and what it gives comes with them
	for n in LONG:
		await physics_frame
		held = held or links.held > 0
		if held and links.held <= 0:
			break
	await rounds(10)
	var there := party.map(func(a: PortFighter) -> int: return over(a))
	var want: Array = party.map(func(a: PortFighter) -> int: return WANT[i][1] if a == jack else WANT[i][2])
	tell("button %d: the page is up, link, signs over %s" % [i, party.map(func(a: PortFighter) -> int: return a.id)], [page, began, there], [true, WANT[i][0], want])
	var args := OS.get_cmdline_user_args()
	if args:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("link_sign_%d.png" % WANT[i][0]))
	await _tap(WAYS[0])
	await _tap(WAYS[i])
	await rounds(10)
	tell("ended by its own button: link, signs", [links.leads(jack), party.map(func(a: PortFighter) -> int: return over(a))], [0, [-1, -1, -1, -1]])


## The page of links and the sign of a link each cut off what is being said.
func _silent(jack: PortFighter, party: Array) -> void:
	var calls := field.calls
	var got := []
	for sign_too: bool in [false, true]:
		for a: PortFighter in party:
			a.gauge = 100
			a.values.record["hp"] = a.values.most_hp()
			a.effects.cure()
		await rounds(30)
		calls.end_all()
		if sign_too:
			await _tap(WAYS[0])
			field.fight.links.begin(jack, WANT[0][0], party)
		calls.start(party[1], PortCalls.LONG)
		for i in 200:
			if calls.heard >= 0:
				break
			calls.step(true, false)
		got.append(calls.heard >= 0)
		if not sign_too:
			await _tap(WAYS[0])
		else:
			for i in LONG:
				await physics_frame
				if field.fight.links.held > 0:
					break
			await physics_frame
		got.append(calls.heard >= 0)
	tell("somebody speaks, the page of links opens; he speaks, the sign of a link comes: is he heard", got, [true, false, true, false])


## Shout_Position: a target whose feet are below the picture is in the way when half his height reaches into it, and is not when he is small. The camera stands still for it.
func _way(jack: PortFighter) -> void:
	var foe := field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor as PortFighter
	field.set_physics_process(false)
	field.set_process(false)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	await process_frame
	jack.target = foe
	var signs := field.fight.signs
	signs.measure(foe)
	var body: Dictionary = signs.bodies.shapes.get(foe.id, {})
	if not body.has("high"):
		body = signs.bodies.creatures[foe.id]
	var was: float = body["high"]
	camera.global_position = Vector3(0, 3, 10)
	jack.at = Vector3(6000, 0, 0)                        # out of the picture
	foe.at = Vector3(-300, 0, 0)
	while field.calls._seen_at(foe.at).x > -180:          # to the left, however broad the window is
		foe.at.x -= 5
	while field.calls._seen_at(foe.at).y < 260:           # down until the feet are out of the picture
		foe.at.y += 5
	var seen := {}
	for high: float in [20.0, 600.0]:
		body["high"] = high
		seen[high] = field.calls._in_way()
	body["high"] = was
	tell("feet below the picture: 20 high, 600 high is in the way", seen.values(), [false, true])
