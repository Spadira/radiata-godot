extends "res://port/rooms_check.gd"
## The lottery with four reels: how often one wins, and one game won, one lost and one left alone at each of the four sellers, through their own scripts.
## godot --headless -s port/reels_check.gd -- [chance] [ROOM ..]        with "look FOLDER" in a window: pictures of it

const GAMES := 400000              # drawn for the chance
const SELLERS := [["2a8", 114, 12.0, 10, 1000], ["333", 132, 15.0, 100, 10000], ["230", 284, 12.0, 50, 5000], ["106", 190, 14.0, 10, 1000]]      # room, person, hour, stake, prize


## Chance first, then the sellers.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	if not args or "chance" in args:
		_chance(false, 128.0)
		_chance(true, 72.0)
	for s: Array in SELLERS:
		if not args or s[0] in args:
			for wins: bool in [true, false]:
				await _play(s, wins)
	if args.size() == 2 and args[0] == "look":
		await _look(args[1])
	print(preload("res://port/verdict.gd").line("reels_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Many games with a fixed seed: one in so many is won, each sign as often as the others.
func _chance(lucky: bool, one_in: float) -> void:
	var state := PortState.new()
	var chance := RandomNumberGenerator.new()
	chance.seed = 20
	var won := 0
	var by_sign := [0, 0, 0, 0]
	for i in GAMES:
		var g := PortReels.begin(state, lucky, chance)
		if g.all_at_once(state) != PortReels.LOST:
			won += 1
			by_sign[g.signs[g.drawn[0]]] += 1
	var hoped := GAMES / one_in
	var may := 4 * sqrt(hoped)
	print("       %d of %d won, one in %.1f; by sign %s" % [won, GAMES, float(GAMES) / won, by_sign])
	tell("one game in %d is won%s" % [one_in, ", with a lucky thing" if lucky else ""], absf(won - hoped) < may, true)
	tell("       each sign as often", by_sign.all(func(n: int) -> bool: return absf(n - hoped / 4) < 4 * sqrt(hoped / 4)), true)
	tell("       games and wins are counted", [state.vars[PortReels.GAMES], state.vars[PortReels.WINS]], [GAMES, won])


## A seed with which the first game ends like this.
func _seed(wins: bool) -> int:
	for n in range(1, 5000):
		var chance := RandomNumberGenerator.new()
		chance.seed = n
		if (PortReels.begin(PortState.new(), false, chance).all_at_once(PortState.new()) != PortReels.LOST) == wins:
			return n
	return 0


## Goes to a seller, buys a ticket and plays; tries to leave in the middle.
func _play(s: Array, wins: bool) -> void:
	if not await open(s[0], 1, [], s[2]):
		return
	field.set_meta("pages", true)
	PortReelsPage.chance = RandomNumberGenerator.new()
	PortReelsPage.chance.seed = _seed(wins)
	var called := "%s in %s, %s" % [s[1], s[0], "won" if wins else "lost"]
	await play(300, at_leisure)
	var one: PortPeople.One = field.people.ones[s[1]]
	if not one.actor or not one.actor.shown:
		tell(called + ": the seller is there", false, true)
		return
	_purse()["money"] = 500
	var games: int = field.state.vars[PortReels.GAMES]
	await play(900, func() -> bool: return stand_before(one))      # who only just sits down answers nobody yet
	field.press_talk()
	var bought := false
	var paid := 0
	for i in 3000:                                           # up to the question, "yes", and the reels
		await play(1)
		var m := field.people.message
		if field.page is PortReelsPage:
			break
		if m.up and m._choices() > 1:
			if not bought:
				bought = true
				await answer(1)
		elif m.up and i % 20 == 0:
			field._talk = true
	var p := field.page as PortReelsPage
	paid = 500 - int(_purse()["money"])
	tell(called + ": the reels come, the ticket is paid", [p != null, paid], [true, s[3]])
	if not p:
		print("       he is doing %d, Jack stands at %s" % [field.people.value(s[1], 0x11), field.jack.at.round()])
		return
	p.act("no")
	p.act("triangle")
	await _rounds(30)
	for i in 5:
		p.act("yes")
		if i < 4:
			tell("       reel %d stands" % (i + 1), p.game.drawn.size(), i + 1)
			p.act("no")
			p.act("yes")                                     # too early, as long as it moves
			if p.picture:
				tell("       and no other while it moves", p.game.drawn.size(), i + 1)
		await _rounds(30)
	await _rounds(90)
	tell("       the page has gone", field.page == null, true)
	var asked := false
	for i in 3000:                                           # what the seller says to it, up to the next question
		await play(1)
		var m := field.people.message
		if m.up and m._choices() > 1:
			asked = true
			break
		if m.up and i % 20 == 0:
			field._talk = true
	tell("       the prize is paid once, and he asks again", [int(_purse()["money"]), asked], [500 - s[3] + (s[4] if wins else 0), true])
	tell("       counted", [field.state.vars[PortReels.GAMES] - games, field.state.vars[PortReels.WINS]], [1, 1 if wins else 0])
	await answer(2)
	for i in 1500:
		await play(1)
		field._talk = field.people.message.up and i % 20 == 0
		if at_leisure() and not field.state.flags[0]:
			break
	tell("       and lets him go", [at_leisure(), int(_purse()["money"])], [true, 500 - s[3] + (s[4] if wins else 0)])


## The record with the money of whoever leads.
func _purse() -> Dictionary:
	return field.state.records[field.state.leads]


## So many rounds of the page, which goes by real time.
func _rounds(n: int) -> void:
	for i in n:
		if field.page:
			field.page._process(1.0 / 60)
			if field.page and field.page.picture:
				field.page.picture._process(1.0 / 60)
	await process_frame


## Pictures: coming, one reel, all, and the plate, over the seller's room.
func _look(folder: String) -> void:
	if not await open(SELLERS[0][0], 1, [], SELLERS[0][2]):
		return
	PortReelsPage.chance = RandomNumberGenerator.new()
	PortReelsPage.chance.seed = _seed(true)
	field.set_meta("pages", true)
	field._reels_page()
	var p := field.page as PortReelsPage
	for name_: String in ["comes", "one", "two", "three", "four", "won"]:
		while name_ != "comes" and p.picture.busy():
			await process_frame
		if name_ != "comes":
			p.act("yes")
		for i in 12 if name_ == "one" else 24 if name_ == "won" else 40:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(folder.path_join("reels_%s.png" % name_))
