class_name PortPartSlides
## Parts of figures whose picture slides while they move, like the wings of a fairy and rings of wind, or of whose colour a movement changes one axis only.
## data/battle/part_slides.json of tools/export_part_slides.py (Motion_SetValues). PortParts and PortMark ask for them.

static var _all := {}              # folder of the data -> what the file says
static var _open := {}             # the same with its tracks opened: folder, set, movement, part


## What this movement of this set does to this part: [[what, axis, PortTrack], ..].
static func of(data: String, set_name: String, movement: String, part: String) -> Array:
	if not _all.has(data):
		var path := data.path_join("battle/part_slides.json")
		_all[data] = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	var found: Array = _all[data].get(set_name, {}).get(movement, {}).get(part, [])
	if not found:
		return found
	var key := [data, set_name, movement, part]
	if not _open.has(key):
		_open[key] = found.map(func(t: Array) -> Array: return [t[0], int(t[1]), PortTrack.open(t[2])])
	return _open[key]


## Parts this movement changes in this way.
static func parts(data: String, set_name: String, movement: String) -> Array:
	of(data, set_name, movement, "")
	return _all[data].get(set_name, {}).get(movement, {}).keys()


## Slides the picture of the part as it is at this time, and gives its colour with the axes changed that the movement names.
static func put(tracks: Array, time: float, figure: Person, node: int, colour: Vector3) -> Vector3:
	var by := {}
	for t: Array in tracks:
		var value: float = t[2].number(time)
		if t[0] == "colour":
			colour[t[1]] = value
		else:
			var shift: Vector2 = by.get(t[0], Vector2.ZERO)
			shift[t[1]] = value
			by[t[0]] = shift
	for what: String in by:
		figure.slides(node, by[what], StringName(what))
	return colour
