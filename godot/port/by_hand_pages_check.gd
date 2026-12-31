extends SceneTree
## The pages of every day with real presses only (PortByHand): the menu while walking, everybody who sells, both smiths, the jobs of the guild, the map, the beds.
##   --headless --fixed-fps 60 -s port/by_hand_pages_check.gd -- [CASE ..] [buttons] [stick] [keys] [say]      all cases with the direction buttons and with the keyboard without words
## CASE: items (sorting, a herb for a companion, throwing away, a thing shown big); worn (his weapon, an ornament for a companion); shops (each seller: one thing bought, one sold);
## equip (a weapon and clothes bought from the smith, "Equip?" answered with yes and with no);
## jobs (one is taken, looked at again); map (by its button, the hand, the floors, and back);
## records (the phonograph in Jack's own house: one put in, played, and taken out again)
## ONLY=person,person in the environment: these sellers alone. HOURS=number: so many are tried, not 24. PICTURES=FOLDER, in a window: a picture of each page.

const HANDS := ["buttons", "stick", "keys"]
const CASES := ["items", "worn", "shops", "equip", "jobs", "map", "records"]
const HERB := 823                  # heals one
const RECORD := 723                # the opening theme
const PHONOGRAPH := 103            # script of the floor before it, room 2f2
const MONEY := 200000
const SMITH := 112                 # sells weapons and clothes
const EQUIP := 0x19a               # the paper of "Equip?" (ShopPutOn_Build)
const EQUIP_AT := Vector2(-28, 76) # where 19a and the coming in (19c) put its first piece, by the disc
const FRIEND := 0x0d               # value of a person: is he a friend
var hours_tried := maxi(int(OS.get_environment("HOURS")), 0)  # 0 = a whole day

