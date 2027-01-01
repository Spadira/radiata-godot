extends SceneTree
## Every page by keys, by a controller and by the mouse alone:  -s port/controls_check.gd
## Each page opens, each of its lines can be reached and each page can be left; and the names on the page "Controls" (controls.gd) are pressed one by one and have to do what stands beside them.
## The events are real ones, through Input, as a player's are. Nothing is saved; the settings lie in a file of their own.

const PAD := 7                     # number of a controller that is not there
const HERB := 823  # heals one
const LETTER := 893  # must be taken
const WHERE := 0x142               # room of the fight
const FOE := 1020  # creature
const DEVICES := ["keys", "pad", "mouse"]
const WAYS := {up = JOY_BUTTON_DPAD_UP, down = JOY_BUTTON_DPAD_DOWN, left = JOY_BUTTON_DPAD_LEFT, right = JOY_BUTTON_DPAD_RIGHT}
const DEEP := 3                    # so many pages over one another are looked at
const FEW := 14                    # so many lines of one list are chosen; all are reached

var wrong := 0  # how many tests failed
var right := 0  # and how many did not
var data := ""  # folder of the converted data
var field: PortField  # the game that runs
var device := ""                   # which of DEVICES is in hand
var strays := 0                    # clicks on a line that did not have the cursor
var seen := {}                     # kind of page -> devices it was looked at with
var mouse := Vector2.ZERO  # where it is


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test; only what is wrong is printed.
func ok(good: bool, what: String) -> void:
	if good:
		right += 1
		return
	wrong += 1
	print("WRONG  %s: %s" % [device, what])


