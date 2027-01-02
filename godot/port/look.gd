class_name PortLook
extends PortFlat
## What a page of the menus looks like in the game: moving pictures of its own packs, in the places the disc gives them (docs/widgets.md and menu.md of the decomp).
## The page keeps its list and its rules; this only draws what the page says, again after every change.
## A moving picture has three numbers in a row: n how it is built, n + 2 how it comes in and rests, n + 4 how it leaves.

const DIGITS := [Vector2(0, 0x81), Vector2(0xc8, 0x81), Vector2(0x14, 0x1f), 0x24, 1]      # thin ones of picture 23
const GROUND := 680                # how broad the ground is
const DIGITS_OF := {menu = 0xb, save = 0x12, screens = 0x29}      # the place where a pack keeps picture 23
const HAND := 2  # number of the pointing hand
const BAR := 4                     # the bright line under what is chosen
const PRESSED_BY := {0x204: "L1", 0x206: "R1"}      # the small signs of these buttons
const FLASH := {menu = 0x1f4, save = 8, screens = 0x16a, fight = 8}  # the light that runs over it, for each pack
const KNOB := {menu = 0x168, save = 0x3c, screens = 0x154}  # the knob beside long lists
const KNOB_UP := 0                 # movements of the knob, counted from the number in KNOB: a small climber
const KNOB_DOWN := 2
const KNOB_RESTS := 4
const KNOB_AWAY := -42.0           # hidden: its width and 10 more to the left (ScrollBar_Build)
const KNOB_COMES := 4.0            # columns a round to there and back
const DARK := 0x80282828           # what cannot be chosen
const BLACK := 0x80000000          # a few letters are quite black: the goods of a shop, "Use" and "Discard" (ShopList_WriteLine, MenuItemUse_Write)
const BETTER := 0x80050f69  # a value that would rise
const WORSE := 0x80500a00  # and one that would sink
const REACHED := 0x80006480        # marks of a level, and when it is the highest
const MOST := 0x80053264  # of the highest level
const NOTE_WIDE := 265.0           # columns that have room on the grey note with an explanation
const LINE := 0x1c                 # lines from line to line of an explanation
const HELP := [0x15e, 0x160, 300]  # the line of help: runs, goes, after so many rounds without a button (PauseMenu_HelpDelay)
const TRAVEL := 6                  # rounds the hand needs to the next line

## How a moving picture is built -> the movement with which it goes when its page closes or another takes its place (method 2 of the widgets, "_Leave" in the functions of the decomp). The volty attacks go with the movement of
## what is worn, as in the original. What is not in here goes at once.
const LEAVES := {0xa: 0x1fe, 0x32: 0x36, 0x46: 0x4a, 0x56: 0x5a, 0x68: 0x72, 0x6a: 0x72, 0x6c: 0x72, 0x6e: 0x72, 0x84: 0x66, 0x86: 0x82, 0x8c: 0x90, 0xaa: 0xae, 0xb4: 0xb8, 0xbe: 0xc2, 0xc8: 0xcc, 0xd2: 0xae, 0xfc: 0x102, 0x110: 0x114, 0x122: 0x126,
		0x1c2: 0x1c6, 0x1cc: 0x1d0, 0x1ea: 0x1ee, 0x1f6: 0x1fa, 0x200: 0x11a, 0x202: 0x11e, 0x212: 0x216, 0x22c: 0x230, 0x232: 0x236, 0x238: 0x23c,
		0x242: 0x240, 0x244: 0x240, 0x246: 0x240, 0x248: 0x240, 0x24a: 0x240, 0x24c: 0x240, 0x24e: 0x240, 0x250: 0x240, 0x252: 0x240, 0x254: 0x240}      # line-ups of the links (MenuLinkFormation_Leave)
