extends "res://port/hits_check.gd"
## Single rules of the links and of volty attacks, each set up by hand: who can be aimed at, what a guarded hit brings, where members stand and look, what the
## Wave Link holds, and when a volty attack begins. The links as a whole are in links_check.gd.

const PARTY := [1, 2, 3, 8]  # persons, the leader first
const FAR := 5000.0  # cm, nobody looks so far


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_hidden()
	_free_gauge()
	_own_targets()
	_wide_leader()
	_thrown_in_wide()
	_row_stays()
	_wave_holds()
	_circle_ready()
	_turns_on_guard()
	_line_turns()
	_cross_held()
	_which_attack()
	_answers_early()
	_blast_before_link()
	_blast_waits()
	_one_wish()
	_wish_begins_later()
	_wish_of_an_enemy()
	_wish_of_one_called_back()
	_wish_by_name()
	_wish_holds_a_link()
	_script_hears_no()
	_on_guard()
	_wide_pictures()
	_shows_nothing_lost()
	_round_enemies_only()
	_one_less_out()
	_who_takes_part()
	_party_slots()
	_no_room_for_nobody()
	_walks_up_fast()
	_near_enough()
	_own_height()
	_leaps()
	_measures_to_shapes()
	print("ends: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A fight of four against two goblins without scripts, with this link running. [fight, link, leader, members.., first enemy, second enemy]; the link is null for 0.
func _linked(number: int, rounds := 400) -> Array:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	var order := []
	for i in 4:
		order.append({who = PARTY[i], copy = 0, words = [PortFight.JACKS_PLACES + i, 20, 0]})
	order[0]["worn"] = [81, 584, 586, 339]                 # a weapon first
	for i in 2:
		order.append({who = GOBLIN, copy = i, words = [1 + i | PortFight.NO_SCRIPT << 16, 0, 1]})
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, PARTY, 1, {}, false)
	var all: Array = f.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	for a: PortFighter in all.slice(4):
		a.brain = null
		a.at += Vector3(FAR, 0, 0)
	all[0].leads = true
	all[0].gauge = 100
	if number:
		f.links.begin(all[0], number, all)
	for i in rounds if number else 0:
		if all[0].link and all[0].link.step == 3:
			break
		f.step()
	return [f, all[0].link] + all


## On a slope: the place of a member lies at his own height, so who stands on it does not hurry because the leader stands lower.
func _own_height() -> void:
	var x := _linked(PortLinks.LINE)
	var links: PortLinks = x[0].links
	var m: PortFighter = x[3]
	var n: int = x[1].members.find(m)
	var there: Vector3 = links.place(x[1], n)[0]
	m.at = there - Vector3(0, 300, 0)
	there = links.place(x[1], n)[0]
	tell("On a slope: the height of his place is his own", is_equal_approx(there.y, m.at.y), true)
	var how: Dictionary = x[1].how[m]
	how.speed = 1.0
	links._pace_for(m, how, there)
	tell("and he slows down there", snappedf(how.speed, 0.01), 0.92)


## Wave Link: the walk up to the target is three times as fast as usual, his own bonus taken out.
func _walks_up_fast() -> void:
	var x := _linked(PortLinks.WAVE)
	var m: PortFighter = x[3]
	var how: Dictionary = x[1].how[m]
	how.step = PortLinks.STAND
	how.asked = PortLinks.APPROACH
	x[0].links._change_step(x[1], m, how)
	tell("Wave Link: speed of the walk to the target, with the bonus", snappedf(how.speed * (1.0 + minf(m.effects.much(57), 50.0) / 100.0), 0.001), 3.0)
	x[0].free()


## Who comes within one and a half times the way of a picture, two rounds, is put on his place.
func _near_enough() -> void:
	var x := _linked(PortLinks.BOX)
	var m: PortFighter = x[3]
	var how: Dictionary = x[1].how[m]
	var got := []
	for off: float in [20.0, 28.0]:
		var there: Vector3 = x[0].links.place(x[1], x[1].members.find(m))[0]
		m.at = Vector3(there.x + off, m.at.y, there.z)
		how.last = m.at + Vector3(8, 0, 0)
		how.step = PortLinks.WALK
		how.asked = -1
		x[0].links.drive(m)
		got.append(roundi(Vector2(m.at.x - there.x, m.at.z - there.z).length()))
	tell("8 a round: how far from his place he is, who was 20 and 28 away", got, [0, 28])
	x[0].free()


