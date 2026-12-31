class_name PortStageAhead
extends RefCounted
## What the scripts of a scene will bring on the stage: its room, its film, its people in their clothes, and the movements laid on them. Read by other threads as soon as a room or the scene before
## names the part that comes, and for the parts a running one leads to. Otherwise the picture stands still in the dark or in the middle of the scene until all of them are read.

const BRINGS := 0x20               # the command that brings somebody: who, which words follow, his clothes, how he behaves, his sets of movements
const ROOM := 0x40                 # the one that orders a room
const FILM := 0x7c                 # the one that plays a film
const GOES_ON := 4                 # the one that starts another script; kind 1 is a part of the scene
const BECOMES := 1                 # the one with which a script goes on as another one (Cmd01)
const HEAD := 3                    # words before the first command
const NOT_SAID := 255              # clothes: those he has
const SCENES := 2                  # so many of those that may come are looked at: a branch of the story names two
const ROOMS := 2                   # rooms kept waiting for them
const EACH_ROUND := 2              # people ordered in one round

var rooms: Array = []              # rooms that wait for a scene, as in data/rooms; ahead.gd keeps them when a door orders another
var _coming: Array = []            # rooms that come behind those, in their order
var _here := 0                     # the room as it stood the last time; one that is built anew counts as another, also with the same number
var _seen := {}                    # [scene, part] -> true: looked at already
var _to_order: Array = []          # [who, clothes, names of his sets] still to be ordered
var _scene := 0                    # the one that runs
var _data := ""                    # folder of the data
var _vars := PackedInt32Array()              # variables of the game
var _next := {}                    # those that may come, as they were named last


## Once a round. next: scene that may come -> the part it begins with (scene_ahead.gd); room: orders a room and who lives there; walker: orders somebody (ahead.gd).
func step(field: PortField, next: Dictionary, room: Callable, walker: Callable) -> void:
	var people := field.people
	_data = field.data
	_vars = field.state.vars
	if people.scene != _scene or not is_same(next, _next):
		_scene = people.scene
		_next = next
		_seen.clear()
		rooms.clear()
		_coming.clear()
	var built := field.room.get_instance_id() if field.room else 0
	if built != _here:                                   # that one waits no longer; there is a place for the next
		_here = built
		rooms.erase("%x" % people.room)
	if _scene:
		for r: PortScripts.Run in people.scripts.runs:
			if r.kind == 1 and r.pc:
				_look(people._of_scene, _scene, r.number, r.pc)
	for n: int in next.keys().slice(0, SCENES):
		var file: Variant = PortKnown.peek(PortSceneAhead._file(field.data, n))
		if file is Dictionary:
			_look(file, n, next[n])
	while rooms.size() < ROOMS and _coming:
		var id: String = _coming.pop_front()
		rooms.append(id)
		room.call(id)
	for i in mini(EACH_ROUND, _to_order.size()):
		var d: Array = _to_order.pop_front()
		if not walker.call(field, d[0], d[1], d[2]):
			_to_order.append(d)                              # his figure's nodes are being read for something else: later


## Notes what this part, from this word on, and those it leads to need. Those are looked at again when they run, for what lies behind them.
func _look(file: Dictionary, scene: int, part: int, from := HEAD) -> void:
	if _seen.has([scene, part]):
		return
	_seen[[scene, part]] = true
	var all := needs(file.get(str(part), {}).get("", []), _vars, from)
	for i in range(all.parts.size() - 1, -1, -1):        # from the last on, so that the places before it stay true
		var n: int = all.parts[i]
		if n != part:
			var more := needs(file.get(str(n), {}).get("", []), _vars)
			for k in more.rooms.size():                  # they come where the script goes over to it, before the rooms behind that place
				all.rooms.insert(all.before[i] + k, more.rooms[k])
			all.people.append_array(more.people)
			all.films.append_array(more.films)
	if all.films:
		PortFilmAhead.order(_data.path_join("films/%d.ogv" % all.films[0]))
	for n: int in all.rooms:                             # also the one he is in: ordered once more it is built anew
		var id := "%x" % n
		if not rooms.has(id) and not _coming.has(id):
			_coming.append(id)
	for p: Array in all.people:
		if not _to_order.has(p):
			_to_order.append(p)


## vars: the variables of the game as they are now; from: the word it begins at. What a script orders: rooms, films, people ([who, clothes, sets as in their file names behind the number of the figure]), parts of its own scene it starts or goes on as, and how many rooms stand before each.
static func needs(words: Array, vars := PackedInt32Array(), from := HEAD) -> Dictionary:
	var out := {rooms = [], people = [], parts = [], before = [], films = []}
	var i := from
	var other := false                                   # the file of another scene was just named: the part behind it belongs to that
	while i < words.size():
		var w := int(words[i])
		var op := w & 255
		var many := w >> 8 & 255 if op < 0xf0 else 0
		var bits := w >> 16 & 255
		if i + many >= words.size():
			break
		if op == ROOM and many and not bits & 0x80:
			out.rooms.append(int(words[i + 1]) & 0xffff)
		elif op == ROOM and many:                        # its number stands in a variable of the game: mostly the room he came from
			var n := int(words[i + 1]) & 0xffff
			if n > 0 and n < vars.size() and int(vars[n]) > 0:
				out.rooms.append(int(vars[n]))
		elif op in [GOES_ON, BECOMES] and many and bits & 15 == 1 and not other:
			out.parts.append(int(words[i + 1]) & 0xffff)
			out.before.append(out.rooms.size())
		elif op == FILM and many:
			out.films.append(int(words[i + 1]) & 0xffff)
		elif op == BRINGS and many > 1 and bits & 1:
			out.people.append(_brought(words.slice(i + 1, i + 1 + many)))
		other = op == PortSceneAhead.BEGINS
		i += 1 + many
	return out


## The words of the command as [who, clothes, sets].
static func _brought(a: Array) -> Array:
	var how := int(a[1])
	var k := 2
	var clothes := NOT_SAID
	if how & 1 and a.size() > k:
		clothes = int(a[k]) & 255
		k += 1
	k += how >> 1 & 1
	var sets := []
	for place in 8:
		if how >> 2 + place & 1 and k < a.size():
			sets.append("%d_%d" % [int(a[k]) >> 10 & 63, int(a[k]) & 0x3ff])
			k += 1
	return [int(a[0]), clothes, sets]
