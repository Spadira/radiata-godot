extends "res://port/calls_check.gd"
## Single rules of what is called out, of miracles and of fleeing, each set up by hand:  -s port/shouts_check.gd
## Many are after one, the pause after a miracle, the defeated when the others flee, pain from fire, what stands still at a hit, and somebody who leaves while he talks.

var fight: PortFight
var c: PortCalls
var jack: PortFighter
var ganz: PortFighter
var jarvis: PortFighter
var foes: Array                    # the two enemies


## All of them, in the fight of calls_check.gd.
func _go() -> void:
	await open()
	fight = field.fight
	c = field.calls
	jack = fight.led.actor
	ganz = _one(2)
	jarvis = _one(47)
	foes = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side != 0).map(func(f: PortFight.Fighter) -> PortFighter: return f.actor)
	for f in fight.fighters:                             # nobody acts by himself
		(f.actor as PortFighter).brain = null
	rounds(30)
	_many()
	_pause_of_miracles()
	_cry_of_the_burning()
	_burning_on_the_way()
	_world_stands()
	_leaves_talking()
	_lines_of_a_lesson()
	_plain_in_his_picture()
	_defeated_flee()
	print("ends: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Who calls out while a fight makes him brighter is as usual in his picture (Shout_IsOver).
func _plain_in_his_picture() -> void:
	c.end_all()
	rounds(90)
	ganz.brighten(2, 0)
	c.start(ganz, PortCalls.STRONGER)
	var n := until(c, PortCalls.STRONGER, 90)
	rounds(3)
	var his: PortBusts.Bust = c._busts._picture_of(ganz.id)
	tell("he glows, his picture does not", [n >= 0, ganz.light(), his.paint.value(PortPaint.COLOUR, PortActor.GLOWS, -1) if his and his.paint else null], [true, Vector3.ONE * 2, Vector3.ONE])
	ganz.brighten(1, 0)
	c.end_all()
	rounds(90)


## There is one message for calls and scripts (Shout_Play, Cmd89_Message, Shout_StopText): each takes the other's place, and the end of a call closes whatever is up.
func _lines_of_a_lesson() -> void:
	c.end_all()
	rounds(5)
	var line := c._people.message
	var said: Array = c._words(ganz.id, PortCalls.MANY).text
	var begin := func() -> void: line.start(1, JSON.parse_string(JSON.stringify(said)), func(_who: int) -> String: return "", ganz.id)
	begin.call()
	foes[0].target = ganz
	foes[1].target = ganz
	jarvis.target = ganz
	c.start(ganz, PortCalls.MANY)
	var before := line.up
	var n := until(c, PortCalls.MANY, 90)
	tell("a line of a script is up; a call closes it", [before, n >= 0, line.up, c.message.up], [true, true, false, true])
	begin.call()
	rounds(2)
	tell("another line takes the place of the call's words, its time goes on", [line.up, c.message.up, c.heard >= 0], [true, false, true])
	n = 0
	while line.up and n < 400:
		rounds(1)
		n += 1
	tell("with the end of the call that line goes, too, before its own time", [n < 185, line.up, c.message.up], [true, false, false])
	print("     after %d rounds" % n)
	c.end_all()
	jarvis.target = foes[0]


## The fighter with that person's number.
func _one(id: int) -> PortFighter:
	return fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == id)[0].actor


## The third who turns on somebody makes him call out, not the second, and not in the first half minute.
func _many() -> void:
	var got := []
	for at: float in [1799.0, 1800.0]:
		c.end_all()
		for f in fight.fighters:
			(f.actor as PortFighter).target = null
		c.time = at
		foes[0].target = ganz
		foes[1].target = ganz
		got.append(c.find(ganz, PortCalls.MANY) != null)
		jarvis.target = ganz                             # any third person will do
		got.append(c.find(ganz, PortCalls.MANY) != null)
	tell("many after one: with the second and the third, before half a minute and after", got, [false, false, false, true])
	tell("and he says so", until(c, PortCalls.MANY, 90) >= 0, true)
	jarvis.target = null
	c.end_all()
	jarvis.target = foes[0]
	tell("not for an enemy", c.row.size(), 0)


