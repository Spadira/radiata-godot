class_name PortSavePage
extends PortPage
## The places for saved games: to save into one, or to load. The autosave stands before them and those of earlier games behind, only where one loads. The answer is the game to load, or null; whoever saves goes back by himself.

const WENT_WELL := 4  # noise: loaded or saved
const LINES := 9  # seen at once on the plain page
const EMPTY := "Save to this slot?"  # asked at an empty place; the original asks there about its memory card
const FADE := 12.0                 # rounds from black to bright and back (SavePage_IsLoading, SavePage_StepChoice)
const DAY_BEFORE := 1              # days are shown from 1 on

var _quiet := -1                   # which place of the music was faded out for this page, -1 = none
var _hushed: PortSound             # whose: a game that was loaded from here has one of its own
var data := ""  # folder of the converted data
var field: PortField               # the game to save; null = to load
var playing: PortField             # to load in the middle of this game; null = at the title
var _lines: Array = []             # the number of the place, or the path of a saved game of the original
var _heads := {}                   # place -> what is in it, {} = damaged
var by_script := false             # the script of a bed or flag asked for it: the game is named after that place, as in the original
var saved := false                 # "Save complete." is on the page; circle takes that away, too
var told := ""                     # how it went: stands on the page until a button is pressed (SavePage_ShowMessage)
var _after := Callable()           # what happens then
var _note := Label.new()  # the party, or what to do
var _dark := ColorRect.new()       # black over the page while it comes and goes
var _fades := FADE                 # rounds until it is bright, or black once it closes
var _going := false                # it closes
var _answer: Variant               # with this


## For saving this game.
static func to_save(of: PortField) -> PortSavePage:
	var p := PortSavePage.new()
	p.field = of
	p.data = of.data
	return p


## For loading; the answer is the game that was read, not yet begun. from: the game that runs, null at the title.
static func to_load(folder: String, from: PortField = null) -> PortSavePage:
	var p := PortSavePage.new()
	p.data = folder
	p.playing = from
	return p


## The piece fades out in a second while games are saved or loaded and its place is kept (SavePage_Build).
func _hush() -> void:
	if is_instance_valid(_speaker) and _speaker.playing >= 0:
		_quiet = _speaker.playing
		_hushed = _speaker
		_speaker.clear(_quiet, 60, true)


## It goes on where it was, in the game that was left for this page. One that was loaded has its own piece, and nothing is called back there (SavePage_Finish 003adb30, answers 2 and 3).
func _exit_tree() -> void:
	if _quiet >= 0 and is_instance_valid(_hushed):
		_hushed.back_to(_quiet)


## Reads the head of every place. For loading only what there is, with saved games of the original behind; the cursor begins at the game he plays from, at the title at the newest (PauseMenu_RunLoad 0040f940 keeps its mark, the title clears it).
func _ready() -> void:
	_hush()
	list = Rows.new(LINES, 940, 20)
	_note.add_theme_font_size_override("font_size", 18)
	_note.add_theme_color_override("font_color", INK)
	_note.custom_minimum_size.y = 28
	var title := words(said(data, "save", 26 if field else 27, "Save" if field else "Load"), 28, GOLD)
	ground(box(column([title, list, _note])))
	for i in range(1 if field else PortSave.AUTO, PortSave.PLACES + 1):
		if PortSave.used(i):
			var d := PortSave.read(i)
			_heads[i] = PortSave.head(d) if d else {}
		if field or _heads.has(i):                       # to load only what there is
			_lines.append(i)
	if not field:
		var others := PortSave.earlier()
		for i in others:
			var d := PortSave.read(i)
			_heads[i] = PortSave.head(d) if d else {}
		others.sort_custom(func(a: int, b: int) -> bool: return _heads[a].get("date", "") > _heads[b].get("date", ""))      # the last one first
		_lines.append_array(others)
		for path in PortSaveOriginal.files(PortSave.cards):
			_lines.append(path)
			_heads[path] = PortSaveOriginal.head(path)
	_fill()
	list.at = maxi(_lines.find(PortSave.place_for(field) if field else PortSave.plays_from(playing) if playing else PortSave.newest()), 0)
	list.draw_up()
	_moved()
	_dark.color = Color.BLACK
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := CanvasLayer.new()                         # over the picture of the page, which comes later
	top.layer = layer + 1
	top.add_child(_dark)
	add_child(top)


## The darkness over the page. Only when all is black it closes (SavePage_WaitFade).
func _process(delta: float) -> void:
	super(delta)
	_fades = maxf(_fades - delta * 60, 0)
	_dark.color.a = 1 - _fades / FADE if _going else _fades / FADE
	if _going and _fades == 0:
		super.close(_answer)


## It gets black first; no button counts meanwhile.
func close(answer: Variant) -> void:
	if not _going:
		_going = true
		_answer = answer
		_fades = FADE


## A line for each place: room, level, day and hour, time played, date; a star for a story played to its end.
func _fill() -> void:
	var rows := []
	for i: Variant in _lines:
		var name := called(i) + ".  "
		if not _heads.has(i):
			rows.append([name + said(data, "save", 30, "Unused File"), "", true])
		elif not _heads[i]:
			rows.append([name + unread(i), "", field != null])
		else:
			var h: Dictionary = _heads[i]
			rows.append([name + PortSave.name_of(h, data), "LV %d    Day %d, %s    Played %s    %s" % [h.level, h.clock / PortState.DAY + DAY_BEFORE, _hour(h.clock % PortState.DAY), _hour(h.rounds), h.date.left(16) + ("  \u2605" if h.get("finished", false) else "")], true])
	list.fill(rows)


