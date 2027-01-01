class_name PortPage
extends CanvasLayer
## A page of the menus: one list has the cursor. Keyboard, controller and mouse; one page can lie over another, and only the topmost listens.
## Confirm: Enter, space, E, cross. Back: Escape, backspace, circle.

signal closed(answer: Variant)  # the page is gone; answer: what was chosen, null = nothing

static var GOLD := Color(1, 0.85, 0.45)      # captions
static var GREY := Color(1, 1, 1, 0.35)  # what cannot be chosen
static var INK := Color.WHITE  # usual letters
static var paper: Texture2D        # what the original's menus lie on (tools/export_screens.py); without it plain dark boxes
## key -> press
const KEYS := {KEY_UP: "up", KEY_W: "up", KEY_DOWN: "down", KEY_S: "down", KEY_LEFT: "left", KEY_A: "left", KEY_RIGHT: "right", KEY_D: "right", KEY_PAGEUP: "page up", KEY_PAGEDOWN: "page down", KEY_Q: "page up", KEY_G: "page down",
		KEY_ENTER: "yes", KEY_KP_ENTER: "yes", KEY_SPACE: "yes", KEY_E: "yes", KEY_ESCAPE: "no", KEY_BACKSPACE: "no", KEY_V: "square", KEY_C: "L1", KEY_TAB: "R1", KEY_X: "select", KEY_T: "triangle"}
const BUTTONS := {cross = "yes", circle = "no", L1 = "L1", R1 = "R1", L2 = "page up", R2 = "page down", square = "square", select = "select", triangle = "triangle"}  # button of the controller -> press
const CLOSING := ["L3", "start"]   # two more that only a sheet or a notice hears, which any button but R3 closes
const OVER := &"over_the_picture"  # group of all that lies over the game while that stands: pages, and what still slides out of them (ghost.gd asks)
const MOVE := 0  # noises of the menus: another line
const CHOOSE := 1  # chosen
const SORTED := 8  # the lines are in another order
const BACK := 2  # left
const PAGE_COMES := 0x0f  # a page of the field opens, or its list is ordered in another way (WidgetSound_Change)
const REFUSE := 3  # cannot be chosen
const LOUD := 0x70  # of 127
const GAME_GOES := 30.0            # rounds in which the game grows dark before the menu or the map (Program_ToMenu)
const COMES := 15.0                # and in which menu, settings and the game itself come out of the dark

static var _speaker: PortSound     # who makes the noises of the menus; the game's own while one runs
static var _owed := 0.0            # rounds the pages' own speaker has still to do
var small := false                 # lies over a part of the page below
var slides := true                 # slides out when it closes (look_goes.gd)
var above: PortPage                # the page over this one
var list: Rows                     # has the cursor
var picture: PortLook              # the page as the game draws it; without its data, or where there is none, the plain one stays
var again := false                  # the press that counts just now is one that is held and comes again
var _goes := false                 # it is on its way into the dark and will close there
var _is_dark := false              # it has come there
var _unseen: Control               # the plain page. Under the game's own picture nobody sees it, so it stays out of the tree and nothing of it is measured or laid out
var _unseen_at := 0                # its place among the children, if it is seen after all
var _over := false                 # it has answered and only waits to be cleared away
var _came := -1                    # picture in which it came up
static var _button_in := -1        # picture in which a button other than a direction went down last


