class_name PortLinkDeeds
extends RefCounted
## What single links do beyond their formation, one small class for each: the charge of the Arrow Link, the whirl of the Square Link, the jump
## and explosion of the Kamikaze Link, the places round the target of the Attack Link, and the box of the Box Link.
## LinkArrow_Update, LinkSquare_Update, KamikazeLink_Update, AttackLinkStep_GoRound, LinkBox_IsInside and what belongs to them.
## links.gd has the course every link shares and asks the deed of a link at the places named below.

const RECORDS := {arrow = 1, whirl = 4, blast = 5}     # which record of battle/commands.json the helper figure strikes with
const ARROW := 0x108a              # helper figure: the arrow round the one who charges
const WHIRL := 0x108e              # helper figure: the whirl
const JUMP := 0x1028               # helper figure: the ball that feels whom the jumping member meets; it takes no HP
const BLAST := 0xfd2               # helper figure: the explosion

const CHARGE := 1.5                # speed of the charge, times his usual walk
const CHARGE_LEFT := 120.0         # rounds the charge goes on after the first hit or wall
const WALL_COSTS := 0.2            # of the gauge in each round along a wall: 1 every 5 rounds
const DROPS := [5.0, 10.0, 15.0]   # rounds: glide into the flying movement, how long it holds, glide out of it, when the charge is over

const WHIRL_COSTS := 10.0          # of the gauge
const WHIRLS := 120.0              # rounds
const WHIRL_TURN := 0.157079637    # radians in each round: 9 degrees
const WHIRL_WALK := 2.0            # pace of the walking movement meanwhile
const WHIRL_RESTS := 60.0          # rounds until it can be begun again
const READY_WITHIN := 100.0        # from his place: so near a member who still walks counts as ready
const CAMERA_BACK := 60.0          # rounds the camera takes to come back to the one who is led

const JUMP_SPEED := 30.0           # of the throw, before his weight lessens it
const JUMP_UP := 0.34906584        # radians: 20 degrees
const JUMP_BALL := ["AtrDummy01", 4, 1, 75.0, 75.0, 75.0, 0.0, 120.0, 0.0]      # movement 2 of the figure makes its ball this large; the 30000 in the file belong to movement 1, the earthquake
const JUMP_WAITS := 2              # rounds until the ball feels anybody: its script waits for movement 2, which is 1 long
const TURNED := 0.08726646         # radians, 5 degrees: near enough to the direction of the link to jump
const PAYS := 0.4                  # share of the explosion's damage the member who made it loses himself
const BLASTS := 8                  # explosions one member can have at a time

const ROUND_NEAR := 20.0           # from his place at the target: there he strikes
const ROUND_SIDES := [Vector2.ZERO, Vector2(1, 0), Vector2(-1, 0), Vector2(0, -1)]      # table 3f3878: where each place stands round the target, z towards the leader; times both radii and 20
const ROUND_SPEED := 3.0           # speed on the way there, for everybody the same
const BACK_SPEED := 2.5            # and back


## The deed of link `number`; null = that link has none of its own here.
static func of(number: int, links: PortLinks, l: PortLinks.Link) -> Deed:
	var d: Deed
	match number:
		PortLinks.BOX: d = Box.new()
		PortLinks.ARROW: d = Arrow.new()
		PortLinks.KAMIKAZE: d = Kamikaze.new()
		PortLinks.SQUARE: d = Square.new()
		PortLinks.ATTACK: d = Attack.new()
		_: return null
	d.links = links
	d.l = l
	return d


## A speed that comes out the same for everybody: his own bonus for walking (effect 57) is taken off beforehand.
static func even_speed(f: PortFighter, speed: float) -> float:
	return speed / (1.0 + minf(f.effects.much(57), 50.0) / 100.0)


