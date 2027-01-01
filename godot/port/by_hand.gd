class_name PortByHand
extends RefCounted
## For tests: a player who sees the game and presses buttons (PortHands). He never sets anything in the game; what he looks at is what a player sees on the screen,
## and in the lessons how far their script is, which a player reads in the text. Every wait goes through round_(), which also watches for dead ends.

const HOLDS := 3                   # rounds a button stays down
const LETS := 5                    # rounds until the next press
const DEAD_END := 3600             # rounds in which nothing changes although he presses everything
const LOOKS := 20                  # rounds between two looks whether something has changed
const NOTHING := -99                # no answer came
const TRIES := 60                  # presses he spends on one line of a list
const HERB := 823                  # thing used in the lesson about things
const DUMMY := 1139                # figure that is struck in the lessons
const LINK := 2                    # link the lesson about links asks for
const ALL_BUTTONS := ["cross", "circle", "up", "down", "left", "right", "square", "triangle", "L1", "R1", "L2", "R2", "select", "start", "L3", "R3"]

var tree: SceneTree
var hands: PortHands
var rounds := 0
var answers := {}                  # words of a question -> lines to take, one after the other; what is not in here gets the first line
var asked: Array = []              # [question, line wanted, line taken, answers]
var troubles: PackedStringArray = []        # what went wrong
var says := false                  # prints what he does
var dice: RandomNumberGenerator    # answers by chance, null = as in answers
var ends: Array = []               # dead ends: what stood still
var _mark := 0                     # what he saw last
var _since := 0                    # round in which that came
var _press := 0                    # which button comes next while nothing goes on
var _guards := false               # cross is held


## A player with this sort of hands.
static func of(tree_: SceneTree, sort: int) -> PortByHand:
	var p := PortByHand.new()
	p.tree = tree_
	p.hands = PortHands.of(sort)
	return p


## Notes and prints something that is not as it should be.
func trouble(what: String) -> void:
	troubles.append(what)
	print("WRONG  %s, round %d: %s" % [PortHands.NAMES[hands.sort], rounds, what])


## Prints what he does, if that is wanted.
func tells(what: String) -> void:
	if says:
		print("  %d  %s" % [rounds, what])


# ---- what he sees

## The game that runs, null = none.
func field() -> PortField:
	for c in tree.root.get_children():
		if c is PortField and not c.is_queued_for_deletion():
			return c
	return null


## The page on top of all, null = none; the title is one, too.
func page() -> PortPage:
	var p: PortPage = null
	for c in tree.root.get_children():
		if c is PortTitle and not c.is_queued_for_deletion():
			p = c
	var f := field()
	if f and is_instance_valid(f.page):
		p = f.page
	while p and p.above:
		p = p.above
	return p


## A number for all that a player would notice as going on. Not the clock, nor where he stands or where the hand is: those change by his own presses.
func sees() -> int:
	var f := field()
	var p := page()
	var out: Array = [p.get_class() if p else "", p.get_instance_id() if p else 0]
	if f:
		var m := f.people.message
		out.append_array([f.get_instance_id(), f.room.id if f.room else "", f.state.flags.hex_encode().hash(), f.state.vars.slice(2), m.up, m._page if m.up else 0, m._pages.size() if m.up else 0, f.fight != null, f.showing.stage if f.showing else -1])
		if f.may_open_menu():                            # he can walk: then he is in no dead end
			out.append((f.jack.at / 300).round())
		if f.fight:
			for o in f.fight.fighters:
				out.append(int(o.values.record["hp"]))
		if f.people.show and f.people.show.film:
			out.append(int(f.people.show.film_at))
		for r in f.people.scripts.runs:
			if r.kind == 1:
				out.append_array([r.number, r.pc])
	return out.hash()


# ---- time

## Lets rounds go by, and notes a dead end once nothing has changed for a minute.
func round_(n := 1) -> void:
	for i in n:
		await tree.physics_frame
		rounds += 1
		var f := field()
		if f and not f.has_meta("pages"):
			f.set_meta("pages", true)                        # headless the pages of the scripts would count as left at once
		if says and rounds % 1200 == 0:
			tells("%d s  %s" % [Time.get_ticks_msec() / 1000, where()])
		if rounds % LOOKS == 0:
			var now := sees()
			if now != _mark:
				_mark = now
				_since = rounds
			elif rounds - _since == DEAD_END / LOOKS * LOOKS:
				ends.append(where())
				print("DEAD END  %s, round %d: %s" % [PortHands.NAMES[hands.sort], rounds, ends[-1]])


## How long nothing has changed.
func still_for() -> int:
	return rounds - _since


