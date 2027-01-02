class_name PortPad
extends Node
## Buttons and sticks by the names of the original's controller, whatever the player has in hand: any controller, keyboard. Pad_Read, Pad_ReadSticks and Vibration_Once of the game.
## Controllers may come and go at any time. One node at the root notes what was used last, and has the keys for every moment: F11 or Alt+Enter full screen, F3 the notes, only in a room opened for a test.

const DEAD := 32.0                 # of 128 is taken off a stick, and beyond
const FULL := 90.0                 # it is pushed all the way
const AS_BUTTON := 60.0            # of 90: the stick counts as the direction buttons in menus
const FIRST_AGAIN := 12 / 60.0     # seconds until a direction held in a menu counts again, and from then on
const NEXT_AGAIN := 3 / 60.0  # seconds between the repeats
static var _way_held := ""         # what came_again() has seen last
static var _way_for := 0           # rounds it is held, up to 12
static var _way_rests := 0         # rounds to its next repeat; it is not set anew with another direction
static var _way_beat := 0.0        # part of a round not counted yet
static var _mask := ""             # all buttons that were held when came_again() looked last
static var _stood := {}            # controller -> [picture, where its stick was in the one before, where it is]
const TWINS := 80                  # ms: some programs show one controller twice, so that each press comes from two
## name -> button; a controller of Microsoft's kind as Godot counts them
const DEFAULT_BUTTONS := {cross = [JOY_BUTTON_A], circle = [JOY_BUTTON_B], square = [JOY_BUTTON_X], triangle = [JOY_BUTTON_Y], L1 = [JOY_BUTTON_LEFT_SHOULDER], R1 = [JOY_BUTTON_RIGHT_SHOULDER], L3 = [JOY_BUTTON_LEFT_STICK], R3 = [JOY_BUTTON_RIGHT_STICK],
		start = [JOY_BUTTON_START], select = [JOY_BUTTON_BACK], up = [JOY_BUTTON_DPAD_UP], down = [JOY_BUTTON_DPAD_DOWN], left = [JOY_BUTTON_DPAD_LEFT], right = [JOY_BUTTON_DPAD_RIGHT], L2 = [], R2 = []}
static var BUTTONS := DEFAULT_BUTTONS.duplicate()
const TRIGGERS := {L2 = JOY_AXIS_TRIGGER_LEFT, R2 = JOY_AXIS_TRIGGER_RIGHT}  # these two have a way, past the middle counts as pressed
## name -> keys that do the same
const DEFAULT_KEYS := {cross = [KEY_SPACE], circle = [KEY_E, KEY_ENTER, KEY_KP_ENTER], square = [KEY_V], triangle = [KEY_T, KEY_ESCAPE], L1 = [KEY_C], R1 = [KEY_TAB], L3 = [KEY_R], R3 = [KEY_F], start = [KEY_P, KEY_PAUSE], select = [KEY_B],
		up = [KEY_W, KEY_UP], down = [KEY_S, KEY_DOWN], left = [KEY_A, KEY_LEFT], right = [KEY_D, KEY_RIGHT], L2 = [KEY_Q], R2 = [KEY_G]}
static var KEYS := DEFAULT_KEYS.duplicate(true)


## Digital buttons use a permutation of the default layout.
static func bind_buttons(mapping: Dictionary) -> void:
	BUTTONS = DEFAULT_BUTTONS.duplicate()
	if mapping.is_empty():
		return
	var changed := DEFAULT_BUTTONS.duplicate()
	var used := {}
	for key: String in mapping:
		if not DEFAULT_BUTTONS.has(key) or TRIGGERS.has(key):
			Mods.wrong("mods/buttons/content.json", "Unknown digital action " + key)
			return
	for key: String in DEFAULT_BUTTONS:
		var button: Variant = mapping.get(key, key)
		if not button is String or not DEFAULT_BUTTONS.has(button) or used.has(button):
			Mods.wrong("mods/buttons/content.json", "Invalid or repeated button for " + key)
			return
		changed[key] = DEFAULT_BUTTONS[button]
		used[button] = true
	BUTTONS = changed


