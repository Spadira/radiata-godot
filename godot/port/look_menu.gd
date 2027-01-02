class_name PortLookMenu
extends PortLook
## The menu while walking: ground with the light of the hour, clock, the entries, the party (PauseMenu_FillList, MenuPersonCard_Write). The pages of the menu lie on the same ground.

const ENTRIES := {Status = 0x14, Items = 0x16, Links = 0x18, Friends = 0x1a, Settings = 0x1c, Load = 0x1e}  # name -> how it is built
const LOCK := 47                   # the open lock among the pictures of things
const FIRST := -146                # upper edge of the first entry; the game has six of them, 54 apart from -129 on
const APART := 46  # from entry to entry
const PLACES := 0xfa               # its parts 1 to 4 are the places of the cards
const CARD := 0xfc  # of one person
const AT_CARD := 7                 # its part the hand stands at (MenuPersonStrip_FillMenu)
enum {IN = 0x20, OUT = 0x22, LIT = 0x24, DULL = 0x26}      # movements of an entry: comes, goes half out while a page of the menu has the hand, at the hand, no longer (MenuPauseEntry_Added, _Removed, _Choose, _Leave)
const AILMENTS := {1: [122, 50, 0x2e3214], 2: [148, 76, 0x321e42], 3: [96, 102, 0x5a2d1e], 4: [148, 102, 0xa113c], 5: [122, 76, 0x262a2a], 6: [96, 50, 0xa2414], 7: [122, 102, 0xf3732], 8: [148, 50, 0xf1519], 9: [96, 76, 0x30192d]}      # ailment -> place of its picture in the sheet, colour (Page_IconTable)
const AILMENT_NAMES := [0, 9, 8, 7, 6, 5, 11, 13, 10, 12]      # ailment -> its line among the captions (PartText_KeyLines)

var entries := {}                  # name -> moving picture
var cards: Array = []  # moving pictures, in the order of the party


## at = the entry whose page this is, "" = the menu itself.
func ground(at := "") -> void:
	var state := _field().state
	var tint := put(0x12, 0x12)
	var hour := fmod(state.clock / float(PortState.HOUR), 24)
	var light := 0x5a381000 if hour < 6 or hour >= 18.5 else 0x5a3c3a06 if hour < 7 else 0x5a12406e if hour >= 17.5 else 0
	for i in 2:
		tint.part(3 + i).show(light != 0)
		tint.part(3 + i).colour(Thing.tone(light))
	broad(tint)
	var clock := put(0xc, 0xe)
	_ready_at_once(clock)
	clock.part(4).turn = TAU - fmod(floorf(hour), 12) * TAU / 12
	clock.part(5).show(hour >= 6 and hour < 18)
	clock.part(6).show(hour < 6 or hour >= 18)
	var i := 0
	for e: Array in PortMenu.entries():
		var how := PortMenu.how(e, _field())
		if how % 2 == 0:
			var t := put(ENTRIES.get(e[0], ENTRIES.Load), IN)
			var goes := _entries_move()
			if at or goes:
				play(t, OUT)
				if page is PortMenu:
					t.finish()
					t.set_meta("run", OUT)               # _paint lets them come and lights the one at the hand
			t.at.y = FIRST + APART * i - t.part(1).at.y
			if not ENTRIES.has(e[0]):
				_added(t, e[0])
			if how == 2:
				t.part(3).colour(Thing.tone(DARK))
			if not goes:
				_ready_at_once(t)
			entries[e[0]] = t
		i += 1


## Do the entries move now? They go half out when a page beside them gets the hand, and come back after it; for a page over the page "Status" they have been out before.
func _entries_move() -> bool:
	var menu := page if page is PortMenu else page.get_parent() as PortPage
	return not still and menu is PortMenu and menu.list == (menu as PortMenu)._rows and (page is not PortMenu or (page as PortMenu).comes_back)


## An entry the original does not have: Save gets the picture of Load turned round, all others a lock.
func _added(t: Thing, called: String) -> void:
	var p := t.part(3)
	if called == "Save":
		p.scale.x = -1                                   # the picture of Load, turned round
	else:
		icon(p, LOCK)
		p.scale = Vector2.ONE * 1.2
	var word := t.part(4)
	word.text = called
	word.scale = Vector2(0.8, 1.6)
	word.at.y -= 6


## Stands as if it had come in before.
func _ready_at_once(t: Thing) -> void:
	t.finish()


## The game the page belongs to; null on the title.
func _field() -> PortField:
	return page.get("field")


