class_name PortLinkDeedsCheck
extends RefCounted
## What single links do beyond their formation (link_deeds.gd), each once against one enemy with very many HP. links_check.gd runs it with its own
## party; every fault goes to `bad` (number of the link, what is wrong).

var bad: Callable
var party: Callable                # gives [fight, leader, everybody, the enemy] anew


## All of them, one after the other.
func all() -> void:
	_arrow()
	_square()
	_kamikaze()
	_attack()
	_box()
	_no_attacks()
	_what_begins()
	_doubts()
	_on_the_ground()


## A fight with this link running, everybody at his place; [] = it does not begin. [fight, leader, enemy, link].
func _with(n: int) -> Array:
	var made: Array = party.call()
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	if not fight.links.begin(jack, n, made[2]):
		bad.call(n, "the deed: the link does not begin")
		return []
	var l: PortLinks.Link = jack.link
	for i in 700:
		fight.step()
		if l.step == 3 and i > 400:
			return [fight, jack, made[3], l]
	bad.call(n, "the deed: formation timed out")
	return []


## Hits of this helper figure so far.
func _hits(fight: PortFight, figure: int) -> Array:
	return fight.missiles.hits.filter(func(h: Array) -> bool: return h[4] == figure)


## The charge: everybody runs, the arrow strikes the enemy, 120 rounds after the first hit it is over, and the leader staggers.
func _arrow() -> void:
	const N := PortLinks.ARROW
	var made := _with(N)
	if not made:
		return
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	var l: PortLinks.Link = made[3]
	var deed: PortLinkDeeds.Arrow = l.deed
	var from := jack.at
	var began := -1
	var over := -1
	var hit := -1
	var gauge := jack.gauge
	var walls := 0
	var far := 0.0
	var staggers := false
	var may_end := true
	var members_far := 0.0
	fight.strike = true
	for i in 1500:
		fight.step()
		if deed.charges:
			began = i if began < 0 else began
			walls += int(jack.walls_met)
			far = maxf(far, from.distance_to(jack.at))
			may_end = may_end and fight.links.may_end(l)
			if hit < 0 and _hits(fight, PortLinkDeeds.ARROW):
				hit = i
			for k in range(1, 4):
				if l.members[k] and i - began > 60 and not jack.walls_met:
					members_far = maxf(members_far, Vector2(l.members[k].at.x - fight.links.place(l, k)[0].x, l.members[k].at.z - fight.links.place(l, k)[0].z).length())
		elif began >= 0 and over < 0:
			over = i
		if over >= 0:
			staggers = staggers or jack.state() == 8
		if over >= 0 and i - over > 60:
			break
	print("Arrow, the charge: begins at %d, first hit at %d, %d hits, over at %d, %.0f far, %d rounds at a wall, gauge %.1f -> %.1f, members at most %.0f from their places" % [began, hit, _hits(fight, PortLinkDeeds.ARROW).size(), over, far, walls, gauge, jack.gauge, members_far])
	if began < 0 or over < 0:
		bad.call(N, "the charge does not begin or not end")
		return
	if hit < 0 or absi(over - hit - int(PortLinkDeeds.CHARGE_LEFT)) > 3 and walls == 0:
		bad.call(N, "the charge ends %d rounds after the first hit" % (over - hit))
	if may_end or not staggers or fight.links.forbids(jack):
		bad.call(N, "the link could be ended during the charge: %s; the leader staggers: %s; still held: %s" % [may_end, staggers, fight.links.forbids(jack) != 0])
	if absf(gauge - jack.gauge - floorf(walls * PortLinkDeeds.WALL_COSTS)) > 1.5:
		bad.call(N, "%d rounds at a wall cost %.1f" % [walls, gauge - jack.gauge])
	fight.links.close()