## Parts that come in anew when what they show has changed: pack -> how the thing is built -> its parts (bit 7 in the lists of parts Widget_Build gets).
const FRESH := {
	menu = {0x84: [3], 0x86: [1, 2], 0xaa: [5, 6, 7, 8, 9, 0xa, 0xb, 0xc], 0xbe: [0xd, 0xe, 0xf, 0x10, 0x11], 0xc8: [3], 0xfc: [9, 0xa, 0xd, 0x15], 0x110: [2], 0x19a: [2], 0x1a6: [2], 0x1cc: [3, 4],
		0x200: [2, 5, 7, 9, 0xa, 0xb, 0xe, 0x13, 0x14, 0x15, 0x16, 0x1a], 0x26e: [2], 0x2be: [2, 3], 0x2c4: [4, 5, 6, 7, 0xb]},
	screens = {0x1e: [3], 0x52: [3], 0x8c: [9, 0xa, 0xb, 0xc, 0xe], 0x96: [3, 5, 6, 8], 0xfe: [3, 5, 7, 0xa, 0xb, 0x12, 0x18, 0x19, 0x1a, 0x1b], 0x136: [4], 0x1c8: [3], 0x1ce: [3], 0x1d4: [3]},
	fight = {0xbe: [2]},
}
const FRESH_FROM := 0.0            # how solid they are at first
const FRESH_GROWS := 9 / 128.0     # more in each round (FadeNew_Construct, Fade_Step)
const GROWN := {0xd2: [0xd8, 0xda], 0x122: [0x128, 0x12a]}      # boxes that grow over the page Status when they are opened, and shrink again (MenuVolty_Pressed, MenuStatusCommands_Pressed)

static var data := ""  # folder of the converted data
static var mods: Mods  # pictures that replace the game's
static var _looked_in := ""         # the folder in which they were found
static var _icons := {}  # thing -> [tile, palette]

var page: PortPage  # what it draws
var touched := true  # has to be drawn again
var still := false                 # everything stands as if it had been there before
var spots := {}                    # line of the list -> [moving picture, number of its part the hand points at]; a third entry = without the bright line
var signs := {}                    # what a click of the mouse can press: moving picture -> [number of its part, press]
var hand: Thing  # points at the line
var bar: Thing  # lies under it
var knob: Thing  # null = the list fits
var _packs := {}  # pack -> its movements, for pages that borrow from another one
var _waiting := {}                 # moving picture -> the movement that begins when the one it runs is over
var _showed := {}                  # parts of FRESH -> what they showed in the round before
var _along := {}                   # small signs -> [the thing they stand at, its part]
var _seen := -1                    # version of the list that is drawn
var no_streak := false             # the original draws none behind the hand of this page
var _on: Array = []                # what the hand points at
var _hand_from := Vector2.ZERO  # where it set out
var _hand_left := 0                # rounds until it is there
var _hand_time := TRAVEL           # rounds this way takes
var _hand_starts := false          # it begins to move in the next round: the order comes after the hand has had its step
var _hand_steps := false           # a round passes, it is not only drawn anew
var _lent := Vector2.INF           # where the hand of the page above is: from there it comes back
var _came_out := false            # it has been drawn before
var _hand_to := Vector2.INF        # where it goes, INF = not looked yet
var _ground: Thing  # the paper everything lies on
var _outer: Thing                  # more of it at both ends, for a picture broader than that covers
var _beside: Array = []            # what the knob stands at: moving picture, its part, first and last line, chosen entry, number of the last entry, its list has the buttons
var _climbs := 0.0                 # where the knob is, lines below its highest place
var _climb_speed := 0.0            # lines a round on the way to the chosen entry
var _climb_runs := KNOB_RESTS      # which of its movements it is in: KNOB_UP, KNOB_DOWN, KNOB_RESTS
var _climb_steps := false          # it makes one step of that movement in this round, else it holds still
var no_knob := false               # the page has no use for it now: the list fits, or something lies over it
var _tucked := KNOB_AWAY           # how far left of its place it is, columns; KNOB_AWAY = hidden, 0 = out
var _rolls := {}                   # long lists -> where their lines stand: {how, texts, first = entry in the uppermost line, goal = the one that will be there, comes = entry of the line that comes in, -1 = nothing moves}
var _rest := 0.0  # rounds that have not been stepped yet
var _idle := 0                     # rounds without a button
var _help: Thing  # the line of help, null = away


