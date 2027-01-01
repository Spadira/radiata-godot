extends SceneTree
## What is under way when a fight is decided: fight_after_check.gd (no pictures). A missile is in the air and all enemies fall, or run away, or the party runs.

const WHERE := 0x142
const MAGE := 36                   # prepares a big spell
const BOW := 181                   # she shoots with her movement 2

var wrong := 0
var field: PortField


## The engine calls it at the start.
func _initialize() -> void:
	_go.call_deferred()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, got: Variant, want: Variant) -> void:
	var right: bool = typeof(got) == typeof(want) and got == want
	wrong += int(not right)
	print("%s  %s: %s%s" % ["right" if right else "WRONG", what, got, "" if right else ", should be %s" % [want]])


## Lets so many rounds go by at once.
func rounds(n: int) -> void:
	for i in n:
		field._physics_process(1 / 60.0)


## A new fight of Jack and Ganz, or another friend, against an archer; nobody acts by himself. It goes on until her arrow flies.
func open(friend_id := 2) -> void:
	if field:
		field.queue_free()
		await process_frame
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	field.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", true), "a3", 1)
	field.hand_out()
	field.state.party.append([friend_id, 0])
	field.people.days.back = field.people.room
	field.people.days.fight = {room = WHERE, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	field.people.days.against(BOW, 0, PackedInt64Array([0xa3, 20, 1]))
	field.people.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
		rounds(1)
	for f in field.fight.fighters:
		(f.actor as PortFighter).brain = null
	rounds(30)
	var her := foe()
	her.target = field.fight.led.actor
	her._strike(2, 0)
	for i in 200:
		rounds(1)
		if field.fight.missiles.all:
			break


## The archer.
func foe() -> PortFighter:
	return field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side != 0)[0].actor


## Presses until he is back in the room. The first rounds there: colour of the darkness, how dark it is, and how many rounds it takes to go.
func back() -> Array:
	field.people.dark_colour = Color.RED                 # of an older fade: only the last one counts
	for i in 1500:
		field.press_talk()
		rounds(1)
		if not field.fight:
			break
	var out := [field.people.dark_colour.to_html(false), field.people.dark > 0.85]
	var n := 0
	while field.people.dark > 0 and n < 60:
		rounds(1)
		n += 1
	return out + [n in range(8, 12)]