## The whirl: 120 rounds, 9 degrees in each, 10 of the gauge, the enemy struck; then everybody back at his place, and no second one for 60 rounds.
func _square() -> void:
	const N := PortLinks.SQUARE
	var made := _with(N)
	if not made:
		return
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	var foe: PortFighter = made[2]
	var l: PortLinks.Link = made[3]
	var deed: PortLinkDeeds.Square = l.deed
	var rounds := 0
	var turn := 0.0
	var was := 0.0
	var gauge := jack.gauge
	var members := l.all()
	var wide := 0.0                                      # the farthest somebody was from the circle
	var rose := 0.0                                      # what the hits gave the gauge meanwhile
	var last := jack.gauge
	fight.strike = true
	for i in 400:
		fight.step()
		rose += maxf(jack.gauge - last, 0.0)
		last = jack.gauge
		if fight.still > 1:                              # the world stands still for a hit of the whirl
			continue
		if deed.step == PortLinkDeeds.Square.CIRCLES and deed.who.has(jack):
			if rounds:
				turn += absf(wrapf(float(deed.who[jack]) - was, -PI, PI))
			was = deed.who[jack]
			rounds += 1
			for f: PortFighter in members:
				wide = maxf(wide, absf(Vector2(f.at.x - deed.middle.x, f.at.z - deed.middle.z).length() - deed.radius))
		elif rounds:
			break
	var hits := _hits(fight, PortLinkDeeds.WHIRL).size()
	print("Square, the whirl: %d rounds, %.0f degrees, radius %.0f, %d hits on the enemy, gauge %.1f -> %.1f" % [rounds, rad_to_deg(turn), deed.radius, hits, gauge, jack.gauge])
	if absi(rounds - int(PortLinkDeeds.WHIRLS)) > 2 or absf(rad_to_deg(turn) - 9.0 * (rounds - 1)) > 2:
		bad.call(N, "the whirl lasts %d rounds and turns %.0f degrees" % [rounds, rad_to_deg(turn)])
	if hits < 1 or wide > 0.5 or absf(gauge + rose - jack.gauge - PortLinkDeeds.WHIRL_COSTS) > 1.0:
		bad.call(N, "%d hits, %.1f off the circle, it cost %.1f" % [hits, wide, gauge + rose - jack.gauge])
	for i in 200:
		fight.step()
	if fight.links.forbids(jack) or not jack.link or deed.step != PortLinkDeeds.Square.WAITS:
		bad.call(N, "after the whirl: held %s, link %s, step %d" % [fight.links.forbids(jack) != 0, jack.link != null, deed.step])
	# somebody is not ready: the leader's attack is an ordinary one
	foe.at = jack.at + Vector3(sin(jack.heading), 0, cos(jack.heading)) * 300.0
	l.members[1].at += Vector3(400, 0, 0)
	for i in 4:                                          # until he has noticed and walks
		fight.step()
	fight.strike = true
	var struck := false
	for i in 30:
		fight.step()
		struck = struck or jack.state() in [3, 13]
	if not struck or deed.step == PortLinkDeeds.Square.CIRCLES:
		bad.call(N, "with a member away: strikes %s, circles %s" % [struck, deed.step == PortLinkDeeds.Square.CIRCLES])
	fight.links.close()


## The jumps: every member goes to his place, throws himself ahead, one explosion for each, and he pays 40 percent of what it took.
func _kamikaze() -> void:
	const N := PortLinks.KAMIKAZE
	var made := _with(N)
	if not made:
		return
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	var foe: PortFighter = made[2]
	var l: PortLinks.Link = made[3]
	foe.at = jack.at + Vector3(sin(jack.heading), 0, cos(jack.heading)) * 550.0
	var members := l.all().slice(1)
	var jumped := {}                                     # member -> from where
	var far := {}
	var had := {}
	var blasts := {}
	var touched := {}                                    # member -> round in which he first touches the ground
	var burst := {}                                      # member -> round of his explosion
	for f: PortFighter in members:
		f.effects._own.erase(55)                         # an ability of one of them heals all in the link; here only what the jump costs is looked at
		had[f] = int(f.values.record["hp"])
	fight.strike = true
	for i in 500:
		fight.step()
		for f: PortFighter in members:
			if l.how[f].step == PortLinks.JUMPS:
				if not jumped.has(f):
					jumped[f] = f.at
				far[f] = maxf(far.get(f, 0.0), Vector2(f.at.x - jumped[f].x, f.at.z - jumped[f].z).length())
			if f.push.state == PortThrow.BOUNCES and not touched.has(f):
				touched[f] = i
		for m: PortMissiles.Missile in fight.missiles.all:
			if m.figure == PortLinkDeeds.BLAST:
				blasts[m] = m.owner
				if not burst.has(m.owner):
					burst[m.owner] = i
		if jumped.size() == members.size() and i > 200 and members.all(func(f: PortFighter) -> bool: return l.how[f].step == PortLinks.STAND):
			break
		if not jack.link:
			break
	var hits := _hits(fight, PortLinkDeeds.BLAST)
	var told := []
	for f: PortFighter in members:
		var dealt := 0
		for h: Array in hits:
			if h[1] == f:
				dealt += ceili(PortLinkDeeds.PAYS * h[3] - 0.01)
		var paid: int = had[f] - int(f.values.record["hp"])
		var own := blasts.values().count(f)
		told.append("%d %s far, touches the ground in round %d, bursts in %d, %d explosions, pays %d for %d" % [f.id, "%.0f" % far[f] if far.has(f) else "not", touched.get(f, -1), burst.get(f, -1), own, paid, dealt])
		if own != 1 or not jumped.has(f):
			bad.call(N, "%d jumped %s and made %d explosions" % [f.id, jumped.has(f), own])
		elif touched.has(f) and burst[f] > touched[f] + 1:
			bad.call(N, "%d bursts %d rounds after he has touched the ground" % [f.id, burst[f] - touched[f]])
		elif paid != mini(dealt, had[f]) and paid != dealt:
			bad.call(N, "%d pays %d, not %d" % [f.id, paid, dealt])
	print("Kamikaze, the jumps: %s; %d hits on the enemy" % ["; ".join(told), hits.size()])
	if hits.is_empty() or not jack.link:
		bad.call(N, "%d hits of the explosions, the link goes on: %s" % [hits.size(), jack.link != null])
	fight.links.close()