## What a link may do beyond the common course; by itself it does nothing.
class Deed extends RefCounted:
	var links: PortLinks  # all links of the fight
	var l: PortLinks.Link  # the one this belongs to

	## Once a round while the link runs, for the whole link.
	func tick() -> void:
		pass

	## Whether attacks are switched off for him now: what he asks for is only noted in Link.wished (Mind_SetAttacksOff).
	func takes_wish(_f: PortFighter) -> bool:
		return false

	## Whether the link does with him what it wants: neither the player nor his script moves him.
	func holds(_f: PortFighter) -> bool:
		return false

	## Moves him in this round in place of everything else. true = it has.
	func carries(_f: PortFighter, _others: Array) -> bool:
		return false

	## Whether he runs by himself although the player leads him.
	func runs(_f: PortFighter) -> bool:
		return false

	## Which step a member takes when the leader attacks; -1 = he does not answer (method 9 of the members).
	func answers_attack(_f: PortFighter, _how: Dictionary) -> int:
		return PortLinks.ATTACKS

	## The step that follows a member's attack.
	func after_attack() -> int:
		return PortLinks.STAND

	## In the step "walk to his place", before the usual walk. true = that is done.
	func walks(_f: PortFighter, _how: Dictionary, _there: Array, _far: float) -> bool:
		return false

	## A step only this link has: its beginning, one round of it, its end.
	func enters(_f: PortFighter, _how: Dictionary) -> void:
		pass

	## One round of such a step. there: his place in the link and the direction there.
	func goes(_f: PortFighter, _how: Dictionary, _there: Array) -> void:
		pass

	## The end of such a step.
	func leaves(_f: PortFighter, _how: Dictionary) -> void:
		pass

	## After a member's step of this round.
	func stepped(_f: PortFighter, _how: Dictionary) -> void:
		pass

	## Whether a member adds the next blow of his combo.
	func goes_on(_f: PortFighter) -> bool:
		return false

	## Whether the player may end the link now.
	func may_end() -> bool:
		return true

	## He leaves the link, or it ends.
	func lets_go(_f: PortFighter) -> void:
		pass

	## A helper figure of `by` that strikes with a record of the commands' table; null = the figure is not in the data.
	func _helper(by: PortFighter, figure: int, script_: int, record: int, movement := 1, blow := 0) -> PortMissiles.Missile:
		var missiles: PortMissiles = by.orders.missiles if by.orders else null
		return missiles.put(by, figure, script_, by, Vector3.ZERO, movement, blow, PortHelpers.attack_of(PortOrders.info(record))) if missiles else null

	## Its script ends: it strikes nobody any more and goes.
	func _dismiss(m: PortMissiles.Missile) -> void:
		if m and m.owner.orders and m.owner.orders.missiles:
			m.owner.orders.missiles.dismiss(m)

	## What the price of a link is lowered to by the leader's effect 112.
	func _price(points: float) -> float:
		return points * (100.0 - minf(l.leader().effects.much(112), 100.0)) / 100.0