## Reject ambiguous bindings as a group to keep every action accessible.
static func bind_keys(bindings: Dictionary) -> void:
	KEYS = DEFAULT_KEYS.duplicate(true)
	if bindings.is_empty():
		return
	var changed := DEFAULT_KEYS.duplicate(true)
	for action: String in bindings:
		var names: Variant = bindings[action]
		if not changed.has(action) or not names is Array or not names:
			Mods.wrong("mods/controls/content.json", "Invalid keyboard action " + action)
			return
		changed[action] = []
		for label in names:
			var code := OS.find_keycode_from_string(label) if label is String else KEY_NONE
			if code == KEY_NONE or code == KEY_UNKNOWN:
				Mods.wrong("mods/controls/content.json", "Unknown key " + str(label))
				return
			changed[action].append(code)
	var used := {}
	for action: String in changed:
		for code: int in changed[action]:
			if used.has(code):
				Mods.wrong("mods/controls/content.json", "Duplicate key " + OS.get_keycode_string(code))
				return
			used[code] = true
	KEYS = changed


const LEAVES := {L2 = KEY_PAGEUP, R2 = KEY_PAGEDOWN}      # two that turn pages and come again like the directions, with a second key for each that counts in menus alone
const LOOKS := {KEY_J: Vector2.LEFT, KEY_L: Vector2.RIGHT, KEY_I: Vector2.UP, KEY_K: Vector2.DOWN}      # the right stick
const WAYS := {up = Vector2.UP, down = Vector2.DOWN, left = Vector2.LEFT, right = Vector2.RIGHT}  # y grows downwards

static var by_pad := false         # the last press came from a controller
static var device := -1             # the controller it came from; -1 = none yet
static var for_tests := false      # a room was opened from the command line; a game from the title has no notes at all
static var notes := false          # the notes for tests at the top left are seen
static var made_up: Array[int] = []        # controllers of a test
static var _node: PortPad  # hears the events
static var _pressed := {}          # button -> [controller, when] of its last press
static var _asleep := {}           # button -> true: held since before a page closed, so it does not count until it is let go
static var _tapped := {}           # button -> the round before which it went down
static var _way_tap: Array = []    # the last direction pressed on a controller: [direction, picture, round, was it the stick]; whoever reads it for a page takes it
static var _way_tap_field: Array = []      # the same press for the question of a talk, which is read in rounds
static var _stick_way := {}        # controller -> the direction its stick was last reported in, "" = none
static var _other_in := -1         # picture in which another button than a direction was pressed
static var _half := {}             # controller and trigger -> the event that pushed it past the middle
static var _aside := {}            # key -> true: it went down with Alt or Ctrl, so it is no key of the game until it is let go
static var _axes := Vector2.ZERO   # the left stick of the round before
static var _stick := Vector2.ZERO  # left one, as it was read in this round
static var motors: Array = []      # what they were told last: small one, large one, seconds; empty = they rest
static var _force: Array = [0.0, 0.0]      # small and large motor of the vibration that runs
static var _shakes_to := 0         # msec when it is over
static var _shake_left := -1       # msec that are left of it while the world stands still, -1 = it does not
static var _away := false          # another program is in front
static var _came := -1000          # msec when this window came to the front again
static var lost := false           # the controller that was in use is gone or the computer has slept, and nothing has been touched since; for the pause of away.gd
const BACK := 200                  # msec after that in which a click only means the window
static var _read := -1             # the round it was read in


## Puts the node up, once. It listens while everything else pauses, and before every page. Controllers count only while the window is in front.
static func begin() -> void:
	if _node:
		return
	_node = PortPad.new()
	_node.name = "Pad"
	_node.process_mode = Node.PROCESS_MODE_ALWAYS
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child.call_deferred(_node)
	root.child_entered_tree.connect(func(child: Node) -> void:
		if child != _node:
			_node._hear_first.call_deferred())
	Input.joy_connection_changed.connect(_forget)
	if "ignore_joypad_on_unfocused_application" in Input:
		Input.set("ignore_joypad_on_unfocused_application", true)


