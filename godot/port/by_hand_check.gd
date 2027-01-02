extends SceneTree
## Everything where the game waits for the player, done with real presses only: once with the direction buttons of a controller, once with its stick, once with the keyboard (PortHands).
## Other checks set answers and orders directly and so cannot see whether a button arrives.
##   --headless --fixed-fps 60 -s port/by_hand_check.gd -- [CASE ..] [buttons] [stick] [keys] [say] [seed=N] [strikes=N]      all cases and all three hands without words
## seed=N: the fight rolls the same dice again; a fight that fails says which N it had
## strikes=N: so many volty attacks in the fight, each with the walk behind it
## CASE: title; fight (a thing, a volty attack, the result); ganz, jarvis, links (the lessons of the story);
## bed (saves in the bed); book (one lesson of the book for each kind of weapon); smith (he buys and has something forged); trial (a full bag after a fight); asks (questions of all kinds);
## heard (pages that look at a button themselves hear it while the hand is still on its way);
## mouse (the pause and the result of a fight go on by clicks alone; pages and title by mouse: controls_check)

const WHERE := 0x142               # room of the fight
const FOE := 1020                  # creature
const LIMIT := 60000               # rounds one case may take
const HANDS := ["buttons", "stick", "keys"]
const CASES := ["title", "fight", "ganz", "jarvis", "links", "bed", "book", "won", "smith", "trial", "asks", "mouse", "heard"]
## scene, script and the answers that are wanted there (PortByHand._wanted): two, three and four of them, in a talk and in the window of questions, with the choice of sides.
## [] = nothing is asked, only a note has to be taken away: so the endings
const ASKS := [[419, 1, [0]], [420, 1, [0]], [430, 1, [0]], [431, 3, [0, 1]], [508, 2, [0]], [516, 2, [0, 1]], [701, 1, [0]], [753, 4, [0]], [800, 5, [-1]],
	[656, 5, []], [754, 6, []], [758, 1, []]]
## the scene, the next one after its fight, and which lines are taken at questions
const LESSONS := {
	ganz = [500, 7, {"What do": [1, 2, 3, 4, 5, 0], "Next is": [1, 2, 3, 4, 5, 0], "next": [1, 2, 3, 4, 5, 0]}],
	jarvis = [506, 14, {"What do": [1, 2, 0], "Next is": [1, 2, 0], "next": [1, 2, 0]}],
	links = [513, 8, {"What do": [1, 2, 0], "Next is": [1, 2, 0], "next": [1, 2, 0]}],
}

