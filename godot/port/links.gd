class_name PortLinks
extends RefCounted
## Links in a fight, the rule side: a leader and two or three of his side stand in a formation and act with him.
## Fighter_CanLink, Fighter_SetLink, Link_Update, Link_End, Leap_Update, LinkMember_Update and the steps of a member; the ten links are listed in docs/effects.md of radiata-decomp.
## What single links do beyond that is in link_deeds.gd; what is open in docs/_links.md.

enum {WAVE = 1, BOX, LINE, GUARD, CIRCLE, WIDE, ARROW, KAMIKAZE, SQUARE, ATTACK}
enum {STAND, WALK, FOLLOW, GUARDS, DODGES, ATTACKS, APPROACH, READIES, JUMPS, GOES_ROUND, WALKS_BACK}      # steps of a member; APPROACH only in the Wave Link, READIES and JUMPS in the Kamikaze Link, the last two in the Attack Link

const NEEDS := 10.0                # of the gauge, to begin
const SIGN := 75                   # rounds the fight is held for the sign
const KNOWN := 0x6a3               # flags: + number of the link
## Places of the members in cm, seen from the leader: x to his side, y ahead of him.
const BOX_PLACES := [Vector2.ZERO, Vector2(-353.55, 353.55), Vector2(353.55, 353.55), Vector2(0, 707.1)]
const CIRCLE_PLACES := [Vector2.ZERO, Vector2(-141.42, 141.42), Vector2(141.42, 141.42), Vector2(0, 282.84)]  # as BOX_PLACES
const SQUARE_PLACES := [Vector2.ZERO, Vector2(-141.42, -141.42), Vector2(141.42, -141.42), Vector2(0, -282.84)]  # the same
const ATTACK_PLACES := [Vector2.ZERO, Vector2(-200, -200), Vector2(200, -200), Vector2(0, -200)]  # the same
const TURNS := {BOX: [0.0, PI / 2, -PI / 2, PI], GUARD: [0.0, -PI / 3, PI / 3, PI], CIRCLE: [0.0, PI / 2, -PI / 2, PI], WIDE: [0.0, PI / 2, -PI / 2, PI / 2], SQUARE: [0.0, -PI / 2, PI / 2, PI]}  # which way each looks, against the leader's direction; not named = as he does
const GIVES := {WAVE: [[57, 50], [128, 0]], GUARD: [[88, 20], [76, 0], [77, 100]], ARROW: [[27, 30]], KAMIKAZE: [[27, 50]]}      # Link_GiveEffect: effect, strength
const NOT_THE_LEADER := [KAMIKAZE]                     # he gets nothing of GIVES
const NO_ATTACK_ANSWER := [WAVE, CIRCLE, ARROW]       # an attack of the leader is not answered
const STANDS_TO_STRIKE := {LINE: [2, 2], WIDE: [2, 2], GUARD: [2, 1], KAMIKAZE: [2, 1], SQUARE: [2, 2]}       # Fighter method 23 for the leader and for the others: 1 only turns, 2 strikes where he stands
const HEALS_EVERY := 30.0  # rounds
const THROWN := 20.0               # speed with which a broken link throws its members back
const LEAP_PER_UNIT := 0.04        # rounds of a leap for each unit of way
const LEAP_SPIN := PI / 6          # he turns so much in each round of a leap, that is 60 degrees in each picture of the original, in the one in which he lands too (Leap_Update)
const FOLLOWS := 500.0             # how far from the leader one whose place is blocked begins to walk after him
const FOLLOWS_AT := {BOX: 800.0}   # the same for a link whose places lie farther out
const WALKING := 3                 # the motion
const WAVE_BEHIND := 20.0           # Wave Link: so far behind the one before him he leaps after his attack, both radii more
const WAVE_LEADER := [400.0, 550.0]  # the leader's leap is never shorter or longer than this
const WAVE_WAITS := 30             # rounds between a hit and the leap, so that the hit can be seen
const WAVE_NEAR := 50.0            # between the bodies: from here the member strikes
const WAVE_SPEED := 3.0            # on the way there, for everybody the same (WaveStep_ApproachBegin 203ca210)
const WAVE_TURNED := 0.08726646    # 5 degrees: so near to the direction of his target he is free again
const WAVE_FIGURE := 0x108d        # the wave of power of the Line and the Wide Link, a helper figure (Link_CreateWave)
const LINE_WAVE := {attack = 2, script = 1, wider = 300.0, above = 85.0, costs = 6.0}      # which record of battle/commands.json strikes, the figure's script, units wider than the row, above the ground, of the gauge
const WIDE_WAVE := {attack = 3, script = 2, width = 250.0, above = 85.0, costs = 0.5}       # the wave of each attack in the Wide Link
const WIDE_SIDES := [[TAU / 3, -TAU / 3], [-TAU / 3, TAU / 3], [-TAU / 3, TAU / 3], [TAU / 3, -TAU / 3]]      # table 3f2450: where each place turns for his second and third attack
const WIDE_TURNED := 0.0872664601  # so near to the direction he attacks, radians
const WIDE_QUICK := 2.0            # times the speed of attack and spell motions in the Wide Link
const WIDE_WAITS := 5              # pictures before a member's step of attack looks whether the three are done
const HOLDS_PLACE := {LINE: [0, 1, 2, 3], GUARD: [0, 1, 2, 3], WIDE: [0, 1, 2, 3], KAMIKAZE: [0], SQUARE: [0, 1, 2, 3]}      # Link_HoldPlace: the places whose blow does not carry them away
const STRIKES_NEAR := 50.0         # Line and Wide: a member who is still walking strikes only this near to his place
const GUARD_WIDE := 220.0          # Guard Link: the radius of the leader while it runs, so far enemies are kept off
const GUARD_GROWS := 10.0          # units in a round until it is that
const GUARD_HIT := 4.0             # of the gauge for each guarded hit
const GUARD_SEES := 0.7853982      # radians to either side of his direction in which a member looks for a target
const LOOKS_OUT := [GUARD, SQUARE, WIDE]      # their members look in the direction of the link while they guard, the others at their target
const HELD := 0x7f                 # PortFighter.forbidden: everything the player could do
const DUST_FROM := 1.3             # speed
const MEMBER_WALKS := 0xb          # goes round walls and others, of the fighters only round enemies


## One link that comes, runs or ends: who is in it, and what each of its kinds notes about its members.
class Link:
	var number := 0  # which link, by the list above
	var members: Array = [null, null, null, null]        # by place, 0 = the leader
	var step := 0                  # 0 they come, 1 the sign, 2 taken in, 3 runs, 4 over
	var time := 0.0  # rounds since it runs
	var broken := false  # it ends by force, not by wish
	var quiet := false  # set when it ends: no flash and no sound (Link_End, second argument)
	var was_wide := -1.0            # Guard Link: the radius the leader had before, -1 = not changed
	var taken_in := false  # the members have what the link gives
	var owed := 0.0                # parts of a point of the gauge
	var seen := {}                 # member -> how many hits he had taken when last looked at
	var leaps := {}                # member -> [from, to, rounds, of]
	var wave := {}                 # Wave Link, member -> [step, direction]: 0 waits, 1 attacks, 2 leaps behind the one before him, 3 turns to his target
	var tried := false             # Line Link: the wave of the leader's present attack was tried
	var acted := 0                 # Line Link: bit n = member n was seen attacking or casting during it
	var wide := {}                 # Wide Link, member -> [step, direction when he began, direction he turns to, wave: missiles counted or -1, wave sent]
	var wished := {}               # who has asked for an attack while attacks are switched off and the link makes them
	var deed: PortLinkDeeds.Deed   # what only this link does; null = nothing beyond the course below
	var waits := {}                # member -> [rounds until he leaps, where to]
	var lined := {}                # members that have landed: from then on the lines to their neighbours are drawn
	var how := {}                  # member -> {step, asked, answered, last, fixed: the player holds cross, off and looks: what is kept then}
	var sign := 0  # rounds left of the sign
	var rest := HEALS_EVERY  # rounds until it heals again
	var raised := {}               # member -> [what the link added to his values, to his effects]

	## Who leads it.
	func leader() -> PortFighter:
		return members[0]

	## All who are in it, the leader first.
	func all() -> Array:
		return members.filter(func(m: PortFighter) -> bool: return m != null)


