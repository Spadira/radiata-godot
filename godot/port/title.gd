class_name PortTitle
extends PortPage
## The start: go on, a new game, load. Everything else is reached from there.

const FIRST_ROOM := "a3"           # where a new game waits for its first scene

var data := ""  # folder of the converted data
var mods: Mods  # what is changed
var stage: PortTitleStage          # the original's title behind the lines; null = the plain one
static var tried := false          # a check wants what the player is told of saved games and mods; else only a game that is played looks
const MOST := 4                    # mistakes of mods named at once
const BROAD := 40                  # letters in a line of such a note
const LIGHTS := 30.0               # rounds in which the title comes out of the dark behind a page (word 33 of its script)
static var _told := false           # what is missing in the data is said once, not at every return to the title
var _notes: Array[String] = []     # what the player is told one after the other before he can choose
var _looks := -1                   # the task that looks through the mods, -1 = none
var _newest := PortSave.NONE  # place of the game saved last, the autosave among them
var _then := Callable()            # what happens when the picture has grown dark


## parent keeps the title and later the game. note: what went wrong before.
static func open(parent: Node, folder: String, with: Mods, note := "") -> PortTitle:
	PortFlat.grow_old(0)
	PortFlat.grow_old(0)
	PortTurbo.turn(false)                                # also for those who leave by the menu
	PortPad.for_tests = false
	PortPad.notes = false
	var t := PortTitle.new()
	t.data = folder
	t.mods = with
	parent.add_child(t)
	if not note and not _told:
		note = PortKnown.missing(folder)
		_told = true
	if note:
		t._notes.append(note)
	if PortProgram.broke_off:                            # said once
		t._notes.append(PortProgram.news(t._newest != PortSave.NONE))
		PortProgram.broke_off = false
	if tried or t.get_tree().get_script() == null:
		t._notes.append_array(PortSave.mend())               # what _ready() has found in looking for the newest
		var settings := PortSettings.mend()
		if settings:
			t._notes.append(settings)
		t._looks = WorkerThreadPool.add_task(with.look_over)
	t._tell()
	return t


## Tells the next thing the player should know, each until a button is pressed.
func _tell() -> void:
	if _notes and not above and (not stage or stage.there()):      # not over the opening
		over(PortQuestion.ask(_notes.pop_front(), ["OK"]), func(_answer: int) -> void: _tell())


## The mistakes in mods come once all their files have been looked at, and wait for a moment without a page.
func _process(delta: float) -> void:
	super(delta)
	if _looks >= 0 and WorkerThreadPool.is_task_completed(_looks):
		WorkerThreadPool.wait_for_task_completion(_looks)
		_looks = -1
		var all := Mods.news()
		if all:                                              # one that is damaged is named, and the original's file is used
			_notes.append("Some files of your mods cannot be used:\n" + "\n".join(Array(all.slice(0, MOST)).map(_broken)) + ("\nand %d more" % (all.size() - MOST) if all.size() > MOST else ""))
	if _notes:
		_tell()


## A mistake too long for the paper goes on in another line, behind the name of the mod.
static func _broken(said: String) -> String:
	return said if said.length() <= BROAD else said.replace(": ", ":\n")


## Nobody looks through the mods any more when the title is gone.
func _exit_tree() -> void:
	if _looks >= 0:
		mods.enough = true
		WorkerThreadPool.wait_for_task_completion(_looks)
		mods.enough = false


## What a game has that somebody plays, and a check has not: it saves by itself, begins fights with the zoom, and writes no lines on the console.
## A check that wants what the player has calls this too.
static func as_played(yes: bool) -> void:
	PortField.played = yes
	PortField.silent = yes
	PortAuto.on = yes


## The lines; "Continue" only with a saved game, "Load" also with those of the original. Without its pictures a plain page.
func _ready() -> void:
	PortPad.begin()
	PortScreen.begin()
	PortWarm.begin()
	as_played(get_tree().get_script() == null)           # not run by a check
	PortSettings.apply()
	get_window().title = "Radiata Stories"               # the project keeps its name: the folder of the saved games is called after it
	look(data, mods)
	list = Rows.new(5, 300, 26)
	list.has_pages = false
	_newest = PortSave.newest()
	var any := _newest != PortSave.NONE or not PortSave.earlier().is_empty() or not PortSaveOriginal.files(PortSave.cards).is_empty()
	if PortKnown.any_there(data):
		list.fill([["Continue", "", _newest != PortSave.NONE], ["New game", "", true], ["Load", "", any], ["Settings", "", true], ["Quit", "", true]], 0 if _newest != PortSave.NONE else 1)
	else:                                                # nothing to play with: only settings and the way out
		list.fill([["Continue", "", false], ["New game", "", false], ["Load", "", false], ["Settings", "", true], ["Quit", "", true]], 4)
	stage = PortTitleStage.open_title(data, mods)
	if stage:
		add_child(stage)
		list.hide()                                      # the stage draws the lines; it only keeps the cursor, and goes with the page
		add_child(list)
		stage.set_lines(list.texts.map(func(l: Array) -> Array: return [l[0], l[2]]), list.at)
		speak_by(stage.sound)
		if DisplayServer.get_name() == "headless":       # nobody looks
			stage.at_once()
		PortKnown.order_game(data)                       # behind the stage, which reads the lists of the sounds itself
		return
	var name_of := words("Radiata Stories", 64, GOLD)
	name_of.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var centred := CenterContainer.new()
	centred.add_child(list)
	ground(column([name_of, centred], 60), 1.0)