## Were the pictures of the menus exported? Without them the pages stay plain.
static func have() -> bool:
	if data and data == _looked_in:                      # each page asks several times
		return true
	var all: bool = data and FileAccess.file_exists(data.path_join("flat/menu.json")) and FileAccess.file_exists(data.path_join("flat/save.json")) and FileAccess.file_exists(data.path_join("flat/screens.json"))
	_looked_in = data if all else ""
	return all


# ---- for the single looks to fill in

## Puts the moving pictures of the page in place, once.
func _build() -> void:
	pass


## Writes what the page says into them, after each change; fills `spots`.
func _paint() -> void:
	pass


## Which pack the page belongs to.
func _own() -> String:
	return "menu"


# ----

## Puts the look over this page. at_once: without sliding in.
func open_on(of: PortPage, at_once := false) -> void:
	page = of
	still = at_once
	read(data, _own(), mods)
	if not _icons:
		var path := data.path_join("flat/icons.json")
		_icons = PortKnown.json(path) if FileAccess.file_exists(path) else {none = []}
	_build()
	_go_along()
	hand = put(HAND, -1)
	streak = PortHandTrail.new()
	for p in hand.pieces:
		streak_order = maxi(streak_order, p.order + 1)
	bar = put(BAR, -1)
	paint()
	still = false


## Draws anew: texts, places of the hand, the knob. Any press ends the line of help.
func paint() -> void:
	_idle = 0
	if _help:
		leave(_help, HELP[1])
		_help = null
	touched = false
	_seen = page.list.version if page.list else 0
	spots.clear()
	_paint()
	_look_for_new()
	_go_along()
	_point()
	queue_redraw()


## Its rounds run in its own _process, right before the picture.
func _draw_soon() -> void:
	queue_redraw()


## Steps the pictures in rounds of 1/60 s, at most six at once after a slow picture.
func _process(delta: float) -> void:
	if touched or page.list and page.list.version != _seen:
		paint()
	_rest = minf(_rest + delta * 60, 6)
	while _rest >= 1:
		_rest -= 1
		step()
	show_between(_rest)


## One round of everything that moves. After five seconds without a button the menu tells the buttons.
func step() -> void:
	_climb()
	var holds := {}
	if knob and not _climb_steps:
		holds = knob.runs
		knob.runs = {}
	super.step()
	if holds:
		knob.runs = holds
	_climb_steps = false
	for t: Thing in _rolls:
		if _rolls[t].comes >= 0 and not (t in things and t.moves(0)):
			_roll_over(t)
	_begin_waiting()
	_freshen()
	_idle += 1
	if _idle == HELP[2] and self is PortLookMenu and page.get("field") and not page.above and _pack == "menu":
		_help = put(HELP[0], HELP[0])
		say(_help.part(4), _buttons())
	_lend()
	_hand_steps = true
	_carry()
	if _hand_steps:                                      # nothing to point at any more: its time runs all the same (Menu_Update)
		_pass_way()
	_trail()
	_go_along()


## One round of the dark streak behind the hand (HandTrail_Update).
func _trail() -> void:
	if not hand.pieces_shown or no_streak:
		streak.end()
		return
	var many := streak.places.size()
	streak.step(hand.at + hand.place + Vector2(outwards(hand.side), 0))
	if maxi(many, streak.places.size()) > 1:
		queue_redraw()


## The original's words (PauseMenu_ShowHelp 0040f670, text 1b) with the names of the buttons in the player's hand; its own signs are those of one controller.
func _buttons() -> String:
	var out := PackedStringArray()
	for b: Array in [["yes", "Confirm"], ["no", "Cancel"], ["triangle", "Close Menu"], ["square", "Details"]]:
		if b[0] == "triangle" and not page.menu_to_leave():
			continue
		out.append("%s: %s" % [PortControls.called(b[0], PortPad.by_pad).get_slice(",", 0).get_slice(" or ", 0), b[1]])
	return "     ".join(out)


## The parts of a thing that come in anew.
func _fresh_parts(t: Thing) -> Array:
	return FRESH.get(t._flat._pack, {}).get(t.built, [])


## What shows something else than before begins to come in, but not the first time (FadeNew_SetValue).
func _look_for_new() -> void:
	for t in things:
		for n: int in _fresh_parts(t):
			var p := t.part(n)
			var now := [p.text, p.number.duplicate(), p.picture, p.cut]
			if _showed.has(p) and _showed[p] != now and not still:
				p.fresh = FRESH_FROM
			_showed[p] = now