## Goes to the end of the root: Godot asks the last node first. Else a page, which lets no key through, would take Alt+Enter for Enter and swallow F11.
func _hear_first() -> void:
	if is_inside_tree():
		get_parent().move_child(self, -1)


## A controller came or went: its triggers count as let go, because nobody reports that of one that was pulled out while it was held. When the last one is gone the keys are named again, until one is
## used. The game itself goes on with nothing pressed, as the original does (Pad_Clear).
static func _forget(device: int, there: bool) -> void:
	lost = not there and (lost or by_pad and (device == PortPad.device or pads().is_empty()))
	by_pad = by_pad and (there or not pads().is_empty())
	for b: String in TRIGGERS:
		_half.erase("%d %s" % [device, b])
	_stick_way.erase(device)
	forget_way()
	_drive()                                             # one that comes back in the middle of a vibration takes part in the rest


## Another program is in front: what is let go now is not reported either, and a trigger that still counts as pushed would swallow its next press.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_half.clear()
		forget_way()
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_IN]:      # the game goes on behind it, but nobody holds a pad that shakes for no reason
		_away = what == NOTIFICATION_APPLICATION_FOCUS_OUT
		if not _away:
			_came = Time.get_ticks_msec()
		_drive()


## Can nobody play just now: another program in front, or the controller that was in use gone?
static func is_away() -> bool:
	return _away or lost


## Numbers of all controllers, those of tests too.
static func pads() -> Array[int]:
	return Input.get_connected_joypads() + made_up if made_up else Input.get_connected_joypads()


## Which button an event has just pressed, "" = none. An echo, a key with Alt or Ctrl or the second half of a twin is none.
static func pressed(e: InputEvent) -> String:
	if e is InputEventJoypadButton:
		if e.pressed:
			for b: String in BUTTONS:
				if e.button_index in BUTTONS[b]:
					return b if _alone(b, e.device) else ""
	elif e is InputEventJoypadMotion:
		for b: String in TRIGGERS:
			if e.axis == TRIGGERS[b]:
				var key := "%d %s" % [e.device, b]
				if e.axis_value <= 0.5:
					_half.erase(key)
				elif _half.get(key, e.get_instance_id()) == e.get_instance_id():
					_half[key] = e.get_instance_id()
					return b if _alone(b, e.device) else ""
	elif e is InputEventKey and e.pressed and not e.echo and not e.alt_pressed and not e.ctrl_pressed:
		for b: String in KEYS:
			if e.physical_keycode in KEYS[b]:
				return b
	return ""


## false = the second of a twin: the same press from another controller within 80 ms.
static func _alone(b: String, device: int) -> bool:
	var now := Time.get_ticks_msec()
	var last: Array = _pressed.get(b, [device, now])
	if last[0] != device and now - last[1] < TWINS:
		return false
	_pressed[b] = [device, now]
	return true


## Is it held?
static func down(b: String) -> bool:
	var is_down := _is_down(b)
	if _asleep.has(b):
		if is_down:
			return false
		_asleep.erase(b)
	return is_down


## Is it held, or was it pressed and let go again since the round before? Several events come at once when the picture is slow, and a short press would never be seen as held.
static func down_or_tapped(b: String) -> bool:
	var tapped: bool = Engine.get_physics_frames() - _tapped.get(b, -9) <= 1
	_tapped.erase(b)
	return down(b) or tapped


## Held on any controller or as a key.
static func _is_down(b: String) -> bool:
	for k: Key in KEYS[b]:
		if Input.is_physical_key_pressed(k) and not _aside.has(k):
			return true
	for pad in pads():
		for n: JoyButton in BUTTONS[b]:
			if Input.is_joy_button_pressed(pad, n):
				return true
		if TRIGGERS.has(b) and Input.get_joy_axis(pad, TRIGGERS[b]) > 0.5:
			return true
	return false


