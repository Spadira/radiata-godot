class_name PortLookStatus
extends PortLookMenu
## Values, what is worn, the combo of one of the party (MenuStatusValues_Write, MenuStatusWorn_Load, MenuStatusMoves_Write). The same ground serves the lists that are opened from here.

const MOVE_ICONS := [[5, 4, 0, 6, 9, 0, 9, 1, 5, 6], [5, 9, 0, 6, 3, 1, 2, 10, 7, 2], [0, 3, 5, 0, 1, 0, 9, 2, 1, 7], [9, 3, 4, 3, 9, 10, 0, 2, 2, 8]]      # kind of weapon, move (MenuStatusMoves_Icons)

const LOCKED_LINE := [0x64144b50, 0xa144b50, 0x64144b50, 0xa144b50]  # corners of the bars under lines that cannot be changed (MenuStatusWorn_Load, MenuStatusMoves_Load, MenuStatusValues_Write)
const FITS_ROLL := [0x94, 0x96, 0x92]  # lines of what fits move for one more below, above; stand again (MenuWornList_Build)

var values: Thing  # the numbers
var figure: Thing  # the picture of the person
var worn: Thing  # what is worn
var moves: Thing  # the combo
var note: Thing  # explanation
var box: Thing                     # the things that fit
var _shut: Array = [null, null]    # commands and volty attacks, null = not there; they open as pages of their own
var _turn: Array = []              # signs of the two buttons that change the person
var _who := -1  # person that is shown
var _slides: Array = []            # movements the picture of the person still has before it: the old one out to one side, the new one in from the other


## The page as what it is.
func _p() -> PortStatusPage:
	return page as PortStatusPage


## Everything slides in.
func _build() -> void:
	ground("Status")
	_ready_at_once(shade())
	values = put(0x200, 0x118)
	figure = put(0x32)
	worn = put(0xaa)
	moves = put(0xbe)
	if _p().party.size() > 1:
		_turn = [put(0x204, 0x208), put(0x206, 0x20a)]
		for i in 2:
			follow(_turn[i], figure, 5 + i)


## Writes one person: values, things, combo, and which boxes he has. A companion shows the attacks chosen for him.
func _paint() -> void:
	var p := _p()
	var who: int = p.party[p.which]
	var state := p.field.state
	var leads := who == state.leads
	if who != _who:
		if _who >= 0 and not still:
			_change(p.turned < 0)
		_who = who
	var v := PortMenu.values_of(state, data, who)
	var on: Array = p._what.filter(func(what: Array) -> bool: return what[0] == p.THING).map(func(what: Array) -> int: return p._lines()[what[1]])      # without gaps, as they stand below each other
	on.resize(4)
	write_values(v, who, p._fits[p._box.at] if p.list == p._box and p._box.texts[p._box.at][2] else 0, p._line())
	say(worn.part(4), caption(15, "Equipment"))
	for i in 4:
		var there_is: bool = on[i] != null
		say(worn.part(5 + i), p._thing(on[i]) if there_is else "")      # "----" where something can be put on
		thing_icon(worn.part(9 + i), int(on[i]) if there_is else 0)
		worn.part(0xd + i).show(there_is)
	var things: Array = p._what.filter(func(what: Array) -> bool: return what[0] == p.THING)
	for i in 4:
		_lock(worn.part(0xd + i), not leads if i >= things.size() else not p._may_change(things[i][1]))
	_lock(values.part(0x1b), not leads and not p._ours())
	for i in 5:
		_lock(moves.part(0x1c + i), not leads and not p._ours())
	_boxes(p)
	if PortExtras.pages and PortCompanion.is_one(state, who):
		write_places(moves, state, who, "circle", [], PortCompanion.combo(state, data, who))
		_support(who)
	else:
		write_moves(moves, state, v, who, [], state.combo(int(v.weapon["weapon"]["sort"])) if v.weapon and who == 1 else [])
		_support(0)
	var lines_of := 0  # things so far
	for n in p._what.size():
		var what: Array = p._what[n]
		match what[0]:
			p.NAME: spots[n] = [values, 3]
			p.SKILL: spots[n] = [values, 0x21]
			p.THING:
				spots[n] = [worn, 0x11 + lines_of]
				lines_of += 1
			p.ATTACK: spots[n] = [moves, 0x21 + what[1]]
			p.VOLTY: spots[n] = [_shut[1], 2]
			_: spots[n] = [_shut[0], 2]
	for t: Thing in _turn:                               # away while something is chosen or seen big (MenuStatus_LeaveOnly, MenuStatusWorn_Pressed)
		t.pieces_shown = p.list == p._worn and not p.above is PortBigPage
	_choose(p)
	var told := p._about.text
	if told and not note:
		note = put(0x110) if p.list == p._worn else put(0x84, 0x64)
	elif not told and note:
		away(note, 0x114 if p.list == p._worn else 0x66)
		note = null
	if note:
		var on_it: Piece = note.part(note.pieces.size())
		say(on_it, fitting(on_it, told), 0, 0, LINE)