var all: Array[Link] = []  # links that run now
var _over: Array[Link] = []        # ended in this round; see forget()
var flying := func(_side: int) -> int: return 0      # how many missiles of a side are in the air; the fight says
var outside := func(_f: PortFighter) -> bool: return false      # whoever came in the middle of the fight or runs away takes no part; the fight says
var held := 0                      # rounds the fight still waits for a sign
var state: PortState  # of the game
var data := ""  # folder of the converted data
var cross_held := false            # the player holds cross: the members keep their distance and direction to the leader
var smoke: Array = []              # [place, heading, size] of each puff of smoke of this round, for the display (Steps_Dust)
var news: Array = []               # [what, link, fighter] for the display: "sign", "end", "flash", "leap" and those of link_deeds.gd


## A place given in the leader's own axes (x to his right, z ahead, in units) turned by his heading (radians) into the room's axes.
static func _turned(x: float, z: float, by: float) -> Vector3:
	return Vector3(x * cos(by) + z * sin(by), 0, -x * sin(by) + z * cos(by))


## The link he belongs to, as its leader or as a member; null = none.
func of(a: PortFighter) -> Link:
	return a.link


## Fighter_Link: the link he leads, 0 = none.
func leads(a: PortFighter) -> int:
	return a.link.number if a.link and a.link.leader() == a else 0


## Fighter_LinkTime, -1 = none.
func time_of(a: PortFighter) -> float:
	return a.link.time if a.link and a.link.leader() == a else -1.0


## Where he stands in this link, 0 = the leader to 3; -1 = he takes no part. Only the first four of the party have a place, by who they are and not by where the fight put them (Fighter_Init, +ac).
func _party_place(a: PortFighter, number: int) -> int:
	if not state:                                        # a check without a saved game: the order of the fight stands for the party
		var at := a.stands_at - PortFight.JACKS_PLACES
		return at if at >= 0 and at <= 3 else -1
	# Fighter_Init (2038a8e0) reads the four physical party places, including gaps.
	var slot := -1
	if a.side == 0 and a.id < 2000:
		for i in state.party.size():
			if state.party[i][0] == a.id:
				slot = state.place_of(i)
				break
	var places := PortMore.places(state, data, number)
	return int(places[slot]) if slot >= 0 and slot < 4 and slot < places.size() else -1


## Fighter_CanLink: who would take part, the leader first; [] = not now. 0 ends the link, -1 ends it quietly, 0xffff asks about any link.
func can(a: PortFighter, number: int, fighters: Array) -> Array:
	if not a.leads:
		return []
	if number not in [-1, 0xffff] and a.link and not may_end(a.link):
		return []
	if number in [0, -1]:
		return [a]
	if a.effects.ailment or a.gauge < NEEDS or not a.state() in [1, 2]:
		return []
	var out := [a]
	for f: PortFighter in fighters:
		if f == a or f.side != a.side or not f.shown or f.defeated or f.effects.ailment or outside.call(f):
			continue
		if a.side == 0 and (number == 0xffff or _party_place(f, number) < 0 or _party_place(f, number) > 3):
			continue
		out.append(f)
	if a.side == 0 and number == 0xffff:                     # the party is never asked for "any link"
		return []
	return out if out.size() >= 3 else []


## Question 29 of the scripts: the direction in degrees, 0 to 359, from the places of the other members towards the leader, averaged; -1 = none.
func away(a: PortFighter) -> int:
	if not leads(a):
		return -1
	var sum := Vector3.ZERO
	var any := false
	for i in range(1, 4):
		if a.link.members[i]:
			sum += (a.at - (place(a.link, i)[0] as Vector3)).normalized()
			any = true
	return int(rad_to_deg(fposmod(atan2(sum.x, sum.z), TAU))) if any else -1


## Link_MayEnd: not while somebody is still leaping to his place.
func may_end(l: Link) -> bool:
	return l.leaps.is_empty() and l.waits.is_empty() and (l.deed == null or l.deed.may_end())


## Fighter_SetLink. 0 ends the running one with its flash, below 0 quietly. false = not begun.
func begin(a: PortFighter, number: int, fighters: Array) -> bool:
	var who := can(a, number, fighters)
	if not who:
		return false
	if a.link:
		end(a.link, number < 0 or number > 0)
	if number <= 0:
		return true
	var l := Link.new()
	l.number = number
	l.deed = PortLinkDeeds.of(number, self, l)
	l.members[0] = a
	var places := {}
	if a.side == 0:
		var taken := 0
		for f: PortFighter in who.slice(1):
			places[f] = _party_place(f, number)
			taken |= 1 << places[f]
		for gap in range(3, 0, -1):                      # nobody on a place: who stands behind it moves up
			if not taken & 1 << gap:
				for f: PortFighter in places:
					if places[f] > gap:
						places[f] -= 1
	else:
		for i in range(1, mini(who.size(), 4)):
			places[who[i]] = i
	for f: PortFighter in places:
		var at: int = places[f]
		if at < 1 or at > 3 or l.members[at]:
			continue
		if f.link:
			_let_out(f.link, f)
		l.members[at] = f
	if l.all().size() < 2:
		return false
	a.link = l
	for f: PortFighter in l.all():
		if f.orders:                                       # Link_Begin: no order holds any more, and what raised his numbers is lost
			f.orders.done(-1)
		f.effects.lose_raises()
		f.link = l
		l.how[f] = {step = STAND, asked = -1, changed = false, answered = false, waved = false, near = f.near, puff = 1.0, last = f.at, fixed = false, off = Vector3.ZERO, looks = 0.0, speed = 1.0, walks = false, per = _per_round(f)}
		if f != a:
			f.near = 0.0                                 # LinkMember_Begin: he goes all the way to his place
		l.seen[f] = f.taken["count"]
	for f: PortFighter in l.all().slice(1):
		_leap(l, f)
	all.append(l)
	return true


## Where place n of the link is now, and where he looks there. While the player holds cross the distance to the leader and the direction of the moment
## in which he pressed it count (LinkMember_Place, LinkMember_Direction). The height is always his own: everybody walks on the ground under his own feet.
func place(l: Link, n: int) -> Array:
	var there := _place_from_leader(l, n)
	if l.members[n]:
		there[0].y = l.members[n].at.y
	return there