var wrong := 0                     # tests that failed
var data := ""
var says := false
var luck := 0                      # seed of the dice of the fight
var strikes := 1                   # volty attacks in the fight


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## All cases that are asked for, with all hands.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	PortSave.folder = "user://by_hand"                   # its own saved games
	DirAccess.make_dir_recursive_absolute(PortSave.folder)
	for file in DirAccess.get_files_at(PortSave.folder):
		DirAccess.remove_absolute(PortSave.folder.path_join(file))
	await process_frame
	var args := OS.get_cmdline_user_args()
	says = "say" in args
	luck = randi() % 100000
	for a in args:
		if a.begins_with("seed="):
			luck = int(a.trim_prefix("seed="))
		if a.begins_with("strikes="):
			strikes = int(a.trim_prefix("strikes="))
	var cases := CASES.filter(func(c: String) -> bool: return c in args)
	var sorts := HANDS.filter(func(h: String) -> bool: return h in args)
	for c: String in cases if cases else CASES:
		for h: String in sorts if sorts else HANDS:
			var p := PortByHand.of(self, HANDS.find(h))
			p.says = says
			await call("_" + c, p)
			p.hands.rest()
			wrong += p.troubles.size() + p.ends.size()
			for n in root.get_children():
				if n is PortField or n is PortTitle:
					n.queue_free()
			await process_frame
			await process_frame
	print("by_hand_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A game in this room.
func _new(room: String) -> PortField:
	var f := PortField.new()
	root.add_child(f)
	f.fights = true
	f.set_meta("pages", true)
	f.start(data, Mods.new("", true), room, 1)
	return f


## A scene with a lesson, from its first word until the lesson is over and the scene goes on.
func _lesson(p: PortByHand, name_of: String) -> void:
	var l: Array = LESSONS[name_of]
	p.answers = (l[2] as Dictionary).duplicate(true)
	var f := _new("a3")
	f.hand_out()                                         # as a new game does it: the list of links is in it
	await p.round_(5)
	f.people.play_scene(l[0], l[1])
	var fought := false
	while p.rounds < LIMIT and not p.ends:
		fought = fought or f.fight != null
		if fought and not f.fight:
			break
		await p.goes_on()
	print("    %s with the %s: %d rounds, %d questions: %s" % [name_of, PortHands.NAMES[p.hands.sort], p.rounds, p.asked.size(), p.asked.map(func(a: Array) -> String: return "%s %d/%d" % [str(a[0]).left(14).replace("\n", " "), a[1], a[3]])])
	_say(fought and not f.fight, "%s with the %s: the lesson is over%s" % [name_of, PortHands.NAMES[p.hands.sort], "" if fought and not f.fight else "; " + p.where()])


## Ganz: attack, guard, things, ailments.
func _ganz(p: PortByHand) -> void:
	await _lesson(p, "ganz")


## Jarvis: commands.
func _jarvis(p: PortByHand) -> void:
	await _lesson(p, "jarvis")


## Gerald: links.
func _links(p: PortByHand) -> void:
	await _lesson(p, "links")


## Title: into the settings and back, then a new game, until somebody speaks.
func _title(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	PortTitle.open(root, data, Mods.new("", true))
	await p.round_(60)
	for i in 10:
		var note := p.page() as PortQuestion
		if not note:
			break
		await p.tap("cross")
	var t := p.page() as PortTitle
	_say(t != null, "title with the %s: it stands" % name_of)
	if not t:
		return
	await p.picks(t, 3)
	_say(p.page() is PortSettings, "title with the %s: the settings open" % name_of)
	await p.tap("circle")
	await p.round_(30)
	_say(p.page() == t, "title with the %s: and close" % name_of)
	await p.picks(t, 1)
	_say(p.page() is PortSettings, "title with the %s: the settings stand before a new game" % name_of)
	await p.tap("up")                                   # to their last line
	await p.tap("cross")
	for i in 300:
		if p.field() and p.field().people.show and p.field().people.show.film:
			break
		await p.round_()
	await p.tap("start")
	await p.round_(40)
	var at := p.field().people.show._film_time() if p.field() else 0.0
	_say(p.page() is PortPause and p.field().people.show.film > 0, "title with the %s: start pauses the first film" % name_of)      # a wish of the player: from there it can be skipped (2110)
	await p.round_(60)
	_say(p.field() != null and p.field().people.show._film_time() == at, "title with the %s: it stands meanwhile" % name_of)
	await p.tap("start")
	await p.round_(60)
	_say(p.field() != null and not p.page() and p.field().people.show._film_time() > at, "title with the %s: start again lets it go on" % name_of)
	while p.rounds < 20000 and not p.ends and not (p.field() and p.field().people.message.up):
		await p.goes_on()
	_say(p.field() != null and p.field().people.message.up, "title with the %s: a new game, somebody speaks after %d rounds" % [name_of, p.rounds])


## A fight against two creatures: a thing from the menu, a volty attack, blows to the end, and the result. Things, gauge and what he has learned are given before.
func _fight(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	seed(luck)
	var f := _new("a3")
	f.hand_out()
	f.state.party.append([2, 0])
	for n in [PortFightMenu.COMMANDS, PortFightMenu.LEARNED + PortOrders.BACK_AWAY]:
		f.state.flags[n] = 1
	for n in range(1, 5):
		f.state.flags[PortVolty.LEARNED + n] = 1
	f.state.things.get_or_add(1, {})[PortByHand.HERB] = 3
	f.people.days.back = f.people.room
	f.people.days.fight = {room = WHERE, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	for i in 2:
		f.people.days.against(FOE, i, PackedInt64Array([160 + i, 20, 1]))
	f.people.days.fighting = true
	while p.rounds < 1200 and not (f.fight and f.fight.led and (f.fight.led.actor as PortFighter).state() in [1, 2] and not is_instance_valid(f.zoom)):
		await p.round_()
	if not f.fight:
		_say(false, "fight with the %s: it begins" % name_of)
		return
	var me := f.fight.led.actor as PortFighter
	for i in f.fight.fighters.size():                    # each script has dice of its own
		var brain := (f.fight.fighters[i].actor as PortFighter).brain
		if brain:
			brain.dice.seed = luck + i
	me.values.record["hp"] = maxi(me.values.most_hp() / 2, 1)
	for o in f.fight.fighters:                           # they last until the volty attack
		if o.side != f.fight.led.side:
			o.values.record["hp"] = 9000
			o.values.bonus["hp"] = 9000
	me.volty.points = 0
	var had: int = f.state.things[1][PortByHand.HERB]
	for i in 30:                                         # L1 is refused while he is struck
		await p.tap("L1")
		if f.page:
			break
	var m := f.page as PortFightMenu
	_say(m != null, "fight with the %s: its menu opens" % name_of)
	if m:
		await p.tap("L1")
		_say(m.step == PortFightMenu.WHICH_THING, "fight with the %s: L1 again leads to the things" % name_of)
		await p.picks(m, m._of_line.find(PortByHand.HERB))
		if is_instance_valid(m) and m.step == PortFightMenu.USE_ON:
			await p.picks(m, m._of_line.find(me))
		var showed := false
		for i in 600:
			if not f.fight:
				break
			showed = showed or f.fight.thing != null
			if showed and not f.fight.thing:
				break
			await _any(p, f)
		_say(showed and not (f.fight and f.fight.thing) and f.state.things[1].get(PortByHand.HERB, 0) == had - 1, "fight with the %s: the thing is used, its show ends although every button is pressed" % name_of)
	for i in strikes:
		if f.fight and not me.defeated:
			await _strikes(p, f, me, name_of)
	if f.fight:
		for o in f.fight.fighters:
			if o.side != f.fight.led.side:
				o.values.record["hp"] = mini(int(o.values.record["hp"]), 30)
	while p.rounds < LIMIT and not p.ends and (f.fight or f.showing):
		await p.goes_on()
	_say(not f.fight and not f.showing, "fight with the %s: won and the result is over" % name_of)


## The volty attack: square and cross together, every button during its film, and afterwards he can walk again.
func _strikes(p: PortByHand, f: PortField, me: PortFighter, name_of: String) -> void:
	var filmed := false
	if f.fight.led.actor != me:                          # a press during the show of the thing may have handed the lead on
		me = f.fight.led.actor
	for i in 80:
		if not f.fight or me.defeated or filmed:
			break
		me.volty.points = PortVolty.FULL
		me.values.record["hp"] = me.values.most_hp()
		p.hands.button("square", true)
		p.hands.button("cross", true)
		for k in 20:
			await p.round_()
			filmed = filmed or f.fight and f.fight.blast != null
		p.hands.button("square", false)
		p.hands.button("cross", false)
		await p.round_(20)
	_say(filmed, "fight with the %s: square and cross begin a volty attack" % name_of)
	var since := p.rounds
	var led: Variant = f.fight.led if f.fight else null
	while f.fight and f.fight.blast and p.rounds < since + 6000:
		await _any(p, f)
	_say(not f.fight or not f.fight.blast, "fight with the %s: its film ends after %d rounds although every button is pressed" % [name_of, p.rounds - since])
	await p.round_(60)
	if f.fight and not f.showing and not me.defeated:
		_say(f.fight.led == led, "fight with the %s: L2 and R2 during the film do not hand the lead to somebody else behind it" % name_of)
		me = f.fight.led.actor
		var was := me.at
		var seen: PackedStringArray = [_how(f, me)]
		var far := 0.0
		for i in 16:                                     # a blow may keep him for a while, and a wall one of the ways: four times half a second each way
			p.hands.walk([Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)][i / 4], true)
			for k in 30:
				await p.round_()
				far = maxf(far, me.at.distance_to(was))
				if k % 10 == 9:
					seen.append(_how(f, me))
		if far <= 20:
			print("seed %d, keys down %s, asleep %s\n%s" % [luck, p.hands._keys.keys().map(OS.get_keycode_string), PortPad._asleep, "\n".join(seen)])
		p.hands.walk(Vector2.ZERO, true)
		_say(far > 20, "fight with the %s: behind it he walks again" % name_of)


## Everything that decides whether he walks, in one line: his state and movement, what holds him, who stands around him.
func _how(f: PortField, me: PortFighter) -> String:
	var w := f.fight
	if not w:
		return "  no fight any more"
	var near := w.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor != me and o.actor.shown).map(
		func(o: PortFight.Fighter) -> String: return "%s%d state %d hp %d at %.0f %.0f" % ["with " if o.side == w.led.side else "foe ", o.id, o.actor.state(), o.values.record["hp"], o.actor.at.x - me.at.x, o.actor.at.z - me.at.z])
	return "  at %.0f %.0f state %d move %d time %.0f stick %s hp %d ailment %d forbidden %x led %s | touch %s wall %s plan %d target %s | still %.0f links %d card %s page %s ways %s showing %s film %s | %s" % [
		me.at.x, me.at.z, me.state(), me.moves.now, me.moves.time, w.stick, me.values.record["hp"], me.effects.at_work(), me.forbidden, w.led.actor == me,
		me.touches, me.walls_met, me.plan, me.target != null, w.still, w.links.held, w.card != null, f.page != null, f.link_choice.takes_ways(), f.showing != null, w.blast != null, ", ".join(near)]


## The next button of all; a page that it opens is closed again.
func _any(p: PortByHand, f: PortField) -> void:
	await p.anything()
	for i in 8:
		if not is_instance_valid(f) or not f.page:
			return
		await p.tap("start" if f.page is PortPause else "circle")


## Goes on until the scene leaves him alone, or for so many rounds. true = he is free.
func _until_free(p: PortByHand, f: PortField, most := 12000) -> bool:
	var end := p.rounds + most
	while p.rounds < end and not p.ends and is_instance_valid(f):
		if not f.page and f.may_open_menu():
			return true
		await p.goes_on()
	return false


## In bed: "Save", a place, back, and then the question is left with circle.
func _bed(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	var f := _new("a3")
	f.hand_out()
	await p.round_(10)
	f.people.play_scene(800, 5)
	p.answers = {"Save": ["Save", -1], "Yes": ["Yes"]}
	while p.rounds < 4000 and not f.page:
		await p.goes_on()
	_say(f.page is PortSavePage, "bed with the %s: \"Save\" opens the page" % name_of)
	if not f.page:
		return
	await p.round_(30)
	var before := PortSave.newest()
	await p.point("down")
	await p.tap("cross")
	for i in 10:
		if not p.page() is PortQuestion:
			break
		await p.picks(p.page(), 0)                       # the hand may begin at "No"
	await p.round_(60)
	_say(PortSave.newest() != PortSave.NONE, "bed with the %s: it is saved (newest place %d, before %d)" % [name_of, PortSave.newest(), before])
	_say(await _until_free(p, f), "bed with the %s: he is up again after %d questions" % [name_of, p.asked.size()])


## The first lesson of the book for each kind of weapon: chosen, fought, the result, and free again.
func _book(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	var things: Dictionary = PortKnown.json(data.path_join("battle/things.json"))
	for kind in range(1, 5):
		var f := _new("1fc")
		f.state.clock = int(12.0 * PortState.HOUR)
		f.hand_out()
		for n: String in things:
			if int(things[n]["weapon"]["sort"]) == kind and int(things[n]["weapon"]["strength"]) > 0:
				f.state.things.get_or_add(1, {})[int(n)] = 1
				f.people.days.wear(1, 2, int(n) | 1 << 16)
				break
		await p.round_(60)
		f.people.play_scene(800, 3, false)
		var since := p.rounds
		while p.rounds < since + 3000 and not f.page is PortLessonsPage:
			await p.goes_on()
		var page := f.page as PortLessonsPage
		if not page:
			_say(false, "book with the %s, kind %d: it opens; %s" % [name_of, kind, p.where()])
			f.queue_free()
			await process_frame
			continue
		await p.round_(20)
		await p.tap("cross")
		while p.rounds < since + 6000 and not f.fight:
			await p.goes_on()
		_say(f.fight != null, "book with the %s, kind %d: the first lesson begins" % [name_of, kind])
		_say(await _until_free(p, f), "book with the %s, kind %d: it ends (%d), and he is free" % [name_of, kind, f._result])
		f.queue_free()
		await process_frame


## Presses a button for two rounds and lets it go for one, so that the next press comes while the hand is still on its way.
func _quick(p: PortByHand, b: String) -> void:
	p.hands.in_page = true
	p.hands.button(b, true)
	await p.round_(2)
	p.hands.button(b, false)
	await p.round_(1)


## Waits until this page takes cross, or another button, two seconds at most.
func _ready_for(p: PortByHand, page: PortPage, what := "yes") -> void:
	for i in 120:
		if not page._deaf_to(what):
			return
		await p.round_()


## Buttons that a page looks at itself count while its hand is on the way: L1 on the page of companions, cross once a thing was used, cross at "Save complete." (PartyList_Step, MenuItemWhom_Step, SavePage_CloseMessage).
func _heard(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	var f := _new("a3")
	f.hand_out()
	await p.round_(30)
	var party := PortPartyPage.open(f)
	f._show_page(party)
	await p.round_(60)
	p.hands.way("up" if party.list.at else "down")
	await p.round_(2)
	p.hands.way("")
	var order := party.choice.order
	var on_way := party.picture.travels()
	await _quick(p, "L1")
	_say(on_way and party.choice.order == posmod(order - 1, PortPartyChoice.ORDERS), "heard with the %s: L1 while the hand moves (%s) changes the order, %d to %d" % [name_of, on_way, order, party.choice.order])
	party.close(2)
	await p.round_(30)
	for n: String in PortMenu.things_of(data).things:      # something that heals one
		var t := PortBag.thing(data, int(n))
		if PortUse.can(f.state, data, int(n), false) and int(t.kind) == 7 and not PortUse.for_all(data, int(n)):
			f.state.things.get_or_add(1, {})[int(n)] = 2
			PortRecords.of(f.state, data, 1)["hp"] = 1
			var whom := PortWhomPage.open(f, int(n))
			f._show_page(whom)
			await p.round_(60)
			if not whom.list.texts[0][2]:                # not for him as he is now
				whom.close(false)
				await p.round_(30)
				continue
			await _ready_for(p, whom)
			await p.tap("cross")
			await _ready_for(p, whom.above)
			await _quick(p, "cross")
			on_way = whom.picture.travels()
			var used := whom.worked and not whom.written
			await _quick(p, "cross")
			_say(used and on_way and whom.written, "heard with the %s: thing %s is used (%s), cross while the hand moves (%s) shows the new values at once" % [name_of, n, used, on_way])
			whom.close(true)
			await p.round_(30)
			break
	var save := PortSavePage.to_save(f)
	f._show_page(save)
	await p.round_(60)
	await _ready_for(p, save)
	await p.tap("cross")
	await _ready_for(p, save.above, "up")                # a press while the hand still comes over from the list is lost, as in the original
	await p.point("up")                                  # it begins at "No"
	_say(save.above.list.at == 0, "heard with the %s: up leads from No to Yes" % name_of)
	await _ready_for(p, save.above)
	await _quick(p, "cross")
	var told := save.saved                               # its hand is away while the message stands, so there is no way of it to wait for
	await _quick(p, "cross")
	_say(told and not save.saved, "heard with the %s: \"Save complete.\" (%s) goes with cross at once (%s)" % [name_of, told, not save.saved])


## One lesson of the book for each kind of weapon, "defeat them within ten seconds", by somebody strong enough for it: it is won, the book notes it and opens the next one.
func _won(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	var things: Dictionary = PortKnown.json(data.path_join("battle/things.json"))
	for kind in range(1, 5):
		var f := _new("1fc")
		f.state.clock = int(12.0 * PortState.HOUR)
		f.hand_out()
		PortRecords.give(f.state, data, 1, 3000000)
		var best := 0
		for n: String in things:
			var w: Dictionary = things[n]["weapon"]
			if int(w["sort"]) == kind and (not best or int(w["strength"]) > int(things[str(best)]["weapon"]["strength"])):
				best = int(n)
		f.state.things.get_or_add(1, {})[best] = 1
		f.people.days.wear(1, 2, best | 1 << 16)
		var lesson := 0 if kind in [1, 3] else 1             # with the other two the first asks for a row of hits
		var flags := PortLessonsPage.FLAGS + 2 * PortLessonsPage.APART * (kind - 1)
		if lesson:
			f.state.set_flag(flags, 1, PortLessonsPage.DONE)
		f.state.set_flag(flags + 2 * lesson, 1, PortLessonsPage.OPEN)
		await p.round_(60)
		f.people.play_scene(800, 3, false)
		var since := p.rounds
		while p.rounds < since + 3000 and not f.page is PortLessonsPage:
			await p.goes_on()
		await p.round_(20)
		await p.tap("cross")
		while p.rounds < since + 6000 and not f.fight:
			await p.goes_on()
		var free := await _until_free(p, f)
		_say(free and f._result >> 8 == 1, "book with the %s, kind %d, lesson %d: won (%x), and he is free" % [name_of, kind, lesson + 1, f._result])
		var after := f.state.flag(flags + 2 * lesson + 2, 1)
		f.people.play_scene(800, 3, false)                   # only then it can be chosen: 1 = open, 2 = the book has shown it
		since = p.rounds
		while p.rounds < since + 3000 and not f.page is PortLessonsPage:
			await p.goes_on()
		var page := f.page as PortLessonsPage
		_say(page and page.reached(lesson) == PortLessonsPage.DONE and page.reached(lesson + 1) == PortLessonsPage.OPEN, "book with the %s, kind %d: opened again it shows this one as done and the next as open (%d behind the fight)" % [name_of, kind, after])
		f.queue_free()
		await process_frame


## Somewhere round him from where he can be talked to.
func _stand_by(p: PortByHand, f: PortField, one: PortPeople.One) -> bool:
	for far in [130, 200, 270]:
		for i in 8:
			var way := one.actor.heading + i * PI / 4
			f.jack.enter(f.ground, one.actor.at + Vector3(sin(way), 0, cos(way)) * far, way + PI)
			await p.round_(2)
			if f.people.whom_to_talk_to() == one:
				return true
	return false


## At a smith: buys the first thing he can pay for, has the weapon of a companion forged, and leaves.
func _smith(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	var f := _new("a3")
	f.hand_out()
	f.state.party = [[2, 0]]
	PortRecords.set_value(f.state, data, 1, 0x06, 100000)
	var smith: PortPeople.One = f.people.ones[PortForge.SMITHS[0]]
	var there := false
	for i in 24:                                         # until an hour at which he is in his shop
		if f.enter("%x" % smith.room, 1):
			await p.round_(30)
			there = smith.actor and smith.actor.shown and await _stand_by(p, f, smith)
			if there:
				break
		f.state.clock += PortState.HOUR
		await p.round_(20)
	await p.round_(50)
	p.answers = {"Forge": ["Buy", "Forge", 0]}
	var money := int(PortRecords.of(f.state, data, 1)["money"])
	await p.tap("circle")
	var pages: Array = []
	for i in 400:
		if f.page:
			var kind := f.page.get_script().get_global_name() as String
			if not kind in pages:
				pages.append(kind)
				await p.round_(20)
				for k in 6:
					await p.tap("cross")
					if not p.page() or not p.page() is PortQuestion and not p.page() is PortHowMany and not p.page() is PortNote:
						break
				for k in 12:
					if not f.page:
						break
					await p.leaves(p.page())
			else:
				await p.leaves(p.page())
		elif i > 60 and f.may_open_menu():
			break
		else:
			await p.goes_on()
	_say("PortShopPage" in pages and "PortForgePage" in pages, "smith with the %s: he sells and forges: %s, questions %s" % [name_of, pages, p.asked])
	_say(int(PortRecords.of(f.state, data, 1)["money"]) < money, "smith with the %s: it costs %d" % [name_of, money - int(PortRecords.of(f.state, data, 1)["money"])])
	_say(await _until_free(p, f, 2000), "smith with the %s: he is free again" % name_of)


## A won fight with new levels, abilities, a link, and more things than there is room for: the first is changed for one of his own.
func _trial(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	var f := _new("a3")
	f.hand_out()
	await p.round_(30)
	PortResultTrial.begin(f)
	while p.rounds < 1500 and not (f.fight and f.fight.end.time > 30):
		await p.round_()
	PortResultTrial.fill(f)
	for o in f.fight.fighters:
		if o.side:
			o.values.record["hp"] = 5
	var changed := false
	var notes := {}
	while p.rounds < 20000 and not p.ends and (f.fight or f.showing):
		if f.showing and f.showing.stage == PortResultShow.NOTES and f.showing._notes:
			notes[str(f.showing._notes[0].get("how", "-"))] = true
		var page := f.page as PortExchangePage
		if page and not changed:
			var was := str(page.won)
			var first := page.things.texts.find_custom(func(l: Array) -> bool: return l[2])
			await p.picks(page, first)                   # waits as the player has to: a list hears nothing while it moves (DiscardList_ReadPad)
			await p.picks(page, page.bag.texts.find_custom(func(l: Array) -> bool: return l[2]))
			changed = is_instance_valid(page) and str(page.won) != was
			_say(changed, "trial with the %s: a new thing changes places with one of his own" % name_of)
			if not changed:
				break
		await p.goes_on()
	_say(changed and await _until_free(p, f, 4000), "trial with the %s: the result is over, notes %s" % [name_of, notes.keys()])


## Questions of all kinds, each with an answer that is not the first where it can be.
func _asks(p: PortByHand) -> void:
	var name_of: String = PortHands.NAMES[p.hands.sort]
	for a: Array in ASKS:
		var f := _new("a3")
		f.hand_out()
		await p.round_(10)
		p.asked.clear()
		if a[2]:
			p.answers = {"": (a[2] as Array).duplicate()}
		p.ends.clear()
		f.people.play_scene(a[0], a[1])
		var since := p.rounds
		while p.rounds < since + 14000 and not p.ends and not f.fight and (p.rounds < since + 60 or f.people.scripts.running(1, -1)):
			await p.goes_on()
		_say((p.asked.size() > 0 or not a[2]) and (f.fight or not f.people.scripts.running(1, -1)) and p.asked.all(func(x: Array) -> bool: return x[1] == x[2]), "%d:%d with the %s: %d questions, %s%s" % [a[0], a[1], name_of, p.asked.size(), p.asked.map(func(x: Array) -> String: return "%d of %d" % [x[2], x[3]]), "" if p.asked or not a[2] else "; " + p.where()])
		if p.ends:
			wrong += 1
		p.ends.clear()
		f.queue_free()
		await process_frame


## The mouse alone: a click ends the pause, clicks and the wheel go through the result of a fight. The fight itself has no mouse.
func _mouse(p: PortByHand) -> void:
	var f := _new("a3")
	f.hand_out()
	await p.round_(30)
	PortResultTrial.begin(f)
	while p.rounds < 1500 and not (f.fight and f.fight.end.time > 30):
		await p.round_()
	await p.tap("start")
	var stood := f.page is PortPause
	p.hands.click()
	await p.round_(3)
	_say(stood and not f.page, "mouse: a click ends the pause")
	for o in f.fight.fighters:
		if o.side:
			o.values.record["hp"] = 5
	while p.rounds < 20000 and not p.ends and f.fight and not f.showing:
		await p.goes_on()
	var clicks := 0
	while p.rounds < 24000 and f.showing:
		p.hands.click(MOUSE_BUTTON_WHEEL_DOWN if clicks % 3 == 2 else MOUSE_BUTTON_LEFT)
		clicks += 1
		await p.round_(10)
	_say(clicks > 0 and not f.showing and await _until_free(p, f, 3000), "mouse: the result is over after %d clicks" % clicks)
