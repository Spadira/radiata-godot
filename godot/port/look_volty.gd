class_name PortLookVolty
extends PortLookStatus
## The box of the volty attacks with what the attack does above it (MenuStatusVolty_Write, MenuMoveNote_Set).

var _box: Thing  # the lines


## The box has been on the page before; it only grows.
func _build() -> void:
	ground("Status")
	_ready_at_once(shade())
	values = put(0x200, 0x118)
	figure = put(0x32)
	_ready_at_once(values)
	_ready_at_once(figure)
	_box = put(0xd2)
	_ready_at_once(_box)
	play(_box, 0xd8)
	note = put(0xc8)


## One or two attacks, and what the one at the hand does.
func _paint() -> void:
	var p := page as PortVoltyPage
	var state := p.field.state
	write_values(PortMenu.values_of(state, data, p.who), p.who)
	say(_box.part(3), caption(18, "Volty Attacks"))
	var two := p.list.texts.size() > 1
	say(_box.part(5), p.list.texts[0][0])
	say(_box.part(8), p.list.texts[1][0] if two else "")
	if not two:                                          # one line takes the sign of the second
		_box.part(6).cut = _box.part(0xa).cut
	for i: int in [9, 0xa]:
		_box.part(i).show(two)
	spots[0] = [_box, 7]
	if two:
		spots[1] = [_box, 9]
	say(note.part(3), p._about.text, 0, 0, LINE)


## The list looks at no button while it moves (MenuVolty_Pressed).
func _waits_with(_what: String) -> bool:
	return true