## The same at the height of the leader (method 6 of each member's class).
func _place_from_leader(l: Link, n: int) -> Array:
	var lead := l.leader()
	var m: PortFighter = l.members[n]
	if n and m and l.how.has(m) and l.how[m].fixed:
		return [lead.at + l.how[m].off, l.how[m].looks]
	var h := lead.heading
	if l.number == WIDE and l.wide.has(lead) and int(l.wide[lead][0]) != 0:      # LinkWide_Direction: the row stays while he turns to the sides
		h = l.wide[lead][1]
	var r := func(f: PortFighter) -> float: return f.wide if f else 0.0
	var off := Vector3.ZERO
	var looks := h + float((TURNS.get(l.number, [0.0, 0.0, 0.0, 0.0]) as Array)[n])
	match l.number:
		BOX:
			off = _turned(BOX_PLACES[n].x, BOX_PLACES[n].y, h)
		CIRCLE:
			off = _turned(CIRCLE_PLACES[n].x, CIRCLE_PLACES[n].y, h)
		SQUARE:
			off = _turned(SQUARE_PLACES[n].x, SQUARE_PLACES[n].y, h)
		ATTACK:
			off = _turned(ATTACK_PLACES[n].x, ATTACK_PLACES[n].y, h)
		LINE:
			var d: float = 20.0 + r.call(m) + r.call(lead)
			off = _turned([0.0, -d, d, 20.0 + d + 2.0 * r.call(l.members[2])][n], 0, h)
		GUARD:
			off = _turned(0, 200, looks)
		WAVE, WIDE:
			var back: float = r.call(lead) + 20.0 + r.call(m) if n else 0.0
			for i in range(1, n):                        # an empty place takes no room
				if l.members[i]:
					back += 20.0 + 2.0 * r.call(l.members[i])
			off = _turned(0, -back, h)
			if l.number == WAVE and n > 0 and m:
				var before := _before(l, n)
				if before:
					looks = atan2(before.at.x - m.at.x, before.at.z - m.at.z)      # WaveLink_Direction
					if l.lined.has(m):
						return [_behind(m, before), looks]
		ARROW:
			var second: PortFighter = l.members[1]
			var middle: float = -r.call(lead) - 20.0 - r.call(second)
			if n == 3:
				off = _turned(0, middle, h)
			else:
				var out: float = 20.0 + r.call(m) + r.call(second)
				var by := 0.75 * PI if n == 1 else -0.75 * PI
				off = _turned(out * sin(by), out * cos(by) + middle, h)
		KAMIKAZE:
			var x := 0.0
			if l.all().size() == 4:
				if n != 3:
					x = (20.0 + r.call(m) + r.call(l.members[3])) * (-1.0 if n == 1 else 1.0)
			else:
				x = (20.0 + r.call(l.members[1]) + r.call(l.members[2])) / 2 * (-1.0 if n == 1 else 1.0)
			off = _turned(x, 250, h)
	return [lead.at + off, looks]


## Link_MemberBefore: the member of the place before n, going round and passing empty places; null = there is no other.
func _before(l: Link, n: int) -> PortFighter:
	for i in range(1, 4):
		var o: PortFighter = l.members[(n - i + 4) % 4]
		if o:
			return o
	return null


## WaveLink_Place once the member has landed: he lines up behind the one before him, 35 and both radii from that one's
## middle. Behind him (135 degrees or more off his front) and near enough: he stays where he is. Behind but too far:
## straight behind. Not behind: the nearest point of a short stretch 45 degrees off that one's back, on his own side.
func _behind(m: PortFighter, t: PortFighter) -> Vector3:
	var far := 35.0 + m.wide + t.wide
	var from := Vector2(m.at.x - t.at.x, m.at.z - t.at.z)
	var angle := wrapf(atan2(from.x, from.y) - t.heading, -PI, PI)
	var beside := absf(angle) < 0.75 * PI
	var edge: Vector3 = t.blows.nearest(t, PortBlows.IS_HIT, m.at)[0] if t.blows else t.at      # LinkMember_DistanceToBody: the nearest point of what can be struck of him
	var too_far := far <= Vector2(m.at.x - edge.x, m.at.z - edge.z).length()
	if not beside and not too_far:
		return m.at
	if not beside:
		return t.at + _turned(0, -far, t.heading)
	var way := t.heading + (PI / 4 if angle < 0 else -PI / 4)
	var a := t.at + _turned(0, -(far - 30.0), way)
	var b := t.at + _turned(0, -far, way)
	var near := Geometry2D.get_closest_point_to_segment(Vector2(m.at.x, m.at.z), Vector2(a.x, a.z), Vector2(b.x, b.z))
	return Vector3(near.x, m.at.y, near.y)


## LinkMember_MeasureStep: how far 1/60 s of the walking motion carries, 8 if there is none.
func _per_round(f: PortFighter) -> float:
	var walk: Variant = f.moves.moves.get(WALKING) if f.moves else null
	if not walk or walk.length <= 0:
		return 8.0
	var way: float = (walk.way_at(walk.length) as Vector3).length() / walk.length
	return way if way > 0 else 8.0


## The height of the ground at a place, for somebody who is as high as he is now; without ground there his own.
func _floor(f: PortFighter, there: Vector3) -> float:
	f.ground.under(Vector3(there.x, f.at.y, there.z))
	var y := f.ground.y if f.ground._open() else f.at.y
	f.ground.under(f.at)
	return y


## Leap_Update, step 0: a curve over the middle, the higher the farther. It comes down on the ground under his goal.
func _leap(l: Link, f: PortFighter, there: Variant = null) -> void:
	var to: Vector3 = there if there != null else place(l, l.members.find(f))[0]
	var wished := to
	to.y = _floor(f, to)
	var wall: Array = f._walls_between(Vector2(f.at.x, f.at.z), Vector2(to.x, to.z))      # a wall in between: he lands in front of it, his own radius away
	if wall[0] > 0:
		var met: Vector2 = wall[1]
		var back := (Vector2(f.at.x, f.at.z) - met).normalized() * f.wide
		to = Vector3(met.x + back.x, to.y, met.y + back.y)
	var far := Vector2(to.x - f.at.x, to.z - f.at.z).length()
	l.leaps[f] = [f.at, to, 0, LEAP_PER_UNIT * far, 0.7 * clampf(far, 100.0, 1000.0), [], false, wished]
	f.stop()                                             # FighterMind_StopMotion: what he was doing is over, he stands
	if f.moves and f.moves.has(PortFighter.STAND) and f.stance() != PortFighter.STAND:
		f.moves.begin(PortFighter.STAND, 4.0, 0.0, true)
	f.untouchable = true
	news.append(["leap", l, f])