## A leap comes down on the ground under the goal; who is thrown down in it still goes on for a picture; the next one lines up behind the place that was wanted, not where a wall ends it.
func _leaps() -> void:
	var x := _linked(PortLinks.WAVE)
	var links: PortLinks = x[0].links
	var l: PortLinks.Link = x[1]
	var m: PortFighter = x[3]
	var goal := m.at + Vector3(0, -300, 100)
	links._leap(l, m, goal)
	var low: float = l.leaps[m][1].y
	m.ground.under(Vector3(goal.x, m.at.y, goal.z))
	tell("a leap to a place given 3 m too high ends on the ground", [m.ground._open(), absf(low - m.ground.y) < 0.1], [true, true])
	for i in 3:
		links.carries(m)
	m.hurt = PortFighter.FALLS
	tell("thrown down in the air: is he still carried in the next rounds", [links.carries(m), links.carries(m), links.carries(m)], [true, true, false])
	m.hurt = PortFighter.WELL
	var next: PortFighter = x[4]
	links._leap(l, m, m.at + Vector3(300, 0, 0))
	var wanted: Vector3 = m.at + Vector3(300, 0, 0)
	l.leaps[m][1] = m.at + Vector3(100, 0, 0)
	l.wave[next] = [1, 0.0]
	l.members[0].brain = null
	next.target = null
	links._wave(l)
	var got: Vector3 = l.waits[next][1] if l.waits.has(next) else Vector3.INF
	tell("Wave Link: the next one lines up behind the place that was wanted", roundi(Vector2(got.x - wanted.x, got.z - wanted.z).length()), roundi(PortLinks.WAVE_BEHIND + m.wide + next.wide))
	x[0].free()


## Wave Link: whether he is too far behind the one before him goes by the balls that can be struck; they hang above the ground, so their edge is farther off than the radius says.
func _measures_to_shapes() -> void:
	var x := _linked(PortLinks.WAVE)
	var t: PortFighter = x[2]
	var m: PortFighter = x[3]
	var far := 35.0 + m.wide + t.wide
	m.at = t.at + PortLinks._turned(0, -(far + t.wide - 0.5), t.heading)
	var edge: Vector3 = t.blows.nearest(t, PortBlows.IS_HIT, m.at)[0]
	var there: Vector3 = x[0].links._behind(m, t)
	print("       to the radius %.1f, to the balls %.1f, wanted %.1f" % [far - 0.5, Vector2(m.at.x - edge.x, m.at.z - edge.z).length(), far])
	tell("Wave Link: half a unit within the radius he still has to come nearer", roundi(Vector2(there.x - t.at.x, there.z - t.at.z).length()), roundi(far))
	x[0].free()


## A script lets whoever is in a link walk: to somebody, in a direction. He goes round enemies only, however the way is ordered.
func _round_enemies_only() -> void:
	var got := []
	for number: int in [0, PortLinks.BOX]:
		var x := _linked(number)
		var b := PortBrain.new()
		b.me = x[2]
		b.all.assign(x.slice(2))
		b._data.resize(20)
		b._data.encode_float(4, 1.0)
		b._data.encode_float(8, 0.0)
		b._data.encode_s32(12, x[6].id)
		b._data.encode_s32(16, PortFighter.ROUND_OTHERS)
		b._do(0x2001, 0b0101111101, 0, 0)
		got.append(x[2]._goes.bits)
		b._data.encode_s32(12, PortFighter.ROUND_OTHERS)
		b._do(0x2004, 0b01111101, 0, 0)
		got.append(x[2]._goes.bits)
		x[0].free()
	tell("walks to somebody, ahead, without a link and in one: the bits of his way", got, [1, 1, 9, 9])


