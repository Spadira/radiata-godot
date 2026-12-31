class_name PortLookNote
extends PortLook
## The strip of a short notice, its words in the middle (BoxNote_Write).

const STRIPS := {box = [0x15e, 0x160], swap = [0x1d4, 0x1d6], whom = [0x2f6, 0x2f8]}      # built, comes; "swap" for what must be taken (GotSwap_WriteRefusal), "whom" over the persons (MenuItemAll_Build)


## Its picture lies in the pack of the windows, the one over the persons in that of the menu.
func _own() -> String:
	return "menu" if (page as PortNote).style == "whom" else "screens"


## Strip and words.
func _build() -> void:
	var strip: Array = STRIPS[(page as PortNote).style]
	say(put(strip[0], strip[1]).part(3), (page as PortNote).text, 0, 1, LINE)
