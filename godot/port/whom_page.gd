class_name PortWhomPage
extends PortPage
## On whom a thing is used (MenuItemWhom_Pressed, MenuItemWhom_CanUse). The answer: true = it was used.
## Then the page shows what it has done and closes by itself (MenuItemWhom_Step). A book is only for who leads; the Flee Ball asks for nobody (MenuItemWhom_Build).

const FLEE := 0x7a                 # effect of the Flee Ball
const WORKS := 16                  # rounds until the new values are written
const STAYS := 30                  # rounds from then until the page closes
const READS := 600                 # the same for a book; it needs ten more to go
const GOES := 10
const NOISE := 0x5e                # it works
const NOISE_RAISE := 0x12          # it raises a value for good or teaches a command

var field: PortField
var item := 0  # the thing
var party: Array = []  # who can be chosen; in a fight only who takes part
var foe: PortFighter               # in a fight the enemy he aims at is there too
var _hint: Label  # explains it
var _was := 0  # line of the party the hand was at last, for the way back from the enemy
var worked := false                # it has been used; from now on no choice, only what it has done
var written := false               # and the new values stand there
var before := {}                   # person -> his record before
var changed := {}                  # what has changed with anybody: hp, hp_most, ailment, atk, def, eva, luk (the marks +158 of the page)
var _rounds := 0.0                 # 1/60 s since it was used, then since the new values


## For thing n. In a fight the enemy he aims at can be chosen too, unless the thing is for all or brings somebody back.
static func open(of: PortField, n: int) -> PortWhomPage:
	var p := PortWhomPage.new()
	p.small = true
	p.field = of
	p.item = n
	p.party = [of.state.leads] if p.is_book() else PortMenu.seen_of(of.state)
	if of.fight:
		for i in p.party.size():                         # as in the original the cards end at the first one who does not take part (MenuItemWhom_Build)
			if not p.fighter(p.party[i]):
				p.party.resize(i)
				break
		p.foe = (of.fight.led.actor as PortFighter).target if not PortUse.for_all(of.data, n) and not PortFightThing.brings_back(of.fight.data.thing(n)) else null
	return p


## One line for each; what is thrown begins at the enemy.
func _ready() -> void:
	list = Rows.new(maxi(party.size() + int(foe != null), 1), 560, 22)
	list.has_pages = false
	_hint = words(said(field.data, "things", item), 18, GREY)
	ground(box(column([words(PortBag.thing(field.data, item).name, 26, GOLD), list, _hint])))
	_fill()
	if _flees():
		_ask.call_deferred(0)
	if foe and PortFightThing.whom(field.fight.data.thing(item)) == PortFightThing.FIGHTER:
		list.at = party.size()                           # what is thrown is meant for him
		list.draw_up()


## A book that teaches a command.
func is_book() -> bool:
	return int(PortBag.thing(field.data, item).kind) == PortUse.BOOK


## Works for good: raises a value or teaches a command (number 1 for whom; MenuItemWhom_Step).
func _for_good() -> bool:
	return PortUse._whom(PortBag.thing(field.data, item)) == 1


## No choice of a person for this one, only the question.
func _flees() -> bool:
	return int(PortBag.thing(field.data, item).effect) & 0xfff == FLEE


## Who of Jack's side takes part under this number.
func fighter(who: int) -> PortFighter:
	for f: PortFight.Fighter in PortFightPause.friends(field.fight):
		if f.id == who:
			return f.actor
	return null


## Name of the enemy he aims at.
func foe_name() -> String:
	for f in field.fight.fighters:
		if f.actor == foe:
			return f.values.record.get("name", PortMenu.name_of(field.data, f.id))
	return ""


## Item_WouldHelp
func _helps(who: int) -> bool:
	if not field.fight:
		return PortUse.helps(field.state, field.data, who, item, party)
	var order := PortUse.in_fight(field.state, field.data, item)
	match int(order.get("whom", 0)):
		PortFightThing.FRIEND: return _would(who, order)
		PortFightThing.FRIENDS: return party.any(func(x: int) -> bool: return _would(x, order))
	return not order.is_empty()


## In a fight: is it of use to him as he is now?
func _would(who: int, order: Dictionary) -> bool:
	var a := fighter(who)
	return PortUse.helps_in_fight(order, not a.defeated) and (not a.defeated or not a.shown)


## Remembers whom of the party the hand is at; each way to the enemy leaves from there (MenuItemWhom_Moved).
func _note_line() -> void:
	if list.at < party.size():
		_was = list.at


## Left goes to the enemy, right back to the party.
func _sideways(by: int) -> void:
	if foe and (by < 0) == (list.at < party.size()):
		_note_line()
		list.at = party.size() if by < 0 else _was
		list.draw_up()