## Where he is, in words.
func where() -> String:
	var f := field()
	var p := page()
	var out := ""
	if p:
		out += "page %s %s; " % [(p.get_script() as Script).resource_path.get_file(), str(p.list.texts).left(120) if p.list else ""]
	if f:
		var m := f.people.message
		out += "room %s, scene %d, scripts %s" % [f.room.id if f.room else "-", f.people.scene, f.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind == 1).map(func(r: PortScripts.Run) -> String: return "%d@%d %s" % [r.number, r.pc, r.waits])]
		if m.up:
			out += ", text %d of %d \"%s\"" % [m._page + 1, m._pages.size(), str(m._pages[m._page]["text"]).left(60).replace("\n", " ")]
		if f.fight:
			out += ", fight, forbidden %x" % f.fight.forbidden
			if f.fight_scene:
				out += ", beside it scene %d %s" % [f.fight_scene.number_of, f.fight_scene.scripts.runs.map(func(r: PortScripts.Run) -> String: return "%d@%d" % [r.number, r.pc])]
	return out


# ---- presses

## Presses a button and lets it go.
func tap(b: String, long := HOLDS) -> void:
	var on := page()
	hands.in_page = on != null and not on is PortPause
	hands.button(b, true)
	await round_(long)
	hands.button(b, false)
	await round_(LETS)


## Presses a direction and lets it go.
func point(b: String, long := HOLDS) -> void:
	hands.way(b)
	await round_(long)
	hands.way("")
	await round_(LETS)


## The next button of all, for when nothing goes on.
func anything() -> void:
	_press += 1
	var b: String = ALL_BUTTONS[_press % ALL_BUTTONS.size()]
	if b in PortPad.WAYS:
		await point(b)
	else:
		await tap(b)


# ---- texts and questions

## Does a question listen to him now?
func is_asked(m: PortMessage) -> bool:
	return m.up and m._choices() > 0 and m._saved == PortMessage.INFINITE and m._deaf <= 0 and not m._slides_out


## Which answer he wants for a question: a number, 0 the last one, -1 he leaves it with circle, or a word that stands in the answer. lines: the answers. The key "" is for every question.
func _wanted(text: String, lines: PackedStringArray) -> int:
	var rows := lines.size()
	if dice:
		return dice.randi_range(1, rows)
	for k: String in answers:
		if k != "" and not k in text:
			continue
		var a: Array = answers[k]
		var one: Variant = a.pop_front() if a.size() > 1 else a[0]
		if one is String:
			for i in rows:
				if one in lines[i]:
					return i + 1
			trouble("no answer \"%s\" in %s" % [one, lines])
			return rows
		return one if one != 0 else rows
	return 1


## Waits until the paper of an answered question has slid out: only then the script hears it.
func _paper_goes(m: PortMessage) -> void:
	while is_instance_valid(m) and m._slides_out:
		await round_()


## A text is up: it goes on with cross; a question gets its answer by moving the hand there.
func listens() -> void:
	var m := field().people.message
	if not m._choices():
		await tap("cross")
		return
	for i in 120:
		if is_asked(m) or not m.up:
			break
		if i % 8 == 0 and m._saved != PortMessage.INFINITE:
			await tap("cross")                               # ends the writing of the question
		await round_()
	if not is_asked(m):
		return
	var text := str(m._pages[m._page]["text"])
	var rows := m._choices()
	var forge: bool = m._pages[m._page].has("forge")       # there the script hears other numbers (PortForge.answer)
	var to := _wanted(text, m.answers())
	var got := [NOTHING]
	var hears := func(which: int) -> void: got[0] = which if which else -1      # the script hears 0 when it was left with circle
	m.answered.connect(hears)
	if to < 0:
		await tap("circle")
		await _paper_goes(m)
	for i in TRIES:
		if to < 0 or not is_asked(m) or m._choice == to:
			break
		await point("down" if to > m._choice else "up")
	var stood := m._choice
	if to > 0:
		await tap("cross")
	elif got[0] == NOTHING and is_instance_valid(m) and is_asked(m):              # one that may not be left: the first line then, so that he goes on
		await tap("cross")
	await _paper_goes(m)
	if is_instance_valid(m) and m.answered.is_connected(hears):
		m.answered.disconnect(hears)
	if forge and got[0] == {3: 1, 4: 3}.get(to, to):
		got[0] = to
	asked.append([text, to, got[0], rows])
	tells("\"%s\" (%d answers): %d" % [text.replace("\n", " ").left(50), rows, got[0]])
	if got[0] != to:
		trouble("\"%s\": wanted line %d of %d, the hand stood at %d, the answer was %d; %s" % [text.replace("\n", " ").left(50), to, rows, stood, got[0], where()])


# ---- pages