## The big pale picture behind what belongs to an entry.
func shade() -> Thing:
	return put(0x202, 0x11c)


## Ground and entries, cards of up to four people, money and the volty gauge.
func _build() -> void:
	ground()
	_ready_at_once(shade())
	var places := card_places()
	var state := _field().state
	var party := PortMenu.seen_of(state)
	for i in party.size():
		cards.append(card(party[i], places, i, 0xfe))
	var money := put(0xa, 0x1fc)
	money.side = -40
	count(money, 3, _field().people.value(state.leads, 0x06), 8)
	var volty := int(PortMenu.values_of(state, data, state.leads).record.get("volty", 0))
	var gauge := put(0x1f6, 0x1f8)
	gauge.part(3).share(volty, 100)
	count(gauge, 4, volty, 3)


## Where the cards of four people stand (parts 1 to 4). The empty papers beside them (5 to 8) lie outside the picture of the original; in a window of 32:9 they would be seen.
func card_places() -> Thing:
	var t := put(PLACES, -1)
	for i in 4:
		t.part(5 + i).show(false)
	return t


## The card of one of the party, in the place with this number.
func card(who: int, places: Thing, i: int, run: int) -> Thing:
	var t := put(CARD, -1)
	t.side = places.side
	t.at = places.part(i + 1).at
	play(t, run)
	write_card(t, who)
	return t


## Portrait, level, name, HP, ability, experience to the next level; a sign for the leader and one for no HP.
func write_card(t: Thing, who: int) -> void:
	var state := _field().state
	var v := PortMenu.values_of(state, data, who)
	portrait(t.part(4), who, clothes_of(who))
	t.part(5).show(who == state.marked and state.party.any(func(p: Array) -> bool: return p[0] == who))      # MenuPersonCard_Write
	ailment(t.part(6), int(v.record.get("ailment", 0)) if v.record else 0)
	if not v.record:
		return
	count(t, 9, int(v.record["level"]), 2)
	say(t.part(0xa), PortMenu.name_of(data, who))
	var hp := int(v.record["hp"])
	t.part(0xc).share(hp, v.most_hp())
	pair(t, 0xd, hp, v.most_hp(), 4)
	var skill := int(v.record["ability"])
	say(t.part(0xe), PortPage.said(data, "abilities", skill) if skill else "")
	level(t, 0xf, int(v.record["ability_level"]), skill == 0)
	count(t, 0x15, PortMenu.to_next(v, who), 7)
	t.part(0x17).show(hp == 0 and not v.in_fight)            # hidden for all who take part in a fight


## The card at the hand stands out, and no longer when the hand leaves it (MenuPersonStrip_Moved).
func light(t: Thing, on: bool, comes := 0xfe) -> void:
	var before: int = t.get_meta("run", comes)
	var want := 0x104 if on else 0x106 if before != comes else comes
	if before != want:
		t.set_meta("run", want)
		if want == 0x104 and t.runs.has(0):
			then(t, want)                                # not before it is there (Widget_Animate with wait 1)
		else:
			play(t, want)


## The small picture of an ailment, hidden for none (PartPicture_SetByTable).
func ailment(p: Piece, n: int) -> void:
	p.show(AILMENTS.has(n))
	if AILMENTS.has(n):
		p.cut = Vector2(AILMENTS[n][0], AILMENTS[n][1])
		p.colour(Color(Thing.tone(AILMENTS[n][2]), p.colours[0].a))


## The line at the hand glows, and tells where the hand points: at the entries, or at the cards once "Status" was chosen.
func _paint() -> void:
	var menu := page as PortMenu
	var on_cards := menu.list == menu._cards
	var now: String = menu._entries[menu._rows.at]
	for e: String in entries:
		var t: Thing = entries[e]
		var before: int = t.get_meta("run", IN)
		var want := OUT if on_cards else LIT if e == now else before if before == IN else IN if before == OUT else DULL
		if want != before:
			t.set_meta("run", want)
			play(t, IN if before == OUT else want)
			if before == OUT and want == LIT:
				then(t, LIT)
			elif before == LIT and want == OUT:          # the light goes out while it moves
				t.begin(DULL)
				if still:
					t.finish()
		var n := menu._entries.find(e)
		if n >= 0 and not on_cards:
			spots[n] = [t, 3, false]
	for i in cards.size():
		light(cards[i], on_cards and i == menu._cards.at)
		if on_cards:
			spots[i] = [cards[i], AT_CARD, false]
