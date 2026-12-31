class_name PortRefusals
## The noise for "not possible" when a button of the fight is pressed that is closed just now. The lessons ask for it: their orders shut buttons with a bit that lets each refusal be heard;
## without that bit a closed button is silent. Only one of the actions counts in a round, in the order in which the pad is asked (PadBrain_Update).

const HEARD := 0x80000000          # of what is forbidden: a refusal is heard
const ATTACK := 1                  # what was pressed, by the same bits as what is forbidden
const BLOW := 2
const BLAST := 4
const GUARD := 0x10
const DODGE := 0x20
const HOLD := 0x80
const ORDERS := 0x200              # the small menu
const LINKS := 0x800               # the page of links


## Is one of the buttons of this round refused aloud? pressed: bits as above; guards: cross is held; aims: he has a target; no: what is forbidden.
static func of_round(pressed: int, guards: bool, aims: bool, no: int) -> bool:
	if not no & HEARD:
		return false
	if pressed & no & GUARD:
		return true
	for one: int in [DODGE, BLAST, GUARD, BLOW, ATTACK]:
		if one == GUARD and guards:                      # who guards does nothing else
			break
		if one != GUARD and pressed & one:
			if no & one:
				return true
			break
	return pressed & no & HOLD and (aims or no & 0x40)


## Is a button that opens something in the fight refused aloud? closed: the bit that shuts it; free: he may do it by all the rest.
static func of_page(no: int, closed: int, free: bool) -> bool:
	return no & HEARD != 0 if no & closed else not free


## Triangle: also heard when nothing is shut, but he does not stand or walk, is in a link, or an ailment keeps him from using things.
static func of_menu(of: PortField) -> bool:
	var f := of.fight
	if not f or not f.led or of.page or of.showing or of.people.message.up or f.blast or f.thing or f.still > 1 or f.end.runs(f.led):
		return false
	var a := f.led.actor as PortFighter
	return a.shown and not a.defeated and of_page(f.forbidden, PortFightPause.FORBIDS, PortFightPause.may_open(of))