## One round of coming in; it waits until the thing itself has come to rest (FadeNew_Step).
func _freshen() -> void:
	for t in things:
		if not t.runs and not _waiting.has(t):
			for n: int in _fresh_parts(t):
				var p := t.part(n)
				p.fresh = minf(p.fresh + FRESH_GROWS, 1)


## A small sign that stands where a part of another thing is.
func follow(t: Thing, other: Thing, part: int) -> void:
	_along[t] = [other, part]
	t.side = other.side


## What stands at something else follows it.
func _go_along() -> void:
	_broaden()
	_carry_knob()
	for t: Thing in _along:
		t.at = (_along[t][0] as Thing).part(_along[t][1]).at + (_along[t][0] as Thing).at


## n = how it is built, run = what follows (-1 nothing); the pack if not the page's own.
func put(n: int, run := -2, pack := "") -> Thing:
	var from: PortFlat = self
	if pack and pack != _pack:
		if not _packs.has(pack):
			_packs[pack] = PortFlat.open(data, pack, mods)
			_packs[pack].visible = false
			add_child(_packs[pack])
		from = _packs[pack]
	var t := Thing.new(from, n)
	things.append(t)
	if PRESSED_BY.has(n) and from._pack == "menu":
		signs[t] = [2, PRESSED_BY[n]]
	if run != -1:
		t.came = n + 2 if run == -2 else run
		play(t, t.came)
	return t


## Another page of the pause menu has made room for this one, or this one for it: what only the other had goes here with its last movement (LEAVES). comes: this page is back, so what the other did not have comes in anew.
func take_over(from: PortLook, comes := false) -> void:
	var here := things.map(func(t: Thing) -> int: return t.built)
	var there := from.things.map(func(t: Thing) -> int: return t.built)
	for t in from.things.duplicate() as Array[Thing]:
		if LEAVES.has(t.built) and not t.built in here and t.pieces_shown and not t.leaves and t._flat._pack == _pack:
			var u := t.twin(self)
			things.append(u)
			leave(u, LEAVES[t.built])
	if not comes:
		return
	for t in things.duplicate() as Array[Thing]:
		if t.leaves or t.came < 0 or not LEAVES.has(t.built):
			continue
		if not t.built in there:
			t.begin(t.built, 0)                          # movements count from where a thing is: first back to its place at the beginning
			play(t, t.came)
		elif GROWN.has(t.built):
			play(t, GROWN[t.built][0])
			play(t, GROWN[t.built][1])
	touched = true


## A page covers this one while something still slides out here: that is gone at once, or it would go on when this page is seen again.
func let_go() -> void:
	for t in things.duplicate() as Array[Thing]:
		if t.leaves:
			leave(t)


## The ground is made for a picture four to three. On a broader one each half lies there once more, mirrored, at the outer side, and the light of the hour reaches to the edges.
func broad(t: Thing) -> void:
	_ground = t
	var more := put(0x12, -1, "menu")
	for i in 2:
		var p := more.part(1 + i)
		p.at.x += [-1, 1][i] * (GROUND / 2.0 - 9)        # over the dark rim of the sheet
		p.order -= 1
		p.cut.y += 2
		p.size.y -= 2
		p.scale.y *= -1
		more.part(3 + i).show(false)
	_outer = put(0x12, -1, "menu")
	for i in 2:
		var p := _outer.part(1 + i)
		p.at.x += [-1, 1][i] * (GROUND - 18)
		p.order -= 2
		p.cut.y += 2
		p.size.y -= 2
		_outer.part(3 + i).show(false)


## The ground of the menu without the light of the hour, as broad as the picture: behind the page for saving and the question for a finished game.
func bare_ground() -> void:
	var behind := put(0x12, 0x12, "menu")
	for i in 2:
		behind.part(3 + i).show(false)
	broad(behind)


## Black behind the whole page, for pictures that end where a screen of 16:9 does (map, book of friends): on a broader one the game would be seen beside them.
func black_behind() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color.BLACK
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.show_behind_parent = true
	add_child(r)
	return r


