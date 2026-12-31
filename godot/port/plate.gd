class_name PortPlate
extends PortFlat
## The small plates of the story: what was obtained (windows 10 and 24), who is a friend now (23), and the box with the leader's money that counts to a new amount (2).
## GotThing_*, GetNote_*, FriendNote_* and MoneyBox_* of the game. A plate stays until the cross or ten seconds.

const STAYS := 600.0               # rounds
const THIN := [Vector2(0, 0x81), Vector2(0xc8, 0x81), Vector2(0x14, 0x1f), 0x24, 1]  # the thin digits: place, stroke, size, format, palette
const UP := 0x0f                   # noise of each step in which the money grows (WindowSound_Slot19)
const DOWN := 0x11                 # and in which it shrinks (WindowSound_Slot20)
const PICTURE := 0x29              # the place where the digits lie

var up := false                    # a plate waits
var box := -1                      # -1 no box of money, 0 it comes in, 3 it is there, 2 it counts, 1 shows the new amount
var shown := 0  # amount in the box
var counts := -1                   # noise of the step the box has counted in this round, -1 = none: whoever calls round_of plays it
var _plate: Thing                  # the one that is up
var _out := 0                      # the movement it goes with
var _age := 0.0                    # rounds since it stands still
var _patient := false              # it waits for the button however long
var _money: Thing                  # the box
var _even := false                 # the box counts in every second round
var _icons := {}                   # number of a thing -> its small picture
var _words: Array = []             # the windows' own words


## The plates with their pictures and words read; null = the pictures are not exported.
static func ready_for(folder: String, with: Mods) -> PortPlate:
	if not FileAccess.file_exists(folder.path_join("flat/screens.json")):
		return null
	var p := PortPlate.new()
	p.read(folder, "screens", with)
	var path := folder.path_join("flat/icons.json")
	if FileAccess.file_exists(path):
		p._icons = PortKnown.json(path)
	path = folder.path_join("scripts/windows.json")
	if FileAccess.file_exists(path):
		p._words = JSON.parse_string(FileAccess.get_file_as_string(path))
	return p


## Line n of the windows' own words, or `plain` if the data has none.
func _said(n: int, plain: String) -> String:
	return _words[n] if n < _words.size() and _words[n] else plain


## One more moving picture, built by `build`.
func _put(build: int) -> Thing:
	var t := Thing.new(self, build)
	things.append(t)
	return t


## How broad the text of a piece is drawn, in points of 640.
func _wide(p: Piece) -> float:
	return wide(p.text, p.scale.x)


## A plate comes: the movements it comes and goes with. It closes by itself after STAYS rounds unless `_patient`.
func _begin(t: Thing, comes: int, goes: int) -> void:
	_plate = t
	_out = goes
	_age = 0
	_patient = false
	up = true
	t.begin(comes, 0, 0)


## The first of the two halves of a plate is its shadow; what is said stands in the middle of the second.
func _middle(t: Thing, all: float) -> float:
	var p := t.part(2)
	return floorf(p.at.x + (p.size.x * absf(p.scale.x) - all) / 2)


## icon: with the small picture of the thing (window 24).
func thing(n: int, called: String, icon_too: bool) -> void:
	clear_plate()
	var t := _put(0xb4)
	t.part(3).show(false)
	var pic := t.part(4)
	var how: Array = _icons.get(str(n), []) if icon_too else []
	if how:
		icon(pic, int(how[0]), int(how[1]))
	else:
		pic.show(false)
	t.part(6).text = _said(0x17, "Obtained ")
	t.part(5).text = called
	var broad := pic.size.x * pic.scale.x if how else 0.0
	var x := _middle(t, broad + _wide(t.part(6)) + _wide(t.part(5)))
	if how:
		pic.at = Vector2(x, pic.at.y - 4)
	t.part(6).at.x = x + broad
	t.part(5).at.x = x + broad + _wide(t.part(6))
	_begin(t, 0xb6, 0xb8)


