class_name PortAbilityPage
extends PortPage
## The leader's abilities, one of them in use (MenuAbilityList_Pressed, Ability_Choose).

var field: PortField
var who := 0                       # one of the party: his own or one the leader has learned (companion.gd)
var _all: Array = []  # numbers of the abilities, one for each line
var _about: Label  # what the ability does and how the values change with it


## The page for one of the party; without a person it is for the leader.
static func open(of: PortField, person := 0) -> PortAbilityPage:
	var p := PortAbilityPage.new()
	p.field = of
	p.who = person if person else of.state.leads
	return p


## Collects the abilities; the cursor begins at the first (MenuAbilityList_Build 003faef0). "E" and the level stand at the right end of a line.
func _ready() -> void:
	_all = PortCombo.abilities(field.state, field.data) if who == field.state.leads else PortCompanion.abilities(field.state, field.data, who)
	list = Rows.new(8, 420, 20)
	list.full_rolls = true
	_about = words("", 20)
	_about.custom_minimum_size = Vector2(380, 260)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(list))
	both.add_child(box(_about))
	ground(column([words(said(field.data, "captions", 34, "List of Skills"), 28, GOLD), both], 12))
	var now := int(PortRecords.of(field.state, field.data, who).get("ability", 0))
	list.fill(_all.map(func(n: int) -> Array: return [said(field.data, "abilities", n, "Skill %d" % n), "%sLV %d" % ["E   " if n == now else "", level_of(n)], true]), 0)
	_moved()


## Level of ability n of this person, 0 to 5 marks on the page.
func level_of(n: int) -> int:
	return PortCombo.level(field.state, n) if who == field.state.leads else PortCompanion.ability_level(field.state, field.data, who, n)


## Explains the line under the cursor and shows the five values as they are and as they would be with that ability (a copy of the numbers is tried on).
func _moved() -> void:
	if not _all:
		return
	var n: int = _all[list.at]
	var v := PortMenu.values_of(field.state, field.data, who)
	var before := {HP = v.most_hp(), STR = v.attack, DEF = PortShopPage.worn_defence(v), EVA = v.with_bonus("eva"), LCK = v.with_bonus("luk")}
	v.record["ability"] = n
	v.record["ability_level"] = level_of(n)
	PortMenu.try_on(v, field.data, field.state.worn_by(who), field.state.clock)
	var after := {HP = v.most_hp(), STR = v.attack, DEF = PortShopPage.worn_defence(v), EVA = v.with_bonus("eva"), LCK = v.with_bonus("luk")}
	var rows := PackedStringArray([PortBag.more(field.data).about.get(str(n), ""), ""])
	for k: String in before:
		rows.append("%s  %d%s" % [k, before[k], "  >  %d" % after[k] if after[k] != before[k] else ""])
	_about.text = "\n".join(rows)


## Puts ability of line n into use and closes the page with true.
func _chosen(n: int) -> void:
	if who == field.state.leads:
		PortCombo.choose(field.state, field.data, _all[n])
	else:
		PortCompanion.use_ability(field.state, field.data, who, _all[n])
	close(true)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookAbility.new()