## Moves the cursor of a page to a line and presses. false = it did not get there.
func picks(p: PortPage, line: int) -> bool:
	for i in TRIES:
		if not is_instance_valid(p) or not p.list:
			return false
		if p.list.at == line:
			break
		await point("down" if line > p.list.at else "up")
	for i in 120:                                        # it hears nothing while it slides in or its hand is on the way
		if not is_instance_valid(p) or not p._deaf_to("yes"):
			break
		await round_()
	if not is_instance_valid(p) or p.list.at != line:
		return false
	await tap("cross")
	return true


## Leaves a page as far as one press does it; questions of a page get their first answer.
func leaves(p: PortPage) -> void:
	if p is PortPause:
		await tap("start")
	elif p is PortQuestion:
		await picks(p, 0)
	else:
		await tap("circle")


## Line of a page that begins with these words, -1 = none.
static func line_of(p: PortPage, words: String) -> int:
	if p and p.list:
		for i in p.list.texts.size():
			if str(p.list.texts[i][0]).to_lower().begins_with(words.to_lower()):
				return i
	return -1


# ---- what goes on by itself

## One thing he does while others have the game: a text, a page of a script, a fight, a film. false = there was nothing to do but wait.
func goes_on() -> bool:
	var f := field()
	if not f:
		await round_(5)
		return false
	if _guards and not f.fight:
		_guard(false)
	if still_for() > DEAD_END / 3:                       # twenty seconds: he tries everything
		await anything()
	elif f.page:                                         # one he has opened himself while he tried everything
		await leaves(page())
	elif f.people.message.up:
		await listens()
	elif f.showing:
		await tap("circle" if rounds % 2 else "cross")
	elif f.fight:
		if f.fight_scene and f.fight_scene.number_of in PortFightScene.LESSONS:
			await _learns(f)
		else:
			await _fights(f)
	elif f.people.show and f.people.show.film:
		if f.people.show.film in PortSceneShow.MAY_STOP:      # start pauses any other (2110): he watches it
			await tap("start")
		await round_(20)
	elif f.people.plate and f.people.plate.up:
		await tap("circle")
		await tap("cross")
	else:
		await round_(10)
		return false
	return true


# ---- fights

## Cross held or let go.
func _guard(on: bool) -> void:
	_guards = on
	hands.button("cross", on)


## The stick towards somebody, as the camera of the fight stands.
static func towards(fight: PortFight, me: PortFighter, to: Vector3) -> Vector2:
	var a := atan2(to.x - me.at.x, to.z - me.at.z) - (fight.angle + PI)
	return Vector2(sin(a), -cos(a))


## Goes to the nearest enemy and strikes. From near by circle alone runs to him; a push of the stick would break that off.
func _fights(f: PortField) -> void:
	var fight := f.fight
	var me := fight.led.actor as PortFighter if fight.led else null
	var foe: PortFighter = null
	if me and f.fight_scene and f.fight_scene.number_of in PortFightScene.LESSONS:       # the one the teacher speaks of; the other is his
		foe = finds(fight, DUMMY, 100)
		foe = foe if foe else finds(fight, DUMMY, 0)
	for o in fight.fighters if not foe else []:
		if me and o.side != fight.led.side and o.actor.shown and not (o.actor as PortFighter).defeated and (not foe or o.actor.at.distance_to(me.at) < foe.at.distance_to(me.at)):
			foe = o.actor
	if says and foe and rounds % 600 < 20:
		tells("fight: %s at %s, %s at %s, away %.0f, target %s, state %d, stick %s" % [me, me.at, foe, foe.at, foe.at.distance_to(me.at), me.target, me.state(), towards(fight, me, foe.at)])
	if foe and me.target != foe:                         # the mark follows where he turns to
		if me.holds:
			await tap("R1")
		for i in 20:
			if not _both_there(f, fight, me, foe) or me.target == foe:
				break
			hands.walk(towards(fight, me, foe.at), true)
			await round_(5)
		hands.walk(Vector2.ZERO, true)
		if not _both_there(f, fight, me, foe) or me.target != foe:
			return
	if foe and not me.holds and not fight.forbidden & 0x80:
		await tap("R1")
	await tap("circle")
	await round_(4)


## The fight still goes on and neither of the two is gone: it can end during any press.
static func _both_there(f: Variant, fight: Variant, me: Variant, foe: Variant) -> bool:
	return is_instance_valid(f) and is_instance_valid(fight) and f.fight == fight and is_instance_valid(me) and is_instance_valid(foe)


## The fighter with that number and copy who is to be seen, null = none.
static func finds(fight: PortFight, who: int, copy: int) -> PortFighter:
	for o in fight.fighters:
		if o.id == who and o.copy == copy and o.actor.shown:
			return o.actor
	return null


