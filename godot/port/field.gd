class_name PortField
extends Node3D
## Walking through the rooms without the original program: the rules in jack.gd, 60 rounds a second; what is seen lies between the last two rounds.
## Started by main.gd with "walk" (PLAY.cmd).

const ORDERS_AFTER := 6  # rounds after the result until the next room is ordered: 3 pictures of the original
const DARKENS := 60.0              # rounds a door takes to get dark (Room_SwitchUpdate 00271a40, step 1); how it gets bright is up to script 0 of the room: 10 rounds
const BUILDS := 5                  # rounds from then on until that script begins: a step of the change in each
const TAKES_HIM := 2               # rounds after the light begins until the player has him (Field_RoomChange 003845d0, steps 4 and 5)
const BEFORE_DOOR := 250           # + number of a door: the point before it, if there is one

const KICKS := 0x33                # noises of set 0: his foot swings
const MEETS := 0x32                # it meets somebody or a wall
const MEETS_OTHER := 0x16          # the same while flag 378 or 379 (hexadecimal) is set
const WORD_WAITS := 30             # rounds after it until a big word comes
const ROOM_COMES := [0x64, 0x7f]  # noise when the room of a fight shows, and how loud (script 1 of the scenes 1 to 4 beside a fight)
const SWISH := 0x63                # the picture of the room zooms away: a fight
const ROOM_SOUNDS := 298           # script of a room with its noises without end
const FIGHT_TAKES := 10.0          # rounds the piece of the room takes to fade then

var data := ""  # folder of the converted data
var mods: Mods  # what is changed
var room: Room  # that is shown
var ground: PortGround  # its floor
var rails: PortRails  # the walking camera
var walls: PortWalls  # what fades before the camera
var facing: PortFacing  # what depends on where the camera is
var order: PortRoomOrder  # in what order its see-through parts are drawn
var glow := PortGlow.new()  # soft glow round what is marked for it
var particles: PortParticles       # fire, dust, halos of the room
var panes: PortSubPictures         # windows that show leaves drifting behind them, null = none
var flare: PortLensFlare  # lamp in the lens, null in nearly every room
var jack := PortActor.new()  # whom the player leads
var motion: PortMotion  # what moves in the room
var air: PortAir  # light and fog
var figure: Person  # Jack's
var _dressed := "1083"              # the figure he has now
var state := PortState.new()  # of the game
var shadows := PortShadows.new()  # of everybody
var room_lamps: PortRoomLamps      # what the lamps of the room do to its things, null = nothing
var people := PortPeople.new()  # and scripts
var _worn := PortWornDeeds.new()    # what things worn do on the way
var camera := Camera3D.new()  # Godot's
var note := ""  # a line for whoever tests
var hand_guards := false  # for tests: cross is held
var zoom: PortFightZoom            # the last picture, growing while the fight is set up behind it
var hand_volty := false  # for tests: square is held
var hand := Vector2.INF            # a test's stick instead of the player's
var _dark := PortFade.new()  # over the picture
var _label := Label.new()  # room, hour and note; only with the notes on
var _busy := false                 # on the way through a door
var _way: Array = []               # that way: [room, way in, the room he leaves, is it getting dark for it]
var _black := 0                    # rounds the new room stays dark yet
var _comes_in := 0                 # and then until he can walk
var _goes_in := false              # the first half of that way: he walks into the door while it gets dark, and all goes on
var _left_door := false            # he has stepped off the door he came in by
var _was: Array[Transform3D] = []  # Jack's parts in the round before
var _is: Array[Transform3D] = []  # and now
var _eye_was: Array = []  # camera in the round before: eye, target, zoom, roll..
var _eye_is: Array = []  # and now
var _kick := false  # cross was pressed
var _kicked := false               # the kick that runs has been heard
var _talk := false  # circle was pressed
var _on := false                   # cross: the message goes on
var _leave := false                # circle: a question is left
var _talk_way := 0  # up -1 or down 1 in a list of answers
var _way_held := ""  # direction held for a question
var _way_waits := 0  # rounds until that one counts again
var _seen_for := -1                # rounds since the room of the fight shows; -1 = a lesson, whose own script opens it
var _jumped := true  # nothing is drawn between the last round and this
var _area := 0                     # camera area under him
const FREE_AFTER := 120             # rounds of 1/60 s after loading until it is asked whether he can take a step at all
var _free_in := 0                   # how many of them are left
var _led := false                  # a script has him, not the player
var _driven := false               # the script of a talk moves him, though it has not taken him from the player
var _doors: Array = []             # [number, own script, room, way in, conditions]
var _asker := PortScripts.open([0, 0, 0], 3, 0, 1)      # who asks the conditions of a door
var _next_was := ""  # room it leads to
var _next := []                    # room and way in behind the door he is going through
var _seen := {}                    # node -> opacity scripts have given it
var _presses := 0                  # buttons since the last round
var _in_scene := false  # a scene ran in the round before
var _bars := PortBars.new()        # the black bars
static var silent := false  # no lines on the console; says nothing about whether somebody plays
static var played := false         # somebody plays, no check runs it (PortTitle.as_played)
var fights := false                # false: a fight counts as won at once, for tests of the stories
var fight: PortFight  # null = he walks
var fight_show: PortFightShow  # bars, numbers, sparks
var calls: PortCalls               # what the party calls out in a fight
var link_choice: PortLinkChoice    # the small page of links in a fight
var rewards: PortRewards  # of this fight
var _verdict := -1                 # what the rules for the end said in this round, -1 = not asked yet
var showing: PortResultShow        # the fight is over and this is seen
var _result := 0  # how it ended
var _counts_later := false         # it is decided, but somebody of the party is still coming back to life
var _room_in := 0  # rounds until the room is ordered that comes behind the results, 0 = not wanted
var _home := []                    # what is given back after the fight: room, way in, darkness, bars, shown
var page: PortPage                 # the menu or the page for saving is open: everything stands
const CALM := 180                  # rounds after loading until creatures count as bumped into
var saved := {}                    # the game to go on with, set before start (PortSave)
var save_mark := ""               # of the saved game he plays from: the save page begins on it (PortSave.place_for); "" = never saved nor loaded
var game := ""                    # which game this is, from its beginning on, for the autosave (PortSave.game_of)
var word: PortBigWord              # "Ambushed!" before the camera, null = none
var clock_shown: PortFightClock    # the time left in a practice fight, null = none
var opening: PortFightOpening      # the flight of the camera when a fight begins, null = none
var fight_scene: PortFightScene    # the script beside the fight: a lesson, or the game over
signal ended                       # the game goes back to the title; tests listen
var _lost := false                 # the game is over
var _ahead := PortAhead.new()  # has files read before they are needed
var _tell := PortTell.new()  # short lines for the player
var skip: PortSkip                 # runs a scene to its end unseen, from the pause
var _auto := PortAuto.new()        # saves after every change of room
var _known := {}                   # spells of the companions before the fight
var _piece_waits := false          # the music of the fight has still to be ordered
var _side_was := 0                 # L2, R2 of the round before
var _side_way := 0  # left -1 or right 1 since the last round
var _turbo_since := 0              # F6 went down, msec; 0 = it is not held
var _setting_up := false           # script 0 of the room he has come into still runs, and flag 63 belongs to it
var _alone := 0                    # rounds he was held without any script of a talk, a scene or the room
const MOST_HELD := 7200            # so many he may be held while the script that did it still runs: on the way home of those he has saved nobody speaks


## Reads everything that stays for the whole game and enters the first room by that way in. false = the figure of Jack is missing.
func start(folder: String, with: Mods, id: String, way_in: int) -> bool:
	data = folder
	mods = with
	PortHair.in_fights = false                             # a game that ended in a fight went to the title without leaving it
	jack.moves = PortMoves.open(data, "1083")
	jack.moves.add(data, 1, "1083_2_1")                    # for doors; the start script of every room orders it
	jack.id = 1
	jack.shown = true
	figure = Person.open(data, "1083", mods)
	if not figure or not jack.moves.has(PortJack.STAND):
		return false
	add_child(figure)
	jack.own = PortOwn.open(data, "1083", figure)
	jack.face = PortFace.open(data, "1083", jack.moves, figure)
	add_child(people)
	shadows.open(data)
	add_child(shadows)
	people.leader = jack
	people.dress = _dress
	if fights and not PortKnown.fights_there(data):      # a fight without its tables would only stop the story
		fights = false
		print(PortKnown.missing(data))
	if fights:
		PortKnown.order(data)
	people.saving.connect(_save_page)
	people.boxing.connect(_box_page)
	people.room_wanted.connect(_room_page)
	people.companions_wanted.connect(_party_page)
	PortCompanion.outfit = func(who: int) -> int: return people._one(who).clothes if is_instance_valid(people) and people._one(who) else 0
	people.travelling.connect(_travel_page)
	people.job_page = _job_page
	people.swap_page = _swap_page
	people.reels_page = _reels_page
	people.learning.connect(_lessons_page)
	if people.open(data, mods, state) and saved:
		if not PortSave.give(self, saved):
			return false
		for who: int in state.chosen:                    # games saved before companions gave back a chosen ability when they left
			if not state.party.any(func(p: Array) -> bool: return p[0] == who):
				PortCompanion.gives_back(state, data, who)
	elif people._plans:
		people.days.begin()
		people.days.new_day()
		people.begin_day()
	else:
		note = "Without people. " + PortHome.again()
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.near = 0.1
	camera.far = 1500
	add_child(camera)
	camera.cull_mask = 1 | PortGlow.LAYER | PortWarp.LAYER | PortWarp.BODY      # not the bodies that throw shadows
	PortFraming.on(camera)
	add_child(glow)
	var layer := CanvasLayer.new()
	add_child(layer)
	_dark.color = Color.BLACK
	_dark.modulate.a = 0
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_bars)
	layer.add_child(_dark)
	_label.position = Vector2(16, 12)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(_label)
	layer.add_child(_tell)
	PortPad.begin()
	PortScreen.begin()
	PortWarm.begin()
	add_child(PortAway.over(self))
	skip = PortSkip.over(self)
	add_child(skip)
	return enter(id, way_in) if not saved else _go_on(id)


## A saved game made where no step is possible, behind a wall, would be lost: he is put at the nearest place where one comes into this room from another.
## Our own: the original saves only at places of its choice. Asks for nothing but a single step, so that a place that only a script or a gate leads out of stays as it is,
## and only after two seconds in the player's hands: the scripts of the room lay bridges and open gates first.
func _free_him() -> void:
	if _led or people.holds_leader() or fight:
		return
	_free_in -= 1
	if _free_in > 0 or not ground.shut_in(jack.at):
		return
	var best := []
	for d: Array in _doors:
		var spot := ground.entry(int(d[0])) if d[2] else []
		if spot and not ground.shut_in(spot[0]) and (not best or jack.at.distance_to(spot[0]) < jack.at.distance_to(best[0])):
			best = spot
	if not best:
		print("saved game: no step is possible at %s in %s, and no entry was found" % [jack.at, room.id])
		return
	print("saved game: no step is possible at %s in %s; put at the entry %s" % [jack.at, room.id, best[0]])
	jack.enter(ground, best[0], best[1])
	_area = ground.camera
	people.note_here()                                   # (1022) else whatever brings him back to where he was, a scene or a fight that cannot begin, puts him into the shaft again, and nobody asks a second time
	people.wild.calm = CALM                              # (1022) the protection after loading counts from here: creatures may live beside the entry he did not choose himself