## Wide Link: a figure he has sent off goes, and he has one less out; below 0 it is as if the attack had just begun, and stays so.
func _one_less_out() -> void:
	var x := _linked(PortLinks.WIDE)
	var got := []
	var figure := int((x[0].missiles._figures as Dictionary).keys()[0])
	for had: int in [2, 0, -1]:
		x[1].wide[x[3]] = [4, 0.0, 0.0, had, false]
		var m: PortMissiles.Missile = x[0].missiles._new(figure, 0, x[3])
		x[0].missiles.all.append(m)
		x[0].missiles._remove(m)
		got.append(x[1].wide[x[3]][3])
	tell("Wide Link: how many a member has out when one of 2, of 0 and of none is gone", got, [1, -1, -1])
	x[0].free()


## The computer's links: who came in the middle of the fight or runs away does not count for the three it takes.
func _who_takes_part() -> void:
	var x := _linked(0)
	var f: PortFight = x[0]
	var three: Array = x.slice(2, 5)
	for a: PortFighter in x.slice(2):
		a.side = 1 if a in three else 2
	var how_many := func() -> int: return f.links.can(x[2], PortLinks.WAVE, f.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)).size()
	var got := [how_many.call()]
	var third: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == x[4])[0]
	third.joined = true
	got.append(how_many.call())
	third.joined = false
	f.end._runs[third] = 10
	got.append(how_many.call())
	f.end._runs.clear()
	f.end.fled[third] = true
	got.append(how_many.call())
	tell("three of a side link; one came later, runs, has fled", got, [3, 0, 0, 0])
	f.free()


## Fighter_Init uses the original slot. A quiet end and question 9 have distinct codes.
func _party_slots() -> void:
	var x := _linked(0)
	var f: PortFight = x[0]
	var a: PortFighter = x[2]
	var all := x.slice(2)
	var state := PortState.new()
	state.party = [[1, false], [2, false, 2], [3, false, 3], [8, false, 4]]
	f.links.state = state
	f.links.data = data
	PortMore.store(state, data, PortLinks.WAVE, [0, 1, 3, 2])
	tell("party slots after an empty place and the reserve", [f.links._party_place(x[3], 1), f.links._party_place(x[4], 1), f.links._party_place(x[5], 1)], [3, 2, -1])
	tell("party cannot request any link", f.links.can(a, 0xffff, all).size(), 0)
	tell("link by number with a gap", f.links.begin(a, PortLinks.WAVE, all), true)
	a.gauge = 0
	tell("quiet end while leaping with no gauge", [f.links.begin(a, -1, all), a.link == null], [true, true])
	for member: PortFighter in all.slice(0, 4):
		member.side = 1
	a.gauge = 100
	tell("enemy leader can request any link", f.links.can(a, 0xffff, all).size() >= 3, true)
	f.free()


## A row with an empty place in it closes up: Wave and Wide Link.
func _no_room_for_nobody() -> void:
	var x := _linked(PortLinks.WIDE)
	var l: PortLinks.Link = x[1]
	l.members[1] = null
	var lead: PortFighter = l.leader()
	var off := func(n: int) -> int: return roundi(Vector2(x[0].links.place(l, n)[0].x - lead.at.x, x[0].links.place(l, n)[0].z - lead.at.z).length())
	var two: PortFighter = l.members[2]
	var three: PortFighter = l.members[3]
	tell("nobody in the second place: how far behind stand the third and the fourth", [off.call(2), off.call(3)],
		[roundi(lead.wide + 20 + two.wide), roundi(lead.wide + 20 + 2 * two.wide + 20 + three.wide)])
	x[0].free()


## Guard Link: nobody can aim at the leader, and whoever did has to look for somebody else.
func _hidden() -> void:
	var x := _linked(PortLinks.GUARD, 0)
	x[6].target = x[2]
	for i in 400:
		if x[1].step == 3:
			break
		x[0].step()
	tell("Guard Link: the leader can be aimed at, a member can, the enemy still aims at him", [x[2].aimable(), x[3].aimable(), x[6].target == x[2]], [false, true, false])
	x[0].links.end(x[1], true)
	tell("afterwards", x[2].aimable(), true)
	x[0].free()


## Each guarded hit gives 4, also one without damage.
func _free_gauge() -> void:
	var x := _linked(PortLinks.GUARD)
	x[2].gauge = 50
	for damage in [5, 0]:
		x[3].taken = {by = null, damage = damage, kind = 1, time = PortFighter.clock, count = x[3].taken["count"] + 1}
		x[0].links.tick(false)
	tell("Guard Link: the gauge after two guarded hits, one without damage", x[2].gauge, 58.0)
	x[0].free()


