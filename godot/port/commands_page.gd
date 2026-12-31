class_name PortCommandsPage
extends PortPage
## The commands the leader has learned, for one or for the whole party (MenuStatusCommands_Pressed). They can only be read here.

const KNOWN := 0x3b6               # flags: + number of the command
const SHOWN := 0x13f               # the page is there at all
const HALVES := [[1, 8], [9, 0x1e]]  # first and last number: commands for one, commands for all

var field: PortField
var party := false  # the half for the whole party is shown
var all: Array = []  # numbers of the commands in the lines
var _half := words("", 20)  # which half that is


## For the leader. for_all: begins with the commands for the whole party, as it was left (MenuStatusCommands keeps the half while the page Status is there).
static func open(of: PortField, for_all := false) -> PortCommandsPage:
	var p := PortCommandsPage.new()
	p.field = of
	p.party = for_all
	return p


## Commands he has learned, of one half (true: for all).
static func known(state: PortState, for_all: bool) -> Array:
	var h: Array = HALVES[int(for_all)]
	return range(h[0], h[1] + 1).filter(func(n: int) -> bool: return state.flags[KNOWN + n] != 0)


## One list under the name of the half.
func _ready() -> void:
	list = Rows.new(8, 420, 20)
	ground(column([words(said(field.data, "captions", 41, "Commands"), 28, GOLD), _half, box(list)], 12))
	_fill()


## The commands of the half that is shown.
func _fill() -> void:
	all = known(field.state, party)
	_half.text = said(field.data, "captions", 42 if party else 43, "Party" if party else "Single")
	list.fill(all.map(func(n: int) -> Array: return [PortFightMenu.said_of(field.data, n)[0], "", true]), 0)


## Left, right and cross do nothing in the open list (MenuStatusCommands_Pressed 003fb4e0).
func act(what: String) -> void:
	if above or not what in ["left", "right", "yes"]:
		super(what)


## L1 and R1 change the half.
func _turned(_by: int) -> bool:
	party = not party
	_fill()
	noise(PAGE_COMES)
	return true


## Shows the command under the cursor big, with its longer explanation.
func _square() -> bool:
	if all:
		var of := PortFightMenu.said_of(field.data, all[list.at])
		over(PortBigPage.open(of[0], of[1], field.data.path_join("flat/thing_%d.png" % PortBigPage.COMMANDS)))
	return not all.is_empty()


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookCommands.new()