## Whether the link moves him in this round instead of his own will: he is in the air (Leap_Update, step 1).
## The way of one picture, two rounds, is the difference of two points of the curve, and it is walked like any step: bodies of the
## other side and walls push him aside, and what is lost that way is not made up, so he may land beside his place. It is one step
## for the picture, not two halves: how he slides along a body depends on that. The two rounds share it out for the eye.
## `others` = who stands in his way, as PortFight._others gives it.
func carries(f: PortFighter, others: Array = []) -> bool:
	var l: Link = f.link
	if l and l.deed and l.deed.carries(f, others):
		return true
	if l and l.waits.has(f):                             # Leap_Update, step 0: the wait before it
		var wait: Array = l.waits[f]
		wait[0] -= 1
		if wait[0] > 0:
			return false
		l.waits.erase(f)
		_leap(l, f, wait[1])
	if not l or not l.leaps.has(f):
		return false
	var leap: Array = l.leaps[f]                         # [from, to, rounds so far, rounds it takes, height of the curve, this picture: from, to, heading at its begin; he was thrown down in the picture before; the place he wanted, walls aside]
	leap[2] += 1                                             # one round to make the curve
	if leap[2] == 1:
		return true
	var n: int = leap[2] - 2
	var per := 1 if PortFight.recorded_rate else 2           # rounds to a picture
	var k := n % per
	var lands: bool = k == 0 and leap[6]                     # thrown down: this was the last picture of the leap
	if k == 0 and not lands:
		if leap[3] - n < 0:                                  # no time is left; he turns in this picture all the same
			f.heading = wrapf(f.heading + LEAP_SPIN * per, -PI, PI)
			lands = true
		if not lands:
			var way: Vector3 = ((leap[1] as Vector3) - (leap[0] as Vector3)) * (_leap_share(leap, n + per) - _leap_share(leap, n))
			leap[5] = [f.at, f._step(f.at, f.at + Vector3(way.x, 0, way.z), others), f.heading]
			leap[6] = f.state() == 9
	if not lands:
		var part := float(k + 1) / per                       # what is shown between two pictures of the original
		var u: float = _leap_share(leap, n + 1)
		var flat: Vector3 = (leap[5][0] as Vector3).lerp(leap[5][1], part)
		f.at = Vector3(flat.x, lerpf(leap[0].y, leap[1].y, u) - 4.0 * u * (1.0 - u) * float(leap[4]), flat.z)      # up is minus
		f.heading = wrapf(float(leap[5][2]) + LEAP_SPIN * (k + 1), -PI, PI)
	f.wish_heading = f.heading                               # he keeps the turn the leap left him with; the step "stand" turns him
	if lands:
		l.leaps.erase(f)
		l.lined[f] = true                                  # LinkMember_Begin: after the leap the lines to his neighbours are drawn
		f.untouchable = false
		f._find_ground()
	return not lands                                         # in the picture in which he lands he acts already


## How much of a leap's way (0 to 1) is done after so many rounds of flying.
func _leap_share(leap: Array, rounds: int) -> float:
	return clampf(float(rounds) / float(leap[3]), 0.0, 1.0) if leap[3] > 0 else 1.0


## Link_Update for every link, once a round, before anybody acts.
func tick(fight_held: bool) -> void:
	forget()
	if smoke.size() > 100:                                # nobody shows it, as in a check
		smoke.clear()
	if held > 0:
		held -= 1
	for l: Link in all.duplicate():
		_update(l, fight_held)
		if l.step == 4:
			end(l, false)


## One round of a link (Link_Update): waits for the leaps, gives the sign, takes everybody in, then runs. A hit costs the leader's gauge 2, a guarded one 1; in Guard Link a guarded one gives 4 instead. An empty gauge, or a member who falls or gets an ailment, breaks it.
func _update(l: Link, fight_held: bool) -> void:
	var lead := l.leader()
	match l.step:
		0:
			if l.leaps.is_empty():
				l.step = 1
		1:
			if not fight_held and held <= 0:
				held = SIGN
				l.sign = SIGN
				news.append(["sign", l, lead])
				l.step = 2
		2:
			l.sign -= 1
			if l.sign <= 0:
				var can := l.all().map(func(f: PortFighter) -> Array: return [f.values.record.get("ability", 0), f.values.record.get("ability_level", 0)] if f.values else [0, 0])
				for f: PortFighter in l.all():
					if f.values:
						f.effects.share_abilities(can)
					_take_in(l, f)
					l.seen[f] = f.taken["count"]
				l.taken_in = true
				l.step = 3
		3:
			for f: PortFighter in l.all():
				if f.taken["count"] != l.seen[f]:
					l.seen[f] = f.taken["count"]
					if l.number == GUARD and f.taken["kind"] == 1:        # LinkGuard_Update: also when it has cost him nothing
						l.owed += GUARD_HIT
					if f.taken["damage"] > 0:
						var costs := 2.0
						if f.taken["kind"] == 1:
							costs = 0.0 if l.number == GUARD else 1.0
						var less := minf(f.effects.much(109), 100.0)
						l.owed -= costs * (100.0 - less) / 100.0
					if l.number == GUARD and f.taken["kind"] == 2:        # thrown out of his guard
						l.step = 4
						l.broken = true
			if absf(l.owed) >= 1.0:
				var whole := int(l.owed)
				lead.gauge = maxf(lead.gauge + whole, 0.0)
				l.owed -= whole
			if l.number == CIRCLE:
				_heal(l)
			if l.number == WAVE:
				_wave(l)
			if l.number == LINE:
				_line_wave(l)
			if l.number == WIDE:
				_wide(l)
			if l.number == GUARD:
				lead.wide = move_toward(lead.wide, GUARD_WIDE, GUARD_GROWS)
			if l.deed:
				l.deed.tick()
			if HOLDS_PLACE.has(l.number):                # Link_HoldPlace for the leader; for the others drive() says it
				lead.in_place = lead.state() in [13, 15]
			l.time += 1
	for f: PortFighter in l.all():
		if f.effects.ailment or f.defeated or not f.shown:
			l.step = 4
			l.broken = true
	if lead.gauge <= 0:
		l.step = 4
		l.broken = true


## LinkLine_TryWave, once a round while the Line Link runs. While the leader attacks or lets a big spell go, every
## other member has to be seen attacking or casting once; when a blow of the leader's has begun there is one try for
## this attack: if all were seen, a wave as wide as the row and 300 more goes out from the middle between the outer
## members, 85 above the ground, and 6 of the gauge are owed (less with effect 112).
func _line_wave(l: Link) -> void:
	var lead := l.leader()
	if not lead.state() in [13, 15]:
		l.tried = false
		l.acted = 0
		return
	for i in range(1, 4):
		var m: PortFighter = l.members[i]
		if not m or m.state() in [13, 14, 15]:
			l.acted |= 1 << i
	if lead.begun == PortFighter.NONE or l.tried:
		return
	l.tried = true
	if l.acted & 0xe != 0xe or not l.members[1]:
		return
	var outer: PortFighter = l.members[3] if l.members[3] else l.members[2] if l.members[2] else l.members[1]
	var a: Vector3 = l.members[1].at
	var middle := (a + outer.at) * 0.5
	if _send_wave(lead, LINE_WAVE, Vector2(a.x - outer.at.x, a.z - outer.at.z).length() + LINE_WAVE.wider, middle):
		l.owed -= LINE_WAVE.costs * (100.0 - minf(lead.effects.much(112), 100.0)) / 100.0


