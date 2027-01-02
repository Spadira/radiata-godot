extends SceneTree
## Who comes along (window 13), without pictures:  -s port/party_check.gd [-- FOLDER for pictures, needs a window]
## First every rule of party_choice.gd by itself, then the real way: the board in the guild hall (1f8), one friend taken along, another room, a fight, saved and loaded,
## sent away again; then the board in room 133 and the scene in which Jack joins the guild (401.1).

const AIDAN := 44                  # five who are made friends for the check
const COSMO := 63
const SUNSET := 146
const ASTOR := 283
const DANIEL := 28
const LIKES := 9                   # number of the value "how much he likes Jack"
const JOINED := 40                 # so much more he likes him when he is taken along (script 100 of the room)
const LEFT := -50                  # and when he is sent away

var failed := 0  # how many tests failed
var pictures := ""  # folder for them, "" = none
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var mods := Mods.new(data.path_join("../mods"), false)  # as the game has them
var field: PortField  # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## So many rounds of the game.
func _rounds(n: int) -> void:
	for i in n:
		field._physics_process(1.0 / 60)


## Persons in the party, in their order.
func _party() -> Array:
	return field.state.party.map(func(p: Array) -> int: return p[0])


## Makes the field one that is stepped by hand and shows its pages.
func _quiet(f: PortField) -> PortField:
	f.people.show_figures = pictures != ""
	f.set_physics_process(false)
	f.set_meta("pages", true)
	return f


## A picture of the page, if a folder was named.
func _shot(name: String) -> void:
	for i in 40:
		await process_frame
	if pictures:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(pictures.path_join(name + ".png"))


## Everything, one after the other; it ends the program itself.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	pictures = args[0] if args else ""
	await process_frame
	field = PortField.new()
	root.add_child(field)
	_quiet(field)                                        # only now: whoever comes into the tree gets his own rounds back, and on a busy computer one falls between a press and its test
	field.start(data, mods, "a3", 1)
	field.hand_out()
	field.state.party.assign([[1, false]])
	for who: int in [AIDAN, COSMO, SUNSET, ASTOR, DANIEL]:
		PortRecords.set_value(field.state, data, who, PortPartyChoice.FRIEND, 1)
	_rules()
	await _board("1f8")
	await _along()
	await _fight()
	await _board_away()
	await _other_board()
	await _guild()
	print("%d WRONG" % failed)
	OS.kill(OS.get_process_id())


## Each rule by itself, on drafts only.
func _rules() -> void:
	var s := field.state
	var c := PortPartyChoice.of(s, data)
	_say(c.friends == [0, DANIEL, AIDAN, COSMO, SUNSET, ASTOR], "nobody and the friends of now are in the list: %s" % [c.friends])
	_say(not c.can_leave(1) and c.can_leave(0) and not c.can_leave(AIDAN), "the leader stays, a free place can be taken, who is not there cannot leave")
	_say(not c.replace(0, 0), "nobody on a free place changes nothing")
	_say(c.replace(AIDAN, 0) and c.replace(COSMO, 0) and c.replace(SUNSET, 0) and c.draft.size() == 4, "three friends take the free places: %s" % [c.draft])
	_say(not c.can_leave(0) and not c.replace(ASTOR, 0), "no fifth place")
	_say(c.replace(ASTOR, COSMO) and c.at(2) == ASTOR, "one takes the place of another: %s" % [c.draft])
	_say(c.replace(0, AIDAN) and c.at(1) == ASTOR and c.at(3) == 0, "a place is closed, the others move up: %s" % [c.draft])
	_say(c.is_in(ASTOR) and not c.is_in(AIDAN) and not c.is_in(0) and c.changed(), "the draft differs from the party")
	_say(_party() == [1], "and the party is untouched")
	s.party.assign([[1, false], [DANIEL, true], [AIDAN, false], [COSMO, false], [SUNSET, false]])
	c = PortPartyChoice.of(s, data)
	_say(not c.can_leave(DANIEL) and not c.replace(ASTOR, DANIEL), "whom the story keeps cannot be sent away")
	_say(not c.changed() and c.draft.size() == 4, "four of five are shown, nothing is changed")
	c.replace(ASTOR, AIDAN)
	c.apply(field.people.days)
	_say(_party() == [1, DANIEL, ASTOR, COSMO, SUNSET] and s.party[1][1] and not s.party[2][1], "made real: his place is taken, the fifth is still there: %s" % [s.party])
	for by in PortPartyChoice.ORDERS:
		c.sort(by)
		var keys := c.lines.slice(1).map(func(who: int) -> int: return c._key(who, by))
		var right := range(1, keys.size()).all(func(i: int) -> bool: return keys[i - 1] <= keys[i] if by >= PortPartyChoice.BY_RACE else keys[i - 1] >= keys[i])
		_say(right and c.lines[0] == 0, "order %d: %s by %s" % [by, c.lines, keys])
	c.sort(PortPartyChoice.BY_NAME)
	var names := c.lines.slice(1).map(func(who: int) -> String: return PortMenu.name_of(data, who))
	var sorted := names.duplicate()
	sorted.sort()
	_say(names == sorted, "by name: %s" % [names])
	s.party.assign([[1, false]])


