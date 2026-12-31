class_name PortLookAbility
extends PortLookStatus
## The leader's abilities with five marks for their level (MenuAbilityList_WriteLine).

const ROLLS := [0x21a, 0x21c, 0x218]  # lines move for one more below, above; stand again (MenuAbilityList_Build)

var _list: Thing  # moving picture with the lines


## Values and figure stand there at once, the list slides in.
func _build() -> void:
	ground("Status")
	_ready_at_once(shade())
	values = put(0x200, 0x118)
	figure = put(0x32)
	_ready_at_once(values)
	_ready_at_once(figure)
	_list = put(0x212)
	note = put(0x84, 0x64)


## Eight lines with five marks each, what the ability at the hand does, and the values he would have with it.
func _paint() -> void:
	var p := page as PortAbilityPage
	var state := p.field.state
	var at_hand: int = p._all[p.list.at] if p._all else 0
	write_values(PortMenu.values_of(state, data, p.who), p.who, 0, 0, [at_hand, p.level_of(at_hand)] if at_hand else [])      # on trial (MenuAbilityList_Moved)
	say(_list.part(4), caption(34, "List of Skills"))
	say(_list.part(0x44), caption(35, "LV"))
	lines(_list, 0xe, 5, p.list, ROLLS)
	if not p._all:                                       # the hand has a place all the same (MenuAbilityList_FillMenu)
		spots[0] = [_list, 5]
	var now := rolled(_list, p.list, ROLLS)
	for i in 9:
		var k := now[i]
		var n: int = p._all[k] if k >= 0 else 0
		level(_list, 0x17 + 5 * i, p.level_of(n) if n else 0, n == 0)
	scroll(_list, 2, 0xe, 0x15, p.list.at, p._all.size())
	say(note.part(3), PortBag.more(data).about.get(str(p._all[p.list.at]), "") if p._all else "", 0, 0, LINE)
