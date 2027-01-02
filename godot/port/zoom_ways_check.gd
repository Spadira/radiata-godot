extends SceneTree
## Into a fight by the zoom (fight_zoom.gd), in every way a player can disturb it. Needs a picture:
##   Godot --rendering-driver opengl3 --path godot -s port/zoom_ways_check.gd [-- folder for pictures]
## Buttons and stick meanwhile, the pause, turbo, one fight after another, the lessons, a fight out of a scene, a saved game right after.
## In the original the player can act about 253 rounds after the zoom has begun: the zoom, then a flight of the camera, in which nobody moves.

const ORIGINAL := 253              # rounds of 1/60 s from the first picture of the zoom until Jack moves, recorded on the way 293 -> 3ab with the stick held
const NEAR := 6                    # rounds it may differ: the wait itself is 255 on both sides; he needs 3 rounds until he has gone 1 cm, and the recording has a picture of the memory only every fourth round

var _wrong := 0
var _to := ""                      # folder for pictures, "" = none
var _data := ""
var _field: PortField
var _stick := Vector2(0, 1)       # held during the zoom


## Begins; the rest has to wait for pictures.
func _init() -> void:
	_go.call_deferred()


## One line for each thing that is not as it should be.
func _hold(right: bool, what: String) -> void:
	if not right:
		_wrong += 1
		print("WRONG: ", what)


## All ways, one after the other.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	_to = args[0] if args else ""
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortTitle.as_played(true)                            # as the player has it: once only tests saw the zoom, since they asked for it
	PortAuto.on = false
	await _open()
	await _into("plain", PortFightScene.USUAL, false)
	await _out()
	_saved()
	await _into("again, with buttons", PortFightScene.USUAL, true)
	await _out()
	PortTurbo.turn(true)
	await _into("turbo", PortFightScene.USUAL, true)
	PortTurbo.turn(false)
	await _close()
	for scene: int in PortFightScene.LESSONS:
		var stands: Array[Vector3] = []                      # its script places Jack: with the stick held he must stand where he stands without it
		for held: bool in [false, true]:
			await _open()
			_stick = Vector2(0, 1) if held else Vector2.ZERO
			await _into("lesson %d%s" % [scene, ", stick held" if held else ""], scene, held)
			stands.append((_field.fight.led.actor as PortFighter).at)
			await _close()
		_hold(stands[0].distance_to(stands[1]) < 1, "lesson %d: the stick moves him during the zoom, %s and %s" % [scene, stands[0], stands[1]])
	await _open()
	await _by_scene(506, 5)
	await _close()
	print("zoom_ways_check: %d WRONG" % _wrong)
	PortStock.clear()  # Standalone checks bypass main._exit_tree().
	quit(int(_wrong > 0))


## A new game in room 1 at noon.
func _open() -> void:
	_field = PortField.new()
	root.add_child(_field)
	_field.fights = true
	_field.start(_data, Mods.new("", true), "1", 1)
	_field.state.clock = 12 * 216000
	_field.hand_out()
	for i in 60:
		await physics_frame


## Away with it.
func _close() -> void:
	_field.process_mode = Node.PROCESS_MODE_DISABLED
	_field.queue_free()
	await process_frame


## A button of the controller, pressed once.
func _press(button: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	root.push_input(e)


## A picture for whoever wants to look.
func _shot(name: String) -> void:
	if _to:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [_to, name.replace(" ", "_").replace(",", "")])