## What a place is called; the autosaves of earlier games by a name of their own.
static func called(i: Variant) -> String:
	return "Original " + i.get_file().right(2) if i is String else "Autosave" if i == PortSave.AUTO else "Earlier" if i < PortSave.NONE else "No.%2d" % i


## What stands at a place whose file cannot be read. i: its number, or the path of a saved game of the original.
func unread(i: Variant) -> String:
	return "Saved by a newer version of the game." if i is int and PortSave.newer(i) else said(data, "save", 39, "File is corrupt.")


## Rounds as hours and minutes.
static func _hour(clock: int) -> String:
	return "%02d:%02d" % [clock / PortState.HOUR, clock % PortState.HOUR / 3600]


## Shows the names of the party.
func _moved() -> void:
	var h: Dictionary = _heads.get(_lines[list.at], {}) if _lines else {}
	var names := []
	if h:
		for who: int in h.party:
			names.append(h.get("her", PortWornDeeds.LOOKS[1][0]) if who == PortWornDeeds.SHE else PortMenu.name_of(data, who))
	_note.text = ", ".join(names) if names and not told else asked().replace("\n", " ")


## The words under the headline: what to do, what is asked now, or that it is saved (SaveList_AskText, SaveList_Pressed, SaveList_StepSave).
func asked() -> String:
	if told:
		return told
	if above is PortAgain.Asked:
		return ((above as PortAgain.Asked).about[above.list.at] as String).strip_edges()
	if not field:
		return said(data, "save", 12 if above else 11, "Load this one?" if above else "Which one?")
	if not above:
		return said(data, "save", 2, "Save where?")
	return said(data, "save", 6, "Replace this one?") if _heads.has(_lines[list.at]) else EMPTY


## Yes takes the message away, after saving also no; then the list goes on, or the game that was loaded (SavePage_CloseMessage, SaveList_Step). Nothing else counts until then.
func act(what: String) -> void:
	if _going:
		return
	if not told or above:
		super(what)
	elif what == "yes" or saved and what == "no":
		var then := _after
		saved = false
		_after = Callable()
		noise(CHOOSE)
		if then.is_valid():
			then.call()                                  # the message stays while it grows dark
		else:
			_tell("")


## While a message waits, a click anywhere is the button.
func _under(point: Vector2) -> int:
	return list.at if told else super(point)


## Says how it went; then(): the player has read it.
func _tell(what: String, then := Callable()) -> void:
	told = what
	_after = then
	_moved()
	if picture:
		picture.touched = true


## A message of how it went goes with the first press, also while the hand comes back from the question: the page itself looks at the buttons in every picture, not the list (SaveList_Step 003b05d0, SavePage_CloseMessage 003accd0).
func _deaf_to(what: String) -> bool:
	return not (told and (what == "yes" or saved and what == "no")) and super(what)


## Asks before it loads or writes over something; a finished game asks its own question (again.gd).
func _chosen(n: int) -> void:
	if told:                                             # a click counts as the button here
		act("yes")
		return
	if not field and _heads.get(_lines[n], {}).get("finished", false):
		_load(_lines[n])
	elif not field:
		over(PortQuestion.ask(said(data, "save", 12, "Load this one?"), [said(data, "save", 32, "Yes"), said(data, "save", 33, "No")], 0, "save"), func(answer: int) -> void:
			if answer == 0:
				_load(_lines[n]))
	else:
		over(PortQuestion.ask(said(data, "save", 6, "Replace this one?") if _heads.has(_lines[n]) else EMPTY, [said(data, "save", 32, "Yes"), said(data, "save", 33, "No")], 1, "save"), func(answer: int) -> void:
			if answer == 0:
				_save(_lines[n]))


## Reads the game and says that it is there, or damaged; each has its noise (SavePage_LoadFile, SaveList_StepLoad). It closes with the game once that is read.
func _load(which: Variant) -> void:
	var d := PortSaveOriginal.read(which, data) if which is String else PortSave.read(which)
	if d:                                                # a finished game asks first how to go on (SaveList_Pressed)
		PortAgain.choose(self, d, data, func(game: Dictionary) -> void:
			noise(WENT_WELL)
			_tell(said(data, "save", 14, "Loading complete."), close.bind(game)))
	else:
		noise(REFUSE)
		_tell(said(data, "save", 21, "This could not be loaded."))


## Writes, reads it again for the list and stays, as the original does; says what went wrong if it did. Each has its noise (SavePage_SaveFile).
func _save(place: int) -> void:
	var d := PortSave.take(field)
	if by_script:                                        # only now does the variable name the place he saves at; elsewhere it is still the last one
		d.bed = field.state.vars[PortSave.BED]
	d.mark = PortSave.new_mark()
	var wrong := PortSave.write(place, d)
	noise(REFUSE if wrong else WENT_WELL)
	if wrong:
		over(PortQuestion.ask("%s\n%s" % [said(data, "save", 23, "Save failed."), wrong], ["OK"]))
		return
	field.save_mark = d.mark                             # from now on he plays from this one
	_heads[place] = PortSave.head(PortSave.read(place))
	_fill()
	saved = true
	_tell(said(data, "save", 8, "Save complete."))


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookSave.new()
