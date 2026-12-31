class_name PortControls
extends PortPage
## What each button does, by the names of the thing the player has in hand just now. It only shows: L1 and R1 lead from one part to the next, yes and no close it.

const NAMES := {link = "Direction buttons", cross = "Cross", circle = "Circle", square = "Square", triangle = "Triangle", stick = "Left stick or directions", start = "Options (Start)", all_dirs = "Directions", L2R2 = "L2, R2", LR = "L1, R1", select = "Share (Select)", look = "Right stick", held = "Share (Select), held"}  # names of the buttons on the controllers of Sony
const DUALSENSE := {select = "Create (Select)", held = "Create (Select), held"}      # the newest of them calls this one otherwise
const XBOX := {cross = "A", circle = "B", square = "X", triangle = "Y", L1 = "LB", R1 = "RB", L2R2 = "LT, RT", LR = "LB, RB", start = "Menu (Start)", select = "View (Back)", held = "View (Back), held", L3 = "Left stick pressed", R3 = "Right stick pressed"}  # and on those of Microsoft, where they differ
## and the keys that stand for them (pad.gd)
const KEYBOARD := {link = "X, then a direction", cross = "Space", circle = "E or Enter", square = "V", triangle = "T or Escape", stick = "W A S D or arrow keys", start = "P", all_dirs = "Arrow keys or W A S D", L1 = "C", R1 = "Tab", L2R2 = "Q, G", LR = "C, Tab", select = "X", L3 = "R", R3 = "F6", look = "I J K L", held = "B, held", behind = "F",
		yes = "Enter, Space or E", no = "Escape or Backspace", "square + cross" = "V and Space"}
## heading, then [button, what it does, what else is to be known] each
const PARTS := [["Walking", [["stick", "Move", "Push the stick all the way to run."], ["circle", "Talk, look, open", ""], ["cross", "Kick", "Continues a conversation."], ["triangle", "Menu", ""], ["R1", "Map", ""], ["L1", "Day and time", "Shown while held."], ["R3", "Turbo", "Speeds up the game. Press again to stop."], ["start", "Pause", ""]]],
		["Fighting", [["stick", "Run", ""], ["circle", "Attack", "Press again in time for a combo."], ["cross", "Guard", "Hold to guard. Press twice quickly to dodge."], ["square", "Volty Blow", "During a combo."], ["square + cross", "Volty Blast", "With a full gauge."],
				["link", "Links", "Opens the list. Then a direction starts its link, and the same direction ends it."], ["R1", "Lock on", "Holds on to the target, or lets it go."], ["L2R2", "Switch character", "Lead another member of the party."], ["look", "Turn the camera", ""], ["behind", "Reset the camera", "Turns it behind you."],
				["L3", "Heal or support", "A skill of the companion you lead."], ["L1", "Commands and items", ""], ["held", "Auto battle", "On and off."], ["R3", "Turbo", "Speeds up the game. Press again to stop."], ["triangle", "Menu", ""]]],
		["Menus", [["all_dirs", "Select", "Mouse: point at a line or an answer, or turn the wheel."], ["yes", "Confirm", "Mouse: left button."], ["no", "Back", "Mouse: right button."], ["square", "Details", "Mouse: middle button."], ["LR", "Previous, next", "Another person, order or half of a page. Mouse: click the sign."],
				["L2R2", "Page up, page down", "In lists that are longer than the page."], ["select", "Sort", "Mouse: click the sign."]]]]
const SCREEN := ["Full screen", "F11 or Alt+Enter", "Works at any time."]      # a line below the menus; these keys count with a controller too
const SHOWN := 11                  # lines at once

static var named := ""             # the name of a controller for tests and pictures, in small letters

var title := ""                    # its caption: the part that is shown
var part := 0                      # which of PARTS
var _by_pad := false               # the names of a controller are shown
var _hand := ""                    # whose names they are (in_hand)
var _head: Label                   # caption of the plain page
var _about: Label                  # what else is to be known of the line


