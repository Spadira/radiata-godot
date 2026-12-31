class_name PortWornAhead
extends RefCounted
## The weapons and other things people put on by their own scripts (command 1a, Cmd1a_Wear): read by other threads as soon as the person himself is. One in five does so; whether somebody is one of
## them is looked up in his file once, by a thread too. Asked for by ahead.gd.

const WEARS := 0x1a                # the command; its bits 6 and 7 say what becomes of the thing, 2 = it is seen (people.gd _switch_worn)
const SEEN := 2

var _looks := {}                   # person -> [number of the task, what it says: true if he puts something on]
var _known := {}                   # person -> the same, once it is there


## Orders the figures of what he has on, if his scripts ever show it. true = not yet, once more later.
func order(field: PortField, who: int) -> bool:
	if not _known.has(who):
		if not _looks.has(who):
			var path := field.data.path_join("scripts/people/%d.json" % who)
			var out := []                                    # by its full name below, or the thread would hold this object, and perhaps be the last to let it go
			_looks[who] = [WorkerThreadPool.add_task(func() -> void:
				out.append(FileAccess.file_exists(path) and PortWornAhead.shows(JSON.parse_string(FileAccess.get_file_as_string(path))))), out]
		var t: Array = _looks[who]
		if not WorkerThreadPool.is_task_completed(t[0]):
			return true
		PortStock.wait(t[0])
		_looks.erase(who)
		_known[who] = t[1][0]
	if not _known[who]:
		return false
	var path := field.data.path_join("battle/held.json")
	if not PortKnown.have(path):
		PortKnown.order_one(path)
		return true
	for thing: int in field.state.worn_by(who):
		var how: Array = PortKnown.json(path).get(str(thing), [])
		if how:
			field._ahead._figure(field, int(how[0]), 1)
	return false


## Is there a script among these that has something worn seen? from: scripts in whatever order their file has them.
static func shows(from: Variant) -> bool:
	if from is Dictionary:
		return from.values().any(shows)
	if not from is Array or not from:
		return false
	if not from[0] is float:
		return from.any(shows)
	var i := 3
	while i < from.size():
		if not from[i] is float:
			return false
		var w := int(from[i])
		if w & 255 == WEARS and w >> 22 & 3 == SEEN:
			return true
		i += 1 + (w >> 8 & 255 if w & 255 < 0xf0 else 0)
	return false


## The game ends: no thread may be left that nobody waits for.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for t: Array in _looks.values():
			PortStock.wait(t[0])
