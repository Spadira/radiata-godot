class_name PortFightThing
extends RefCounted
## Using a thing in a fight: he turns to the one it is for if it is thrown, makes the movement for it, and what the thing does begins.
## Fighter_UseItem, Fighter_MindUpdate (+302) and Motion_UseThing of the game. What the thing then does is in thing_show.gd; it goes on by itself, also when he is hit.
## Until its script begins nothing is used up: who is hit while he turns or swings back keeps the thing.

enum {FRIEND = 2, FIGHTER, FRIENDS, FOES}      # whom it is for (bits 3 to 5 of the thing)
const GLIDE := 4.0                 # rounds from how he stands into the movement
const USES := 15                               # movement, and 50 more for one that is thrown
const THROWS := 50  # added to the movement
const USED_AT := 1.0                           # time of the movement at which its script begins, and with it the thing works
const THROWN_AT := 28.0  # the same for a throw
const NEAR := 0.1  # radians left when the turn counts as done
const FLEE := 122  # effects: the Flee Ball
const NECTAR := 124  # brings back somebody defeated
const ANALYSIS := 123  # shows what is known about somebody: is not thrown, though it is for any fighter
const SURE_FROM := 6                           # so many levels above the others the Flee Ball always works
const FLEES := 90  # percent, else

var by: PortFighter  # who uses it
var on: PortFighter  # whom it is for
var number := 0  # of the thing
var thing := {}  # its entry
var used_up := Callable()             # called when the thing is gone: whoever opened this takes it out of the bag
var finished := false                 # he is done, what he used is perhaps still on its way
var _move := USES  # movement that is played
var _thrown := false
var _turns := false  # he is still turning
var _left := 0.0  # rounds until his movement is over, at full speed
var _speed := 1.0  # half for the paralyzed, as it was when the movement began
var _begun := false  # its script has begun


## Whom it is for: 2 a friend, 3 any fighter, 4 all friends, 5 all enemies.
static func whom(t: Dictionary) -> int:
	return int(t.bits) >> 3 & 7


## Whether it can be used in a fight at all.
static func possible(t: Dictionary) -> bool:
	return t and int(t.bits) >> 1 & 2 != 0 and whom(t) >= FRIEND


## Is it the thing that brings back a defeated one?
static func brings_back(t: Dictionary) -> bool:
	return int(t.effect) & 0xfff == NECTAR


## null = not now: only while he stands or walks and his ailment lets him.
static func open(fight: PortFight, n: int, who: PortFighter, whom_for: PortFighter) -> PortFightThing:
	var t := fight.data.thing(n)
	if fight.thing or fight.blast or not who.state() in [1, 2] or not who.effects.lets(PortEffects.LETS_USE) or not possible(t):
		return null
	var u := PortFightThing.new()
	u.by = who
	u.on = whom_for
	u.number = n
	u.thing = t
	var thrown := whom(t) in [FIGHTER, FOES] and int(t.effect) & 0xfff != ANALYSIS and whom_for != who
	u._thrown = thrown
	if thrown and who.moves.has(USES + THROWS):
		u._move = USES + THROWS
	u._turns = thrown and whom_for != null
	who.stop()
	if not u._turns:
		u._begin()
	return u


## Begins the movement (Motion_UseThing).
func _begin() -> void:
	_turns = false
	_left = by.moves.moves[_move].length if by.moves.has(_move) else 1.0
	if by.moves.has(_move):
		_left += GLIDE
		_speed = by._speed_for(_move)
		by.moves.begin(_move, GLIDE, 0, true)


## One round, instead of what he does otherwise.
func step(fight: PortFight) -> void:
	if _turns:
		var off := wrapf(atan2(on.at.x - by.at.x, on.at.z - by.at.z) - by.heading, -PI, PI)
		by.heading = wrapf(by.heading + clampf(off, -2 * by.turns_by, 2 * by.turns_by), -PI, PI)
		if absf(off) < NEAR:
			_begin()
		return
	by.moves.speed = _speed
	by.moves.step()
	_left -= _speed
	if not _begun and (by.moves.time >= (THROWN_AT if _move != USES else USED_AT) or _left <= 0):
		_begun = true
		if used_up.is_valid():
			used_up.call()
		fight.things_used.append(PortThingShow.open(fight, by, on, number, _thrown))
	if _left <= 0 or fight.end.runs_away(by):
		finished = true
		by.moves.begin(PortActor.STAND, 4)


## Percent: 100 from six levels above the strongest enemy alive on, else 90; 0 without any (Fighter_LevelRoll).
static func chance_to_flee(fight: PortFight, who: PortFighter) -> int:
	var highest := -1
	for f in fight.fighters:
		# Fighter_LevelRoll (20387850) filters other sides, people and living participants.
		if f.actor == who or (who.side != 15 and f.side == who.side) or f.id < 0 or f.id >= 2000:
			continue
		var a := f.actor as PortFighter
		if a.shown and not a.gone and not a.defeated and int(f.values.record["hp"]) > 0:
			highest = maxi(highest, int(f.values.record["level"]))
	if highest < 0:
		return 0
	return 100 if int(who.values.record["level"]) - highest >= SURE_FROM else FLEES