## Name of button b on the keyboard or on the controller in use. "yes" and "no" are cross and circle there.
static func called(b: String, by_pad: bool) -> String:
	if not by_pad:
		return KEYBOARD.get(b, b)
	match b:
		"yes": b = "cross"
		"no": b = "circle"
		"square + cross": return "%s + %s" % [called("square", true), called("cross", true).to_lower() if not _xbox() else called("cross", true)]
	if _xbox():
		return XBOX.get(b, NAMES.get(b, b))
	return DUALSENSE[b] if DUALSENSE.has(b) and _name_in_hand().contains("dualsense") else NAMES.get(b, b)


## What the player has in hand just now: "keys", "xbox", "dualsense" or "" = another controller.
static func in_hand() -> String:
	if not PortPad.by_pad:
		return "keys"
	return "xbox" if _xbox() else "dualsense" if _name_in_hand().contains("dualsense") else ""


## What the controller that was used last calls itself, in small letters; the first one when none was used yet.
static func _name_in_hand() -> String:
	if named:
		return named
	var pads := Input.get_connected_joypads()
	if not pads:
		return ""
	return Input.get_joy_name(PortPad.device if PortPad.device in pads else pads[0]).to_lower()


## The same for the middle of a sentence: of several keys the first.
static func short(b: String, by_pad: bool) -> String:
	return called(b, by_pad).get_slice(",", 0).get_slice(" or ", 0)


## Does it call itself after Microsoft's controllers? Then their names are printed on it, or a program translates for it.
static func _xbox() -> bool:
	var name_of := _name_in_hand()
	return name_of.contains("xbox") or name_of.contains("xinput") or name_of.contains("x-box")


## One part of the list with what is told about the line below it.
func _ready() -> void:
	_by_pad = PortPad.by_pad
	_hand = in_hand()
	list = Rows.new(SHOWN, 620, 20)
	_head = words("", 28, GOLD)
	_about = words(" ", 16, GREY)
	_fill(0)
	ground(box(column([_head, list, _about])))


## The lines of the part that is shown. to = line for the cursor, below 0: where it is.
func _fill(to := -1) -> void:
	title = PARTS[part][0]
	_head.text = "< %s >" % title
	var rows := []
	for line: Array in _lines():
		rows.append([line[1], called(line[0], _by_pad), true])
	if part == PARTS.size() - 1:
		rows.append([SCREEN[0], SCREEN[1], true])
	list.fill(rows, to)
	_moved()


## What this part tells about: a button that only the keyboard has is left out for a controller.
func _lines() -> Array:
	return PARTS[part][1].filter(func(line: Array) -> bool: return line[0] != "behind" or not _by_pad)


## Tells what else is to be known of the line under the cursor.
func _moved() -> void:
	var lines := _lines()
	var line: Array = lines[list.at] if list.at < lines.size() else ["", "", SCREEN[2]]
	_about.text = line[2] if line[0] != "stick" or _by_pad else ""      # with keys one always runs
	if line[0] == "L2R2" and title == "Fighting" and PortSettings.now.stick:
		_about.text += " These turn the camera now, so hold %s as well." % called("held", _by_pad).get_slice(",", 0)
	if not _about.text:
		_about.text = " "                                # the plain page keeps its height
	if picture:
		picture.touched = true


## Changes the names when the player takes up another thing: keyboard, or a controller of another make.
func _process(delta: float) -> void:
	super(delta)
	if in_hand() != _hand:
		_hand = in_hand()
		_by_pad = PortPad.by_pad
		_fill()


## The next part, or the one before; round from the last to the first.
func _sideways(by: int) -> void:
	part = wrapi(part + by, 0, PARTS.size())
	noise(PAGE_COMES)
	_fill(0)


## L1 and R1 do the same.
func _turned(by: int) -> bool:
	_sideways(by)
	return true


## There is nothing to choose: yes closes the page like no.
func _chosen(_n: int) -> void:
	close(null)


## Yes leaves, so it sounds like it.
func _noise_of_yes() -> int:
	return BACK


## The page as the game would draw it.
func _picture() -> PortLook:
	return PortLookControls.new()