## The two shut boxes slide out while something is chosen to be worn, and for who has none; else they slide in (MenuStatus_LeaveOnly, MenuStatus_Redraw).
func _boxes(p: PortStatusPage) -> void:
	var wanted := [p._what.any(func(what: Array) -> bool: return what[0] in [p.SUPPORT, p.COMMANDS]), [p.VOLTY, 0] in p._what]
	for i in 2:
		var on: bool = p.list == p._worn and wanted[i]
		if on and not _shut[i]:
			_shut[i] = put([0x122, 0xd2][i])
			if i == 1:
				say(_shut[i].part(3), caption(18, "Volty Attacks"))
		elif not on and _shut[i]:
			away(_shut[i], LEAVES[_shut[i].built])
			_shut[i] = null


## The bar under a line in the colours of one that cannot be changed, or in its own again.
func _lock(p: Piece, locked: bool) -> void:
	if locked == p.has_meta("own"):
		return
	if locked:
		p.set_meta("own", p.colours.duplicate())
		for i in 4:
			p.colours[i] = Thing.tone(LOCKED_LINE[i])
	else:
		p.colours = p.get_meta("own")
		p.remove_meta("own")


## Healing and support of a companion open behind the box of the commands.
func _support(who: int) -> void:
	if _shut[0]:
		say(_shut[0].part(4), "Support" if who else caption(41, "Commands"))


## The five places of a companion, or three for his support: chosen so far, and pale what it was.
func write_places(t: Thing, state: PortState, who: int, what: String, taken: Array, old: Array, pale := false) -> void:
	say(t.part(4), caption(17, "Attacks") if what == "circle" else "Support")
	var now := taken if taken else old
	t.part(6).show(what == "circle")
	if what == "circle":
		pair(t, 6, PortCompanion.sum(state, data, who, taken if pale else old), PortCompanion.limit(state, data, who), 2)
	else:
		t.part(6).number = []
	t.part(7).show(now.size() > 0)
	t.part(7).size.y = 32 * now.size()
	t.part(7).scale.y = 1
	for i in 5:
		var n: int = now[i] if i < now.size() else -1
		var tone := 0x23070c14 if pale and not taken else 0
		count(t, 8 + i, i + 1 if n >= 0 else -1, 1, tone)
		say(t.part(0xd + i), PortCompanion.called(state, data, who, n)[0] if n >= 0 else "", tone)
		count(t, 0x12 + i, PortCompanion.cost(state, data, who, n) if n >= 0 and what == "circle" else -1, 1, tone)
		t.part(0x17 + i).show(false)
		t.part(0x1c + i).show(n >= 0 and not tone)
		for k: int in [8 + i, 0xd + i, 0x12 + i]:
			t.part(k).colour(Color(t.part(k).colours[0], 0.273 if tone else 1.0))
			t.part(k).show(n >= 0)


## The list of what fits, over the right half.
func _choose(p: PortStatusPage) -> void:
	if p.list == p._box:
		if not box:
			box = put(0x8c)
			away(note, 0x114)
			note = null
			away(moves, 0xc2)
			moves = put(0xbe, -1)
			moves.came = 0xc0
			moves.pieces_shown = false
		say(box.part(3), caption(14, "Select item to equip"))
		spots.clear()
		lines(box, 5, 0x17, p._box, FITS_ROLL)
		var now := rolled(box, p._box, FITS_ROLL)
		for i in 9:
			var k := now[i]
			var n: int = p._fits[k] if k >= 0 else 0
			thing_icon(box.part(0xe + i), n)
			box.part(0x20 + i).show(n != 0 and p._box.texts[k][1] != "")
		no_knob = false
		scroll(box, 2, 5, 0xc, p._box.at, p._fits.size())
	elif box:
		away(box, 0x90)
		box = null
		away(note, 0x66)
		note = null
		moves.pieces_shown = true
		play(moves, 0xc0)
		no_knob = true


## Another person: the picture fades out to one side, and the new one comes from the other; first it rests for a round (MenuStatusFigure_Change).
func _change(back: bool) -> void:
	_slides = [0x3c, 0x3a, 0x38] if back else [0x40, 0x3e, 0x38]
	play(figure, 0x38)


## Each movement of the picture begins when the one before is over; the new person is there from the second on (MenuStatusFigure_Update).
func step() -> void:
	super()
	if not _slides or figure.runs.has(0):
		return
	var next: int = _slides.pop_front()
	figure.begin(next, 0)
	if _slides.size() == 1:
		_put_in(_who)


## Who is in the picture, and the mark of the leader beside him.
func _put_in(who: int) -> void:
	portrait(figure.part(3), who, clothes_of(who))
	figure.part(4).show(who == _field().state.leads)


