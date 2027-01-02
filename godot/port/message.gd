class_name PortMessage
extends CanvasLayer
## What somebody says, page by page. Text and times are the game's. How it looks is in speech.gd; without its pictures plain letters in a box stand in.

signal answered(which: int)
signal closed                       # something was up and is not any more

var up := false  # something is said
var answer := 0                    # of a question: 1 for the first line, 0 = left with circle
var line := -1  # its number, -1 = none
var of_scene := 0                  # number of the scene script whose own text it is, 0 = of nobody's; it ends with that script (Message_FreeText)
var of_person := 0                 # the person whose own text it is, 0 = of nobody's; it goes with him (Actor_Release)
var _pages: Array = []  # {text, who, wait, voice, sounds, choices ..} each
var _speakers: Array = []  # number in the line -> figure: person, the copy in the bits above 16
var _page := 0  # which one is up
var begun := 0                     # lines that have been started so far, so that others see a new one
var _said := ""                    # text of the page; all that counts letters counts these. A sign of a button is one of them, and only what is drawn has its name (PortTextWords)
var _by_pad := false               # the names drawn are those of a controller
var sound: PortSound               # says it too
var _left := 0.0                   # rounds the page stays, INF = until a button
var _heard := false                # a voice belongs to the page
var _unseen := false               # "Voice Only": the voice says the page, and its text is not drawn
var _shown := 0  # letters written so far
var _saved := 0                    # time not yet used up by letters, ROUND a round
var _each := FIRST_PACE            # time the last letter took; as much has to be saved before anything else comes
var _rests: Array = []             # waits of this page still to come: [letters before it, wait, does a button go on, does the end of the voice]
var mark := 0                      # number of the last mark in the text that the writing has passed; scripts wait for it (MessageCmd_Note)
var _mark_is := 0                  # the same, for the next round: of several passed at once `mark` is the highest for one round, or a wait would miss it
var _marks: Array = []             # marks still to come: [page, waits of that page before it, letters before it, number]
var _firm := []                    # places where the button stops or begins again to hurry the text, still to come
var _holds := false                # the button does not hurry it now
var _hurries := false              # four letters come in each picture
var _drew := false                 # the round before was the first of the two a picture of a fight lasts
var _hurried := false              # cross has hurried this page; it does so once
var _waited := 0                   # waits of this page that are over
var _to_make: Array = []           # faces of this page still to come: [person, what, value, letters before it, waits before it]
var _voiced := false               # a letter that moves the mouth has come in this round
var spoken := false                # a voice has belonged to the line: from then on letters move nobody's mouth (Message_Letter)
var _names := {}  # person -> name
var _name_of := Callable()  # gives the name of a person
var words := Callable()            # page -> the page with the names and numbers it asks for (people.gd, PortTextWords)
var leader_right := Callable()     # page -> does the portrait of whoever leads stand at the right? Then his thoughts come from there (busts.gd)
var name_right := Callable()       # page -> does the name stand at the right? (busts.gd)
var portrait := Callable()         # page -> where the portrait of its speaker stands: 0 left, 1 right, -1 = he has none (busts.gd)
var is_there := Callable()         # person with the copy above 16 -> is there a figure of him?
var choice_rounds := 0             # Cond_Message, whole 1/60 s since the dialogue choice began
var _choice := 1                   # which answer the hand is at, 1 the first; not its line, since an answer may have several
var _rows := {}                    # page (as a text) -> lines of each answer of its question, where one has more than one
var _deaf := 0.0                   # rounds a question that has just come does not listen
var _slides_out := 0               # rounds until the paper of window 9 is gone, 0 = it stands
var _taken := -1                   # the answer that is given then, -1 = it was only a note
var _box := PanelContainer.new()  # the plain one
var _look: PortSpeech  # the game's own; null = not there
var _asks := USUAL_ASKS  # colour, sign and first answer (from 0) of the question that is up; choices inside a talk have all three at 0 (MessageCmd_Choice)
var _asks_next := USUAL_ASKS  # the same for the text that is started next, and for that one alone
var _name := Label.new()  # plain
var _text := Label.new()  # plain
const USUAL_ASKS := [0, 0, 0, [Vector2.LEFT, Vector2.RIGHT]]      # the last: the side its paper comes from, and the one it leaves to
enum Say {BOTH, TEXT, VOICE}         # what the setting of the voices wants (saved value 4, bits 4 and 5)
const PLATE_ALONE := 184.0         # upper edge of the name's strip when the text is not drawn, below the middle of the picture (b8, MessageCmd_Plate)
const MOST := 8                    # answers on the paper; longer lists keep the plain box
const DEAF := 18.0                 # MessageCmd_Choice
const ON_PAPER := 20.0             # window 9 listens once its paper stands (Question_Update 002fe4e0, state 2)
const PEN_GOES := 6.0              # and to no button while its pen is on the way (Question_MoveHand)
const PAPER_GOES := 22             # rounds from the press until the script has the answer: the paper slides out (states 4 to 6)
const ROUND := 256                 # 1/60 s in the measure of the texts
const FIRST_PACE := 0x800          # time of a letter before a line says anything about it (Message_SetStyle)
const SIGNS := " \n、。,.・:;?!_々ー/\\~…‘'“”\"()〔〕[]{}〈〉《》「」『』【】+-±×÷=≠<>≦≧￥$%#&*@☆★○●◎◇◆□■△▲▽▼→←↑↓"      # these move no mouth: the usual letters below number 49 hex, and spaces (Message_Letter)
const INFINITE := 1 << 40          # time saved while a wait holds the text
const USUAL_PACE := 0x300          # that of nearly all lines; a page without "pace" has it