## One of the three lessons of the story: does what its teacher asks for.
func _learns(f: PortField) -> void:
	var fight := f.fight
	var beside := f.fight_scene
	if fight.forbidden == 0xffff or not fight.led:
		_guard(false)
		await round_(5)
		return
	var me := fight.led.actor as PortFighter
	var at: PortScripts.Run = null
	for r in beside.scripts.runs:
		if r.number > 1:
			at = r
	if not at:
		await round_(5)
		return
	if beside.number_of == 7 and at.number == 2:
		await _links(f, me)
	elif beside.number_of == 5 and at.number == 3:       # guard, then strike right after a guarded blow
		if at.pc >= 230 and me._guarded > 0:
			_guard(false)
			await tap("circle", 2)
		else:
			_guard(true)
			await round_()
	elif not fight.forbidden & 0x200 and at.number == (3 if beside.number_of == 6 else 5):
		_guard(false)
		await _orders(f)
	elif at.number == 4 and beside.value(1, 0x46) != 1:
		_guard(false)
		await round_(5)
	else:
		_guard(false)
		if not fight.forbidden & 1:
			await _fights(f)
		elif not fight.forbidden & 2:
			await tap("square")
			await round_(20)
		else:
			await round_(5)


## The page of links comes with a direction or its key, the next direction calls the link that lies there.
func _links(f: PortField, me: PortFighter) -> void:
	var fight := f.fight
	var laid := range(4).filter(func(n: int) -> bool: return PortLinksPage.on_button(f.state, n) == LINK)
	if not laid and not me.link and not fight.forbidden & PortFightPause.FORBIDS:      # the teacher has cleared the four buttons: it has to be laid on one in the pause menu
		await _lays(f)
		return
	if me.link:
		if me.link.taken_in and not fight.forbidden & 1:
			await _fights(f)
		else:
			await round_(5)
		return
	if fight.forbidden & 0x800 or not f.link_choice.may_open():
		await round_(5)
		return
	if not laid:
		await round_(5)
		return
	var on: int = laid[0]
	if f.link_choice.up <= 0:
		if hands.sort == PortHands.KEYS:
			await tap_key(PortLinkChoice.KEY)
		else:
			await tap("left")
	if f.link_choice.up > 0:
		await tap(PortLinkChoice.WAYS[on])
	await round_(10)


## Pause menu, "Links": the link the lesson wants goes on the button "right", everybody stays where he is in it; then back into the fight.
func _lays(f: PortField) -> void:
	await tap("triangle")
	var m := page() as PortMenu
	if not m:
		tells("the pause menu does not open")
		await round_(20)
		return
	if not await picks(m, m._entries.find("Links")) or not page() is PortLinksPage:
		trouble("the page of links does not open from the pause menu: %s" % [m._entries])
	else:
		var p := page() as PortLinksPage
		await point("right")
		await tap("cross")
		if p._button != 2 or not await picks(p, p._links.find(LINK)):
			trouble("link %d cannot be chosen for a button: button %d, links %s" % [LINK, p._button, p._links])
		else:
			await tap("cross")                               # the hand is at the end
	for i in 6:
		if not f.page:
			break
		await tap("circle")
	tells("links on the four buttons: %s" % [range(4).map(func(n: int) -> int: return PortLinksPage.on_button(f.state, n))])
	if f.page:
		trouble("the pause menu cannot be left")


## A key that is no button of the controller.
func tap_key(k: Key) -> void:
	hands._key(k, true)
	await round_(HOLDS)
	hands._key(k, false)
	await round_(LETS)


## The menu of the fight: a herb in the first lesson, the command to attack for the teacher in the second.
func _orders(f: PortField) -> void:
	var fight := f.fight
	var gave: bool = (fight.led.actor as PortFighter).orders.giving != -1 or f.fight_scene.value(20, 0x46) == PortOrders.ATTACK_ENEMY
	if gave:
		await round_(5)
		return
	await tap("L1")
	for i in 40:
		var p := f.page as PortFightMenu if is_instance_valid(f) else null
		if not p:
			break
		var wants: Variant
		match p.step:
			PortFightMenu.TO_WHOM:
				if f.fight_scene.number_of == 5:
					await tap("L1")
					continue
				wants = finds(fight, 20, 0)
			PortFightMenu.WHICH_COMMAND: wants = PortOrders.ATTACK_ENEMY
			PortFightMenu.WHICH_THING: wants = HERB
			PortFightMenu.USE_ON: wants = fight.led.actor
		var line := p._of_line.find(wants)
		if line < 0:
			tells("not in the menu of the fight: %s" % [wants])
			await tap("circle")
			return
		if not await picks(p, line) and is_instance_valid(p):
			trouble("the menu of the fight: line %d cannot be reached" % line)
			await tap("circle")
			return