## The members go round the target, each to his side, strike there and come back.
func _attack() -> void:
	const N := PortLinks.ATTACK
	var made := _with(N)
	if not made:
		return
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	var foe: PortFighter = made[2]
	var l: PortLinks.Link = made[3]
	var members := l.all().slice(1)
	var where := {}                                      # member -> angle and way from the target when he strikes; 0 = towards the leader
	var made_most := {}                                  # member -> blows of his combo
	var leader_made := 0
	var back := {}
	for i in 500:
		fight.strike = i < 60 and i % 8 == 0
		foe.at = jack.at + Vector3(sin(jack.heading), 0, cos(jack.heading)) * 300.0 if i == 0 else foe.at
		fight.step()
		leader_made = maxi(leader_made, jack.made)
		for f: PortFighter in members:
			if f.state() == 13:
				if not where.has(f):
					where[f] = [roundi(rad_to_deg(wrapf(atan2(f.at.x - foe.at.x, f.at.z - foe.at.z) - atan2(jack.at.x - foe.at.x, jack.at.z - foe.at.z), -PI, PI))), roundi(Vector2(f.at.x - foe.at.x, f.at.z - foe.at.z).length())]
				made_most[f] = maxi(made_most.get(f, 0), f.made)
			if where.has(f) and l.how[f].step == PortLinks.WALKS_BACK:
				back[f] = true
	print("Attack, round the target: %s; blows %s, the leader's %d; %d walked back" % [members.map(func(f: PortFighter) -> String: return "%d at %s" % [f.id, where.get(f, "never")]), made_most.values(), leader_made, back.size()])
	for k in members.size():
		var f: PortFighter = members[k]
		if not where.has(f) or not back.has(f):
			bad.call(N, "%d strikes %s, walks back %s" % [f.id, where.has(f), back.has(f)])
		elif made_most[f] > leader_made:
			bad.call(N, "%d made %d blows, the leader %d" % [f.id, made_most[f], leader_made])
	fight.links.close()


## Members strike with the leader only while his target stands between the four.
func _box() -> void:
	const N := PortLinks.BOX
	for inside: bool in [true, false]:
		var made := _with(N)
		if not made:
			return
		var fight: PortFight = made[0]
		var jack: PortFighter = made[1]
		var foe: PortFighter = made[2]
		var ahead := 354.0 if inside else 1100.0
		var struck := {}
		fight.strike = true
		for i in 60:
			foe.at = jack.at + Vector3(sin(jack.heading), 0, cos(jack.heading)) * ahead if i == 0 else foe.at
			fight.step()
			for f: PortFighter in made[3].all().slice(1):
				if f.state() in [3, 4, 13, 14, 15]:
					struck[f] = true
		print("Box, the target %s: %d of %d strike with the leader" % ["inside" if inside else "outside", struck.size(), made[3].all().size() - 1])
		if inside != (struck.size() > 0):
			bad.call(N, "the target %s and %d strike" % ["inside" if inside else "outside", struck.size()])
		fight.links.close()