## Lines one can choose from; more than fit are scrolled.
class Rows:
	extends VBoxContainer
	var texts: Array = []          # each [text, text at the right end, can be chosen]
	var at := 0  # line of the cursor
	var first := 0  # line at the top
	var shown := 8  # lines that fit
	var lit := true                # the cursor is seen
	var has_pages := true          # L2 and R2 turn it; not where the original's lines are simple neighbours without a list behind them (Menu_Update)
	var full_rolls := false        # as many lines as fit already count as a list that rolls: held, up and down stop at its ends (MenuWornList_FillMenu, MenuAbilityList_FillMenu)
	var ring := true               # up from the first line leads to the last and down from the last to the first; not in questions
	var version := 0               # grows with each change
	var _lines: Array[PanelContainer] = []  # labels, used again while scrolling; made when they are first seen: under the game's own picture of a page they never are
	var _wide := 300.0             # points
	var _size := 22                # of the letters
	var _due := false              # the lines have changed since they were written

	## lines: how many fit, wide: points, size: of the letters.
	func _init(lines := 8, wide := 300.0, size := 22) -> void:
		shown = lines
		_wide = wide
		_size = size
		add_theme_constant_override("separation", 2)

	## The labels, once.
	func _make() -> void:
		for i in shown:
			var line := PanelContainer.new()
			line.custom_minimum_size = Vector2(_wide, _size + 14)
			var row := HBoxContainer.new()
			for k in 2:
				var l := Label.new()
				l.add_theme_font_size_override("font_size", _size)
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL if k == 0 else Control.SIZE_SHRINK_END
				l.clip_text = k == 0
				row.add_child(l)
			line.add_child(row)
			add_child(line)
			_lines.append(line)

	## These lines from now on; to = line for the cursor, below 0: where it is.
	func fill(rows: Array, to := -1) -> void:
		texts = rows
		at = clampi(at if to < 0 else to, 0, maxi(rows.size() - 1, 0))
		draw_up()

	## Up or down; round_about: from the last to the first.
	func move(by: int, round_about := true) -> void:
		if texts:
			at = wrapi(at + by, 0, texts.size()) if round_about and ring else clampi(at + by, 0, texts.size() - 1)
			draw_up()

	## A page on (1) or back (-1): the lines move and the cursor stays at its height; on the last page it goes to the last line, and with a fresh
	## press from there to the first of all (List_PageDown, List_PageUp).
	func turn(by: int, fresh := true) -> void:
		var last := texts.size() - 1
		var furthest := maxi(texts.size() - shown, 0)    # line at the top of the last full page
		var end := last if by > 0 else 0
		if last < 0:
			return
		var to := clampi(first + by * shown, 0, furthest)
		if to != first:
			at += to - first
			first = to
		elif at != end:
			at = end
		elif fresh:
			at = last - end
			first = furthest - to
		draw_up()

	## Scrolls so that the cursor is seen and has the lines written.
	func draw_up() -> void:
		version += 1
		first = clampi(first, maxi(at - shown + 1, 0), at)
		first = mini(first, maxi(texts.size() - shown, 0))
		write_soon()

	## The labels are written at the end of this picture, when it is known whether anybody sees them.
	func write_soon() -> void:
		if not _due:
			_due = true
			_write_if_seen.call_deferred()

	## Writes what has changed, unless nothing of it is seen; then when it is.
	func _write_if_seen() -> void:
		if _due and is_visible_in_tree():
			_due = false
			if not _lines:
				_make()
			_write()

	## They have come to be seen.
	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED and _due:
			_write_if_seen.call_deferred()

	## The words and the bright line of the cursor.
	func _write() -> void:
		for i in shown:
			var n := first + i
			var line := _lines[i]
			line.modulate.a = 1.0 if n < texts.size() else 0.0
			if n >= texts.size():
				continue
			var row := line.get_child(0)
			for k in 2:
				var l := row.get_child(k) as Label
				l.text = str(texts[n][k])
				l.add_theme_color_override("font_color", PortPage.INK if texts[n][2] else PortPage.GREY)
			var style := StyleBoxFlat.new()
			style.set_content_margin_all(5)
			style.content_margin_left = 12
			style.content_margin_right = 12
			style.set_corner_radius_all(5)
			style.bg_color = Color(1, 1, 0.9, 0.35 if lit else 0.15) if PortPage.paper else Color(1, 0.85, 0.45, 0.28 if lit else 0.12)
			if n != at:
				style.bg_color.a = 0
			line.add_theme_stylebox_override("panel", style)

	## Which line lies there, -1 = none.
	func under(point: Vector2) -> int:
		for i in _lines.size():
			if first + i < texts.size() and _lines[i].get_global_rect().has_point(point):
				return first + i
		return -1


# ---- for the pages themselves to fill in

## Line _n was confirmed. Does nothing here.
func _chosen(_n: int) -> void:
	pass


## Line _n was confirmed but is dark: the noise for "not possible" has been heard. Does nothing here.
func _refused(_n: int) -> void:
	pass


## The cursor is at another line, or the lines are new. Does nothing here.
func _moved() -> void:
	pass


## Left (-1) and right (1). Does nothing here.
func _sideways(_by: int) -> void:
	pass


## L1 and R1: the next person, the other half. false = this page has none, then they do nothing (BoxList_Pressed, JobList_Pressed, WeaponBook_Pressed).
func _turned(_by: int) -> bool:
	return false


## Square: more about the line. false = there is nothing more.
func _square() -> bool:
	return false


## Select.
func _sorted() -> bool:
	return false


## Back: closes the page without an answer unless a page has something else to do.
func _left() -> void:
	close(null)


## Triangle closes the menu from any of its pages, but not out of the friends, the settings and the saved games (PauseMenu_Frame, PauseMenu_LockClose).
func _leave_menu() -> void:
	var menu := menu_to_leave()
	if menu:
		noise(BACK)
		menu.close(null)