var wrong := 0                     # tests that failed
var data := ""
var says := false
var _read: PackedStringArray = []  # what the seller of now has said
var folder := OS.get_environment("PICTURES")


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## All cases that are asked for, with all hands that are.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	PortSettings.kept_in = "user://by_hand_pages_settings.json"
	PortSave.folder = "user://by_hand_pages"             # its own saved games
	PortSave.cards = "user://no_card"
	await process_frame
	var args := OS.get_cmdline_user_args()
	says = "say" in args
	var cases := CASES.filter(func(c: String) -> bool: return c in args)
	var sorts := HANDS.filter(func(h: String) -> bool: return h in args)
	for c: String in cases if cases else CASES:
		for h: String in sorts if sorts else ["buttons", "keys"]:
			var p := PortByHand.of(self, HANDS.find(h))
			p.says = says
			await call("_" + c, p)
			p.hands.rest()
			wrong += p.troubles.size() + p.ends.size()
			for n in root.get_children():
				if n is PortField:
					n.queue_free()
			await process_frame
			await process_frame
	print("by_hand_pages_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A game in this room, free to walk.
func _new(p: PortByHand, room: String) -> PortField:
	var f := PortField.new()
	root.add_child(f)
	f.fights = true
	f.set_meta("pages", true)
	f.start(data, Mods.new("", true), room, 1)
	f.hand_out()
	f.state.party = [[2, 0], [3, 0]]
	PortRecords.set_value(f.state, data, 1, 0x06, MONEY)
	for i in 400:
		if f.may_open_menu():
			break
		await p.round_()
	return f


## A picture of what is up, if they are wanted.
func _look(what: String) -> void:
	if folder and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(folder.path_join(what + ".png"))


## Out of all pages, one press after the other.
func _out(p: PortByHand) -> bool:
	for i in 30:
		if not p.page():
			return true
		await p.tap("circle")
		await p.round_(15)
	return false


## The menu, and in it the entry that begins with this word. null = it does not come.
func _entry(p: PortByHand, f: PortField, word: String) -> PortPage:
	await p.tap("triangle")
	await p.round_(30)
	var m := f.page as PortMenu
	if not m:
		_say(false, "menu with the %s: it does not open" % _hands(p))
		return null
	await p.picks(m, PortByHand.line_of(m, word))
	await p.round_(30)
	if word == "Status":                                 # first whose
		await p.tap("cross")
		await p.round_(30)
	return p.page() if p.page() != m else null


## Name of his hands.
func _hands(p: PortByHand) -> String:
	return PortHands.NAMES[p.hands.sort]


## How many of a thing Jack carries.
func _has(f: PortField, n: int) -> int:
	return int(f.state.things.get(1, {}).get(n, 0))


## Things: sorted, one for a companion, one thrown away, one shown big, the four signs and the important ones.
func _items(p: PortByHand) -> void:
	var name_of := "items with the " + _hands(p)
	var f := await _new(p, "a3")
	for n: int in [837, HERB, 829, 838]:
		PortBag.add(f.state, data, 1, n, 5)
	PortRecords.of(f.state, data, 2)["hp"] = 1
	var page := await _entry(p, f, "Items") as PortItemsPage
	_say(page != null, "%s: the page comes" % name_of)
	if not page:
		return
	await _look("items_" + _hands(p).replace(" ", "_"))
	var order := func() -> Array: return page._shown.map(func(e: Array) -> int: return e[0])
	var before: Array = order.call()
	await p.tap("select")
	await p.round_(20)
	var after: Array = order.call()
	_say(after != before and after.size() == before.size(), "%s: sorted: %s, before %s" % [name_of, after, before])
	await p.tap("square")
	await p.round_(40)
	_say(p.page() is PortBigPage, "%s: shown big" % name_of)
	await p.tap("circle")
	await p.round_(20)
	_say(p.page() == page, "%s: and back" % name_of)
	var had := _has(f, HERB)
	await p.picks(page, order.call().find(HERB))
	await p.round_(20)
	await p.picks(p.page(), 0)                           # "Use"
	await p.round_(30)
	var whom := p.page() as PortWhomPage
	_say(whom != null, "%s: a herb: asks for whom" % name_of)
	if whom:
		await p.picks(whom, whom.party.find(2))
		await p.round_(20)
		await p.picks(p.page(), 0)                       # "Sure"
		await p.round_(60)
		for i in 10:
			if p.page() == page:
				break
			await p.tap("cross")
			await p.round_(20)
		_say(int(PortRecords.of(f.state, data, 2)["hp"]) > 1 and _has(f, HERB) == had - 1, "%s: the companion has %d HP, %d herbs of %d" % [name_of, PortRecords.of(f.state, data, 2)["hp"], _has(f, HERB), had])
	had = _has(f, 829)
	await p.picks(page, order.call().find(829))
	await p.round_(20)
	await p.picks(p.page(), 1)                           # "Discard"
	for i in 8:                                          # how many, sure?
		if p.page() == page:
			break
		await p.round_(20)
		if p.page() is PortQuestion:
			await p.picks(p.page(), 0)
		else:
			await p.tap("cross")
		await p.round_(20)
	_say(_has(f, 829) < had, "%s: thrown away: %d of %d are left" % [name_of, _has(f, 829), had])
	var tab := page.tab
	await p.tap("R1")
	await p.round_(20)
	_say(page.tab != tab, "%s: the important things" % name_of)
	await p.tap("L1")
	await p.round_(20)
	_say(page.tab == tab, "%s: and back to the common ones" % name_of)
	await p.point("left")
	await p.round_(10)
	_say(page.list == page.tabs, "%s: left leads to the signs" % name_of)
	await p.point("down")
	await p.round_(10)
	_say(page.tab != tab, "%s: another sign, other things" % name_of)
	_say(await _out(p) and f.may_open_menu(), "%s: free again" % name_of)


## What he and a companion wear: another weapon in his hand, an ornament from his bag for the companion, and off again.
func _worn(p: PortByHand) -> void:
	var name_of := "worn with the " + _hands(p)
	var f := await _new(p, "a3")
	var ornament := 0
	var other := 0                                       # a weapon he does not hold
	for n in range(1, 1200):
		var t := PortBag.thing(data, n)
		if not ornament and not PortBag.important(data, n) and int(t.get("kind", 0)) == int(PortStatusPage.LINES[-1]):
			ornament = n
		if not other and int(t.get("kind", 0)) == 1 and not f.state.worn[1].has(n):
			other = n
	PortBag.add(f.state, data, 1, ornament, 1)
	PortBag.add(f.state, data, 1, other, 1)
	var page := await _entry(p, f, "Status") as PortStatusPage
	_say(page != null, "%s: the page comes" % name_of)
	if not page:
		return
	await p.picks(page, page._what.find([PortStatusPage.THING, 0]))
	await p.round_(20)
	_say(page.list == page._box, "%s: what fits his hand is listed" % name_of)
	await p.picks(page, page._fits.find(other))
	await p.round_(20)
	_say(f.state.worn[1].has(other), "%s: he holds the other weapon (%d): %s" % [name_of, other, f.state.worn[1]])
	await p.tap("R1")
	await p.round_(30)
	_say(page._who() == 2, "%s: R1 leads to the companion" % name_of)
	await _look("worn_" + _hands(p).replace(" ", "_"))
	var line := -1
	for i in page._what.size():
		if page._what[i][0] == PortStatusPage.THING and page._may_change(page._what[i][1]):
			line = i
	_say(line >= 0, "%s: he has a line for ornaments" % name_of)
	if line >= 0:
		await p.picks(page, line)
		await p.round_(20)
		var at := page._fits.find(ornament)
		_say(page.list == page._box and at >= 0, "%s: the ornament %d is offered: %s" % [name_of, ornament, page._fits])
		if at >= 0:
			await p.picks(page, at)
			await p.round_(20)
			_say(page._line() == ornament and _has(f, ornament) == 0, "%s: he wears it" % name_of)
			await p.tap("cross")
			await p.round_(20)
			await p.picks(page, page._fits.find(ornament))
			await p.round_(20)
			_say(page._line() == 0 and _has(f, ornament) == 1, "%s: and gives it back" % name_of)
	_say(await _out(p) and f.may_open_menu(), "%s: free again" % name_of)


## Somewhere round him from where he can be talked to.
func _stand_by(p: PortByHand, f: PortField, one: PortPeople.One) -> bool:
	for far in [130, 200, 270]:
		for i in 8:
			var way := one.actor.heading + i * PI / 4
			f.jack.enter(f.ground, one.actor.at + Vector3(sin(way), 0, cos(way)) * far, way + PI)
			await p.round_(2)
			if not one.actor:                            # he has gone on meanwhile
				return false
			if f.people.whom_to_talk_to() == one:
				return true
	return false


## In Jack's own house, before the phonograph: a record is put in, played and taken out, each time by the question it asks.
func _records(p: PortByHand) -> void:
	var name_of := "records with the %s" % _hands(p)
	var f := await _new(p, "2f2")
	PortBag.add(f.state, data, 1, RECORD, 1)
	var before: Vector3 = _floors(f).get(PHONOGRAPH, Vector3.INF)
	_say(before != Vector3.INF, "%s: there is a floor before the phonograph" % name_of)
	for line: String in ["Insert", "Play", "Remove"]:
		var pages := 0
		p.asked.clear()
		p.answers = {"": [line, "Cancel"]}
		for i in 8:
			f.jack.enter(f.ground, before, i * PI / 4)
			await p.round_(4)
			await p.tap("circle")
			await p.round_(10)
			if not f.may_open_menu():
				break
		for k in 600:
			var page := p.page()
			if page is PortBoxPage and pages == 0 and page._shown:
				pages += 1
				await p.round_(20)
				await _look("records_" + line)
				for i in page._shown.size():
					if page._shown[page.list.at][0] == RECORD:
						break
					await p.point("down")
				_say(page._shown[page.list.at][0] == RECORD, "%s: %s: the record is on the list" % [name_of, line])
				await p.tap("cross")
				await p.round_(20)
			elif page:
				await p.leaves(page)
			elif f.may_open_menu():
				break
			else:
				await p.goes_on()
		var own: int = f.state.things[1].get(RECORD, 0)
		var inside: int = f.state.things.get(PortGoods.PHONOGRAPH, {}).get(RECORD, 0)
		_say(pages == 1 and [own, inside] == ([1, 0] if line == "Remove" else [0, 1]), "%s: %s: he has %d, the phonograph %d; questions %s" % [name_of, line, own, inside, p.asked])
		_say(f.may_open_menu(), "%s: %s: free again; %s" % [name_of, line, p.where()])


## Number of a script -> a place on the floor that starts it.
func _floors(f: PortField) -> Dictionary:
	var got := {}
	for p: Dictionary in f.ground.pieces:
		if p.layer != 1:
			continue
		for c: PackedFloat32Array in p.tri:
			var at: Vector3 = Vector3(c[0] + c[3] + c[6], c[1] + c[4] + c[7], c[2] + c[5] + c[8]) / 3 + p.shift
			var numbers := f.ground.areas(at)
			while numbers:
				if numbers & 255:
					got[numbers & 255] = at
				numbers >>= 8
	return got


## Everybody who has things to sell: found at the hour he is there, talked to, one thing bought and one sold. ONLY=165,186:5 in the environment: only these, the second with his plan 5.
func _shops(p: PortByHand) -> void:
	var f := await _new(p, "a3")
	var sellers := []                                    # all who ever ask "Buy" or "Sell"
	for who: int in f.people.ones:
		var file := data.path_join("scripts/people/%d.json" % who)
		if FileAccess.file_exists(file):
			var text := FileAccess.get_file_as_string(file)
			if text.contains("\"Buy\\n") or text.contains("\"Sell\\n"):
				sellers.append(who)
	sellers.sort()
	var only := OS.get_environment("ONLY").split(",", false)
	if only:
		sellers = Array(only).map(func(x: String) -> int: return int(x.get_slice(":", 0)))
	print("sellers: %s" % [sellers])
	for i in sellers.size():
		var one: PortPeople.One = f.people.ones[sellers[i]]
		if only and ":" in only[i]:                      # a plan of a later time of the story
			one.weight = 0
			f.people.give_plan(one, int(only[i].get_slice(":", 1)), 0)
			print("%d with plan %d" % [one.id, one.number])
		await _shop(p, f, one.id)


## The clock is set to this hour of the day, and everybody is where his plan has him by then.
func _set_hour(f: PortField, hour: int) -> void:
	f.state.clock = f.state.clock / PortState.DAY * PortState.DAY + hour * PortState.HOUR
	f.people.follow_clock(true)


## One of them: from noon on he is looked for every hour and talked to until he trades, once in each part of his day; at home he only chats.
func _shop(p: PortByHand, f: PortField, who: int) -> void:
	var name_of := "%s (%d) with the %s" % [PortMenu.name_of(data, who), who, _hands(p)]
	var one: PortPeople.One = f.people.ones[who]
	var met := 0
	var tried := {}                                      # parts of his day he was talked to in
	_read.clear()
	for i in (hours_tried if hours_tried else 24):
		_set_hour(f, (12 + i) % 24)
		var part := [one.room, one.kind, one.piece]
		if not tried.has(part) and one.room > 0 and f.enter("%x" % one.room, 1):
			tried[part] = true
			await p.round_(40)
			for k in 200:
				if f.may_open_menu():
					break
				await p.goes_on()
			for k in 60:                                 # who is late does not answer
				if f.people.temper(one) != 3:
					break
				await p.round_(10)
			for turn in 2:                               # the first time he may only say who he is
				if not one.actor or not one.actor.shown or not await _stand_by(p, f, one):
					break
				met += 1
				var done := await _talk(p, f, one, name_of)
				_say(f.may_open_menu(), "%s, room %x, %s: free again; %s" % [name_of, one.room, f.state.hour_text(), p.where()])
				if done:
					_say(done.values().all(func(t: Array) -> bool: return t[0]), "%s, room %x, %s: %s" % [name_of, one.room, f.state.hour_text(), done])
					return
				await p.round_(60)
	print("       %s: no trade in a whole day, met %d times, last in room %x; said %s" % [name_of, met, one.room, _read])
	if not f.people.value(who, FRIEND):                  # some open only for a friend
		f.people.set_value(who, FRIEND, 1)
		print("       and now as a friend of Jack")
		await _shop(p, f, who)


## Talks to him, buys and sells what he offers. Kind of page -> [as it should be, what happened]
func _talk(p: PortByHand, f: PortField, one: PortPeople.One, name_of: String) -> Dictionary:
	PortRecords.of(f.state, data, 1)["money"] = MONEY
	for n: int in f.state.things[1].keys():              # room for what he buys, and something to sell
		if not f.state.worn[1].has(n) and not PortBag.important(data, n):
			f.state.things[1].erase(n)
	PortBag.add(f.state, data, 1, HERB, 5)
	p.asked.clear()
	p.answers = {"Buy\nNo": ["Buy", 0], "Buy\nQuit": ["Buy", 0], "Forge": ["Buy", "Sell", "Forge", 0], "Buy": ["Buy", "Sell", 0], "Sell": ["Sell", 0], "": [0]}
	for i in 4:                                          # he may turn away in the very round
		await p.tap("circle")
		await p.round_(20)
		if not f.may_open_menu():
			break
		if not one.actor or not await _stand_by(p, f, one):
			break
	var done := {}
	var since := p.rounds
	while p.rounds < since + 4000:
		var page := p.page()
		if page is PortForgePage and not done.has("forge"):
			done["forge"] = await _forge(p, f, page)
		elif page is PortShopPage and not page is PortForgePage and not done.has(page.how):
			var how: int = page.how
			done[how] = await _trade(p, f, page)
		elif page is PortReelsPage:                          # a ticket of the lottery: each press stops a reel
			done["reels"] = [true, "played"]
			await p.tap("cross")
			await p.round_(20)
		elif page:
			await p.leaves(page)
			await p.round_(10)
		elif p.rounds > since + 60 and f.may_open_menu():
			break
		else:
			var m := f.people.message
			if m.up and m._pages:
				var words := str(m._pages[m._page].get("text", "")).replace("\n", " ").left(70)
				if not words in _read:
					_read.append(words)
			await p.goes_on()
	if says and p.asked:
		print("       %s: questions %s" % [name_of, p.asked.map(func(a: Array) -> String: return str(a[0]).replace("\n", " | "))])
	return done


## One thing changes hands. [as it should be, what happened]
func _trade(p: PortByHand, f: PortField, page: PortShopPage) -> Array:
	await p.round_(40)
	var line := page.list.texts.find_custom(func(t: Array) -> bool: return t[2])
	if line < 0:
		await p.tap("circle")
		return [true, "nothing he could buy in %d lines" % page._lines.size()]
	var one: Dictionary = page._lines[line]
	var had := _has(f, one.thing)
	var money := int(PortRecords.of(f.state, data, 1)["money"])
	var how := page.how
	await _look("shop_%d_%d" % [page.seller, how])
	await p.picks(page, line)
	for i in 8:
		await p.round_(20)
		if p.page() == page:
			break
		if p.page() is PortQuestion:
			await p.picks(p.page(), 0)
		else:
			await p.tap("cross")
	var sign := 1 if how == PortGoods.BUY else -1
	var now := _has(f, one.thing)
	var left := int(PortRecords.of(f.state, data, 1)["money"])
	await p.tap("circle")
	return [now == had + sign and left == money - sign * int(one.price), "%s for %d: %d > %d, money %d > %d" % [PortBag.thing(data, one.thing).name, one.price, had, now, money, left]]


## Weapons and clothes with room for them in the bag: how many, "Continue?", "Equip?" once with yes and once with no, all by presses. The page is opened for him, not by a talk: `shops` does that.
func _equip(p: PortByHand) -> void:
	var f := await _new(p, "a3")
	f._show_page(PortShopPage.open(f, PortGoods.BUY, SMITH, 1), func(_answer: Variant) -> void: pass)
	await p.round_(40)
	var page := p.page() as PortShopPage
	for kind: int in [1, 2]:                              # weapon, clothes
		for answer: int in [0, 1]:                       # Yes, No
			var name_of := "equip with the %s, %s, %s" % [_hands(p), "weapon" if kind == 1 else "clothes", "no" if answer else "yes"]
			var line := range(page._lines.size()).filter(func(i: int) -> bool: return page.list.texts[i][2] and not f.state.worn_by(1).has(page._lines[i].thing) and int(PortBag.thing(data, page._lines[i].thing).kind) == kind)
			if not line:
				_say(false, "%s: he sells nothing of the kind" % name_of)
				continue
			var one: Dictionary = page._lines[line[0]]
			var n: int = one.thing
			var had := _has(f, n)
			var wore := f.state.worn_by(1).duplicate()
			var money := int(PortRecords.of(f.state, data, 1)["money"])
			await p.picks(page, line[0])
			await p.round_(20)
			_say(p.page() is PortHowMany, "%s: how many" % name_of)
			await p.tap("cross")
			await p.round_(20)
			var sure := p.page() as PortQuestion
			_say(sure != null and sure.style == "shop", "%s: then \"Continue?\"" % name_of)
			if not sure:
				continue
			await p.picks(sure, 0)
			for i in 300:                                # the money runs first
				if p.page() is PortQuestion and p.page() != sure:
					break
				await p.round_()
			var asks := p.page() as PortQuestion
			if not asks:
				_say(false, "%s: \"Equip?\" does not come" % name_of)
				continue
			await p.round_(20)
			var paper: Array = asks.picture.things.filter(func(t: PortFlat.Thing) -> bool: return t.built == EQUIP)
			_say(asks.style == "wear" and paper.size() == 1 and not paper[0].moves(0) and paper[0].side == 0 and paper[0].pieces[0].at == EQUIP_AT, "%s: its paper stands at %s" % [name_of, paper[0].pieces[0].at if paper else null])
			await _look("equip_%d_%d_%s" % [kind, answer, _hands(p).replace(" ", "_")])
			await p.picks(asks, answer)
			await p.round_(30)
			var wears := f.state.worn_by(1)
			var same := wears.filter(func(x: int) -> bool: return int(PortBag.thing(data, x).kind) == kind)      # one weapon, one dress
			_say(same == [n] if answer == 0 else wears == wore, "%s: he wears %s, before %s, bought %d" % [name_of, wears, wore, n])
			_say(_has(f, n) == had + 1, "%s: he has %d, before %d" % [name_of, _has(f, n), had])
			_say(int(PortRecords.of(f.state, data, 1)["money"]) == money - int(one.price), "%s: money %d less %d is %d" % [name_of, money, one.price, int(PortRecords.of(f.state, data, 1)["money"])])
			var back: bool = p.page() == page and page.list.at == line[0]
			await p.point("down")
			_say(back and page.list.at == (line[0] + 1) % page.list.texts.size(), "%s: the hand is back in the list and goes on" % name_of)
	_say(await _out(p) and f.may_open_menu(), "equip with the %s: free again" % _hands(p))


## The smith raises the weapon of the first companion by a step. [as it should be, what happened]
func _forge(p: PortByHand, f: PortField, page: PortForgePage) -> Array:
	await p.round_(40)
	var who: int = page._people[0]
	var step := PortForge.step(f.state, who)
	var price := PortForge.price(f.state, data, who)
	var money := PortGoods.money(f.state, data, 1)
	await _look("forge_%d" % page.seller)
	await p.picks(page, 0)
	for i in 8:
		await p.round_(20)
		if p.page() == page:
			break
		await p.picks(p.page(), 0)
	await _look("forged_%d" % page.seller)
	var now := [PortForge.step(f.state, who), PortGoods.money(f.state, data, 1)]
	await p.tap("circle")
	return [now == [step + 1, money - price], "weapon of %s: +%d > +%d, money %d > %d" % [PortMenu.name_of(data, who), step, now[0], money, now[1]]]


## The board of the guild: a job is taken, and then only its sheet comes.
func _jobs(p: PortByHand) -> void:
	var name_of := "jobs with the " + _hands(p)
	var f := await _new(p, "a3")
	for n in [1, 2, 3]:
		f.state.set_flag(PortJobPage.STATE + 2 * (n - 1), 1, 1)
	f._job_page()                                        # the one thing that is not pressed: a script opens it
	await p.round_(80)
	var page := p.page() as PortJobPage
	_say(page != null, "%s: the list comes" % name_of)
	if not page:
		return
	await _look("jobs_" + _hands(p).replace(" ", "_"))
	await p.picks(page, 1)
	await p.round_(40)
	await p.picks(p.page(), 1)                           # "No"
	await p.round_(40)
	_say(p.page() == page and not f.state.vars[PortJobPage.TAKEN], "%s: not taken after no" % name_of)
	await p.picks(page, 1)
	await p.round_(40)
	await p.picks(p.page(), 0)
	await p.round_(40)
	_say(not p.page() and f.state.vars[PortJobPage.TAKEN] == 2 and f.people._windows[1] == 1, "%s: job %d taken" % [name_of, f.state.vars[PortJobPage.TAKEN]])
	f._job_page()
	await p.round_(20)
	await p.tap("cross")
	await p.round_(10)
	_say(p.page() is PortJobPage, "%s: its sheet stays for a second" % name_of)
	await p.round_(60)
	await p.tap("cross")
	await p.round_(30)
	_say(not p.page(), "%s: then cross closes it" % name_of)


## The map by its button: the hand goes where it is pushed, the floors change, L1 leads back to himself, R1 and circle close it.
func _map(p: PortByHand) -> void:
	var f := await _new(p, "a3")
	for room: String in ["a3", "142"]:
		var name_of := "map in room %s with the %s" % [room, _hands(p)]
		f.enter(room, 1)
		await p.round_(60)
		for k in 200:
			if f.may_open_menu():
				break
			await p.goes_on()
		await p.tap("R1")
		await p.round_(60)
		var m := p.page() as PortMap
		_say(m != null, "%s: it opens; place %d" % [name_of, f.state.vars[PortMap.HERE]])
		if not m:
			continue
		await _look("map_%s_%s" % [room, _hands(p).replace(" ", "_")])
		var was := m.hand_at
		p.hands.walk(Vector2(1, 0))
		await p.round_(40)
		p.hands.walk(Vector2.ZERO)
		_say(m.hand_at.x > was.x + 20, "%s (%s): the hand goes: %s > %s" % [name_of, m.which, was, m.hand_at])
		if m.which == "floors":
			var level := m.level
			while m._go:                                     # it still snaps to a sign: no button counts (MenuFree_Update 0031c220)
				await p.round_()
			if p.hands.sort == PortHands.STICK:              # the stick leads the hand; the floors are for the buttons
				await p.tap("up")
			else:
				await p.point("up")
			await p.round_(40)
			_say(m.level != level, "%s: another floor: %d > %d" % [name_of, level, m.level])
		if m.own:
			await p.tap("L1")
			await p.round_(40)
			_say(m.hand_at.distance_to(was) < 30, "%s: L1 leads back to himself: %s, before %s" % [name_of, m.hand_at, was])
		await p.tap("circle")
		await p.round_(60)
		_say(not p.page() and f.may_open_menu(), "%s: circle closes it" % name_of)
		await p.tap("R1")
		await p.round_(60)
		await p.tap("R1")
		await p.round_(60)
		_say(not p.page() and f.may_open_menu(), "%s: R1 opens and closes it" % name_of)