## HP of each, or the values if the thing raises one. A thing for the whole party has a single line: there is nobody to choose (MenuItemWhom_FillMenu).
func _fill() -> void:
	var all := PortUse.for_all(field.data, item)
	var raises := PortUse.raises(field.data, item)
	if all:
		_hint.text = "%s\n%s" % [said(field.data, "captions", 42, "Party"), said(field.data, "things", item)]
		list.fill([[said(field.data, "captions", 42, "Party"), "", party.any(_helps)]])
		return
	list.fill(party.map(func(who: int) -> Array:
		var r := PortRecords.of(field.state, field.data, who)
		var values := "" if not r else "STR %d  DEF %d  EVA %d  LCK %d  HP %d" % [r["atk"], r["def"], r["eva"], r["luk"], r["hp_most"]] if raises else "HP %d / %d" % [r["hp"], PortRecords.most_hp(r)]
		return [PortMenu.name_of(field.data, who), values, _helps(who)]) + ([[foe_name(), "", true]] if foe else []))


## While it shows what it has done, yes and no hurry it: first the new values, then the end. Else: refused for who has no use for it, and why, if it is a book or for good (MenuCard_Pressed, MenuItemWhom_OpenCaption).
func act(what: String) -> void:
	if worked:
		if what == "yes" or what == "no":
			if written or is_book():
				close(true)
			else:
				_write()
		return
	if what == "yes" and not above and not list.texts[list.at][2]:
		var t := PortBag.thing(field.data, item)
		var why := said(field.data, "captions", 54, "Already learned") if int(t.kind) == PortUse.BOOK else said(field.data, "captions", 55, "Max growth achieved") if (int(t.bits) >> 3 & 7) == 1 else ""
		noise(REFUSE)
		if why:
			var note := PortNote.open(why)
			note.style = "whom"
			over(note)
		return
	_note_line()
	super(what)


## Once it was used cross counts at once, also while the hand comes back from the question: the page itself looks at it in every picture (MenuItemWhom_Step 00409be0).
func _deaf_to(what: String) -> bool:
	return not (worked and what == "yes") and super(what)


## The mouse does not move the cursor any more once the thing was used.
func _point_at(n: int) -> void:
	if not worked:
		super(n)


## Asks once more, then uses it.
func _chosen(n: int) -> void:
	_ask(n)


## In a fight it is only ordered. "Naw" leads back to the choice, but closes the page of what works for good and of the Flee Ball.
## Outside of a fight "Sure" is silent: what the thing does sounds (MenuReally_Pressed).
func _ask(n: int) -> void:
	var question := PortQuestion.ask(said(field.data, "captions", 24, "Really?"), [said(field.data, "captions", 25, "Sure"), said(field.data, "captions", 26, "Naw")], 0, "menu", true)
	question.silent = -1 if field.fight else 0
	over(question, func(sure: int) -> void:
		if sure == 0 and field.fight:
			_order(n)
		elif sure == 0:
			_use(party if PortUse.for_all(field.data, item) else [party[n]])
		elif _for_good() or _flees():
			close(false))


## Now it works: the old values stay for a moment, with small pictures beside those that change.
func _use(whom: Array) -> void:
	for who: int in party:
		before[who] = PortRecords.of(field.state, field.data, who).duplicate()
	PortUse.use(field.state, field.data, whom, item)
	for who: int in whom:
		for k: String in ["hp", "hp_most", "ailment", "atk", "def", "eva", "luk"]:
			if before[who].get(k, 0) != PortRecords.of(field.state, field.data, who).get(k, 0):
				changed[k] = true
	worked = true
	noise(NOISE_RAISE if _for_good() else NOISE)
	if is_book():
		_hint.text = "%s %s" % [said(field.data, "captions", 32, "Learned"), learned()]


## The new values; the time until the end begins.
func _write() -> void:
	written = true
	_rounds = 0
	_fill()
	if picture:
		picture.touched = true


## Name of the command the book teaches.
func learned() -> String:
	return PortFightMenu.said_of(field.data, PortGoods.word(field.data, item))[0]


## The two clocks after it was used.
func _process(delta: float) -> void:
	super(delta)
	if not worked or is_queued_for_deletion():
		return
	_rounds += delta * 60
	if not written and _rounds > WORKS:
		_write()
	elif written and _rounds > (READS + GOES if is_book() else STAYS):
		close(true)


## The box about the command is still there.
func tells() -> bool:
	return worked and is_book() and not (written and _rounds > READS)


## In a fight nothing happens yet: the whole menu closes, and he uses it then.
func _order(n: int) -> void:
	var p: PortPage = self
	while p.get_parent() is PortPage:
		p = p.get_parent()
	p.close([item, null if PortUse.for_all(field.data, item) else foe if n == party.size() else fighter(party[n])])


## Closes with false.
func _left() -> void:
	close(false)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookWhom.new()