## The menu that triangle closes from here, null = none.
func menu_to_leave() -> PortMenu:
	var p: PortPage = self
	while p.get_parent() is PortPage:
		if p is PortSettings or p is PortSavePage or p is PortFriendsPage:
			return null
		p = p.get_parent()
	return p as PortMenu


## The page as the game draws it, null = the plain one. The settings, and other pages of ours that ask for it, get a sheet with lines.
func _picture() -> PortLook:
	return PortLookLines.new() if self is PortSettings or get("framed") == true else null


# ----

## Once the page has put itself together, its picture comes over it. still = without coming in.
func dress(still := false) -> void:
	if picture:
		picture.free()
	picture = _picture() if PortLook.have() else null
	if not picture:
		if is_instance_valid(_unseen) and not _unseen.is_inside_tree():
			add_child(_unseen)
			move_child(_unseen, _unseen_at)
		return
	for c in get_children():
		if c is Control:
			c.visible = false
	add_child(picture)
	picture.open_on(self, still)


## The page has put itself together (whatever its own _ready does): now its picture.
func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE:
		add_to_group(OVER)
	elif what == NOTIFICATION_READY:
		dress()
	elif what == NOTIFICATION_PREDELETE and is_instance_valid(_unseen) and not _unseen.is_inside_tree():
		_unseen.free()

## A page the game has to grow dark for: until then the game is seen, the page rests, and no button counts. then(): it is dark. The map brightens by itself.
func come_up(then: Callable) -> void:
	if not PortVeil.wanted():
		then.call()
		return
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	PortVeil.dark(self, GAME_GOES, func() -> void:
		visible = true
		process_mode = Node.PROCESS_MODE_INHERIT
		then.call()
		if not self is PortMap:
			PortVeil.bright(self, COMES))


## Lets the page grow dark and then calls its close() again; for the pages that have the picture for themselves, see `_is_dark`.
func _grow_dark_first(answer: Variant, rounds: float) -> void:
	if not _goes:
		_goes = true
		PortVeil.dark(self, rounds, func() -> void:
			_is_dark = true
			close(answer))


## Ends the page; whoever opened it gets the answer, once: what is pressed in the same picture is too late.
func close(answer: Variant) -> void:
	if _over:
		return
	_over = true
	var below := get_parent() as PortPage
	if not below or not below._beside(self):             # else that one lets it slide out
		PortLookGoes.begin(self)
	closed.emit(answer)
	queue_free()


## Another page over this one; then(answer) when it is closed.
func over(page: PortPage, then := Callable()) -> void:
	above = page
	page.layer = layer + 1
	add_child(page)
	visible = page is PortQuestion or page.small and page.picture and picture      # a whole page covers this one
	if picture:
		picture.touched = true
	if picture and not visible:
		picture.let_go()
	if not page.small and _beside(page):
		page.picture.take_over(picture)
	page.closed.connect(func(answer: Variant) -> void:
		above = null
		visible = true
		if picture:
			picture.touched = true
		if then.is_valid():
			then.call(answer)
		if not above and _beside(page):
			picture.take_over(page.picture, not page.small and not self is PortMenu))      # the menu is made anew and comes in by itself (PauseMenu_FillList)


## Are both pages of the pause menu, side by side on the same ground? Then what one has and the other has not slides out and in. The settings, the friends and the saved games have the picture for themselves in the original.
func _beside(page: PortPage) -> bool:
	return picture is PortLookMenu and page.picture is PortLookMenu and not page.picture is PortLookLines


## One press, by its name; also for tests. A page without a list (the pause) has nothing that could be moved or chosen: only going back and what it does itself count there.
func act(what: String) -> void:
	if above:
		above.act(what)
		return
	if not list and what in ["up", "down", "page up", "page down", "yes"]:
		return
	if picture:
		picture.touched = true
	var of := list
	var before := list.at if list else 0
	var back := _noise_of_no()
	var steps := what in PortPad.WAYS or what in ["page up", "page down"]      # only these have the noise of another line; a page that is filled anew has its own (Menu_Update, WidgetSound_Change)
	match what:
		"up", "down": list.move(-1 if what == "up" else 1, not again or list.texts.size() < list.shown + int(not list.full_rolls))      # held, a list longer than its page stops at the end (List_ScrollDown)
		"L1", "R1": _turned(-1 if what == "L1" else 1)
		"square", "select":
			if _square() if what == "square" else _sorted():
				noise(CHOOSE if what == "square" else SORTED)
		"page up", "page down":
			if list.has_pages:
				list.turn(-1 if what == "page up" else 1, not again)
		"left": _sideways(-1)
		"right": _sideways(1)
		"no": _left()
		"triangle": _leave_menu()
		"yes":
			if list.texts and list.texts[list.at][2]:
				noise(_noise_of_yes())
				_chosen(list.at)
			else:                                          # an empty list keeps one line that cannot be chosen (BoxList_Pressed 0039a490, MenuItemList_Pressed 00406720)
				noise(REFUSE)
				if list.texts:
					_refused(list.at)
	if what == "no":
		noise(back)
	if list and list == of and list.at != before:
		if steps:
			noise(MOVE)
		_moved()