## LinkArrow_Update: the leader's attack begins a charge. He runs at speed 1.5 straight at his target, or ahead without one, and an arrow round
## him strikes everybody he meets. The first hit, guarded or not, or a wall sets the end 120 rounds later; until then there is none but the
## gauge and being thrown. Along a wall he does not slide but stands, and that costs 1 of the gauge every 5 rounds. The members run with him.
class Arrow extends Deed:
	var charges := false
	var left := 0.0                # rounds until the charge is over, 0 = nothing has set the end yet
	var _way := 0.0  # direction of the charge, radians
	var _wall := 0.0  # part of a point of the gauge the wall has cost
	var arrow: PortMissiles.Missile
	var sparks := false  # they fly at the wall now

	## The leader sets off when he asks for an attack; then once a round the way, the walls that cost gauge, and the end after a hit, at a wall or by a blow.
	func tick() -> void:
		var lead := l.leader()
		if not charges and l.wished.has(lead) and lead.can_attack():
			charges = true
			left = 0.0
			lead.halt()
			_way = atan2(lead.target.at.x - lead.at.x, lead.target.at.z - lead.at.z) if lead.target else lead.heading
			lead.walk_ahead(CHARGE, _way)
			lead.stops_at_walls = true
			lead.walls_met = false
			arrow = _helper(lead, ARROW, 1, RECORDS.arrow)
			if arrow:
				arrow.solid = true
				arrow.lasts = true
				arrow.stays_with = lead
				arrow.faces_with = true
		elif charges:
			var wall := lead.walls_met
			if wall:
				_wall += WALL_COSTS
				if _wall >= 1.0:
					l.owed -= int(_wall)
					_wall -= int(_wall)
					if not sparks:
						sparks = true
						links.news.append(["sparks", l, lead])
			else:
				_no_sparks()
			if lead.state() in [8, 9]:
				left = 0.1
			if left <= 0:
				if wall or arrow and arrow.landed > 0:
					left = CHARGE_LEFT
			else:
				left -= 1
				if left <= 0:
					_stop()
					if not lead.hurt:
						lead.fly_and_drop(DROPS[0], DROPS[1], DROPS[2])
			if charges:
				lead.walk_ahead(CHARGE, _way)
		l.wished.clear()

	## The charge is over.
	func _stop() -> void:
		var lead := l.leader()
		charges = false
		_dismiss(arrow)
		arrow = null
		_no_sparks()
		lead.halt()
		lead.stops_at_walls = false

	## The sparks at the wall end.
	func _no_sparks() -> void:
		if sparks:
			sparks = false
			links.news.append(["sparks end", l, l.leader()])

	## Nobody strikes by himself; the leader's wish begins the charge.
	func takes_wish(_f: PortFighter) -> bool:
		return true

	## During the charge the leader only goes ahead.
	func holds(f: PortFighter) -> bool:
		return charges and f == l.leader()

	## And he runs by himself.
	func runs(f: PortFighter) -> bool:
		return holds(f)

	## ArrowStep_Update: during the charge a member goes to his place and then ahead with it, at least as fast as the leader; when it is over
	## he staggers as the leader does.
	func walks(f: PortFighter, how: Dictionary, there: Array, far: float) -> bool:
		if not charges:
			if how.get("charged", false):
				how.charged = false
				f.fly_and_drop(DROPS[0], DROPS[1], DROPS[2])
				PortLinks._ask(how, PortLinks.STAND)
				return true
			return false
		how.charged = true
		if far <= links.near_by(f, how):
			f.at = Vector3(there[0].x, f.at.y, there[0].z)
			f._find_ground()
			how.speed = maxf(how.speed, CHARGE)
			f.walk_ahead(how.speed, there[1], PortLinks.MEMBER_WALKS)
		else:
			f.walk_to(null, how.speed, 0.0, there[0], PortLinks.MEMBER_WALKS)
			links._pace_for(f, how, there[0])
		return true

	## ArrowLink_Update: during the charge everybody is to walk.
	func stepped(_f: PortFighter, how: Dictionary) -> void:
		if charges and how.asked < 0 and how.step != PortLinks.WALK:
			PortLinks._ask(how, PortLinks.WALK)

	## The members do not attack beside him.
	func answers_attack(_f: PortFighter, _how: Dictionary) -> int:
		return -1

	## Not during the charge.
	func may_end() -> bool:
		return not charges

	## Without the leader the charge is over.
	func lets_go(f: PortFighter) -> void:
		if f == l.leader() and charges:
			_stop()


