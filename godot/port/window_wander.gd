extends "res://port/by_hand_wander.gd"
## The wanderer of by_hand_wander.gd before a window that is really drawn, and restless: at every moment, also in the middle of a film, a link, a door or a talk, he may press any button, change
## the size of the window, pull the controller out and put it back, look at another program, or let the game run faster. Every error of the engine and of the scripts counts.
##   --rendering-driver opengl3 --position 4000,4000 --resolution 640x480 --fixed-fps 60 -s port/window_wander.gd -- SEEDS ROUNDS [new | cards | states | rich] [say]
## rich: a party with everything there is, and one fight after the other. The window is never put to full screen: that would lie before whoever works at the computer.

const SIZES := [Vector2i(640, 480), Vector2i(960, 540), Vector2i(1280, 540), Vector2i(400, 600), Vector2i(320, 240), Vector2i(1280, 720)]
const RESTLESS := 30               # in 100: so often he does something that does not belong here
const FOES := [1020, 1133, 1002, 1150]         # creatures of his fights
const FIGHT_IN := "142"            # room of these
const LINKS := [2, 3, 4, 6]        # on the four buttons
const PARTY := [[2, 0], [8, 0], [47, 0]]
const BUTTONS := ["cross", "circle", "square", "triangle", "L1", "R1", "L2", "R2", "L3", "R3", "start", "select", "up", "down", "left", "right"]

var watch: PortWindowWatch
var did := {}                      # restless things -> how often
var _rich := false                 # fights are given to him
var _film: PortBlast               # the last one counted
var _free_for := 0                 # things he did since the last fight


## A field with all that can be learned, a full party and many things; else as the wanderer begins.
func _begin(from: String, n: int) -> String:
	if not watch:
		watch = PortWindowWatch.of(self)
	_rich = "rich" in OS.get_cmdline_user_args()
	if not _rich:
		return super(from, n)
	var f := PortField.new()
	root.add_child(f)
	f.fights = true
	f.set_meta("pages", true)
	f.start(data, mods, "a3", 1)
	f.hand_out()
	knows_all(f)
	return "a field with everything"


## A full party, everything learned, four links on the buttons and many things.
static func knows_all(f: PortField) -> void:
	f.state.party = PARTY.duplicate(true)
	for flag: int in [PortFightMenu.COMMANDS, PortFightMenu.LEARNED + PortOrders.BACK_AWAY]:
		f.state.flags[flag] = 1
	for k in range(1, 5):
		f.state.flags[PortVolty.LEARNED + k] = 1
	for k in range(1, 11):
		f.state.flags[PortLinks.KNOWN + k] = 1
	f.state.flags[PortLinkChoice.LOCK] = 0
	f.state.flags[PortLinkChoice.LOCK + 1] = 0
	for i in LINKS.size():
		f.state.set_flag(PortLinksPage.CROSS + 8 * i, 7, LINKS[i])
		f.state.set_flag(PortLinksPage.LIST + 4 * i, 3, LINKS[i])
	for id in [823, 824, 825, 830]:
		f.state.things.get_or_add(1, {})[id] = 9


## One restless thing, or the next thing of the wanderer. Errors are told at once with what he did last.
func _one(f: PortField) -> void:
	var what := "goes on"
	if f and _rich and not f.fight and not f.showing and f.may_open_menu():
		_free_for += 1
		if _free_for > 4:
			_free_for = 0
			_gives_fight(f)
	if f and f.fight and f.fight.led and _chance(20):    # else a volty attack is rare
		(f.fight.led.actor as PortFighter).volty.points = PortVolty.FULL
	if _chance(RESTLESS):
		what = await _restless(f)
		did[what] = did.get(what, 0) + 1
	else:
		await super(f)
	if is_instance_valid(f) and f.fight:
		if f.fight.blast and f.fight.blast != _film:
			_film = f.fight.blast
			did["volty films seen"] = did.get("volty films seen", 0) + 1
		if f.fight.led and f.fight.links.leads(f.fight.led.actor):
			did["looks at a running link"] = did.get("looks at a running link", 0) + 1
	for e: Array in watch.errors():
		p.trouble("after \"%s\": %s; %s%s" % [what, e[0], p.where(), e[1]])


## Creatures stand before the party.
func _gives_fight(f: PortField) -> void:
	f.people.days.back = f.people.room
	f.people.days.fight = {room = FIGHT_IN.hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = _chance(20), order = []}
	var foe: int = FOES[dice.randi() % FOES.size()]
	for i in dice.randi_range(1, 3):
		f.people.days.against(foe, i, PackedInt64Array([160 + i, 20, 1]))
	f.people.days.fighting = true


## Something at the wrong time.
func _restless(f: PortField) -> String:
	match dice.randi() % 9:
		0:
			var to: Vector2i = SIZES[dice.randi() % SIZES.size()]
			root.size = to
			await p.round_(dice.randi_range(1, 20))
			return "size"
		1:
			await pad_out(p, dice.randi_range(1, 60))
			return "controller out and in"
		2:
			await look_away(p, dice.randi_range(1, 60))
			return "looks away"
		3:
			await p.tap_key(KEY_F6)
			return "turbo"
		4:
			if f and f.fight:                                # a volty attack
				p.hands.button("square", true)
				p.hands.button("cross", true)
				await p.round_(20)
				p.hands.button("square", false)
				p.hands.button("cross", false)
				await p.round_()
				return "square and cross"
		5:
			if f and f.fight and f.link_choice:
				await p.tap("left")
				await p.tap(PortLinkChoice.WAYS[dice.randi() % 4])
				return "a link"
	var b: String = BUTTONS[dice.randi() % BUTTONS.size()]
	if shows_screen(p.page()):
		b = "circle"
	await p.tap(b, dice.randi_range(1, 4))
	return b


## Is the hand at the line for full screen? Then nothing may be pressed that changes it.
static func shows_screen(on: PortPage) -> bool:
	return on is PortSettings and on.list and on.list.at < PortSettings.lines().size() and PortSettings.lines()[on.list.at][0] == "full_screen"


## The wanderer's own presses in the settings stay away from full screen, too.
func _in_page(on: PortPage) -> void:
	if shows_screen(on):
		await p.point("down")
		return
	await super(on)


## The controller is pulled out in whatever moment, with what it holds, and put back. Of what was held no event tells that it was let go.
static func pad_out(who: PortByHand, long: int) -> void:
	PortPad.made_up.erase(PortHands.PAD)
	Input.joy_connection_changed.emit(PortHands.PAD, false)
	await who.round_(long)
	who.hands.rest()
	PortPad.made_up.append(PortHands.PAD)
	Input.joy_connection_changed.emit(PortHands.PAD, true)
	await who.round_()


## Another program comes to the front and goes again.
static func look_away(who: PortByHand, long: int) -> void:
	who.tree.root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	who.tree.root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	await who.round_(long)
	who.tree.root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	who.tree.root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await who.round_()


## At the very end: what he did, and which pieces have no fixed place.
func _over() -> void:
	print("restless: %s" % [did])
	for w in watch.wandering():
		print("  many places: %s" % w)