## Stretches the ground when the picture is broader than it.
func _broaden() -> void:
	if _ground:
		var by := maxf(1, size.x / unit().x / GROUND)
		for i in 2:
			_ground.part(3 + i).at.x = [-339, -2][i] * by
			_ground.part(3 + i).scale.x = [5.44, -5.44][i] * by
			_outer.part(1 + i).show(by > 1.9)


## "Use" and "Discard" stay beside the list while it is chosen for whom and how many.
func use_or_not() -> void:
	var t := put(0x56, 0x58)
	t.finish()
	for i in 2:
		say(t.part(3 + 2 * i), caption(21 + i))
		t.part(4 + 2 * i).show(false)


## Movement `run` instead of what runs; once: without beginning again.
func play(t: Thing, run: int, once := false) -> void:
	_waiting.erase(t)
	t.finish()                                           # many go on from where the one before has ended
	t.runs.clear()
	t.begin(run, 0, 0 if once else -1)
	if still:
		t.finish()


## Movement `run` as soon as what runs in the first place is over, for instance the sliding in (Widget_Animate with its third number 1). A later one takes the place of one that still waits.
func then(t: Thing, run: int) -> void:
	_waiting[t] = run
	if still:
		_begin_waiting()


## Begins what was waiting for a movement that is over.
func _begin_waiting() -> void:
	for t: Thing in _waiting.keys():
		if not t.runs.has(0):
			t.begin(_waiting[t], 0)
			_waiting.erase(t)


## The thing goes with its last movement.
func away(t: Thing, run: int) -> void:
	if t:
		_rolls.erase(t)
		signs.erase(t)                                   # nothing of it can be clicked any more (MenuItemList_Leave)
		leave(t, run)


# ---- what stands in a part

## Text into a part. tone: colour as the game writes it, 0 = the part's own; side: 0 left, 1 middle, 2 right; gap: from line to line.
func say(p: Piece, text: String, tone := 0, side := 0, gap := 0.0) -> void:
	p.text = text
	p.side = side
	p.gap = gap
	p.tint = Thing.tone(tone) if tone else Color(0, 0, 0, 0)


## Broken into lines no wider than so many columns.
func broken(p: Piece, text: String, columns: float) -> String:
	var out := ""
	var line := ""
	for word in text.split(" ", false):
		var longer := word if not line else line + " " + word
		if line and wide(longer, p.scale.x) > columns:
			out += line + "\n"
			line = word
		else:
			line = longer
	return out + line


## The same for a text that has lines already: only those that are too wide are broken. The original's own texts fit, ours may not.
func fitting(p: Piece, text: String, columns := NOTE_WIDE) -> String:
	return "\n".join(Array(text.split("\n")).map(func(l: String) -> String: return broken(p, l, columns).strip_edges(false, true) if wide(l, p.scale.x) > columns else l))


## Sets which digits a part uses, and their colour.
func _digits_in(t: Thing, p: Piece, tone: int) -> void:
	p.digit = DIGITS
	p.place = DIGITS_OF[t._flat._pack]
	p.tint = Thing.tone(tone) if tone else Color(0, 0, 0, 0)


## value below 0 = nothing.
func count(t: Thing, part: int, value: int, many: int, tone := 0) -> void:
	var p := t.part(part)
	p.number = PortFlat.digits(value, many) if value >= 0 else []
	_digits_in(t, p, tone)


## Two numbers with a stroke between them, such as HP.
func pair(t: Thing, part: int, a: int, b: int, many: int, tone := 0) -> void:
	var p := t.part(part)
	p.number = PortFlat.digits(a, many) + [10] + PortFlat.digits(b, many)
	_digits_in(t, p, tone)


## The small picture of thing n; hidden when it has none.
func thing_icon(p: Piece, n: int) -> void:
	var how: Array = _icons.get(str(n), []) if n else []
	if how:
		icon(p, int(how[0]), int(how[1]))
	else:
		p.show(false)


## The clothes somebody has on in his small portrait: those noted of him (PartPicture_SetPerson with clothes 0).
func clothes_of(who: int) -> int:
	var field := page.get("field") as PortField
	var one := field.people._one(who) if field else null
	return maxi(one.clothes, 1) if one else 1


