class_name PortLookMany
extends PortLook
## The label with a number beside the line of the list (HowMany_Write).

## Movements of the label for each pack: when the number goes up or down, and when the step becomes one or ten (methods 38 to 41 of MenuHowMany and ShopHowMany).
const TURNS := {menu = {up = 0x176, down = 0x178, one = 0x17a, ten = 0x17c}, screens = {up = 0x76, down = 0x78, ten = 0x7a, one = 0x7c}}

var _label: Thing  # moving picture
var _step := 0                     # what the hand stood at last: 1 or 10


## The pack: "menu" or "screens" for the shop.
func _own() -> String:
	return (page as PortHowMany).style


## The label; in the menu "Use" and "Discard" stay beside the list.
func _build() -> void:
	if _own() == "menu":
		use_or_not()
	_label = put(0x172, 0x172) if _own() == "menu" else put(0x6e)


## The number, at the height of its line; the arrows blink when it changes and go to the digit that up and down change.
func _paint() -> void:
	var p := page as PortHowMany
	_label.at.y = p.beside
	count(_label, 3, p.now, 2)
	if p.turned:
		play(_label, TURNS[_own()][p.turned])
		p.turned = ""


## The hand is there until "sure?" is asked; there is no list here (HowMany_Enter).
func _point() -> void:
	var p := page as PortHowMany
	hand.pieces_shown = not p.above
	bar.pieces_shown = false
	var from := _comes_from()
	if from != Vector2.INF or p.by != _step:
		_set_out(from if from != Vector2.INF else hand.at if _step else Vector2.INF)
	_step = p.by
	_carry()


## Up and down do not count while the label slides in or turns (HowMany_Button).
func slides(what: String) -> bool:
	return what in ["up", "down"] and (_label.moves() or (page as PortHowMany).turned != "")


## The hand at part 4 for the ones, 5 for the tens. It comes in with the label.
func _carry() -> void:
	var p := page as PortHowMany
	_travel(_label.at + _label.part(4 if p.by == 1 else 5).at + Vector2(outwards(_label.side), -4))