## Link_CreateWave: a helper of the leader's, figure 108d, which strikes with a record of the commands' table. It is
## as wide as asked, but not wider than its own striking box (the first striking part of the figure, 600); the box's
## other sizes and the picture shrink along. false = the figure is not in the data.
func _send_wave(by: PortFighter, how: Dictionary, width: float, at: Vector3) -> bool:
	var missiles: PortMissiles = by.orders.missiles if by.orders else null
	if not missiles:
		return false
	by.ground.under(at)
	var floor := by.ground.y if by.ground._open() else by.at.y
	by.ground.under(by.at)
	var m := missiles.put(by, WAVE_FIGURE, how.script, by, Vector3(at.x, floor - how.above, at.z) - by.at, 1, 0, PortHelpers.attack_of(PortOrders.info(how.attack)))
	if not m:
		return false
	m.solid = true                                       # its own script lets its shapes strike from the beginning, and 200 on it only begins to fade: recorded, it goes 580 in all and strikes to the last
	m.info = m.info.duplicate(true)
	for ball: Array in m.info["balls"]:
		if int(ball[1]) & 12:
			if int(ball[2]) != 0:
				break  # Only the first striking shape is eligible (Link_CreateWave).
			width = minf(2.0 * float(ball[3]), width)
			var share := 0.5 * width / float(ball[3])
			for k in [3, 4, 5]:
				ball[k] = float(ball[k]) * share
			break
	if m.mark:
		m.mark.large = Vector3.ONE * (width / 100.0)       # the model is 100 wide
	return true


## LinkWide_Update, once a round while the Wide Link runs. Who has asked for an attack is held, waits until he
## stands and then attacks three times where he stands: straight on, to one side and to the other (120 degrees, by his
## place), each time when he has turned to within 5 degrees; then he turns back and is free. The player's own figure
## strikes as a press would, the others pick a move. Falling or flying ends it for him. Each attack sends one wave,
## 250 wide, from his place: when a missile of his has come since the attack began or his blow has begun; it costs
## half a point of the gauge, less with the leader's effect 112.
func _wide(l: Link) -> void:
	var lead := l.leader()
	for i in 4:
		var f: PortFighter = l.members[i]
		if not f:
			continue
		if not l.wide.has(f):
			l.wide[f] = [0, 0.0, 0.0, -1, false]
		var w: Array = l.wide[f]
		var near := absf(wrapf(f.heading - w[2], -PI, PI)) < WIDE_TURNED
		match int(w[0]):
			0:
				if l.wished.has(f):
					l.wished.erase(f)
					w[1] = f.heading
					w[0] = 1
			1:
				if f.state() == 1:
					w[0] = 2
			2, 4, 6, 8:
				if f.state() == 1:                           # FaceAngle refuses while he still strikes: he turns when the blow is over
					var k := (int(w[0]) - 2) >> 1
					w[2] = w[1] + (WIDE_SIDES[i][k - 1] if k in [1, 2] else 0.0)
					w[0] += 1
			3, 5, 7:
				_turn(f, w[2])
				if near and f.can_attack():
					if f == lead and f.leads and f.side == 0:    # the player's own figure
						f._wish_to_strike()
					else:
						var n := _pick_any(f)
						if n == -2:
							f.spell.big(f, 1, f.target)
						else:
							f.attack(n)
					w[0] += 1
			9:
				_turn(f, w[2])
				if near and f.state() == 1:
					w[0] = 0
		if int(w[0]) != 0 and f.state() in [8, 9]:
			w[0] = 0
		l.wished.erase(f)                                # a wish while he is at it is lost


## LinkWide_Update, its second half: the wave of each attack. After all have made their round, so that it comes in the round of the blow and not
## behind the moment in which the world stands still for it.
func _wide_waves(l: Link) -> void:
	var lead := l.leader()
	var missiles: PortMissiles = lead.orders.missiles if lead.orders else null
	for i in 4:
		var f: PortFighter = l.members[i]
		if not f:
			continue
		if not l.wide.has(f):
			continue
		var w: Array = l.wide[f]
		if not f.state() in [13, 15]:
			w[3] = -1
			w[4] = false
			continue
		# The original means to count his missiles and helpers, but compares the j-th of the list with member j
		# of the link, not with him: only the first four of the list can count at all. Kept so: an attack without a blow of
		# its own, the shot of a staff, sends no wave when this count does not rise.
		var row := missiles.in_places() if missiles else []      # anew for each: the wave of the one before stands in it already
		var out := 0
		for j in mini(row.size(), 4):
			out += int(l.members[j] != null and row[j].owner == l.members[j])
		var began: bool = w[3] == -1
		var more: bool = int(w[3]) < out
		w[3] = out
		if began or not more and f.begun == PortFighter.NONE or w[4]:
			continue
		w[4] = true
		_send_wave(f, WIDE_WAVE, WIDE_WAVE.width, f.at)
		l.owed -= WIDE_WAVE.costs * (100.0 - minf(lead.effects.much(112), 100.0)) / 100.0


## A figure somebody has sent off is gone: in a Wide Link he has one less out. From 0 it falls to -1, as at the begin of an attack (LinkWide_FighterGone).
func missile_gone(of_him: PortFighter) -> void:
	var l := of_him.link if of_him else null
	if l and l.number == WIDE and l.wide.has(of_him) and int(l.wide[of_him][3]) != -1:
		l.wide[of_him][3] -= 1


## After everybody's round: what the links make of it at once.
func after_round() -> void:
	for l: Link in all:
		if l.number == WIDE and l.step == 3:
			_wide_waves(l)


## Whether an attack or a big spell he asks for belongs to the link and not to him: some links switch attacks off (Mind_SetAttacksOff); then it is
## only noted as a wish, and the link does with it what it does (LinkWide_Update, LinkArrow_Update, LinkSquare_Update). The Circle Link does nothing with it.
func notes_wish(f: PortFighter) -> bool:
	var l: Link = f.link if f else null
	if not l or not l.taken_in:
		return false
	if l.number == WIDE:
		if l.wide.has(f) and int(l.wide[f][0]) != 0:       # the link itself makes his attack now
			return false
	elif l.number != CIRCLE and not (l.deed and l.deed.takes_wish(f)):
		return false
	l.wished[f] = true
	return true


## Whether the leader runs by himself although the player leads him: the charge of the Arrow Link.
func runs(f: PortFighter) -> bool:
	return f.link != null and f.link.deed != null and f.link.deed.runs(f)


## LinkWave_Update, once a round while the Wave Link runs, for the leader too: the attacks go through the row.
## Who begins an attack or a big spell is held (step 1). When it is over, or has met somebody (guarded counts), he
## waits until the one before him (the last one for the leader) attacks no more, then leaps behind that one as seen
## from his own target, 20 and both radii away, after a hit 30 rounds later (2). Landed, he turns to his target or,
## without one, to the one before him (3); within 5 degrees, or as soon as he cannot turn, he is free again (0).
func _wave(l: Link) -> void:
	for i in 4:
		var f: PortFighter = l.members[i]
		if not f:
			continue
		if not l.wave.has(f):
			l.wave[f] = [0, 0.0]
		var w: Array = l.wave[f]
		var busy := f.state() in [13, 15]
		match int(w[0]):
			0:
				if busy:
					w[0] = 1
			1:
				if busy and not f._met:
					continue
				var o := _before(l, i)
				if not o:
					w[0] = 2
					continue
				if o.state() in [13, 15]:
					continue
				var p: Vector3 = l.waits[o][1] if l.waits.has(o) else l.leaps[o][7] if l.leaps.has(o) else o.at      # where he stands or wants to land
				var t := f.target if f.target else f
				var to := p + _turned(0, -(WAVE_BEHIND + o.wide + f.wide), atan2(t.at.x - p.x, t.at.z - p.z))
				if i == 0:                                   # the leader: in that direction, but 400 to 550 far
					var way := Vector3(to.x - f.at.x, 0, to.z - f.at.z)
					to = f.at + way.normalized() * clampf(way.length(), WAVE_LEADER[0], WAVE_LEADER[1])
				if l.leaps.has(f):
					l.leaps.erase(f)
					f.untouchable = false
				l.waits[f] = [WAVE_WAITS if busy else 0, Vector3(to.x, f.at.y, to.z)]
				w[0] = 2
			2:
				if l.waits.has(f) or l.leaps.has(f):
					continue
				var t := f.target if f.target else _before(l, i)
				if not t or f.state() != 1:              # he cannot turn now: over at once
					w[0] = 0
					continue
				w[1] = atan2(t.at.x - f.at.x, t.at.z - f.at.z)
				w[0] = 3
			3:
				if f.state() == 1:
					_turn(f, w[1])
					if absf(wrapf(f.heading - w[1], -PI, PI)) >= WAVE_TURNED:
						continue
				w[0] = 0