## All three ways, one after the other.
func _go() -> void:
	PortField.silent = true
	await open()
	tell("something flies", field.fight.missiles.all.size() > 0, true)
	var places := field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 0)
	for f: PortFight.Fighter in places:
		f.actor.at += Vector3(300, 0, -200)
		f.actor.heading += 2
	foe().defeated = true
	foe().gone = true
	foe().beaten_by = field.fight.led.actor
	rounds(2)
	tell("won: nothing hangs in the air while they cheer", [field.showing != null, field.fight.missiles.all.size()], [true, 0])
	tell("they cheer where they began, looking the way they did", places.all(func(f: PortFight.Fighter) -> bool:
		var spot := field.fight.spot_of(f.place)
		return Vector2(f.actor.at.x - spot[0].x, f.actor.at.z - spot[0].z).length() < 5 and absf(angle_difference(f.actor.heading, spot[1])) < 0.01), true)
	tell("and it gets dark behind the pages", field.showing._dark.color.r, 0.0)
	tell("back in the room: out of black, within 10 rounds", back(), ["000000", true, true])
	await open(MAGE)
	var mage: PortFighter = field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == MAGE)[0].actor
	foe().at = mage.at + Vector3(0, 0, 400)
	mage.target = foe()
	mage.spell.big(mage, 1, foe())
	mage.spell.need = 1000
	for i in 300:
		rounds(1)
		if field.fight.shown.all:
			break
	var gathers := field.fight.shown.all.size()
	foe().defeated = true
	foe().gone = true
	foe().shown = false
	rounds(int(PortShown.FADES) + 4)
	tell("won while a mage prepares a spell: the light in his hands goes when he cheers", [gathers > 0, field.showing != null, field.fight.shown.all.size()], [true, true, 0])
	await open()
	var leader := field.fight.led.actor as PortFighter
	leader.calls_out(PortCalls.LONG)
	for i in 300:
		rounds(1)
		if field.calls._drawn:
			break
	var speaks := [field.calls._busts.shows(leader.id), field.calls._drawn != null]
	field._game_over()
	rounds(int(PortCalls.FADES) + 3)
	tell("lost while somebody speaks: his picture and its frame go, only the letters stay", [speaks, field.calls._busts.shows(leader.id), field.calls._drawn != null], [[true, true], false, false])
	await open()
	var friend: PortFighter = field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == 2)[0].actor
	friend.come_back(10)
	foe().defeated = true
	foe().gone = true
	foe().shown = false
	rounds(5)
	var early := field.showing != null
	rounds(40)
	tell("won while a friend comes back to life: the pages wait for him", [early, friend.returning, field.showing != null], [false, false, true])
	await open()
	tell("the enemies run", field.fight.end.flee(field.fight, 1), true)
	rounds(PortFightEnd.RUNS_FOR + 1)
	tell("won by it: white behind the pages", [field.showing != null, not field.showing.won.is_empty(), field.showing._dark.color.r > 0.8], [true, true, true])
	tell("back in the room: out of that white, within 10 rounds", back(), ["e0e0e0", true, true])
	await open()
	var jack := field.fight.led.actor as PortFighter
	tell("the party runs", field.fight.end.flee(field.fight, 0), true)
	rounds(PortFightEnd.RUNS_FOR - 1)
	var seen := [jack.shown]
	var had := int(jack.values.record["hp"])
	rounds(2)
	seen.append(jack.shown)
	rounds(10)
	tell("they are seen all the time", seen + [jack.shown], [true, true, true])
	tell("and nothing harms them", int(jack.values.record["hp"]), had)
	tell("white", field.showing._dark.color.r > 0.8, true)
	tell("back in the room after a flight: out of that white, within 10 rounds", back(), ["e0e0e0", true, true])
	tell("the flight counts as neither won nor lost, and nothing has him", [field.people.days.last_fight & 0xff00, field.state.flags[0], field.jack.shown], [0x8300, 0, true])
	await open()                                         # an order that names a scene there is no file for
	field.state.after = [55, 2]
	field.people.days.fight.makes_room = true
	foe().defeated = true
	foe().gone = true
	foe().beaten_by = field.fight.led.actor
	rounds(2)
	back()
	rounds(60)
	tell("a scene that is not there follows: he is back in the light and free", [field.people.room, field.people.dark, field.state.flags[0], field.people.holds_leader()], [0xa3, 0.0, 0, false])
	for over: bool in [false, true]:                     # a volty attack wished in the round of the decision does not begin (Fight_Run asks for the end first)
		await open()
		var her := foe()
		var he := field.fight.led.actor as PortFighter
		field.fight.missiles.clear()
		for sort in range(1, 5):
			field.state.flags[PortVolty.LEARNED + sort] = 1
		rounds(60)
		he.target = her
		(he.volty.keeper if he.volty.keeper else he.volty).points = 100
		he.asks_blast = true
		if over:                                         # by the time: the one he aims at still stands
			field.fight.end.rules = [[0, 0], [0, 0], [22, 1]]
		rounds(1)
		tell("a volty attack is wished, the fight is decided in the same round: %s" % over, [field.fight.blast != null, field.showing != null], [not over, over])
	for blasted: bool in [false, true]:                  # the party has lost: by a blow, or by a volty attack behind whose film he only begins to fall
		await open()
		var falls := field.fight.led.actor as PortFighter
		rounds(60)
		field.fight.end.rules = [[9, 0], [37, 0], [0, 0]]
		falls.at += Vector3(200, 0, 0)
		var blow: Array = [PortFighter.FALLS, PortFighter.LIES]
		falls.values.record["hp"] = 0
		falls.die()
		falls.hurt = PortFighter.FALLS
		falls._comes = [PortFighter.FALL, 3]
		falls.push.prepare(12, 1, 0)                     # and is thrown
		falls.push.begin()
		var highest := falls.at.y      # up is less
		var now_at := falls.at.y
		falls.notes.was_blasted = blasted
		var waited := 0
		while not field.showing and waited < 300:
			rounds(1)
			waited += 1
		var way := [falls.hurt]
		var stood := false
		var dark_after := 0
		var lay_after := 0
		var n := 0
		while field.fight and n < 400:
			rounds(1)
			n += 1
			if not field.fight:
				break
			highest = minf(highest, falls.at.y)
			now_at = falls.at.y
			stood = stood or not falls.moves.now in [PortFighter.FALL, PortFighter.LIE]
			if blasted and falls.hurt == PortFighter.LIES and not lay_after:
				lay_after = n
			if Array(field.showing._lost_dark._corners).max() and not dark_after:
				dark_after = n
		tell("lost by a volty attack: %s. The fight is decided while he" % blasted, way[0], blow[0 if blasted else 1])
		tell("he flies on and comes down", [highest < now_at - 5 if blasted else true, falls.push.flies()], [true, false])
		tell("he does not stand up before it is black", stood, false)
		tell("it gets dark 3 rounds behind the end; behind the film when he lies and 2 more have gone", dark_after - lay_after, 2 if blasted else 3)
		tell("and takes 51 rounds", n - dark_after, 50)
	await open()                                         # the game is over while something flies
	var last := field.fight.led.actor as PortFighter
	last.at += Vector3(300, 0, 0)
	last.values.record["hp"] = 0
	last.die()
	for i in 600:
		rounds(1)
		if field._lost:
			break
	var m: PortMissiles.Missile = field.fight.missiles.all[0] if field.fight.missiles.all else null
	var from: Vector3 = m.at if m else Vector3.ZERO
	rounds(1)
	tell("game over: what flies goes on and harms nobody", [m != null and m.at != from, field.fight.missiles.harmless], [true, true])
	for i in 600:
		rounds(1)
		if field.fight_scene == null or not foe().shown:
			break
	var spot := field.fight.spot_of(field.fight.led.place)
	tell("behind the old picture it is gone, and Jack stands where he began", [field.fight.missiles.all.size(), Vector2(last.at.x - spot[0].x, last.at.z - spot[0].z).length() < 5], [0, true])
	await open()
	field._presses = 0x2000
	field._leave_fight()
	tell("a button pressed in the fight is forgotten behind it", field._presses, 0)
	print("fight_after_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