## Stands before the board of that room and presses the button until the page is there.
func _open(id: String, areas: Array) -> bool:
	field.enter(id, 1)
	_rounds(90)
	for one: PortPeople.One in field.people.ones.values():      # nobody stands in the way and talks
		if one.actor and one.id != 1 and one.id != AIDAN:
			field.people.give_plan(one, 0, 255)
	_rounds(30)
	for area: int in areas:
		for turn in 8:
			_onto(area, turn * TAU / 8)
			_rounds(3)
			field.press_talk()
			for i in 120:
				_rounds(1)
				if field.page:
					return field.page is PortPartyPage
			if field.state.flags[0]:
				for i in 600:
					_rounds(1)
					field._talk = i % 6 == 0
	print("       flags 0 %d, 63 %d, 320 %d, talking %s, led %s, page %s, fight %s" % [field.state.flags[0], field.state.flags[0x63], field.state.flags[0x320], field.people.talking(), field._led, field.page, field.fight])
	return false


## Puts him onto the piece of floor with this event, looking that way.
func _onto(area: int, heading: float) -> void:
	for p: Dictionary in field.ground.pieces:
		if p.layer != 1 or p.off:
			continue
		for t: PackedFloat32Array in p.tri:
			var at := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			field.ground.under(at)
			for k in 3:
				if field.ground.event >> 8 * k & 255 == area:
					field.jack.enter(field.ground, at, heading)
					return


## Presses these on the page, with commas between them.
func _press(what: String) -> void:
	for one in what.split(","):
		field.page.act(one)
		await process_frame


## The cursor of the friends onto this person.
func _to(who: int) -> void:
	var p := field.page as PortPartyPage
	while p.who() != who:
		p.act("down")
		await process_frame


## From the page to the end of the board's script.
func _script_ends() -> bool:
	for i in 900:
		_rounds(1)
		await process_frame                              # the page slides out by the pictures, and the script waits for that
		if not field.state.flags[0]:
			return true
	return false


## The board of the guild: opens, is left without a change, and takes a friend along.
func _board(id: String) -> void:
	_say(await _open(id, [100]), "room %s: the board opens the list of friends" % id)
	if not field.page:
		return
	var p := field.page as PortPartyPage
	_say(p.list.at == 1 and not p.asked, "the hand is at the first free place")
	await _shot("1_places")
	await _press("no")
	_say(p.above is PortQuestion, "circle asks whether that is all")
	await _press("down,yes")
	_say(field.page == p and not p.above and p.list.at == 1, "no: one goes on, the hand is back at the place it had chosen last")
	await _press("no,yes")
	_say(field.page == null and field.people._windows.get(13) == 2 and await _script_ends() and _party() == [1], "yes without a change: answer 2, the script ends")
	await _open(id, [100])
	p = field.page
	await _press("yes,R1,R1")
	_say(p.asked and p.choice.order == 2, "a place chosen: the friends have the hand; R1 twice: %s" % p._order.text)
	await _to(AIDAN)
	_say(AIDAN == p.who() and "HP" in p._card.text, "his card: %s" % p._card.text.replace("\n", " "))
	await _shot("2_friends")
	await _press("no,yes")
	_say(p.asked, "circle leads back to the places, and in again")
	await _to(AIDAN)
	var liked := PortRecords.value(field.state, data, AIDAN, LIKES)
	PortRecords.of(field.state, data, AIDAN)["hp"] = 5
	await _press("yes")
	_say(not p.asked and p.choice.at(1) == AIDAN and p.list.at == 2, "he has the place, the hand is at the next free one")
	await _shot("3_taken")
	await _press("yes")
	_say(p.who() == AIDAN, "among the friends the hand is where it was")
	await _press("yes")
	_say(p.asked, "he cannot be taken twice")
	await _press("no,down,down,yes,yes")
	_say(field.page == null and field.people._windows.get(13) == 1, "answer 1 = changed")
	_say(await _script_ends() and _party() == [1, AIDAN], "the script ends, the party: %s" % [_party()])
	var r := PortRecords.of(field.state, data, AIDAN)
	_say(int(r["hp"]) == PortRecords.most_hp(r), "his HP are full: %d of %d" % [r["hp"], PortRecords.most_hp(r)])
	_say(PortRecords.value(field.state, data, AIDAN, LIKES) == liked + JOINED, "he likes Jack %d more: %d -> %d" % [JOINED, liked, PortRecords.value(field.state, data, AIDAN, LIKES)])