## What the Wave Link forbids the player just now, as bits of PortFighter.forbidden: everything from the beginning
## of his attack until he has leapt behind the last one and turned (LinkWave_Update holds his brain).
func forbids(f: PortFighter) -> int:
	var l: Link = f.link if f else null
	return HELD if l and (l.deed and l.deed.holds(f) or l.wave.has(f) and int(l.wave[f][0]) != 0 or l.wide.has(f) and int(l.wide[f][0]) != 0) else 0


## AiMoves_PickAny: a random blow of his list, a random shot only when he has no blow, never help. -2 = the big spell
## of a staff. Without either 0, which is also the number of his first attack.
func _pick_any(f: PortFighter) -> int:
	var moves: Array = PortBrain.moves_of(f.blows) if f.blows else []
	for sort in 2:
		var of: Array = moves.filter(func(m: Array) -> bool: return int(m[1]) == sort)
		if of:
			return int(of[PortHarm.dice(of.size())][0])
	return 0


## LinkCircle_Update uses the same readiness test for healing and its sign.
static func circle_ready(l: Link) -> bool:
	if l.step != 3 or not l.leaps.is_empty():
		return false
	for f: PortFighter in l.all():
		if f.state() != 1 or (f != l.leader() and l.how[f].step != STAND):
			return false
	return true


## While all stand at their places everybody gets 1 to 10 HP every half second.
func _heal(l: Link) -> void:
	if not circle_ready(l):
		l.rest = HEALS_EVERY
		return
	l.rest -= 1
	if l.rest <= 0:
		l.rest = HEALS_EVERY
		for f: PortFighter in l.all():
			if f.values and int(f.values.record["hp"]) < f.values.most_hp():
				f.effects.gain(PortHarm.dice(10) + 1)
		news.append(["heal", l, l.leader()])


## What the link gives a member as long as it lasts (the TakeIn of each link).
func _take_in(l: Link, f: PortFighter) -> void:
	var raise := {}
	var own := {}
	if not (f == l.leader() and l.number in NOT_THE_LEADER):
		for g: Array in GIVES.get(l.number, []):
			var name: String = PortEffects.RAISES.get(g[0], "")
			if name:
				if f.values:
					raise[name] = int(raise.get(name, 0)) + int(g[1]) * int(f.values.record.get(name, 0)) / 100
			else:
				own[g[0]] = float(g[1])
				f.effects._own[g[0]] = f.effects._own.get(g[0], 0.0) + float(g[1])
	if raise:
		f.effects._count(raise, 1)
	l.raised[f] = [raise, own]
	var stands: Array = STANDS_TO_STRIKE.get(l.number, [0, 0])
	f.walks_up = stands[0] if f == l.leader() else stands[1]
	f.no_guard = l.number == ATTACK
	f.no_combo = l.number == LINE
	f.quick_blows = WIDE_QUICK if l.number == WIDE else 1.0
	f.was_linked = true
	if l.number == GUARD and f == l.leader():            # LinkGuard_TakeIn
		f.hide_away(true)
		l.was_wide = f.wide


## Link_LeaveMember: a member is no longer bound: what the link gave him ends, he may guard, bump and walk as before.
func _let_go(l: Link, f: PortFighter) -> void:
	if l.deed:
		l.deed.lets_go(f)
	if l.how.has(f):
		f.near = l.how[f].near
	if l.raised.has(f):
		if l.raised[f][0]:
			f.effects._count(l.raised[f][0], -1)
		for e: int in l.raised[f][1]:
			f.effects._own[e] = f.effects._own.get(e, 0.0) - l.raised[f][1][e]
			if is_zero_approx(f.effects._own[e]):
				f.effects._own.erase(e)
		l.raised.erase(f)
	if f.values:
		f.effects.keep_to_himself()
	f.walks_up = 0
	f.no_guard = false
	f.no_combo = false
	f.in_place = false
	if l.leaps.has(f):
		f.untouchable = false
		l.leaps.erase(f)
	if l.was_wide >= 0 and f == l.leader():              # LinkGuard_Leave
		f.hide_away(false)
		f.wide = l.was_wide
		l.was_wide = -1.0
	l.waits.erase(f)
	l.wave.erase(f)
	l.wide.erase(f)
	l.wished.erase(f)
	f.quick_blows = 1.0
	if f.brain:
		f.brain.guards = false
	f.halt()
	f.link = null


## Link_LetOut: one member leaves a link that goes on without him; he is led by his own script again.
func _let_out(l: Link, f: PortFighter) -> void:
	var at := l.members.find(f)
	if at > 0:
		_let_go(l, f)
		l.members[at] = null


## Link_End. Not quietly: a flash at each; broken up: all are thrown back.
func end(l: Link, quietly: bool) -> void:
	l.quiet = quietly
	for f: PortFighter in l.all():
		var broken := l.broken and not quietly
		if not quietly:
			news.append(["flash", l, f])
		_let_go(l, f)
		if broken and f.shown:                           # also who has been defeated just now
			f.throw_with(THROWN, PI / 4, f.heading + PI)
	if not quietly:
		news.append(["end", l, l.leader()])
	all.erase(l)
	_over.append(l)                                      # not at once: what the link does may just be at work


## A link and what it does hold each other, and with them all its members: a ring that is never freed. everything: also the links that still run, when the fight goes.
func forget(everything := false) -> void:
	for l: Link in _over + (all if everything else []):
		if l.deed:
			l.deed.l = null
			l.deed.links = null
			l.deed = null
	_over.clear()


## Somebody leaves the fight.
func gone(f: PortFighter) -> void:
	if f.link:
		if f.link.leader() == f:
			end(f.link, true)
		else:
			f.link.broken = true
			f.link.step = 4


## The fight is over.
func close() -> void:
	for l: Link in all.duplicate():
		end(l, true)
	held = 0