## In the Circle Link nobody attacks; in the Line Link the leader makes one blow and no combo.
func _no_attacks() -> void:
	for n: int in [PortLinks.CIRCLE, PortLinks.LINE]:
		var made := _with(n)
		if not made:
			return
		var fight: PortFight = made[0]
		var jack: PortFighter = made[1]
		var most := 0
		for i in 120:
			fight.strike = i % 4 == 0
			fight.step()
			if jack.striking:
				most = maxi(most, jack.made)
		print("%s: a player who presses all the time makes %d blows in a row" % ["Circle" if n == PortLinks.CIRCLE else "Line", most])
		if most != (0 if n == PortLinks.CIRCLE else 1):
			bad.call(n, "%d blows in a row" % most)
		fight.links.close()


## When a link begins orders end and raises too (Link_Begin), and hits and commands raise nothing while it runs (Effect_Start).
func _what_begins() -> void:
	var made: Array = party.call()
	var jack: PortFighter = made[1]
	var one: PortFighter = made[2].filter(func(f: PortFighter) -> bool: return f.side == 0 and f != jack)[0]
	var attack := one.values.with_bonus("atk")
	var raise := [26 | PortEffects.COMMAND << 12, 20 | 6000 << 16, 0]
	one.effects.start(raise, jack)
	one.orders.lasting = [[PortOrders.BE_BAIT, null]]
	var raised := one.values.with_bonus("atk")
	(made[0] as PortFight).links.begin(jack, PortLinks.SQUARE, made[2])
	var after := one.values.with_bonus("atk")
	one.effects.start(raise, jack)
	print("A link begins: ATK %d, raised %d, in the link %d, raised there %d; orders left %d" % [attack, raised, after, one.values.with_bonus("atk"), one.orders.lasting.size()])
	if raised == attack or after != attack or one.values.with_bonus("atk") != attack or one.orders.lasting:
		bad.call(PortLinks.SQUARE, "raises or orders outlast the beginning of a link")
	made[0].links.close()


## The leader's complaint (Order_Update): the player leads another one, who is told to back up a friend; the friend is hit five times. And no more than one in 20 seconds.
func _doubts() -> void:
	var made: Array = party.call()
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	var friend: PortFighter = made[2].filter(func(f: PortFighter) -> bool: return f.side == 0 and f != jack)[0]
	jack.leads = false
	friend.leads = true
	jack.orders.lasting = [[PortOrders.BACKUP, friend]]
	fight.step()
	var told := []
	for k in 8:
		friend.taken["count"] += 1
		for i in 5:
			fight.step()
		told.append(jack.orders.doubt.said)
	jack.orders.lasting = [[PortOrders.BACK_AWAY, null]]
	for i in 290:
		fight.step()
	var early: int = jack.orders.doubt.said
	made[3].at = jack.at + Vector3(100, 0, 0)
	for i in 30:
		fight.step()
		made[3].at = jack.at + Vector3(100, 0, 0)
	print("The leader's complaint: after each of eight hits on the friend %s; not backed away: %d before five seconds, %d after" % [told, early, jack.orders.doubt.said])
	if told != [0, 0, 0, 0, 1, 1, 1, 1] or early != 1 or jack.orders.doubt.said != 2:
		bad.call(0, "the leader complains %s, %d, %d times" % [told, early, jack.orders.doubt.said])


## A missile whose blow has the bit "only on the ground" passes through who leaps by himself, but not through who is thrown: a throw leaves the bit of the body alone (Fighters_KeepOnGroundFilter).
func _on_the_ground() -> void:
	var told := []
	for how: String in ["stands", "thrown", "leaps"]:
		var made: Array = party.call()
		var fight: PortFight = made[0]
		var jack: PortFighter = made[1]
		var foe: PortFighter = made[3]
		fight.step()
		var data := PortOrders.info(PortLinkDeeds.RECORDS.whirl).duplicate(true)
		data["hits"][0]["bits"] = int(data["hits"][0]["bits"]) | PortFighter.STANDS_ONLY
		if how == "leaps":
			foe.blows._floors = {foe.moves.now: [[0.0, 0]]}
		if how == "thrown":
			foe.throw_with(20, PI / 3, foe.heading + PI)
			for i in 12:
				fight.step()
		var m := fight.missiles.put(jack, PortLinkDeeds.WHIRL, 1, foe, Vector3.ZERO, 1, 0, PortHelpers.attack_of(data))
		m.solid = true
		for i in 2:                                      # a picture is two rounds, and what flies strikes once in a picture
			fight.step()
		told.append(m.landed)
		if how == "thrown" and not foe.push.flies():
			bad.call(0, "the thrown target was not in the air")
	print("Only on the ground: hits on one who stands %s, thrown %s, in a leap %s" % told)
	if told != [1, 1, 0]:
		bad.call(0, "a missile that meets only who stands on the ground: %s" % [told])
