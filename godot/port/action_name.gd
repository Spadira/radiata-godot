# The big strip in a fight that names a thing or command. fight_menu.gd makes it and asks it to step once a round.
class_name PortActionName
extends RefCounted
## The strip at the right with the name of what is being used or ordered: it stands while one is asked for whom, and three seconds longer. The name of a link stands as long as the link runs
## (ActionName_Open, _StartTime, _Update, _Close and _Reopen of the game).

const BUILD := 0x1e  # number of the piece in the pack of moving pictures (data/flat/fight.json)
const COMES := 0x20  # its movement when it slides in
const GOES := 0x22  # and out
const STAYS := 180                 # rounds, once it is used

var thing: PortFlat.Thing  # the strip on the picture
var of_link := false               # the name of a link: link_choice.gd takes it away with the link
var _flat: PortFlat  # the sheet it is drawn from
var _left := -1                    # -1 = without an end


## Slides the strip in with this text, written in the middle of piece 2.
static func open(flat: PortFlat, text: String) -> PortActionName:
	var n := PortActionName.new()
	n._flat = flat
	n._make(text)
	return n


## Builds the strip outside of the picture and lets it come.
func _make(text: String) -> void:
	thing = _flat.make(BUILD)
	thing.begin(COMES)
	thing.part(2).text = text
	thing.part(2).side = 1


## The thing or command is on its way: from now on the strip stays three seconds.
func run_out() -> void:
	_left = STAYS


## A film has the picture: the strip is not seen, and its time stands still.
func put_away() -> void:
	thing.pieces_shown = false
	_left = -1


## Builds it once more and lets it slide in; from now on it stays three seconds, also the name of a link.
func reopen() -> void:
	_flat.leave(thing)
	_make(thing.part(2).text)
	run_out()


## Does it stand without an end?
func endless() -> bool:
	return _left < 0


## Lets it slide out at once.
func leave() -> void:
	_flat.leave(thing, GOES)


## One round. true = it is over.
func step() -> bool:
	if _left == 0:                                       # asked before it is counted: it goes in the round after the last (ActionName_Update)
		leave()
		return true
	if _left > 0:
		_left -= 1
	return false