## Each member looks before himself; nobody there is no target.
func _own_targets() -> void:
	var x := _linked(PortLinks.GUARD)
	x[2].target = x[6]
	x[6].at = x[2].at + PortLinks._turned(0, 500, x[2].heading)
	x[7].at = x[2].at + PortLinks._turned(0, 600, x[2].heading + PI)
	var got := []
	for m: PortFighter in x[1].all().slice(1):
		x[0].links.drive(m)
		got.append([x[1].members.find(m), x.find(m.target)])
	got.sort()
	tell("Guard Link: place and target of each member (7 = the enemy behind the leader)", got, [[1, -1], [2, -1], [3, 7]])
	x[0].free()


## The leader's radius grows to 220 and comes back; the members at 200 are not pushed by him, and their blows do not carry them away.
func _wide_leader() -> void:
	var x := _linked(PortLinks.GUARD)
	var was: float = x[1].was_wide if "was_wide" in x[1] else x[2].wide
	for i in 60:
		x[0].step()
	var off: Array = x[1].all().slice(1).map(func(m: PortFighter) -> int: return roundi(Vector2(m.at.x - x[2].at.x, m.at.z - x[2].at.z).length()))
	tell("Guard Link: the leader's radius, and how far off the members stand", [x[2].wide, off], [220.0, [200, 200, 200]])
	tell("all four keep their place in a blow", PortLinks.HOLDS_PLACE.get(PortLinks.GUARD, []), [0, 1, 2, 3])
	x[0].links.end(x[1], true)
	tell("his radius afterwards", x[2].wide == was and was < 100, true)
	x[0].free()


## Wide Link: whoever is thrown is through with his three attacks.
func _thrown_in_wide() -> void:
	var x := _linked(PortLinks.WIDE)
	x[1].wide[x[3]] = [4, 0.0, 0.0, -1, false]
	x[3].throw_down(true)
	x[0].links._wide(x[1])
	tell("Wide Link: thrown (state 9) between two of the three attacks, his step", [x[3].state(), x[1].wide[x[3]][0]], [9, 0])
	x[0].free()


## Wide Link: the row does not swing round while the leader strikes to the sides.
func _row_stays() -> void:
	var x := _linked(PortLinks.WIDE)
	var before: Array = x[0].links.place(x[1], 1)
	x[1].wide[x[2]] = [5, x[2].heading, 0.0, -1, false]
	x[2].heading += 2.0
	var now: Array = x[0].links.place(x[1], 1)
	tell("Wide Link: place 1 stays while the leader turns to the side", before[0].distance_to(now[0]) < 1 and is_equal_approx(before[1], now[1]), true)
	x[1].wide[x[2]][0] = 0
	tell("and turns with him otherwise", before[0].distance_to(x[0].links.place(x[1], 1)[0]) > 10, true)
	x[0].free()


## Wave Link: between his attack and his leap a member does nothing of his own.
func _wave_holds() -> void:
	var x := _linked(PortLinks.WAVE)
	var m: PortFighter = x[1].members[1]
	x[1].wave[m] = [2, 0.0]
	x[1].how[m].step = PortLinks.STAND
	x[1].how[m].asked = -1
	x[1].how[m].changed = false
	m.heading += 2.0
	m.at += Vector3(100, 0, 0)
	var way := m.heading
	for i in 5:
		x[0].links.drive(m)
	tell("Wave Link: held, he neither turns nor walks", [m.heading == way, x[1].how[m].step], [true, PortLinks.STAND])
	x[1].wave[m] = [0, 0.0]
	for i in 5:
		x[0].links.drive(m)
	tell("free, he turns", m.heading == way, false)
	x[0].free()