## The plain box, at the lower edge; it grows upwards with its text.
func _init() -> void:
	layer = 5
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.09, 0.82)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(18)
	_box.add_theme_stylebox_override("panel", style)
	_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 0)
	_box.anchor_left = 0.16
	_box.anchor_right = 0.84
	_box.anchor_top = 0.74
	_box.anchor_bottom = 0.95
	_box.anchor_top = 0.95                                 # as high as it needs, upwards
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_box.custom_minimum_size.y = 113
	_box.offset_left = 0
	_box.offset_right = 0
	_box.offset_top = 0
	_box.offset_bottom = 0
	var rows := VBoxContainer.new()
	_name.add_theme_color_override("font_color", Color(1, 0.85, 0.45))
	_name.add_theme_font_size_override("font_size", 20)
	_text.add_theme_font_size_override("font_size", 26)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_name)
	rows.add_child(_text)
	_box.add_child(rows)
	add_child(_box)
	_box.visible = false


## Has the game's own look from now on, if its pictures are there.
func look(data: String, mods: Mods) -> void:
	_look = PortSpeech.open(data, mods)
	if _look:
		add_child(_look)


## How the question looks that is started next: on orange paper if colour is not 0, the sign beside it (0 = none), and at which answer the hand begins, from 0; comes, goes: from which side of the picture the paper comes and to which it leaves. Holds for that one text; what is said after it begins at the first answer again.
func ask_with(colour: int, sign_of: int, first: int, comes := Vector2.LEFT, goes := Vector2.RIGHT) -> void:
	_asks_next = [colour, sign_of, first, [comes, goes]]


## firm: places from which on the button does not hurry the text (1) and does again (0), counted as marks (tools/export_text_marks.py).
## said: [speakers, pages]; a speaker 0 is the one given, and the number for whoever leads is Jack (Message_Start, Actor_Find). name_of: person -> name; marks: those inside the text, as in data/scripts/text_marks.json. Returns false if there is no such line.
## rows: page -> how many lines each answer of its question has, where not each has one (data/scripts/text_answers.json, tools/export_text_marks.py).
func start(number: int, said: Array, name_of: Callable, speaker: int, marks := [], firm := [], rows := {}) -> bool:
	close()
	_asks = _asks_next
	_asks_next = USUAL_ASKS                               # used up, also when there is no such line
	if said.size() < 2 or not said[1]:
		return false
	_speakers = said[0].map(func(n: float) -> int: return _figure(int(n), speaker))
	_pages = said[1].duplicate()                         # pages are filled in here, the texts of the script stay as they are
	_name_of = name_of
	line = number
	begun += 1
	up = true
	answer = 0
	choice_rounds = 0
	spoken = false
	mark = 0
	_mark_is = 0
	_marks = marks.duplicate()
	_firm = firm.duplicate()
	_rows = rows
	_holds = false
	_each = FIRST_PACE
	_open(0)
	return true


