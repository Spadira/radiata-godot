extends "res://port/honest_check.gd"
## One group of creatures against the party of a saved run, with what it has; the computer leads Jack:
##   FIGHTS=1 HELP=99 GROUP=11a:1006,1006,1168,1006 -s port/group_check.gd -- LIST SECONDS SIDE STATE      (room and creatures by number)
## The group is ordered as a script orders it, so the same fight can be tried often; in play its members are drawn by chance. The last line says who won, in what time and with how much HP.


var _ordered := false                 # the fight has been ordered


## Orders the fight and plays it to its end; then the run is over.
func _next() -> bool:
	if _ordered:
		return false
	_ordered = true
	var order := OS.get_environment("GROUP")
	var days := field.people.days
	days.back = field.people.room
	days.fight = {room = order.get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var k := 0
	for who: String in order.get_slice(":", 1).split(","):
		days.against(int(who), k, PackedInt64Array([160 + k, 20, 1]))
		k += 1
	days.fighting = true
	for i in 200:
		_step()
		await process_frame
		if field.fight:
			break
	if not field.fight:
		print("GROUP not begun")
		return false
	await _play()
	print("GROUP %s after %.0f s, HP %s" % ["lost" if field._lost else "won" if not field.fight else "not decided", _fought / 60.0,
			field.state.party.map(func(p: Array) -> int: return PortRecords.of(field.state, field.data, p[0])["hp"])])
	return false
