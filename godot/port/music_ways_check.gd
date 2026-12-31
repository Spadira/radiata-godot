extends SceneTree
## The music on every way between two pieces, each gone once in play:  --headless --fixed-fps 60 -s port/music_ways_check.gd     (no pictures; about a minute)
## Load and the settings of the title, doors, a night, fights that are won and lost, a scene behind a fight, the page for saving, a loaded game.
## What should come is told by the original: who orders music there at all (Fight_Enter, Field_AfterFight, SavePage_OrderFiles, SavePage_Finish, Save_Apply, Settings_Build, script 0 of the rooms).

const WON := 52                    # piece of the result
const SCENE_PIECE := 23            # any piece for the place of the scenes
const FIGHT_PIECE := 29            # of the fight
const HOME := "a3"                 # room with piece 6
const OTHER := "1f5"               # with piece 7
const SCENE_AFTER := [701, 2]      # follows a fight and orders no music itself; it starts the script of the room, which does

var wrong := 0  # how many tests failed
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var mods := Mods.new("", false)  # none
var _heard: Array = []             # [round, place, piece] at every change
var _round := 0  # rounds since the list was begun


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## A game in this room, nothing drawn, its rounds ours to begin.
func _field(room: String) -> PortField:
	var f := PortField.new()
	f.fights = true
	root.add_child(f)
	f.start(data, mods, room, 1)
	_quiet(f)
	f.hand_out()
	f.state.party = [[1, false]]
	f.enter(room, 1)
	_until(f, func() -> bool: return false, 90)
	return f


## Nothing drawn, and the rounds are ours to begin.
func _quiet(f: PortField) -> void:
	f.people.show_figures = false
	f.set_physics_process(false)
	f.set_process(false)


## Notes what is heard now, if it is something else than before.
func _note(s: PortSound) -> void:
	_round += 1
	var now := [s.playing, s.piece]
	if not _heard or _heard[-1].slice(1) != now:
		_heard.append([_round] + now)


## Begins the list anew.
func _listen(s: PortSound) -> void:
	_heard.clear()
	_round = 0
	_note(s)


## Rounds until it is so, at most so many; -1 = never. Every half second a button is pressed.
func _until(f: PortField, until: Callable, most: int) -> int:
	for i in most:
		if until.call():
			return i
		if i % 30 == 29:
			if f.fight:
				f.fight.strike = true
			f._talk = not f.fight or f.showing != null or f._lost
		f._physics_process(1.0 / 60)
		if is_instance_valid(f) and is_instance_valid(f.people.sound):
			_note(f.people.sound)
	return -1


## The pieces heard, in their order, silence as 0.
func _pieces() -> Array:
	return _heard.map(func(x: Array) -> int: return x[2])