## A page has closed: what is still held was meant for it. which: only these buttons.
static func sleep(which: Array = BUTTONS.keys()) -> void:
	_tapped.clear()
	forget_way()
	for b: String in which:
		if not b in WAYS and _is_down(b):
			_asleep[b] = true


## One axis as the original has it: -90 to 90, without the middle.
static func _axis(x: float) -> float:
	x *= 128
	return signf(x) * clampf(absf(x) - DEAD, 0, FULL)


## The left stick of one controller, -90 to 90 each way.
static func _of(pad: int) -> Vector2:
	return Vector2(_axis(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X)), _axis(Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)))


## The left stick once a round, up to a length of 1; y grows downwards. The direction buttons and keys push it all the way.
static func stick() -> Vector2:
	if _read == Engine.get_physics_frames() and _read > 0:
		return _stick
	_read = Engine.get_physics_frames()
	var s := Vector2.ZERO
	for pad in pads():
		var one := _of(pad)
		if one.length() > s.length():
			s = one
	for k in 2:                                          # swung over to the other side: nothing for one round
		if s[k] and _axes[k] and signf(s[k]) != signf(_axes[k]):
			s[k] = 0
	_axes = s
	_stick = s.limit_length(FULL) / FULL
	var by_button := Vector2.ZERO
	for b: String in WAYS:
		if _is_down(b):
			by_button += WAYS[b]
	for k in 2:                                          # each button only pushes its own way, the other one stays with the stick
		if by_button[k]:
			_stick[k] = by_button[k]
	_stick = _stick.limit_length()
	return _stick


static var _right_frame := -2
static var _right_axes := Vector2.ZERO


# Pad_Read (002bde20) checks both axes of both sticks before limiting their length.
static func _right_sample(value: Vector2, frame: int) -> Vector2:
	if frame != _right_frame:
		if frame == _right_frame + 1:
			for k in 2:
				if value[k] * _right_axes[k] < 0:
					value[k] = 0
		_right_frame = frame
		_right_axes = value
	return _right_axes


## The right stick, up to a length of 1; y grows downwards. Each axis loses its middle for itself, then the length is cut (Pad_ReadSticks 0012ca90, Pad_Read 002bde20).
static func second() -> Vector2:
	var s := Vector2.ZERO
	for pad in pads():
		var one := Vector2(_axis(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X)), _axis(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y)))
		if one.length() > s.length():
			s = one
	s = _right_sample(s, Engine.get_physics_frames()).limit_length(FULL) / FULL
	for k: Key in LOOKS:
		if Input.is_physical_key_pressed(k) and not _aside.has(k):
			s += LOOKS[k]
	return s.limit_length(1)


## The stick alone, as stick() has just read it: without the direction buttons and keys.
static func analog() -> Vector2:
	return _axes.limit_length(FULL) / FULL


## A direction, L2 or R2 for the menus, once a picture: [name, does it only come again]. "" = none now. It comes again after 12 rounds, then in every fourth:
## three are counted down, the next one fires. Any change among the held buttons sets the 12 back to the start, but not the three (Pad_Read 002bde20). L2 and R2 go before
## the directions (Menu_Update 0031eca0); their first press, and that of a key, comes as an event. Keys are held by the same clock, whatever Windows is set to.
static func came_again(delta: float) -> Array:
	var way_now := way()
	var tap := _way_tap
	var mask := way_now + ",".join(BUTTONS.keys().filter(_is_down))
	for b: String in LEAVES:
		mask += b if _leaves(b) else ""
	var changed := mask != _mask
	_mask = mask
	_way_tap = []
	if tap and way_now == ("" if tap[3] else _way_held) and Engine.get_process_frames() - tap[1] <= 1 and tap[1] != _other_in:
		_way_held = way_now                              # it is over already, or the button was let go and pressed anew
		_way_for = 0
		_way_beat = 0
		return [tap[0], false]
	if way_now != _way_held:
		_way_held = way_now
		_way_for = 0
		_way_beat = 0
		return [way_now, false]
	if changed:
		_way_for = 0
		_way_beat = 0
		return ["", true]
	var fires := false
	_way_beat = minf(_way_beat + delta * 60, 6)
	while mask and _way_beat > 0.99:
		_way_beat -= 1
		if _way_for < 12:
			_way_for += 1
		elif _way_rests <= 0:
			_way_rests += 3
			fires = true
		else:
			_way_rests -= 1
	if not fires:
		return ["", true]
	return ["L2" if _leaves("L2") else "R2" if _leaves("R2") else way_now if way_now else key_way(), true]


