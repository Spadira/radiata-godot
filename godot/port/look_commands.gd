class_name PortLookCommands
extends PortLookStatus
## The box of the commands, grown over the page (MenuStatusCommands_Write).

const ROLLS := [0x12c, 0x12e, 0x13a]  # lines move for one more below, above; stand again (MenuStatusCommands_Build)

var _list: Thing  # the box
var _signs: Array = []  # of L1 and R1


## The box has been on the page before; it only grows.
func _build() -> void:
	ground("Status")
	_ready_at_once(shade())
	values = put(0x200, 0x118)
	figure = put(0x32)
	_ready_at_once(values)
	_ready_at_once(figure)
	_list = put(0x122)
	_ready_at_once(_list)
	play(_list, 0x128)
	for i in 2:
		_signs.append(put(0x204 + 2 * i, 0x208 + 2 * i))
		follow(_signs[i], _list, 0x18 + i)
		_signs[i].pieces_shown = still


## Name of the half and its commands; the knob only when there are more than eight.
func _paint() -> void:
	var p := page as PortCommandsPage
	write_values(PortMenu.values_of(p.field.state, data, p.field.state.leads), p.field.state.leads)
	say(_list.part(4), caption(41, "Commands"))
	say(_list.part(5), caption(42 if p.party else 43))
	lines(_list, 6, 0xf, p.list, ROLLS)
	if not p.all:
		spots[0] = [_list, 0xf]
	no_knob = p.all.size() <= 8
	scroll(_list, 1, 6, 0xd, p.list.at, p.all.size())


## The signs come once the box has grown, and are away while a command is seen big (MenuStatusCommands_Step, MenuStatusCommands_ShowSigns).
func step() -> void:
	super()
	for t: Thing in _signs:
		t.pieces_shown = not page.above is PortBigPage and (t.pieces_shown or not _list.runs.has(0))


## The list looks at no button while it moves (MenuStatusCommands_Pressed).
func _waits_with(_what: String) -> bool:
	return true