## A fight against 1019 with the script of this scene file, the stick held from the start.
func _into(what: String, scene: int, presses: bool) -> void:
	var days := _field.people.days
	days.back = _field.people.room
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = [], scene = scene}
	days.against(1019, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	for i in 300:
		await physics_frame
		if _field.fight:
			break
	await _watch(what, presses, not scene in PortFightScene.LESSONS)


## The zoom of the fight that has just begun, to its end, and when he moves. moves: nothing keeps him afterwards (a lesson does).
func _watch(what: String, presses: bool, moves: bool) -> void:
	var fight := _field.fight
	_hold(fight != null and is_instance_valid(_field.zoom), what + ": no fight, or it began without the zoom")
	if not fight or not is_instance_valid(_field.zoom):
		return
	var zoom := _field.zoom
	var me := fight.led.actor as PortFighter
	var from := me.at
	var began := _field.state.rounds
	var zoomed := -1
	var moved := -1
	var paused := false
	var stood := 0                                       # rounds in which the picture stood still: the first pictures of a new room, and the pause; the original has none of them
	var before := 0
	var clock := 0.0
	_field.hand = _stick
	while _field.state.rounds - began < 420 and (moved < 0 and moves or zoomed < 0):
		await physics_frame
		var n := _field.state.rounds - began
		if is_instance_valid(_field.zoom) and _field.zoom.visible:
			stood += maxi(n - before - int(_field.zoom._time - clock), 0)
			clock = _field.zoom._time
		before = n
		if zoomed < 0 and not is_instance_valid(_field.zoom):
			zoomed = n
			_hold(not fight.strike and not me.striking, what + ": a blow that was pressed during the zoom comes after it")
			_hold(_field.page == null and _field.link_choice.up == 0, what + ": something was opened during the zoom")
			await _shot(what + " over")
		if presses and zoomed < 0 and n < PortFightZoom.HOLDS + PortFightZoom.RUNS_OUT:      # what a script beside the fight does with a button is its own affair
			if n % 9 == 5:
				_press([JOY_BUTTON_B, JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_DPAD_UP, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_STICK][n / 9 % 6])
			await process_frame
			_hold(_field.page == null, what + ": a page opened in round %d of the zoom" % n)
			if _field.page:
				_field.page.close(null)
			if n >= 40 and not paused:
				paused = true
				await _pause(what, zoom)
		if moved < 0 and Vector2(me.at.x - from.x, me.at.z - from.z).length() > 1:
			moved = n
	_field.hand = Vector2.INF
	_hold(zoomed > 0, what + ": the zoom does not end")
	_hold(not moves or moved < 0 or moved >= zoomed, what + ": he moves behind the zoom, in round %d" % moved)
	if moves:
		_hold(moved > 0 and absi(moved - stood - ORIGINAL) <= NEAR, what + ": he can move in round %d without the %d it stood, the original's in %d" % [moved - stood, stood, ORIGINAL])
	print("%s: zoom over in round %d, he moves in round %d, it stood for %d" % [what, zoomed, moved, stood])


## Start: the word is seen over the old picture, nothing goes on, start again: it does.
func _pause(what: String, zoom: PortFightZoom) -> void:
	_press(JOY_BUTTON_START)
	await process_frame
	_hold(_field.page is PortPause, what + ": no pause during the zoom")
	var then := zoom._time
	for i in 20:
		await physics_frame
	_hold(is_equal_approx(then, zoom._time), what + ": the zoom goes on during the pause")
	if _field.page:
		_hold(_field.page.layer > zoom.layer, what + ": the word lies behind the zoom")
	await _shot(what + " pause")
	_press(JOY_BUTTON_START)
	await process_frame
	await process_frame
	_hold(_field.page == null, what + ": the pause does not end")


## The fight counts as won, and back to the room.
func _out() -> void:
	for i in 1500:
		_field._talk = true
		await physics_frame
		if not _field.fight:
			break
	_hold(_field.fight == null and not is_instance_valid(_field.zoom), "the fight does not end")
	for i in 5:
		await physics_frame


## A game saved right after it can be taken up again.
func _saved() -> void:
	var d: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(_field)))      # as it comes out of a file
	_hold(PortSave.sound(d) and PortSave.give(_field, d), "a game saved right after the fight cannot be loaded")
	_hold(_field.fight == null and not is_instance_valid(_field.zoom), "and it begins in a fight")


## A fight that a scene begins, its boxes answered.
func _by_scene(scene: int, number: int) -> void:
	_field.people.play_scene(scene, number)
	for i in 6000:
		if i % 10 == 9:
			_field._on = true
		await physics_frame
		if _field.fight:
			break
	await _watch("scene %d:%d" % [scene, number], true, false)
