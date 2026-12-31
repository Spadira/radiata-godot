class_name PortVolty
extends RefCounted
## The volty gauge, 0 to 100, how it fills by hits, and the button for volty blow and volty attack.
## Fighter_AddGauge, Fighter_ShareGauge, the end of Fighter_TakeHit, Fighter_MotionChanged and PadBrain_Update of the game.

const FULL := 100  # points
const BLOW := 10                   # attack 10 is the volty blow, 12 the volty attack
const BLAST := 12  # attack: with a full gauge
const PRICE := 10  # of a volty blow. So much has to be there also for those who pay less by effect 112 (Fighter_Act, Fighter_MindUpdate)
const HALF := 50                   # what every person has in a fight without consequences
const TOGETHER := 6                # rounds in which square and cross count as pressed at once; so long the blow waits for cross
const FULL_FOR := 300.0            # rounds from the sign of a full gauge until an opponent may begin a volty attack
const LEARNED := 0x20a             # flags: Jack's volty attack with each kind of weapon, 1 to 4

enum {NONE, ASKS_BLOW, ASKS_BLAST}

var points := 0  # his own
var record := {}                   # where they stay after the fight
var keeper: PortVolty              # whose gauge counts, null = his own
var _part := 0.0                   # of a point, until it is a whole one
var signed := false  # the sign of a full gauge is over him
var waits := 0.0  # rounds until he may begin a volty attack; only opponents ever wait
var _square := false  # held in the round before
var _cross := false  # the same
var _waits := 0  # rounds the blow still waits for cross
var _crossed := 0  # rounds cross still counts as just pressed


## Begins a fight. own: his record, where it is kept; half: a fight without consequences keeps nothing, and a person begins it with 50.
func begin(own: Dictionary, half: bool, person := true) -> void:
	record = {} if half else own
	points = HALF if half and person else clampi(int(own.get("volty", 0)), 0, FULL)


## All of Jack's side use the gauge of the leader of the party, whomever the player leads; all others, and a party without him, that of the first who leads their side (Fighter_ShareGauge).
static func share(all: Array[PortFighter]) -> void:
	for f in all:
		var own := all.filter(func(o: PortFighter) -> bool: return o.side == f.side and o.side != 15)
		var first := own.filter(func(o: PortFighter) -> bool: return o.side == 0 and o.head)
		if not first:
			first = own.filter(func(o: PortFighter) -> bool: return o.leads)
		f.volty.keeper = first[0].volty if first and first[0] != f else null


## Points of the gauge that counts for him.
func now() -> int:
	return keeper.points if keeper else points


## Sets it, 0 to 100, in the record too.
func put(n: int) -> void:
	var v := keeper if keeper else self
	n = clampi(n, 0, FULL)
	v.points = n
	if v.record:
		v.record["volty"] = n


## A script sets it: then no part of a point is left over either (Fighter_SetGauge).
func set_to(n: int) -> void:
	(keeper if keeper else self)._part = 0.0
	put(n)


## Upwards the rest of a point is kept, downwards it is cut off.
func add(by: float) -> void:
	var v := keeper if keeper else self
	if by > 0:                                           # both as the console keeps numbers, the rest of each sum cut off
		by = PortHarm.cut(_single(by) + v._part)
		v._part = by - int(by)
	put(v.points + int(by))


## Once a picture. sign: is the sign of a full gauge due over him? When it comes he has to wait 300 rounds, when it goes he need not wait any more, so that after each fall it all begins anew.
## rounds: how long a picture is. The end of Fighter_MindUpdate.
func watch(sign: bool, rounds: float) -> void:
	if not sign:
		waits = 0
	elif not signed:
		waits = FULL_FOR
	signed = sign
	waits = maxf(waits - rounds, 0)


## Is this attack of his the volty blow? The attack that hits is asked, whatever he does by now: a shot may arrive when he has begun something else.
static func is_blow(by: PortFighter, attack: Dictionary) -> bool:
	return by.blows != null and is_same(attack, by.blows.attacks.get(str(PortBlows.motion(BLOW))))


## A blow has cost somebody HP. base: the attack it was worked out from; volty_blow: it was one, and brings the striker nothing.
static func earn(by: PortFighter, on: PortFighter, damage: int, base: int, volty_blow := false) -> void:
	if damage <= 0:
		return
	if base > 0 and not volty_blow:
		by.volty.add(_more(int(PortHarm.cut(_single(0.99) + PortHarm.cut(damage * 2.0 / base))), by))
	if on.side != 0 and on.values.defence <= 0:          # divided by nothing: the largest number of the console, so the gauge is full
		on.volty.fill()
	elif on.side != 0:
		on.volty.add(_more(int(PortHarm.cut(_single(1.99) + PortHarm.cut(damage * 2.0 / on.values.defence))), on))


## The gauge is full, and no part of a point is left over.
func fill() -> void:
	set_to(FULL)


## A number as it stands in the files of the game: the nearest float of 32 bits.
static func _single(x: float) -> float:
	return PackedFloat32Array([x])[0]


## What somebody gains, with the percents of effect 62.
static func _more(gain: int, who: PortFighter) -> float:
	return PortHarm.cut(gain * PortHarm.cut((100 + who.effects.much(62)) / 100.0))


## Square alone or let go early: volty blow; with cross at the same time: volty attack.
func read(square: bool, cross: bool) -> int:
	if square and not _square:
		_waits = TOGETHER
	if cross and not _cross:
		_crossed = TOGETHER
	_square = square
	_cross = cross
	var asks := NONE
	if _waits > 0:
		if square and _crossed > 0:
			_waits = 0
			_crossed = 0
			return ASKS_BLAST
		_waits = _waits - 1 if square else 0
		if not _waits:
			_crossed = 0
			asks = ASKS_BLOW
	_crossed = maxi(_crossed - 1, 0)
	return asks
