class_name PortSkip
extends CanvasLayer
## Skips a story scene or a film from the pause. The original only lets a button end the film of the title; everything else is our own.
## Nothing is jumped over: behind a black picture the game runs its usual rounds as fast as it can, lines go on by themselves, films are over at once and nothing is heard. So all a scene gives, sets and
## moves is there afterwards. It stops where the player is needed, and at the latest where Jack can walk (needs).

const FADES := 0.25                # seconds to the dark and back
const WORKS := 45000               # microseconds of rounds between two pictures: there are still enough of them for the word to move
const TELLS := 1.5                 # seconds of dark after which a word is shown
const SETTLES := 3                 # pictures drawn before it gets bright, so that the first one is whole
const FREE := 8                    # rounds nobody has Jack until the scene counts as over: between two of them he is free for a moment
const STUCK := 3000                # rounds in which nothing moves on: then it is shown again as it is
const LOOKS := 30                  # so often that is looked at
const MOST := 200000               # rounds at most, an hour of the game

const WORD := "Skip"
const EDGE := Vector2(300, 178)    # upper corner of the strip at the right, from the middle of the picture
const FURTHER := 107.0             # so much further out at most in a broad picture, as the name of a place
const LETTERS := Vector2(0.7, 1.4)
const TONE := 0x80216353           # colour of the letters, the one of the names of places
const SIGN := 32.0                 # a sign on our sheet, and how large it is drawn
const COLUMN := {"xbox": 1, "keys": 2}      # of the sheet for triangle; any other controller has the triangle itself

enum {OFF, DARKENS, RUNS, SETTLES_DOWN, BRIGHTENS}

static var now := false            # rounds are run unseen just now: sound, motors and films ask here

var state := OFF
var why := ""                      # what ended the last skip, for tests
var rounds := 0                    # it has run
var _field: PortField
var _veil := ColorRect.new()
var _word: PortFlat                # what is shown when it takes longer
var _inside := false               # the round that runs is one of ours
var _dark := 0.0                   # how black it is, 0 to 1
var _waits := 0                    # pictures still to be drawn
var _for := 0.0                    # seconds of dark
var _full := 1.0                   # how loud everything was
var _loud_known := false
var _free := 0                     # rounds nobody has had him
var _still := 0                    # rounds in which nothing has moved on
var _was: Array = []               # where everything stood then


## For this game; it goes with it.
static func over(of: PortField) -> PortSkip:
	var s := PortSkip.new()
	s._field = of
	s.layer = 30
	s._veil.color = Color.BLACK
	s._veil.modulate.a = 0
	s._veil.visible = false
	s._veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	s._veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(s._veil)
	return s


## Is it under way? Then no button of the game counts and no pause comes.
func busy() -> bool:
	return state != OFF


## Does the game wait for us? Its own rounds rest from the dark on until the picture is back; those we run ourselves do not.
func holds() -> bool:
	return state > DARKENS and not _inside


## Is there something to skip: a scene that has Jack, or a film, and nothing the player has to do himself? Talks with people, shops and signs are no scenes (kinds 13, 12 and 3 of the scripts).
func can() -> bool:
	if busy() or _field.fight or _field.showing or _field.people.days.night:
		return false
	return (_scene_runs() or _film_runs()) and needs() == ""


## A script of a scene file runs, and the player does not have Jack.
func _scene_runs() -> bool:
	return _field.state.flags[0] != 0 and _field.people.scripts.running(1, -1) != null


## A film of a scene runs.
func _film_runs() -> bool:
	return _field.people.show != null and _field.people.show.film > 0


## What the player has to do or should see himself, "" = nothing: a page, a fight, an answer, a paper to be read, a plate (something obtained, a new friend, the party), a script that asks for a button, or the night, when it falls behind the scene and is none of its own.
func needs() -> String:
	var people := _field.people
	if _field.page:
		return "page"
	if _field.fight or _field.showing or people.days.fighting and _field.fights:
		return "fight"
	if people.message.asks():
		return "question"
	if people.plate and people.plate.up:
		return "plate"
	if people.scripts.asked_buttons:
		return "button"
	if people.days.night > 1 and not _field.state.flags[0] and not people.scripts.running(1, -1):
		return "night"
	return ""


## Begins: the picture grows dark, the sound with it.
func begin() -> void:
	if busy():
		return
	state = DARKENS
	add_to_group(PortPage.OVER)                          # the look of a dream stands meanwhile, and nothing black gets into it
	_dark = 0
	_waits = 1                                           # the pause gives the sound back at the end of this picture
	_loud_known = false
	_veil.visible = true


## One picture.
func _process(delta: float) -> void:
	match state:
		DARKENS:
			if _waits:
				_waits -= 1
				return
			_grows(minf(_dark + delta / FADES, 1))
			if _dark >= 1:
				hide_away()
		RUNS:
			_for += delta
			_tell()
			var until := Time.get_ticks_usec() + WORKS
			while state == RUNS and Time.get_ticks_usec() < until:
				round_of()
		SETTLES_DOWN:
			_waits -= 1
			if _waits <= 0:
				state = BRIGHTENS
		BRIGHTENS:
			_grows(maxf(_dark - minf(delta, 0.05) / FADES, 0))
			if _dark <= 0:
				_over()


## So dark, and so much quieter.
func _grows(to: float) -> void:
	if not _loud_known:
		_full = AudioServer.get_bus_volume_linear(0)
		_loud_known = true
	_dark = to
	_veil.modulate.a = to
	AudioServer.set_bus_volume_linear(0, _full * (1 - to))


