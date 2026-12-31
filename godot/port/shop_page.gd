class_name PortShopPage
extends PortPage
## Buying and selling (window 7, kinds 8 and 9). The rules are in goods.gd. The answer when it is left: 1 = something changed hands, 2 = nothing.

const OTHER := 0x0f  # noise of R1
const NAMES := {atk = 17, def = 18, eva = 19, luk = 20}      # texts of the shop

var field: PortField
var how := PortGoods.BUY  # PortGoods.BUY or SELL
var seller := 0  # person whose things are for sale
var buyer := 0  # who gets them
var only := 0  # a kind of thing, 0 = all
var _lines: Array = []  # what PortGoods.lines gives
var shows_values := false          # beside the list stand the values of the buyer instead of the words about the thing (R1, Shop_SwapBox)
var _traded := false  # something has changed hands
var waits := false                 # the money runs after a trade
var _to_wear := 0                  # what was bought last, if it can be put on
var sum_of := 0                    # what is being bought or sold just now comes to
var _about: Label  # explains the thing
var _values: Label  # what it would change
var _purse: Label  # money and places


## kind: BUY or SELL, from: who sells, to: who buys, just: only things of this kind.
static func open(of: PortField, kind: int, from: int, to: int, just := 0) -> PortShopPage:
	var p := PortShopPage.new()
	p.field = of
	p.how = kind
	p.seller = from
	p.buyer = to
	p.only = just
	return p


## Line n of the shop's words, or the plain ones.
static func told(data: String, n: int, plain := "") -> String:
	var all: Array = PortBag.more(data).shop
	return all[n] if n < all.size() and all[n] else plain


## List at the left; explanation, values and money at the right.
func _ready() -> void:
	list = Rows.new(8, 560, 20)
	_about = words("", 18)
	_about.custom_minimum_size = Vector2(360, 110)
	_values = words("", 20)
	_values.custom_minimum_size.y = 150
	_purse = words("", 20, GOLD)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(box(list))
	both.add_child(box(column([_about, _values, _purse])))
	ground(column([words("%s - %s" % ["Buy" if how == PortGoods.BUY else "Sell", PortMenu.name_of(field.data, seller if how == PortGoods.BUY else buyer)], 28, GOLD), both,
			words(told(field.data, 59, "Rate") + ("    " + told(field.data, 60, "Own") if how == PortGoods.BUY else "    " + told(field.data, 61, "Inventory")) + "        E  worn        *  owned already", 16, GREY)], 12))
	_fill()


## Whose money and pockets are shown.
func _customer() -> int:
	return buyer if how == PortGoods.BUY else seller


## Lines anew after each trade. Pale: what is worn, and what cannot be bought now.
func _fill() -> void:
	_lines = PortGoods.lines(field.state, field.data, how, seller, buyer, only)
	list.fill(_lines.map(func(l: Dictionary) -> Array:
		var count: int = l.own if how == PortGoods.BUY else l.many
		var bright: bool = not l.worn and (how == PortGoods.SELL or PortGoods.refuses(field.state, field.data, buyer, l) == 0)
		return [("E  " if l.worn else "") + PortBag.thing(field.data, l.thing).name + ("  *" if l.known else ""), "%d    %2d" % [l.price, count], bright]))
	_moved()


## Explains the thing and shows what it would change for the buyer.
func _moved() -> void:
	_about.text = ""
	_values.text = ""
	var who := _customer()
	_purse.text = "%d dagols\n%s  %d / %d" % [PortGoods.money(field.state, field.data, who), told(field.data, 21, "Total"), PortBag.places(field.state, field.data, field.state.leads), PortBag.PLACES]
	if not _lines:
		return
	var n: int = _lines[list.at].thing
	_about.text = PortBag.more(field.data).said.get(str(n), said(field.data, "things", n))
	var v := PortMenu.values_of(field.state, field.data, who)
	if v.record:
		_values.text = compared(field, v, who, n)


