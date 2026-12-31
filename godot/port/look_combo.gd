class_name PortLookCombo
extends PortLookStatus
## Attacks to choose from at the left, the combo at the right, what the attack does above it (MenuMovesList_Write).

var _list: Thing  # attacks to choose from


## Values and figure stand there at once, list and note slide in.
func _build() -> void:
	ground("Status")
	_ready_at_once(shade())
	values = put(0x200, 0x118)
	figure = put(0x32)
	_ready_at_once(values)
	_ready_at_once(figure)
	moves = put(0xbe)
	_ready_at_once(moves)
	_list = put(0xb4)
	note = put(0xc8)


## Ten attacks and "End" with their signs, the combo at the right, the explanation above.
func _paint() -> void:
	var p := page as PortComboPage
	var state := p.field.state
	var v := PortMenu.values_of(state, data, state.leads)
	write_values(v, state.leads)
	say(_list.part(3), caption(16, "Combo Settings"))
	for i in PortCombo.ATTACKS + 1:
		var line: Array = p.list.texts[i]
		say(_list.part(5 + i), line[0], 0 if line[2] else DARK)
		spots[i] = [_list, 0x10 + i]
		if i < PortCombo.ATTACKS:
			move_icon(_list.part(0x1b + i), p._sort, i if PortCombo.knows(state, data, p._sort, i) else -1)
	write_moves(moves, state, v, 1, p._taken, state.combo(p._sort), true)
	var known := p.list.at < p.END and PortCombo.knows(state, data, p._sort, p.list.at)
	say(note.part(3), PortComboPage.called(data, p._sort, p.list.at)[1] if known else "", 0, 0, LINE)
