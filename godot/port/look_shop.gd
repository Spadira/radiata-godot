class_name PortLookShop
extends PortLook
## Buying and selling over the room (ShopList_WriteLine, ShopValues_Write, ShopPlaces_Write).

const LISTS := {PortGoods.BUY: 0x46, PortGoods.SELL: 0x6a}      # how the list is built (ShopList_Build)
const LIST_COMES := 0x48  # both slide in
const ROLLS := {PortGoods.BUY: [0x4e, 0x50, 0x4c], PortGoods.SELL: [0x4e, 0x50, 0x6c]}      # lines move for one more below, above; stand again
const SIGN := [0x18c, 0x190]       # R1 beside the box with the words: built, swings (Shop_CursorPictures)
const SIGN_AT := Vector2(270, 145) # its place (ShopMarker_Update)
const MORE := 0x0f                 # noises of the running amount
const LESS := 0x11

var _list: Thing  # the goods
var _sign: Thing                   # R1; null while a question is open or the big picture
var _text: Thing  # explanation
var _places: Thing  # places taken in the bag
var _money: Thing  # purse
var _shown := -1                   # the amount in it: it runs after the real one
var _beat := 0                     # rounds, for the pace of that
var _sum: Thing  # price and rest, null = away
var _values: Thing  # what a weapon or clothes would change


## Its pictures lie in the pack of the windows.
func _own() -> String:
	return "screens"


## The page as what it is.
func _p() -> PortShopPage:
	return page as PortShopPage


## List, explanation, bag and purse.
func _build() -> void:
	_list = put(LISTS[_p().how], LIST_COMES)
	_places = put(0x136)
	_money = put(0x82)


## The amount runs to what is there now: every second round by the smallest power of ten that is not below a tenth of
## what is left, with a noise for more and one for less (MoneyBox_Write). Cross shows all of it at once; when it stands, the shop goes on (Shop_Update).
func step() -> void:
	super()
	_beat += 1
	var purse := _purse()
	if _shown == purse and _p().waits:
		_p().go_on()
	if _shown == purse or _beat % 2:
		return
	var by := 1
	while by < absi(purse - _shown) / 10:
		by *= 10
	page.noise(MORE if purse > _shown else LESS)
	_shown = mini(_shown + by, purse) if purse > _shown else maxi(_shown - by, purse)
	count(_money, 3, _shown, 8)
	queue_redraw()


## What the one who trades has.
func _purse() -> int:
	return PortGoods.money(_p().field.state, data, _p()._customer())


## Cross while the amount is running: it stands there at once (MoneyBox_Step).
func hurry() -> void:
	_shown = _purse()
	count(_money, 3, _shown, 8)
	queue_redraw()


## Eight lines: name, price, how many one has; signs for worn and known. While he asks how many, the sum and what is left.
func _paint() -> void:
	var p := _p()
	var buys := p.how == PortGoods.BUY
	say(_list.part(0x43), PortShopPage.told(data, 58 if buys else 61, "Name"))
	say(_list.part(0x44), PortShopPage.told(data, 59, "Rate"))
	say(_list.part(0x45), PortShopPage.told(data, 60, "Own"))
	var now := rolled(_list, p.list, ROLLS[p.how])
	for i in 9:
		var k := now[i]
		var l: Dictionary = p._lines[k] if k >= 0 else {}
		var tone := BLACK if l and p.list.texts[k][2] else DARK
		say(_list.part(0xc + i), PortBag.thing(data, l.thing).name if l else "", tone)
		thing_icon(_list.part(3 + i), l.thing if l else 0)
		count(_list, 0x1e + i, l.price if l else -1, 8, tone)
		count(_list, 0x27 + i, (l.own if buys else l.many) if l else -1, 2, tone)
		_list.part(0x30 + i).show(not l.is_empty() and l.worn)
		_list.part(0x39 + i).show(not l.is_empty() and l.known)
		if i < 8 and p.list.first + i < p._lines.size():
			spots[p.list.first + i] = [_list, 0x15 + i]
	scroll(_list, 2, 0xc, 0x13, p.list.at, p._lines.size())
	_boxes(p)
	var purse := _purse()
	if _shown < 0:
		_shown = purse
	pair(_places, 4, PortBag.places(p.field.state, data, p.field.state.leads), PortBag.PLACES, 3)
	count(_money, 3, _shown, 8)
	var many := p.above as PortHowMany
	var asked := many != null                            # also while "Continue?" lies over it (ShopList_CheckNumber)
	if asked and not _sum:
		_sum = put(0x96)
	elif not asked and _sum:
		away(_sum, 0x9a)
		_sum = null
	if _sum:
		if many:
			p.sum_of = p._lines[p.list.at].price * many.now
		say(_sum.part(5), PortShopPage.told(data, 21, "Total"))
		say(_sum.part(8), PortShopPage.told(data, 22, "Total"))
		count(_sum, 3, p.sum_of, 8)
		count(_sum, 6, purse - p.sum_of if buys else mini(purse + p.sum_of, PortRecords.MOST_MONEY), 8)
	_compare(p)


