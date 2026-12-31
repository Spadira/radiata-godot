class_name PortVoltyPage
extends PortPage
## Volty Blow and Volty Blast of one of the party (MenuVolty_Pressed, MenuStatusVolty_Write): the leader has both, the second as question marks until it is learned; everybody else one.

const FIRST := 11                  # among his attacks
const SECOND := 10  # the volty attack of the leader's kind, and the only one others have

var field: PortField
var who := 1  # whose
var _about := words("", 20)  # explains it


## whose: person.
static func open(of: PortField, whose: int) -> PortVoltyPage:
	var p := PortVoltyPage.new()
	p.field = of
	p.who = whose
	return p


## Name and explanation of an attack of this one.
static func called(of: PortField, whose: int, attack: int) -> Array:
	if whose == 1:
		return PortComboPage.called(of.data, _sort(of), attack)
	PortComboPage.called(of.data, 1, 0)                  # reads the names
	for names: Array in (PortComboPage._called.get(str(whose), {}) as Dictionary).values():
		if 2 * attack + 1 < names.size() and names[2 * attack]:
			return [str(names[2 * attack]), str(names[2 * attack + 1])]
	return ["", ""]


## Kind of weapon the leader holds.
static func _sort(of: PortField) -> int:
	return PortCombo.sort_of(PortCombo.weapon(of.state, of.data))


## Is there anything to show for this person?
static func has(of: PortField, whose: int) -> bool:
	return called(of, whose, SECOND)[0] != "" and (whose != 1 or _sort(of) in range(1, 5))


## The second one of the leader with this kind of weapon.
static func learned(of: PortField) -> bool:
	return of.state.flags[PortVolty.LEARNED + _sort(of)] != 0


## One line, or two for the leader; one not learned shows question marks.
func _ready() -> void:
	var rows := []
	if who == field.state.leads:
		var second: String = called(field, who, SECOND)[0]
		rows = [[called(field, who, FIRST)[0], "", true], [second if learned(field) else "?".repeat(second.length()), "", true]]
	else:
		rows = [[called(field, who, SECOND)[0], "", true]]
	list = Rows.new(rows.size(), 420, 20)
	list.has_pages = false
	list.fill(rows)
	list.ring = false                                    # each of the two has only the other beside it (MenuVolty_FillMenu)
	ground(column([words(said(field.data, "captions", 18, "Volty Attacks"), 28, GOLD), box(list), _about], 12))
	_moved()


## Unknown: as many question marks as there are letters, twenty at most (MenuMoveNote_Set).
func _moved() -> void:
	var one := who == field.state.leads and list.at == 0
	var text: String = called(field, who, FIRST if one else SECOND)[1]
	_about.text = text if one or who != field.state.leads or learned(field) else "?".repeat(mini(text.length(), 20))


## Confirm does nothing and makes no noise: they can only be read here (MenuVolty_Pressed).
func act(what: String) -> void:
	if above or what != "yes":
		super(what)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookVolty.new()