## Which figure a line means by one of its speakers, person and copy as the scripts name their actors: 0 is the one given, with his own copy, the number for whoever leads is Jack.
## Exactly this figure is looked for (Message_Start, Actor_Find); it has the name of its person, but mouth, faces and portrait of its own.
func _figure(n: int, given: int) -> int:
	if not n & 0xffff:
		return given
	return 1 | n & 0xff0000 if n & 0xffff == PortScripts.LEADER else n & 0xffffff


## Ends whatever is said, the voice too.
func close() -> void:
	var was := up
	up = false
	_box.visible = false
	if _look:
		_look.close()
	if sound and was:                                    # without a message nothing is ended: speech a script has ordered by itself goes on (Message_Close)
		sound.hush()
	of_scene = 0
	of_person = 0
	_slides_out = 0
	if was:
		closed.emit()


## Page n: name, text, voice and noises. How long it stays the line says, for ever if below 0. A question shows all at once, and does not listen for DEAF rounds.
## With "Text Only" neither the voice nor another sound of the page is heard (MessageCmd_Sound). With "Voice Only" the text of a page with a voice is not drawn (Message_Letter), and the name stands
## beside the portrait instead of opposite it, or nowhere without one (MessageCmd_Plate). Our own: without any loudness of the voices the text is drawn all the same.
func _open(n: int) -> void:
	_page = n
	_shown = 0
	_waited = 0
	_hurries = false
	_hurried = false
	_saved = _each                                       # the first letter comes at once
	if words.is_valid():
		_pages[n] = words.call(_pages[n])                # only now: a script may change a number while the page before it is up
	var p: Dictionary = _pages[n]
	_rests = p.get("rests", []) + [[INF, p["wait"], p["key"], p.get("till", false)]]
	_begin_rest()
	_to_make = p.get("faces", []).map(func(f: Array) -> Array: return [speaker(int(f[0]) - 1), int(f[1]) >> 8, int(f[1]) & 255, int(f[2]) if f.size() > 2 else 0, int(f[3]) if f.size() > 3 else 0])
	_choice = clampi(int(p.get("first", 1)), 1, maxi(int(p.get("choices", 1)), 1))
	_deaf = ON_PAPER if p.get("ends", false) or p.get("note", false) else DEAF
	if _choices() and not p.get("ends", false):
		choice_rounds = 0
		if p.get("choice_at", false):
			_deaf = 0
	var say: int = PortSettings.now.speech
	if sound and say != Say.TEXT:
		for s: Array in p.get("sounds", []):
			sound.noise(int(s[0]), int(s[1]), 0x70, 0x10000000)
	_heard = sound != null and say != Say.TEXT and p.has("voice") and sound.line(int(p["voice"]))
	spoken = spoken or _heard
	_unseen = _heard and say == Say.VOICE and not _choices() and not _note() and PortSettings.now.voices > 0 and PortSettings.now.volume > 0
	var plate: Variant = p.get("name", p["who"])         # a text of its own, or the number of a speaker
	var who := int(plate) - 1 if not plate is String else -1
	_name.text = plate if plate is String else _name_of.call(_speakers[who]) if who >= 0 and who < _speakers.size() else ""
	if is_there.is_valid() and not is_there.call(speaker()):      # without the figure of the speaker there is no plate at all (MessageCmd_Plate)
		_name.text = ""
	_said = p["text"]
	_by_pad = PortPad.by_pad
	_text.text = _drawn_text()
	_box.offset_top = 0                                    # the wish; it grows to what the text needs
	_box.offset_bottom = 0
	_text.visible_characters = 0
	if _look and _choices() <= MOST:
		_look.sign_of = _asks[1]
		_look.ways = _asks[3]
		_look.name_left = not name_right.is_valid() or not name_right.call(n)
		_look.speaks = speaker() & 0xffff
		if _thought() and _look.think(_name.text, _asked(), PackedStringArray(answers("\n")), leader_right.is_valid() and leader_right.call(n)):
			_all_at_once()                                 # in a talk, as clouds; the first one is chosen (MessageCmd_Choice)
			_look.choose(_choice)
			_box.visible = false
			return
		_look.ink = PortSpeech.INK_9 if p.get("ends", false) else PortSpeech.INK
		if _unseen:
			var side: int = portrait.call(n) if portrait.is_valid() else -1
			_look.name_left = side == 0
			_look.say(_name.text if side >= 0 else "", "", [], [], [], PLATE_ALONE)
		else:
			_look.say(_name.text, _text.text, PortSpeech.NOTE if _note() else rows_of(), _looks(), p.get("low", []), p.get("high", NAN))
		if _choices() or _note():
			_all_at_once()
			_look.dress(_asks[0])
		else:
			_look.letters(0)                               # nothing is written yet: the first letter comes with the next round
		if _choices():
			_choice = clampi(_asks[2] + 1, 1, _choices())
			_look.choose(_choice)
	elif _look:
		_look.close()
	_box.visible = (not _look or _choices() > MOST) and not _unseen
	if _box.visible and _choices():
		_all_at_once()
		_text.visible_characters = -1


