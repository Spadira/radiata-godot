extends SceneTree
## Small things of the menus as the original has them, one case for each:  --headless -s port/menu_details_check.gd
## Noises of the two maps, the question who leaves, the paper of a link, the line of help, empty lists, attacks not learned yet, the sign for no HP.

const FRIEND := 2                  # who goes along

var failed := 0  # how many tests failed
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var field: PortField               # the game behind the pages
var ears := Ears.new()             # hears the noises of the menus


## Keeps the numbers of the noises instead of making them.
class Ears:
	extends PortSound
	var heard: Array[int] = []     # since the last call of got()

	## Notes the noise.
	func noise(_set_of: int, n: int, _loud: float, _mark: int, _place := Callable(), _side := 64, _pitch := 0, _rises := 0.0, _who := 0) -> bool:
		heard.append(n)
		return true

	## What was heard since the last call.
	func got() -> Array:
		var out := Array(heard.duplicate(), TYPE_NIL, "", null)
		heard.clear()
		return out


## Begins; the rest has to wait for the first picture.
func _initialize() -> void:
	_go.call_deferred()


## One test: prints it and counts it if it failed.
func _tell(what: String, got: Variant, want: Variant) -> void:
	failed += int(got != want)
	print("%s  %s: %s%s" % ["right" if got == want else "WRONG", what, got, "" if got == want else ", should be %s" % [want]])


## So many pictures.
func _wait(n: int) -> void:
	for i in n:
		await process_frame


## Opens a page as the game does.
func _open(p: PortPage) -> void:
	PortPage._speaker = ears
	field._show_page(p)
	await _wait(2)


## Closes whatever is open.
func _shut() -> void:
	if field.page:
		field.page.close(null)
	await _wait(2)
	ears.got()


## All of it, one after the other.
func _go() -> void:
	await process_frame
	Engine.max_fps = 60
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.set_meta("pages", true)
	field.start(data, Mods.new("", true), "a6", 1)
	field.hand_out()
	field.state.party = [[1, false], [FRIEND, false], [3, false], [4, false]]
	root.add_child(ears)
	await _maps()
	await _leaves()
	await _link()
	await _help()
	await _empty()
	await _unknown()
	await _fallen()
	print("menu_details_check: %d WRONG" % failed)
	OS.kill(OS.get_process_id())


## The travel map opens in silence; on the map with floors L1 goes back to his own with the noise of every other floor.
func _maps() -> void:
	var state := field.state
	PortMap.there(data)                                  # reads the places
	state.vars[PortMap.HERE] = 8
	state.flags[PortMap.NO_MAP] = 0
	for n in [1, 2, 7]:
		state.flags[PortMap.FOUND + n] = 1
	var m := PortMap.of(field, 7)
	await _open(m)
	await _wait(40)
	_tell("travel map: the statue he stands at is chosen, noises", [int(m.chosen[9]) if m.chosen else 0, ears.got()], [7, []])
	await _shut()
	state.vars[PortMap.HERE] = 2005
	m = PortMap.of(field)
	await _open(m)
	await _wait(40)
	var own := m.level
	m.act("up")
	await _wait(60)
	ears.got()
	m.act("L1")
	await _wait(60)
	_tell("map with floors, L1: floor and noises", [m.level, ears.got().count(PortPage.PAGE_COMES)], [own, 1])
	await _shut()


## Who leaves the full party: yes is silent, no is not.
func _leaves() -> void:
	for yes: bool in [true, false]:
		var p := PortMakeRoomPage.open(field, 47)
		await _open(p)
		p._chosen(1)
		await _wait(2)
		if not yes:
			p.act("down")
		ears.got()
		p.act("yes")
		_tell("who leaves, %s" % ("yes" if yes else "no"), ears.got(), [] if yes else [PortPage.CHOOSE])
		await _wait(2)
		await _shut()


## The paper of a link has another colour while its places are chosen.
func _link() -> void:
	field.state.set_flag(PortLinksPage.CROSS, 7, 1)
	field.state.flags[PortLinksPage.KNOWN + 1] = 1
	field.state.set_flag(PortLinksPage.LIST, 3, 1)
	var p := PortLinksPage.open(field)
	await _open(p)
	await _wait(90)
	var paper := func() -> Array: return (p.picture as PortLookLinks)._shape.pieces.map(func(x: PortFlat.Piece) -> Array: return [x.palette, x.colours.duplicate()])      # how its parts are coloured
	var before: Array = paper.call()
	for chosen: bool in [true, false]:
		p._button = 0 if chosen else -1
		p._link = int(chosen)
		p.places = PortMore.places(field.state, data, 1)
		p._fill()
		p.picture.touched = true
		await _wait(90)
		_tell("links, places %s chosen: the paper is as before" % ("are" if chosen else "no longer"), paper.call() == before, not chosen)
	await _shut()


## The line of help names the button that closes the menu, where it does.
func _help() -> void:
	var m := PortMenu.open(field)
	await _open(m)
	var named := func(p: PortPage) -> int: return p.picture._buttons().count("Close Menu")
	_tell("line of help of the menu", named.call(m), 1)
	for x: Array in [["of the things", PortItemsPage.open(field), 1], ["of the friends, out of which it does not lead", PortFriendsPage.open(field), 0]]:
		m.over(x[1])
		await _wait(2)
		_tell("   " + x[0], named.call(m.above), x[2])
		m.above.close(null)
		await _wait(2)
	await _shut()


## A list with nothing in it refuses.
func _empty() -> void:
	field.state.things[field.state.leads] = {}
	var p := PortItemsPage.open(field)
	await _open(p)
	for tab in range(PortItemsPage.TABS.size()):
		p.show_tab(tab)
		if not p._shown:
			break
	_tell("no things: the list is empty", p._shown.size(), 0)
	for button in ["yes", "square"]:
		ears.got()
		p.act(button)
		_tell("   " + button, ears.got(), [PortPage.REFUSE])
	await _shut()


## An attack not learned yet has a question mark for each letter of its name, at most 20.
func _unknown() -> void:
	var p := PortComboPage.open(field)
	await _open(p)
	var wrong := []
	var many := 0
	for n in PortCombo.ATTACKS:
		if not PortCombo.knows(field.state, data, p._sort, n):
			many += 1
			var name_of := str(PortComboPage.called(data, p._sort, n)[0])
			if p.list.texts[n][0] != "?".repeat(mini(name_of.length(), 20)):
				wrong.append(name_of)
	_tell("of %d attacks not learned yet, with other question marks than letters" % many, wrong, [])
	await _shut()


## The sign for no HP on his card in the menu: outside of a fight, not for who takes part in one.
func _fallen() -> void:
	PortRecords.of(field.state, data, FRIEND)["hp"] = 0
	_tell("no HP, outside of a fight: the sign", await _sign(), true)
	field.fights = true
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.USUAL, order = []}
	field.people.days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 60:
		field._physics_process(1 / 60.0)
	var him: Variant = PortFight.stands_for(field.state, FRIEND)
	if him:
		him.values.record["hp"] = 0
	_tell("   in a fight: the sign", [him != null, await _sign()], [true, false])


## Opens the menu: is the sign seen on his card?
func _sign() -> bool:
	var m := PortMenu.open(field)
	await _open(m)
	await _wait(5)
	var i := PortMenu.seen_of(field.state).find(FRIEND)
	var seen: bool = i >= 0 and not (m.picture as PortLookMenu).cards[i].part(0x17).bits & PortFlat.HIDDEN
	await _shut()
	return seen