## What things, abilities and blindness add to and take from those who walk along.
func _bonus_anew() -> void:
	for who: int in [1] + state.party.map(func(p: Array) -> int: return p[0]):
		PortBonus.renew(state, data, who)


## Where the game was saved: the same place, and what a scene was to play next (Field_Begin).
func _go_on(id: String) -> bool:
	var music: Array = saved.get("music", [-1, 0])
	people.sound.music(2, int(music[1]), 25000, 0, 0)    # the piece of scenes is always noted, and plays when it did so then; before the room, whose own piece then has to wait (Save_Apply)
	if int(music[0]) == 2:
		people.sound.back_to(2)
	if not enter(id, 1, [Vector3(saved.at[0], saved.at[1], saved.at[2]), float(saved.heading)]):
		return false
	_bonus_anew()
	_free_in = FREE_AFTER
	people.note_here()
	_auto.room = people.room                             # what was just loaded needs no autosave
	if state.after[0]:
		var then := state.after
		state.after = [0, 0]
		people.play_scene(then[0], then[1], false)
	saved = {}
	people.wild.calm = CALM
	return true


## A flag or bed opens the page for saving; the script that asked for it waits until it is closed.
func _save_page() -> void:
	if DisplayServer.get_name() == "headless" and not has_meta("pages"):
		return
	people._windows[19] = 0
	people.note_here()
	var page_for := PortSavePage.to_save(self)
	page_for.by_script = true
	_show_page(page_for, func(_answer: Variant) -> void: people._windows[19] = 1)


## A shop, a shelf or the phonograph; the script waits until it is closed.
func _box_page(how: int, from: int, to: int, only: int) -> void:
	if DisplayServer.get_name() == "headless" and not has_meta("pages"):
		return
	people._windows[7] = 0
	var p: PortPage = PortShopPage.open(self, how, from, to, only) if how >= PortGoods.BUY else PortBoxPage.open(self, how, from, to, only)
	if PortForge.open_next and how == PortGoods.BUY:
		p.free()
		p = PortForgePage.at_smith(self, PortForge.smith)
	PortForge.open_next = false
	_show_page(p, func(answer: Variant) -> void: people._windows[7] = answer if answer is int else 2)


## Somebody joins the full party.
func _room_page(who: int) -> void:
	_show_page(PortMakeRoomPage.open(self, who), func(goes: Variant) -> void: people.make_room(goes if goes is int else 0))


## The list of friends: who comes along.
func _party_page() -> void:
	if DisplayServer.get_name() == "headless" and not has_meta("pages"):
		return
	people._windows[13] = 0
	_show_page(PortPartyPage.open(self), func(answer: Variant) -> void: people._windows[13] = answer if answer is int else 2)


## Puts a page of menus over the game; the world stands until it closes. then: called with its answer.
func _show_page(p: PortPage, then := Callable()) -> void:
	PortFlat.grow_old(state.rounds)
	page = p
	p.layer = 20
	if calls:
		calls.end_heard(true)
	people.show.close_sign()                             # the pages of the game close window 5
	add_child(p)
	p.closed.connect(func(answer: Variant) -> void:
		page = null
		PortPad.sleep()                                  # what is still held was meant for the page
		_dress(true)
		if then.is_valid():
			then.call(answer))


## The menu or the map while walking: the picture grows dark before it and bright behind it. Noises and voices of the room go on unheard from the dark until it closes, within 12 rounds each way, and for 30 rounds he cannot kick; music, and what the page itself orders, are heard (Program_ToMenu, Sound_MuteAll, Sound_UnmuteAll). Other pages, that of a travel statue too, are windows of the field and silence nothing.
func _show_unheard(p: PortPage) -> void:
	if p is PortMenu:
		PortSheets.order(data, "menu", mods)             # while it grows dark
	_show_page(p, func(_answer: Variant) -> void:
		people.sound.mute(false)
		people.rest_from_kick = 29                       # and the round in which it closes
		PortVeil.bright(self, PortPage.COMES))
	p.come_up(func() -> void: people.sound.mute(true))


## Nobody but the player has him, he stands on the ground, and nothing is going on (Jack_Update: neither a scene nor an answer runs, nor any script of kind 12 or 13).
## The flags are asked themselves: _led is only brought up to date at the beginning of a round, and in the picture after a fight in a scene he would be free; a game saved there has lost its scene.
func may_open_menu() -> bool:
	return not (jack.in_air() or state.flags[0] or state.flags[0x63] or people.scripts.running(12, -1) or people.scripts.running(13, -1) or page or fight or _busy or _led or people.talking() or people.message.up or people.days.fighting or people.days.night or people.leaving or people.dark > 0)


## A new game: nothing has happened yet, and scene 500 begins.
func new_game(finished := {}) -> void:
	game = PortSave.new_mark()
	state.flags.fill(0)
	state.vars.fill(0)
	state.vars[0] = PortState.draw()                     # the next number by chance
	state.party.clear()
	state.things.clear()
	state.lies.clear()
	state.worn.clear()
	state.worn_slots.clear()
	state.marks.clear()
	state.chosen.clear()
	state.lent.clear()
	state.clock = 0
	people.days.begin()
	for one: PortPeople.One in people.ones.values():
		people._leave(one)
		one.plan = null
		one.number = 0
		one.weight = 0
		one.ends = -1
		one.room = PortPeople.NOWHERE
	people._book.clear()                                 # start() has dealt a night for the room that waits here; the story begins without one (Field_Begin 00384ed0, NewGame_Start 10382de0)
	hand_out()
	PortWornDeeds.call_her(people)
	if finished:
		PortAgain.carry(self, finished)
	people.scripts.runs.clear()                          # no room is there yet: under the first film nothing of the one that waits here is heard
	people.show.close_sign()                             # nor is its name seen
	people.sound.begin_anew()
	people.play_scene(500, 1, false)


## NewGame_Start: before the story begins, script 2 of scene 800 gives everybody their things, puts them on, and sets Jack's combos.
func hand_out() -> void:
	var flag := state.flags[0]
	people.play_scene(800, 2, false)
	state.flags[0] = flag                                  # it is no scene: the program runs it to its end by itself, and nobody would take the flag back
	for i in 600:
		if not people.scripts.running(1, 2):
			return
		people.scripts.step(1)
	push_warning("scene 800 does not end")


## A night, and what comes behind a fight: true = the room was made anew.
func _between(result := PortFightEnd.WON) -> bool:
	var days := people.days
	if days.fighting and fights and not fight and not _home:
		if skip and skip.busy():                         # the fight takes the picture on the screen with it, and that is black
			return false
		if not people.clear_for_fight():
			return false
		if _begin_fight():
			return true
	if days.fighting:
		var names: Array = days.fight.against.map(func(n: int) -> String: return people.names.get(str(PortPeople.file_of(n)), "somebody"))
		note = "" if _home else "A fight against %s. Fights are not moved over yet: it counts as won." % ", ".join(names)
		if note and fights:                              # never without anybody knowing: the player loses a fight by it
			push_error("The fight in room %x cannot begin (named: %x, by the field: %x): it counts as won." % [people.room, days.fight.room, days.fight_room])
		if note:
			print(note)
		var then: Array = state.after if people.has_scene(state.after[0]) else [0, 0]      # without a scene he comes back to the room as usual, else he would stand in the dark for good
		var to := days.back if _home and days.back >= 0 else people.room      # a fight that could not begin leaves him where he is
		state.after = [0, 0]
		days.back = -1
		if not _home:                                    # (1022) where he is, not where he came in or was loaded
			people.note_here()
		days.win(result)
		people.scripts.runs.clear()
		people._leave(people.ones[PortDays.EVENT])       # the story director has gone with the others: his script begins anew, also if it is the same room (Fight_Enter, Person_EnterLeave)
		_auto.room = -1
		people.scene_over()
		people.led.wears = 0                                 # after a fight his own clothes (Field_Begin)
		state.flags[0] = 0
		state.flags[0x63] = 0
		if not then[0] or not days.fight.makes_room:
			people.start_bits = 1 if then[0] else 3      # script 0 of the room is the business of the scene that follows (Field_AfterFight)
			_again(to)
			people.set_up_waits = then[0] != 0
		_home = []
		if then[0]:
			people.play_scene(then[0], then[1], false)
		elif people.dark > 0 and people._dark_to > 0:    # else the start script of the room brings the light, in 10 rounds
			people.fade(0, 15)
		return true
	if days.night and not _sleeps:
		people.sound.falls_asleep()
	if days.night > 1 and people.dark < 1:
		if people._dark_to < 1:
			people.fade(1, 15)
	elif days.night and _sleeps:                         # the picture of the night, until its script ends (Night_Update, step 11)
		_slept += 1
		if not _made:                                    # the clock goes over the black while the original reads its new day
			if _sleeps.pc and _slept <= NIGHT_LOADS:
				return false
			_made = true
			if _make_day():
				people.scripts.stop(_sleeps)             # a scene has begun in the room: its file takes the place of that of the night, whose picture ends at once (Script_RunAll, Night_Update, steps 11 and 12)
				_sleeps = null
				people.show.layers.clear()
				people.sound.wakes()
				if days.night == 3:
					people.fade(0, 15)
				days.night = 0
				return true
			people.dark = 1
			people.fade(1, 1)
			state.flags[NIGHT_OVER] = 1
			return true
		if _sleeps.pc and _slept < NIGHT_MOST:
			if _sleeps.pc > _sleeps.words.find(NIGHT_OVER):  # it has asked whether all is ready, and comes to waking up
				people.sound.wakes()
			return false
		people.scripts.stop(_sleeps)
		_sleeps = null
		people.show.clear()
		people.sound.wakes()
		state.flags[NIGHT_OVER] = 0
		if days.night == 3:
			people.fade(0, 15)
		days.night = 0
	elif days.night == 1:                                # neither dark nor picture
		_make_day()
		days.night = 0
		people.sound.wakes()
		return true
	elif days.night:
		people.message.close()
		people.dark = 1
		people.fade(1, 1)
		_show_night()
		return true
	return false