## Orders a fight against one creature that falls at the first blow, and waits for it. after: scene and script behind it; zooms: the old picture lies over its beginning, as when it is played with a window.
func _fight(f: PortField, after := [0, 0], zooms := false, out_of_scene := false) -> void:
	var days := f.people.days
	days.back = f.people.room
	f.state.after = after
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = FIGHT_PIECE, surprise = false, rules = PortFightEnd.WILD, order = []}
	days.against(1023, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	if out_of_scene:                                     # its script does this in the same round, with no step of the sound between
		f.people.sound.clear(2, 15)
		f._between()
	_until(f, func() -> bool: return f.fight != null, 60)
	if zooms:
		f.zoom = PortFightZoom.new()
		f.zoom._drawn = PortFightZoom.SETTLES + 1
		f.add_child(f.zoom)
	for x in f.fight.fighters:
		if x.side:
			x.values.record["hp"] = 1


## The whole check, in the order told above.
func _go() -> void:
	await process_frame
	PortSave.folder = "user://music_ways_check"
	PortSave.cards = "user://no_card"
	var f := _field(HOME)
	_doors(f)
	_night(f)
	_fights(f)
	_behind_zoom(f)
	_out_of_scene(f)
	await _saving(f)
	await _loaded()
	await _older()
	await _settings()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Script 0 of every room orders its piece; the one before fades for its 30 rounds. Another door to the same piece leaves it alone.
func _doors(f: PortField) -> void:
	_say(f.people.sound.piece == 6, "room %s has piece 6: %d" % [HOME, f.people.sound.piece])
	_listen(f.people.sound)
	f.enter(OTHER, 1)
	_until(f, func() -> bool: return false, 120)
	_say(_pieces() == [6, 7], "through a door: %s" % [_heard])
	_say(_heard[-1][0] in range(30, 45), "the old piece fades for 30 rounds first: %d" % _heard[-1][0])
	_listen(f.people.sound)
	f.enter(OTHER, 1)
	_until(f, func() -> bool: return false, 120)
	_say(_pieces() == [7], "a door to the same piece: %s" % [_heard])
	f.enter(HOME, 1)
	_until(f, func() -> bool: return false, 120)


## The night orders no music; the room, made anew, orders the piece that plays already.
func _night(f: PortField) -> void:
	_listen(f.people.sound)
	f.people.days.wake(0x0700, 0)
	_until(f, func() -> bool: return false, 240)
	_say(_pieces() == [6], "a night: %s" % [_heard])


## A scene takes its piece away over 15 rounds and begins a fight in the same round: the fade runs to its end (500.2 beside a recording: 11 rounds from noise 63 to the piece of the fight).
func _out_of_scene(f: PortField) -> void:
	var s := f.people.sound
	s.music(2, SCENE_PIECE, 25000, 0, 0)
	s.back_to(2)
	_until(f, func() -> bool: return false, 60)
	_fight(f, [0, 0], false, true)
	var took := _until(f, func() -> bool: return s.playing == 1, 60)
	_say(took in range(12, 22) and s.piece == FIGHT_PIECE, "out of a scene the fight's piece comes after its fade: %d rounds, piece %d" % [took, s.piece])
	_until(f, func() -> bool: return f.fight == null, 6000)
	_until(f, func() -> bool: return s.playing == 0, 300)


## Behind a fight nobody orders music but the scripts: the piece of the result goes on until the room or the scene orders its own.
func _fights(f: PortField) -> void:
	var s := f.people.sound
	_until(f, func() -> bool: return false, 200)
	_listen(s)
	var bars := ceili(f.people.bars * 8)                  # black bars go out first, in as many rounds; only then the music fades (Fight_Enter, steps 1 to 3)
	_fight(f)
	_until(f, func() -> bool: return f.fight == null, 6000)
	_say(s.places[1].number == WON, "when the fight is left the piece of the result has not been taken away: place %d, piece %d, noted %d" % [s.playing, s.piece, s.places[1].number])
	_say(s.places[0].kept > 0, "and the room's piece is still kept, at %.1f s" % s.places[0].kept)
	var at := s.places[0].kept
	_until(f, func() -> bool: return s.playing == 0, 300)
	_say(s.piece == 6 and s._came < 5 and s._coming == PortSound.RESUMED and at > 0, "then it goes on where it was, rising: piece %d" % s.piece)
	var want := [6, FIGHT_PIECE, WON, 6]
	_say(_pieces() == want, "a fight that is won: %s" % [_heard])
	_say(_heard[1][0] - bars in range(12, 22), "the room's piece fades for ten rounds before the fight's begins: %d, of them %d for the black bars" % [_heard[1][0], bars])
	_until(f, func() -> bool: return false, 200)
	_listen(s)
	_fight(f, SCENE_AFTER)
	_until(f, func() -> bool: return f.fight == null, 6000)
	_say(s.places[1].number == WON and s.playing == 1, "a scene behind the fight that orders no music does not end the piece of the result: %s" % [_heard])
	_until(f, func() -> bool: return false, 60)
	_say(s.playing == 0 and s.piece == 6, "the room's comes when the scene itself starts the script of the room: %s" % [_heard])
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.enter(HOME, 1)
	_until(f, func() -> bool: return false, 300)
	_say(s.piece == 6, "the next room has its own again: %d" % s.piece)


## The piece of the fight begins while the old picture still dissolves, not when it is gone.
func _behind_zoom(f: PortField) -> void:
	_listen(f.people.sound)
	_fight(f, [0, 0], true)
	_until(f, func() -> bool: return f.people.sound.piece == FIGHT_PIECE, 400)
	_say(is_instance_valid(f.zoom) and f.zoom.covers() and _heard[-1][0] < 22, "behind the old picture that dissolves the fight has its piece: %s" % [_heard])
	_until(f, func() -> bool: return f.fight == null, 6000)
	_until(f, func() -> bool: return false, 200)


## The page for saving keeps what plays and gives it back; the saved game notes place 2 always.
func _saving(f: PortField) -> void:
	var s := f.people.sound
	for scene: bool in [false, true]:
		if scene:
			s.music(2, SCENE_PIECE, 25000, 0, 0)
			s.back_to(2)
			_until(f, func() -> bool: return false, 60)
		var place := s.playing
		var piece := s.piece
		_listen(s)
		var page := PortSavePage.to_save(f)
		page._speaker = s
		root.add_child(page)
		for i in 90:
			s.step(0)
			_note(s)
		_say(s.playing < 0 and s.places[place].kept >= 0, "page for saving: silent after 60 rounds, place %d kept" % place)
		_say(PortSave.write(2 if scene else 1, PortSave.take(f)) == "", "saved with music %s" % [PortSave.take(f).music])
		page.queue_free()
		await process_frame
		await process_frame
		for i in 90:
			s.step(0)
			_note(s)
		_say(_pieces() == [piece, 0, piece], "and back: %s" % [_heard])
	s.music(2, SCENE_PIECE, 25000, 0, 0)
	f.queue_free()
	await process_frame


## A game saved in a scene's music has it again, and the room's own piece waits (Save_Apply); one saved without has the room's.
func _loaded() -> void:
	for place: int in [1, 2]:
		var f := PortSave.go_on(root, PortSave.read(place), data, mods)
		_quiet(f)
		_listen(f.people.sound)
		_until(f, func() -> bool: return false, 200)
		var s := f.people.sound
		_say([s.playing, s.piece] == ([0, 6] if place == 1 else [2, SCENE_PIECE]), "loaded, place %d: %s" % [place, _heard])
		if place == 2:
			s.clear(2, 15)
			s.back_to(0)
			_until(f, func() -> bool: return false, 60)
			_say([s.playing, s.piece] == [0, 6], "when the scene gives it up, the room's piece: %s" % [_heard])
		f.queue_free()
		await process_frame


## Games saved before this was minded: only the piece of a scene that played was in them, with silence behind a page it was lost, and the oldest have nothing.
func _older() -> void:
	for x: Array in [[[2, SCENE_PIECE], [2, SCENE_PIECE]], [[0, 0], [0, 6]], [[-1, 0], [0, 6]], [null, [0, 6]]]:
		var d := PortSave.read(1)
		d.erase("music")
		if x[0]:
			d.music = x[0]
		var f := PortSave.go_on(root, d, data, mods)
		_say(f != null, "an older saved game with music %s is read" % [x[0]])
		if f:
			_quiet(f)
			_until(f, func() -> bool: return false, 60)
			_say([f.people.sound.playing, f.people.sound.piece] == x[1], "its music: place %d, piece %d" % [f.people.sound.playing, f.people.sound.piece])
			f.queue_free()
			await process_frame


## The settings of the title have a piece of their own.
func _settings() -> void:
	var t := PortTitle.open(root, data, mods)
	await process_frame
	var stage := t.stage
	_say(stage != null, "the title is there")
	if not stage:
		return
	var s := stage.sound
	for i in 1500:
		if s.piece:
			break
		await physics_frame
	_say(s.piece == SCENE_PIECE, "the title has piece 23: %d" % s.piece)
	_listen(s)
	t._settings(PortSettings.new())
	for i in 60:
		await physics_frame
		_note(s)
	_say(_pieces()[-1] == PortTitleStage.SETTINGS_PIECE, "in its settings piece 38: %s" % [_heard])
	var closed := _round
	t.above.close(null)
	for i in 120:
		await physics_frame
		_note(s)
	_say(_pieces()[-1] == SCENE_PIECE and _heard[-1][0] - closed in range(45, 52), "and closed, its own again after 45 rounds: %s, closed at %d" % [_heard, closed])
	PortVeil.tried = true
	_listen(s)
	t._chosen(2)
	for i in 90:
		await physics_frame
		_note(s)
	_say(t.above is PortSavePage and _pieces() == [SCENE_PIECE, 0] and _heard[-1][0] in range(44, 53), "Load: its piece goes within 45 rounds of the press: %s" % [_heard])
	t.above.close(null)
	for i in 60:                                         # the page grows dark first
		if t.above is PortVeil:
			break
		await physics_frame
		_note(s)
	var veil := t.above as PortVeil
	_say(veil != null and veil._from == 1 and veil._rounds == 30, "left again, the title comes out of the dark in 30 rounds")
	for i in 60:
		await physics_frame
		_note(s)
	_say(t.above == null and _pieces()[-1] == SCENE_PIECE, "and its piece goes on: %s" % [_heard])
	PortVeil.tried = false
