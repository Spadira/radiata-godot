extends SceneTree
## The big menu in the middle of a played fight, by its buttons:  -s port/fight_pause_check.gd [-- folder for pictures]
## What it offers there and what not, things for oneself, for a friend, for the enemy, another weapon and other clothes, somebody brought back, and when it does not open.

const WHERE := "142:1020,1020"  # room and who is fought
const HERB := 823  # heals
const POWDER := 858  # is thrown
const NECTAR := 868  # brings somebody back

var wrong := 0  # how many tests failed
var to := ""  # folder for pictures, "" = none
var field: PortField  # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## Presses a button of the controller once and waits one picture.
func _press(button: JoyButton) -> void:
	await process_frame                                  # a page takes nothing in the picture in which it came up
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	root.push_input(e)
	await process_frame


## Lets so many rounds of 1/60 s go by at once.
func _rounds(n: int) -> void:
	for i in n:
		field._physics_process(1 / 60.0)


## Saves what is on the screen after a second, if a folder was given.
func _shot(name: String) -> void:
	if not to:
		return
	for i in 60:
		await process_frame
	root.get_texture().get_image().save_png("%s/%s.png" % [to, name])


## Where the cards of the page "for whom" stand across the picture once nothing slides any more, the enemy's last; empty without the game's own pictures.
func _cards(whom: PortPage) -> Array:
	await create_timer(1.5).timeout
	var look := whom.picture as PortLookWhom
	return (look.cards + [look._foe]).map(func(t: PortFlat.Thing) -> float: return t.part(1).at.x) if look else []


## Presses triangle until the menu is open: he may be busy, or somebody hits him. false = it never opened.
func _open() -> bool:
	for i in 600:
		await _press(JOY_BUTTON_Y)
		if field.page or not field.fight:
			break
		_rounds(1)
	return field.page is PortMenu


## The page that hears the buttons.
func _top() -> PortPage:
	var p := field.page
	while p and p.above:
		p = p.above
	return p