## The new day behind the black: clock, plans, the room he wakes in (Night_Update, steps 4 to 9). true = a scene has begun in that room.
func _make_day() -> bool:
	var to := people.led.room
	to = to if to > 0 and to != 9999 else people.room
	people.message.close()
	people.asleep = false
	people.loose_go = true                               # the script of the night runs like that of a scene, but creatures and things do not come along: the room brings its own again (order b3 of Night_Update, step 7)
	people.led.held.clear()                              # his weapons are put on anew (step 9)
	people.hang_worn(people.led)
	if to == people.room:                                # he wakes where he lay; into another room he comes by the noted way (Night_Update, step 4)
		people.note_here()
		people.end_scripts_of_room()                     # before the clock is set, and while he still stands on its floor: a mushroom cap that is down gives him another place (Room_TakeOut)
	people.days.new_day()
	_auto.room = -1
	people.led.wears = 0                                 # he gets up in his own clothes (step 8 of the change of day)
	people.begin_day()
	for f: int in [0x10e, 0x399]:                        # the room neither gets bright by itself nor shows its name; its script takes the flags back
		state.flags[f] = 1
	var before := people.scripts.runs.duplicate()
	_again(to)
	told_of("day %d, %s" % [state.clock / PortState.DAY, state.hour_text()])
	return people.scripts.runs.any(func(r: PortScripts.Run) -> bool: return r.kind == 1 and r.pc and not r in before)


const LEAVES_OUT := [0x10a, 0x10b, 0x10c, 0x10d, 0x10e, 0x113, 0x399, 0x1258]  # flags: music, light, setting up, people, brightness, (nothing), name, noises
const NIGHT_OVER := 0x144          # flag: everything is ready, the picture of the night may go
const NIGHT_LOADS := 95            # rounds the clock ticks before the new day is there. The original reads from the disc meanwhile, on the console longer; this is the recompiled one, whose disc answers at once. Less than 16 and the clock never comes into the picture: ending its ticking ends its way in, too
const NIGHT_MOST := 600            # rounds after which it goes in any case
var _sleeps: PortScripts.Run       # the script that shows the night
var _slept := 0                    # rounds it has run
var _made := false                 # the new day is there behind it

## Script 1 of scene 800 shows its picture over the dark while the new day is made: a clock that comes in at the upper left, whose hand ticks until flag 144 tells that all is ready (Night_Update, steps 2 to 11).
func _show_night() -> void:
	people.command(6, 0, PackedInt64Array([PortPeople.SLEEP_SCENE]), PortScripts.open([0, 0, 0], 1, 0, 1))
	_slept = 0
	_made = false
	state.flags[NIGHT_OVER] = 0
	people.fall_asleep()
	_sleeps = people.scripts.start(1, 1, 0)
	if not _sleeps:                                      # no such script: straight on to the morning
		_sleeps = PortScripts.open([0, 0, 0], 1, 1, 0)
		_sleeps.pc = 0


## The room a fight takes place in; room: as its description names it, ffff = the one of this part of the field, 0 = here.
func fight_place(room_: int) -> int:
	var to: int = people.days.fight_room if room_ == 0xffff else people.room if room_ == 0 else room_
	return 9 if to == 0 else 0 if to == 1000 else to


## Fight_Enter: into the room of the fight. false = that room is not converted.
func _begin_fight() -> bool:
	var days := people.days
	var to := fight_place(days.fight.room)
	_ahead.foes(self, true)                                # who was named in this very round is read by several threads, not here
	people.sound.stop(15, 0, 0, 1)                       # every noise of the room ends (Fight_Enter)
	var plain: bool = days.fight.get("plain", false)
	zoom = null if plain else PortFightZoom.over(self, data, silent and not played)      # takes the picture that is on the screen now, before the room changes. Not for the six fights without show, all lessons: they come out of the dark by their own script (Fight_Enter, second argument)
	var home := [people.room, people.way_in, people.dark, people.bars, jack.shown]
	var before := days.back
	days.back = people.room                              # whatever command 1c had noted before, however long ago; only what is ordered from here on counts (Fight_Enter, step 2)
	people.note_here()
	people.note_stands()
	people.way_in = 0                                    # and the place in it
	people.end_scripts_of_room()                         # while he still stands on its floor: they ask on which piece
	if not plain:
		people.sound.clear(0, FIGHT_TAKES, true)         # the room's piece goes on from there after the fight
	state.flags[PortState.FIGHT_ON] = 1                            # the start script of a room has a part of its own for fights, and nothing of the usual one runs (Fight_Init; Fight_Enter, step 3)
	_leave_out([0x10a, 0x10d, 0x10e])
	var there := enter("%x" % to, 1)
	_leave_out([])
	if not there:
		state.flags[PortState.FIGHT_ON] = 0
		days.back = before
		if zoom:
			zoom.queue_free()
		return false
	_home = home
	for n: int in walls.opacity():
		_paint(n, 1.0)
	walls = PortWalls.of_fight(data, "%x" % to)
	people.bare_for_fight()
	var clothes := {1: people.led.clothes}
	for one: PortPeople.One in people.ones.values():
		clothes[one.id] = one.clothes
	var with: Array = []                                 # only whom the order names comes in (Fight_MakeFighters): a duel is Jack's alone, whoever walks with him
	if not days.fight.order.any(func(o: Dictionary) -> bool: return int(o.words[2]) & 15 == 0):      # an order of a test
		with = state.party.map(func(p: Array) -> int: return p[0])
		if not 1 in with:
			with.push_front(1)
	fight = PortFight.new(data)
	people.current_fight = fight
	fight.end = PortFightEnd.new(days.fight.get("rules", PortFightEnd.USUAL))
	rewards = PortRewards.new(state, data)
	add_child(fight)
	fight.surprise = days.fight.get("surprise", false)
	fight.puts_off = zoom != null
	fight.begin(data, mods, ground, days.fight.order, with, state.leads, clothes, people.show_figures, state)
	fight.camera_of(days.fight.get("scene", PortFightScene.USUAL), rails)
	rewards.start(fight)
	PortPractice.begins(people)
	clock_shown = PortFightClock.open(data, mods, fight) if PortPractice.is_one(people) else null
	if clock_shown:
		fight.add_child(clock_shown)
	days.fight["surprise"] = fight.surprise              # scripts ask for it
	word = PortBigWord.open(data, mods, PortBigWord.SURPRISE) if fight.surprise and people.show_figures and days.fight.get("scene", PortFightScene.USUAL) <= PortFightScene.STAR else null      # a lesson has none
	if word:
		fight.add_child(word)
	if fight.led and fight.led.id == 1:
		var a := fight.led.actor as PortFighter
		a.blows.combo = state.combo(int(fight.led.values.weapon["weapon"]["sort"]) if fight.led.values.weapon else 0)
	fight.played = PortPlayed.open(fight, state, data)
	fight.decided = func() -> bool:
		_verdict = fight.end.step(fight)
		return _verdict != 0
	fight.film_for = func(b: PortBlast) -> PortFilm: return PortFilm.of(self, b)
	_known = _spells()
	people.visible = false
	people.show.close_sign()                             # the name of the room belongs to the program of the field, which goes (PlaceName_Program 003905b0, Window_CloseProgram)
	people.steps.clear()                                 # nor what their feet have left
	people.dark = 0
	people.bars = 0
	jack.shown = false
	if not plain:
		people.sound.noise(0, SWISH, PortPage.LOUD, 0x50000000)
	_piece_waits = true
	var names := []
	for f in fight.fighters:
		if f.side:
			names.append(f.values.record.get("name", "somebody"))
	note = "A fight against %s.\n%s strikes, %s guards, twice dodges. %s: commands and things." % [", ".join(names), PortControls.called("circle", PortPad.by_pad), PortControls.called("cross", PortPad.by_pad), PortControls.called("L1", PortPad.by_pad)]
	told_of("fight in room %x: %s, against %s" % [to, fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 0).map(func(f: PortFight.Fighter) -> int: return f.id), ", ".join(names)])
	fight_show = PortFightShow.open(data, mods, fight, people.sound)
	fight.add_child(fight_show)
	link_choice = PortLinkChoice.open(self)
	fight.add_child(link_choice)
	calls = PortCalls.beside(self, fight)
	fight.add_child(calls)
	var beside: int = days.fight.get("scene", PortFightScene.USUAL)
	if beside in PortFightScene.LESSONS:
		fight.played.keep_by_hand()
		for window: int in [PortFightShow.LEAD_WINDOW, PortFightShow.PARTY_WINDOW]:      # only the practice parts have the bars, by order of their scripts
			fight_show.window_order(window, PortFightShow.GO_OUT)
	if beside in PortFightScene.LESSONS or beside == PortFightScene.STAR:
		_play_beside(beside, 2 if beside == PortFightScene.STAR else 1)
	_seen_for = 0 if beside <= PortFightScene.STAR else -1
	opening = PortFightOpening.over(fight, people, data, beside) if zoom and _seen_for == 0 else null
	if opening:
		fight.add_child(opening)
	_jumped = true
	_round_done()
	return true


## For whoever runs the port from a test. A line on the console takes a sixtieth of a second, so a played game writes none.
static func told_of(text: String) -> void:
	if not silent:
		print(text)


## The script that runs beside this fight, out of scene file `scene`.
func _play_beside(scene: int, number: int) -> void:
	fight_scene = PortFightScene.beside(self, fight, scene)
	if not fight_scene:
		push_warning("no scenes for fights: run SETUP.cmd again")
		return
	fight.add_child(fight_scene)
	fight_scene.play(number)
	people.dark_as(fight_scene)


## Until there are figures in the picture for it: who was hit, for how much, and what is left.
func _tell_hits() -> void:
	for f in fight.fighters:
		var a := f.actor as PortFighter
		for d: Dictionary in a.news:
			var name: String = f.values.record.get("name", "somebody")
			var told := "%s: %s" % [name, "%d back" % d.damage if d.get("gain", false) else "missed" if d.missed else "%d%s%s, %d of %d left%s" % [d.damage, ", critical" if d.critical else "", ["", ", guarded", ", guard broken"][d.how], int(f.values.record["hp"]), f.values.most_hp(), ". Defeated." if a.defeated else ""]]
			told_of(told)


## person -> how many spells he knows.
func _spells() -> Dictionary:
	var out := {}
	for p: Array in state.party:
		if PortCompanion.is_one(state, p[0]):
			out[p[0]] = PortCompanion.spells(state, data, p[0])
	return out


## Whoever has learned a spell by this fight, or a higher rank of one.
func _tell_spells() -> void:
	var said := PackedStringArray()
	var now := _spells()
	for who: int in now:
		for s: Dictionary in now[who]:
			if not _known.get(who, now[who]).any(func(o: Dictionary) -> bool: return o.k == s.k and o.rank == s.rank):
				said.append("%s has learned %s Lv.%d" % [PortMenu.name_of(data, who), PortSpellList.called(data, s), s.rank])
	if said:
		_tell.say("\n".join(said))


