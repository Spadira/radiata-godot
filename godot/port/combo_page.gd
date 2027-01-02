class_name PortComboPage
extends PortPage
## Attacks put together into the leader's combo (MenuMovesList_Pressed). Each choice is the next of the five; "End" keeps them, going back takes the last one out,
## and with none left the old combo stays.

const END := 10  # the line below the ten attacks

static var _called_data := ""
static var _called := {}  # data/battle/attack_names.json, read once

var field: PortField
var _weapon := {}  # what he has in his hands
var _sort := 0  # its kind, 1 to 4
var _taken: Array = []  # attacks chosen so far
var _combo: Label  # shows the five places
var _about: Label  # explains the attack


## For the leader, with the weapon he has now.
static func open(of: PortField) -> PortComboPage:
	var p := PortComboPage.new()
	p.field = of
	p._weapon = PortCombo.weapon(of.state, of.data)
	p._sort = PortCombo.sort_of(p._weapon)
	return p


## Name and explanation of an attack with this kind of weapon.
static func called(data: String, sort: int, attack: int) -> Array:
	if _called_data != data or not _called:
		_called_data = data
		var path := data.path_join("battle/attack_names.json")
		_called = PortKnown.take(path) if FileAccess.file_exists(path) else {none = {}}
	var names: Array = _called.get("1", {}).get("0_%d" % sort, [])      # name and explanation in turn
	return [str(names[2 * attack]), str(names[2 * attack + 1])] if attack >= 0 and 2 * attack + 1 < names.size() else ["Attack %d" % (attack + 1), ""]


## List of the attacks at the left, the five places and the explanation at the right.
func _ready() -> void:
	list = Rows.new(PortCombo.ATTACKS + 1, 420, 20)
	list.has_pages = false
	_combo = words("", 20)
	_combo.custom_minimum_size = Vector2(340, 190)
	_about = words("", 18, GREY)
	_about.custom_minimum_size = Vector2(340, 130)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(list))
	both.add_child(box(column([words(said(field.data, "captions", 17, "Attacks"), 22, GOLD), _combo, _about])))
	ground(column([words(said(field.data, "captions", 16, "Combo Settings"), 28, GOLD), both], 12))
	_fill()


## Lines anew after each choice: attacks not learned yet show as many question marks as their names have letters, 20 at most (PartText_QuestionMarks), what no longer fits is pale.
## After a choice the cursor jumps to "End" when five are set or no points are left (MenuMovesList_Pressed).
## Places not chosen yet show the old combo in brackets.
func _fill(chosen := true) -> void:
	var rows := []
	for n in PortCombo.ATTACKS:
		var known := PortCombo.knows(field.state, field.data, _sort, n)
		var name_of: String = called(field.data, _sort, n)[0]
		rows.append([name_of if known else "?".repeat(mini(name_of.length(), 20)), str(PortCombo.cost(field.data, _sort, n)) if known else "", PortCombo.fits(field.state, field.data, _weapon, _taken, n)])
	rows.append([said(field.data, "captions", 40, "End"), "", not _taken.is_empty()])
	var left := PortCombo.room(_weapon) - PortCombo.sum(field.data, _sort, _taken)
	list.fill(rows, END if chosen and _taken and (left == 0 or _taken.size() == PortCombo.MOST) else -1)
	var old := field.state.combo(_sort)
	var lines := PackedStringArray(["%d / %d" % [PortCombo.sum(field.data, _sort, _taken), PortCombo.room(_weapon)]])
	for i in PortCombo.MOST:
		var n: int = _taken[i] if i < _taken.size() else old[i] if i < old.size() else -1
		lines.append("%d  %s" % [i + 1, "" if n < 0 else called(field.data, _sort, n)[0] if i < _taken.size() else "(%s)" % called(field.data, _sort, n)[0]])
	_combo.text = "\n".join(lines)
	_moved()


## Explanation, practice so far and the practice at which the next attack opens.
func _moved() -> void:
	var next := 0
	for n in PortCombo.ATTACKS:
		if not next and not PortCombo.knows(field.state, field.data, _sort, n):
			next = PortCombo.needs(field.data, _sort, n)
	var known := list.at < END and PortCombo.knows(field.state, field.data, _sort, list.at)
	_about.text = (called(field.data, _sort, list.at)[1] if known else "") + "\n\nPractice %d%s" % [PortCombo.practice(field.state, _sort), ", next attack at %d" % next if next else ""]


## Adds attack n, or keeps the combo and closes with true.
func _chosen(n: int) -> void:
	if n == END:
		PortCombo.store(field.state, _sort, _taken)
		close(true)
		return
	_taken.append(n)
	_fill()


## An attack he may not take: with all points spent the cursor goes to "End" again, as after a choice (MenuMovesList_Pressed). A weapon without points counts too.
func _refused(_n: int) -> void:
	if PortCombo.room(_weapon) == PortCombo.sum(field.data, _sort, _taken) or _taken.size() == PortCombo.MOST:
		list.at = END
		list.draw_up()


## Takes the last attack out again; without any it closes with false and the old combo stays.
func _left() -> void:
	if not _taken:
		close(false)
		return
	_taken.pop_back()
	_fill(false)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookCombo.new()