## LinkSquare_Update: when everybody is ready and the leader wants to attack, they circle round their middle for 120 rounds, 9 degrees in each,
## and a whirl in the middle strikes all round. It costs 10 of the gauge and ends early when one of them is hit out of it; then it rests for
## 60 rounds. Is somebody not ready, the leader's attack is an ordinary one. The radius is that of the leader alone, as in the original.
class Square extends Deed:
	enum {WAITS, CIRCLES, RESTS}
	var step := WAITS
	var ready := {}                # member -> stands at his place or walks within 100 of it
	var who := {}                  # who circles -> his angle round the middle, radians
	var middle := Vector3.ZERO
	var radius := 0.0
	var left := 0.0  # rounds of circling or of rest
	var whirl: PortMissiles.Missile
	var _sets_off := false  # they begin in this round and have made no step yet
	var _all_there := false  # the leader's attacks are switched off, the next one begins the whirl

	## The three states of the whole link: it waits until all stand ready and the leader asks, circles until its time is over or somebody in it falls, and rests.
	func tick() -> void:
		var lead := l.leader()
		ready[lead] = true
		match step:
			WAITS:
				_all_there = false
				if lead.state() == 1:
					_all_there = l.all().all(func(f: PortFighter) -> bool: return ready.get(f, false) and f.state() in [1, 2, 13, 15])
				if _all_there and l.wished.has(lead):
					_begin(lead)
			CIRCLES:
				_sets_off = false
				left -= 1
				var over := left <= 0 or whirl == null or whirl.state != PortMissiles.FLIES
				for f: PortFighter in who:
					over = over or f.state() in [8, 9]
				if over:
					_stop()
			RESTS:
				left -= 1
				if left <= 0:
					step = WAITS
		l.wished.clear()

	## They set off: the middle of all, how far the leader is from it, and the whirl there.
	func _begin(lead: PortFighter) -> void:
		var all := l.all()
		middle = Vector3.ZERO
		for f: PortFighter in all:
			middle += f.at / all.size()
		radius = Vector2(middle.x - lead.at.x, middle.z - lead.at.z).length()
		for f: PortFighter in all:
			who[f] = atan2(f.at.x - middle.x, f.at.z - middle.z)
			f.stop()
		whirl = _helper(lead, WHIRL, 1, RECORDS.whirl)
		if whirl:
			whirl.at = middle
			whirl.solid = true
			whirl.lasts = true
			whirl.waits = 1                              # the price is paid before it strikes for the first time
			l.owed -= _price(WHIRL_COSTS)
		left = WHIRLS + 1                                    # the first step on the circle comes a round later
		_sets_off = true
		step = CIRCLES
		links.news.append(["whirl", l, lead])

	## Everybody is free again; the leader looks to the front once.
	func _stop() -> void:
		_dismiss(whirl)
		whirl = null
		var lead := l.leader()
		if who.has(lead) and not lead.hurt:
			lead.wish_heading = wrapf(lead.heading + PI / 2, -PI, PI)
		for f: PortFighter in who:
			f.moves.speed = 1.0
			f.halt()
		lead.moves.begin(PortFighter.STAND, 4, 0, true)      # his walk on the spot does not carry him on
		who.clear()
		left = WHIRL_RESTS
		step = RESTS
		links.news.append(["whirl end", l, lead])

	## The leader's wish begins the whirl, but only while all are ready.
	func takes_wish(f: PortFighter) -> bool:
		return f == l.leader() and _all_there and step == WAITS

	## Whoever circles does nothing else.
	func holds(f: PortFighter) -> bool:
		return who.has(f)

	## One round of the circle: his place on it, looking along the way, with the walk twice as fast. Neither walls nor bodies stop him.
	func carries(f: PortFighter, _others: Array) -> bool:
		if not who.has(f) or f.hurt:
			return false
		if _sets_off:
			f.wish_heading = f.heading
			f.walk_on_spot(WHIRL_WALK)
			return true
		var a: float = who[f] - WHIRL_TURN
		who[f] = a
		f.at = Vector3(middle.x + radius * sin(a), f.at.y, middle.z + radius * cos(a))
		f._find_ground()
		f.heading = wrapf(a - PI / 2, -PI, PI)
		f.wish_heading = f.heading
		f.walk_on_spot(WHIRL_WALK)
		return true

	## SquareLink_Ask: only one who stands or follows answers the attack.
	func answers_attack(_f: PortFighter, how: Dictionary) -> int:
		return PortLinks.ATTACKS if how.step in [PortLinks.STAND, PortLinks.FOLLOW] else -1

	## SquareLink_Update: whether he is ready.
	func stepped(f: PortFighter, how: Dictionary) -> void:
		match int(how.step):
			PortLinks.STAND:
				ready[f] = true
			PortLinks.WALK, PortLinks.FOLLOW, PortLinks.ATTACKS:
				var there: Vector3 = links.place(l, l.members.find(f))[0]
				ready[f] = Vector2(there.x - f.at.x, there.z - f.at.z).length() <= READY_WITHIN + links.near_by(f, how)
			_:
				ready[f] = false

	## One less in the circle: it breaks.
	func lets_go(f: PortFighter) -> void:
		ready.erase(f)
		if who.has(f):
			_stop()