## Back to where the fight was met.
func _leave_fight() -> void:
	var ended_in: Variant = null                         # colour in which the pages went: near white when somebody fled, else black
	if showing:
		ended_in = Color(showing._dark.color, 1)
		showing.queue_free()
		showing = null
	people.sound.stop(15, 0, 0, 1)                       # and here every noise of the fight (Fight_Free)
	people.current_fight = null
	fight.queue_free()
	fight = null
	_presses = 0                                         # the scripts read the pad anew in each round: nothing pressed in the fight is left for them
	_counts_later = false
	PortHair.in_fights = false
	state.flags[PortState.FIGHT_ON] = 0                            # Fight_Free
	PortCompanion.rest(state, data, false)
	_tell_spells()
	_bonus_anew()                                        # who comes out of it blind has no evasion and luck
	link_choice = null
	calls = null
	fight_scene = null
	opening = null
	clock_shown = null
	word = null
	people.visible = true
	people.dark = _home[2]
	if ended_in != null:                                 # that fade stays over everything until a script makes it bright, and the start script of the room does so out of the colour of the last fade (word 129 of most: f010000a, Cmd67_Fade 002d7d90)
		people.dark = 1
		people._dark_to = 1
		people.dark_colour = ended_in
	people.bars = _home[3] if people._bars_to else 0.0   # those of a talk that led to the fight are gone
	jack.shown = _home[4]
	people.room = _home[0]                               # the piece of the fight goes on: only a script calls the room's back, its own start script or the scene that follows (Field_AfterFight orders no music)
	var at := people.back_at
	var way := people.back_turn
	jack.at = at
	jack.heading = way


## What the buttons of the additions do in this round of a fight.
func _extra_buttons() -> void:
	var p := fight.played
	var how: int = PortSettings.now.stick if PortExtras.lead_others else 2
	var side := int(PortPad.down("R2")) - int(PortPad.down("L2"))
	p.select = PortPad.down("select")
	p.circle = PortPad.down("circle")
	fight.turning = side if how and not p.select else 0
	if side and side != _side_was and (how == 0 or p.select):
		p.shoulder = side
	_side_was = side
	if how < 2 and not showing:
		fight.turn_by_stick(PortPad.second())
	if p.arrow():
		p.side_way = _side_way
	_side_way = 0


## The ear is with the camera again, wherever a scene had put it, and the room of the fight begins its noises without end: wind, water, fire (words 165 and 166 of script 1 of the scenes 1 to 4 beside a fight: listener, start script 298). The lessons have only the first, in their own script. Leaving the fight ends the noises (Fight_Free).
func _let_room_sound() -> void:
	people.sound.hear_from()
	people.scripts.start(3, ROOM_SOUNDS, 1)


## One round of the opening of a fight, from the one on in which its room shows: the noise of it, and after half a second "Ambushed!", still while the old picture dissolves (script 1 of the scenes 1 to 4 beside a fight).
func _open_round() -> void:
	if not _seen_for:
		_let_room_sound()
		people.sound.noise(0, ROOM_COMES[0], ROOM_COMES[1], 0)
	_seen_for += 1
	if word and _seen_for > WORD_WAITS and not showing:
		if not word.begun:
			people.sound.noise(0, PortBigWord.NOISE, PortBigWord.LOUD, 0)
		word.step()
		if word.over:
			word.queue_free()
			word = null


## One round of a fight: the buttons, the fight itself, its scene, calls and bars, and what follows when it is decided.
func _fight_round() -> void:
	if _piece_waits and (people.sound.under_way() or people.days.fight.get("plain", false)):       # the fade of the piece of the room, or of a scene that just ended, has begun: it goes on to its end, and only then this one begins (Fight_Enter, step 3)
		_piece_waits = false
		people.sound.music(1, people.days.fight.music, 25000, 0, 0)
		people.sound.back_to(1)
	if _seen_for >= 0 and not (is_instance_valid(zoom) and zoom.covers()):
		_open_round()
		if is_instance_valid(opening) and opening.step():
			_jumped = true
	if is_instance_valid(zoom) and zoom.holds(fight, [fight_show, fight_show.flat, link_choice], fight_scene != null and _seen_for < 0, is_instance_valid(opening) and opening.flies()):
		_talk = false                                    # a button pressed now is lost
		_kick = false
		_on = false
		_leave = false
		_side_was = int(PortPad.down("R2")) - int(PortPad.down("L2"))
		if fight.played:
			fight.played.lose()
		if _seen_for > 0:                                # the room is seen: only the fight waits, not the room nor the camera (Fight_Begin)
			_room_goes_on()
		else:
			people.sound.step(state.clock)               # behind the old picture the music changes already
		return
	_extra_buttons()
	var stick := hand if hand.is_finite() else PortPad.stick()
	if not hand.is_finite() and link_choice and (link_choice.takes_ways() or PortPad.by_pad):       # the direction buttons are for the links
		stick = PortPad.analog()
	fight.stick = Vector2(stick.x, -stick.y)
	fight.cross = hand_guards or PortPad.down_or_tapped("cross")
	fight.square = hand_volty or PortPad.down_or_tapped("square")
	var coming := is_instance_valid(zoom)                # the room of a lesson still comes through the old picture: its script goes on, but nobody acts
	if coming:
		fight.stick = Vector2.ZERO
		fight.cross = false
		fight.square = false
	PortHair.in_fights = not (showing or coming)         # opening, menus and result run at 60 steps, the fight proper at 30
	var over := false
	var still := fight.still > 1
	if fight_scene:
		var button := _talk or _on                       # only cross goes on, circle strikes
		var line := people.message.up
		fight_scene.pressed = 0x2000 if fight.strike or _talk else 0x4000 if _kick or _on else 0
		fight_scene.held_down = fight_scene.pressed
		people.message.step(button, _answer_way(), _leave)
		_on = false
		_leave = false
		if line:                                         # the button was for the box
			fight.strike = false
			_talk = false
		if coming:
			fight.strike = false
		fight_scene.step()
		people.dark_as(fight_scene)
		if fight_scene.hint:
			note = fight_scene.hint
			fight_scene.hint = ""
		if fight_scene.to_title:
			to_title()
			return
		if fight_scene.over:                             # a lesson is neither won nor lost
			_leave_fight()
			note = ""
			_between(0)
			return
	_order_room_behind()
	if _lost:
		fight.strike = false
		calls.step(false)                                # whoever was speaking fades with his frame (Shout_HidePortrait)
		_all_live_on()
	elif _counts_later:
		_all_live_on()
		fight_show.step(true)
		if not _somebody_comes_back():
			_count_up()
	elif showing:
		calls.step(false)
		var way := PortPad.way()                         # the stick counts from 60 of 90 on (ResultPage_Open makes it direction buttons)
		if not way:
			way = PortPad.key_way()
		var tap := PortPad.way_tapped()
		if _talk_way or tap in ["up", "down"]:           # a press moves the list once, however soon it is let go
			showing.rolls = _talk_way if _talk_way else -1 if tap == "up" else 1
		_talk_way = 0
		if clock_shown:
			clock_shown.hold()
		var stage_was := showing.stage
		over = showing.step(_talk, _kick, -1.0 if way == "up" else 1.0 if way == "down" else 0.0)
		if stage_was == PortResultShow.CHEER and showing.stage == PortResultShow.SOFTENS:
			calls.end_heard()                            # the page ends the remark (ResultPage_Begin)
		if showing.wants_room:
			showing.wants_room = false
			_show_page(PortExchangePage.open(self, showing.won.left, showing._drawn), func(_answer: Variant) -> void: showing.has_room())
		fight.end_goes_on(not showing.won.is_empty())
		fight.signs.step()                               # an ailment that outlasts the fight is still seen, the others end
		fight_show.step(true)
	else:
		_verdict = -1
		fight.step()
		if fight.card:
			link_choice.put_away()                       # as the page of links does for whoever takes the picture (order 3ed)
			fight.card.show_on(fight_show.flat)
		link_choice.step()
		if fight.played.handed:
			fight.played.handed = false
			fight_show.new_lead()
			link_choice.put_away()
		if fight.played.told:
			if not fight_show.news.say(fight.played.told):
				_tell.say(fight.played.told)
			fight.played.told = ""
		_calls_go_on(still)
		var result := _verdict if _verdict >= 0 else fight.end.step(fight) if not fight.blast else 0      # while a volty attack is shown nothing is decided (Fight_WaitVolty)
		rewards.collect(fight, _talk)
		if fight.end.has_limit():
			state.vars[PortFightEnd.LEFT] = fight.end.left()
		if clock_shown and not result:
			clock_shown.step(fight.end.left())
		_tell_hits()
		fight_show.step(still)
		for f in fight.fighters:
			if f.actor.shown and not still:
				people.feet(f.id | f.copy << 16, f.actor)
		if _talk and not result:                         # for tests: it counts as won
			result = PortFightEnd.WON
		if result == PortFightEnd.DEFEATED:
			_game_over()
			result = 0
		if result:
			_decided(result)
	_room_goes_on()
	_talk = false
	_kick = false
	if over:
		_leave_fight()
		note = ""
		_between(_result)


## The end of each round of a fight, also while its opening holds everybody: what moves in the room, the sound, and where the camera is.
func _room_goes_on() -> void:
	people.scripts.step(3)                               # script 298 of some rooms goes on: noises by chance
	motion.step(state.clock)
	ground.follow(motion)
	air.step(state.clock)
	air.show()
	_look_of_room()
	people.sound.step(state.clock)
	_round_done()


## Fight_AfterScene (+56): while the pages of the result are up, another thread reads the room he goes back to, so that the return does not stop the picture. A story scene that makes its own room reads that one itself.
func _order_room_behind() -> void:
	if _room_in <= 0:
		return
	_room_in -= 1
	if _room_in == 0 and not (state.after[0] and people.days.fight.makes_room):
		var to := "%x" % (people.days.back if people.days.back >= 0 else _home[0])
		PortStock.order_room(data, to, mods)
		_ahead.behind(self, to)


## A volty attack and the page about an enemy cut off what is being said; while the sign of a link is up nothing goes on.
func _calls_go_on(held: bool) -> void:
	if fight.blast or fight.card:
		calls.end_heard(true)
	elif fight.links.held <= 0:
		calls.step(true, held)


## The fight is decided (Fight_Over): from now on nothing harms anybody. The count waits for whoever of the party is still coming back to life (FightEnd_CountUp).
func _decided(result: int) -> void:
	fight.close()
	calls.over(result >> 8 & 0x7f == PortFightEnd.WON >> 8)
	_result = result
	PortPractice.ends(people, result)
	note = ""
	told_of("the fight is over: %x" % result)
	fight_show.close()
	link_choice.end()
	_counts_later = _somebody_comes_back()
	if not _counts_later:
		_count_up()


## Is one of the party coming back to life? Who was called and still walks in does not count (Fighter_IsReviving).
func _somebody_comes_back() -> bool:
	return fight.fighters.any(func(f: PortFight.Fighter) -> bool: return f.side == 0 and not f.joined and f.actor.shown and f.actor.returning)


## What the fight has brought, and the pages about it.
func _count_up() -> void:
	_counts_later = false
	PortCompanion.rest(state, data, true)
	var won := rewards.hand_out(fight, _result, people.days.fight.get("lesson", false))
	for f in fight.fighters:
		(f.actor as PortFighter).effects.heal_after()
	showing = PortResultShow.new(fight, data, won, people.sound, mods, _result & PortFightEnd.FLED != 0, state, PortPractice.is_one(people))
	add_child(showing)
	_room_in = ORDERS_AFTER


