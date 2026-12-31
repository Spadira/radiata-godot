class_name PortCompanionPage
extends PortPage
## Attacks, or healing and support, of a companion put into their places, in the manner of Jack's combo page (player_moves.cpp of the playtest). Each choice is the next place; "Default" is as the game has it,
## "End" keeps them, going back takes the last one out. Spells he learns later stand there pale, with their level.

var field: PortField
var who := 0
var what := "circle"               # or "select"
var taken: Array = []  # numbers chosen so far
var old: Array = []  # what is in use now
var most := PortCompanion.MOST  # places there are
var limit := 0  # CP the weapon carries
var numbers: Array = []            # what each line stands for; END and USUAL below them, LATER = not learned yet
var _later := {}                   # line -> what it says
var _combo: Label  # shows the places
var _about: Label  # explains the line

const END := -10  # line that keeps the choice
const USUAL := -11  # line that goes back to the game's own
const LATER := -12  # a spell that comes with a later level


## which: "circle" for attacks, "select" for healing and support.
static func open(of: PortField, person: int, which: String) -> PortCompanionPage:
	var p := PortCompanionPage.new()
	p.field = of
	p.who = person
	p.what = which
	p.most = PortCompanion.MOST if which == "circle" else PortCompanion.HELPS
	return p


## List at the left; places and explanation at the right.
func _ready() -> void:
	limit = PortCompanion.limit(field.state, field.data, who)
	old = PortCompanion.combo(field.state, field.data, who) if what == "circle" else PortCompanion.support(field.state, field.data, who)
	list = Rows.new(11, 420, 20)
	_combo = words("", 20)
	_combo.custom_minimum_size = Vector2(340, 190)
	_about = words("", 18, GREY)
	_about.custom_minimum_size = Vector2(340, 130)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(list))
	both.add_child(box(column([_combo, _about])))
	ground(column([words(title(), 28, GOLD), both], 12))
	_fill()


## Caption of the page.
func title() -> String:
	return said(field.data, "captions", 16, "Combo Settings") if what == "circle" else "Support"


## CP of n; healing and support cost none.
func price(n: int) -> int:
	return PortCompanion.cost(field.state, field.data, who, n) if what == "circle" else 0


## CP of all of these.
func sum(all: Array) -> int:
	return all.reduce(func(s: int, n: int) -> int: return s + price(n), 0)


## Name of n; what heals has its percent behind it.
func name_of(n: int) -> String:
	var name_: String = PortCompanion.called(field.state, field.data, who, n)[0]
	if what == "select":
		for h: Dictionary in PortCompanion.helps(field.state, field.data, who):
			if h.n == n and h.effect == PortCompanion.HEALS and h.value > 0:
				name_ += " %d%%" % h.value
	return name_


## Numbers of everything he can choose from.
func _all() -> Array:
	return PortCompanion.attacks(field.state, field.data, who).map(func(a: Array) -> int: return a[0]) if what == "circle" else PortCompanion.helps(field.state, field.data, who).map(func(h: Dictionary) -> int: return h.n)


## Lines anew after each choice; what no longer fits is pale. When all places are taken the cursor jumps to "End".
func _fill() -> void:
	var rows := []
	numbers = _all()
	for n: int in numbers:
		rows.append([name_of(n), str(price(n)) if what == "circle" else "", taken.size() < most and (what != "circle" or sum(taken) + price(n) <= limit)])
	_later.clear()
	var level := PortCompanion.level_of(field.state, field.data, who)
	for s: Dictionary in PortSpellList.of(who) if PortExtras.spells else []:
		if s.level > level and (what == "circle" and not s.heals or what == "select" and (s.heals or s.shield)):
			_later[rows.size()] = "Learned at level %d.\n%s" % [s.level, PortCompanion.about(s)]
			numbers.append(LATER)
			rows.append(["%s Lv.%d" % [PortSpellList.called(field.data, s), s.rank], "LV %d" % s.level, false])
	rows.append(["Default", "", PortCompanion.is_chosen(field.state, who, what)])
	var end := rows.size()
	rows.append([said(field.data, "captions", 40, "End"), "", not taken.is_empty()])
	numbers.append_array([USUAL, END])
	list.fill(rows, end if taken and taken.size() == most else -1)
	var lines := PackedStringArray(["%d / %d CP" % [sum(taken if taken else old), limit] if what == "circle" else ""])
	for i in most:
		var n: int = taken[i] if i < taken.size() else old[i] if not taken and i < old.size() else -1
		lines.append("%d  %s" % [i + 1, "" if n < 0 else name_of(n)])
	_combo.text = "\n".join(lines)
	_moved()


## The explanation follows the cursor.
func _moved() -> void:
	var n: int = numbers[list.at]
	_about.text = _later.get(list.at, "") if n == LATER else "Resets to default." if n == USUAL else "" if n == END else PortCompanion.called(field.state, field.data, who, n)[1]
	if picture:
		picture.touched = true


## Adds the line, or keeps the choice (END) or the usual (USUAL) and closes with true.
func _chosen(i: int) -> void:
	match numbers[i]:
		END, USUAL:
			PortCompanion.choose(field.state, who, what, taken if numbers[i] == END else [])
			close(true)
		_:
			taken.append(numbers[i])
			_fill()


## Takes the last one out again; without any it closes with false and nothing changes.
func _left() -> void:
	if not taken:
		close(false)
		return
	taken.pop_back()
	_fill()


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookCompanion.new()