## The Kamikaze Link: when the leader attacks, each member walks to his place before him, turns to the direction of the link and throws himself
## ahead. An unseen ball round him feels whom he meets; there, or where he comes down, an explosion follows, one for each jump. 40 percent of
## what the explosion takes from each it strikes he pays himself (KamikazeStep_GetReady, KamikazeStep_Jump, KamikazeStep_Fly, KamikazeLink_Update).
class Kamikaze extends Deed:
	var jumps := {}                # member -> {ball, met: hits counted so far, blown: an explosion was made in this jump}
	var blasts := {}               # member -> his explosions that still run

	## KamikazeLink_Ask: the run-up begins only when he stands or follows.
	func answers_attack(_f: PortFighter, how: Dictionary) -> int:
		return PortLinks.READIES if how.step in [PortLinks.STAND, PortLinks.FOLLOW] else -1

	## The run-up begins, or the jump: he is thrown up along the link, with the ball about him that feels whom he meets.
	func enters(f: PortFighter, how: Dictionary) -> void:
		if how.step == PortLinks.READIES:
			how.there = false
		elif how.step == PortLinks.JUMPS:
			f.throw_with(JUMP_SPEED, JUMP_UP, links.place(l, l.members.find(f))[1], 1)
			var ball := _helper(f, JUMP, 4, RECORDS.blast, 2)
			if ball:
				ball.stays_with = f
				ball.stays_part = "LOOK"
				ball.lasts = true
				ball.info = ball.info.duplicate()
				ball.info["balls"] = [JUMP_BALL]
				jumps[f] = {ball = ball, met = 0, blown = false, flew = false}

	## The run-up: to his place, then turned the way of the link, then the jump. The jump: until he is down again.
	func goes(f: PortFighter, how: Dictionary, there: Array) -> void:
		if how.step == PortLinks.READIES:
			if not how.there:
				var far := Vector2(there[0].x - f.at.x, there[0].z - f.at.z).length()
				if far <= links.near_by(f, how):
					f.at = Vector3(there[0].x, f.at.y, there[0].z)
					f._find_ground()
					f.halt()
					how.there = true
				elif links._blocked(f, there[0], true):
					f.halt()
					how.there = true
				else:
					f.walk_to(null, how.speed, 0.0, there[0], PortLinks.MEMBER_WALKS)
					links._pace_for(f, how, there[0])
			else:
				links._turn(f, there[1])
				if absf(wrapf(f.heading - there[1], -PI, PI)) < TURNED:
					PortLinks._ask(how, PortLinks.JUMPS)
		elif not f.state() in [9, 10, 11]:                   # the jump is over
			PortLinks._ask(how, PortLinks.STAND)

	## The run-up or the jump is over, whatever ended it.
	func leaves(f: PortFighter, how: Dictionary) -> void:
		if how.step == PortLinks.READIES:
			f.halt()
		elif how.step == PortLinks.JUMPS:
			_end_jump(f, false)

	## Once a round: who has met somebody, who has landed, and what the explosions cost.
	func tick() -> void:
		for f: PortFighter in jumps.keys():
			var j: Dictionary = jumps[f]
			var ball: PortMissiles.Missile = j.ball
			ball.solid = ball.age >= JUMP_WAITS
			if ball.landed > j.met:
				j.met = ball.landed
				_explode(f, j, ball.met_at)
			var up := f.push.has_not_landed()                # the first touch ends it, before he bounces
			j.flew = j.flew or up
			if f.state() == 9 and up and PortFight.picture():
				links.smoke.append([f.at, f.heading, 1.0])
			if f.state() != 9 or j.flew and not up:
				_end_jump(f, true)
		for f: PortFighter in blasts.keys():
			for m: PortMissiles.Missile in (blasts[f] as Array).duplicate():
				if m.last_damage >= 0:
					var costs := int(PAYS * m.last_damage + 0.99)
					m.last_damage = -1
					if not f.defeated and f.shown:           # a 0 is seen as well (Fighter_LoseHp)
						f.effects._hurts(costs)
				if m.state != PortMissiles.FLIES:
					blasts[f].erase(m)

	## KamikazeLink_Explode: at the place where the blow met somebody, else (INF) at his own middle.
	func _explode(f: PortFighter, j: Dictionary, place: Vector3) -> void:
		var own: Array = blasts.get_or_add(f, [])
		if own.size() >= BLASTS:
			return
		var m := _helper(f, BLAST, 1, RECORDS.blast, 1, 1)
		if m:
			m.at = place if place.is_finite() else f.orders.missiles._node_of(f, "LOOK")
			own.append(m)
		j.blown = true

	## KamikazeLink_RemoveHelper: the ball of the jump goes. blast: with an explosion, unless this jump has had one.
	func _end_jump(f: PortFighter, blast: bool) -> void:
		if not jumps.has(f):
			return
		var j: Dictionary = jumps[f]
		jumps.erase(f)
		_dismiss(j.ball)
		if blast and not j.blown:
			_explode(f, j, Vector3.INF)

	## His jump ends without an explosion.
	func lets_go(f: PortFighter) -> void:
		_end_jump(f, false)