## Behind the end of a fight nobody acts any more, but movements, falls and what flies go on (Fight_Over takes only brains and touch away).
func _all_live_on() -> void:
	for f in fight.fighters:
		if f.actor.shown:
			fight.lives_on(f)
	fight.end_goes_on(false)
	fight.signs.step()


## Result 400: script 10 of the scene file of fights. It ends at the title.
func _game_over() -> void:
	_lost = true
	fight.close()
	note = ""
	calls.quiet = true
	calls.end_all()
	fight_show.visible = false
	fight_show.flat.visible = false                      # it hangs on a layer of its own
	_play_beside(PortFightScene.USUAL, PortFightScene.GAME_OVER)
	if not fight_scene:
		to_title()


## A short line for the player, over the picture.
func tell(line: String) -> void:
	_tell.say(line)


## Nobody leaves before the autosave is written.
func _exit_tree() -> void:
	PortPaints.seen = false
	PortAuto.finish()


## Back to the title; the game is given up. Once: whoever steps it on by hand after that, before the picture ends in which it is freed, would open one title after the other until the memory is full.
func to_title() -> void:
	if is_queued_for_deletion():
		return
	PortTurbo.turn(false)
	if ended.get_connections():
		ended.emit()
		return
	set_physics_process(false)
	people.sound.clear(1, 0)
	people.sound.clear(2, 0)
	PortTitle.open(get_parent(), data, mods)
	queue_free()


## The room is made anew; if it is the same one he stays where he is.
func _again(to: int) -> void:
	var same := to == people.room
	var noted := people.noted_place()
	if not enter("%x" % to, people.way_in, noted, true): # what lives there looks where he is
		enter("%x" % people.room, 1)
	if same and noted:
		jack.enter(ground, noted[0], noted[1])


## Jack in the figure of his clothes, or of those a scene has put him into. Each has bones of its own, so the movements are opened anew for it, and he goes on with the one he was in. What he wears tells it, so it needs no place in a saved game.
func _dress(now := false) -> void:
	jack.own_pace = minf(PortJack.PACE + PortGoods.quicker(state, data, 1) / 100.0, PortJack.PACE_MOST)
	jack.middle_only = PortGoods.holds_back(state, data, 1)
	for n: int in state.worn_by(1):
		people.days._look_of(1, n)
	var file := PortPeople.figure_of(data, 1, people.led.wears if people.led.wears else maxi(people.led.clothes, 1))
	if not file or file == _dressed:
		return
	var next := Person.open(data, file, mods)
	if not next:
		return
	figure.queue_free()
	figure = next
	_dressed = file
	add_child(figure)
	var old := jack.moves
	jack.moves = PortMoves.open(data, file)
	for place: int in old.sets:
		if place:
			jack.moves.add(data, place, old.sets[place])
	jack.moves.speed = old.speed
	jack.moves.begin(old.now if jack.moves.has(old.now) else PortJack.STAND)
	jack.moves.time = maxf(old.time, 0)
	if jack.paint:
		jack.paint.changed[-1] = true
	jack.own = PortOwn.open(data, file, figure)
	jack.face = PortFace.open(data, file, jack.moves, figure)
	if people.led.held:
		people.hang_worn(people.led)
	if now:
		_jumped = true
		_round_done()


## Another room, by this way in, or at [place, heading]. ordered: the game leads there; a way in the room does not have is then its middle, facing 0 (Room_Start), if one can walk there, else its first place. false = it is not converted, or damaged: he stays, and the player is told.
func enter(id: String, way_in: int, at := [], ordered := false) -> bool:
	var file := data.path_join("rooms/%s/walk.json" % id)
	var fault := PortKnown.room_fault(data, id)
	if fault:
		tell(fault)
		return false
	_ahead.people_of(self, id)
	var info: Dictionary = PortKnown.take(file)
	var next := PortStock.room(data, id, mods)
	if not next:
		tell("The data of room %s is damaged (room.bin). %s" % [id, PortHome.again()])
		return false
	if room:
		room.queue_free()
	_dress()
	room = next
	add_child(room)
	ground = PortGround.open(info)
	var tilts: Variant = PortKnown.json(data.path_join("place_tilts.json"))
	ground.tilts = tilts.get(id, {}) if tilts else {}
	PortHair.enter(data, id)
	var angles: Variant = PortKnown.json(data.path_join("camera_angles.json"))
	rails = PortRails.open(info, angles.get(id, {}) if angles else {})
	if people.start_bits & 1 and people.shot.on and not people.days.fighting:      # with him the camera for walking comes back, but not for a fight, until the scene takes it again (Room_Start 00274430, Camera_StartRails 00279d10)
		people.shot.leave()
	people.shot.lenses = {}                                # the cameras of the new room have what their file says
	walls = PortWalls.open(info)
	var spot := ground.entry(way_in)
	if not spot and ordered and way_in:
		ground.under(Vector3.ZERO)
		if ground.word >= 0 and not ground.word & 0x80:  # without open floor there he could not get away: then the first place, unlike the original
			spot = [Vector3.ZERO, 0.0]
	if not spot and ground.spots:
		spot = ground.entry(int(ground.spots.keys()[0]))
	if not spot:
		var p := room.entry(way_in)
		spot = [Vector3(p.x, -p.y, -p.z) * 100, 0.0]
	if at:
		spot = at
	elif way_in == 0:                                    # Room_Start
		spot = [people.back_at, people.back_turn]
	jack.let_go()
	if people.start_bits & 1:                            # Room_Start puts him in, and then he is seen
		jack.shown = true
	if not state or state.flags[0] == 0:                 # the script of the door he came through may have switched them off, and it ends with its room
		jack.walls = true                                # a scene that goes on in the next room keeps them as it left them (416.26: off until its end)
	jack.aside = people.leader_aside
	jack.enter(ground, spot[0], spot[1])
	if jack is PortActor:                                # at a slanting place he leans as it does until he walks (Room_Start). Six doors have a place that is upside down: not there
		var there := ground.tilt(way_in) if way_in and not at else Vector3.ZERO
		(jack as PortActor).tilt_to(there if absf(there.x) + absf(there.z) < PI / 2 else Vector3.ZERO, 0)
	_area = ground.camera
	_left_door = false
	_led = false
	_next = []
	_seen = {}
	_doors = info.get("doors", [])
	motion = PortMotion.open(data.path_join("rooms").path_join(id), info, state.clock)
	motion.pictures = PortPictures.open(data, id, room, info, mods)
	motion.driver_speed = func(who: int) -> float:
		var w := people._walker(who)
		return w.moves.speed if w else 1.0
	people.motion = motion
	ground.fasten(info.get("tree", []), motion, info.get("parts", {}))
	var swings := PortDoors.open(motion)
	jack.swing = func(from: Vector3, way: Vector3) -> Vector3:      # not in scenes, nor while somebody answers him
		return way if state.flags[0] or state.flags[0x63] else swings.step(from, way)
	facing = PortFacing.open(data, id, motion, room)
	order = PortRoomOrder.open(data, id, room)
	_light_particles(id)
	motion.values = PortRoomValues.open(data, id, room, info, particles)
	shadows.enter(id, ground, motion)
	room_lamps = PortRoomLamps.open(data, id, room, shadows)
	air = PortAir.open(info, motion)
	air.glow = glow.of_room(PortSurfaceMore.of(data, "rooms", id).get("glow", []))
	people.air = air
	_setting_up = not people.days.fighting
	state.flags[0x63] = int(_setting_up)                     # until script 0 of the room is over: chests that were emptied open their lids by it, warps do not take him back at once
	people.rails = rails
	var stays_dark := state.flags[0x10e] != 0                # a scene or the night brings the light back itself; read here, for the start script of the room takes the flag back
	var begins := people.start_bits & 2 != 0
	people.enter(id.hex_to_int(), ground, info)
	_set_up()
	if begins and not stays_dark and people.dark > 0 and people._dark_to > 0 and not people.scripts.running(1, -1):      # nobody makes it bright; a scene does so when its people are ready
		people.fade(0, 15)
	_look_of_room()
	motion.show(room, 1)
	air.step(state.clock)
	air.show()
	rails.follow(jack.at, _area)
	walls.step(rails.eye, rails.target, 0.0, true)
	_jumped = true
	_round_done()
	return true


## What the start script of a room is to leave out: these flags on, the others of the eight off (Room_SetSkipFlags).
func _leave_out(these: Array) -> void:
	for f: int in LEAVES_OUT:
		state.flags[f] = int(f in these)


## Flag 63 of a change of room goes when script 0 of the room is over, and what it had to leave out with it; most take them back themselves in their last words,
## but some rooms end theirs before that (Room_SwitchUpdate, steps 8 to 10).
func _set_up() -> void:
	if _setting_up and not people.scripts.running(3, 0):
		_setting_up = false
		_leave_out([])
		state.flags[0x63] = 0
	if people.set_up_again and not people.scripts.running(3, 0):      # a scene has started it after a fight, and it ended before its own last words
		people.set_up_again = false
		state.flags[0x63] = 0


const AHEAD := 8                   # rounds of a skipped scene between two looks at what will be needed soon


