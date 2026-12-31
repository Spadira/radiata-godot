class_name PortForgePage
extends PortShopPage
## The smith's page, in the window of his shop: one line for each companion with a weapon (player_forge.cpp of the playtest). The answer when it is left is that of a shop.

var _people: Array = []  # one for each line
var fresh := 0                     # whose weapon has just been raised
var _hammer := AudioStreamPlayer.new()  # plays the sound of the anvil


## smith: person who does it.
static func at_smith(of: PortField, smith: int) -> PortForgePage:
	var p := PortForgePage.new()
	p.field = of
	p.how = PortGoods.BUY
	p.seller = smith
	p.buyer = of.state.leads
	return p


## As a shop, with a hammer.
func _ready() -> void:
	_hammer.bus = PortSettings.bus("noises")
	add_child(_hammer)
	super()


## One line for each weapon; pale if it is finished or too dear.
func _fill() -> void:
	var state := field.state
	_people = PortForge.company(state, field.data)
	_lines = _people.map(func(who: int) -> Dictionary: return {thing = PortForge.weapon_of(state, field.data, who), price = PortForge.price(state, field.data, who), own = strength(who), many = 1, worn = false, known = false})
	list.fill(_people.map(func(who: int) -> Array:
		var cost := PortForge.price(state, field.data, who)
		return [line_of(who), "%d" % cost if cost else "", cost > 0 and PortGoods.money(state, field.data, buyer) >= cost]))
	_moved()


## Name, weapon and steps, "MAX" at the end.
func line_of(who: int) -> String:
	var n := PortForge.step(field.state, who)
	return "%s: %s%s%s" % [PortMenu.name_of(field.data, who), PortBag.thing(field.data, PortForge.weapon_of(field.state, field.data, who)).get("name", ""), "+%d" % n if n else "", " MAX" if n >= PortForge.most(field.data, who) else ""]


## Of his weapon with the steps done.
func strength(who: int) -> int:
	return int(PortBag.thing(field.data, PortForge.weapon_of(field.state, field.data, who))["weapon"]["strength"]) + PortForge.WORTH * PortForge.step(field.state, who)


## What the next step would bring, or has brought just now.
func told_of(who: int) -> String:
	var n := PortForge.step(field.state, who)
	var top := PortForge.most(field.data, who)
	var weapon := strength(who)
	var bare := PortMenu.values_of(field.state, field.data, who).with_bonus("atk")
	var next := " > %d" if n < top else ""
	var rows := PackedStringArray(["Forged to +%d!" % n if fresh == who else "Next: +%d" % (n + 1) if n < top else "Fully upgraded: +%d" % n])
	rows.append("Weapon: %d%s" % [weapon, next % (weapon + PortForge.WORTH) if next else ""])
	rows.append("Strength: %d%s" % [bare + weapon, next % (bare + weapon + PortForge.WORTH) if next else ""])
	rows.append("Upgrades: %d of %d" % [n, top])
	return "\n".join(rows)


## Explains the line under the cursor.
func _moved() -> void:
	_about.text = told_of(_people[list.at]) if _people else ""
	_values.text = ""
	_purse.text = "%d dagols" % PortGoods.money(field.state, field.data, buyer)
	if picture:
		picture.touched = true


## Pale lines answer with the reason. What was said about a weapon just raised goes with the cursor.
func act(what: String) -> void:
	if what == "yes" and not above and _people and not list.texts[list.at][2]:
		var done := PortForge.price(field.state, field.data, _people[list.at]) == 0
		noise(REFUSE)
		over(PortNote.open("This weapon is fully upgraded." if done else told(field.data, PortGoods.NO_MONEY, "Not enough money."), true))
		return
	var before := list.at
	super(what)
	if list.at != before and fresh:
		fresh = 0
		_moved()


## There is only one box beside this list.
func _turned(_by: int) -> bool:
	return true


## Asks once more, then pays, raises and strikes.
func _chosen(n: int) -> void:
	var who: int = _people[n]
	sum_of = PortForge.price(field.state, field.data, who)
	over(PortQuestion.ask(told(field.data, 3, "Continue?"), [told(field.data, 4, "Yes"), told(field.data, 5, "No")], 0, "shop", true), func(sure: int) -> void:
		sum_of = 0
		if sure == 0 and PortForge.work(field.state, field.data, who):
			_traded = true
			fresh = who
			var now := PortForge.step(field.state, who)
			_hammer.stream = PortForge.hammer(now, now >= PortForge.most(field.data, who))
			_hammer.volume_linear = PortSound.middle()
			_hammer.play()
			_fill())


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookForge.new()