## The values as they are, and what they would be with this thing on instead of the first one worn of its kind.
static func compared(of: PortField, v: PortFightValues, who: int, n: int) -> String:
	var read := func() -> Dictionary: return {atk = v.attack, def = worn_defence(v), eva = v.with_bonus("eva"), luk = v.with_bonus("luk"), hp = v.most_hp()}
	var old: Dictionary = read.call()
	var kind := int(PortBag.thing(of.data, n).get("kind", 0))
	var now := old
	if kind in [1, 2, 3]:
		var worn := of.state.worn_by(who)
		var same := worn.filter(func(x: int) -> bool: return int(PortBag.thing(of.data, x).get("kind", 0)) == kind)
		if same and (kind != 3 or same.size() > 1):
			worn.erase(same[0])
		worn.append(n)
		PortMenu.try_on(v, of.data, worn, of.state.clock)
		now = read.call()
	var rows := PackedStringArray(["HP  %d / %d%s" % [int(v.record["hp"]), old.hp, "  >  %d" % now.hp if now.hp != old.hp else ""]])
	for k: String in NAMES:
		rows.append("%s  %d%s" % [told(of.data, NAMES[k], k), old[k], "  >  %d" % now[k] if now[k] != old[k] else ""])
	return "\n".join(rows)


## Defence as the menus show it: only the own number and the clothes (Status_Defence). In a fight evasion and luck count as well.
static func worn_defence(v: PortFightValues) -> int:
	return clampi(int(v.record["def"]) + int(v.record["def_bonus"]) + int(v.bonus.get("def", 0)) + (int(v.armour["worn"]["strength"]) if v.armour else 0), 0, 999)


## Lines that cannot be taken still answer, with the reason. While the money runs only cross counts: it ends that (MoneyBox_Step).
func act(what: String) -> void:
	if waits:
		if what == "yes":
			(picture as PortLookShop).hurry()
		return
	if what == "yes" and not above and how == PortGoods.BUY and _lines and not list.texts[list.at][2]:
		noise(REFUSE)
		over(PortNote.open(told(field.data, PortGoods.refuses(field.state, field.data, buyer, _lines[list.at]), "It cannot be bought."), true))
		return
	super(what)


## R1: the words about the thing or the values of who trades. L1 does nothing (ShopList_Button).
func _turned(by: int) -> bool:
	if by > 0 and _lines:
		shows_values = not shows_values
		noise(OTHER)
		if picture:
			picture.touched = true
	return true


## The thing of this line big.
func _square() -> bool:
	if not _lines:
		return false
	var n: int = _lines[list.at].thing
	over(PortBigPage.open(PortBag.thing(field.data, n).name, PortBag.more(field.data).said.get(str(n), said(field.data, "things", n)), PortMore.picture_of(field.data, n), 0, "screens").from("shop"))
	return true


## Asks how many, then "sure?"; "no" there goes back to the number (ShopHowMany_Update).
func _chosen(n: int) -> void:
	var line: Dictionary = _lines[n]
	var purse := PortGoods.money(field.state, field.data, _customer())
	sum_of = line.price
	var ask := PortHowMany.ask(PortBag.thing(field.data, line.thing).name, line.many, func(many: int) -> String:
		var sum: int = line.price * many
		return "%d dagols\n%d  >  %d" % [sum, purse, purse - sum if how == PortGoods.BUY else mini(purse + sum, PortRecords.MOST_MONEY)], "screens", line_height())
	ask.sure = func() -> PortQuestion: return PortQuestion.ask(told(field.data, 3, "Continue?"), [told(field.data, 4, "Yes"), told(field.data, 5, "No")], 0, "shop", true)
	over(ask, func(many: int) -> void:
		if many > 0:
			_trade(line, many))


## Does it. The shop goes on when the money has run to the new amount (Shop_Update).
func _trade(line: Dictionary, many: int) -> void:
	_to_wear = line.thing if PortGoods.trade(field.state, field.data, how, seller, buyer, line, many) else 0
	_traded = true
	waits = true
	if picture:
		picture.touched = true
	else:
		go_on()


## The money stands: asks whether bought clothes or weapons shall be put on, or back to the list, whose lines are written now (ShopList_Refresh).
func go_on() -> void:
	waits = false
	if not _to_wear:
		_fill()
	else:
		over(PortQuestion.ask(told(field.data, 63, "Equip?"), [told(field.data, 64, "Yes"), told(field.data, 65, "No")], 0, "wear", true), func(answer: int) -> void:
			if answer == 0:
				PortGoods.put_on(field.people.days, buyer, _to_wear)
			_fill())


## Tells the script whether anything changed hands.
func _left() -> void:
	close(1 if _traded else 2)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookShop.new()