## The Attack Link: when the leader attacks and a member has a target, he runs round it, to one side, to the other or behind it as seen from
## the leader, strikes there and walks back. In the fight he adds blows to his combo as long as the leader has made more of his
## (AttackLinkStep_Begin, AttackLinkStep_GoRound, AttackLink_MayAttackOn, LinkMember_TryAttack).
class Attack extends Deed:
	## With a target he goes round it first.
	func answers_attack(f: PortFighter, _how: Dictionary) -> int:
		return PortLinks.GOES_ROUND if f.target else -1

	## He walks back to his place.
	func after_attack() -> int:
		return PortLinks.WALKS_BACK

	## Chooses where he stands at the target: beside or behind it, seen from the leader, as far off as both are wide and 20 more.
	func enters(f: PortFighter, how: Dictionary) -> void:
		if how.step != PortLinks.GOES_ROUND or not f.target:
			return
		var lead := l.leader()
		var side: Vector2 = ROUND_SIDES[l.members.find(f)] * (20.0 + f.wide + f.target.wide)
		how.round = PortLinks._turned(side.x, side.y, atan2(lead.at.x - f.target.at.x, lead.at.z - f.target.at.z))
		how.speed = PortLinkDeeds.even_speed(f, ROUND_SPEED)
		links.news.append(["round", l, f])                 # a sign on him until he is there

	## On the way there. He strikes when he is near enough or something bars the way; without a target he stands.
	func goes(f: PortFighter, how: Dictionary, _there: Array) -> void:
		if how.step != PortLinks.GOES_ROUND:
			return
		if not f.target:
			PortLinks._ask(how, PortLinks.STAND)
			return
		var to: Vector3 = f.target.at + how.round
		var far := Vector2(to.x - f.at.x, to.z - f.at.z).length()
		if far <= ROUND_NEAR + links.near_by(f, how) or links._blocked(f, to, true):
			PortLinks._ask(how, PortLinks.ATTACKS)
		f.walk_to(null, how.speed, 0.0, to, PortLinks.MEMBER_WALKS)

	## He has arrived or been stopped: the sign on him goes.
	func leaves(f: PortFighter, how: Dictionary) -> void:
		if how.step == PortLinks.GOES_ROUND:
			f.halt()
			links.news.append(["round end", l, f])
			how.speed = 1.0

	## Fewer blows made than the leader, whose next one counts as soon as it is asked for; and a blow or shot has to reach the target.
	func goes_on(f: PortFighter) -> bool:
		var lead := l.leader()
		if l.how[f].step != PortLinks.ATTACKS or f.made >= lead.made + int(lead._follows):
			return false
		var next := f.blows.at(f.made)
		if next < 0:
			return false
		if not f.target:
			return true
		var how: Dictionary = f.blows.attacks.get(str(PortBlows.motion(next)), {})
		if not int(how.get("kind", 0)) in [0, 1] or not how.get("hits", []):
			return true
		var reach := float(how.get("reach", 0)) + float(how["hits"][0]["radius"]) + f.blows.length
		return f.at.distance_to(f.target.at) - f.wide - f.target.wide <= reach


## The Box Link: a member answers the leader's attack only while the target stands inside the box of the four, or the triangle of three
## (LinkBox_IsInside, BoxLink_Ask); refused once, he does not answer this attack any more. He gives up the walk to it when it leaves the box.
class Box extends Deed:
	var inside := false  # the target stands in the box
	var _refused := {}             # members who do not answer the leader's present attack

	## Whether the target is inside is asked once a round, for all alike.
	func tick() -> void:
		inside = _is_inside()

	## Whether the leader's target is on the inner side of all edges; the corners are where the members stand now, in the order 0, 1, 3, 2.
	func _is_inside() -> bool:
		var t := l.leader().target
		if not t:
			return false
		var order := [0, 1, 3, 2] if l.all().size() == 4 else [0, 1, 2]
		for i in order.size():
			var a: PortFighter = l.members[order[i]]
			var b: PortFighter = l.members[order[(i + 1) % order.size()]]
			if not a or not b:
				return false
			if (b.at.x - a.at.x) * (t.at.z - a.at.z) - (b.at.z - a.at.z) * (t.at.x - a.at.x) > 0:
				return false
		return true

	## He attacks beside the leader only if the target is inside; whoever has refused once goes on refusing until the leader's attack is over.
	func answers_attack(f: PortFighter, _how: Dictionary) -> int:
		if _refused.has(f):
			return -1
		if not inside:
			_refused[f] = true
			return -1
		return PortLinks.ATTACKS

	## BoxLink_Update and BoxStep_Attack.
	func stepped(f: PortFighter, how: Dictionary) -> void:
		if l.leader().state() != 13:
			_refused.erase(f)
		if how.step == PortLinks.ATTACKS and f.state() in [3, 4] and not inside:
			f.stop()
			PortLinks._ask(how, PortLinks.STAND)