## The small portrait of somebody in these clothes, fitted to its frame.
func portrait(p: Piece, who: int, clothes := 1) -> void:
	p.picture = face(who, maxi(clothes, 1)) if who else null
	p.cut = Vector2.ONE
	p.size = Vector2(62, 62)
	p.scale = Vector2(64, 64) / 62
	p.show(p.picture != null)


## Five marks for a level, from this part on.
func level(t: Thing, part: int, reached: int, hide := false) -> void:
	for i in 5:
		var p := t.part(part + i)
		if not p.has_meta("tone"):
			p.set_meta("tone", p.colours[0])
		var c: Color = Thing.tone(MOST if reached == 5 else REACHED) if i < reached else p.get_meta("tone")
		p.colour(Color(c, p.colours[0].a))
		p.show(not hide)


## Line n of the captions of the menus, or the plain English word.
static func caption(n: int, plain := "") -> String:
	return PortPage.said(data, "captions", n, plain)


# ---- the hand, the bright line and the knob beside a list

## The hand of the sheet of fights has parts for the price of a command (look_fight.gd); elsewhere only the hand itself, its last part, is seen.
func hand_without_price() -> void:
	for n in 5:
		hand.part(1 + n).show(n == 4)


## Where the part is that the hand points at.
func _under_it(on: Array) -> Vector2:
	var t: Thing = on[0]
	return t.part(on[1]).at + t.at + t.place + Vector2(outwards(t.side), 0)


## The hand stands at the left end of the part, 5 above its lower edge; the bright line lies over the part.
func _point() -> void:
	var on: Array = spots.get(page.list.at, []) if page.list else []
	var new := on != _on
	hand.pieces_shown = not on.is_empty() and (not page.above or page.above is PortNote)
	bar.pieces_shown = not on.is_empty() and on.size() < 3
	var from := _comes_from()
	if on and (new or from != Vector2.INF):
		_set_out(from if from != Vector2.INF else hand.at if _on else Vector2.INF)
		bar.runs.clear()
		if FLASH.has(_pack) and not still:
			bar.begin(FLASH[_pack], 0, 0)
	_on = on
	_carry()


## Is the hand on its way, or does a list roll on? Then no button counts (Menu_Update 0031eca0).
func travels() -> bool:
	return _hand_left > 0 or page.list and page.list.version != _seen or _rolls.values().any(func(r: Dictionary) -> bool: return r.comes >= 0)


## Does this button not count because the list still slides in or changes? Most lists ask that before they look at their buttons (MenuItemList_Pressed, SaveList_Pressed ..); up and down belong to the hand.
func slides(what: String) -> bool:
	return not what in ["up", "down"] and _on and _waits_with(what) and _on[0] in things and (_on[0] as Thing).moves()


## Whether the list of this page does so with this button.
func _waits_with(_what: String) -> bool:
	return false


## All pages of one window share a menu and its hand: it comes from where the page below or above has left it (Widget_FindFocus). INF = it does not come from elsewhere.
func _comes_from() -> Vector2:
	if page.above:
		return Vector2.INF
	var from := _lent
	_lent = Vector2.INF
	var below := page.get_parent() as PortPage
	if not _came_out and below and below.picture and below.picture._pack == _pack and below.picture.hand:
		var other := below.picture
		from = other._lent if other._lent != Vector2.INF else other.hand.at if other.hand.pieces_shown else Vector2.INF
	_came_out = true
	return from


## Keeps where the hand of the page above is.
func _lend() -> void:
	var over := page.above.picture if page and page.above else null        # the picture of the menu in a fight outlives its page
	if over and over._pack == _pack and over.hand and over.hand.pieces_shown:
		_lent = over.hand.at


## The hand sets out from there, INF = it is simply at its new place.
func _set_out(from: Vector2) -> void:
	_hand_from = from
	_hand_time = TRAVEL
	_hand_left = TRAVEL if from != Vector2.INF and not still else 0
	_hand_starts = _hand_left > 0
	_hand_to = Vector2.INF