## Before the menu stands, a press only shortens what comes before it.
func act(what: String) -> void:
	if _then.is_valid():
		return
	if stage and not stage.there():
		if what in ["yes", "no"]:
			stage.skip = true
		return
	super(what)


## Start and a click shorten what comes before the menu.
func _input(e: InputEvent) -> void:
	if _then.is_valid():
		return
	if stage and not above and not stage.there() and (PortPad.pressed(e) == "start" or e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		stage.skip = true
	else:
		super(e)


## The mark of the drawn title follows the hand.
func _moved() -> void:
	if stage:
		stage.move_to(list.at)


## The line under the mouse, -1 = none.
func _under(point: Vector2) -> int:
	return stage.under(point) if stage else super(point)


## A page over the title; the title itself is quiet meanwhile.
func over(page: PortPage, then := Callable()) -> void:
	super(page, then)
	if stage:
		stage.quiet = true
		page.closed.connect(func(_answer: Variant) -> void: stage.quiet = false)


## There is nothing to go back to.
func _left() -> void:
	pass


## Goes on with the newest game, begins a new one, or opens a page.
func _chosen(n: int) -> void:
	match n:
		0: PortAgain.choose(self, PortSave.read(_newest), data, func(d: Dictionary) -> void: _grow_dark(_go_on.bind(d), str(d.get("room", ""))))
		1: _grow_dark(_before_game, FIRST_ROOM)
		2:
			if stage:
				stage.sound.clear(0, PortTitleStage.MUSIC_ENDS)      # from the press on, not only when the page is there (word 355); left again, the page calls it back
			PortVeil.dark(self, PortTitleStage.GOES_DARK, func() -> void:      # the page itself comes out of the dark and goes into it (Title_RunMenu, SavePage_IsLoading)
				over(PortSavePage.to_load(data), func(answer: Variant) -> void:
					if not answer is Dictionary:
						PortVeil.bright(self, LIGHTS)
						return
					if stage:
						stage.stay_dark()                # until the game is there
					_grow_dark(_go_on.bind(answer), str(answer.get("room", "")))))
		3: _open_settings()
		4: get_tree().quit()


## New Game: once the picture is dark and the music gone the settings come out of the dark; "Start game" begins, circle leads back to the title (Title_Settings 10382c50, Settings_Build 00417fb0).
func _before_game() -> void:
	_then = _before_game                                 # no button counts until then
	while PortVeil.wanted() and stage and stage.sound.changing():
		await get_tree().physics_frame
	_then = Callable()
	var page := PortSettings.before_game()
	_settings(page, func(begins: Variant) -> void:
		if begins:
			_new_game()
		else:
			_stay()
			PortVeil.bright(self, LIGHTS))
	PortVeil.bright(page, COMES)


## The settings from the title itself, with the same dark before and behind them.
func _open_settings() -> void:
	PortVeil.dark(self, PortTitleStage.GOES_DARK, func() -> void:
		var page := PortSettings.new()
		_settings(page, func(_answer: Variant) -> void: PortVeil.bright(self, LIGHTS))
		PortVeil.bright(page, COMES))


## The settings, with the piece of music they have on the title. They come before a new game, too (Title_Settings).
func _settings(page: PortSettings, then := Callable()) -> void:
	over(page, then)
	if stage:
		stage.in_settings = true
		page.closed.connect(func(_answer: Variant) -> void: stage.in_settings = false)


## The picture grows dark and the music goes before a game begins (Title_RunMenu 10383610); its first room and Jack are read meanwhile.
func _grow_dark(then: Callable, room: String) -> void:
	if not stage or DisplayServer.get_name() == "headless":
		then.call()
		return
	PortStock.order_room(data, room, mods)
	PortStock.order_person(data, "1083", mods)
	_then = then
	stage.grow_dark(func() -> void:
		_then = Callable()
		then.call())


## Begins the game that was read, or says that it could not.
func _go_on(d: Dictionary) -> void:
	if PortSave.go_on(get_parent(), d, data, mods):
		close(null)
	else:
		_stay()
		over(PortQuestion.ask(PortSave.not_loaded(d, data), ["OK"]))


## No game came of it: the title is seen again.
func _stay() -> void:
	if stage:
		stage.grow_bright()


## A field with real fights in the first room; the story begins there.
func _new_game() -> void:
	var field := PortField.new()
	field.fights = true
	get_parent().add_child(field)
	if field.start(data, mods, FIRST_ROOM, 1):
		field.new_game()
		close(null)
	else:
		_stay()
		field.queue_free()
		over(PortQuestion.ask(PortKnown.missing(data) if PortKnown.missing(data) else PortKnown.room_fault(data, FIRST_ROOM) if PortKnown.room_fault(data, FIRST_ROOM) else "The first room cannot be entered. " + PortHome.again(), ["OK"]))