## The text as it is drawn: buttons by their names, and nothing of what only the voice says.
func _drawn_text() -> String:
	return "" if _unseen else PortTextWords.named(_said, _by_pad)


## A question stands there whole, nothing of it is written letter by letter.
func _all_at_once() -> void:
	_shown = _said.length()
	_saved = INFINITE
	_pass(_shown)


## Who says the page that is up, person with the copy above 16; 0 = nobody.
func speaker(n := -1) -> int:
	if not up:
		return 0
	var who := int(_pages[_page]["who"]) - 1 if n < 0 else n
	return _speakers[who] if who >= 0 and who < _speakers.size() else 0


## Does he who has the page only think? Then his mouth stays shut (bit 2 of command 14.0; Message_Update, MessageCmd_Sound).
func thought() -> bool:
	return up and _pages[_page].get("shut", false)


## Letters seen of what is drawn.
func _drawn() -> int:
	return PortTextWords.letters_named(_said, _shown, _by_pad)


## Is it only a text on the paper of window 9, with nothing to choose (Question_Update, kind 1)?
func _note() -> bool:
	return _pages[_page].get("note", false)


## Where letters are larger, smaller or coloured, counted in what is drawn.
func _looks() -> Array:
	return _pages[_page].get("looks", []).map(func(x: Array) -> Array: return [PortTextWords.letters_named(_said, int(x[0]), _by_pad)] + x.slice(1))


## The player has taken up the other thing: the buttons get the names of that one.
func _rename() -> void:
	_by_pad = PortPad.by_pad
	_text.text = PortTextWords.named(_said, _by_pad)
	_text.visible_characters = _drawn()
	if _look:
		var p: Dictionary = _pages[_page]
		_look.say_again(_name.text, _text.text, _looks(), p.get("low", []), p.get("high", NAN))
		if _note():
			_look.dress(_asks[0])
		_look.letters(_drawn())


## Does it wait for the player himself: a question, or a paper he should read?
func asks() -> bool:
	return up and not _slides_out and (_choices() > 0 or _note())


## Letters are still being written.
func writing() -> bool:
	return up and _saved < INFINITE


## A letter has come in this round that is no sign: it moves the mouth of who speaks (Message_Letter).
func voiced() -> bool:
	return up and _voiced


## Faces the page asks for since the last call: [person, what, value]. Some stand between its letters and come when these are reached.
func faces() -> Array:
	if not up:
		return []
	var now := _to_make.filter(func(f: Array) -> bool: return f[3] <= _shown and f[4] <= _waited)
	_to_make = _to_make.filter(func(f: Array) -> bool: return f[3] > _shown or f[4] > _waited)
	return now.map(func(f: Array) -> Array: return f.slice(0, 3))


## So many letters are written before the next wait; the last wait of a page stands behind all of them.
func _stop_at() -> int:
	return int(minf(_rests[0][0], _said.length()))


## The next wait is ready to run down from its beginning; below 0 it has no end.
func _begin_rest() -> void:
	_left = INF if _rests[0][1] < 0 else float(_rests[0][1])


## Time of the letter with so many before it, as the page says.
func _pace(before: int) -> int:
	var time := USUAL_PACE
	for x: Array in _pages[_page].get("pace", []):
		if x[0] <= before:
			time = int(x[1])
	return time