## Is this one of the two that turn pages held, in a menu?
static func _leaves(b: String) -> bool:
	return _is_down(b) or Input.is_physical_key_pressed(LEAVES[b]) and not _aside.has(LEAVES[b])


## The direction held on the keyboard, "" = none.
static func key_way() -> String:
	for b: String in WAYS:
		for k: Key in KEYS[b]:
			if Input.is_physical_key_pressed(k) and not _aside.has(k):
				return b
	return ""


## What is held now is no press for a page that opens.
static func hold_way() -> void:
	_way_held = way()
	_way_for = 0
	forget_way()


## A direction that was tapped and not read yet is lost.
static func forget_way() -> void:
	_way_tap = []
	_way_tap_field = []


## The direction tapped since the round before and let go again, "" = none. Only for questions and lists: who walks asks stick().
static func way_tapped() -> String:
	var tap := _way_tap_field
	_way_tap_field = []
	return tap[0] if tap and not way() and Engine.get_physics_frames() - tap[2] <= 1 else ""


## Notes a direction that goes down. A stick pushed slanting reports one axis after the other: up and down count before left and right, as in _as_button.
static func _note_way(e: InputEvent, b: String) -> void:
	var by_stick: bool = e is InputEventJoypadMotion and e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]
	if by_stick:
		var was: String = _stick_way.get(e.device, "")
		b = _as_button(_of(e.device))
		_stick_way[e.device] = b
		if b == was or not b or was and not (b in ["up", "down"] and _way_tap and _way_tap[3] and _way_tap[0] in ["left", "right"]) or not _alone("stick " + b, e.device):
			return
	elif not e is InputEventJoypadButton or not WAYS.has(b):
		if b:
			_other_in = Engine.get_process_frames()
		return
	_way_tap = [b, Engine.get_process_frames(), Engine.get_physics_frames(), by_stick]
	_way_tap_field = _way_tap


## The left stick for menus. One that has swung to the other side is in the middle for one picture (Pad_Read).
static func _of_menu(pad: int) -> Vector2:
	var s := _of(pad)
	var picture := Engine.get_process_frames()
	var was: Array = _stood.get(pad, [picture, Vector2.ZERO, Vector2.ZERO])
	if was[0] != picture:
		was = [picture, was[2] if was[0] == picture - 1 else Vector2.ZERO, Vector2.ZERO]
	for k in 2:
		if s[k] * was[1][k] < 0:
			s[k] = 0
	_stood[pad] = [picture, was[1], s]
	return s


## The direction held for a menu on a controller, "" = none. For the keyboard see key_way().
static func way() -> String:
	for pad in pads():
		for b: String in WAYS:
			if Input.is_joy_button_pressed(pad, BUTTONS[b][0]):
				return b
		var pushed := _as_button(_of_menu(pad))
		if pushed:
			return pushed
	return ""


## The direction button a stick stands for in menus, "" = none.
static func _as_button(at: Vector2) -> String:
	var s := at.limit_length(FULL)
	if absf(s.y) >= AS_BUTTON:                             # slanting it is both, and menus ask for up and down first (Menu_Update)
		return "down" if s.y > 0 else "up"
	if absf(s.x) >= AS_BUTTON:
		return "right" if s.x > 0 else "left"
	return ""


