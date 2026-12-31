class_name PortNote
extends PortPage
## A short notice over a page, such as "Not enough money": a strip without answers (BoxNote_Build). In the shop only the button for yes takes it away, elsewhere any button (ShopList_Button, BoxPage_Step).

var text := ""  # what it says
var style := "box"  # which strip (look_note.gd)
var only_yes := false  # no other button closes it


## told: the words, just_yes: true in the shop.
static func open(told: String, just_yes := false) -> PortNote:
	var p := PortNote.new()
	p.text = told
	p.only_yes = just_yes
	p.small = true
	p.ground(box(words(told, 22), 0.97), 0.45)
	return p


## It goes without a noise; only the one about things that must be taken has one (GotSwap_PressedNew). That one and the one over the persons (MenuCard_Pressed) hear only cross and circle.
func act(what: String) -> void:
	if again:                                            # held since before
		return
	if style in ["swap", "whom"] and not what in ["yes", "no"]:
		return
	if what == "yes" or not only_yes:
		if style == "swap":
			noise(CHOOSE)
		close(null)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookNote.new()
