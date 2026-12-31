class_name PortLookForge
extends PortLookShop
## The smith's list in the window of the shop: whose weapon, what the next step costs, how strong it is, and what it would become.

const ROOM := 230.0                # columns for a name


## Name of the weapon with its step, price and strength in the columns of a shop; while he asks for a yes, the money before and after.
func _paint() -> void:
	var p := page as PortForgePage
	say(_list.part(0x43), PortShopPage.told(data, 58, "Name"))
	say(_list.part(0x44), PortShopPage.told(data, 59, "Rate"))
	say(_list.part(0x45), caption(0, "STR"))
	var now := rolled(_list, p.list, ROLLS[PortGoods.BUY])
	for i in 9:
		var k := now[i]
		var l: Dictionary = p._lines[k] if k >= 0 else {}
		var tone := 0 if l and p.list.texts[k][2] else DARK
		var name_ := _list.part(0xc + i)
		say(name_, p.list.texts[k][0] if l else "", tone)
		if not name_.has_meta("wide"):
			name_.set_meta("wide", name_.scale.x)
		name_.scale.x = name_.get_meta("wide")
		var long := wide(name_.text, name_.scale.x)
		if long > ROOM:                                  # a long name gives way
			name_.scale.x *= ROOM / long
		thing_icon(_list.part(3 + i), l.thing if l else 0)
		count(_list, 0x1e + i, l.price if l and l.price else -1, 8, tone)
		count(_list, 0x27 + i, l.own if l else -1, 3, tone)
		_list.part(0x30 + i).show(false)
		_list.part(0x39 + i).show(false)
		if i < 8 and p.list.first + i < p._lines.size():
			spots[p.list.first + i] = [_list, 0x15 + i]
	scroll(_list, 2, 0xc, 0x13, p.list.at, p._lines.size())
	_boxes(p)
	pair(_places, 4, PortBag.places(p.field.state, data, p.field.state.leads), PortBag.PLACES, 3)
	var purse := PortGoods.money(p.field.state, data, p.buyer)
	if _shown < 0:                                       # what is there when the page opens stands at once; only a payment runs
		_shown = purse
	count(_money, 3, _shown, 8)
	if p.above and p.sum_of > 0 and not _sum:
		_sum = put(0x96)
	elif not (p.above and p.sum_of > 0) and _sum:
		away(_sum, 0x9a)
		_sum = null
	if _sum:
		say(_sum.part(5), PortShopPage.told(data, 21, "Total"))
		say(_sum.part(8), PortShopPage.told(data, 22, "Total"))
		count(_sum, 3, p.sum_of, 8)
		count(_sum, 6, purse - p.sum_of, 8)


## What the next step of the smith would bring.
func _told() -> String:
	return (page as PortForgePage)._about.text


## The smith's page has only the words.
func _two_boxes() -> bool:
	return false