## One round of walking, in the original's order: camera, message, Jack, floor and doors, people and scripts, room.
func _physics_process(_delta: float) -> void:
	if skip and skip.holds():
		return
	state.rounds = mini(state.rounds + 1, PortState.LONGEST)      # the time played goes on in pages and between rooms too (VBlank_Work)
	if _busy and not _goes_in or not room:
		if room:
			_black -= 1
			_busy = _black > 0
			people.sound.step(state.clock)               # sound is no matter of the room: fades and the change of the music go on while it gets bright behind a door (Sound_Update)
			people.windows_go_on()
		return
	if page:
		var stands := page is PortPause                  # then only what sounds goes on, everything else waits (World_Update)
		people.sound.step(state.clock, stands)
		if not stands:
			people.slide_bars()                          # those of a talk that has led to the page go meanwhile
		return
	if not PortSkip.now or skip.rounds % AHEAD == 0:
		_ahead.step(self)
	if _goes_in and (room != _way[2] or fight or people.days.night):      # something else has taken him away meanwhile, and that counts
		_goes_in = false
		_busy = false
		people.door_darkens = false
		if _way[3] and people._dark_to == 1 and not people.days.night:
			people.dark = 0
			people._dark_to = 0
	if fight:
		_ahead.films(self)
		_fight_round()
		return
	var stick := hand if hand.is_finite() else PortPad.stick()
	people.pressed = _presses | (0x2000 if _talk else 0) | (0x4000 if _kick else 0)
	people.held_down = people.pressed
	_presses = 0
	rails.begins = people.shot.on
	rails.follow(jack.at, _area)                            # as in the original it follows the place of the round before
	var look := rails.target - rails.eye
	people.message.step(_talk or _on, _answer_way(), _leave)
	_on = false
	_leave = false
	if people.dark > 0:                                  # while it gets dark or bright a press begins neither a talk nor a kick, and is not kept (Jack_Update)
		_talk = false
		_kick = false
	if _talk:                                            # circle and cross in the same round count as circle (Jack_Update)
		_kick = false
	if jack.moves.now == PortJack.KICK:                  # nobody is spoken to in the middle of a kick
		_talk = false
	if people.rest_from_kick or state.flags[0x37c]:
		_kick = false
	_who_leads()
	if people.holds_leader():
		stick = Vector2.ZERO
		_kick = false
	var from := jack.at
	if _free_in > 0:
		_free_him()
	var driven := not _led and people.holds_leader() and jack.under_orders()      # whoever he talks to makes him drink, turn or walk
	if _driven and not driven and not _led:
		jack.let_go()
	_driven = driven
	var stood := jack.at
	if not jack.shown:                                   # as with everybody who is hidden: he makes no way (Actors_UpdateParts)
		pass
	elif _led or driven:                                 # the walls hold him in both cases: the original asks his body, not who moves it (Body_StepRoom)
		_led_step()
	else:
		jack.walk_only = state.flags[0x14e] != 0
		jack.block_walk = state.flags[0x37a] != 0
		jack.double_pace = not state.flags[0] and state.flags[0x1fb] != 0
		jack.step(atan2(look.x, look.z) + atan2(stick.x, -stick.y), stick.length() * 90, _kick)
	if people.steps.tread:                               # in a scene his speed counts as usual
		people.steps.tread.hurry(jack, 100 if _led or state.flags[0] else 200 if state.flags[0x1fb] else roundi(jack.own_pace * 100), Vector2(jack.at.x - from.x, jack.at.z - from.z).length())
	_worn.step(people, stood.distance_to(jack.at))
	_kick = false
	_hear_kick()
	if jack.moves.now != PortJack.KICK:
		people.met = false
	people.foot = jack.moves.now == PortJack.KICK and jack.moves.time >= 3 and jack.moves.time < 7 and not people.met       # marks 3 and 7 of the script of that movement
	ground.under(jack.at)
	_area = ground.camera
	jack.door = ground.word >> 16 & 255 if ground.word >= 0 and ground.word >> 16 & 255 <= 100 else 0
	if not _led and not people.holds_leader():
		people.floor_events()
		if people.struck:                                # his foot has met something (Kick_People, Kick_Wall)
			PortPad.shake(10, 200)
		if people.struck == 2:
			var there := people.kicks_at()
			var other: bool = state.flags[0x378] or state.flags[0x379]
			people.sound.noise(0, MEETS_OTHER if other else MEETS, 0x30, 0x80000000, func() -> Vector3: return there)
		var talks := false
		if _talk and not people.message.up and not (state.flags[0] or state.flags[0x63] or state.flags[0x37b]):      # behind the floor: a sign that takes the same press has set one of the flags by now, and nobody is spoken to; a door is asked last, and not when a talk begins (Jack_Update)
			talks = people.talk()
		if not talks:
			_at_door()
	else:                                                # the floor counts under him whoever has him; its scripts ask flags 0 and 63 themselves
		people.areas.step(1, jack)
	_talk = false
	state.waits = people.days.night > 0 or people.holds_leader()
	if state.step() and not (people.days.night or people.days.fighting or people.leaving):
		people.days.wake(0x0001, 1)                      # nobody went to bed: midnight by itself, and he is up again at 0:01
	people.step()
	_set_up()
	_auto.step(self)
	if people.to_title:                                  # the end of the story
		to_title()
		return
	if _between():
		return
	if _in_scene and not state.flags[0]:
		people.scene_over()
	_in_scene = state.flags[0] != 0
	_leave_no_dark()
	motion.step(state.clock, PortSkip.now and not ground.moves())
	ground.follow(motion)
	if particles and not PortSkip.now:
		particles.step(camera)
	if not Room.bare and not PortSkip.now:
		air.step(state.clock)
		air.show()
	if people.hint:
		note = people.hint
		_tell.say(people.hint)
		people.hint = ""
	if not Room.bare and not PortSkip.now:               # what has changed about it meanwhile waits until it is seen
		_look_of_room()
	_round_done()
	if not jack.door:
		_left_door = true
	if _goes_in:
		_go_through()
	if people.leaving:
		people.leaving = false
		var from_room := room.id
		if people.ordered >= 0:                              # by a scene
			_next_was = "%x" % people.ordered
			_next = [_next_was, people.way_in]
		else:
			people.days.deal(0x80)
			people.led.wears = 0                             # a door: his own clothes again (Field_RoomChange); a scene's change of room leaves him as he is
			if _next:
				people.way_in = _next[1]                     # noted for a scene that comes back here (Doors_Update)
		var noted := people.noted_place() if people.ordered >= 0 else []
		if _next and enter(_next[0], _next[1], noted, true):
			told_of("%s -> %s" % [from_room, _next_was])
			if people.ordered < 0:
				_stay_dark()
		elif _next:
			note = "This door leads to room %s, which is not converted." % _next[0]
			people.fade(0, 15)
			state.flags[0x63] = 0


## A round in which a script has Jack. Walls and closed ground hold him then too, as they hold everybody (Body_StepRoom makes no difference for the leader);
## the scripts of doors that lead him through a wall switch that off themselves (body_bits, bit 2). Otherwise he would slide through the wall he is just walking up to
## when he examines it, and stand behind it for good.
func _led_step() -> void:
	var from := jack.at
	if _net_way and (jack.to < 0 or not is_same(jack.route, _net_way)):      # the way he was let through on is over
		jack.walls = _net_walls
		_net_way = []
	jack.live()
	jack.way = jack.at - from
	jack.look_on()
	var wish := jack.at
	var bumps := jack.bumps and not _net_way and jack.part == "" and not jack.hung_on
	if bumps and jack.at != from:                        # people push him round them, or stop him, as they do everybody
		var beside: Vector3 = people.leader_aside(from, jack.at, false)
		if beside != jack.at:
			jack.at = beside
			jack._find_ground()
	jack.hold_by_walls(from, func(there: Vector3) -> bool:
		if not bumps:
			return true
		var free: Vector3 = people.leader_aside(from, there, true)
		return free.x == there.x and free.z == there.z)
	_net(wish != jack.at)


const NET_AFTER := 600             # rounds, ten seconds
var _net_rounds := 0               # so many in a row walls or missing ground have changed his step without his getting nearer
var _net_least := INF              # how near to his point he has been on this piece of his way (cm)
var _net_to := -1                  # that point
var _net_way: Array = []           # the way on which walls and people no longer hold him
var _net_walls := true             # did walls hold him before that

## Our own safety net, the original has none (Person_Unstick is only for people with a plan of the day): whom a script leads to a point and whom walls, missing ground
## or people keep from it for ten seconds without his coming 1 cm nearer would stand there for good, and the scene with him. From then on they let him through until this way is over.
## Each time is a fault of the port or of the check that plays the scene: it is printed and stands in people.lacks. refused: his step of this round was changed.
func _net(refused: bool) -> void:
	if jack.to < 0 or jack.to >= jack.route.size() or _net_way or not jack.walls and not jack.bumps:
		_net_rounds = 0
		_net_to = -1
		return
	var goal: Vector3 = jack.route[jack.to][0]
	var far := Vector2(goal.x - jack.at.x, goal.z - jack.at.z).length()
	if jack.to != _net_to or far <= _net_least - 1:
		_net_to = jack.to
		_net_least = far
		_net_rounds = 0
	_net_rounds += int(refused)
	if _net_rounds < NET_AFTER:
		return
	print("Held for good in room %s at %s on his way to %s: walls and people let him through." % [room.id, jack.at, goal])
	people.lack("way of the leader")
	_net_walls = jack.walls
	jack.walls = false
	_net_way = jack.route
	_net_rounds = 0


const DARK_ALONE := 180            # rounds of darkness without anybody who could end it
var _unlit := 0                    # so many have gone by


## A scene that is over has left the picture dark: bright again, or the player would stand there for ever.
func _leave_no_dark() -> void:
	var left := people.dark == 1 and people._dark_to == 1 and not (_in_scene or people.leaving or people.days.night or people.scripts.running(1, -1))
	_unlit = _unlit + 1 if left else 0
	if _unlit > DARK_ALONE:
		people.fade(0, 15)


## While flag 63 is set the scripts have him. The original knows no end to that (Jack_Update 00387e90); ours counts for scripts that went wrong,
## but never while a page or a question waits for the player.
func _who_leads() -> void:
	var now := state.flags[0x63] != 0 or state.flags[0] != 0 or people.days.night > 0 or _comes_in > 0        # a door, a scene or the night has him
	_comes_in = maxi(_comes_in - 1, 0)
	if now and not people.scripts.running(3, -1) and not people.scripts.running(1, -1) and not people.holds_leader() and not people.message.up:
		_alone += 1
		if _alone > (MOST_HELD if people.scripts.holder in people.scripts.runs else 300):      # a script that is not moved over yet has forgotten him
			state.flags[0x63] = 0
			state.flags[0] = 0
	else:
		_alone = 0
	if now and not _led:
		if jack.moves.now == PortJack.KICK:                  # he finishes his kick first
			jack.order = PortJack.KICK
			jack.again = 0
			jack.usual(1, 0.0, false, false)                 # and stands then; else he would stay in it and never set out on a way
		else:
			jack.usual(1)
	elif _led and not now:
		jack.let_go()
	_led = now


## The entry of the room's list that counts for a door: the first of this number whose conditions hold; [] = none (Doors_Update).
func door_now(number: int) -> Array:
	for d: Array in _doors:
		if int(d[0]) == number and d[4].all(func(c: Array) -> bool: return people.scripts.holds(int(c[0]), int(c[1]), int(c[2]), _asker)):
			return d
	return []


## He stands on the floor of a door: it leads him on, or its script does.
func _at_door() -> void:
	var d := door_now(jack.door) if jack.door else []
	if not d:
		return
	if d[2]:
		_next = [d[2], int(d[3])]
		_next_was = d[2]
	if int(d[1]):
		people.scripts.start(3, int(d[1]), 1)
	elif d[2] and _left_door:
		_through(d[2], int(d[3]))


## Parts of the room that scripts have shown or hidden since the last round.
func _look_of_room() -> void:
	if room_lamps:
		room_lamps.carry(_who_is_lit())
		room_lamps.step()
	var anew := motion.paint(room)
	if people.paint and people.paint.changed:
		for n: int in range(motion._names.size()) if people.paint.changed.has(-1) else people.paint.changed.keys():
			if not n in anew:
				anew.append(n)
		people.paint.changed.clear()
	for n: int in people.looks:
		_seen[n] = people.looks[n]
		motion.show_node(n, people.looks[n])
		if particles:
			particles.show_node(n, people.looks[n])
		if not n in anew:
			anew.append(n)
	people.looks.clear()
	for n in anew:
		_paint(n)
	room.objects.visible = people.whole
	if particles:                                        # they hang on the room
		particles.visible = people.whole


## Colour and opacity of a part of the room. more: its share by the camera.
func _paint(n: int, more := 1.0) -> void:
	var c := motion.colour(n)
	var tint := motion.tint(n)
	c.w *= more * facing.shares.get(n, 1.0)
	if people.paint and not people.paint.plain():
		c *= people.paint.tone(n)
	room.paint_node(n, c, _seen.has(n), tint)