## Writes what this round has time for. A letter or space comes when the time of the one before it is saved up, and takes its own; the start of a new line is free (Text_Draw).
## In a hurry the time of four letters is there in each picture; a fight has one in every second round (MainLoop), all else in each.
## true = everything up to the next wait stands, and its last letter has had its time.
func _write() -> bool:
	if _hurries and PortHair.in_fights:
		_drew = not _drew
		if not _drew:
			return false
	_saved = 4 * _each if _hurries else _saved + ROUND
	while _shown < _stop_at() and _saved >= _each:
		_pass(_shown)
		if _said[_shown] != "\n":
			_each = _pace(_shown)
			_saved -= _each
		_shown += 1
	if _saved < _each:
		return false
	_pass(_shown)
	return true


## Has the writing, with so many letters of this page, come to this place [page, waits before it, letters before it, ..]?
func _reached(m: Array, letters: int) -> bool:
	return m[0] < _page or m[0] == _page and (m[1] < _waited or m[1] == _waited and m[2] <= letters)


## The writing has come to so many letters of this page: the marks up to there count.
func _pass(letters: int) -> void:
	while _marks and _reached(_marks[0], letters):
		_mark_is = int(_marks.pop_front()[3])
		mark = maxi(mark, _mark_is)
	while _firm and _reached(_firm[0], letters):
		_holds = int(_firm.pop_front()[3]) != 0
		if _holds:                                       # ends a hurry, and another one is allowed later (MessageCmd_Fast)
			_saved = _each if _hurries else _saved
			_hurries = false
			_hurried = false


## Cond_Message sees the current zero-based cursor until the final answer replaces it.
func choice_answer() -> int:
	if up and _choices() and not _pages[_page].get("ends", false):
		return _choice - 1
	return answer


## How many answers the question of this page has, 0 = it is none.
func _choices() -> int:
	return int(_pages[_page].get("choices", 0))


## How many lines each answer of this page has: they are the last lines of its text. [] = no question. In the original each answer ends by itself (Message_MakeChoices), and may hold line breaks.
func rows_of() -> Array:
	var each: Array = _rows.get(str(_page), []).map(func(n: float) -> int: return int(n))
	if each.size() == _choices():
		return each
	each.resize(_choices())
	each.fill(1)
	return each


## The answers of this page; `between` stands between the lines of one.
func answers(between := " ") -> PackedStringArray:
	var rows: PackedStringArray = PortTextWords.named(_said, _by_pad).split("\n")
	var each := rows_of()
	var first: int = rows.size() - each.reduce(func(all: int, n: int) -> int: return all + n, 0)
	var out := PackedStringArray()
	for n: int in each:
		out.append(between.join(rows.slice(maxi(first, 0), first + n)))
		first += n
	return out


## Are the answers of this page thoughts in clouds (text command 15.4)? Not in window 9, and not in the menus of the makers, whose answers stand before their command (15.2, a hand at given places): those are on paper here.
func _thought() -> bool:
	var p: Dictionary = _pages[_page]
	return _choices() > 0 and not p.get("ends", false) and int(p.get("mark", 0)) < str(p["text"]).length()


## What the page says above its answers, "" on most pages.
func _asked() -> String:
	var rows: PackedStringArray = PortTextWords.named(_said, _by_pad).split("\n")
	return "\n".join(rows.slice(0, maxi(rows.size() - rows_of().reduce(func(all: int, n: int) -> int: return all + n, 0), 0)))


## The mouse is at this point of the picture: the answer whose cloud lies there is chosen. true = there is one, so a click on it counts. The original has no mouse.
func point(at: Vector2) -> bool:
	if not up or not _choices() or _deaf > 0 or not _look:
		return false
	var n := _look.under(at)
	if n and n != _choice:
		_noise(PortPage.MOVE)
		_choice = n
		_mark()
		_look.choose(n)
	return n > 0


