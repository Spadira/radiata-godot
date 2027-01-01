class_name PortPause
extends PortPage
## Start: everything stands still until start is pressed again, or any other button that answers. In a story scene or a film triangle skips it, with a sign in the corner that says so (skip.gd): an addition of this port.
## It answers true for that, else null.

const SOFTER := 0x17ff / float(0x3fff)      # what is left of the volume of everything while the word stands there

const SIGN := "sign_pause"         # the word in four pictures side by side (tools/export_pause_word.py)
const WIDE := 128                  # from one of them to the next, dots
const SIZE := Vector2(126, 62)     # what is seen of each, dots and columns
const EACH := 4 / 30.0             # seconds one of them stands

var offers_skip := false           # there is something to skip
var _corner: PortFlat              # the sign that says so
var _hand := ""                    # for what the player has in hand
var _full := 1.0                   # how loud everything was
var _stands := 0.0                 # seconds the word stands there


## Only the word over the picture as it is; everything goes on sounding, but softer (Time_DrawStandstill). Without the exported sign a plain word on darker ground.
func _ready() -> void:
	_full = AudioServer.get_bus_volume_linear(0)
	AudioServer.set_bus_volume_linear(0, _full * SOFTER)
	var path := PortLook.data.path_join("flat/%s.png" % SIGN)
	if PortLook.data and FileAccess.file_exists(path):
		var word := Control.new()
		word.set_anchors_preset(Control.PRESET_FULL_RECT)
		word.mouse_filter = Control.MOUSE_FILTER_IGNORE
		word.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		word.draw.connect(_draw_on.bind(word, ImageTexture.create_from_image(Image.load_from_file(PortLook.mods.texture_path(SIGN, path) if PortLook.mods else path))))
		get_tree().process_frame.connect(word.queue_redraw)
		add_child(word)
	else:
		ground(box(words("Pause", 30, GOLD)), 0.35)
	PortPad.stand(true)
	_show_corner()


## The word in the middle, four pictures in turn, so it trembles.
func _draw_on(word: Control, sheet: Texture2D) -> void:
	var unit := word.size.y / PortFlat.LINES
	var at := (word.size / 2 + Vector2(-64, -32) * unit).round()
	word.draw_texture_rect_region(sheet, Rect2(at, SIZE * unit), Rect2(Vector2(WIDE * (int(_stands / EACH) % 4) + 1, 1), SIZE))


## Time goes on for the word only.
func _process(delta: float) -> void:
	_stands += delta
	if offers_skip and _hand != PortControls.in_hand():
		_show_corner()


## The sign of the button and "Skip", for the thing the player has in hand.
func _show_corner() -> void:
	if not offers_skip or not PortLook.data:
		return
	_hand = PortControls.in_hand()
	if _corner:
		_corner.queue_free()
	_corner = PortSkip.prompt(PortLook.data, PortLook.mods)
	add_child(_corner)


## As loud as before; a vibration goes on.
func _exit_tree() -> void:
	AudioServer.set_bus_volume_linear(0, _full)
	PortPad.stand(false)


## Any of these four buttons goes on, and a click; the mouse can be moved meanwhile. Escape is triangle on the keyboard, too, but here it only goes on: it has opened the pause.
func _input(e: InputEvent) -> void:
	if e is InputEventMouse:
		if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			get_viewport().set_input_as_handled()
			close(null)
		return
	get_viewport().set_input_as_handled()
	var b := PortPad.pressed(e)
	if b == "triangle" and offers_skip and not (e is InputEventKey and e.physical_keycode == KEY_ESCAPE):
		close(true)
	elif b in ["start", "cross", "circle", "triangle"]:
		close(null)
