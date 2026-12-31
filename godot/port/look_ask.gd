class_name PortLookAsk
extends PortLook
## A question over a page: the brown paper with the face. Three of them there are, one each for the menu, the shop and the saved games (MenuItemAsk_Write, ShopSure_Write, SaveAsk_Write);
## with more lines or more words the paper grows.

## pack, how it is built, how it comes, part of the question, parts of the answers, parts the hand points at
const STYLES := {menu = ["menu", 0x88, 0x5c, 4, [5, 7], [6, 8]], shop = ["screens", 0x5e, 0x60, 4, [5, 6], [7, 8]], save = ["save", 0x1e, 0x20, 0, [4, 5], [6, 7]],
		wear = ["screens", 0x19a, 0x19c, 4, [5, 6], [7, 8]],      # ShopPutOn_Build
		party = ["screens", 0x104, 0x106, 4, [5, 6], [7, 8]], use = ["menu", 0x56, 0x58, 0, [3, 5], [4, 6]], result = ["fight", 0xfe, 0x100, 8, [4, 6], [5, 7]],
		job = ["screens", 0x120, 0x122, 4, [5, 6], [7, 8]], leave = ["screens", 0x126, 0x128, 4, [5, 6], [7, 8]],
		move = ["screens", 0x2a, 0x2c, 3, [5, 6], [7, 8]], give = ["screens", 0x30, 0x32, 3, [6, 5], [7, 8]],
		swap = ["screens", 0x1da, 0x1dc, 3, [5, 6], [7, 8]]}


var _all: Array = []               # one moving picture, and another for each line more
var _answers: Array = []  # for each answer [moving picture, its part, part for the hand]


## The file under data/flat this kind of question is drawn from.
func _own() -> String:
	return STYLES[(page as PortQuestion).style][0]


## Builds the paper with question and answers. Longer text makes it broader and higher; each answer after the second comes from another copy of the paper.
func _build() -> void:
	var q := page as PortQuestion
	var s: Array = STYLES[q.style]
	if q.style == "menu" and q.beside:
		use_or_not()
	var t := put(s[1], s[2])
	var many: int = q.list.texts.size()
	var said := q.text.split("\n")
	if q.style == "party":                               # its two texts have two lines each, and the paper is made for them (PartyAsk_Build)
		say(t.part(s[3]), q.text, 0, 0, LINE)
	elif s[3]:
		say(t.part(s[3]), q.text, 0, 0, LINE)
		var widest := 0.0
		for l in said:
			widest = maxf(widest, wide(l, t.part(s[3]).scale.x))
		var room := 128.0
		var more := maxf(widest - room, 0)
		var lower := LINE * (said.size() - 1)
		var apart := 32
		var probe := put(s[1], s[2])                     # where it comes to stand
		probe.finish()
		things.erase(probe)
		if more or lower or many > 2 or s[1] == 0x88 and not q.beside:
			for i in 2:
				t.part(1 + i).scale += Vector2(more / 256, 0)
				t.part(1 + i).scale.y = (120 + lower + apart * many) / 256.0
			t.at = Vector2(-more / 2, -(120 + lower + apart * many) / 2.0 - probe.part(1).at.y).floor()
		for i in 2:
			t.part(s[4][i]).at.y += lower
			t.part(s[5][i]).at.y += lower
	for i in many:
		if i < 2:
			_answers.append([t, s[4][i], s[5][i]])
		else:
			var extra := put(s[1], s[2])
			for p in extra.pieces:
				p.show(false)
			extra.at = t.at + Vector2(0, (t.part(s[4][1]).at.y - t.part(s[4][0]).at.y) * (i - 1))
			extra.part(s[4][1]).at.y = t.part(s[4][1]).at.y
			extra.part(s[5][1]).at.y = t.part(s[5][1]).at.y
			_answers.append([extra, s[4][1], s[5][1]])
	for i in many:
		say(_answers[i][0].part(_answers[i][1]), q.list.texts[i][0], (BLACK if q.style == "use" else 0) if q.list.texts[i][2] else DARK)


## Where the hand points for each answer.
func _paint() -> void:
	if _own() == "fight":
		hand_without_price()
	for i in _answers.size():
		spots[i] = [_answers[i][0], _answers[i][2]]


## The list looks at no button while it moves (SaveAsk_Pressed, MenuReally_Pressed, DiscardQuestion_ReadPad; the other questions do).
func _waits_with(_what: String) -> bool:
	return (page as PortQuestion).style in ["save", "result"] or (page as PortQuestion).style == "menu" and (page as PortQuestion).beside
