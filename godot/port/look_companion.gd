class_name PortLookCompanion
extends PortLookCombo
## A companion's attacks or support in the places of Jack's combo page.


## As for Jack, but with his values, his attacks and as many lines as he has.
func _paint() -> void:
	var p := page as PortCompanionPage
	var state := p.field.state
	write_values(PortMenu.values_of(state, data, p.who), p.who)
	say(_list.part(3), p.title())
	for i in 11:
		var k := p.list.first + i
		var line: Array = p.list.texts[k] if k < p.list.texts.size() else ["", "", false]
		say(_list.part(5 + i), str(line[0]), 0 if line[2] else DARK)
		if k < p.list.texts.size():
			spots[k] = [_list, 0x10 + i]
		if i < 10:
			_list.part(0x1b + i).show(false)             # the signs are for Jack's attacks
	write_places(moves, state, p.who, p.what, p.taken, p.old, true)
	say(note.part(3), fitting(note.part(3), p._about.text), 0, 0, LINE)
	if p.list.texts.size() > 11:
		scroll(_list, 2, 5, 0xf, p.list.at, p.list.texts.size())