## The values of one of the party. With something on trial HP and the four values are those he would have with it, red for more and blue for less: tried = a thing instead of `old`, or
## skill_tried = [number of an ability, its level], [] = none (MenuStatusValues_Try). Name and level of the ability in use stay.
func write_values(v: PortFightValues, who: int, tried := 0, old := 0, skill_tried := []) -> void:
	var state := _field().state
	var leads := who == state.leads
	if _slides.size() < 2:                               # else the one before is still going
		_put_in(who)
	say(values.part(2), PortMenu.name_of(data, who))
	for i: int in {0xb: 4, 0xf: 0, 0x10: 1, 0x11: 2, 0x12: 3, 0x19: 33}:
		say(values.part(i), caption({0xb: 4, 0xf: 0, 0x10: 1, 0x11: 2, 0x12: 3, 0x19: 33}[i]))
	if not v.record:
		return
	count(values, 7, int(v.record["level"]), 2)
	count(values, 9, PortMenu.to_next(v, who), 7)
	count(values, 0xa, int(v.record["experience"]), 8)
	var ill := int(v.record.get("ailment", 0))
	ailment(values.part(4), ill)
	say(values.part(5), caption(AILMENT_NAMES[ill]) if AILMENTS.has(ill) else "")
	var hp := int(v.record["hp"])
	var before := four(v)
	var had := v.most_hp()
	var after := before
	var skill := int(v.record["ability"])
	say(values.part(0x1a), PortPage.said(data, "abilities", skill) if skill else "")
	level(values, 0x1c, int(v.record["ability_level"]), skill == 0)
	if tried:
		var on := state.worn_by(who)
		on.erase(old)
		on.append(tried)
		PortMenu.try_on(v, data, on, state.clock)
		after = four(v)
	elif skill_tried:
		v.record["ability"] = skill_tried[0]
		v.record["ability_level"] = skill_tried[1]
		PortMenu.try_on(v, data, state.worn_by(who), state.clock)
		after = four(v)
	values.part(0xd).share(hp, v.most_hp())
	pair(values, 0xe, hp, v.most_hp(), 4, BETTER if v.most_hp() > had else WORSE if v.most_hp() < had else 0)      # MenuStatusValues_Try
	for i in 4:
		count(values, 0x13 + i, after[i], 3, BETTER if after[i] > before[i] else WORSE if after[i] < before[i] else 0)


## The four values as pages show them: attack, defence, evasion, luck.
static func four(v: PortFightValues) -> Array:
	return [v.attack, PortShopPage.worn_defence(v), v.with_bonus("eva"), v.with_bonus("luk")]


## The combo: what was chosen so far, or pale what it was.
func write_moves(t: Thing, state: PortState, v: PortFightValues, who: int, taken: Array, old: Array, pale := false) -> void:
	say(t.part(4), caption(17, "Attacks"))
	var sort := int(v.weapon["weapon"]["sort"]) if v.weapon else 0
	var room := PortCombo.room(PortCombo.weapon(state, data)) if v.weapon and who == 1 else 0
	t.part(6).show()
	if who == state.leads or pale:
		pair(t, 6, PortCombo.sum(data, sort, taken if pale else old.filter(func(n: int) -> bool: return n >= 0)), room, 2)
	else:                                                # only the leader's combo has a sum (MenuStatusMoves_Write)
		t.part(6).number = []
	var many := taken.size() if pale else old.filter(func(n: int) -> bool: return n >= 0).size()
	t.part(7).show(many > 1)                             # joins the attacks, so it takes two (MenuStatusMoves_Write)
	t.part(7).size.y = 32 * many
	t.part(7).scale.y = 1
	for i in 5:
		var n: int = taken[i] if i < taken.size() else old[i] if i < old.size() else -1
		var tone := 0x23070c14 if pale and i >= taken.size() else 0
		count(t, 8 + i, i + 1 if n >= 0 else -1, 1, tone)
		say(t.part(0xd + i), PortComboPage.called(data, sort, n)[0] if n >= 0 else "", tone)
		count(t, 0x12 + i, PortCombo.cost(data, sort, n) if n >= 0 else -1, 1, tone)
		move_icon(t.part(0x17 + i), sort, n)
		t.part(0x1c + i).show(n >= 0 and not tone)
		for k: int in [8 + i, 0xd + i, 0x12 + i, 0x17 + i]:
			t.part(k).colour(Color(t.part(k).colours[0], 0.273 if tone else 1.0))
			t.part(k).show(n >= 0)


## Small sign of attack n with this kind of weapon; n below 0 hides it.
func move_icon(p: Piece, sort: int, n: int) -> void:
	p.show(n >= 0)
	if n >= 0:
		var row: Array = MOVE_ICONS[clampi(sort - 1, 0, 3)]
		p.picture = sheet("paper_24", 0x14, 0)
		p.cut = Vector2(0xa0 + 32 * row[n], 0xe0)
		p.size = Vector2(32, 32)