## LinkBrain_Update and LinkMember_Update: a member who is not the leader, in place of his own script. false = he is not ready for it.
func drive(f: PortFighter) -> bool:
	var l: Link = f.link
	if not l or l.leaps.has(f):
		return false
	if l.leader() == f:                                    # his script may do nothing while the link holds him
		return forbids(f) != 0 and not f.hurt
	if l.deed and l.deed.holds(f):
		return true
	var lead := l.leader()
	var how: Dictionary = l.how[f]
	var n := l.members.find(f)
	var waits: bool = l.wave.has(f) and int(l.wave[f][0]) != 0      # LinkWave_Update holds him from his attack to the end of his leap
	if f.hurt or waits:
		if f.hurt:
			f.may_rise = true                            # LinkBrain_Update: who lies stands up again; his own script, which else says so, rests in a link
		if not waits:
			_keep_place(l, n, how)
		return true
	var before := _before(l, n) if l.number == WAVE else null
	if before and not how.step in [GUARDS, DODGES]:      # WaveLink_PickTarget: that of the one before him, if that one has any
		if before.target:
			f.target = before.target
	elif l.number == GUARD:
		f.target = _before_him(f, place(l, n)[1])
	else:
		f.target = lead.target
	var answers := _answers(l, f, how)
	var k := lead.state()
	if how.asked < 0 and not how.changed:                # not in the round after he has begun a step
		if k == 5 and answers & 1:
			_ask(how, GUARDS)
		elif k == 6 and answers & 2 and not how.answered:
			_ask(how, DODGES)
		elif k == 13 and answers & 4 and _near_enough(l, f, how, n):
			_ask(how, l.deed.answers_attack(f, how) if l.deed else ATTACKS)
	if k != 6:
		how.answered = false
	var there: Array = place(l, n)
	var far := Vector2(there[0].x - f.at.x, there[0].z - f.at.z).length()
	f.in_place = how.step == STAND or n in HOLDS_PLACE.get(l.number, []) and l.step == 3 and f.state() in [13, 15]      # LinkStep_StandBegin, Link_HoldPlace
	var walked: bool = how.step == WALK and l.deed != null and l.deed.walks(f, how, there, far)
	match -1 if walked else int(how.step):
		STAND:
			_turn(f, there[1])
			if f.state() == 1 and far > 3.0:
				_ask(how, WALK)
		FOLLOW:                                              # LinkStep_FollowUpdate: his place is blocked, he stays near the leader
			var away := Vector2(f.at.x - lead.at.x, f.at.z - lead.at.z)
			var keeps: float = FOLLOWS_AT.get(l.number, FOLLOWS)
			if not _blocked(f, there[0], false):
				_ask(how, WALK)
			if not how.walks and away.length() >= keeps:     # the order is given once, to where the leader stands now and with the speed of this moment, which is 1
				how.walks = true
				f.walk_to(null, how.speed, 0.0, lead.at, MEMBER_WALKS)
			elif how.walks and away.length() <= 0.8 * keeps:
				how.walks = false
				f.halt()
			if how.walks:                                    # the speed is worked out all the same; only dust and the sign for running read it
				var goal := lead.at + Vector3(away.x, 0, away.y).normalized() * 0.8 * keeps
				_pace_for(f, how, goal)
			else:
				how.speed = 1.0
		WALK:
			var near := near_by(f, how)
			if far > near and _blocked(f, there[0], true):
				_ask(how, FOLLOW)
			elif far <= near:                                # he is put there
				f.at = Vector3(there[0].x, f.at.y, there[0].z)
				f._find_ground()
				f.halt()
				f.in_place = true
				_ask(how, STAND)
			else:                                            # LinkMember_SpeedFor: a tenth of the 1/60 s he would still need, without his own bonus for walking
				_pace_for(f, how, there[0])
				f.walk_to(null, how.speed, 0.0, there[0], MEMBER_WALKS)
		GUARDS:
			if f.brain:
				f.brain.guards = true
			_turn_on_guard(l, f, there[1])
			if k != 5:
				_ask(how, STAND)
		DODGES:
			if f.state() != 6:
				_ask(how, STAND)
		ATTACKS:
			if l.number == LINE:                             # LinkStep_AttackBegin: he turns that way in any state, also while he strikes
				_turn(f, how.strikes_to)
			if l.number == WIDE:                             # WideLink_AttackUpdate: five pictures, then until the link has done his three
				var pictures := int(how.get("wide_waits", WIDE_WAITS))
				if pictures > 0:
					how.wide_waits = pictures - int(PortFight.picture())
				elif PortFight.picture() and not l.wished.has(f) and int(l.wide.get(f, [0])[0]) == 0:
					_ask(how, STAND)
			elif not f.state() in [3, 4, 13, 14, 15]:
				_ask(how, l.deed.after_attack() if l.deed else STAND)
		APPROACH:                                            # WaveStep_Approach: up to his target, then the blow
			var o := f.target
			if not o or not f.state() in [1, 2]:
				_ask(how, STAND)
			elif Vector2(o.at.x - f.at.x, o.at.z - f.at.z).length() < WAVE_NEAR + f.wide + o.wide:
				_ask(how, ATTACKS)
			else:
				f.walk_to(o, how.speed, 0.0, Vector3.ZERO, MEMBER_WALKS)
		WALKS_BACK:                                          # to his place at a speed that is always the same
			if far <= near_by(f, how):
				f.at = Vector3(there[0].x, f.at.y, there[0].z)
				f._find_ground()
				f.halt()
				f.in_place = true
				_ask(how, STAND)
			elif _blocked(f, there[0], true):
				_ask(how, FOLLOW)
			else:
				how.speed = PortLinkDeeds.even_speed(f, PortLinkDeeds.BACK_SPEED)
				f.walk_to(null, how.speed, 0.0, there[0], MEMBER_WALKS)
		READIES, JUMPS, GOES_ROUND:
			l.deed.goes(f, how, there)
	_change_step(l, f, how)
	if l.deed and l.step == 3:
		l.deed.stepped(f, how)
	if before:                                           # WaveLink_Update: one attack of the one before him is answered once
		if not how.waved:
			if before.state() in [13, 15]:
				_ask(how, APPROACH)
				how.waved = true
		elif not how.step in [APPROACH, ATTACKS] and not before.state() in [13, 2]:      # 15 is missing in the original: the same big spell may be answered twice
			how.waved = false
	if f.state() == 2:
		_raise_dust(f, how)
	_keep_place(l, n, how)
	how.last = f.at
	return true


## LinkMember_FixPlace, at the end of a member's round: when the player begins to hold cross, the member keeps his distance to the leader and his direction
## of this moment, until cross is let go.
func _keep_place(l: Link, n: int, how: Dictionary) -> void:
	var fixes := cross_held and l.leader().by_hand
	if how.fixed == fixes:
		return
	if fixes:
		var there: Array = place(l, n)
		how.off = there[0] - l.leader().at
		how.looks = there[1]
	how.fixed = fixes


## GuardLink_PickTarget: the nearest enemy one can aim at within 45 degrees of the direction this member covers, measured to the edge of his body.
## null = nobody is there.
func _before_him(f: PortFighter, way: float) -> PortFighter:
	var found: PortFighter = null
	var near := INF
	for o in f.around:
		if (o.side == f.side and f.side != 15) or o == f or not o.shown or o.defeated or o.grab or not o.aimable():
			continue
		var to := Vector2(o.at.x - f.at.x, o.at.z - f.at.z)
		if absf(wrapf(atan2(to.x, to.y) - way, -PI, PI)) <= GUARD_SEES and to.length() - o.wide < near:
			near = to.length() - o.wide
			found = o
	return found