## Keeps this round and the one before, for the pictures in between.
func _round_done() -> void:
	if jack.face:
		jack.face.talks = people.talks(1)
	jack.note(_jumped)
	var shot := people.shot
	var sways: Vector3 = shot.shift[PortShot.ROOM_SWINGS]
	if fight and fight_show:                             # what a figure of the fight orders moves the room as well (command 4a)
		sways += fight_show.asks.quake.shift[PortShot.ROOM_SWINGS]
	room.objects.position = Vector3(sways.x, -sways.y, -sways.z) * 0.01
	var from: Vector3 = (shot.eye if shot.on else rails.eye) + shot.shift[0]
	var to: Vector3 = (shot.target if shot.on else rails.target) + shot.shift[1]
	var view := rails.view
	var near := 1.0                                # zoom of the camera of a fight
	var film := fight.film() if fight else null
	if film:                                             # a volty attack has a camera of its own
		shot = film.shot
		from = film.camera_now()[0]
		to = film.camera_now()[1]
	elif fight:
		from = fight.eye + fight_show.asks.quake.shift[PortShot.EYE_SWINGS]
		to = fight.target + fight_show.asks.quake.shift[PortShot.TARGET_SWINGS]
		view = opening.view() if is_instance_valid(opening) and opening.flies() and fight.held_by else fight.rails.view if fight.rails else PortFight.VIEW
		near = fight.camera.zoom
	var settings := Mods.content.camera
	if settings and not film and (fight or not shot.on):
		from = to + (from - to) * float(settings.get("battle_distance" if fight else "distance", 1.0))
		if not fight:
			from.y += float(settings.get("height", 0.0))
			view = clampf(view * float(settings.get("fov", 1.0)), 1.0, 170.0)
	if fight:
		walls.step(from, to, shot.numbers[PortShot.ROLL] if film != null else 0.0, _jumped or film != null and shot.jumped)
	elif not PortSkip.now:                               # after the camera; when it has jumped nothing fades (bit 0 of the room's +1502)
		var scenes := shot.on
		walls.step(shot.eye if scenes else (from - shot.shift[0] if settings else rails.eye), shot.target if scenes else rails.target, shot.numbers[PortShot.ROLL] if scenes else 0.0, _jumped or shot.jumped)
	var seen := walls.opacity() if not PortSkip.now else {}
	for n: int in seen:
		_paint(n, seen[n])
	var by_shot: bool = film != null or shot.on and not fight
	var size := get_viewport().get_visible_rect().size
	var shape := size.x / size.y if DisplayServer.get_name() != "headless" else 4 / 3.0      # without a window as on a television of its time
	people.wide = shape > 1.5
	people.rails_eye = [rails.eye, rails.target]
	var eye := [Vector3(from.x, -from.y, -from.z) * 0.01, Vector3(to.x, -to.y, -to.z) * 0.01, shot.wide(shape) if by_shot else tan(minf(deg_to_rad(view) / 2 * shape / (4.0 / 3.0), 1.5)) / near, shot.numbers[PortShot.ROLL] if by_shot else 0.0,
		shape]
	if shot.jumped and not fight:
		people.all_there()
	_was = jack._was                               # after a door there is nothing to come from
	_eye_was = eye if _jumped or shot.jumped else _eye_is
	if fight:
		fight.out_of_sight(people.bodies, from, _jumped)
	elif not PortSkip.now:
		people.out_of_sight(from, _jumped or shot.jumped)
	shot.jumped = false
	_jumped = false
	_is = jack._is
	_eye_is = eye
	people.sound.listener = Transform3D(Basis.IDENTITY, eye[0]).looking_at(eye[1] + Vector3(0.0001, 0, 0))
	if jack.shown and people.on_stage(1):
		people.feet(1, jack)
	people.sight.view = eye                              # the feet of the next round go by this picture
	people.sight.shape = shape
	if fight:
		for s: Array in fight.links.smoke:
			people.steps.tread.puff(s[0], s[1], s[2])
		fight.links.smoke.clear()
	people.steps.tread.step(camera)                       # once: a round of a fight is 1/60 s as well, and the original counts by its clock (Steps_Update)


## The sources of particles this room has; they hang on what moves in it.
func _light_particles(id: String) -> void:
	if particles:
		particles.queue_free()
	glow.forget()
	for n in facing.glowing:
		if room.part(n):
			glow.add(room.part(n))
	particles = PortParticles.open(data, id, mods)
	if particles:
		particles.where = func(n: int) -> Variant:
			var p: PortMotion.Part = motion.parts.get(n)
			return p.world if p else null
		particles.rate_now = func(n: int) -> float:
			var p: PortMotion.Part = motion.parts.get(n)
			return p.rate if p else NAN
		add_child(particles)
		for s in particles.stores:
			if int(s.row["marks"]) & PortParticles.GLOWS:
				for o in s.shapes:
					glow.add(o)
	if panes:
		panes.queue_free()
	if flare:
		flare.queue_free()
	flare = PortLensFlare.open(data, id)
	if flare:
		add_child(flare)
	panes = PortSubPictures.open(data, id, room, particles)
	if panes:
		add_child(panes)


## Before each picture: everybody stands between the last two rounds, u of the way from the older to the newer one.
func _process(_delta: float) -> void:
	if not room or not _is:
		return
	PortPaints.seen = people.dark < 1
	var u := Engine.get_physics_interpolation_fraction() if not (page or _busy and not _goes_in) else 1.0
	var now: Array[Transform3D] = []
	for i in _is.size():
		now.append(_was[i].interpolate_with(_is[i], u))
	figure.stand(now)
	if jack.face:
		jack.face.show(figure)
	if fight:
		fight.show_between(u)
	else:
		people.show_between(u)
	people.busts.show_between(u, people._walker)
	motion.show(room, u)
	if particles:
		particles.show_between(u)
	if walls.fades():
		var seen := walls.opacity(u)
		for n: int in seen:
			_paint(n, seen[n])
	_dark.follow(people)
	jack.dye(figure)
	figure.visible = jack.shown and jack.clear * jack.seen >= 0.01 and people.on_stage(1)
	camera.look_at_from_position(_eye_was[0].lerp(_eye_is[0], u), _eye_was[1].lerp(_eye_is[1], u) + Vector3(0.0001, 0, 0))
	camera.rotate_object_local(Vector3.BACK, lerpf(_eye_was[3], _eye_is[3], u))
	var size := get_viewport().get_visible_rect().size
	camera.fov = clampf(rad_to_deg(2 * atan(lerpf(_eye_was[2], _eye_is[2], u))), 1, 170)
	people.steps.tread.show_between(u, camera.global_basis)
	if fight and fight.film():
		fight.film().show_between(u)
	if showing and showing.lens.on:
		people.show.lens(camera, showing.lens, _eye_is[2], 1)
	else:
		people.show.lens(camera, people.shot, 0.0 if fight else lerpf(_eye_was[2], _eye_is[2], u))
	look_round()
	if fight:
		fight_show.show_between(u, camera)
		if word:
			word.visible = word.begun and not fight.blast and not showing
			word.show_between(u, camera)
		if showing and showing.word:
			showing.word.visible = showing.word.begun
			showing.word.show_between(u, camera)
		if clock_shown:
			clock_shown.visible = not fight.blast
			if showing and showing.has_page():
				clock_shown.lift(showing._drawn)
			clock_shown.show_between(u, camera)
		if calls:
			calls.show_between(u)
		if fight_scene:
			fight_scene.show_between(u)
	RenderingServer.global_shader_parameter_set("drop_near", 0.18 / _eye_is[2])                   # a sixteenth of the distance of the picture, half of which is 288 points (Camera_UpdateMatrix 001b4e20)
	RenderingServer.global_shader_parameter_set("drop_beside", _eye_is[2] * 2045 / 288 * Vector2(1, 1.2923 / _eye_is[4]))      # 2045 points to each side; of 576 x 416 a point is 1.0317 as high as wide at 4:3, 4/3 of that at 16:9 (Camera_SetShape 0027a3f0, Projection_Clip 001eb970)
	var who := _who_is_seen()
	if room_lamps:
		room_lamps.show_people(_who_is_lit() if fight and fight.film() else who)
		room_lamps.show_marks(get_tree().get_nodes_in_group(PortRoomLamps.MARKS))
	shadows.show_between(who, camera.position, camera.position - camera.basis.z * 5)
	_bars.show_at(people.bars)
	_label.position.y = size.y * 0.2 if fight else 8.0      # below the bars
	_label.visible = PortPad.notes
	_tell.show_in(people, fight != null or page != null)
	if _label.visible:
		_label.text = "Room %s   %s   %d fps%s" % [room.id, state.hour_text(), Engine.get_frames_per_second(), "\n" + note if note else ""]


## What of the room depends on where the camera is.
func look_round() -> void:
	for n in facing.look(camera.global_transform, room):
		_paint(n)
	order.look(camera.global_transform)
	glow.show_through(camera)
	PortWarp.show_through(camera)
	if flare:
		flare.show_with(camera, _eye_is[0].distance_to(_eye_is[1]) * 100 if people.show.sharp_at_target else people.shot.sharp)


## [figure, where it stands, whose it is] of everybody who can throw a shadow.
func _who_is_seen() -> Array:
	if fight and fight.film():                           # its script takes the shadows of the doubles away, and there is no ground
		return []
	if fight:
		return fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor.figure != null).map(func(f: PortFight.Fighter) -> Array: return [f.actor.figure, f.actor.at, f.actor, f.arms])
	var who := [[figure, jack.at, jack as PortActor]]
	for one: PortPeople.One in people.here():
		if one.actor.figure:
			who.append([one.actor.figure, one.actor.at, one.actor, one.arms])
	return who


## Who is lit by lamps, and may carry one: as before, but in a volty film the doubles on its stage. Their figures stand in the same list of lamps as the room, which is only hidden (Lights_Prepare 001e63e0).
func _who_is_lit() -> Array:
	var film := fight.film() if fight else null
	if not film:
		return _who_is_seen()
	var who := []
	for id: int in film.ones:
		var one: PortPeople.One = film.ones[id]
		if one.actor and one.actor.figure:
			var x: PortFilm.Extra = film._extras.get(id)
			who.append([one.actor.figure, one.actor.at, one.actor, x.arms if x else null])
	return who


## Through a door. He turns to it and walks on into it while it gets dark, and the room lives on (Doors_Update 003872f0).
func _through(where: String, way_in: int) -> void:
	_busy = true
	PortStock.order_room(data, where, mods)
	var spot := ground.entry(jack.door + BEFORE_DOOR)        # one comes in there with his back to the door
	if not spot:
		spot = ground.entry(jack.door)
	jack.walk_on(wrapf(spot[1] + PI, -PI, PI) if spot else jack.heading)
	state.flags[0x63] = 1
	_led = true
	_goes_in = true
	_way = [where, way_in, room, false]