## A round of the hand on its way to this place, soft at both ends (Menu_GoTo: a curve that stands still at its two keys).
## If the place itself has moved, the way begins anew from where the hand is, with the time that is left (Menu_Update).
func _travel(to: Vector2) -> void:
	if _hand_to != Vector2.INF and to != _hand_to and _hand_left > 0:
		_hand_from = hand.at
		_hand_time = _hand_left
	_hand_to = to
	if _hand_steps:
		_pass_way()
	hand.at = _hand_from.lerp(to, smoothstep(0, 1, 1 - _hand_left / float(_hand_time))).floor() if _hand_left > 0 else to.floor()


## One round less of the hand's way.
func _pass_way() -> void:
	if not _hand_starts:
		_hand_left = maxi(_hand_left - 1, 0)
	_hand_starts = false
	_hand_steps = false


## The hand at the line, and the bright line over the part.
func _carry() -> void:
	if not _on:
		return
	var p: Piece = (_on[0] as Thing).part(_on[1])
	var at := _under_it(_on)
	var to := at + Vector2(0, p.size.y * p.scale.y - 5)
	_travel(to)
	hand.part(1).at = Vector2.ZERO
	lay_bar(bar, _on)


## Lays a bright line over a part. on: moving picture, number of its part.
func lay_bar(line: Thing, on: Array) -> void:
	var p: Piece = (on[0] as Thing).part(on[1])
	var b := line.part(1)
	b.at = Vector2.ZERO
	line.at = _under_it(on)
	b.scale.x = p.size.x * p.scale.x / maxf(b.size.x, 1)
	b.order = p.order - 1
	b.show()


## Which entry each line of a long list has now, -1 = none; one line more than are shown: the last is the one that comes in while the list moves on by one (List_ScrollDown, List_ScrollUp).
## Until that movement is over the others keep what they had, then all are written anew (List_AfterMove). how: its movements down, up, and the one that puts all lines back in their places; empty = the lines change at once.
## Buttons wait for it (travels); the wheel of the mouse cuts it short.
func rolled(t: Thing, rows: PortPage.Rows, how: Array) -> Array[int]:
	var r: Dictionary = _rolls.get(t, {})
	if not r or not is_same(r.texts, rows.texts):
		if r and r.comes >= 0:
			_roll_over(t)
		r = {how = how, texts = rows.texts, first = rows.first, goal = rows.first, comes = -1}
		_rolls[t] = r
	elif rows.first != r.goal:
		if r.comes >= 0:
			_roll_over(t)
		var by: int = rows.first - r.goal
		r.goal = rows.first
		if absi(by) == 1 and how and not still:
			r.comes = rows.first + rows.shown - 1 if by > 0 else rows.first
			play(t, how[0] if by > 0 else how[1])
		else:
			r.first = r.goal
	var out: Array[int] = []
	for i in rows.shown + 1:
		var k: int = r.first + i if i < rows.shown else r.comes
		out.append(k if k < rows.texts.size() else -1)
	return out


## The lines have moved on by one: they stand in their places again, and have to be written.
func _roll_over(t: Thing) -> void:
	var r: Dictionary = _rolls[t]
	r.comes = -1
	r.first = r.goal
	play(t, r.how[2])
	touched = true


## Lines of a list: text parts from here on, one for each line shown and one that is seen while the list moves (see rolled). Returns how many there are.
func lines(t: Thing, texts: int, under_from: int, rows: PortPage.Rows, how := []) -> int:
	var n := 0
	var now := rolled(t, rows, how)
	if how:
		say(t.part(texts + rows.shown), str(rows.texts[now[-1]][0]) if now[-1] >= 0 else "", 0 if now[-1] >= 0 and rows.texts[now[-1]][2] else DARK)
	for i in rows.shown:
		var k := now[i]
		var there_is := k >= 0
		say(t.part(texts + i), str(rows.texts[k][0]) if there_is else "", 0 if there_is and rows.texts[k][2] else DARK)
		if there_is:
			n += 1
		if rows == page.list and rows.first + i < rows.texts.size():
			spots[rows.first + i] = [t, under_from + i]
	return n