## In the party he has no day of his own and is seen nowhere (the script of the board sends him away with plan 65536: only Jack is seen walking).
## Another room, a saved game, a fight.
func _along() -> void:
	_rounds(400)
	_say(not _seen(), "he is gone from the hall, plan %d" % field.people.ones[AIDAN].number)
	field.enter("1f5", 1)
	_rounds(300)
	_say(not _seen() and _party() == [1, AIDAN], "nor in the next room, and the party is the same")
	PortSave.folder = "user://party_check"
	PortSave.write(1, PortSave.take(field))
	field.free()
	field = _quiet(PortSave.go_on(root, PortSave.read(1), data, mods))
	DirAccess.remove_absolute(PortSave.path_of(1))
	_rounds(200)
	_say(_party() == [1, AIDAN] and not _seen(), "saved and loaded: %s" % [field.state.party])


## Is Aidan to be seen in this room?
func _seen() -> bool:
	var a: PortActor = field.people.ones[AIDAN].actor
	return a != null and a.shown


## A fight on the road with him; it is ended without being played.
func _fight() -> void:
	var days := field.people.days
	days.back = field.people.room
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	field.fights = true
	for i in 200:
		_rounds(1)
		await process_frame
		if field.fight:
			break
	_say(field.fight != null and field.fight.fighters.any(func(f: PortFight.Fighter) -> bool: return f.id & 0xffff == AIDAN and f.side == 0), "he fights at Jack's side")
	if not field.fight:
		return
	for f in field.fight.fighters:
		if f.side != 0:
			f.values.record["hp"] = 1
	field.fight.played.set_auto(true, true)
	for i in 20000:
		_rounds(1)
		if i % 60 == 0:
			await process_frame
		if field.showing:                                # what was won is shown until a button is pressed
			field._talk = i % 6 == 0
		if not field.fight:
			break
	_say(not field.fight and _party() == [1, AIDAN], "the fight is over and he is still there: %s" % [_party()])


## Sent away again at the same board.
func _board_away() -> void:
	var liked := PortRecords.value(field.state, data, AIDAN, LIKES)
	_say(await _open("1f8", [100]), "the board opens again")
	if not field.page:
		return
	await _press("up,yes,up")
	var p := field.page as PortPartyPage
	while p.who() != 0:
		p.act("up")
	await _shot("4_away")
	await _press("yes")
	_say(p.choice.draft.size() == 1, "\"nobody\" closes his place")
	await _press("no,yes")
	_say(await _script_ends() and _party() == [1], "he is out of the party")
	_say(PortRecords.value(field.state, data, AIDAN, LIKES) == liked + LEFT, "and likes Jack %d less" % -LEFT)
	field.people.days.wake(9 << 8, 0)
	_rounds(300)
	var one: PortPeople.One = field.people.ones[AIDAN]
	_say(one.number > 0 and one.room != PortPeople.NOWHERE, "after a night he has a day of his own again: plan %d, room %x" % [one.number, one.room])


## The boards of the goblins' town.
func _other_board() -> void:
	_say(await _open("133", [100, 101]), "room 133: the board opens")
	if field.page:
		await _press("no,yes")
		_say(await _script_ends(), "and its script ends")


## The scene in which Jack joins the guild opens the page by itself.
func _guild() -> void:
	field.enter("1fc", 1)
	_rounds(60)
	field.people.play_scene(401, 1, false)
	var seen := false
	for i in 20000:
		_rounds(1)
		field._talk = i % 6 == 0
		if field.page is PortPartyPage:
			seen = true
			await _shot("5_guild")
			await _press("no,yes")
		elif field.page:
			field.page.act("yes")
			await process_frame
		if i % 60 == 0:
			await process_frame
		if seen and not field.people.scripts.running(1, -1):
			break
	_say(seen, "scene 401.1 opens the list")
	_say(not field.people.scripts.running(1, -1), "and goes on to its end")