## One round of that way: a fade that runs is waited for, then it gets dark, then the rooms change (Field_RoomChange 003845d0, Room_SwitchUpdate 00271a40).
func _go_through() -> void:
	if not _way[3]:
		if people.fading():
			return
		_way[3] = true
		people.door_darkens = true                       # from here on a script that asks is told so, and a fight is refused
		if people.dark == 0:                             # else the dark is not that of the door
			people.dark_colour = Color.BLACK
			people.fade(1, DARKENS)
			people.sound.door_darkens()
	if people.dark < 1:
		if not people.fading():                          # a script has made it bright meanwhile: without this he would wait in the door for ever, and with him all who wait for the change
			people.fade(1, DARKENS)
		return
	_goes_in = false
	_busy = false
	var from := room.id
	people.led.wears = 0                                     # through a door he comes in his own clothes (Field_RoomChange)
	people.way_in = _way[1]                                  # noted for a scene that comes back here (Doors_Update)
	if enter(_way[0], _way[1], [], true):
		note = ""
		told_of("%s -> %s" % [from, room.id])
		_stay_dark()
	else:
		note = "This door leads to room %s, which is not converted." % _way[0]
		_left_door = false
		people.door_darkens = false
		state.flags[0x63] = 0
		people.fade(0, 15)


## The new room is there, its script 0 has run ahead in one go: it stays dark for as long as the original takes for the steps of the change and the waits of that script.
## What the original waits for its disc is left out.
func _stay_dark() -> void:
	if people.dark < 1:
		return
	_black = BUILDS + people.set_up_rounds
	_busy = true
	_comes_in = TAKES_HIM


## The button for talking; also for tests.
## The swing of his foot is heard once, when the kick has really begun (Jack_Update).
func _hear_kick() -> void:
	var kicks: bool = jack.moves.now == PortJack.KICK and jack.moves.time >= 0
	if kicks and not _kicked:
		var toes: int = jack.moves.numbered("FootBox_R1")
		people.sound.noise(0, KICKS, 0x30, 0, func() -> Vector3: return PortBlows._back(jack._is[toes].origin) if toes >= 0 and toes < jack._is.size() else jack.at)
		if people.steps.tread:
			people.steps.tread.ask(jack, PortTread.KICKED)     # leaves, spores, sand, drops, where such things lie
	_kicked = kicks


## A travel statue shows the map of the world and waits for the place.
func _travel_page(statue: int) -> void:
	if DisplayServer.get_name() == "headless" and not has_meta("pages") or not PortMap.there(data):
		return
	people._windows[18] = 0
	_show_page(PortMap.of(self, statue), func(answer: Variant) -> void: people._windows[18] = answer if answer is int else 1)


## The jobs of the guild. While the page is there the window answers 0, then 1 or 2 as its list ended; after the single sheet nothing is left, -1 (JobPage_Step).
## false = without a picture nobody could see it.
func _job_page() -> bool:
	if DisplayServer.get_name() == "headless" and not has_meta("pages"):
		return false
	people._windows[1] = 0
	_show_page(PortJobPage.open(self), func(answer: Variant) -> void: 
		if answer is int and answer > 0:
			people._windows[1] = answer
		else:
			people._windows_go[1] = true)                # the sheet slides out first
	return true


## Things found for which the bag has no room: the page where they change places with own ones; then the window answers 1 (GotSwap_Step).
## left: [thing, how many] for each. false = without a picture nobody could see it.
func _swap_page(left: Array) -> bool:
	if DisplayServer.get_name() == "headless" and not has_meta("pages"):
		return false
	_show_page(PortSwapPage.with(self, left), func(_answer: Variant) -> void: people._windows[24] = 1)
	return true


## The four reels of a lottery; the script waits for what came of them.
func _reels_page() -> bool:
	if DisplayServer.get_name() == "headless" and not has_meta("pages"):
		return false
	_show_page(PortReelsPage.open(self), func(answer: Variant) -> void: people._windows[12] = answer)
	return true


## The book of lessons; the script waits for the one that is chosen.
func _lessons_page() -> void:
	if DisplayServer.get_name() == "headless" and not has_meta("pages") or not PortLessonsPage.there(data):
		return
	people._windows[17] = 0
	_show_page(PortLessonsPage.open(self), func(answer: Variant) -> void: people._windows[17] = answer if answer is int else 1)


## The map while walking. As with the menu he comes back to where he stands (Program_ToMenu; 1025).
func open_map() -> void:
	people.note_here()
	if PortMap.there(data) and state.vars[PortMap.HERE] < 3000:
		PortMap.note_place(state, data, room.id, jack.at)
		_show_unheard(PortMap.of(self))


## The button for talking; also for tests.
func press_talk() -> void:
	_talk = true


## F6: a short press turns turbo on or off, held it is only on for as long.
func _turbo_key(e: InputEventKey) -> void:
	if e.pressed:
		_turbo_since = Time.get_ticks_msec()
		PortTurbo.turn(not PortTurbo.on)
		return
	if _turbo_since and Time.get_ticks_msec() - _turbo_since > 400:
		PortTurbo.turn(false)
	_turbo_since = 0


## Another program comes to the front while F6 is held: nobody will tell that the key was let go, so turbo ends here.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _turbo_since:
		PortTurbo.turn(false)
		_turbo_since = 0


## Buttons that count once when they go down. Those that are held are read in the round.
func _unhandled_input(e: InputEvent) -> void:
	if PortExtras.turbo and e is InputEventKey and e.physical_keycode == KEY_F6 and not e.echo:
		_turbo_key(e)
		return
	if page or skip and skip.busy():
		return
	if showing and e is InputEventMouseButton and e.pressed:       # the mouse goes on in the result and moves its list of things
		if e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			showing.rolls = -1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1
		elif e.button_index == MOUSE_BUTTON_LEFT:
			_talk = true
		return
	if e is InputEventMouse and people.message.up:       # it chooses among the clouds of a talk
		if e is InputEventMouseMotion:
			people.message.point(e.position)
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_talk_way = -1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1
		elif e.pressed and e.button_index == MOUSE_BUTTON_LEFT and people.message.point(e.position):
			_on = true
		return
	if e is InputEventKey and e.is_pressed() and e.is_echo():      # what is held comes again in _answer_way
		return
	var b := PortPad.pressed(e)
	if fight and fight.card and fight.card.press(b):      # what the Analysis Ball tells takes every button
		PortPad.sleep(["square"])                        # still held when it is gone, this would ask for a volty blow
		return
	if fight and link_choice and not showing and not (fight.played and fight.played.arrow()) and link_choice.pressed(e, b):
		return
	match b:
		"":
			return
		"start":
			pause()
		"triangle":
			if fight:
				if showing:
					pass
				elif PortFightPause.may_open(self):
					PortFightPause.open(self)
				elif e is InputEventKey and e.physical_keycode == KEY_ESCAPE:
					pause()
				elif PortRefusals.of_menu(self):
					fight.refused = true
			elif may_open_menu():
				people.sound.noise(0, PortFightPause.OPENS, PortPage.LOUD, 0x50000000)
				people.note_here()
				_show_unheard(PortMenu.open(self))
			elif e is InputEventKey and e.physical_keycode == KEY_ESCAPE:
				pause()
		"circle":
			if showing:                                  # only cross goes on after a fight, so whoever still strikes loses nothing of the page (ResultPage_StepCount 203f71d0); Enter is "yes" on every page
				_talk = _talk or e is InputEventKey and e.physical_keycode in [KEY_ENTER, KEY_KP_ENTER]
			elif people.message.up:                      # it only leaves a question that may be left
				_leave = true
				_presses |= 0x2000
			elif fight:
				fight.strike = true
			else:
				_talk = true
		"cross":
			if people.message.up:                        # a message goes on with it
				_on = true
				_presses |= 0x4000
			else:
				_kick = true
				_talk = _talk or showing != null
		"L1":
			if fight and showing:
				pass
			elif fight and PortFightMenu.may_open(self):
				if link_choice:
					link_choice.put_away()
				_show_page(PortFightMenu.open(self))
			elif fight and fight.led and PortRefusals.of_page(fight.forbidden, PortRefusals.ORDERS, PortFightMenu.is_free(self)):      # too early: BattleMenu_StepClosed
				people.sound.noise(0, PortPage.REFUSE, PortPage.LOUD, 0x50000000)
		"R1":
			if fight:
				fight.hold = true
			elif may_open_menu():
				people.sound.noise(0, PortFightPause.OPENS, PortPage.LOUD, 0x50000000)
				open_map()
		"R3":
			if PortExtras.turbo and not e is InputEventKey:
				PortTurbo.turn(not PortTurbo.on)
			elif fight:
				fight.behind()
		"L3":
			if fight and fight.played and PortExtras.help:
				fight.played.asks_help += 1
			elif fight:
				fight.towards()
		"left":
			_side_way = -1
		"right":
			_side_way = 1
		"up":
			_talk_way = -1
		"down":
			_talk_way = 1


## Up -1 or down 1 for the hand of a question, asked once a round. A press counts at once; the stick counts as the direction buttons,
## and what a controller holds comes again after 12 rounds, then in every fourth, as in the menus (MessageCmd_Choice 002f1cd0, Pad_Read 002bde20: what is counted down fires one round later). Keys do the same.
func _answer_way() -> int:
	var to := _talk_way
	_talk_way = 0
	var tap := PortPad.way_tapped()
	if tap == "up" or tap == "down":
		to = -1 if tap == "up" else 1
	var way := PortPad.way()
	if not way:
		way = PortPad.key_way()
	_way_waits = _way_waits - 1 if way == _way_held else 0
	if way and _way_waits <= 0:
		_way_waits = roundi(60 * (PortPad.NEXT_AGAIN if way == _way_held else PortPad.FIRST_AGAIN)) + 1
		if way == "up" or way == "down":
			to = -1 if way == "up" else 1
	_way_held = way
	return to


## Start: everything stands until a button is pressed (Pause_Set). Also for the player who is away (away.gd).
func pause() -> void:
	if not may_pause():
		return
	var p := PortPause.new()
	p.offers_skip = skip.can()
	people.show.stand(true)
	_show_page(p, func(skips: Variant) -> void:
		people.show.stand(false)
		if skips:
			skip.begin())


## A skipped scene is seen again: the room and everybody in it as they are now.
func seen_again() -> void:
	for one: PortPeople.One in [people.led] + people.ones.values():
		if one and one.actor:
			one.actor.seen_again()
	rails.catch_up()
	motion.catch_up()
	if not Room.bare:
		_look_of_room()
	_jumped = true
	_round_done()


## Cross for a line, for the rounds a skip runs by itself; never at a question.
func press_on() -> void:
	_on = people.message.up


## Not at night, not on the way through a door, not over the pages of the result (ResultPage_Begin 203f7ad0 forbids it until ResultPage_Free) and not while a film runs (Film_Start 002bd780, Pause_IsAllowed 002a8cc0): its picture would go on behind the word, and start is one of the buttons that
## end the first film. Here a film may be paused, an addition of this port: its picture and sound stand still with everything else, and it can be skipped from there.
func may_pause() -> bool:
	return not _busy and not people.leaving and not people.days.night and not showing and not (skip and skip.busy())