## One round. pressed: cross; up_down: -1, 0, 1; leave: circle, which only does something at a question that may be left.
func step(pressed: bool, up_down := 0, leave := false) -> void:
	_voiced = false
	if not up:
		return
	mark = _mark_is
	var p: Dictionary = _pages[_page]
	var letters := _said.length()
	if _by_pad != PortPad.by_pad and not _slides_out and not _choices() and not _unseen and PortTextWords.has_signs(_said):
		_rename()
	if _look:
		_look.step()
	if _slides_out:
		_slides_out -= 1
		if not _slides_out:
			_give(_taken)
		return
	if _saved < INFINITE:
		var before := _shown
		if pressed and not _holds and not _hurried and not _unseen:      # up to the next wait, once a page; the press is used up (Message_Update)
			_hurries = true
			_drew = false
			_hurried = true
			pressed = false
		var done := _write()
		_voiced = range(before, _shown).any(func(i: int) -> bool: return not _said[i] in SIGNS)
		_text.visible_characters = _drawn()
		if _look and not _choices():
			_look.letters(_drawn())
		if not done:
			return
		_hurries = false
		_saved = INFINITE                                # stands still until the wait is over
	if _note():
		if _deaf > 0:
			_deaf -= 1
			return
		if pressed:
			_noise(PortPage.CHOOSE)
			_leave_paper(-1)
		return
	if _look and not _choices():
		_look.letters(_drawn(), _rests[0][2] and not is_finite(_left) and not _unseen)
	if _choices():
		var on_paper: bool = p.get("ends", false)
		var at_places: bool = not on_paper and p.get("choice_at", false)
		if not on_paper:
			choice_rounds += 1
			var limit := int(p.get("choice_limit", 0))
			if limit > 0 and limit < 0xffff and choice_rounds >= limit:
				_give(0)
				return
		if _deaf > 0:
			_deaf -= 1
			return
		if up_down:
			var to := _choice + up_down
			if not on_paper:                             # inside a talk the hand goes round (Message_ChoiceMove)
				to = wrapi(to, 1, _choices() + 1)
			if to >= 1 and to <= _choices():             # in window 9 it stops at both ends without a sound (Question_Update)
				_noise(PortPage.MOVE)
				_choice = to
				if on_paper:
					_deaf = PEN_GOES
		_mark()
		if _look:
			_look.choose(_choice)
		if on_paper and _deaf > 0:                       # the pen has just set out: no other button of this round counts
			return
		var leaves: bool = leave and not at_places and p.get("leave", false) and not (pressed and on_paper)      # both at once: circle wins in a talk (MessageCmd_Choice), cross on paper
		if pressed or leaves:
			if not at_places:
				_noise(PortPage.BACK if leaves else PortPage.CHOOSE)
			var which: int = 0 if leaves else PortForge.answer(p, _choice)
			if on_paper:
				_leave_paper(which)
			else:
				_give(which)
		return
	if _heard and _rests[0][3]:                          # MessageCmd_Wait: the page waits for the end of the voice, then a little longer
		if pressed and not _unseen:
			_heard = false
		elif sound.speaking():
			return
		else:
			_heard = false
			_left = 42
	_left -= 1
	if not (pressed and _rests[0][2] or _left <= 0):
		return
	if _rests.size() > 1 and (_shown < letters or not letters):  # the page goes on behind it, also one without letters
		_rests.pop_front()
		_waited += 1
		_begin_rest()
		_saved = _each
	else:
		_next()


## The paper of window 9 slides out, and only then the script has the answer; -1 = there was nothing to choose.
func _leave_paper(which: int) -> void:
	_taken = which
	_slides_out = PAPER_GOES if _page + 1 == _pages.size() else 1
	if _look and _slides_out > 1:
		_look.slide_out()


## The script hears the answer, and the text goes on or ends.
func _give(which: int) -> void:
	if which >= 0:
		answer = which
		answered.emit(which)
	_next()


## A noise of the common set, if there is sound here.
func _noise(n: int) -> void:
	if sound:
		sound.noise(0, n, PortPage.LOUD, 0)


## The plain box marks the chosen answer with a sign.
func _mark() -> void:
	var rows: PackedStringArray = PortTextWords.named(_said, _by_pad).split("\n")
	var each := rows_of()
	var i: int = rows.size() - each.reduce(func(all: int, n: int) -> int: return all + n, 0)
	for k in each.size():
		for n in each[k]:
			if i >= 0 and i < rows.size():
				rows[i] = ("> " if k + 1 == _choice and not n else "   ") + rows[i]
			i += 1
	_text.text = "\n".join(rows)
	_text.visible_characters = -1


## The next page, or the end.
func _next() -> void:
	_waited = _rests.size() + _waited
	_pass(_said.length())
	if _page + 1 < _pages.size():
		_open(_page + 1)
	else:
		close()
