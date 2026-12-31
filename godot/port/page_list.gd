class_name PortPageList
extends RefCounted
## What stands on the pages that are open, as a list: for laying it beside a state of the original (tests only).


## Writes the pieces of `below`, if there is one, and of all open pages from `page` upwards to the file `path`, as JSON: a list of moving pictures, each a list of its pieces.
## A piece: seen 0/1, order, x, y (dots from the middle of a picture 480 high), cut in its sheet x, y, turning point x, y, size x, y, scale x, y,
## the colours of its four corners as aabbggrr (80 = full), turn, text, number, the places of the letters that are seen, the text's own colour as bbggrr ("" = none).
## "" = written, else what went wrong.
static func write(page: PortPage, path: String, below: PortFlat = null) -> String:
	var out := []
	if below:
		_things(below, out)
	while page:
		if page.visible and page.picture:
			_things(page.picture, out)
		page = page.above
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return "%s: %s" % [path, error_string(FileAccess.get_open_error())]
	file.store_string(JSON.stringify(out))
	file.flush()
	return "" if file.get_error() == OK else "%s: %s" % [path, error_string(file.get_error())]


## Everything that is seen of one sheet, into out.
static func _things(flat: PortFlat, out: Array) -> void:
	for t: PortFlat.Thing in flat.things:
		if t.pieces_shown:
			out.append(t.pieces.map(func(q: PortFlat.Piece) -> Array: return _piece(flat, t, q)))


## One piece q of the moving picture t, as told above.
static func _piece(flat: PortFlat, t: PortFlat.Thing, q: PortFlat.Piece) -> Array:
	var at := q.at + t.at + t.place + Vector2(flat.outwards(t.side), 0)
	return [int(q.bits & PortFlat.HIDDEN == 0), q.order, at.x, at.y, q.cut.x, q.cut.y, q.middle.x, q.middle.y, q.size.x, q.size.y, q.scale.x, q.scale.y] \
			+ q.colours.map(func(c: Color) -> String: return "%02x" % roundi(c.a * 128) + _tone(c)) \
			+ [q.turn, q.text, q.number, flat.laid(q, q.text).map(func(l: Array) -> Array: return [roundi(at.x + l[1].x), roundi(at.y + l[1].y)]), _tone(q.tint) if q.tint.a else ""]


## A colour as bbggrr, 80 = full.
static func _tone(c: Color) -> String:
	return "%02x%02x%02x" % [roundi(c.b * 128), roundi(c.g * 128), roundi(c.r * 128)]