## Noise of circle.
func _noise_of_no() -> int:
	return BACK


## Noise of choosing the line under the cursor.
func _noise_of_yes() -> int:
	return CHOOSE


## Does this button not count now? While the hand is on its way, or the list rolls on, only triangle does (Menu_Update, PauseMenu_Frame). The mouse, which the original has not, always does.
func _deaf_to(what: String) -> bool:
	return picture != null and what != "triangle" and (picture.travels() or picture.slides(what))


## A direction newly pressed as a key. It counts at the end of what was pressed in this picture, and not at all if another button went down in it (Menu_ReadPad).
func _turn_to(what: String, picture_now: int) -> void:
	if not above and not _over and _button_in != picture_now and not _deaf_to(what):
		_press(what, false)


## One press; held = it is down since before and only comes again.
func _press(what: String, held: bool) -> void:
	again = held
	act(what)
	again = false


## The four noises of every menu, out of the set that is always there; below 0 = none (WindowSound_Move and the ones beside it).
func noise(n: int) -> void:
	if n < 0:
		return
	if not is_instance_valid(_speaker) and PortLook.data and is_inside_tree():
		_speaker = PortSound.new()
		get_tree().root.add_child(_speaker)
		_speaker.open(PortLook.data, PortLook.mods)
		_speaker.set_meta("alone", true)
	if is_instance_valid(_speaker) and _speaker.is_inside_tree():
		_speaker.noise(0, n, LOUD, 0)


## From now on the game's own voice makes the noises.
static func speak_by(sound: PortSound) -> void:
	if is_instance_valid(_speaker) and _speaker.has_meta("alone"):
		_speaker.queue_free()
	_speaker = sound


## The height of the bright line, for what lies beside it.
func line_height() -> float:
	return picture.bar.at.y - 15 if picture else 0.0


## Keys, buttons and mouse become presses for act(). Nothing goes on to the game below. What Windows repeats of a held key counts nothing: _process has the clock of the original.
## The original reads its pad once in a picture. So a page that has just come or has just answered takes nothing more in this picture.
func _input(e: InputEvent) -> void:
	if above:
		return
	var now := Engine.get_process_frames()
	if (_over or _came == now) and not e is InputEventMouseMotion:
		get_viewport().set_input_as_handled()
	elif e is InputEventKey:
		get_viewport().set_input_as_handled()
		if not e.pressed or e.echo:
			return
		var what: String = KEYS.get(e.physical_keycode, "")
		if what in PortPad.WAYS:
			_turn_to.call_deferred(what, now)
		elif what:
			_button_in = now
			if not _deaf_to(what):
				act(what)
		elif PortPad.pressed(e) in CLOSING:
			_button_in = now
			act(PortPad.pressed(e))
	elif e is InputEventJoypadButton or e is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
		var b := PortPad.pressed(e)
		if BUTTONS.has(b) or b in CLOSING:
			_button_in = now
			if not _deaf_to(BUTTONS.get(b, b)):
				act(BUTTONS.get(b, b))
	elif e is InputEventMouseMotion and list:
		var n := _under(e.position)
		if n >= 0:
			_point_at(n)
	elif e is InputEventMouseButton and e.pressed:
		get_viewport().set_input_as_handled()
		var sign_of := picture.sign_under(e.position) if picture else ""
		if e.button_index == MOUSE_BUTTON_LEFT and sign_of:
			act(sign_of)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			var n := _under(e.position) if list else 0
			if n >= 0:                                   # a page without lines: a click anywhere
				if list:
					_point_at(n)                         # keys may have moved the cursor away from under the mouse
				act("yes")
		elif e.button_index == MOUSE_BUTTON_MIDDLE:
			act("square")
		elif e.button_index == MOUSE_BUTTON_RIGHT:
			act("no")
		elif e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			act("up" if e.button_index == MOUSE_BUTTON_WHEEL_UP else "down")


