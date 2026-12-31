class_name PortAgain
## The game after its end. Scene 808 puts the story back before the last battle, counts and saves; such a saved game asks how it should go on:
## "New game with what you have" is a new game that keeps a part of it, "Continue" the time before the last battle (SaveFinished_Pressed, Save_Apply with 6).

const ENDS := 0x1c6                # flags: how often the story was finished, four bits
const FINISHED := 0x1ca            # and that this game is
const KEPT := [[0x708, 39 * 3], [0xfa0, 39 * 8], [0x6a4, 14], [0x20b, 4], [0x128f, 1], [ENDS, 4]]      # abilities, their points, links, second volty attacks, the book of friends was full: first flag, how many
const PRACTICE := [22, 23, 24, 25] # variables, for each kind of weapon
const RECORD := 5                  # kinds of things
const IMPORTANT := 7  # kind of the things of the story: a new game does not get them
const ONCE := [0x26e, 0x283]  # things a new game has already or must not have twice
const SAVE := 34                   # its texts in "save": strong from start, continue, cancel, and what the first two mean


## Is this saved game one whose story has been played to its end? d: the game as save.gd reads it, {} = none.
static func finished(d: Dictionary) -> bool:
	var flags: Variant = JSON.to_native(d.state.flags) if d else null
	return flags is PackedByteArray and flags.size() > FINISHED and flags[FINISHED] != 0


## Over a page: then(game) with the game to go on with; a finished one is asked about first. Without an answer nothing happens.
static func choose(page: PortPage, d: Dictionary, data: String, then: Callable) -> void:
	if not finished(d):
		then.call(d)
		return
	var q := ask(data)
	q.under = page as PortSavePage
	page.over(q, func(answer: int) -> void:
		if answer == 1:
			d["anew"] = true
		if answer in [0, 1]:
			then.call(d))


## The question. Its answer: 0 go on, 1 strong from the start, else neither: the hand begins on what loses nothing (SaveFinished_Write).
static func ask(data: String) -> Asked:
	var q := Asked.new()
	q.about = [PortPage.said(data, "save", SAVE + 4, "Back to before the fight."), PortPage.said(data, "save", SAVE + 3, "A new game that keeps some of what you have."), "\n"]
	q.lay_out([PortPage.said(data, "save", SAVE + 1, "Continue"), PortPage.said(data, "save", SAVE, "New game with what you have"), PortPage.said(data, "save", SAVE + 2, "Cancel")])
	return q


## What a new game takes over, after everybody has got their things and before the first scene.
static func carry(field: PortField, d: Dictionary) -> void:
	var old := PortState.new()
	for name: String in ["flags", "vars", "things", "records", "rounds", "leads"]:
		if d.state.has(name):                            # an older file may lack one; then it is as in a new game
			old.set(name, JSON.to_native(d.state[name]))
	var now := field.state
	for range_of: Array in KEPT:
		for i: int in range_of[1]:
			now.flags[range_of[0] + i] = old.flags[range_of[0] + i]
	now.flags[FINISHED] = 0
	for n: int in PRACTICE:
		now.vars[n] = old.vars[n]
	for who: int in old.records:                         # who was won over once; not who is a friend
		var r := PortRecords.of(now, field.data, who)
		if r:
			r["won_over"] = int(old.records[who].get("won_over", 0))
	for who: int in [PortGoods.PHONOGRAPH, 1]:
		var of: Dictionary = old.things.get(who, {})
		for n: int in of:
			var kind := int(PortBag.thing(field.data, n).get("kind", 0))
			if kind == RECORD:
				PortBag.add(now, field.data, PortGoods.PHONOGRAPH, n, int(of[n]))
			elif who == 1 and (kind == IMPORTANT or n in ONCE and not now.things.get(1, {}).has(n)):
				PortBag.add(now, field.data, 1, n, int(of[n]))
	PortRecords.set_value(now, field.data, 1, 6, PortRecords.value(old, field.data, 1, 6))
	var jack := PortRecords.of(now, field.data, 1)
	var k := int(jack.get("ability", 0))
	if k:                                                # as far as he has learned the one he begins with
		jack["ability_level"] = mini(now.flag(0x708 + (k - 1) * 3, 2), 5)
		jack["ability_points"] = mini(now.flag(0xfa0 + (k - 1) * 8, 7), 0xa0)
	now.rounds = old.rounds


## The three answers of a finished game. What each means stands in the text of the page for saved games under it (SaveFinished_CursorMoved).
class Asked:
	extends PortQuestion
	var under: PortSavePage   # the page it lies over, null = the title
	var about: Array  # explanation for each answer
	var _said: Label  # shows the one under the cursor

	## List of the answers with the explanation below it.
	func lay_out(answers: Array) -> void:
		list = Rows.new(answers.size(), 420)
		list.ring = false
		_said = PortPage.words(about[0], 22)
		_said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.fill(answers.map(func(a: String) -> Array: return [a, "", true]), 0)
		ground(box(column([list, _said], 14), 0.97), 0.45)

	## The explanation follows the cursor.
	func _moved() -> void:
		_said.text = about[list.at]
		if under and under.picture:
			under.picture.touched = true

	## Its own paper.
	func _picture() -> PortLook:
		return Look.new()


## The paper with three answers at the right edge (SaveFinished_Build, SaveFinished_Write).
class Look:
	extends PortLook
	var _paper: Thing  # with the answers
	var _text: Thing  # what the chosen one means, if no page under it can say so

	## It belongs to the page for saved games.
	func _own() -> String:
		return "save"

	## Paper, and the text of that page when it is not there.
	func _build() -> void:
		_paper = put(0x50)
		if not (page as Asked).under:
			bare_ground()
			_text = put(0xa)

	## The answers and what the chosen one means.
	func _paint() -> void:
		var q := page as Asked
		for i in 3:
			say(_paper.part(3 + i), q.list.texts[i][0])
			spots[i] = [_paper, 6 + i]
		if _text:
			say(_text.part(4), PortLookSave.caption_of(27))
			say(_text.part(7), q.about[q.list.at].strip_edges(), 0, 0, LINE)