## "Obtained", an amount and the picture of the coin, together in the middle. GotThing_*.
func money(n: int) -> void:
	clear_plate()
	var t := _put(0xb4)
	t.part(5).show(false)
	t.part(6).text = _said(0x17, "Obtained ")
	_digits(t.part(3), n, false)
	var one: float = THIN[2].x * t.part(3).scale.x
	var seen := one * mini(str(n).length() + 1, 8)       # the last hidden zero in front counts as seen, so there is a gap before the amount (PartNumber_WidthShown)
	var x := _middle(t, _wide(t.part(6)) + seen + t.part(4).size.x)
	t.part(6).at.x = x
	t.part(3).at.x = x + _wide(t.part(6)) + seen - one * 8
	t.part(4).at.x = x + _wide(t.part(6)) + seen
	_begin(t, 0xb6, 0xb8)


## "... added to Friend List". FriendNote_*.
func friend(called: String) -> void:
	clear_plate()
	var t := _put(0x1a4)
	t.part(3).text = called
	t.part(4).text = _said(0x3e, "added to Friend List")
	var x := _middle(t, _wide(t.part(3)) + _wide(t.part(4)))
	t.part(3).at.x = x
	t.part(4).at.x = x + _wide(t.part(3)) + 8
	_begin(t, 0x1a6, 0x1a8)


## Who leaves the party or joins it (window 20). It waits for the button however long.
func party(text: Array) -> void:
	clear_plate()
	var t := _put(0x178)
	say_on(t, text)
	_begin(t, 0x17a, 0x17c)
	_patient = true


## One or two texts in the middle of part 2; the gap between them is not counted, so two stand a little too far right (PartyPlate_Centre).
static func say_on(t: Thing, text: Array) -> void:
	var flat := t._flat
	t.part(3).text = text[0]
	t.part(4).text = text[1] if text.size() > 1 else ""
	t.part(4).show(text.size() > 1)                      # without letters it would be a black field
	var broad := flat.wide(text[0], t.part(3).scale.x)
	var all := broad + (flat.wide(text[1], t.part(4).scale.x) if text.size() > 1 else 0.0)
	var p := t.part(2)
	t.part(3).at.x = p.at.x + (p.size.x * absf(p.scale.x) - all) / 2
	t.part(4).at.x = t.part(3).at.x + broad + 8


## Gives a piece the thin digits of the game for a number. zeros: not used, there are never leading zeros.
func _digits(p: Piece, n: int, zeros: bool) -> void:
	p.number = PortFlat.digits(n, 8)
	p.digit = THIN
	p.place = PICTURE


## Takes the plate away at once, without its way out.
func clear_plate() -> void:
	if _plate:
		things.erase(_plate)
		queue_redraw()
	_plate = null
	up = false


## Plate and box of money are gone at once: the room changes.
func clear() -> void:
	clear_plate()
	money_away(true)


## The box with the leader's money comes in and shows `now`. MoneyBox_Build.
func money_box(now: int) -> void:
	money_away(true)
	_money = _put(0xaa)
	box = 0
	shown = now
	_digits(_money.part(3), shown, false)
	_money.begin(0xac, 0, 0)


## The box slides out, or is gone at once.
func money_away(at_once := false) -> void:
	if _money:
		if at_once:
			things.erase(_money)
		else:
			leave(_money, 0xae)
	_money = null
	box = -1


## now = the leader's money; pressed: the buttons of this round; held: those that are down, enough for what was got and a new friend (GetNote_WaitButton 00392a20, GotThing_ 00394ad0, FriendNote_ 00391390).
func round_of(now: int, pressed: int, held := 0) -> void:
	counts = -1
	visible = not things.is_empty()
	if not visible:
		return
	step()
	if up and not _plate.runs:
		if (pressed if _patient else pressed | held) & 0x4000 or _age >= STAYS and not _patient:
			up = false
			leave(_plate, _out)
			_plate = null
		else:
			_age += 1                                    # asked first, counted after: it goes in the round after the last
	if not _money:
		return
	_even = not _even
	if box == 0:
		if not _money.runs:
			box = 3
	elif shown == now:
		box = 1
	else:
		box = 2
		if pressed & 0x4000:
			shown = now
			box = 1
		elif _even:
			var by := 1
			while by < absi(now - shown) / 10:
				by *= 10
			counts = UP if now > shown else DOWN         # each step is heard, the jump by cross is not (MoneyBox_Write, MoneyBox_Step)
			shown = mini(shown + by, now) if now > shown else maxi(shown - by, 0)
		_digits(_money.part(3), shown, false)
	queue_redraw()