## The knob beside a list: beside this part, from the first line down to the last. at: chosen entry of `many`; listens: the list has the buttons, otherwise the knob hides.
## It is drawn at once when it was hidden, else it climbs there (ScrollBar_Set, ScrollBar_MoveTo).
func scroll(t: Thing, beside: int, first: int, last: int, at: int, many: int, listens := true) -> void:
	if many < 1:
		# ScrollBar_Set resets the previous selection and speed, even between tabs.
		_beside.clear()
		_climb_speed = 0.0
		_climb_steps = false
		_tucked = KNOB_AWAY
		if knob:
			knob.pieces_shown = false
		return
	if not knob:
		knob = put(KNOB[t._flat._pack] + KNOB_RESTS, -1, t._flat._pack)
	knob.side = t.side
	var before: int = _beside[4] if _beside else -1
	var goal := _goal() if _beside else 0.0
	_beside = [t, beside, first, last, at, many - 1, listens]
	if still:
		_tucked = 0.0 if listens else KNOB_AWAY
	if still or _tucked == KNOB_AWAY:
		_climbs = _goal()
	elif at != before or _goal() != goal:                # also when the list is longer or shorter than before
		_climb_speed = maxf(_climb_speed, absf(_goal() - _climbs) / 10)
		_climb_steps = true
	knob.pieces_shown = _tucked != KNOB_AWAY and not no_knob


## How far below its highest place the knob belongs, in lines.
func _goal() -> float:
	var t: Thing = _beside[0]
	return float(_beside[4]) / maxi(_beside[5], 1) * (t.part(_beside[3]).at.y - t.part(_beside[2]).at.y + 1)


## One round of the knob: out of the paper when its list has come in and has the buttons, else back; up or down to the chosen entry, with one step of the climber for each new entry.
## It sits down at the first and the last entry only (ScrollBar_Move).
func _climb() -> void:
	if not knob or not _beside:
		return
	var out := 0.0 if _beside[6] else KNOB_AWAY
	if _tucked > out or not (_beside[0] as Thing).runs.has(0):
		_tucked = move_toward(_tucked, out, KNOB_COMES)
	knob.pieces_shown = _tucked != KNOB_AWAY and not no_knob
	var goal := _goal()
	if _climbs != goal:
		_climb_as(KNOB_DOWN if _climbs < goal else KNOB_UP)
		_climbs = move_toward(_climbs, goal, _climb_speed)
		if _climbs == goal:
			_climb_speed = 0.0
	elif _beside[4] in [0, _beside[5]]:
		_climb_as(KNOB_RESTS)
		_climb_steps = true


## Another movement of the knob, unless it is in it already (ScrollBar_Play).
func _climb_as(which: int) -> void:
	if _climb_runs != which:
		_climb_runs = which
		knob.runs.clear()
		knob.begin(KNOB[(_beside[0] as Thing)._flat._pack] + which, 0)


## Puts the knob beside the list, at the height it has climbed to.
func _carry_knob() -> void:
	if not _beside:
		return
	var t: Thing = _beside[0]
	var p := t.part(_beside[1])
	var top := t.part(_beside[2])
	knob.part(2).at = Vector2(int(p.at.x + p.size.x * p.scale.x - 10 + _tucked), int(top.at.y - int(top.size.y * top.scale.y / 4) + _climbs))
	knob.part(2).order = p.order + 2


## The press of the sign that lies under the mouse, "" = none.
func sign_under(point: Vector2) -> String:
	var at := from_middle(point)
	for t: Thing in signs:
		var p := t.part(signs[t][0])
		if t in things and t.pieces_shown and not p.bits & HIDDEN and Rect2(_under_it([t, signs[t][0]]), p.size * p.scale.abs()).has_point(at):
			return signs[t][1]
	return ""


## Which line lies under the mouse, -1 = none. A line counts as 34 high.
func under(point: Vector2) -> int:
	var at := from_middle(point)
	for i: int in spots:
		var p: Piece = (spots[i][0] as Thing).part(spots[i][1])
		var corner := _under_it(spots[i]) + Vector2(0, p.size.y * absf(p.scale.y) - 34)
		if Rect2(corner, Vector2(p.size.x * absf(p.scale.x), 34)).has_point(at):         # a picture turned round lies in the same place
			return i
	return -1
