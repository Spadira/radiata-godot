class_name PortHands
extends RefCounted
## For tests: the hands of a player. They hold a controller that is not there, or lie on the keyboard, and send what those would send: nothing is set in the game itself.
## Three sorts: directions by the four buttons, by the stick, or by keys. In a fight the four buttons are for the links, so whoever uses them walks with the stick there.

enum {BUTTONS, STICK, KEYS}

const NAMES := ["direction buttons", "stick", "keyboard"]
const PAD := 7                     # number of the made-up controller
const WALKS := {left = KEY_A, right = KEY_D, up = KEY_W, down = KEY_S}  # keys to walk with
const IN_PAGES := {circle = KEY_BACKSPACE, select = KEY_X, L2 = KEY_PAGEUP, R2 = KEY_PAGEDOWN}      # keys that are others in a page than in the field
const POINTS := {left = KEY_LEFT, right = KEY_RIGHT, up = KEY_UP, down = KEY_DOWN}      # keys for lists; in a fight only these call links

var sort := BUTTONS
var in_page := false               # a page is up: some keys are others there
var held := {}                     # button -> its key while it is down
var _pushed := Vector2.ZERO        # where the stick is
var _keys := {}                    # key -> true while it is down


## Hands of this sort; from now on the game believes in the controller.
static func of(sort_: int) -> PortHands:
	var h := PortHands.new()
	h.sort = sort_
	if not PAD in PortPad.made_up:
		PortPad.made_up.append(PAD)
	return h


## A button by its name on the original's controller goes down (on) or up. Nothing is sent when it is so already.
func button(b: String, on: bool) -> void:
	if held.has(b) == on:
		return
	var key: Key = held.get(b, POINTS.get(b, IN_PAGES[b] if in_page and IN_PAGES.has(b) else PortPad.KEYS[b][0] if PortPad.KEYS[b] else KEY_NONE))
	if on:
		held[b] = key
	else:
		held.erase(b)
	if sort == KEYS:
		_key(key, on)
	elif PortPad.TRIGGERS.has(b):
		_axis(PortPad.TRIGGERS[b], float(on))
	else:
		var e := InputEventJoypadButton.new()
		e.button_index = PortPad.BUTTONS[b][0]
		e.pressed = on
		e.device = PAD
		_send(e)


## A direction of a list, "" = let go.
func way(b: String) -> void:
	if sort == STICK:
		stick(PortPad.WAYS.get(b, Vector2.ZERO))
		return
	for other: String in PortPad.WAYS:
		if other != b:
			button(other, false)
	if b:
		button(b, true)


## Walks: x to the right, y down, up to a length of 1. Keys and buttons know eight directions. fights: the buttons are not for walking there.
func walk(to: Vector2, fights := false) -> void:
	if sort == STICK or sort == BUTTONS and fights:
		stick(to)
		return
	for b: String in PortPad.WAYS:
		var on := to != Vector2.ZERO and to.normalized().dot(PortPad.WAYS[b]) > 0.4
		if sort == KEYS:
			_key(WALKS[b], on)
		else:
			button(b, on)


## A click of the mouse where it is.
func click(b := MOUSE_BUTTON_LEFT) -> void:
	for on: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = b
		e.pressed = on
		_send(e)


## Everything is let go.
func rest() -> void:
	for b: String in held.keys():
		button(b, false)
	for k: Key in _keys.keys():
		_key(k, false)
	stick(Vector2.ZERO)


## The left stick.
func stick(to: Vector2) -> void:
	if to == _pushed:
		return
	_pushed = to
	_axis(JOY_AXIS_LEFT_X, to.x)
	_axis(JOY_AXIS_LEFT_Y, to.y)


## One axis of the controller.
func _axis(a: JoyAxis, x: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = x
	e.device = PAD
	_send(e)


## A key goes down or up; nothing is sent when it is so already.
func _key(k: Key, on: bool) -> void:
	if _keys.has(k) == on:
		return
	if on:
		_keys[k] = true
	else:
		_keys.erase(k)
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = on
	_send(e)


## To Godot, at once: else it would wait for the next picture.
func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