## LinkStep_GuardUpdate: on guard he turns to his target, or in the direction of the link where that link wants it or he has none. Only while his
## movement lets him turn (Fighter_IsFree).
func _turn_on_guard(l: Link, f: PortFighter, way: float) -> void:
	if not f.state() in [1, 2, 5]:
		return
	if f.target and not l.number in LOOKS_OUT:
		way = atan2(f.target.at.x - f.at.x, f.target.at.z - f.at.z)
	_turn(f, way)


## Does a link lead him instead of his own script: a member always, the leader while the link lets him do nothing?
func leads_him(f: PortFighter) -> bool:
	var l: Link = f.link
	return l != null and (l.leader() != f or forbids(f) != 0)


## Steps_Ask: notes a step he is to begin at the end of this round. The first who asks is heard, and nobody asks for the one that runs.
static func _ask(how: Dictionary, step: int) -> void:
	if how.asked < 0 and step != how.step:
		how.asked = step


## LinkMember_ChangeStep: what he asked for in this round begins now, but its work only in the next: so somebody who changes from one walk to another
## comes to a halt in between.
func _change_step(l: Link, f: PortFighter, how: Dictionary) -> void:
	var asked := int(how.asked)
	how.asked = -1
	how.changed = asked >= 0 and asked != how.step
	if not how.changed:
		return
	if l.deed:
		l.deed.leaves(f, how)
	_leave_step(f, how)
	how.step = asked
	_enter_step(l, f, how)


## LinkMember_Update: a member who walks at 1.3 or faster leaves dust behind him, a puff every 10 rounds, at speed 3 every 3.3.
func _raise_dust(f: PortFighter, how: Dictionary) -> void:
	if how.speed < DUST_FROM:
		return
	how.puff -= 0.1 + 0.2 * (how.speed - DUST_FROM) / 1.7
	if how.puff <= 0:
		how.puff += 1
		smoke.append([f.at + _turned(0, -40, f.heading) + Vector3(0, -20, 0), f.heading, 0.1])


## How far he came in the last round, units.
func stride_of(f: PortFighter, how: Dictionary) -> float:
	return Vector2(f.at.x - how.last.x, f.at.z - how.last.z).length()


## So near to a place counts as being there: one and a half times the way of the last picture, on the PS2 two rounds (LinkMember_IsNear).
func near_by(f: PortFighter, how: Dictionary) -> float:
	return 1.5 * stride_of(f, how) * (1 if PortFight.recorded_rate else 2)


## LinkMember_SpeedFor: a tenth of the 1/60 s he would still need, without his own bonus for walking; at most 0.03 faster or 0.08 slower in a round.
func _pace_for(f: PortFighter, how: Dictionary, goal: Vector3) -> void:
	var want := clampf(f.at.distance_to(goal) * 0.1 / how.speed / how.per, 0.5, 3.0) / (1.0 + minf(f.effects.much(57), 50.0) / 100.0)
	how.speed += clampf(want - how.speed, -0.08, 0.03)


## LinkMember_IsBlocked: there is no ground at his place (on the way only when he also slid along a wall), or an enemy stands on it
## (on the way only one who is as near to him too).
func _blocked(f: PortFighter, there: Vector3, on_the_way: bool) -> bool:
	var room := _has_space(f, there)
	if not room and (not on_the_way or f.walls_met):
		return true
	for o: PortFighter in f.around:
		if o.side == f.side or not o.shown or o.defeated:
			continue
		var reach := f.wide + o.wide + 10.0
		if Vector2(o.at.x - there.x, o.at.z - there.z).length() <= reach and (not on_the_way or Vector2(o.at.x - f.at.x, o.at.z - f.at.z).length() < reach):
			return true
	return false


## Room_HasSpace: may he stand there? There is open ground, and no wall of the ground's layer is nearer than his
## radius and 2 more; the nearest point of a wall counts, its ends too. With radius 0 walls do not count.
func _has_space(f: PortFighter, there: Vector3) -> bool:
	f.ground.under(there)
	var open := f.ground._open()
	f.ground.under(f.at)
	if not open or f.wide <= 0:
		return open
	var p := Vector2(there.x, there.z)
	var least := (f.wide + 2.0) * (f.wide + 2.0)
	for piece: Dictionary in f.ground.pieces:
		if piece.layer or piece.off:
			continue
		for w: PackedFloat32Array in piece.walls:
			if Geometry2D.get_closest_point_to_segment(p, Vector2(w[0], w[1]), Vector2(w[2], w[3])).distance_squared_to(p) < least:
				return false
	return true


## LineLink_Ask, WideLink_Ask: the attack with the leader is refused while he walks to his place or follows and is
## not within 50 of it (and one and a half of his steps, LinkMember_IsNear). In the Guard Link nobody attacks on his way there, in all others everybody does.
func _near_enough(l: Link, f: PortFighter, how: Dictionary, n: int) -> bool:
	if l.number == GUARD:                                # who still walks to his place goes there first (GuardLink_Ask)
		return how.step in [STAND, FOLLOW]
	if not l.number in [LINE, WIDE] or not how.step in [WALK, FOLLOW]:
		return true
	var there: Vector3 = place(l, n)[0]
	return Vector2(there.x - f.at.x, there.z - f.at.z).length() <= STRIKES_NEAR + near_by(f, how)


## What of the leader's he may answer in the step he is in: 1 guard, 2 dodge, 4 attack. Who has landed answers at once, also while others still leap (LinkMember_FollowBits).
func _answers(l: Link, f: PortFighter, how: Dictionary) -> int:
	var bits := 0
	match how.step:
		STAND:
			bits = 7
		WALK:
			bits = 4
		FOLLOW:
			bits = 4 if how.walks else 7
		GUARDS:                                              # LinkStep_FollowBits3
			bits = 6
	if l.number in NO_ATTACK_ANSWER:
		bits &= ~4
	return bits


## LinkMember_ChangeStep, the beginning of a step (method 1 of the step's class): what he does once when it starts.
func _enter_step(l: Link, f: PortFighter, how: Dictionary) -> void:
	match how.step:
		DODGES:
			how.answered = true
			f.dodge()
		ATTACKS:                                             # LinkStep_AttackBegin
			if l.number == WIDE:                             # his attack is only a wish there
				l.wished[f] = true
				how.wide_waits = WIDE_WAITS
				return
			how.strikes_to = place(l, l.members.find(f))[1]
			var n := _pick_any(f)
			if not (f.spell.big(f, 1, f.target) if n == -2 else f.attack(n)):
				how.asked = STAND
		STAND:
			f.halt()
		FOLLOW:
			f.halt()
			how.walks = false
		APPROACH:                                            # WaveStep_ApproachBegin: everybody equally fast
			how.speed = PortLinkDeeds.even_speed(f, WAVE_SPEED)
	if l.deed:
		l.deed.enters(f, how)


## LinkMember_ChangeStep, the end of a step (method 3): stops walking and gives back the usual speed, ends his guard.
func _leave_step(f: PortFighter, how: Dictionary) -> void:
	match how.step:
		WALK, FOLLOW, APPROACH, WALKS_BACK:
			f.halt()
			how.speed = 1.0
		GUARDS:
			if f.brain:
				f.brain.guards = false


## Turns him towards a direction in radians, as fast as he can turn in one round.
func _turn(f: PortFighter, to: float) -> void:
	f.heading = rotate_toward(f.heading, to, f.turns_by)
	f.wish_heading = f.heading