## The pause runs from letting go, and a hit does not take it away.
func _pause_of_miracles() -> void:
	var me: PortFighter = foes[0]
	for n: int in [PortSpell.PREPARE, PortSpell.LET_GO]:      # the goblin has neither movement: he borrows a blow
		me.moves.moves[n] = me.moves.moves[PortBlows.motion(0)]
	var s := me.spell
	s._begin(null)
	s.miracle = true
	s.need = 0
	s.pause = 0
	var n := 0
	while s.state != PortSpell.GONE and n < 600:
		rounds(1)
		n += 1
	tell("he lets go; the pause then", [s.state == PortSpell.GONE, s.pause], [true, 210.0])
	rounds(10)
	me.stop()                                            # what a hit does to it
	tell("hit ten rounds later: no spell any more, but the pause", [s.state == PortSpell.NONE, s.pause], [true, 200.0])
	s.pause = 0


## Fire hurts one while another talks: the cry cuts the other off. A hit does not.
func _cry_of_the_burning() -> void:
	for burns: bool in [false, true]:
		c.end_all()
		rounds(70)
		ganz.calls_out(PortCalls.LONG)
		until(c, PortCalls.LONG)
		rounds(70)
		if burns:
			jarvis.smart()
		else:
			jarvis._cry()
		tell("%s: the first of the row" % ["fire" if burns else "a hit"], numbers(c).slice(0, 1), [PortCalls.CRY if burns else PortCalls.LONG])
	rounds(200)
	c.end_all()


## Fire breaks off the walk up to a big spell, also that of the one the player leads (Blaze_Update).
func _burning_on_the_way() -> void:
	var got := []
	for f: PortFighter in [jarvis, jack]:
		f.stop()
		f.hurt = 0
		f.by_hand = f == jack
		f.alone = false
		f.spell.state = PortSpell.WALKS
		got.append([f.state(), f.smart(), f.spell.state == PortSpell.NONE])
		f.stop()
		f.hurt = 0
	tell("on the way to a big spell (state 4), burning: shown, broken off; a companion, then Jack", got, [[4, true, true], [4, true, true]])


## While the world stands still at a hit no time goes by for the calls.
func _world_stands() -> void:
	c.end_all()
	rounds(70)
	var was := [c.time, fight.end.time]
	fight.still = 11                                     # the first of them is the round of the blow
	rounds(10)
	tell("the world stands still for ten rounds: time of the calls, of the fight", [c.time - was[0], fight.end.time - was[1]], [0.0, 0.0])
	rounds(10)
	tell("ten rounds later", [c.time - was[0], fight.end.time - was[1]], [10.0, 10.0])


## Who is taken out of the fight while he talks does not silence the others.
func _leaves_talking() -> void:
	c.end_all()
	rounds(70)
	ganz.calls_out(PortCalls.LONG)
	until(c, PortCalls.LONG)
	jarvis.calls_out(PortCalls.LONGER)
	ganz.leaves()
	tell("rounds until the next one is heard", until(c, PortCalls.LONGER, 200), 60)
	ganz.gone = false
	ganz.shown = true
	c.end_all()


## Everybody flees, and one of them has just been defeated: all have fled after one second.
func _defeated_flee() -> void:
	var end := fight.end
	end.rules = [[6, 0], [0, 0], [0, 0]]
	ganz.defeated = true
	end.flee(fight, 0)
	var n := 0
	while not end._met(6, 0, fight) and n < 300:
		end._run(fight)
		n += 1
	tell("one is defeated: rounds until all have fled; is he still to be seen, are the others, who run on until it is white", [n, ganz.shown, jarvis.shown], [60, true, true])
