class_name PortFightNotes
extends RefCounted
## How the one the player leads fights: what lessons and tests ask for as the end of a fight (rules 16 to 31 and 37).
## Fighter_FightNotes, EndByRule_Test and the places of Fighter_TakeHit, Fighter_LoseHp and Fighter_MotionChanged of the game that write in it.

var lost_hp := false  # he has lost HP
var missed := false                # a combo has hit nobody
var volty_missed := false          # a volty blow has
var blast := false                 # he began a volty attack
var volty_blow := false  # has struck a volty blow
var was_blasted := false           # was the target of a volty attack
var broke := 0                     # guards
var after_guard := 0               # hits right after a just guard
var in_row := 0                    # blows of this combo that have hit, one after the other
var most := 0                      # the most of them
var used := 0                      # bits of the attacks


## The notes in which it counts when something is done to this fighter: his own, or for the leader of the party those of the one the player leads just now. null = nobody notes it.
static func about(f: PortFighter) -> PortFightNotes:
	if f.notes or not f.head:
		return f.notes
	for o: PortFighter in f.around:
		if o.notes:
			return o.notes
	return null


## A blow has hit: which of the combo it is, 1 the first.
func hit(n: int) -> void:
	if n == in_row:
		return
	if n == in_row + 1:
		in_row = n
		most = maxi(most, n)
	else:
		in_row = 0


## An attack of his begins; all but the volty blow are noted, a bit each.
func begins(attack: int) -> void:
	if attack == PortVolty.BLOW:
		volty_blow = true
	else:
		used |= 1 << attack


## An attack is over, or the next of the combo begins. met: somebody was hit, or has guarded.
func ends(attack: int, met: bool, combo_over: bool) -> void:
	if combo_over:
		in_row = 0
	if met:
		return
	if attack == PortVolty.BLOW:
		volty_missed = true
	else:
		missed = true


## Something else than this attack.
func other_than(attack: int) -> bool:
	return volty_blow or blast or used & ~(1 << attack) & 0x3ff != 0
