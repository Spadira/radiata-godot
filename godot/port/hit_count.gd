class_name PortHitCount
extends RefCounted
## How many hits the target of the one who is led has taken in a row: the large number at the left edge, from two on. HitCount_Open, _Set, _Write and _Leave of the game;
## BattleMenu_UpdatePeople says when.

const BUILT := 232                 # moving pictures of flat/fight.json
const COMES := 234
const GOES := 236
const COUNTS := 238                # one more
const FROM := 2                    # hits; a single one is none in a row
const MOST := 99
const FACES := 2                   # each digit lies there twice, the second over the first a little aside

var _flat: PortFlat                # that draws it
var _shown: PortFlat.Thing         # null = no number is up
var _was := 0                      # hits in the round before
var _his := false                  # the one who is led has hit his target himself since the row began


## flat: where the digits come from.
func _init(flat: PortFlat) -> void:
	_flat = flat


## The one who is led has hit his own target, guarded or not.
func note() -> void:
	_his = true


## One round. hits: how many his target has taken in a row now, 0 = none, or he has no target. The first number comes only when he has hit himself; from then on everybody's hits count.
func step(hits: int) -> void:
	if not hits:
		leave()
		_his = false
	elif hits > _was and hits >= FROM:
		if not _shown and _his:
			_shown = _flat.make(BUILT)
			_shown.begin(COMES)
			_his = false
			_write(hits)
		elif _shown:
			_shown.begin(COUNTS)
			_write(hits)
	_was = hits


## It goes.
func leave() -> void:
	if _shown:
		_flat.leave(_shown, GOES)
	_shown = null


## A volty attack has the picture: it is gone at once and does not come back with the bars (StatusPage_Update, BattleMenu_CloseAll).
func drop() -> void:
	if _shown:
		_flat.leave(_shown)
	_shown = null


## What is up now, 0 = nothing. For checks.
func seen() -> int:
	return mini(_was, MOST) if _shown else 0


## Parts 1 and 3 are the ones, 2 and 4 the tens.
func _write(hits: int) -> void:
	var digits := PortFlat.digits(mini(hits, MOST), 2)
	for face in FACES:
		for place in 2:
			var part := _shown.part(1 + place + 2 * face)
			var digit: int = digits[1 - place]
			part.digit = PortFightShow.TOTAL_DIGITS
			part.number = [digit] if digit >= 0 else []
			part.show(false)