## One of two boxes beside the list, words or values, and the sign of the button that changes them, which goes while anything lies over the list (Shop_SwapBox, Shop_SetMarker).
func _boxes(p: PortShopPage) -> void:
	if p.shows_values and not _values:
		away(_text, 0x56)
		_text = null
		_values = put(0x8c)
	elif not p.shows_values and not _text:
		away(_values, 0x90)
		_values = null
		_text = put(0x52)
	if _text:
		say(_text.part(3), _told(), 0, 0, LINE)
	if not p.above and not p.waits and not _sign and _two_boxes():
		_sign = put(SIGN[0], SIGN[1])
		_sign.at = SIGN_AT
		_sign.side = (_text if _text else _values).side      # it stands on the box, so it moves out with it in a broad picture
		signs[_sign] = [2, "R1"]
	elif p.above and _sign:
		signs.erase(_sign)
		leave(_sign)
		_sign = null


## What the box with the words says: about the thing under the cursor.
func _told() -> String:
	var p := _p()
	return PortPage.said(data, "things", p._lines[p.list.at].thing) if p._lines else ""


## Can R1 change the box?
func _two_boxes() -> bool:
	return true


## The values of who trades (ShopValues_Write). With a weapon or clothes under the cursor attack or defence is what it would be with them: better is dark red, worse dark blue.
## Any other thing counts as "on trial", too, and is neither weapon nor clothes: attack and defence then stand there without what is worn (Items_WornValue), as in the original.
func _compare(p: PortShopPage) -> void:
	if not _values:
		return
	var n: int = p._lines[p.list.at].thing if p._lines else 0
	var kind := int(PortBag.thing(data, n).get("kind", 0)) if n else 0
	var state := p.field.state
	var who := p._customer()
	var v := PortMenu.values_of(state, data, who)
	if not v.record:
		return
	var old := [v.attack, PortShopPage.worn_defence(v)]
	var hp := int(v.record["hp"])
	for i in 4:
		say(_values.part(5 + i), PortShopPage.told(data, 17 + i))
	_values.part(4).share(hp, v.most_hp())
	pair(_values, 9, hp, v.most_hp(), 4)
	count(_values, 0xc, v.with_bonus("eva"), 3)
	count(_values, 0xe, v.with_bonus("luk"), 3)
	var now := old
	if kind in [1, 2]:
		PortShopPage.compared(p.field, v, who, n)        # leaves the new values behind
		now = [v.attack if kind == 1 else old[0], PortShopPage.worn_defence(v) if kind == 2 else old[1]]
	elif n:
		now = [clampi(int(v.record["atk"]) + int(v.record["atk_bonus"]), 0, 999), clampi(int(v.record["def"]) + int(v.record["def_bonus"]), 0, 999)]
	for i in 2:
		count(_values, 0xa + i, now[i], 3, 0 if not kind in [1, 2] or now[i] == old[i] else BETTER if now[i] > old[i] else WORSE)


## The list looks at no button while it moves (ShopList_Button, which asks it only for cross).
func _waits_with(what: String) -> bool:
	return what == "yes"