## On guard members turn to the target; in the Guard Link outwards.
func _turns_on_guard() -> void:
	for number: int in [PortLinks.LINE, PortLinks.GUARD]:
		var x := _linked(number)
		var m: PortFighter = x[1].members[1]
		x[2].target = x[6]
		x[6].at = m.at + PortLinks._turned(0, 600, x[2].heading + 2.0)
		x[1].how[m].step = PortLinks.GUARDS
		x[0].cross = true
		for i in 60:
			x[1].how[m].step = PortLinks.GUARDS
			x[0].links.drive(m)
		var to: float = x[2].heading + 2.0 if number == PortLinks.LINE else x[0].links.place(x[1], 1)[1]
		tell("%s Link: on guard he looks at %s" % (["Line", "the target"] if number == PortLinks.LINE else ["Guard", "his side"]), absf(wrapf(m.heading - to, -PI, PI)) < 0.1, true)
		x[0].free()


## Line Link: a member who strikes turns in the direction of the link, even while he strikes.
func _line_turns() -> void:
	var x := _linked(PortLinks.LINE)
	var m: PortFighter = x[1].members[1]
	x[2].target = x[6]
	m.heading = x[2].heading + 1.0
	x[1].how[m].step = PortLinks.ATTACKS
	x[0].links._enter_step(x[1], m, x[1].how[m])
	for i in 8:
		x[0].links.drive(m)
	tell("Line Link: he strikes in the direction of the link", absf(wrapf(m.heading - x[2].heading, -PI, PI)) < 0.1, true)
	x[0].free()


## Cross held: the members go along with the leader, but do not swing round with him.
func _cross_held() -> void:
	var x := _linked(PortLinks.LINE)
	var links: PortLinks = x[0].links
	var m: PortFighter = x[1].members[1]
	var before: Array = links.place(x[1], 1)
	links.cross_held = true
	x[2].by_hand = true
	links.drive(m)
	x[2].at += Vector3(30, 0, 40)
	x[2].heading += 1.0
	links.drive(m)
	var now: Array = links.place(x[1], 1)
	tell("cross held: how far his place has moved, and his direction", [(now[0] - before[0]).round(), is_equal_approx(now[1], before[1])], [Vector3(30, 0, 40), true])
	links.cross_held = false
	links.drive(m)
	tell("let go: he looks as the leader does", is_equal_approx(links.place(x[1], 1)[1], x[2].heading), true)
	x[0].free()


## A shot that lands while he already makes his volty blow is an ordinary hit all the same.
func _which_attack() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var foe: PortFighter = x[3]
	var blow := _blow_of(me)
	foe.counts_only = 3
	me.planned = PortVolty.BLOW
	foe.take(me, blow[0], blow[1], false, me.at)
	tell("an ordinary shot during his volty blow: does the gauge rise, volty hits counted", [me.volty.points > 0, foe.counted[0]], [true, 0])
	var points := me.volty.points
	me.planned = 0
	me.blows.attacks[str(PortBlows.motion(PortVolty.BLOW))] = blow[1].duplicate()
	foe.take(me, blow[0], me.blows.attacks[str(PortBlows.motion(PortVolty.BLOW))])
	tell("a hit of the volty blow itself", [me.volty.points == points, foe.counted[0]], [true, 1])
	x[0].free()


## Who has landed answers the leader while the others still leap.
func _answers_early() -> void:
	var x := _linked(PortLinks.LINE)
	var m: PortFighter = x[1].members[1]
	x[1].how[m].step = PortLinks.STAND
	x[1].step = 0
	tell("what he answers before the link runs", x[0].links._answers(x[1], m, x[1].how[m]), 7)
	x[0].free()


## Makes everything ready for the leader's volty attack. The fighter's entry in the fight.
func _ready_to_blast(x: Array) -> PortFight.Fighter:
	x[2].target = x[6]
	x[2].volty.points = PortVolty.FULL
	return x[0].fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor == x[2])[0]


## A volty attack may begin while the members of a link still leap, not in the running link.
func _blast_before_link() -> void:
	var x := _linked(PortLinks.LINE, 0)
	var f := _ready_to_blast(x)
	var early: bool = x[0]._may_blast(f)
	for i in 400:
		if x[1].step == 3:
			break
		x[0].step()
	x[2].volty.points = PortVolty.FULL
	tell("volty attack: while they leap, in the running link", [early, x[0]._may_blast(f)], [true, false])
	x[0].free()