## For so many 60ths of a second: the large motor 0 to 255, the small one on or off. A new one takes the place of the old (Vibration_Once 00315900).
static func shake(rounds: int, strong: int, small := false) -> void:
	if not PortSettings.now.vibration or not by_pad or PortSkip.now:
		return
	_force = [float(small), clampf(strong / 255.0, 0, 1)]
	_shakes_to = Time.get_ticks_msec() + roundi(maxf(rounds / 60.0, 0.02) * 1000)
	_shake_left = -1
	_drive()


## No motor runs any more.
static func still() -> void:
	_shakes_to = 0
	_shake_left = -1
	_drive()


## The world stands still (on), for a pause or because a blow has landed: the motors stop, and afterwards go on for the time that was left. Vibration_Pause 00315770, called by
## Time_DrawStandstill 002c4710 in the first round of every standstill and by Time_Step 002c4fc0 behind it.
static func stand(on: bool) -> void:
	if on and _shake_left < 0 and _shakes_to > Time.get_ticks_msec():
		_shake_left = _shakes_to - Time.get_ticks_msec()
		_drive()
	elif not on and _shake_left >= 0:
		_shakes_to = Time.get_ticks_msec() + _shake_left
		_shake_left = -1
		_drive()


## Sends the motors what holds just now; nothing while another program is in front.
static func _drive() -> void:
	var left := _shakes_to - Time.get_ticks_msec()
	motors = [] if _away or _shake_left >= 0 or left <= 0 else [_force[0], _force[1], left / 1000.0]
	for pad in pads():
		if motors:
			Input.start_joy_vibration(pad, motors[0], motors[1], motors[2])
		else:
			Input.stop_joy_vibration(pad)


## A key with Alt or Ctrl, such as Alt+Tab or Alt+E: it belongs to Windows, not to the game. Held from before it goes on, with Shift it counts. true = nobody else may hear this event, down, again or up.
static func _is_aside(e: InputEventKey) -> bool:
	var k := e.physical_keycode
	var held := _aside.has(k)
	if not e.pressed:
		_aside.erase(k)
		return held
	if not e.alt_pressed and not e.ctrl_pressed:
		if not e.echo:
			_aside.erase(k)                              # let go while another window was in front
		return _aside.has(k)
	if not e.echo:
		_aside[k] = true
	return true


## Who asks later sees the same event as pressed again. Alt+Enter and F11 are for the screen; no other key with Alt or Ctrl goes any further, nor does the click that brings the window to the front.
func _input(e: InputEvent) -> void:
	if e.is_pressed() and not e is InputEventJoypadMotion:
		lost = false
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] and Time.get_ticks_msec() - _came < BACK:
		get_viewport().set_input_as_handled()
		return
	var b := pressed(e)
	if b:
		_tapped[b] = Engine.get_physics_frames()
	_note_way(e, b)
	if e is InputEventJoypadButton and e.pressed or e is InputEventJoypadMotion and absf(e.axis_value) > 0.5:
		by_pad = true
		lost = false
		device = e.device
	elif e is InputEventKey:
		by_pad = by_pad and not e.pressed
		if e.pressed and (e.physical_keycode == KEY_F11 or e.physical_keycode == KEY_ENTER and e.alt_pressed):
			_is_aside(e)                                 # neither does it count as held afterwards
			if not e.echo:
				PortSettings.change("full_screen", not PortSettings.now.full_screen)
			get_viewport().set_input_as_handled()
		elif _is_aside(e):
			get_viewport().set_input_as_handled()
		elif e.pressed and e.physical_keycode == KEY_F3 and for_tests and not e.echo:
			notes = not notes
	if DisplayServer.get_name() != "headless":
		if e is InputEventMouseMotion and e.relative.length() > 2 and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif (by_pad or e is InputEventKey) and not e is InputEventMouse and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