## The mouse is on line n, or was clicked there: the cursor goes there without a noise, also to a pale line.
func _point_at(n: int) -> void:
	if n != list.at:
		list.at = n
		list.draw_up()
		_moved()


## Which line of the list lies there, -1 = none.
func _under(point: Vector2) -> int:
	return picture.under(point) if picture else list.under(point)


## The page comes up.
func _enter_tree() -> void:
	_came = Engine.get_process_frames()
	if not get_parent() is PortPage:
		PortPad.hold_way()                               # held since before: it is no press for this page
	PortPad.forget_way()                                 # nor is one that was tapped for the page below


## Directions, L2 and R2 that are held come again after a while (Pad_Read).
func _process(delta: float) -> void:
	if not above and is_instance_valid(_speaker) and _speaker.has_meta("alone"):
		_owed = minf(_owed + delta * 60, 6)                # its rounds are 1/60 s, not pictures: counted by them a noise was cut off at 144 Hz
		while _owed >= 1:
			_owed -= 1
			_speaker.step(0)
	if above:                                            # the topmost page counts for all
		return
	var way := PortPad.came_again(delta)
	var what: String = BUTTONS.get(way[0], way[0])
	if what and not _over and _button_in != Engine.get_process_frames() and not _deaf_to(what):
		_press(what, way[1])


# ---- what pages are put together from

## The original's paper, ink and letters from now on, if their pictures are there. A mod may replace them.
static func look(data: String, mods: Mods) -> void:
	PortLook.data = data
	PortLook.mods = mods
	PortLetters.use(data, mods)
	var key := "paper_1f_2c_2"
	var path := data.path_join("flat/%s.png" % key)
	if paper or not FileAccess.file_exists(path):
		return
	paper = ImageTexture.create_from_image(Image.load_from_file(mods.texture_path(key, path) if mods else path))
	INK = Color(0.12, 0.09, 0.05)
	GOLD = Color(0.3, 0.07, 0.01)
	GREY = Color(0.12, 0.09, 0.05, 0.5)


## A frame of paper round something, or a plain dark one. dark: how solid the plain one is.
static func box(inside: Control, dark := 0.86) -> PanelContainer:
	var p := PanelContainer.new()
	if paper:
		var sheet := StyleBoxTexture.new()
		sheet.texture = paper
		sheet.set_texture_margin_all(14)
		sheet.set_content_margin_all(20)
		p.add_theme_stylebox_override("panel", sheet)
		p.add_child(inside)
		return p
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.09, dark)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(16)
	p.add_theme_stylebox_override("panel", style)
	p.add_child(inside)
	return p


## A label. White stands for the usual ink.
static func words(text: String, size := 20, colour := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", INK if colour == Color.WHITE else colour)
	return l


## These one below the other, gap points apart.
static func column(of: Array, gap := 10) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", gap)
	for x: Control in of:
		c.add_child(x)
	return c


## Everything of the page on a dark ground, in the middle.
func ground(inside: Control, dark := 0.6) -> void:
	var back := ColorRect.new()
	back.color = Color(0, 0, 0, dark)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	if paper and dark >= 0.6:                            # a whole page lies on paper, a question lets it be seen
		back.color = Color(0.42, 0.36, 0.2)
		var sheet := TextureRect.new()
		var inner := AtlasTexture.new()
		inner.atlas = paper
		inner.region = Rect2(24, 24, 208, 208)
		sheet.texture = inner
		sheet.stretch_mode = TextureRect.STRETCH_SCALE
		sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sheet.modulate = Color(0.85, 0.83, 0.8)
		sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
		sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(sheet)
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_child(inside)
	if not PortLook.have():
		add_child(middle)
		return
	if is_instance_valid(_unseen):                       # the menu that puts itself together again
		_unseen.queue_free()
	_unseen = middle
	_unseen_at = get_child_count()


## The game's own texts for the menus (tools/export_menu.py); without them the plain English ones here.
static var _texts := {}
static var _texts_of := ""         # the folder they are from


## Entry n of a group of texts ("captions", "things", "abilities", "rooms", "save"); plain is said when it is not there.
static func said(data: String, group: String, n: Variant, plain := "") -> String:
	if not _texts or _texts_of != data:
		_texts_of = data
		var path := data.path_join("scripts/menu.json")
		var all: Variant = PortKnown.take(path) if FileAccess.file_exists(path) else null
		_texts = all if all is Dictionary else {none = {}}
	var of: Variant = _texts.get(group)
	if of is Array:
		var i := int(n) if n is int or n is float or str(n).is_valid_int() else -1
		return of[i] if i >= 0 and i < of.size() and of[i] else plain
	return of.get(str(n), plain) if of is Dictionary else plain