## Asked for and then prevented, it begins as soon as it can; never later than in the round of the press when nothing prevents it.
func _blast_waits() -> void:
	for hit: bool in [false, true]:
		var x := _linked(0)
		for i in 5:
			x[0].step()
		_ready_to_blast(x)
		var me: PortFighter = x[2]
		x[0].cross = true
		x[0].square = true
		if hit:                                              # an enemy later in this round throws him down: here right behind his own turn
			me.lead(Vector2.ZERO, 0.0, [], false, true, true)
			x[0].cross = false
			x[0].square = false
			me.throw_down(true)
		var rounds := 0
		while not x[0].blast and rounds < 600:
			x[0].step()
			rounds += 1
		if hit:
			tell("thrown down in the round of the press: the volty attack begins all the same, at the end of the round", rounds <= 1 and x[0].blast != null, true)
		else:
			tell("nothing prevents it: rounds until it begins", rounds, 1)
		x[0].free()


## A companion asks for a volty attack and is defeated in the same round. Nothing takes the wish back: whoever asks behind him is not heard, not even
## the player (Fight_AskForBlast), and nothing but the companion's own return lets it begin (Fight_Run).
func _one_wish() -> void:
	var x := _linked(0)
	for i in 5:
		x[0].step()
	_ready_to_blast(x)
	x[3].volty.set_to(100)
	x[3].asks_blast = true
	x[3].could_blast = true
	x[3].defeated = true
	x[0].step()
	tell("a companion asks and is defeated at once: his wish stays", x[0].wants_blast != null and x[0].wants_blast.actor == x[3], true)
	for i in 120:
		x[0].step()
	x[0].cross = true
	x[0].square = true
	x[0].step()
	tell("the player's volty attack begins, the companion's wish still stands", [x[0].blast != null, x[0].wants_blast != null], [false, true])
	x[0].free()


## Somebody asks for a volty attack in this round and it cannot begin.
func _asks_in_vain(x: Array, who: PortFighter) -> void:
	who.target = x[6] if who.side == 0 else x[2]
	who.volty.set_to(PortVolty.FULL)
	who.asks_blast = true
	who.could_blast = true
	who.effects.ailment = PortEffects.FROZEN
	who.effects.left = PortEffects.LENGTH[PortEffects.FROZEN]
	x[0].step()


## The wish of a companion begins by itself as soon as he can again, however long that took.
func _wish_begins_later() -> void:
	var x := _linked(0)
	_asks_in_vain(x, x[3])
	for i in 100:
		x[0].step()
	var before: bool = x[0].blast != null
	x[3].effects.cure()
	x[3].volty.set_to(PortVolty.FULL)
	x[3].target = x[6]
	var rounds := 0
	while not x[0].blast and rounds < 300:
		x[0].step()
		rounds += 1
	tell("a companion asks and is frozen: his volty attack in the ice, by itself behind it", [before, x[0].blast != null and x[0].blast.by == x[3]], [false, true])
	x[0].free()


## The wish of an enemy keeps the player from his as well: there is one for the whole fight.
func _wish_of_an_enemy() -> void:
	var x := _linked(0)
	for i in 5:
		x[0].step()
	_asks_in_vain(x, x[6])
	x[6].defeated = true
	_ready_to_blast(x)
	x[2].target = x[7]
	x[0].cross = true
	x[0].square = true
	x[0].step()
	tell("an enemy has asked and is defeated: the player's volty attack begins", x[0].blast != null, false)
	x[0].free()


## Called back he is the same person: what he had asked for before he fell begins as soon as his gauge is full.
func _wish_of_one_called_back() -> void:
	var x := _linked(0)
	_asks_in_vain(x, x[3])
	x[3].effects.cure()
	x[3].defeated = true
	x[3].shown = false
	for i in 10:
		x[0].step()
	x[0].bring_back(x[0].fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor == x[3])[0])
	x[3].brain = null
	var rounds := 0
	while not x[0].blast and rounds < 300:
		x[3].volty.set_to(PortVolty.FULL)
		x[3].target = x[6]
		x[0].step()
		rounds += 1
	tell("called back, with a full gauge: the volty attack he had asked for before", x[0].blast != null and x[0].blast.by == x[3], true)
	x[0].free()


