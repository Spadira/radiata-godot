extends SceneTree
## Windows of the field in a game that runs by itself: buttons as events, rounds and pictures as they come. Nothing is stepped by hand.   -s port/windows_play_check.gd
## The board of the guild is opened and left, and its script has to end; the page for saving is left from the menu and from a script's window.

const LONGEST := 20.0              # seconds until something counts as stuck

var wrong := 0                     # answers that are not as they should be
var field: PortField


## Starts.
func _initialize() -> void:
	_go()


## Prints one result.
func _is(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## A button goes down and up, as from a controller.
func _button(b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		Input.parse_input_event(e)
		for i in 3:
			await physics_frame
	await create_timer(0.3).timeout


## Waits until it is so; the seconds that took, -1 = never.
func _until(so: Callable) -> float:
	var from := Time.get_ticks_msec()
	while not so.call():
		if Time.get_ticks_msec() - from > LONGEST * 1000:
			return -1.0
		await physics_frame
	return (Time.get_ticks_msec() - from) / 1000.0


## Everything.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	PortSave.folder = "user://windows_play_check"
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new("", true), "a3", 1)
	field.hand_out()
	field.set_meta("pages", true)                        # without a window pages only open when told so
	field.state.party.assign([[1, false]])
	await create_timer(1).timeout
	await _board()
	await _saving()
	print("windows_play_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## The board: circle, then "is that all?" with yes.
func _board() -> void:
	field.enter("1f8", 1)
	await create_timer(2).timeout
	for one: PortPeople.One in field.people.ones.values():      # nobody stands in the way and talks
		if one.actor and one.id != 1:
			field.people.give_plan(one, 0, 255)
	await create_timer(0.5).timeout
	for turn in 8:
		_onto(100, turn * TAU / 8)
		field.press_talk()
		var from := Time.get_ticks_msec()
		while not field.page and Time.get_ticks_msec() - from < 2000:
			await physics_frame
		if field.page:
			break
	_is("the board opens the page of the party", field.page is PortPartyPage, true)
	if not field.page:
		return
	await create_timer(1).timeout
	await _button(JOY_BUTTON_B)
	_is("circle asks", field.page != null and field.page.above is PortQuestion, true)
	await create_timer(0.7).timeout
	await _button(JOY_BUTTON_A)
	var t := await _until(func() -> bool: return field.page == null)
	_is("yes: the page is closed", t >= 0, true)
	t = await _until(func() -> bool: return field.state.flags[0] == 0)
	print("       the script ended after %.2f s, window 13 says %s" % [t, field.people._windows.get(13)])
	_is("the script of the board ends", t >= 0, true)


## Puts him onto the piece of floor with this event, looking that way.
func _onto(area: int, heading: float) -> void:
	for p: Dictionary in field.ground.pieces:
		if p.layer != 1 or p.off:
			continue
		for t: PackedFloat32Array in p.tri:
			var at := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			field.ground.under(at)
			for k in 3:
				if field.ground.event >> 8 * k & 255 == area:
					field.jack.enter(field.ground, at, heading)
					return


## Saving is left by circle: first in bed, where the script asks what to do and has to end after it, then over the menu.
func _saving() -> void:
	field.enter("a3", 1)
	await create_timer(2).timeout
	field.people.play_scene(800, 5)
	for i in 20:
		if field.page:
			break
		await _button(JOY_BUTTON_A)
	_is("in bed, \"Save\": the script opens the page", field.page is PortSavePage, true)
	await create_timer(1).timeout
	await _button(JOY_BUTTON_B)
	var t := await _until(func() -> bool: return field.page == null)
	_is("circle leaves it", t >= 0, true)
	t = await _until(func() -> bool: return field.people._windows.get(19, 0) == -1)
	_is("and the script goes on", t >= 0, true)
	for i in 20:
		if field.may_open_menu():
			break
		await _button(JOY_BUTTON_B)
	_is("he is free again", field.may_open_menu(), true)
	field._show_page(PortMenu.open(field))
	await create_timer(1.5).timeout
	var menu := field.page as PortMenu
	menu.over(PortSavePage.to_load(field.data, field))
	await create_timer(1).timeout
	await _button(JOY_BUTTON_B)
	t = await _until(func() -> bool: return menu.above == null)
	_is("circle leaves the page for loading over the menu", t >= 0, true)
	await _button(JOY_BUTTON_B)
	t = await _until(func() -> bool: return field.page == null)
	_is("and then the menu", t >= 0, true)
