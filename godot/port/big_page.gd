class_name PortBigPage
extends PortPage
## One thing, link or command seen big, with the longer words about it; Square opens it from the lists, any button closes it (MenuItemPicture_Write, MenuCommandHelp_Write, MenuLinkHelp_Write).

const COMMANDS := 4                # the large picture all commands share

var called := ""  # its name
var told := ""  # the longer words
var shown := ""                    # file of the large picture
var formation := 0                 # or the small one of this link
var place := "menu"                # who opened it: "menu", "shop", "swap" or "box"; each has its own noises
var style := "menu"                # which of the two sheets: "menu" or "screens" (the shop's)


## name_of: caption, text: explanation, file: path of the large picture or "", link: number of a link whose line-up is shown instead, way: "menu" or "screens".
static func open(name_of: String, text: String, file := "", link := 0, way := "menu") -> PortBigPage:
	var p := PortBigPage.new()
	p.called = name_of
	p.told = text
	p.shown = file
	p.formation = link
	p.style = way
	p.small = true
	p.ground(box(column([words(name_of, 26, GOLD), words(text, 20)], 14), 0.97), 0.45)
	return p


## Any button newly pressed closes it, not one that is held since before. The noise is always that of choosing, but from a box there is none, from the shop none with a direction, and from the menu none with a direction or triangle
## (BoxList_Pressed, ShopList_Button, GotSwap_PressedNew, MenuItemList_Pressed).
func act(what: String) -> void:
	if again:
		return
	if place == "swap" or place != "box" and not what in PortPad.WAYS and not (place == "menu" and what == "triangle"):
		noise(CHOOSE)
	close(null)


## The same, with the place it is opened from.
func from(where: String) -> PortBigPage:
	place = where
	return self


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookBig.new()