## It is dark: from here on the rounds run unseen. What sounds only once ends; music and noises without end belong to the room.
func hide_away() -> void:
	state = RUNS
	now = true
	why = ""
	rounds = 0
	_for = 0
	_free = 0
	_still = 0
	_was = []
	_field.people.scripts.asked_buttons = false
	_field.people.sound.end_single()
	PortPad.still()
	get_viewport().disable_3d = true


## One round of the game. Then: is it over?
func round_of() -> void:
	var people := _field.people
	rounds += 1
	why = needs()
	if not why:
		_field.press_on()
		_inside = true
		_field._physics_process(1 / 60.0)
		_inside = false
		if not is_inside_tree() or _field.is_queued_for_deletion():      # the end of the story: the title has come
			_give_back()
			state = OFF
			return
		PortLookGoes.drop()                                  # pages slide out with the pictures, and a script waits for it
		if _film_runs():
			people.show.end_film()
		people.show.cross = 0
		why = needs()
	if not why:
		_free = 0 if _is_held() else _free + 1
		if rounds % LOOKS == 0:
			var stands := _place()
			_still = _still + LOOKS if stands == _was else 0
			_was = stands
		if _free >= FREE:
			why = "free"
		elif _still >= STUCK or rounds >= MOST:
			why = "stuck"
	if why:
		_shows_again()


## Does the story still have him: a scene, a new room, a night or a fight?
func _is_held() -> bool:
	var people := _field.people
	return bool(_field.state.flags[0] or _field.state.flags[0x63]) or _field._busy or _field._led or people.leaving or people.days.fighting or people.days.night > 0


## Where everything stands that moves a scene on.
func _place() -> Array:
	var people := _field.people
	var out := [people.scene, people.room, people.message.begun, people.message._page, people.days.night]
	for r: PortScripts.Run in people.scripts.runs:
		if r.kind == 1:
			out.append(r.number << 20 | r.pc)
	return out


## Enough: a few pictures are drawn unseen, then it gets bright.
func _shows_again() -> void:
	now = false
	state = SETTLES_DOWN
	_waits = SETTLES
	_field.seen_again()
	_field.people.show.ghost.anew()
	if is_inside_tree():
		get_viewport().disable_3d = false
	if _word:
		_word.visible = false


## It is bright: the player has the game again. What he still holds was not meant for it.
func _over() -> void:
	_give_back()
	state = OFF
	_veil.visible = false
	PortPad.sleep()


## Everything as it was before.
func _give_back() -> void:
	now = false
	if is_in_group(PortPage.OVER):
		remove_from_group(PortPage.OVER)
	_dark = 0
	if _loud_known:
		AudioServer.set_bus_volume_linear(0, _full)
	_loud_known = false
	var seen := get_viewport() if is_inside_tree() else null
	if seen:
		seen.disable_3d = false


## The game ends in the middle of it.
func _exit_tree() -> void:
	if busy():
		_give_back()
		state = OFF


## A word with growing points, so that nobody takes the dark for a standstill.
func _tell() -> void:
	if _for < TELLS:
		return
	if not _word:
		_word = strip(_field.data, _field.mods, "Skipping...", null)
		add_child(_word)
	_word.visible = true
	if _word.things and _word.things[0].pieces:
		_word.things[0].pieces[0].seen = 9 + int(_for * 3) % 3
		_word.queue_redraw()


## The corner of the pause: the sign of the button and the word, on the brush stroke of the names of places.
static func prompt(data: String, mods: Mods) -> PortFlat:
	return strip(data, mods, WORD, sign_of(PortControls.in_hand()))


## The button for it on what the player has in hand; null without the sheet (tools/make_button_signs.py).
static func sign_of(hand: String) -> Texture2D:
	var sheet := Image.new()
	if sheet.load_png_from_buffer(FileAccess.get_file_as_bytes("res://port/pictures/skip_signs.png")) != OK:
		return null
	var one := sheet.get_height()
	return ImageTexture.create_from_image(sheet.get_region(Rect2i(int(COLUMN.get(hand, 0)) * one, 0, one, one)))


## A strip at the lower right with a word, and a sign before it.
static func strip(data: String, mods: Mods, word: String, sign_: Texture2D) -> PortFlat:
	var flat := PortFlat.open(data, "common", mods)
	var all := flat.make(-1)
	all.side = FURTHER
	var name_ := PortFlat.Piece.new()
	name_.text = word
	name_.size = Vector2(32, 32)
	name_.scale = LETTERS
	name_.shadow = Vector2(2, 2)
	name_.colour(PortFlat.Thing.tone(TONE))
	var long := flat.wide(word, LETTERS.x)
	name_.at = EDGE - Vector2(20 + long, 6)
	all.pieces.append(name_)
	if sign_:
		var s := PortFlat.Piece.new()
		s.bits = 0
		s.picture = sign_
		s.size = Vector2.ONE * sign_.get_width()
		s.scale = Vector2.ONE * SIGN / sign_.get_width()
		s.at = Vector2(name_.at.x - SIGN - 8, EDGE.y - 1)
		all.pieces.append(s)
		long += SIGN + 8
	if flat.there():
		var bar := PortPlaceSign.stroke(EDGE, long, true)
		PortPlaceSign.open_stroke(bar, PortPlaceSign.OPENS, 1, true)
		bar.order = 1
		all.pieces.append(bar)
	return flat