## In the list of things, the hand on this one.
func _at(thing: int) -> PortItemsPage:
	field.page.act("up")
	while field.page.list.texts[field.page.list.at][0] != "Items":
		field.page.act("down")
	field.page.act("yes")
	var p := field.page.above as PortItemsPage
	while p._shown[p.list.at][0] != thing:
		p.act("down")
	return p


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	to = args[0] if args else ""
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		OS.kill(OS.get_process_id())
	field.hand_out()
	var s := field.state
	for who in [2, 47]:
		s.party.append([who, 0])
	for n: int in [HERB, POWDER, NECTAR]:
		PortBag.add(s, data, 1, n, 3)
	field.people.days.back = field.people.room
	field.people.days.fight = {room = WHERE.get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var place := 160
	for who: String in WHERE.get_slice(":", 1).split(","):
		field.people.days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
		place += 1
	field.people.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
		field._physics_process(1 / 60.0)
	if not field.fight:
		print("no fight")
		OS.kill(OS.get_process_id())
	var fight := field.fight
	var jack := fight.led.actor as PortFighter
	for f in fight.fighters:                             # nobody acts by himself
		(f.actor as PortFighter).brain = null
	_rounds(20)
	await _shot("fight")
	tell("triangle opens the menu", await _open(), true)
	var clock := PortFighter.clock
	_rounds(30)
	tell("the fight stands", PortFighter.clock, clock)
	tell("neither friends nor saved games", (field.page as PortMenu)._entries.filter(func(e: String) -> bool: return e in ["Friends", "Save", "Load"]), [])
	tell("things and values", ["Status", "Items", "Settings"].all(func(e: String) -> bool: return e in (field.page as PortMenu)._entries), true)
	await _shot("menu")
	# for himself
	var own: Dictionary = fight.led.values.record
	own["hp"] = 5
	var had: int = s.things[1][HERB]
	_at(HERB).act("yes")
	await _shot("use")
	field.page.act("yes")
	await process_frame
	var whom: PortPage = _top()
	tell("for whom", whom is PortWhomPage, true)
	await _shot("whom")
	field.page.act("yes")
	field.page.act("yes")
	tell("the whole menu closes", field.page, null)
	tell("and he uses it", fight.thing != null, true)
	_rounds(5)
	tell("one less in the bag", s.things[1][HERB], had - 1)
	tell("not at once", int(own["hp"]), 5)
	for i in 400:
		_rounds(1)
		if not fight.thing and not fight.things_used:
			break
	tell("then it heals", int(own["hp"]) > 5, true)
	# for the enemy
	_rounds(20)
	var foe := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor as PortFighter
	jack.target = foe
	jack.holds = true
	await _open()
	_at(POWDER).act("yes")
	field.page.act("yes")
	whom = _top()
	tell("a thrown thing begins at the enemy", whom.list.at, (whom as PortWhomPage).party.size())
	await _shot("enemy")
	var stood := await _cards(whom)
	field.page.act("right")
	tell("right goes to the friends", whom.list.at, 0)
	var friends := (whom as PortWhomPage).party.size()
	if stood:
		var home := []                                   # nobody had made room when the page began, and yet all go back by 25, the enemy by 32; the one at the hand stands out by 15
		for i in friends:
			home.append(stood[i] - (40.0 if i == 0 else 25.0))
		tell("the cards when the hand leaves the enemy for the first time", await _cards(whom), home + [stood[friends] - 32.0])
	for i in friends:
		field.page.act("down")
	tell("down leads to him, too", whom.list.at, friends)
	if stood:
		tell("they make room when it comes to him, and his stands out", await _cards(whom), stood)
	field.page.act("right")
	tell("and right back to the one the hand came from", whom.list.at, (whom as PortWhomPage).party.size() - 1)
	field.page.act("left")
	field.page.act("yes")
	field.page.act("yes")
	tell("he throws it", [fight.thing != null, fight.thing.on == foe if fight.thing else false], [true, true])
	for i in 600:
		_rounds(1)
		if not fight.thing:
			break
	# somebody brought back
	var friend: PortFight.Fighter = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == 2)[0]
	var gantz := friend.actor as PortFighter
	_rounds(20)
	await _open()
	_at(NECTAR).act("yes")
	field.page.act("yes")
	whom = _top()
	tell("the nectar helps nobody who stands", whom.list.texts.any(func(r: Array) -> bool: return r[2]), false)
	await _press(JOY_BUTTON_Y)
	tell("triangle closes the menu from any page", field.page, null)
	gantz.effects._hurts(9999)
	for i in 600:
		_rounds(1)
		if not gantz.shown:
			break
	tell("Gantz is gone", [gantz.shown, gantz.defeated], [false, true])
	var liked: int = PortRecords.of(s, data, 2)["affection"]
	await _open()
	_at(NECTAR).act("yes")
	field.page.act("yes")
	whom = _top()
	while (whom as PortWhomPage).party[whom.list.at] != 2:
		field.page.act("down")
	await _shot("nectar")
	field.page.act("yes")
	field.page.act("yes")
	for i in 600:
		_rounds(1)
		if gantz.shown:
			break
	tell("he comes back with a fifth of his HP", [gantz.shown, gantz.defeated, int(friend.values.record["hp"])], [true, false, int(friend.values.most_hp() * 0.2)])
	tell("and likes Jack better", PortRecords.of(s, data, 2)["affection"] - liked, 10)
	_rounds(10)
	tell("fades in", [gantz.returning, gantz.clear > 0 and gantz.clear < 1], [true, true])
	_rounds(40)
	tell("is there", [gantz.returning, gantz.clear, gantz.state()], [false, 1.0, 1])
	await _shot("back")
	# another weapon, other clothes
	_rounds(300)
	var old: Dictionary = fight.led.values.weapon
	var sort := int(old["weapon"]["sort"])
	var other := 0
	var clothes := 0
	for n: String in fight.data.things:
		var t: Dictionary = fight.data.things[n]
		if int(t.kind) == 1 and int(t["weapon"]["sort"]) != sort and int(t["weapon"]["sort"]) in [1, 2, 3, 4] and not other:
			other = int(n)
		if int(t.kind) == 2 and int(PortBag.more(data).things.get(n, [0, 0, 0, 0])[3]) & 255 > 1 and not clothes:
			clothes = int(n)
	PortBag.add(s, data, 1, other, 1)
	PortBag.add(s, data, 1, clothes, 1)
	var strength := fight.led.values.attack
	var set_of := fight.led.moves
	var figure := fight.led.model
	await _open()
	var on: Array = s.worn_by(1)
	var weapon_now: int = on.filter(func(n: int) -> bool: return int(fight.data.thing(n).kind) == 1)[0]
	var clothes_now: Array = on.filter(func(n: int) -> bool: return int(fight.data.thing(n).kind) == 2)
	field.people.days.change(1, weapon_now, other)
	field.people.days.change(1, clothes_now[0] if clothes_now else 0, clothes)
	field.page.act("no")
	tell("the other weapon counts", [fight.led.values.weapon == fight.data.worn([other], 1), fight.led.moves != set_of, fight.led.values.attack != strength], [true, true, true])
	print("figure %d, before %d; movements %d, before %d" % [fight.led.model, figure, fight.led.moves, set_of])
	_rounds(30)
	field.hand = Vector2(0, -1)
	var was := jack.at
	_rounds(40)
	tell("he runs on", jack.at.distance_to(was) > 50, true)
	field.hand = Vector2.INF
	await _shot("weapon")
	_rounds(30)
	# when it does not open
	fight.strike = true
	_rounds(3)
	await _press(JOY_BUTTON_Y)
	tell("not while he strikes", [jack.state() in [1, 2], field.page], [false, null])
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
