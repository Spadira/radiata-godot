class_name PortLinkLines
extends Node3D
## The lines on the ground between the members of a link: figure 1089 (hexadecimal), red for Jack's side, blue for the others. Each member draws its own when it has come to its place.
## LinkMember_ShowLine, LineFigure_Begin, LineFigure_Update and the ShowLines of each link in the game.

const FIGURE := "2229"             # file of the figure 1089 (hex)
const OURS := Vector3(0.6, 0, 0)   # colour of Jack's side
const THEIRS := Vector3(0, 0.3, 1) # and of the others
const FADES := 6.0                 # rounds in which a line goes

## One line on the ground between two members of a link.
class Line:
	var link: PortLinks.Link
	var from: PortFighter          # where it begins
	var to: PortFighter            # where it ends
	var mark: PortMark             # null in checks
	var left := FADES              # rounds it is still seen once the link is over

var all: Array[Line] = []          # those that are seen
var _drawn := {}                   # link -> members that have their lines
var _links: PortLinks              # of the fight
var _data := ""                    # folder of the converted data
var _mods: Mods                    # may replace pictures
var _show := false                 # false: nothing is drawn


## links: those of the fight; show_figures: false in checks.
static func open(data: String, mods: Mods, links: PortLinks, show_figures: bool) -> PortLinkLines:
	var s := PortLinkLines.new()
	s._data = data
	s._mods = mods
	s._links = links
	s._show = show_figures
	return s


## Whom the member at a place is joined to; four: all places are taken.
static func neighbours(number: int, place: int, four: bool) -> Array:
	match number:
		PortLinks.GUARD:
			return [0]
		PortLinks.LINE:
			return [2 if place == 3 else 0]
		PortLinks.WIDE, PortLinks.WAVE:
			return [place - 1]
		PortLinks.ATTACK, PortLinks.KAMIKAZE, PortLinks.ARROW:
			return [3 if four and place < 3 else 0]
	if place == 3:                                       # Box, Circle and Square: a ring
		return [1, 2] if four else [0]
	return [0, 2] if place == 1 and not four else [0]


## One round: new lines of those who have landed, the end of those whose link is over.
func step() -> void:
	for l in _links.all:
		var had: Array = _drawn.get_or_add(l, [])
		var four := l.members.count(null) == 0
		for place in range(1, 4):
			var m: PortFighter = l.members[place]
			if m and not m in had and not l.leaps.has(m):
				had.append(m)
				for other: int in neighbours(l.number, place, four):
					if l.members[other]:
						_draw(l, m, l.members[other])
	for l: PortLinks.Link in _drawn.keys():
		if not l in _links.all:
			_drawn.erase(l)
	for line in all.duplicate() as Array[Line]:
		if not line.link in _links.all or not line.from in line.link.members or not line.to in line.link.members:
			line.left -= 1
		if line.left <= 0:
			all.erase(line)
			if line.mark:
				line.mark.queue_free()
		elif line.mark:
			_lay(line)
			line.mark.clear = line.left / FADES
			line.mark.step(true)


## A new line between two of them.
func _draw(l: PortLinks.Link, from: PortFighter, to: PortFighter) -> void:
	var line := Line.new()
	line.link = l
	line.from = from
	line.to = to
	if _show:
		line.mark = PortMark.open(_data, _mods, FIGURE)
		if line.mark:
			line.mark.tone = OURS if from.side == 0 else THEIRS
			line.mark.play(1)
			line.mark.visible = false
			add_child(line.mark)
			_lay(line)
	all.append(line)


## From one to the other at the height of what lies under the other, as long as the way between them.
func _lay(line: Line) -> void:
	var a := line.from.at
	var b := line.to.at
	if line.to.ground:
		line.to.ground.under(b)
		if line.to.ground._open():
			a.y = PortTread.height(line.to.ground)
	line.mark.at = a
	line.mark.heading = atan2(b.x - a.x, b.z - a.z)
	line.mark.large = Vector3(1, 1, Vector2(b.x - a.x, b.z - a.z).length())


## So far (0 to 1) between the last two rounds. eye: how the camera is turned.
func show_between(u: float, eye: Basis) -> void:
	for line in all:
		if line.mark:
			line.mark.visible = true
			line.mark.show_between(u, eye)