## Who has been made anew with the same person and copy is heard for the one who is gone.
func _wish_by_name() -> void:
	var x := _linked(0)
	_asks_in_vain(x, x[3])
	x[3].defeated = true
	x[3].gone = true
	var first: PortFight.Fighter = x[0].wants_blast
	var anew := PortFight.Fighter.new()
	anew.id = first.id
	anew.copy = first.copy
	anew.actor = x[4]
	x[0].fighters.append(anew)
	tell("the wish is kept by person and copy", x[0]._who_wished() == anew, true)
	x[0].fighters.erase(anew)
	x[0].free()


## No link gets beyond the point where all have come while a wish stands (Fight_IsHeld with 1), and it goes on when the wish is gone.
func _wish_holds_a_link() -> void:
	var x := _linked(PortLinks.LINE, 0)
	_asks_in_vain(x, x[6])
	for i in 400:
		x[0].step()
	var waits: int = x[1].step
	x[0].wants_blast = null
	for i in 5:
		x[0].step()
	tell("a link while the wish of an enemy stands, and behind it", [waits, x[1].step], [1, 2])
	x[0].free()


## The battle script of somebody who asks behind another one hears that it did not begin.
func _script_hears_no() -> void:
	var x := _linked(0)
	var said := []
	for other: bool in [false, true]:
		var b: PortBrain = x[3].brain
		x[3].target = x[6]
		x[3].volty.set_to(PortVolty.FULL)
		x[3].asks_blast = false
		x[4].waits_for_blast = other
		b.r[0] = -1
		b._attack(106)
		said.append([b.r[0], x[3].asks_blast])
	tell("volty attack by a script: alone, behind the wish of somebody else", said, [[1, true], [0, false]])
	x[0].free()


## A member on guard may answer a dodge and an attack of the leader, no new guard (LinkStep_FollowBits3).
func _on_guard() -> void:
	var x := _linked(PortLinks.LINE)
	var m: PortFighter = x[1].members[1]
	x[1].how[m].step = PortLinks.GUARDS
	tell("what he answers while he guards", x[0].links._answers(x[1], m, x[1].how[m]), 6)
	x[0].free()


## Wide Link: a member's step of attack looks after five pictures, ten rounds or more, whether his attacks are done (WideLink_AttackUpdate).
func _wide_pictures() -> void:
	var x := _linked(PortLinks.WIDE)
	var l: PortLinks.Link = x[1]
	var m: PortFighter = l.members[1]
	var how: Dictionary = l.how[m]
	how.step = PortLinks.ATTACKS
	how.asked = -1
	how.wide_waits = PortLinks.WIDE_WAITS
	l.wished.erase(m)
	l.wide.erase(m)
	x[2].brain = null
	var n := 0
	while how.asked != PortLinks.STAND and how.step == PortLinks.ATTACKS and n < 40:
		x[0].step()
		n += 1
	tell("rounds in the step of attack, 11 to 13", n >= 11 and n <= 13, true)
	print("    %d rounds" % n)
	x[0].free()


## Kamikaze Link: an explosion that took nothing shows a 0 over the one who jumped (KamikazeLink_Update, Fighter_LoseHp).
func _shows_nothing_lost() -> void:
	var x := _linked(PortLinks.KAMIKAZE)
	var m: PortFighter = x[1].members[1]
	var b := PortMissiles.Missile.new()
	b.last_damage = 0
	b.state = PortMissiles.FLIES
	var deed: PortLinkDeeds.Kamikaze = x[1].deed
	deed.blasts[m] = [b]
	m.news.clear()
	deed.tick()
	tell("numbers over him", m.news.map(func(n: Dictionary) -> int: return n.damage), [0])
	x[0].free()


## LinkCircle_Update must see the members at their places before the sign or timer starts.
func _circle_ready() -> void:
	var x := _linked(PortLinks.CIRCLE)
	var l: PortLinks.Link = x[1]
	var member: PortFighter = l.members[1]
	l.how[member].step = PortLinks.WALK
	tell("circle still assembling", PortLinks.circle_ready(l), false)
	l.how[member].step = PortLinks.STAND
	tell("circle ready", PortLinks.circle_ready(l), true)
	l.leaps[member] = []
	tell("circle member in flight", PortLinks.circle_ready(l), false)
	l.leaps.erase(member)
	x[0].free()
