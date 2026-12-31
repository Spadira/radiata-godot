class_name PortLookWhom
extends PortLookMenu
## The party over the list of things: on whom it is used (MenuItemHeal_Write); beside the card the four values when the thing raises one (MenuItemRaise_Write);
## small pictures at what changes (MenuItemHeal_ShowEffect, MenuItemRaise_Arrows), and the box about a command just learned (MenuLearned_Write).

const FOE := 0x1ea                 # the card of the enemy he aims at (MenuItemTarget_Build)
const FOE_COMES := 0x1ec  # as it comes in
const AT_FOE := 6  # its part the hand stands at
const FOE_LIT := [0x1f2, 0x1f0]    # it goes back, it stands out (MenuItemTarget_Unlight, _Light)
const MAKE_ROOM := [0x10e, 0x10c]      # the cards of the party come back, make room for it (MenuItemHeal_Unlight, _Light)
const BESIDE := 0x1c2              # the box with the four values, comes and goes with the next two
const RISES := 0x1c8               # small picture at a value that is raised for good
const HEALS := 0x1ca               # and at one that is made good again
const LEARNED := 0x1cc             # the box about a command
const AT_HP := 0x16  # part of the card with the HP

var _foe: Thing  # null = no enemy to choose
var _hand := -1       # the card the hand stood at before, -1 = the page has just come
var _places: Thing                 # parts 1 to 4: the cards; 5 to 8: the box beside them
var _box: Thing                    # the four values, null = the thing raises none
var _boxed := -1                   # line of the card it stands beside
var _marked := false               # the small pictures are there
var _told: Thing                   # the box about the command


## Cards of up to four people, and of the enemy; none for the Flee Ball, which only asks (MenuItemWhom_Build).
func _build() -> void:
	use_or_not()
	if (page as PortWhomPage)._flees():
		return
	_places = card_places()
	var party: Array = page.get("party").slice(0, 4)
	for i in party.size():
		cards.append(card(party[i], _places, i, 0x100))
	if page.get("foe"):
		var t := put(FOE, FOE_COMES)
		t.part(3).cut = Vector2(64, 0)
		t.part(3).size = Vector2(64, 64)
		say(t.part(4), page.call("foe_name"), 0, 2)
		_foe = t


## The card at the hand stands out, or all of them when the thing is for everybody (MenuItemWhom_Listen).
func _paint() -> void:
	var p := page as PortWhomPage
	var party := p.party
	var all := PortUse.for_all(data, p.item)
	var to_foe := _foe != null and p.list.at == cards.size()
	var from_foe := _foe != null and _hand == cards.size()
	if from_foe and not to_foe:                          # first of all: the card the hand comes to waits until this is over
		_make_room(false)
	for i in cards.size():
		var t: Thing = cards[i]
		if not p.worked or p.written:                    # just used: the old values stay a moment
			write_card(t, party[i])
			_rises(t, party[i])
		light(t, all or i == page.list.at)
		if not all or i == 0:                            # the hand stays at the first
			spots[i] = [t, AT_CARD, false]
	if _foe:
		spots[cards.size()] = [_foe, AT_FOE, false]
		if to_foe and _hand < 0:                         # the page begins there: lit like any other card, nobody makes room, and yet all go back when the hand leaves; a slip of the original
			light(_foe, true, FOE_COMES)
		elif to_foe and not from_foe:
			_make_room(true)
	_hand = p.list.at
	if p.is_book() or not PortUse.raises(data, p.item) or not cards:
		_book(p)
	else:
		_values(p)
	if p.worked and not _marked:
		_marked = true
		_marks(p)


## The hand comes to the card of the enemy (true) or leaves it: that card stands out and those of the party make room, or all go back. It runs beside what a card does already (MenuItemWhom_Moved).
func _make_room(on: bool) -> void:
	play(_foe, FOE_LIT[int(on)])
	for t: Thing in cards:
		if on:
			t.begin(MAKE_ROOM[1])
			if still:
				t.finish()
		else:
			play(t, MAKE_ROOM[0])


## The highest HP once they have risen are written in another colour (MenuItemHeal_Write).
func _rises(t: Thing, who: int) -> void:
	var p := page as PortWhomPage
	if p.written and p.before[who].get("hp_most", 0) != PortRecords.of(p.field.state, data, who).get("hp_most", 0):
		var r := PortRecords.of(p.field.state, data, who)
		pair(t, 0xd, int(r["hp"]), PortRecords.most_hp(r), 4, BETTER)


## STR, DEF, EVA and LCK of the one at the hand, anew for each. What the thing has raised is red, what it has lowered blue.
func _values(p: PortWhomPage) -> void:
	var i := p.list.at
	if i != _boxed:
		if _box:
			away(_box, BESIDE + 4)
		_box = put(BESIDE, -1)
		_box.side = _places.side
		_box.at = _places.part(i + 5).at
		play(_box, BESIDE + 2)
		_boxed = i
	elif p.worked and not p.written:
		return
	var who: int = p.party[i]
	var v := PortMenu.values_of(p.field.state, data, who)
	for k in 4:
		say(_box.part(2 + k), caption(k))
	if not v.record:
		return
	var now := PortLookStatus.four(v)
	if not p.worked:
		_box.set_meta("before", now)
	var old: Array = _box.get_meta("before", now)
	for k in 4:
		count(_box, 6 + k, now[k], 3, BETTER if now[k] > old[k] else WORSE if now[k] < old[k] else 0)


## A small picture that moves at this part of the card or the box.
func _mark(t: Thing, part: int, run: int) -> void:
	var m := put(run, -1)
	m.side = t.side
	follow(m, t, part)
	m.begin(run, 0, -1)


## Small pictures at what changes, on all cards or on the one at the hand.
func _marks(p: PortWhomPage) -> void:
	var run := RISES if PortUse.raises(data, p.item) else HEALS
	var of := cards if PortUse.for_all(data, p.item) else [cards[p.list.at]]
	for t: Thing in of:
		for k: String in ["hp", "hp_most"]:
			if p.changed.has(k):
				_mark(t, AT_HP, run)
		if p.changed.has("ailment"):
			_mark(t, 6, run)
	if _box:
		for k in 4:
			if p.changed.has(["atk", "def", "eva", "luk"][k]):
				_mark(_box, 0xa + k, RISES)


## "Learned" and the name of the command, together in the middle of their box.
func _book(p: PortWhomPage) -> void:
	if p.tells() and not _told:
		_told = put(LEARNED)
		var a := _told.part(4)
		var b := _told.part(3)
		say(a, caption(32, "Learned"))
		say(b, p.learned())
		var sheet_ := _told.part(2)
		var wide_a := wide(a.text, a.scale.x)
		a.at.x = sheet_.at.x + (sheet_.size.x * sheet_.scale.x - wide_a - wide(b.text, b.scale.x)) / 2
		b.at.x = a.at.x + 8 + wide_a
	elif _told and not p.tells():
		away(_told, LEARNED + 4)
		_told = null