## An event as if it came from the player.
func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## A key goes down (on) or up.
func _key(k: Key, on: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.pressed = on
	_send(e)


## A button of the controller goes down (on) or up.
func _button(b: JoyButton, on: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = on
	e.device = PAD
	_send(e)


## A stick or trigger of the controller is pushed to x.
func _axis(a: JoyAxis, x: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = x
	e.device = PAD
	_send(e)


## A button of the original's names on the controller, down or up.
func _pad(b: String, on: bool) -> void:
	if PortPad.TRIGGERS.has(b):
		_axis(PortPad.TRIGGERS[b], float(on))
	else:
		_button(PortPad.BUTTONS[b][0], on)


## The mouse goes there.
func _point(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = root.get_final_transform() * at
	e.global_position = e.position
	e.relative = at - mouse
	mouse = at
	_send(e)


## A click where the mouse is.
func _click(b: MouseButton) -> void:
	for on: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = b
		e.pressed = on
		e.position = root.get_final_transform() * mouse
		e.global_position = e.position
		_send(e)


## So many pictures.
func _wait(n := 1) -> void:
	for i in n:
		await process_frame


## Buttons count once the hand is there and what slides in stands (page.gd _deaf_to); the mouse always does.
func _ready_for(what: String) -> void:
	for i in 200:
		var p := _top()
		if device == "mouse" or not p or not p._deaf_to(what):
			return
		await _wait()
	ok(false, "%s takes no %s, however long one waits" % [(_top().get_script() as Script).get_global_name(), what])


## One press by its name in page.gd, with the thing in hand. false = the mouse has nothing for it.
func _tap(what: String) -> bool:
	await _ready_for(what)
	match device:
		"keys":
			var k: Key = PortPage.KEYS.find_key(what)
			_key(k, true)
			await _wait()
			_key(k, false)
		"pad":
			var b: String = what if WAYS.has(what) else PortPage.BUTTONS.find_key(what)
			_pad(b, true)
			await _wait()
			_pad(b, false)
		"mouse":
			match what:
				"yes": _click(MOUSE_BUTTON_LEFT)
				"no": _click(MOUSE_BUTTON_RIGHT)
				"up": _click(MOUSE_BUTTON_WHEEL_UP)
				"down": _click(MOUSE_BUTTON_WHEEL_DOWN)
				"square": _click(MOUSE_BUTTON_MIDDLE)
				_:
					var look := _top().picture
					var t: Variant = null
					for s: PortFlat.Thing in look.signs if look else {}:
						if look.signs[s][1] == what and s in look.things:
							t = s
					if not t:
						return false
					var p: PortFlat.Piece = t.part(look.signs[t][0])
					_point(_place(look, look._under_it([t, look.signs[t][0]]) + p.size * p.scale / 2))
					_click(MOUSE_BUTTON_LEFT)
	await _wait()
	return true


## A place of the game's picture on the screen.
func _place(look: PortLook, at: Vector2) -> Vector2:
	return at * look.unit() + look.size / 2


## The page that listens, null = none.
func _top() -> PortPage:
	var p := field.page
	while p and p.above:
		p = p.above
	return p


## The cursor goes to line n of the page by the thing in hand. false = it never gets there.
func _to(p: PortPage, n: int) -> bool:
	if device != "mouse" and p is PortLinksPage and p.list.texts.size() == 4 and p.list.texts[0][0] == PortLinksPage.WAYS[0]:      # a cross, no list
		await _tap((PortLinksPage.WAYS[n] as String).to_lower())
		return p.list.at == n
	if device != "mouse":
		for i in p.list.texts.size() + 1:
			if p.list.at == n:
				return true
			await _tap("down")
		for i in p.list.texts.size():                      # a list that is no ring
			if p.list.at == n:
				break
			await _tap("up")
		return p.list.at == n
	for i in 2 * p.list.texts.size() + 2:
		var at := await _line_at_rest(p, n)
		if at != Vector2.INF:
			_point(at)
			await _wait()
			return p.list.at == n
		await _tap("down")
	return false


## The middle of line n on the screen, INF = it is not seen.
func _line(p: PortPage, n: int) -> Vector2:
	if p is PortTitle:
		return (p as PortTitle).stage._line_at(n) + Vector2(20, 0)
	if not p.picture:
		var k := n - p.list.first
		return p.list._lines[k].get_global_rect().get_center() if k >= 0 and k < p.list.shown else Vector2.INF
	if not p.picture.spots.has(n):
		return Vector2.INF
	var on: Array = p.picture.spots[n]
	var q := (on[0] as PortFlat.Thing).part(on[1])
	return _place(p.picture, p.picture._under_it(on) + Vector2(q.size.x * absf(q.scale.x) / 2, q.size.y * absf(q.scale.y) - 17))


## The same once the line stands still: pages and questions slide in, and a click takes what lies under it then. It has to stand for 0.1 s of real time, because without a screen many pictures pass between two rounds. A second at most.
func _line_at_rest(p: PortPage, n: int) -> Vector2:
	var at := _line(p, n)
	var since := Time.get_ticks_msec()
	while Time.get_ticks_msec() - since < 1000:
		await create_timer(0.1).timeout
		if not is_instance_valid(p) or not p.list or n >= p.list.texts.size():
			return Vector2.INF
		var now := _line(p, n)
		if now.is_equal_approx(at):
			break
		at = now
	return at


## Every line of the list that has the cursor now is reached.
func _reach(p: PortPage, called: String) -> void:
	var missing := []
	for n in p.list.texts.size():
		if not await _to(p, n):
			missing.append(n)
	ok(missing.is_empty(), "%s: lines that cannot be reached: %s of %d" % [called, missing, p.list.texts.size()])


## Kind of a page, for the lines of the result.
func _kind(p: PortPage) -> String:
	return p.get_script().get_global_name()


## Looks at a page that is open: reaches its lines, chooses them, goes back from each, and leaves the page at the end. No question is answered.
func _visit(p: PortPage, depth := 1) -> void:
	var called := _kind(p)
	if not seen.has(called):
		seen[called] = {}
	seen[called][device] = true
	await _wait(4)
	if p.list and p.list.texts:
		await _reach(p, called)
		var list := p.list
		var many := 0
		for n in list.texts.size():
			if depth >= DEEP or p is PortQuestion or p is PortSavePage or many >= FEW:
				break
			if p is PortSettings and n != PortSettings.lines().size():      # nothing is changed there
				continue
			if not is_instance_valid(p) or p.is_queued_for_deletion():
				return
			if not is_instance_valid(list):                 # the menu makes itself anew
				list = p.list
			if n >= list.texts.size() or not list.texts[n][2] or not await _to(p, n):
				continue
			many += 1
			var stale := device == "mouse" and await _leave_behind(p, n)
			var texts := list.texts
			await _tap("yes")
			if stale and is_instance_valid(p) and is_instance_valid(list) and p.list == list and list.texts == texts:      # other lines: the page is a step further, with a cursor of its own
				strays += 1
				ok(list.at == n, "%s: a click on line %d took line %d" % [called, n, list.at])
			if not is_instance_valid(p) or p.is_queued_for_deletion():
				return                                       # choosing has closed it
			if p.above:
				await _visit(p.above, depth + 1)
			elif p.list != list:
				await _reach(p, called + ", second list")
				await _tap("no")
				ok(p.list == list, called + ": back from its second list")
			elif p is PortLinksPage or p is PortFriendsPage or p is PortComboPage or p is PortCompanionPage:
				await _tap("no")                             # one step back inside the page
			if not is_instance_valid(p) or p.is_queued_for_deletion():
				return
	await _leave(p, called)


## The cursor goes one line on, as by a key, while the mouse stays on line n. false = that scrolls the list or there is only one line, and nothing was done.
func _leave_behind(p: PortPage, n: int) -> bool:
	var there := (n + 1) % p.list.texts.size()
	if there == n or p.list.texts.size() > p.list.shown:
		return false
	var spot := _line(p, n)
	p.list.at = there
	p.list.draw_up()
	p._moved()
	await _wait()
	if is_instance_valid(p) and p.list.at == there and _line(p, n).is_equal_approx(spot):
		return true
	await _to(p, n)
	return false


## Back, until the page is gone; five steps inside a page at most.
func _leave(p: PortPage, called: String) -> void:
	for i in 5:
		if not is_instance_valid(p) or p.is_queued_for_deletion():
			break
		if p is PortMakeRoomPage:                             # it has no way back: somebody has to go
			await _to(p, 1)
			await _tap("yes")
			await _wait(4)
			await _to(p.above, 0)
			await _tap("yes")
			continue
		if p is PortSwapPage and p.above is PortNote:         # something has to be taken: it is given a place of his own things first (GotSwap_MayLeave)
			await _tap("yes")
			await _wait(2)
			var swap := p as PortSwapPage
			await _to(p, swap.won.find_custom(func(e: Array) -> bool: return not swap.may_go(e[0])))
			await _tap("yes")
			await _to(p, swap.bag.texts.find_custom(func(l: Array) -> bool: return l[2]))
			await _tap("yes")
			await _wait(2)
			ok(swap.may_leave() and swap.list == swap.things, called + ": after changing places he may go")
			await _tap("no")
			await _tap("no")
			await _wait(2)
		if p is PortSwapPage and p.above is PortQuestion:     # it leaves only by "End?"
			await _to(p.above, 0)
			await _tap("yes")
			await _wait(2)
			continue
		await _tap("no")
		await _wait(2)
		if is_instance_valid(p) and (p is PortFriendsPicture or p is PortSavePage):     # it comes and goes slowly
			await create_timer(0.8).timeout
	ok(not is_instance_valid(p) or p.is_queued_for_deletion(), called + ": cannot be left")
	await _wait(2)


## Opens a page over the game that nobody else has opened, and looks at it.
func _open(p: PortPage) -> void:
	field._show_page(p)
	await _visit(p)
	if field.page:
		field.page.close(null)
	field.page = null
	await _wait(2)


## Special presses: other person, important things, other order, details, sorting, tens.
func _extras() -> void:
	var items := PortItemsPage.open(field)
	field._show_page(items)
	await _wait(40)
	ok(await _tap("R1") and items.tab == 4, "Items: the important things")
	ok(await _tap("L1") and items.tab == 0, "Items: and back")
	if device == "mouse":
		_point(_place(items.picture, items.picture._under_it([(items.picture as PortLookItems)._tabs[2], 2]) + Vector2(12, 12)))
		_click(MOUSE_BUTTON_LEFT)
		await _wait(2)
		ok(items.tab == 2, "Items: a click on a tab")
	else:
		await _tap("left")
		await _reach(items, "Items: tabs")
		await _tap("right")
		ok(items.list == items.things, "Items: right leads back to the things")
		var was := items.tab
		await _tap("right")
		ok(items.tab == was, "Items: right among the things does nothing")
	var before: Array = field.state.things[1].keys()
	ok(await _tap("select") and field.state.things[1].size() == before.size(), "Items: Select")
	items.close(null)
	field.page = null
	await _wait(2)
	var status := PortStatusPage.open(field)
	field._show_page(status)
	await _wait(40)
	ok(await _tap("R1") and status.which == 1, "Status: the next person")
	ok(await _tap("L1") and status.which == 0, "Status: and back")
	await _to(status, 2)                                 # the first thing
	await _tap("square")
	ok(status.above is PortBigPage, "Status: details")
	await _tap("no")
	ok(status.above == null, "Status: details left")
	status.close(null)
	field.page = null
	await _wait(2)
	var friends := PortFriendsPage.open(field)
	field._show_page(friends)
	await _wait(40)
	ok(await _tap("R1") and not friends._by_group, "Friends: the other order")
	friends.close(null)
	field.page = null
	await _wait(2)
	var many := PortHowMany.ask("", 25)
	field._show_page(many)
	await _wait(4)
	await _tap("down")
	await _tap("up")
	ok(many.now == 1, "how many: from 25 on to 1, it is %d" % many.now)
	if device == "mouse":
		await _tap("square")
	else:
		await _tap("left")
	await _tap("up")
	ok(many.now == 11, "how many: tens, it is %d" % many.now)
	var got := []
	many.closed.connect(func(n: int) -> void: got.append(n))
	await _tap("yes")
	ok(got == [11], "how many: yes")
	field.page = null
	await _wait(2)


## The title: its lines are reached, and the settings open and close. Nothing goes on or begins.
func _title() -> void:
	var t := PortTitle.open(root, data, field.mods)
	var game := field
	field = PortField.new()                              # only to hold the page that listens
	field.page = t
	await _wait(10)
	if t.stage:
		await _reach(t, "PortTitle")
	await _to(t, 3)
	await _tap("yes")
	ok(t.above is PortSettings, "PortTitle: the settings open")
	await _tap("no")
	ok(t.above == null, "PortTitle: and close")
	seen.get_or_add("PortTitle", {})[device] = true
	field.free()
	field = game
	t.queue_free()
	await _wait(3)


## All pages with one device.
func _pages() -> void:
	var s := field.state
	var menu := PortMenu.open(field)
	field._show_page(menu)
	await _visit(menu)
	field.page = null
	await _wait(2)
	await _extras()
	await _open(PortLinksPage.open(field))
	await _open(PortBoxPage.open(field, 6, PortGoods.PHONOGRAPH, 1))
	field.open_map()
	await _wait(10)
	ok(field.page is PortMap, "the map opens")
	await create_timer(0.8).timeout
	await _tap("no")
	await create_timer(0.8).timeout
	ok(field.page == null, "the map is left")
	await _open(PortWhomPage.open(field, HERB))
	await _open(PortAbilityPage.open(field))
	await _open(PortVoltyPage.open(field, 1))
	await _open(PortCommandsPage.open(field))
	await _open(PortComboPage.open(field))
	for which: String in ["circle", "select"]:
		await _open(PortCompanionPage.open(field, 2, which))
	await _open(PortForgePage.at_smith(field, PortForge.SMITHS[0]))
	await _open(PortShopPage.open(field, PortGoods.BUY, 113, 1))
	await _open(PortShopPage.open(field, PortGoods.SELL, 1, 113))
	await _open(PortMakeRoomPage.open(field, 47))
	await _open(PortSwapPage.with(field, [[HERB, 3], [578, 1]]))
	await _open(PortSwapPage.with(field, [[578, 1], [LETTER, 1]]))
	for n in [1, 2, 3]:                                  # three jobs he has heard of
		s.set_flag(PortJobPage.STATE + 2 * (n - 1), 1, 1)
	await _open(PortJobPage.open(field))
	await _open(PortSavePage.to_save(field))
	await _open(PortReadPage.open("A book", ["one", "two", "three"]))
	await _open(PortBigPage.open("A thing", "words"))
	if device != "mouse":
		await _open(PortFriendsPicture.new())
	s.party = [[2, 0], [8, 0], [47, 0]]


# ---- the names on the page "Controls"

## The keys a name of controls.gd stands for, by the words on the page: "E or Enter" -> two keys.
func _keys_of(words: String) -> Array:
	var out := []
	for w in words.replace(", held", "").replace(" or ", ",").replace(" and ", ",").replace("arrow keys", "Up,Left,Down,Right").replace("Arrow keys", "Up,Left,Down,Right").replace("W A S D", "W,A,S,D").replace("I J K L", "I,J,K,L").split(","):
		var k := OS.find_keycode_from_string(w.strip_edges())
		ok(k != KEY_NONE, "'%s' is the name of a key" % w)
		out.append(k)
	return out


## Presses one name of the list, looks after two rounds whether it did what it should, and lets go. how: true = it works.
func _works(name_of: String, what: String, how: Callable, clean := Callable()) -> void:
	for by_pad: bool in [false, true]:
		device = "pad" if by_pad else "keys"
		if by_pad and name_of == "behind":               # only a key has it, and the page does not name it for a controller
			continue
		var all := _presses(name_of, by_pad)
		for one: Array in all:
			for c: Callable in one:
				c.call(true)
			await physics_frame
			await _wait()
			ok(how.call(), "%s: '%s' does not do it: %s" % [what, PortControls.called(name_of, by_pad), one.map(func(c: Callable) -> Variant: return c.get_bound_arguments())])
			for c: Callable in one:
				c.call(false)
			await _wait()
			if clean.is_valid():
				await clean.call()


## What has to go down for a name: a list of ways, each a list of callables that take true (down) and false (up).
func _presses(name_of: String, by_pad: bool) -> Array:
	var key := func(k: Key) -> Callable: return func(on: bool, _k: int) -> void: _key(k, on)
	if not by_pad:
		var keys := _keys_of(PortControls.KEYBOARD[name_of] if name_of != "link" else "X")
		var single := keys.map(func(k: Key) -> Array: return [(key.call(k) as Callable).bind(k)])
		return [single.map(func(x: Array) -> Callable: return x[0])] if " and " in PortControls.KEYBOARD[name_of] else single
	var pad := func(b: String) -> Callable: return (func(on: bool, n: String) -> void: _pad(n, on)).bind(b)
	match name_of:
		"stick": return [[(func(on: bool, _n: String) -> void: _axis(JOY_AXIS_LEFT_Y, -float(on))).bind("left stick")], [pad.call("up")]]
		"look": return [[(func(on: bool, _n: String) -> void: _axis(JOY_AXIS_RIGHT_X, float(on))).bind("right stick")]]
		"link", "all_dirs": return WAYS.keys().map(func(b: String) -> Array: return [pad.call(b)])
		"L2R2": return [[pad.call("L2")], [pad.call("R2")]]
		"LR": return [[pad.call("L1")], [pad.call("R1")]]
		"yes": return [[pad.call("cross")]]
		"no": return [[pad.call("circle")]]
		"held": return [[pad.call("select")]]
		"square + cross": return [[pad.call("square"), pad.call("cross")]]
	return [[pad.call(name_of)]]


## Is the button of the original's names held just now?
func _down(b: String) -> Callable:
	return func() -> bool: return PortPad.down(b)


## Closes whatever a press has opened.
func _shut() -> void:
	if field.page:
		field.page.close(null)
	field.page = null
	await _wait(2)
	for i in 3:
		await physics_frame
	PortPad._asleep.clear()


## Every line of "Walking", in a room without a fight. The rounds of the game stand still, so that a press can be seen.
func _walking() -> void:
	var tests := {stick = func() -> bool:
				PortPad._read = -1
				return PortPad.stick().length() > 0.9,
			circle = func() -> bool: return field._talk, cross = func() -> bool: return field._kick, triangle = func() -> bool: return field.page is PortMenu,
			R1 = func() -> bool: return field.page is PortMap, L1 = _down("L1"), R3 = func() -> bool: return PortTurbo.on, start = func() -> bool: return field.page is PortPause}
	await _all("Walking", 0, tests)


## Every line of a part of the list has its test, and passes it.
func _all(part: String, n: int, tests: Dictionary) -> void:
	for line: Array in PortControls.PARTS[n][1]:
		device = ""
		ok(tests.has(line[0]), "%s: no test for '%s'" % [part, line[1]])
		if tests.has(line[0]):
			await _works(line[0], "%s, %s" % [part, line[1]], tests[line[0]], func() -> void:
				field._talk = false
				field._kick = false
				PortTurbo.turn(false)
				if field.fight:
					field.fight.strike = false
					field.fight.hold = false
					field.fight.camera.wait = 0
					field.fight.played.asks_help = 0
					if field.link_choice:
						field.link_choice.up = 0
				await _shut())


## Every line of "Fighting".
func _fighting() -> void:
	var f := field.fight
	var tests := {stick = func() -> bool:
				PortPad._read = -1
				return PortPad.stick().length() > 0.9,
			link = func() -> bool: return field.link_choice.up > 0, circle = func() -> bool: return f.strike, cross = _down("cross"), square = _down("square"),
			R1 = func() -> bool: return f.hold,
			L2R2 = func() -> bool: return PortPad.down("L2") or PortPad.down("R2"), look = func() -> bool: return PortPad.second().length() > 0.9,
			behind = func() -> bool: return f.camera.wait == PortFightCamera.AFTER_HAND, L3 = func() -> bool: return f.played.asks_help > 0, held = _down("select"),
			R3 = func() -> bool: return PortTurbo.on, L1 = func() -> bool: return field.page is PortFightMenu, triangle = func() -> bool: return field.page is PortMenu}
	tests["square + cross"] = func() -> bool: return PortPad.down("square") and PortPad.down("cross")
	await _all("Fighting", 1, tests)


## Notes the presses that reach a page.
class Listens:
	extends PortPage
	var heard := []  # their names

	## Only notes.
	func act(what: String) -> void:
		heard.append(what)


## Every line of "Menus".
func _menus() -> void:
	var p := Listens.new()
	p.list = PortPage.Rows.new(1)
	field._show_page(p)
	await _wait(2)                                       # what goes down in the picture it comes up in is not meant for it
	var hears := func(what: Array) -> Callable: return func() -> bool:
		var good := p.heard.size() > 0 and p.heard.all(func(h: String) -> bool: return h in what)
		p.heard.clear()
		return good
	var tests := {all_dirs = hears.call(["up", "down", "left", "right"]), yes = hears.call(["yes"]), no = hears.call(["no"]), square = hears.call(["square"]), LR = hears.call(["L1", "R1"]), L2R2 = hears.call(["page up", "page down"]), select = hears.call(["select"])}
	for line: Array in PortControls.PARTS[2][1]:
		device = ""
		ok(tests.has(line[0]), "Menus: no test for '%s'" % line[1])
		if tests.has(line[0]):
			await _works(line[0], "Menus, %s" % line[1], tests[line[0]])
	await _shut()


## A fight in the room beside; nobody acts by himself. false = it did not begin.
func _begin_fight() -> bool:
	field.people.days.back = field.people.room
	field.people.days.fight = {room = WHERE, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	for i in 2:
		field.people.days.against(FOE, i, PackedInt64Array([160 + i, 20, 1]))
	field.people.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
		field._physics_process(1 / 60.0)
	if not field.fight:
		return false
	for f in field.fight.fighters:
		(f.actor as PortFighter).brain = null
	for i in 300:
		field._physics_process(1 / 60.0)
		if i > 20 and PortFightMenu.may_open(field) and PortFightPause.may_open(field):
			break
	var flags: Variant = field.state.flags               # links are locked from a new game to the lesson about them, by two flags that are both set
	var lock := [flags[PortLinkChoice.LOCK], flags[PortLinkChoice.LOCK + 1]]
	flags[PortLinkChoice.LOCK] = 1
	flags[PortLinkChoice.LOCK + 1] = 1
	ok(not field.link_choice.may_open(), "links stay locked before the lesson")
	flags[PortLinkChoice.LOCK] = 0
	flags[PortLinkChoice.LOCK + 1] = 0
	ok(field.link_choice.may_open(), "links are open after the lesson (the lock was %s)" % [lock])
	return true


## The menu in a fight with each device: every line of its first page, one step in, and back out.
func _fight_menu() -> void:
	for d: String in DEVICES:
		device = d
		var m := PortFightMenu.open(field)
		field._show_page(m)
		await _wait(10)
		await _reach(m, "menu in a fight")
		await _to(m, 0)
		await _tap("yes")
		await _wait(4)
		ok(m.step != PortFightMenu.TO_WHOM, "menu in a fight: a person leads to the commands")
		await _reach(m, "menu in a fight, commands")
		await _tap("no")
		ok(is_instance_valid(m) and m.step == PortFightMenu.TO_WHOM, "menu in a fight: back")
		await _leave(m, "menu in a fight")
		await _shut()


## The small signs of buttons: another controller of Sony's sees the game's own everywhere, Xbox and keyboard see ours in every place where the game has one; the names follow a change of controllers.
func _signs() -> void:
	var pad := PortPad.by_pad
	var ours := Image.load_from_file(PortButtonSigns.path())
	var places := {"menu": [0x204, 0x206, 0x2aa, 0x2ae, 0x2c4, 0x32, 0x38, 0x46, 0x4c, 0x122, 0x13a], "screens": [0xa0, 0x184, 0x18a, 0x18c]}
	for hand: String in ["dualsense", "ps4 controller", "xbox", "keys"]:
		PortPad.by_pad = hand != "keys"
		PortControls.named = hand
		var bad := []
		for pack: String in places:
			var flat := PortFlat.open(data, pack)
			for build: int in places[pack]:
				var t := flat.make(build)
				var given := 0
				for p in t.pieces:
					var own := PortButtonSigns.instead(PortControls.in_hand(), flat._names.get(str(p.place), pack), p.kind, p.cut, p.size)
					if own:
						given += 1
						ok(Rect2(Vector2.ZERO, ours.get_size()).encloses(Rect2(own[0], Vector2.ONE * 32)) and ours.get_region(Rect2i(own[0], Vector2i(32, 32))).get_used_rect().size.x > 15, "%s %x: the sign for %s is empty" % [pack, build, hand])
				var upright := build in [0x2aa, 0x2ae, 0x2c4]      # the direction buttons: only the keyboard has others
				if (given > 0) != (hand == "keys" or hand == "xbox" and not upright):
					bad.append("%s %x" % [pack, build])
			flat.free()
		ok(not bad, "signs for %s are not as they should be: %s" % [hand, bad])
		for n: int in PortButtonSigns.COVERS:            # the word on the cover of the book, and nothing else of the picture
			var was := Image.load_from_file(data.path_join("flat/friend_%d.png" % n))
			var now := PortButtonSigns.cover(ImageTexture.create_from_image(was), PortControls.in_hand()).get_image()
			var mine: bool = PortButtonSigns.GONE.has(hand)
			ok((was.get_data() != now.get_data()) == mine, "cover %d for %s" % [n, hand])
			if mine:
				for all: Image in [was, now]:
					all.rotate_90(COUNTERCLOCKWISE)
					all.fill_rect(Rect2i(PortButtonSigns.CLOSES, PortButtonSigns.GONE[hand]), Color.BLACK)
				ok(was.get_data() == now.get_data(), "cover %d for %s: more than the word has changed" % [n, hand])
	PortPad.by_pad = true
	PortControls.named = "xbox"
	var page := PortControls.new()
	field._show_page(page)
	await _wait(3)
	var before := str(page.list.texts)
	PortControls.named = "dualsense"
	await _wait(3)
	ok(str(page.list.texts) != before, "from one controller to another: the names stay")
	await _shut()
	await _wait(3)
	PortControls.named = ""
	PortPad.by_pad = pad


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS      # without a screen the window has 64 x 64 points
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.content_scale_size = Vector2i(1280, 720)
	await _wait()
	PortPad.made_up = [PAD]
	PortSettings.kept_in = "user://controls_settings.json"      # SELECT held in a fight writes one
	PortSave.folder = "user://controls_check"
	PortSave.cards = "user://no_card"
	PortPad.begin()
	PortTurbo.turn(false)
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_meta("pages", true)
	field.set_physics_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		OS.kill(OS.get_process_id())
	field.hand_out()
	await _wait(5)
	for i in 300:                                        # the room gets bright by itself; in the dark no page opens
		if field.people.dark <= 0:
			break
		field._physics_process(1 / 60.0)
	var s := field.state
	s.flags[0] = 0
	s.flags[0x63] = 0
	s.vars[PortMap.HERE] = 2005
	s.party = [[2, 0], [8, 0], [47, 0]]
	for n in [HERB, 829, 837, 838]:
		PortBag.add(s, data, 1, n, 3)
	for n in [0x13f, 0x144]:                              # the pages of commands and links are there
		s.flags[n] = 1
	for n in range(1, 11):
		s.flags[PortLinks.KNOWN + n] = 1
	for n in range(1, 0x1f):
		s.flags[PortCommandsPage.KNOWN + n] = 1
	for who in range(1, PortRecords.PEOPLE):
		if PortRecords.value(s, data, who, 0x14):
			PortRecords.set_value(s, data, who, 0x48, 1)
	print("picture %s" % root.get_visible_rect().size)
	for d: String in DEVICES:
		device = d
		await _pages()
		await _title()
	device = ""
	await _signs()
	await _walking()
	await _menus()
	if await _begin_fight():
		if PortFightMenu.COMMANDS:
			s.flags[PortFightMenu.COMMANDS] = 1
		await _fighting()
		await _fight_menu()
	else:
		ok(false, "no fight")
	for k: String in seen:
		print("  %s: %s" % [k, ", ".join(seen[k].keys())])
	ok(strays > 20, "only %d clicks on lines without the cursor" % strays)
	print("  clicks on lines without the cursor: %d" % strays)
	print("controls_check: %d right, %d WRONG" % [right, wrong])
	OS.kill(OS.get_process_id())
