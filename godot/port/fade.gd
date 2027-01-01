class_name PortFade
extends Control
## The darkness, or another colour, over the whole picture. Usually it is even; some scenes let it begin in one corner or at one edge (FadeColour_Start, FadeColour_Draw).

# How long each corner waits, as a part of the time given: upper left, upper right, lower left, lower right. The row is the pattern a scene names (FadeCorner_Delays).
const DELAYS := [
	[0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.5, 0.5], [0.5, 0.0, 0.7, 0.5], [0.5, 0.0, 0.5, 0.0], [0.7, 0.5, 0.5, 0.0], [0.5, 0.5, 0.0, 0.0],
	[0.5, 0.7, 0.0, 0.5], [0.0, 0.5, 0.0, 0.5], [0.0, 0.5, 0.5, 0.7], [0.5, 0.0, 0.0, 0.5], [0.0, 0.5, 0.5, 0.0]]

var color := Color.BLACK           # what covers the picture
var _corners := PackedFloat32Array()       # how solid it is in each corner; empty = the same everywhere


## So much longer than the time given the whole lasts, as a part of it.
static func longest(pattern: int) -> float:
	return DELAYS[pattern].max()


## How solid each corner is while the whole has come to `dark` (0 to 1) on its way to `to`; empty = all alike.
static func corners(dark: float, to: float, pattern: int) -> PackedFloat32Array:
	if not pattern or dark == to:
		return PackedFloat32Array()
	var gone := (dark if to > 0 else 1 - dark) * (1 + longest(pattern))
	var out := PackedFloat32Array()
	for wait: float in DELAYS[pattern]:
		var share := clampf(gone - wait, 0, 1)
		out.append(share if to > 0 else 1 - share)
	return out


## Shows the darkness these people are in.
func follow(people: PortPeople) -> void:
	modulate.a = people.dark if people.dark_corners.is_empty() else 1.0
	if color != people.dark_colour or _corners != people.dark_corners:
		color = people.dark_colour
		_corners = people.dark_corners
		queue_redraw()


## Shows this darkness, as far as it has come.
func cover(dark: float, pattern: int) -> void:
	_corners = corners(dark, 1, pattern)
	modulate.a = dark if _corners.is_empty() else 1.0
	queue_redraw()


## Two triangles that share the edge from upper right to lower left, as the graphics chip draws them.
func _draw() -> void:
	if _corners.is_empty():
		draw_rect(Rect2(Vector2.ZERO, size), color)
		return
	var places := [Vector2.ZERO, Vector2(size.x, 0), Vector2(0, size.y), size]
	for three: Array in [[0, 1, 2], [1, 3, 2]]:
		draw_primitive(three.map(func(k: int) -> Vector2: return places[k]), three.map(func(k: int) -> Color: return Color(color, _corners[k])), PackedVector2Array())
