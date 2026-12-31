class_name PortLookSave
extends PortLook
## The places for saved games (SaveText_Write, SaveList_WriteLine): four of them seen at once.

const CHOSEN := 0x80dcbeb4  # colour of the place at the hand
const WAITS := 6                   # the corner that bobs while a message waits for a button: the one of the speeches (CommonPicture, SavePage_ShowMessage)
const FACES := [0x1a, 0x1f, 0x24, 0x29]      # from the right

var _text: Thing  # caption and what is asked
var _list: Thing  # the four places
var _corner: Thing  # null = no message waits


## It has a pack of its own.
func _own() -> String:
	return "save"


## Four places at once over the paper of the menu.
func _build() -> void:
	page.list.shown = 4
	page.list.draw_up()
	bare_ground()
	_text = put(0xa)
	_list = put(0x28)


## Number, room, time played, level and the faces of the party, for each place; saved games of the original are called so.
## Those have the name of the place he slept in last, as there, and so have ours when a bed or flag asked for them; made anywhere else, or by themselves, they tell the room.
func _paint() -> void:
	var p := page as PortSavePage
	if p.told and not _corner:
		_corner = put(WAITS, WAITS)
		_corner.part(1).picture = sheet("speech", 0x2c, 0)
	elif not p.told and _corner:
		leave(_corner)
		_corner = null
	say(_text.part(4), caption_of(26 if p.field else 27))
	say(_text.part(7), p.asked(), 0, 0, LINE)
	for i in 5:
		var k := p.list.first + i
		var there_is := i < 4 and k < p._lines.size()
		var which: Variant = p._lines[k] if there_is else 0
		var h: Dictionary = p._heads.get(which, {}) if there_is else {}
		_list.part(1 + i).show(there_is)
		_list.part(1 + i).colour(Thing.tone(CHOSEN if k == p.list.at else 0x80808080))
		_list.part(0x2e + i).show(there_is and h.get("finished", false))      # the mark of a story played to its end
		say(_list.part(6 + i), "" if not there_is else PortSavePage.called(which))
		say(_list.part(0x15 + i), "" if not there_is else caption_of(30) if not p._heads.has(which) else p.unread(which) if not h else PortSave.name_of(h, data))
		say(_list.part(0xb + i), "Playing Time" if h else "")
		say(_list.part(0x10 + i), "%3d:%02d:%02d" % [h.rounds / PortState.HOUR, h.rounds / 3600 % 60, h.rounds / 60 % 60] if h else "", 0, 2)
		say(_list.part(0x33 + i), "Lvl %2d" % h.level if h else "")
		var party: Array = h.get("party", [])
		for f in 4:
			var face_of := _list.part(FACES[f] + i)
			portrait(face_of, party[party.size() - 1 - f] if f < party.size() and there_is else 0)
			face_of.scale = Vector2.ONE * 65 / 62
		if there_is and not p.told:                      # the hand comes back with the list
			spots[k] = [_list, 0x15 + i, false]
	scroll(_list, 0x39, 1, 4, p.list.at, p._lines.size())


## Line n of the page's own words.
static func caption_of(n: int) -> String:
	return PortPage.said(data, "save", n)


## The list looks at no button while it moves (SaveList_Pressed).
func _waits_with(_what: String) -> bool:
	return true
