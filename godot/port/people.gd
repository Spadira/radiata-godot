class_name PortPeople
extends Node3D
## The people and their days: People_Update, Person_Update, Person_KeepTime, Plan_NextPart, Person_EnterLeave of the game (field.md of radiata-decomp),
## and the commands of the scripts that move somebody.

const FIRST_LOOSE := 1000           # from this number on they are creatures and things, and with a copy above 16 every number is higher; people below it come along even if they have no day of their own
const FLASHES := 10                # rounds: the 9 of movement 1 of figure fad, and it goes with the next picture (Figure_Create without stay)
const KEPT_BY_BODY := ["shown", "clear", "held", "hung_on", "hung_at", "part", "over", "marks", "talk_from", "bumps", "can_be_kicked", "walls", "starts_areas", "_put_away", "on_ground", "_stood", "_ground_bit", "_from_ground", "flat", "no_turn", "hurry"]      # stays when somebody gets another model
const GOT_LINES := 5               # most lines of things window 24 takes at once
const OF_SOMEBODY := [0x22, 0x23, 0x24, 0x25, 0x26, 0x28, 0x29, 0x2a, 0x2b, 0x2d, 0x2f, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x3b]      # commands that do nothing without the one they name
const FIRST := 1082                # person n is figure FIRST + n
const NOWHERE := -1  # room of those who are in none
const OWN_PLACE := 7               # of the eight places for movements: those of the figure itself, own.gd
const MINUTE := 3600               # of the clock
const SLEEP_SCENE := 800           # with its script 5 one saves or goes to bed
const SLEEP_SCRIPT := 5  # see above
const JOINS := 9                   # noises of window 20
const LEAVES := 10  # the same
const JUST_LOADED := 0x4a          # value: a game was loaded, and he has done nothing new since

signal boxing(how: int, from: int, to: int, only: int)      # a script opens a shop, a shelf, the phonograph; without anybody listening it counts as left at once
signal companions_wanted          # window 13: who comes along (PortPartyPage)
signal room_wanted(who: int)       # somebody joins the full party: who leaves is to be chosen, make_room gets the answer
signal travelling(statue: int)     # a travel statue asks where to
signal learning                    # a script opens the book of lessons
signal saving                      # a script opens the page for saving; without anybody listening it counts as left at once

## A person or creature of the world: the plan of his day, what he does now, and his actor while he is in Jack's room.
class One:
	var id := 0  # number of the person
	var plan: PortScripts.Run      # the plan of the day; between two parts it stands at a label
	var number := 0                # of the plan
	var giver := 0                 # who gave it
	var stripped := false          # his model was taken away while he was seen: with the next one he is seen again
	var with := [[], []]           # what they have with them, two at most (command c7): [figure, clothes, movements, who it is now]
	var owner := 0                 # who has it with them
	var leaves: Array = []         # goes away by themselves: [all?, [[what, time or whom]]]
	var weight := 0                # a plan is only replaced by one that weighs as much or more
	var room := NOWHERE  # he is in at this hour
	var begins := 0                # this part of the day
	var ends := 0                  # -1 = no further part
	var exact := false             # the next one begins on the dot
	var breaks := false            # and even in the middle of this one
	var clock := 0                 # his own time
	var kind := 0                  # his script for this part
	var piece := 0  # number of that script
	var sets := {}                 # place -> set of movements
	var clothes := 0  # outfit of this part of the day, 0 = the first
	var has_on := 0                # which figure his body was made with
	var wears := 0                 # what a scene has put him into; only his figure of now has it on, for the day and a fight `clothes` counts (Cmd20_ActorMake)
	var values := {}  # what scripts have noted
	var actor: PortActor:          # null = he is not in this room
		set(x):
			changes += int(x != actor)
			actor = x
	static var changes := 0        # how often anybody's actor became another one, for `here`
	var held := {}                 # what he has on of which a figure is to be seen outside of fights: thing -> true
	var arms: PortWeapons          # those figures; null = none
	var started := false  # his script has begun
	var talk := 0                  # 1 is being talked to or was kicked, 2 turns back, 3 goes on in a moment
	var calm := 0                  # how he takes it: 0 stops and turns to Jack, 1 only looks, 2 takes no notice, 3 does not answer
	var answers := 0               # how he took it this time: calm, or 3 when he is late
	var hurries := false           # he is late by 15 minutes or more, until less than 7.5 are left: he does not answer
	var was_held := false  # he stood on his way before he was spoken to
	var walked := 0                # the usual movement he goes on with afterwards, by the scripts' number; 0 = none
	var goes_on := 0               # rounds since he turned back
	var noted := -1                # time of the day when his clock was moved last, -1 = not yet
	var lag := 0                   # while he is elsewhere: 1 he is behind the clock, 2 ahead of it
	var stretch := [0, 100]        # percent of this part of the day that his way in this room covers (Plan_SetPart)
	var change := 0                # of parts: 1 he was on his way out when Jack left, 2 the next part has begun by that, its first walk comes, 3 his script was over before Jack left (+333, bits 1 and 2)
	var passed := -1               # the last point of his way at which his clock was set
	var turned := 0.0              # the way he looked before
	var put_at: Array = []         # [place, turn] his next figure begins at, used once: where he stood when a fight took everybody out of the room (+74 of his record)
	var renewed := false           # a script gave him another plan: he takes it up in the next round
	var loads := 0                 # rounds for which the original would still be reading the plan he was given, see LOADS

	var guest := false             # made by a script, without a day of his own
	var made := false              # his figure was made by a script; his day goes on elsewhere, or he has none
	var sent := false              # this part of his day has named a room: only then does he come or go with it (Cmdc1_RoomOf)

var data := ""  # folder of the converted data
var mods: Mods  # what is changed
var state: PortState  # of the game
var current_fight: PortFight       # while the field runs a battle, for script queries
var scripts := PortScripts.new()  # that run
var beside_moves := PortBeside.new(self)  # the scripts beside everybody's movements
var ground: PortGround  # floor of the room
var areas := PortAreas.new(self)   # scripts of the floor
var room := -1  # number, -1 = none yet
var parts := {}                    # name of a part of the room -> its matrix, 12 numbers, rows
var ones := {}                     # number -> One
var _here: Array[One] = []         # those of them who have an actor, in their order
var _here_of := Vector2i(-1, -1)   # One.changes and the size of `ones` when that was looked up
## whom the player leads
var leader: PortJack:
	set(x):
		leader = x
		led.actor = x as PortActor
var led := One.new()               # the same for the scripts
var motion: PortMotion             # of the room
var air: PortAir                   # its colour and fog
var pressed := 0                   # buttons, as on the PS2: circle 2000, cross 4000 (hex)
var held_down := 0  # the same, as long as they are down
var met := false                   # this kick has met something and is over, though the foot is still out (Kick_Hit)
var struck := 0                    # in this round his foot has 1 struck something, 2 with a new flash and a noise
var foot := false                  # his foot is out for a kick
var flash := 0                     # rounds the flash of a kick that has met something is still to be seen
var loose_go := false              # with it creatures, things and copies go that hang on nobody
var asleep := false                # it is night and nobody lives on: from the dark until the new day is there (people_stopped of the original)
var leaving := false               # a script has ordered the change of room
var door_darkens := false          # he goes through a door, and it is getting dark for it: the change is under way (Room_SwitchOrder)
var to_title := false              # or the end of the game
var dark := 0.0                    # how black the picture is
var dark_colour := Color.BLACK  # of the darkness
var set_up_rounds := 0             # rounds script 0 of this room took until it ordered light, or in all
var _dark_to := 0.0  # goal
var _dark_step := 0.0  # a round
var _dark_pattern := 0             # which corners begin later (PortFade.DELAYS)
var dark_corners := PackedFloat32Array()   # how solid it is in each corner just now; empty = everywhere as dark says
var _dark_rest := 0                # rounds until it is bright again, 0 = stays
var bodies: PortBodies  # what somebody can bump into
var wild: PortWild                 # creatures and whoever else has behaviour of their own
var message := PortMessage.new()  # the box with what is said
var sound := PortSound.new()  # music, noises, voices
var steps := PortSteps.new()  # noises of feet
var sight := PortSight.new()  # who is out of the picture
var _leaning: Array = []           # numbers of those who tilt with sloping ground (tools/export_treads.py)
var names := {}  # number of the figure -> name
var _jobs: Array = []              # numbers of the open jobs, as they are listed
var _jobs_shown := false  # the list of jobs is open
var _statue := 0                   # the one that asked for window 18
var job_page := Callable()         # puts the page of the jobs over the game; false = there is none, then they are asked in the box for messages
var reels_page := Callable()       # puts the four reels of a lottery over the game (window 12); false = nobody can be shown them
var swap_page := Callable()        # puts the page of window 24 over the game for things without room: [[thing, how many], ..]; false = there is none
var _job_texts := {}               # number -> name, client, pay, what it is about
static var ignored: Variant = null  # for checks: a dictionary here takes what a command asked for in vain, with script and word -> how often
var _doing: Array = []             # the command that is carried out and its script, only while that is noted
var _windows := {}                 # window -> 1 up and already answered, -1 away
var _windows_go := {}              # windows that were told to go while their page still slides out: they are away when it is gone
var scene := -1                    # the scene file at hand (command 06): its scripts are those of kind 1
var _of_scene := {}  # scripts of the scene file
var _learns := {}                  # person -> experience a script has noted for him, given out in the next round
var shot := PortShot.new()         # the camera of scenes
var days := PortDays.new()  # what a day or a fight changes
var rails: PortRails               # and the walking one, for where it begins
var cast := {}                     # who is on stage in a scene; empty = everybody
var _cast_fades := false           # whoever comes on the list or is no longer on it fades in or out; else at once, as without an order (SceneCast_Construct)
const NO_RECORD := 0x131           # numbers from here on are creatures and things: nothing is written about what they wear
const CAST_FADES := 12.0           # rounds that takes
const OBTAINED := 6                # noise of the plates for money and things
const NEW_FRIEND := 11             # and of the one for a new friend
var bars := 0.0                    # the black bars of scenes, 0 to 1
var _bars_to := 0.0  # goal
var _bars_go := false              # they came with the message that is up, or were there, and go when it closes (bit 7 of command 89)
var ordered := -1                  # the room a scene has ordered
var way_in := 1                    # and by which way he comes in; 0 = at the noted place
var back_at := Vector3.ZERO        # that place (cm): of command 1c, of the last fight, menu or saved game
var back_turn := 0.0               # and which way he looks there (radians)
var start_bits := 3                # how that room starts: 1 with the leader, 2 with its script 0
var set_up_waits := false          # after a fight a scene is to start script 0 of the room: flag 63 is still on for it then (Cmd0a_Begin 002cd4c0; no part of the way back takes it off)
var set_up_again := false          # that script 0 runs, and the flag goes with it (field.gd `_set_up`)
var handed := 0                    # what was given in the window for that
var _box := [0, 0, 0, 0]           # the shop or shelf that was described: which kind, whose things, for whom, only this kind of thing
var hint := ""                     # what the player should know about a missing part
var lacks := {}                    # what scripts asked for and is not there -> how often; for tests
var missing := ""                  # the last line a script asked for that is not there; for tests
var rest_from_kick := 0            # rounds until one can kick again
var _rest_from_talk := 0  # rounds until one can talk again
var _hangs := {}                   # person -> those who hang on him, as it was in the round of the next
var _hangs_since := -1             # that round, -1 = not looked up yet
var show_figures := true           # a test without pictures needs none
var plate: PortPlate               # what was obtained, a new friend, the leader's money
var _plate_of := 0                 # the window it belongs to
var _got: Array = []               # what window 24 hands to the leader: [thing, how many] for each line
var _got_done := 0                 # so many of those lines were tried
var busts: PortBusts               # live pictures of those who speak
var show: PortSceneShow            # sprites, films, blur, the name of the place
var rails_eye := [Vector3.ZERO, Vector3.FORWARD]      # where the walking camera stands, and what it looks at
var clock_stopper: PortScripts.Run  # the script that has stopped the clock or let it run last (command 13)
var _party_note: Array = []        # window 20: [who, stays, 1 = leaves, all]
var _makes_room := 0               # who leaves for him, -1 = is being chosen
var _join_told := false  # that somebody joins has been said
var wide := false                  # the picture is wide: scenes ask for that and choose their view by it
var paint: PortPaint               # colours scripts have given to parts of the room (command 4d)
var looks := {}                    # node of the room -> opacity a script has just given it
var whole := true                  # is the room shown at all? A switch of its own: single parts stay hidden
var _tree: Array = []              # nodes of the room: [name, the one it hangs on]
const LAYERS := ["RLF_Normal", "RLF_Event", "RLF_Camera", "RLF_Zone"]  # names of the floors by number
var _plans := {}                   # person -> number -> words
var _book := {}                    # person -> what scripts have noted about them
var _text_firm := {}               # where the button does not hurry them, in the same order
var _text_answers := {}            # script -> line -> page -> lines of each answer, where one has more than one (tools/export_text_marks.py)
var _text_marks := {}              # marks inside the texts, by script and line (tools/export_text_marks.py)
var _own := {}                     # person -> scripts of their file
var _of_room := {}  # scripts of this room
var _rooms_read := {}  # room -> its scripts
var _begun := false                # the first day has been given out
const QUIET := [0x1e, 0x2c, 0x2e, 0x37, 0x4f, 0x41, 0x8e, 0x8f, 0xc3]      # nothing of it can be seen or heard here yet
const CURE := 0x9013               # number of the effect that heals ailments


## Sets everything up once: the helpers it hands things to, the names, and one entry with plan 1 for everybody who has plans. false = the plans have not been exported.
func open(folder: String, with: Mods, of: PortState) -> bool:
	data = folder
	mods = with
	state = of
	scripts.state = of
	scripts.stage = self
	days.state = of
	days.people = self
	days.open(folder)
	bodies = PortBodies.open(data)
	var who_leans := data.path_join("scripts/leaning.json")
	if FileAccess.file_exists(who_leans):
		_leaning = (JSON.parse_string(FileAccess.get_file_as_string(who_leans)) as Array).map(func(n: float) -> int: return int(n))
	wild = PortWild.open(self)
	led.id = 1
	led.sets = {}
	add_child(message)
	message.look(data, mods)
	PortPage.look(data, mods)
	add_child(sound)
	show = PortSceneShow.open(folder, with)
	plate = PortPlate.ready_for(folder, with)
	if plate:
		show.carry(plate)
	add_child(show)
	busts = PortBusts.open(folder, with)
	add_child(busts)
	busts.carries = carried_by
	message.leader_right = func(page: int) -> bool: return busts.will_be_right(1, page, message, _walker, shot.eye if shot.on else rails_eye[0], shot.target if shot.on else rails_eye[1])
	message.name_right = func(page: int) -> bool: return busts.name_right(page, message, _walker, shot.eye if shot.on else rails_eye[0], shot.target if shot.on else rails_eye[1])
	message.portrait = func(page: int) -> int: return busts.side_of(page, message, _walker, shot.eye if shot.on else rails_eye[0], shot.target if shot.on else rails_eye[1])
	message.is_there = func(who: int) -> bool: return _walker(who) != null
	message.words = func(page: Dictionary) -> Dictionary:
		return PortTextWords.fill(page, func(n: int) -> int: return state.vars[n] if n > 0 and n < 256 else 0, func(n: int) -> String: return names.get(str(file_of(n)), ""), func(n: int) -> String: return PortBag.thing(data, n).get("name", ""))
	steps.sound = sound
	steps.tread = PortTread.new()
	(get_parent() if get_parent() else self).add_child(steps.tread)      # not under the people: a fight hides them, but fighters leave marks, too
	steps.tread.open(folder, with, sound)
	is_the_game()
	if sound.open(data, mods):
		message.sound = sound
	message.closed.connect(_message_closed)
	message.answered.connect(func(which: int) -> void: state.vars[18] = which)
	var marks := data.path_join("scripts/text_marks.json")
	_text_marks = PortKnown.take(marks) if FileAccess.file_exists(marks) else {}
	var firm := data.path_join("scripts/text_firm.json")
	_text_firm = JSON.parse_string(FileAccess.get_file_as_string(firm)) if FileAccess.file_exists(firm) else {}
	var rows := PortKnown.tried(data.path_join("scripts/text_answers.json"))
	_text_answers = JSON.parse_string(FileAccess.get_file_as_string(rows)) if FileAccess.file_exists(rows) else {}
	var list := data.path_join("names.json")
	if FileAccess.file_exists(list):
		names = Mods.content.read(list)
	var path := data.path_join("scripts/plans.json")
	if not Mods.content.exists(path):
		return false
	_plans = PortKnown.take(path)
	if FileAccess.file_exists(data.path_join("scripts/jobs.json")):
		_job_texts = Mods.content.read(data.path_join("scripts/jobs.json"))
	for k: String in _plans:
		var one := One.new()
		one.id = int(k)
		ones[one.id] = one
		give_plan(one, 1, 0)
	return true


## He has no plan any more, but stays where he stands until the room changes: his scripts, his way and his movement end, and what came with him goes (Actor_Release with bit 1, Person_DropPlan).
func _let_be(one: One) -> void:
	scripts.stop_all_of(one.id)
	_take_things(one)
	beside_moves.leave(one.id)
	one.actor.hold(2)
	one.actor.halt()
	one.talk = 0
	one.started = false


## Another plan for the day, 0 = none (Person_SetPlan). false = the one he has weighs more. Without a plan nothing is left that could weigh,
## whatever was ordered: the next one, however light, is taken (Person_DropPlan). So is it for a saved game that still holds a weight without a plan.
func give_plan(one: One, number: int, weight: int) -> bool:
	if weight < one.weight:
		return false
	if number or one.id == PortDays.EVENT:
		_leave(one)
	elif one.actor:
		_let_be(one)
	one.with = [[], []]
	one.number = number
	one.weight = weight if number else 0
	one.room = room if one.actor else NOWHERE
	one.sets = {}
	one.kind = 0
	one.piece = 0
	one.begins = 0
	one.ends = -1
	one.plan = null
	one.put_at = []
	one.noted = -1
	_book.get(one.id, {}).erase(JUST_LOADED)
	var words: Array = _plans.get(str(one.id), {}).get(str(number), []) if number else []      # 0 = none
	if words:
		one.plan = PortScripts.open(words, 15, number, one.id)
		one.plan.plan = true
		one.ends = 0
	return true


## Does this one still have particles in the air? Only the figures of a volty attack are asked (film.gd).
func sparkles(_who: int) -> bool:
	return false


const LOADS := 10                  # rounds a plan that a script gives counts as not loaded yet; a night within them does not take it away (docs/_tale.md, "Plans over a night")


## Is something still on its way that a script waits for (wait of kind 2)? In the field everything is there at once.
func loading() -> bool:
	return false


## Command 35: 1 after a time, 2 a movement is over, 4 and 8 a fade, 16 its particles are gone; all of them, or any.
func _may_go(one: One) -> bool:
	var all: bool = one.leaves[0]
	for c: Array in one.leaves[1]:
		var met := true
		if c[0] == 1:
			c[1] -= 1
			met = c[1] <= 0
		elif c[0] == 2:
			met = not busy(c[1], 1)
		elif c[0] < 16:
			met = not busy(c[1], 0x20 if c[0] == 4 else 0x10)
		else:
			met = not sparkles(c[1])
		if met != all:
			return met
	return all


## In a scene and without a plan: neither the night nor another room takes him away (People_RunNewDay, Person_EnterLeave).
func in_scene(one: One) -> bool:
	return one.actor and not one.number and scripts.running(1, -1) != null


## It is dark, and the night has begun: what everybody was at ends, and nothing new begins until the new day is there (People_NewDay, step 1; People_Update).
func fall_asleep() -> void:
	asleep = true
	for one: One in ones.values():
		scripts.stop_all_of(one.id)


## The first day, and each morning after a night: everybody takes up his plan from its beginning and is where it has him at this hour (People_RunNewDay). Whom a scene or room has brought stays.
func begin_day() -> void:
	_begun = true
	for one: One in ones.values():
		if one.id == PortDays.EVENT and one.started or one.guest or in_scene(one) or one.actor and not one.plan:      # whoever a room or scene brought has no plan and stays
			continue
		_leave(one)
		if one.plan:
			one.plan.pc = 3
			one.ends = 0
			_catch_up(one)


## The clock was set within the day: later, and everybody goes on in their plan; earlier, and it begins anew.
func follow_clock(anew: bool) -> void:
	for one: One in ones.values():
		if not one.plan or one.id == PortDays.EVENT:         # the story director has one part for the whole day, and his script begins once in a room: he has no model, so he never comes to normal life, where parts change (Person_Update, step 3)
			continue
		if anew:
			_leave(one)
			one.plan.pc = 3
			one.ends = 0
		elif one.ends < 0 or one.ends > state.second():      # his part of the day still lasts; he hurries (Plan_CheckHour 0038a370)
			continue
		else:
			_leave(one)                                      # he is made anew where the next part has him by now (Plan_Restart)
		_catch_up(one)
		_come(one)


## Goes through the parts of his plan whose time is over.
func _catch_up(one: One) -> void:
	for guard in 1000:                                   # two plans that hand him to each other would never end
		if one.ends < 0 or one.ends > state.second():
			break
		_next_part(one)
	one.clock = state.second()
	one.noted = one.clock
	one.lag = 0


## Runs his plan up to the next hour: it says what he does, where, and until when (seconds of the game's day).
func _next_part(one: One) -> void:
	one.lag = 0
	one.kind = 0
	one.piece = 0
	one.breaks = false
	one.started = false
	one.sent = false
	var plan := one.plan
	scripts.run(plan)
	if one.plan != plan:                                 # his plan gave him another one; that begins with the day
		return
	one.hurries = false
	one.begins = one.ends
	one.ends = -1
	one.clock = one.begins
	if one.plan.pc:
		var w := int(one.plan.words[one.plan.pc]) if one.plan.pc < one.plan.words.size() else 0
		if w & 255 == 0xf0:
			one.exact = w >> 27 & 1 == 1
			one.ends = (w >> 8 & 0x1ffff) * 60


## Somebody by number, the leader too; null = not there.
func _one(who: int) -> One:
	return led if who == 1 else ones.get(who)


## The number of a person's files: five ranges (PersonFile_Find).
static func file_of(who: int) -> int:
	var n := who & 0xffff
	return n + (FIRST if n < 1000 else 386 if n < 2000 else -438 if n < 3000 else -1190 if n < 4000 else -2004)


## Puts Jack's figure into his outfit of now; given by the field, which draws him.
var dress := Callable()


## Puts a person into this room for a scene or a room's script, whatever his day says, and gives back his record. who = number, copy in the bits above 16; clothes = outfit for this figure only, 255 or 0 = as he is (Cmd20_ActorMake). Jack is always there; he only changes, and keeps that until the field itself changes the room (Jack_LoadFigure).
func _bring(who: int, clothes: int) -> One:
	if who == 1:
		if led and led.wears != clothes % 255:
			led.wears = clothes % 255
			if dress.is_valid():
				dress.call()
		return led
	var one: One = ones.get(who)
	if not one:
		one = One.new()
		one.id = who
		one.guest = true
		if who >> 16:                                    # a copy wears what the record of the person says (Cmd20_ActorMake, clothes ff)
			var of: One = led if who & 0xffff == 1 else ones.get(who & 0xffff)
			one.clothes = of.clothes if of else 0
		one.ends = -1
		ones[who] = one
	if one.renewed:                                      # the plan he was just given, or none, before he comes
		one.renewed = false
		give_plan(one, one.number, one.weight)
	if clothes != 255 and clothes:
		if one.actor and clothes != one.has_on:
			_dress(one, clothes)
		one.wears = clothes
	elif clothes == 255 and one.actor and who < PortRecords.PEOPLE and one.has_on != maxi(one.clothes, 1):      # his own ones, and he has put on others meanwhile
		_dress(one, maxi(one.clothes, 1))
		one.wears = 0
	if one.guest:
		one.room = room
	if not one.actor:
		one.made = _make(one)                            # where his day has him does not change by it (Cmd20_ActorMake)
	return one


## Another model for somebody who is here, 1 to 254: he stays where he is, and his scripts go on, whoever asks for it. Actor_LoadModelKind (00282370) lets go with 201 hex, model and
## the movements that belong to it; only bit 1 of Actor_Release (00281300) ends scripts, and Actor_Remove (002828a0), which sets all.
func _dress(one: One, clothes: int) -> void:
	var was := one.actor
	one.wears = clothes
	one.actor = null
	if not _make(one):
		one.actor = was
		return
	var now := one.actor
	now.enter(ground, was.at, was.heading)
	for what: String in KEPT_BY_BODY:
		now.set(what, was.get(what))
	if was.figure:
		was.figure.queue_free()
	if one.held:
		hang_worn(one)


## His mouth moves: his letters appear, or his voice is loud. Not when he only thinks.
func talks(who: int) -> bool:
	return message.speaker() == who and not message.thought() and (sound.mouth_open() or message.voiced() and not message.spoken)


## Whose scripts stand still during a scene: whoever the list hides. One without a model is not hidden, so his script still brings him, and what comes with him (SceneCast_Apply).
func stands_still(who: int) -> bool:
	var one: One = ones.get(who)
	return not on_stage(who) and not (one and one.actor and not one.actor.shown)


## Whether this one is seen now: without a list everybody, else those on it, creatures (4001 to 4299) and what hangs on somebody (SceneCast_Apply).
func on_stage(who: int) -> bool:
	if _on_list(who):
		return true
	var one := _one(who)
	return one != null and one.actor != null and one.actor.staged > 0      # not gone yet


## Does the list decide about him? Creatures and such it leaves alone.
static func _by_list(who: int) -> bool:
	return who & 0xffff <= 4000 or who & 0xffff >= 4300


## Is somebody on the list, or are there reasons why it does not ask for him? (SceneCast_Apply)
func _on_list(who: int) -> bool:
	var n := who & 0xffff
	if not cast or cast.has(who) or not _by_list(n) or who >> 16 > 0xff:
		return true
	var one: One = ones.get(who)
	# SceneCast_Apply exempts model doubles. Ordinary numbered actors still participate.
	if one and one.actor and one.actor.copy_of:
		return true
	return one != null and one.actor != null and one.actor.hung_on != 0 and (one.actor.hung_on == who or _on_list(one.actor.hung_on))


## Is a change of room under way? From the order of a script or the first dark of a door until the new room is there; the scripts run on meanwhile (GameValue_Busy).
func changes_room() -> bool:
	return leaving or door_darkens


## One round of coming on stage and leaving it. now: without any fading. Who must not be talked to (mark 8) stays until that is over and then always fades (SceneCast_Apply 003823a0).
func _step_cast(now := false) -> void:
	for one: One in here() + [led]:
		var a := one.actor
		if not a:
			continue
		var to := 1.0 if _on_list(one.id) else 0.0
		if a.staged == to:
			a.goes_late = false                          # wanted again, or gone
			continue
		if to == 0 and a.staged == 1 and a.marks & 8 and a._is and not now:
			a.goes_late = true
			continue
		var before := a.staged
		if before == 0 or before == 1:                   # how it goes is settled when it begins
			a.stage_fades = _cast_fades or a.goes_late and to == 0
		a.staged = to if now or not a.stage_fades or not a.shown or not a._is else move_toward(a.staged, to, 1 / CAST_FADES)
		a.seen = minf(a.seen, a.staged) if a.staged < before else a.staged
		if a.staged == 0:
			a.goes_late = false


## The list is dropped: everybody is seen again, in the way the list had, and the next list begins without fading (SceneCast_End 003822d0).
func _drop_cast() -> void:
	cast = {}
	_step_cast()
	_cast_fades = false


## The number of what he has brought with him, first or second; 0 = nothing.
func carried(who: int, which: int) -> int:
	var one: One = ones.get(who)
	return one.with[which][3] if one and one.with[which] else 0


## Person_EnterLeave: they come with what they have with them.
func _bring_things(one: One) -> void:
	for x: Array in one.with:
		if x and not x[3]:
			var copy := 10
			while ones.has(x[0] | copy << 16):
				copy += 1
			var thing := _bring(x[0] | copy << 16, x[1])
			thing.owner = one.id
			x[3] = thing.id
			if thing.actor:
				if x[2]:
					thing.actor.moves.add(data, 3, "%d_5_%d" % [file_of(x[0]), x[2]])


## What he has brought goes with him.
func _take_things(one: One) -> void:
	for x: Array in one.with:
		if x and x[3]:
			if ones.has(x[3]):
				_leave(ones[x[3]])
				ones.erase(x[3])
			x[3] = 0


## Shows or hides all that hangs on somebody, and what hangs on that (Actor_HideAll).
func _show_hung(who: int, yes: bool) -> void:
	for one: One in ones.values():
		if one.actor and one.actor.hung_on == who and one.id != who:
			one.actor.shown = yes
			_show_hung(one.id, yes)


## Command 32 for one of them, with bit 31 for his copies too, with bit 29 for all below him (ActorFade_Colour, ActorFade_Alpha 0028fec0).
func _colour(p: PortActor, who: int, w: PackedInt64Array, bits: int, part: String, rounds: float) -> void:
	p.colour(w, bits, part, rounds)
	if int(w[0]) >> 31 & 1:
		if busts:
			busts.colour_of(p, w, bits, part, rounds)
		for a: PortActor in _copies(p):
			a.colour(w, bits, part, rounds)
	if int(w[0]) >> 29 & 1:
		for one: One in ones.values():
			if one.actor and one.actor.hung_on == who and one.id != who:
				_colour(one.actor, one.id, w, bits, part, rounds)


## Who was made from him by command d3; of a copy those made before it. Whoever command 20 makes stands for himself (Actor_BecomeCopy 0028a500).
func _copies(p: PortActor) -> Array:
	var all: Array = []
	for one: One in ones.values():
		var a := one.actor
		if a and a.copy_of and a != p and (a.copy_of == p or a.copy_of == p.copy_of and a.id < p.id):
			all.append(a)
	return all


## Command 1a, bits 6 and 7: what somebody has in use is seen on him, or not. Of the people all of it, or all of one group (1 = weapons); of others just the thing that is named.
## how: 1 off for good, 2 seen, 3 still his, but not seen. (Cmd1a_Wear, Worn_SwitchAll, Worn_Switch)
func _switch_worn(who: int, thing: int, group: int, how: int) -> void:
	var one := _one(who)
	if not one or not one.actor:
		return
	var all := state.worn_by(who & 0xffff) if who & 0xffff < NO_RECORD else [thing]
	for n: int in all:
		if group and int(PortBag.thing(data, n).get("kind", 0)) != group:
			continue
		if how == 2:
			one.held[n] = true
		else:
			one.held.erase(n)
	hang_worn(one)


## The weapon with this number of a figure, in the hand of the first who holds one; null = nobody does (Worn_MakeFigure makes it an actor like any other).
func _weapon_of_number(who: int) -> PortActor:
	for one: One in [led] + ones.values():
		if one and one.arms and one.arms.weapon and one.arms.weapon.id == who:
			return one.arms.weapon
	return null


## Whoever has this figure on as a thing in use, null = nobody. The figure of a worn thing is found under its number like anybody: only the last byte of the copy is
## compared, and the first of a kind has 0 there; who wears it is in the bits above (Worn_MakeFigure 00297ab0, Actor_Make 00282d90).
func _wearer_of(who: int) -> One:
	if who <= 3000 or who > 3186 or ones.has(who):
		return null
	for one: One in [led] + ones.values():
		if one and one.actor and one.held.keys().any(func(n: int) -> bool: return PortWeapons.figure_of(data, n) == who):
			return one
	return null


## Makes the figures of what is to be seen on him anew; also when he has got another body.
func hang_worn(one: One) -> void:
	var was: PortActor = one.arms.weapon if one.arms else null
	if one.arms:
		one.arms.queue_free()
	one.arms = null
	if one.held and one.actor and show_figures:
		one.arms = PortWeapons.open(data, mods, one.held.keys(), one.actor.moves)
		if was and one.arms.weapon and one.arms.weapon.id == was.id:      # what a script has made of it stays
			one.arms.weapon = was
		add_child(one.arms)


## What somebody no longer has in use goes from him by itself; copies and all without a record keep theirs (Worn_Update).
func _look_after_worn() -> void:
	for one: One in (here() if PortSkip.now else ones.values()) + [led]:      # who has no figure can wait until the scene is seen
		if one.held and one.id < NO_RECORD:
			var gone := one.held.keys().filter(func(n: int) -> bool: return not state.wears(one.id, n))
			for n: int in gone:
				one.held.erase(n)
			if gone:
				hang_worn(one)


## Is that what somebody hangs on there, with the part he hangs on?
func _is_held(a: PortActor) -> bool:
	var by := _walker(a.hung_on)
	if not by or a.hung_at and by.moves.numbered(a.hung_at) < 0:
		return false
	return a.hung_on == 1 or not (by as PortActor)._is.is_empty() and by.shown


## Where what somebody hangs on is now. false = that one is not there.
func _hold(a: PortActor) -> bool:
	if not _is_held(a):
		return false
	var by := _walker(a.hung_on)
	var node := by.moves.numbered(a.hung_at) if a.hung_at else 0
	if a.hung_on == 1:                                   # he is only drawn up after everybody else
		leader.moves.pose()
		a.over = leader.moves.matrices(leader.at, leader.heading)[node]
	else:
		var other := by as PortActor
		other.posed()
		a.over = other._is[node]
	return true


## jumped: straight into the story; else what it needs is there already. own: whose script it is: nobody's when the program begins it (Field_AfterFight), Jack's when
## he stepped on a piece of floor, for command 04 hands on its own person.
func play_scene(file: int, number: int, jumped := true, own := 0) -> void:
	command(6, 0, PackedInt64Array([file]), PortScripts.open([0, 0, 0], 1, 0, 1))
	state.set_flag(0x1f40, 1, int(jumped))                         # with it a scene first brings what it needs, its room too
	state.set_flag(0, 0, 1)                                        # a scene runs: who begins it otherwise, a room or the scene before, has set it already
	scripts.start(1, number, own)


## Is there a file for this scene? Two orders of fights (creature 1051, person 32) name one that is not on the disc.
func has_scene(file: int) -> bool:
	return Mods.content.exists(data.path_join("scripts/scenes/%d.json" % file))


## What a talk or a scene has left on the screen goes before a fight begins: the pictures of those who spoke at once, then the black bars slide out.
## false = not yet; until then the old picture is not taken and the noise of the fight waits (Fight_Enter, steps 1 and 2).
func clear_for_fight() -> bool:
	busts.away()
	_bars_go = false
	_bars_to = 0
	return bars <= 0


## The black bars come in or go out by one round, within 8 (BlackBars_Update).
func slide_bars() -> void:
	_move_bars()
	_look_after_worn()
	_step_cast()


## The bars alone.
func _move_bars() -> void:
	bars = move_toward(bars, _bars_to, 1 / 8.0)


## One round of the plate and of the box with the leader's money, whose counting is heard (MoneyBox_Step). pressed, held: buttons, as for PortPlate.round_of.
func _step_plate(pressed_now: int, held: int) -> void:
	plate.round_of(value(state.leads, 0x06), pressed_now, held)
	if plate.counts >= 0:
		sound.noise(0, plate.counts, PortPage.LOUD, 0)


## While a room is being changed only the windows, the portraits and the bars go on: a plate that is on its way out does not stop halfway over the dark (World_Update).
## The name of the new room waits, for its script says it right before the light.
func windows_go_on() -> void:
	if plate:
		_step_plate(0, 0)
	busts.step(message, _walker, shot.eye if shot.on else rails_eye[0], shot.target if shot.on else rails_eye[1])
	_move_bars()


## The message is over, however it ended (Message_Close).
func _message_closed() -> void:
	_visitor_message = false
	if _bars_go:
		_bars_to = 0
	_bars_go = false


## A script of the scene has ended: a message that is still up and is of its own text goes with it (Cmd00_End, Message_FreeText).
func scene_script_over(number: int) -> void:
	if message.up and message.of_scene == number:
		message.close()


## Whoever hangs on somebody who is taken away goes with him, or hangs on nobody any more: his place counts from the middle of the room then (Actor_DropModel 0028b4d0).
func _part_with_hung(who: int, goes: bool) -> void:
	for other: One in ones.values():
		if other.actor and other.actor.hung_on == who and other.id != who and other != led:
			if goes:
				_leave(other, true)
				if other.guest:
					ones.erase(other.id)
			else:
				other.actor.let_go_of(false)
				for what: String in PortActor.RESTS:         # only a script that takes him off gives him his body back (Cmd27_Detach)
					other.actor.set(what, false)


## Somebody goes, or only what scripts do with him: a message with his own text is closed first (Actor_Release 00281300, Message_FreeText).
func _takes_his_words(who: int) -> void:
	if message.up and message.of_person == who:
		message.close()


## The end of a scene: everything that was only for it.
func scene_over() -> void:
	set_up_waits = false                                 # it had no use for script 0
	_drop_cast()
	_bars_to = 0
	show.clear()
	if plate:
		plate.clear()
	if shot.on:
		shot.leave()


## A script of the day has turned into another one: noted, so that his time counts for that.
func note_script(who: int, kind: int, number: int) -> void:
	var one: One = ones.get(who)
	if one and kind in [2, 4]:
		one.kind = kind
		one.piece = number


## Those of the room are ended from outside, with their part for cleaning up: a door there gives back the flag "in use", else every door with its number would be dead from then on; a lift names the place for after a fight (Room_TakeOut, Script_Stop).
func end_scripts_of_room() -> void:
	for r: PortScripts.Run in scripts.runs.duplicate():
		if r.kind == 3 and r.pc:
			scripts.stop(r)


## Another room. floor_now: its ground; info: its parts and tree out of walk.json. Ends the scripts of the old one, lets go who belonged there, takes along whom a scene has brought, runs the start script of the room in the dark and puts everybody of this hour in (Room_SwitchUpdate, Room_Start).
func enter(number: int, floor_now: PortGround, info: Dictionary) -> void:
	parts = info.get("parts", {})
	_tree = info.get("tree", [])
	looks = {}
	paint = null
	leaving = false
	door_darkens = false
	pressed = 0
	var scene_goes_on := scripts.running(1, -1) != null
	var turning := bodies.turning_of(1, 1) if bodies else []
	if leader is PortActor and turning:                  # only on a route of a script; by the stick he turns as he likes (jack.gd)
		(leader as PortActor).turns_at = turning[0]
		(leader as PortActor).stops_from = turning[1]
	for one: One in ones.values():
		if one.id == PortDays.EVENT:                     # goes with Jack from room to room; in another one the script begins anew and asks its flags again (Person_EnterLeave)
			if number != room:
				_leave(one)
			continue
		if scene_goes_on and one.actor and not _visitors.has(one.id) and (not loose_go or one.actor.hung_on if one.guest and one.id >= FIRST_LOOSE else not one.number):      # whom the scene has brought comes along (Room_SwitchUpdate)
			one.room = number
			one.actor.ground = floor_now
			one.actor._grounded = Vector3.INF
			continue
		_note_leaving(one)
		_leave(one)
		if one.guest:
			ones.erase(one.id)
	loose_go = false
	end_scripts_of_room()
	scripts.runs = scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.pc and (r.kind == 1 or r.who == PortDays.EVENT))     # a scene goes on in the next room
	if not scene_goes_on:
		_drop_cast()
	ordered = -1
	message.close()
	sound.leave_room()
	sound.room = number
	steps.clear()
	steps.seen = PortSeenGround.open(data, number)
	sight.clear()
	if not scene_goes_on:
		led.held.clear()
		hang_worn(led)
	room = number
	led.room = number
	ground = floor_now
	_of_room = scripts_of_room(number)
	whole = true
	if start_bits & 2:
		scripts.start(3, 0, 1)
	start_bits = 3
	set_up_waits = false
	set_up_again = false
	set_up_rounds = 0
	for i in 60:                                         # the picture is still dark: the start script sets the room up first
		if not scripts.running(3, 0):
			break
		set_up_rounds += int(dark != 1 or _dark_to == 1)     # until it makes it bright
		areas.while_set_up()
		scripts.step(3)
	for one: One in ones.values():
		if one.noted < 0:
			_catch_up(one)
		else:
			for guard in 20:                             # as the clock stands, and as far as he has come himself
				var now := state.second()
				var since := now - one.noted
				one.noted = now
				if not one.plan or one.actor or not _time_elsewhere(one, now, since):
					break
				_next_elsewhere(one)
		_come(one)
	areas.opening = PortAreas.OPENING
	_visitors.clear()
	for id: int in Mods.content.guests:
		var guest: Dictionary = Mods.content.guests[id]
		if guest.room.hex_to_int() != room or ones.has(id):
			continue
		_visitors[id] = guest
		var visitor := _bring(id, 1)
		if not visitor.actor:
			_visitors.erase(id)
			ones.erase(id)
			continue
		var at: Array = guest.at
		visitor.actor.enter(ground, Vector3(at[0], at[1], at[2]), deg_to_rad(guest.get("heading", 0.0)))
		visitor.actor.shown = true
		visitor.actor.untold = false


## Room-local visitors never enter the party, timetable or saved plan list.
var _visitors := {}
var _visitor_message := false


func _visit(guest: Dictionary) -> bool:
	var line: String = guest.text
	var scene := int(guest.get("scene", 0))
	var dialogue: String = guest.get("dialogue", "")
	if guest.has("quest"):
		var q: Dictionary = guest.quest
		var stage: int = state.mod_quests.get(q.id, 0)
		if stage == 0:
			state.mod_quests[q.id] = 1
		elif stage == 1:
			var has: Dictionary = state.things.get(state.leads, {})
			if int(has.get(int(q.need), 0)) < 1:
				line = q.get("reminder", line)
			elif PortBag.add(state, data, state.leads, int(q.reward), 1) == 1:
				state.mod_quests[q.id] = 2
				line = q.done
			else:
				line = "Make room in your bag and come back."
		else:
			line = q.done
		if stage < 2:
			scene = 0
			dialogue = ""
	if scene and has_scene(scene):
		var part := int(guest.get("part", 1))
		var script: Variant = PortKnown.json(data.path_join("scripts/scenes/%d.json" % scene))
		if script is Dictionary and script.get(str(part)) is Dictionary and script[str(part)].get("") is Array and script[str(part)][""].size() >= 4:
			play_scene(scene, part, false)
			return true
	var lines := Mods.content.sequence(dialogue)
	if not lines:
		lines.append(line)
	var pages := []
	for text: String in lines:
		pages.append({who = 0, text = str(guest.name) + "\n" + text, wait = -1, key = true, ends = true})
	_visitor_message = message.start(0, [[], pages], Callable(), 0)
	return _visitor_message


## What its scripts say (tools/export_room_texts.py): signs, locked doors, somebody in passing.
func _texts_of_room() -> Dictionary:
	var key := "text %x" % room
	if not _rooms_read.has(key):
		var path := data.path_join("scripts/room_texts/%x.json" % room)
		_rooms_read[key] = PortPageNames.put(data, "scripts/room_texts/%x.json" % room, Mods.content.read(path)) if Mods.content.exists(path) else {}
	return _rooms_read[key]


## All scripts of a room, number -> words; read once.
func scripts_of_room(number: int) -> Dictionary:
	if not _rooms_read.has(number):
		var path := data.path_join("scripts/rooms/%x.json" % number)
		_rooms_read[number] = PortKnown.take(path) if Mods.content.exists(path) else {}
	return _rooms_read[number]


## Shows or hides the parts whose name begins so; the floor fastened to them goes with them (Scene_ShowNode, Model_SetOpacityOf).
func show_part(name_of: String, deep: bool, opacity: float) -> void:
	var hit := {}
	for i in _tree.size():
		if str(_tree[i][0]).begins_with(name_of) or deep and hit.has(int(_tree[i][1])):      # a node stands behind the one it hangs on
			hit[i] = true
			looks[i] = opacity
			for p: Dictionary in ground.pieces:
				if p.layer < 4 and _tree[i][0] == "%s%02d" % [LAYERS[p.layer], p.number]:
					p.off = int(opacity < 0.5)


## In a fight the areas of layers 1 and 3 with a number below 63 (hex) are no floor, and what is drawn for them is not seen (Fight_ShowRoom).
func bare_for_fight() -> void:
	for p: Dictionary in ground.pieces:
		if p.layer in [1, 3] and p.number < 0x63:
			p.off = 1
			for i in _tree.size():
				if _tree[i][0] == "%s%02d" % [LAYERS[p.layer], p.number]:
					looks[i] = 0.0


## Somebody enters the room, if his plan has him here now.
func _come(one: One) -> void:
	if one.id == PortDays.EVENT:
		if one.piece and not one.started and room >= 0:
			_begin_script(one)
		return
	if one.room != room or not one.piece:
		return
	if one.actor:
		if one.made:                                     # a script made him, and now his day has him here too
			one.made = false
			_begin_script(one)
		return
	if _make(one):
		if one.put_at:
			one.actor.at = one.put_at[0]
			one.actor.heading = one.put_at[1]
			one.put_at = []
			one.change = 0
		_bring_things(one)
		_begin_script(one)
		one.actor.note(true)


## The folder of somebody's figure by the number the scripts use; "" = there is none.
static func figure_of(data: String, who: int, number: int) -> String:
	var figures: Dictionary = PortKnown.json(data.path_join("scripts/figures.json"))
	return figures.get(str(who & 0xffff), {}).get(str(number), "")


## Builds his body: figure of his clothes, movements, coming and going parts, face, size. false = he has neither figure nor portrait.
func _make(one: One) -> bool:
	var a := wild.figure_for(one.id)
	a.id = one.id
	a.leans = one.id & 0xffff in _leaning
	var number := file_of(one.id)
	var file := figure_of(data, one.id, one.wears if one.wears else maxi(one.clothes, 1))
	if _visitors.has(one.id):
		file = _visitors[one.id].figure
		if not FileAccess.file_exists(data.path_join("persons/%s/person.json" % file)):
			return false
	if not file:
		file = figure_of(data, one.id, 1)
	var bare := not file and PortMarkSparks.knows(data, str(number))      # smoke, dust or light and no body
	if not file and not bare and not busts.has_file(number):
		return false
	one.has_on = one.wears if one.wears else maxi(one.clothes, 1)
	bodies.dress(one.id, one.has_on)
	a.starts_areas = PortAreas.starts(one.id, bodies.of(one.id))
	a.moves = PortMoves.open(data, file) if file else PortMoves.empty()
	for place: int in one.sets:
		a.moves.add(data, place, "%d_%d_%d" % [number, {0: 1, 1: 2, 3: 5}[place], one.sets[place]])
	a.ground = ground
	var bits := bodies.bits_of(one.id, one.wears if one.wears else maxi(one.clothes, 1))
	if bits:
		a.embody(int(bits[0]), int(bits[1]) == 1)
	var turning := bodies.turning_of(one.id, one.wears if one.wears else maxi(one.clothes, 1))
	if turning:
		a.turns_at = turning[0]
		a.stops_from = turning[1]
	a.usual(1)
	a.untold = true
	if show_figures and file:
		a.figure = Person.open(data, file, mods)
		if a.figure:
			a.figure.visible = false
			add_child(a.figure)
	elif show_figures and bare:
		a.figure = Person.bare(str(number))
		a.figure.visible = false
		add_child(a.figure)
	a.own = PortOwn.open(data, file, a.figure)
	a.sparkle(data, str(number) if bare else file, mods)
	a.wind = PortWindTube.open(data, str(number))
	a.parts = PortParts.open(data, file, a.figure)
	if file:
		a.face = PortFace.open(data, file, a.moves, a.figure)
	one.actor = a
	return true


## Begins what his plan has him do, as far on as his hour is over (percent).
func _begin_script(one: One) -> void:
	one.started = true
	var share := part_done(one)
	if one.piece and (one.actor or one.id == PortDays.EVENT):
		scripts.start(one.kind, one.piece, one.id, floorf(share))
		_set_stretch(one, share)


## He goes: scripts, things and figure. His plan stays. with_all: what hangs on him goes, too (Actor_Remove 002828a0); else it is let go.
func _leave(one: One, with_all := false) -> void:
	one.made = false
	if one.actor:
		_part_with_hung(one.id, with_all)
	if one.id == PortDays.EVENT:
		scripts.stop_all_of(one.id)
		one.started = false
	if one.actor:
		_takes_his_words(one.id)
		scripts.stop_all_of(one.id)
		_take_things(one)
		beside_moves.leave(one.id)
		if one.actor.figure:
			one.actor.figure.queue_free()
		one.held.clear()
		hang_worn(one)
		one.actor = null
		days.forget(one.id)
		one.wears = 0
		one.talk = 0
		one.stripped = false


## One round for everybody.
func step() -> void:
	_give_experience()
	flash = maxi(flash - 1, 0)
	_go_dark()
	if not _begun:                                       # a scene that sets the clock to another day changes nothing about their plans (Cmd12_Clock)
		begin_day()
	var all := cast.is_empty()
	for one: One in ones.values():
		if one.loads and not asleep:                     # in the night the order of a plan stays as young as it was
			one.loads -= 1
		if one.renewed:
			one.renewed = false
			give_plan(one, one.number, one.weight)
			_catch_up(one)
			_come(one)
		if asleep:
			continue
		if all or (one.actor or cast.has(one.id) or not _by_list(one.id)) and on_stage(one.id):      # without a list everybody is. Asked for some 275 people a round: most are neither here nor on it
			_keep_time(one)
	sound.step(state.clock)
	if leader is PortActor and not leader is PortFighter:
		beside_moves.step(state.leads, leader as PortActor)        # he has moved already
	scripts.step()
	wild.touched.clear()
	wild.calm = maxi(wild.calm - 1, 0)
	_show_faces()
	for one: One in here():
		if one.actor:                                    # somebody before him may have taken him along
			one.actor.step_fades()
			if one.leaves and _may_go(one):
				one.leaves = []
				_leave(one)
				if one.guest:
					ones.erase(one.id)
	if leader is PortActor:
		(leader as PortActor).step_fades()
	for one: One in [led] + here():
		if one and one.arms and one.actor:
			one.arms.step(one.actor)
	if paint:
		paint.step()
		if motion:
			for n: int in paint.sizes:
				if motion.parts.has(n):
					motion.parts[n].size = paint.sizes[n]
					motion.parts[n].fresh = true
	show.music_plays = sound.playing >= 0
	show.sign_leaves("%x" % room)
	show.step()
	if plate:
		_step_plate(pressed, 0x4000 if PortPad.down("cross") else 0)
	busts.step(message, _walker, shot.eye if shot.on else rails_eye[0], shot.target if shot.on else rails_eye[1])
	slide_bars()
	shot.step(func(who: int, off: Vector3, turns: bool) -> Vector3:
		var w := _walker(who)
		return w.at + (off.rotated(Vector3.UP, w.heading) if turns else off) if w else Vector3.INF)
	for one: One in ones.values():
		if one.actor and not on_stage(one.id):
			one.actor.note()
		elif one.actor:
			_step_talk(one)
			var from := one.actor.at
			var looked := one.actor.heading
			if one.actor.shown:                              # who is hidden stands still: no movement, no route, no way (Actors_UpdateParts passes over him)
				one.actor.live()
			beside_moves.step(one.id, one.actor)
			if not one.actor:                                # its own script has sent it away
				continue
			one.actor.way = one.actor.at - from
			one.actor.look_on()
			if one.actor.shown and one.actor.at != from and one.actor.part == "" and not one.actor.hung_on and one.actor.bumps and one.actor.stuck < PortActor.HELPED:
				var made := bodies.step(one.id, from, one.actor.at, one.actor.heading, not one.actor is PortBeast or (one.actor as PortBeast).slides, _others(one.id), looked)
				if made[2] == 1:
					wild.touched[one.id] = true
				one.actor.at = made[0]
				wild.settle(one, from, made[1] != 0)
			elif one.actor.shown:
				wild.settle(one, from, false)
			if one.actor.shown and one.actor.part == "" and not one.actor.hung_on and not one.actor is PortBeast:
				if one.actor.stuck < PortActor.HELPED:
					one.actor.hold_by_walls(from, func(there: Vector3) -> bool:
						return not one.actor.bumps or not bodies.step(one.id, from, there, one.actor.heading, false, _others(one.id), looked)[1])
				one.actor.unstick()
			one.actor.note_stride(from)
			if one.actor.face:
				one.actor.face.talks = talks(one.id)
			if one.actor.hung_on:
				continue
			one.actor.note()
			if one.actor.shown:
				areas.step(one.id, one.actor)
			if one.actor.shown and one.actor.on_ground:
				feet(one.id, one.actor)
			elif one.actor.shown:
				_away(one.id, one.actor, bodies.treading(one.id))
	for one: One in here():
		if one.actor and one.actor.hung_on:
			if PortSkip.now and one.actor._is and _is_held(one.actor):      # unseen: only when somebody asks
				one.actor.note()
				one.actor.hangs = _hold.bind(one.actor)
			elif _hold(one.actor):
				one.actor.note()
			else:
				one.actor._is = []
	if not (state.flags[0] or state.flags[0x63] or holds_leader()) and not (leader is PortActor and leader.moves and leader.moves.now == PortJack.KICK):      # they count only while the player leads him (Jack_Update)
		_rest_from_talk = maxi(_rest_from_talk - 1, 0)
		rest_from_kick = maxi(rest_from_kick - 1, 0)
	areas.round_over()


## What the text orders of faces (MessageCmd_Face); 12 = the picture of the eyes, which has four quarters (MessageCmd_EyePicture, Eyes_SetPicture).
func _show_faces() -> void:
	for f: Array in message.faces():
		var w := _walker(f[0]) as PortActor
		if w and w.face:
			match f[1]:
				0: w.face.express(f[2])
				1: w.face.lids(f[2])
				2: w.face.mouth(f[2])
				12 when f[2] < 4: w.face.eyes_kind(f[2])


## Whoever the camera stands in is not seen, and comes back when it has left him; at once when the picture has cut. Not those who hang on somebody, nor copies
## (CameraFade_Update). eye: the camera's place as the game counts.
func out_of_sight(eye: Vector3, cut: bool) -> void:
	for one: One in here():
		var a := one.actor
		if a:
			a.cut_waits = a.cut_waits or cut
		if a and a.shown and not a.hung_on and not one.id >> 16:
			a.make_way(bodies.holds_camera(one.id, a.at, a.heading, eye), cut)
	var me := led.actor
	if me:
		me.make_way(bodies.holds_camera(1, me.at, me.heading, eye), cut)


## Notes whether he is out of the picture in this round, and says so. While he has a live picture beside the text he keeps the mark once he has it (SightWatch_Update). shape: his body.
func _away(who: int, w: PortJack, shape: Dictionary) -> bool:
	return sight.was_out(w) and busts.shows(who) or sight.misses(w, shape)


## What his feet leave and sound like in this round, if he is in the picture. who: his number, the copy in the upper half
func feet(who: int, w: PortJack) -> void:
	var shape := bodies.treading(who)
	if _away(who, w, shape) or PortSkip.now:             # asked in any case: who is out of the picture stands in nobody's way
		if steps.tread:
			steps.tread._of(w).flew = false              # a landing nobody sees is not made up for later
			steps.tread._of(w).asks = 0                  # nor a kick or a puff of smoke
		return
	var shoes := bodies.shoes(who & 0xffff, w.moves._file)
	if w.no_steps:
		shoes = []
	if shoes and w.footsteps:
		shoes = [shoes[0], shoes[1], int(w.footsteps == 2)]
	steps.step(who, w, w._is, ground, shoes)
	if steps.tread and shoes and shoes[0]:
		steps.tread.body(w, ground, shape, shoes[2])


## Everybody who has an actor, in the order of `ones`, which holds some 275 people of whom a handful is here. Looked up anew when an actor or the number of people has changed.
func here() -> Array[One]:
	var now := Vector2i(One.changes, ones.size())
	if now != _here_of:
		_here_of = now
		_here = []                                       # a new list: somebody may still go through the old one
		for one: One in ones.values():
			if one.actor:
				_here.append(one)
	return _here


## Everybody somebody can bump into: [person, place, heading]. Who goes through everybody for half a second, because he got nowhere, is nobody's obstacle
## in that time either (Person_Unstick takes his body off the list of Body_ListAll). Nor is who is hidden or told to bump into nobody, Jack like everybody else. Nor is who is out of the picture, unless he has a live picture beside the text.
func _others(but: int) -> Array:
	var out := []
	if but != 1 and leader and leader.shown and leader.bumps and (not sight.was_out(leader) or busts.shows(1)):
		out.append([1, leader.at, leader.heading])
	for one: One in here():                              # asked for once or more by everybody who walks, in every round
		if one.id != but and one.actor.shown and one.actor.bumps and one.actor.stuck < PortActor.HELPED and (not sight.was_out(one.actor) or busts.shows(one.id)):
			out.append([one.id, one.actor.at, one.actor.heading])
	return out


## Black, or bright again, in so many rounds. stays: else a black picture is bright again at once. pattern: corners that begin later (PortFade.DELAYS); the whole lasts longer by their waiting.
func fade(to: float, rounds: float, stays := true, pattern := 0) -> void:
	_dark_to = to
	_dark_pattern = pattern
	_dark_step = 1 / maxf(rounds * (1 + PortFade.longest(pattern)), 1)
	_dark_rest = 0 if stays or to == 0 else 4              # time enough for a change of room


## The darkness goes on by one round.
func _go_dark() -> void:
	if dark != _dark_to:
		dark = move_toward(dark, _dark_to, _dark_step)
		if absf(dark - _dark_to) < _dark_step * 0.01:    # what adding up leaves would be a round more
			dark = _dark_to
	elif _dark_rest:
		_dark_rest -= 1
		if _dark_rest == 0:
			fade(0, 1)
	dark_corners = PortFade.corners(dark, _dark_to, _dark_pattern)


## The same darkness as other people have: those of a film or of a scene beside a fight.
func dark_as(others: PortPeople) -> void:
	dark = others.dark
	dark_colour = others.dark_colour
	dark_corners = others.dark_corners


## Is the picture still getting dark or bright, or does one picture still go over into the next?
func fading() -> bool:
	return dark != _dark_to or show != null and show.cross > 0 and show._cross_wait >= 0


## Condition 9: does somebody look at somebody, at a place, or the same way as those? (Cond_Facing)
func faces(a: int, b: int, r: PortScripts.Run) -> bool:
	var one := _walker(scripts.actor(a & 0xffffff, r))
	if not one:
		return false
	var angle := deg_to_rad((b >> 16 & 31) * 11.25)
	var wide := deg_to_rad((b >> 21 & 127) * 2)
	var what := (a >> 24 & 255 | b << 8) & 0xffffff
	var own := one.heading
	var kind := b >> 28 & 7
	var goal := angle
	if kind == 1:
		var other := _walker(scripts.actor(what, r))
		if not other:
			return false
		if b >> 31 & 1:
			own += angle
			goal = other.heading
		else:
			if other.at.x == one.at.x and other.at.z == one.at.z:
				return true
			goal = atan2(other.at.x - one.at.x, other.at.z - one.at.z) - angle
	elif kind == 2:
		var spot := _spot(what & 0xffff, r)
		if b >> 31 & 1:
			own += angle
			goal = spot[1]
		else:
			if spot[0].x == one.at.x and spot[0].z == one.at.z:
				return true
			goal = atan2(spot[0].x - one.at.x, spot[0].z - one.at.z) - angle
	return absf(wrapf(own - goal, -PI, PI)) <= wide


## The scripts of the floor under the leader begin, and what his kick strikes answers; only while the player has him.
func floor_events() -> void:
	areas.step(1, leader as PortActor)
	ground.under(leader.at)
	var under_him := ground.event
	struck = 0
	if not foot:
		return
	if wild.kick():                                      # somebody has answered: this kick is over
		met = true
		return
	var way := Vector3(sin(leader.heading), 0, cos(leader.heading))
	ground.under(leader.at + way * 55)                   # Kick_Floor: areas he does not stand in himself
	var hit := false
	for i in 3:
		var n := ground.event >> 8 * i & 255
		if n and n != under_him >> 8 * i & 255 and words_of(3, n, 1):
			var r := scripts.start(3, n, 1)
			hit = hit or r == null or r.pc != 0          # one that runs already counts, one that was over at once does not: then his foot may still meet the wall
	ground.under(leader.at)
	if hit:                                              # that is seen and heard by what happens there
		met = true
	elif _kicks_wall(leader.at, leader.at + way * 10):
		strike()
		met = true


## His foot has struck a body or a wall: the pad shakes, and unless the flash of the last one is still there, a flash and a noise (Kick_Show).
func strike() -> void:
	struck = maxi(struck, 2 if flash == 0 else 1)
	if flash == 0:
		flash = FLASHES
		if steps.tread:
			steps.tread.kick(kicks_at(), leader.heading)


## Where his kick meets: at the box of the foot, 1 cm ahead in its own direction; without a picture of him where he stands.
func kicks_at() -> Vector3:
	var toes: int = leader.moves.numbered("FootBox_R1")
	return PortBlows._back(leader._is[toes] * Vector3(0, 0, -0.01)) if toes >= 0 and toes < leader._is.size() else leader.at


## Does a kick from here to there (10 cm ahead) meet a wall? Ground closed to everybody must lie there, a wall before it that he meets fairly straight, and no
## corner: 55 cm along the wall to either side no other one may be met straight (Kick_Wall).
func _kicks_wall(from: Vector3, to: Vector3) -> bool:
	var own := ground.piece
	ground.under(to)
	var there := ground.piece
	var closed := ground.word >= 0 and ground.word & 0x40
	ground.under(from)
	if not closed:
		return false
	var w := ground.nearest_wall(own, from, to)
	if not w and there != own:
		own = there
		w = ground.nearest_wall(own, from, to)
	if not w or not _square(w, to - from):
		return false
	var along := Vector3(w[2] - w[0], 0, w[3] - w[1]).normalized() * 55
	for side: Vector3 in [along, -along]:
		var x := ground.nearest_wall(own, to - side, to)
		if x and _square(x, side):
			return false
	return true


## Is this wall (x z x z) met at 50 to 130 degrees by somebody who goes this way?
static func _square(w: PackedFloat32Array, way: Vector3) -> bool:
	var off := absf(wrapf(atan2(w[2] - w[0], w[3] - w[1]) - atan2(way.x, way.z), -PI, PI))
	return off > deg_to_rad(50) and off < deg_to_rad(130)


## Jack's step beside people in his way, asked for twice in a round: before the walls and, with ask, after them, when he may no longer be pushed.
func leader_aside(from: Vector3, to: Vector3, ask: bool) -> Vector3:
	var made := bodies.step(1, from, to, leader.heading, not ask, _others(1))
	if made[2]:
		wild.touched[made[2]] = true
	return made[0]


## The same after a step that was made without asking: for checks that put Jack somewhere themselves.
func stop_leader(from: Vector3) -> void:
	var made := bodies.step(1, from, leader.at, leader.heading, true, _others(1))
	leader.at = made[0]
	if made[2]:
		wild.touched[made[2]] = true


## Does anybody talk to the leader?
func talking() -> bool:
	return _visitor_message and message.up or scripts.running(13, 0) != null


## Does anybody, a person, a creature or a thing, answer the leader because he was spoken to or kicked? So long the player does not have him, not even his kick or a door;
## the round after the script has ended he does. A script that was over inside its start never held him (People_Update, Jack_Update).
func holds_leader() -> bool:
	return talking() or scripts.running(12, 0) != null


## The nearest one he can talk to, or null: near enough, and in front of him (Talk_Find). People, creatures and things alike, copies too, but only who has a script
## for it just now; whose nature says no is passed over. Who only may not be spoken to for the moment is found all the same: then nobody else answers for him.
func whom_to_talk_to() -> One:
	var best: One = null
	var near_by := INF
	for one: One in ones.values():
		if not one.actor or not one.actor.shown or one.id == 1:
			continue
		var t: Array = one.actor.talk_from if one.actor.talk_from else bodies.of(one.id).get("talk", [300, -120, 120, 0, 0])
		var spot := one.actor.at + Vector3(t[3], 0, t[4]).rotated(Vector3.UP, one.actor.heading)
		var d := Vector2(leader.at.x - spot.x, leader.at.z - spot.z).length()
		var high := leader.at.y - one.actor.at.y
		if d > t[0] or d >= near_by or high < t[1] or high > t[2]:
			continue
		var to := one.actor.at - leader.at
		var limit := 45.0 if Vector2(to.x, to.z).length() < 150 else 35.0
		if absf(wrapf(atan2(to.x, to.z) - leader.heading, -PI, PI)) > deg_to_rad(limit):
			continue
		if not _visitors.has(one.id) and (one.id & 0xffff <= PEOPLE and temper(ones.get(one.id & 0xffff, one)) == 3 or not words_of(13, 0, one.id)):
			continue
		near_by = d
		best = one
	return best


const PEOPLE := 304                # numbers 1 to 304 are people with a day of their own; above are creatures, guards, signs and things

## The button for talking: starts the answer of the nearest one. false = nobody there, he may not be spoken to, or one just ended (Talk_Find). Only a person stops
## and turns for it (Person_React); for all others, copies of people among them, the script does everything.
func talk() -> bool:
	if _rest_from_talk or holds_leader():
		return false
	var one := whom_to_talk_to()
	if one and _visitors.has(one.id):
		return _visit(_visitors[one.id])
	if not one or one.id & 0xffff >= PortWild.LAST_WHO_ANSWERS or one.id <= PEOPLE and one.actor.marks or not scripts.start(13, 0, one.id):
		return false
	if one.id <= PEOPLE:
		_answers(one)
	return true


## Kicked: like talking, only with another script; and he plays the movement for it, if he has one and no order keeps him (Person_React). Who is marked for no talk or
## no kick is hit all the same, but does not answer.
func kicked(one: One) -> bool:
	if temper(one) == 3 or one.talk or one.actor.marks & 24:
		return false
	var r := scripts.start(12, 0, one.id)
	if not r or not r.pc:                                # none, or over at once: that is no answer, and somebody else may be hit
		return false
	var a := one.actor
	if not a.order and a.moves.now and a.moves.has(PortGait.IS_KICKED):
		a.usual_now(7, 0.0, 1.0)
	_answers(one, true)
	return true


## How he takes a word or a kick just now: his manner, but not at all when he is late (Person_React).
func temper(one: One) -> int:
	return 3 if one.hurries else one.calm


## He stops and turns to Jack if he is a calm one; of the others some at least look (Person_Update, step 10). by_kick: his movement for that has begun already.
func _answers(one: One, by_kick := false) -> void:
	one.talk = 1
	one.answers = temper(one)
	var a := one.actor
	if one.answers == 0:
		one.walked = _gait_of(a)
		_pause(one, true)
		one.was_held = a.held
		if by_kick:
			a.held = a.on_way() or a is PortBeast
		else:
			a.hold(1)
		if not a.held:                                   # nothing moves him but perhaps the way in his movement: that is cut off (Person_Update)
			a.takes_way = false
			a.takes_turn = false
		if one.walked and not by_kick:
			a.usual(11 if one.walked == 12 else 8 if a.moves.has(PortGait.LISTEN) else 1, 1.0, true, false, false)
		one.turned = a.heading
		a.turn_to(atan2(leader.at.x - a.at.x, leader.at.z - a.at.z), 15)
	if one.answers < 2 and a.face:
		var he := leader as PortActor
		a.face.look((func() -> Vector3: return he.head_at()) if he else (func() -> Vector3: return leader.at), true, 20)


## The usual movement he goes on with after a talk, by the scripts' number: that of the next point of his way, walking when he goes without points, or standing.
## 0 = an order keeps him in a movement, and he stays in it.
func _gait_of(a: PortActor) -> int:
	if a.to >= 0:
		var k: int = a.route[a.to][3]
		return k if k or a.to != a.route.size() - 1 or not a.to else a.route[a.to - 1][3]
	if a.order:
		return 0
	return 3 if a._mode == PortJack.WALK and (a._rest or a._drift or a.pull) else 11 if a._group == PortGait.FLIES else 1


## The talk is over: he turns back and looks ahead again, and for 48 rounds nobody can be talked to or kicked (Person_Update, steps 20 to 22).
func _end_talk(one: One) -> void:
	message.close()
	_rest_from_talk = 48
	rest_from_kick = 48
	one.goes_on = 0
	one.talk = 2 if one.answers == 0 else 3 if one.answers == 1 else 0
	if one.answers == 0:
		one.actor.turn_to(one.turned, 15)
	if one.answers < 2 and one.actor.face:
		one.actor.face.straight()


## A round of somebody who is spoken to, turns back, or goes on: steps 20 to 26 of Person_Update. The talk is broken off when he is hidden or may no longer be spoken to.
func _step_talk(one: One) -> void:
	match one.talk:
		1:
			if one.actor.marks & 24:
				for kind in [13, 12]:
					var r := scripts.running(kind, 0, one.id)
					if r:
						scripts.stop(r)
			if not scripts.running(13, 0, one.id) and not scripts.running(12, 0, one.id):
				_end_talk(one)
		2:
			one.goes_on += 1
			if one.actor._swing:
				return
			_pause(one, false)
			if one.was_held:
				one.actor.held = true
				one.walked = mini(one.walked, 1)
			else:
				one.actor.hold(0)
			if one.walked:
				one.actor.usual_now(one.walked, 10, 1.0)
			one.talk = 3
		3:
			one.goes_on += 1
			if one.goes_on > 10:
				one.talk = 0


## The script of this part of his day waits while somebody talks to him, or goes on; other scripts of his run on (Person_Update, steps 10 and 25 (hex)).
func _pause(one: One, wait: bool) -> void:
	var r := scripts.running(2, one.piece, one.id) if one.piece > 0 else null
	if not r and one.piece > 0:
		r = scripts.running(4, one.piece, one.id)
	if r:
		r.paused = wait


## His time against the clock (Person_KeepTime). He has a clock of his own; on a way it goes by how much of it is behind him. The next part of the day begins when
## this one is over; who is late walks up to half as fast again and from 15 minutes on answers nobody, who is early walks slower.
func _keep_time(one: One) -> void:
	var now := state.second()
	if not one.plan:
		return
	if one.noted < 0:                                    # a plan he has just been given
		_catch_up(one)
		_come(one)
		return
	var since := now - one.noted
	one.noted = now
	if not one.actor or one.made:
		if _time_elsewhere(one, now, since):
			_next_elsewhere(one)
			if one.actor and one.sent and one.room != room:
				_leave(one, true)
			if one.sent or not one.actor:
				_come(one)
		return
	if one.talk == 1:                                    # the clock stands meanwhile, and so does his; while he turns back it runs again
		return
	one.clock += since
	var a := one.actor
	var runs := scripts.running(one.kind, one.piece, one.id) != null
	var due := one.ends >= 0 and one.ends <= now
	if runs and one.change == OVER:
		one.change = 0
	if one.ends >= 0 and (not runs and (due or not one.exact) or due and one.breaks):
		if runs:
			scripts.stop_all_of(one.id)
		else:
			one.change = OVER
		_next_part(one)
		if one.room != room:
			_leave(one, true)
		else:                                            # in the same room he stays as he is: other clothes and movements are only noted, for when his figure is made next (Cmdc4_MotionPacks, Person_KeepTime)
			a.hurry = 1.0
			_begin_script(one)
		return
	if not runs:                                         # nothing drives him; this part is behind him, also when the next one waits for its hour
		if one.ends >= 0:
			one.clock = one.ends
		one.hurries = false
		a.hurry = 1.0
		return
	if a.to >= 0 and a.to != one.passed:                 # another point of his way is behind him
		_note_way(one)
		a.unstick_end()                                      # what was left to the last point says nothing about this one
	one.passed = a.to
	var late := now - one.clock
	a.hurry = 1.0
	if not due and absi(late) <= MINUTE or one.breaks or one.ends < 0:
		one.hurries = false
		return
	a.hurry = 1 + 0.5 * minf(late / QUARTER, 1) if late > 0 else 1 + 0.2 * maxf(late / QUARTER, -1)
	if late >= QUARTER:
		one.hurries = true
	elif late < 0 or late < QUARTER / 2:
		one.hurries = false
	if late > 0 and one.exact:                           # with a part that ends on the dot any lateness counts
		one.hurries = true

const QUARTER := 15.0 * MINUTE     # of the game's clock


## His own clock by how much of his way is behind him, at least a hundredth of it (Person_KeepTime, Person_EnterLeave). Only for ways, scripts of kind 4.
func _note_way(one: One) -> void:
	if one.kind != 4 or one.ends <= one.begins:
		return
	var a := one.actor
	var gone := maxf(a.percent(), 1)
	if not a.route:
		return
	gone = one.stretch[0] + gone / 100 * (one.stretch[1] - one.stretch[0])
	one.clock = one.begins + int(gone / 100 * (one.ends - one.begins))
	one.hurries = one.hurries and one.exact


const OUT := 1                     # values of One.change
const FIRST_WALK := 2
const OVER := 3

## Jack leaves the room he is in: how far he has come. Whoever is on the last piece of his way, the one that leads out of the room, counts as arrived (Person_EnterLeave):
## his next part begins at once, whatever the hour.
func _note_leaving(one: One) -> void:
	if one.change != OVER:
		one.change = 0
	if not one.actor or not one.plan or one.kind != 4 or one.ends < 0 or not scripts.running(one.kind, one.piece, one.id):
		return
	var a := one.actor
	_note_way(one)
	if a.to >= 0 and a.to < a.route.size() and a.route[a.to][4] == 2:
		one.change = OUT


## Somebody who is elsewhere: only his clock runs, half as fast again when he is 15 minutes behind and half as fast when he is as much ahead, until less than a minute
## is left (Person_KeepTime, step 0). true = this part of his day is over. now: time of the day, since: how much of it has passed since the last round.
func _time_elsewhere(one: One, now: int, since: int) -> bool:
	one.clock += since
	if one.ends < 0:
		return false
	if one.change == OUT:
		return true
	var due := now >= one.ends
	if one.clock >= one.ends:
		one.clock = one.ends
		return due or not one.exact
	if due:
		if one.breaks or one.exact:
			one.clock = one.ends
			return true
		one.lag = 1
	else:
		var late := now - one.clock
		if late > QUARTER:
			one.lag = 1
		elif late < -QUARTER:
			one.lag = 2
		elif absi(late) <= MINUTE:
			one.lag = 0
	if one.lag and since > 0:
		one.clock += since / 2 if one.lag == 1 else -since / 2
	if one.change == OVER:
		one.change = FIRST_WALK if one.room == room else 0
		one.clock = maxi(one.clock, _hundredth(one))
	return false


## The clock of somebody who has a hundredth of this part of his day behind him.
static func _hundredth(one: One) -> int:
	return one.begins + (one.ends - one.begins) / 100


## The part of the day that follows for somebody who is elsewhere. Who was on his way out as Jack left has a hundredth of it behind him already, so he is not at the door
## any more when Jack comes after him (Plan_NextPart, bit 3 of +333).
func _next_elsewhere(one: One) -> void:
	var out := one.change == OUT
	_next_part(one)
	if out:
		one.change = FIRST_WALK if one.room == room else 0
		if one.ends >= 0:
			one.clock = _hundredth(one)


## Percent of this part of his day that is over by his own clock, in hundredths; what is left is cut, so it rounds up. 0 for a part without an end (Plan_Percent).
static func part_done(one: One) -> float:
	if one.ends < 0:
		return 0.0
	if one.ends <= one.clock:
		return 100.0
	return clampi(10000 - (one.ends - one.clock) * 10000 / maxi(one.ends - one.begins, 1), 0, 10000) / 100.0


## Percent of the stretch between two marks of his script that is over: where his way in this room begins (Cmd2a_Walk).
static func stretch_done(one: One) -> float:
	var long: float = one.stretch[1] - one.stretch[0]
	return 100 * (part_done(one) - one.stretch[0]) / long if long > 0 else 0.0


## His script has passed a mark: his own clock is set to that share of this part of his day, 10000 = all of it, and the stretch behind the mark begins (Plan_SetPercent).
func has_done(who: int, share: int) -> void:
	var one: One = ones.get(who & 0xffff)
	if not one or one.ends <= one.begins:                # a part without an end has no share
		return
	one.clock = one.begins + share * (one.ends - one.begins) / 10000
	_set_stretch(one, share / 100.0)


## The stretch of his script that this share of his part of the day lies in: from the last mark not above it to the next one, in percent (Plan_SetPart).
func _set_stretch(one: One, share: float) -> void:
	one.stretch = [0.0, 100.0]
	one.passed = -1
	var r := scripts.running(one.kind, one.piece, one.id)
	if not r:
		return
	for l in r.labels():
		var word := int(r.words[l]) if l < r.words.size() else 0
		if word >> 28 & 7 == 2:
			var mark := (word >> 8 & 0xfffff) / 100.0
			if share < mark:
				one.stretch[1] = mark
				return
			one.stretch[0] = mark


## The camera has cut: nobody is still on his way from where he was before. A script puts people elsewhere and moves the camera in the same round, and the game's next picture shows both (Script_Run comes before the actors and the camera).
func all_there() -> void:
	for one: One in [led] + ones.values():
		if one and one.actor:
			one.actor._was = one.actor._is


## Puts all figures between the last two rounds, u from 0 to 1, and colours them. Who does not take part or has faded away is hidden.
func show_between(u: float) -> void:
	for one: One in here():
		if one.actor:
			one.actor.show_between(u)
			if one.actor.figure:
				one.actor.dye(one.actor.figure)
				if not on_stage(one.id) or one.actor.clear * one.actor.seen < 0.01:
					one.actor.figure.visible = false
			_show_worn(one, u)
	_show_worn(led, u)


## Who hangs on whom, looked up once a round: the live pictures ask for it in every picture, and only a round changes it.
func _hanging() -> Dictionary:
	if _hangs_since != Engine.get_physics_frames():
		_hangs_since = Engine.get_physics_frames()
		_hangs = {}
		for one: One in here():
			if one.actor and one.actor.hung_on:
				_hangs.get_or_add(one.actor.hung_on, []).append(one)
	return _hangs


## What somebody holds, null = nothing, and everybody who hangs on him or on what hangs on him.
func carried_by(who: int) -> Array:
	var all: Array = []
	var on := [who]
	while on:
		for one: One in _hanging().get(on.pop_back(), []):
			if one.actor and one.actor not in all and one.id != who:
				all.append(one.actor)
				on.append(one.id)
	var one := _one(who)
	return [one.arms if one else null, all]


## What he holds, as he stands between the last two rounds.
func _show_worn(one: One, u: float) -> void:
	if one.arms:
		one.arms.show_with(one.actor, u)
		if not on_stage(one.id):
			one.arms.visible = false


# ---- what the scripts ask and order

## The words of a script. kind: 1 scene, 2 stays, 3 room, 4 walks, 11 night, 12 kicked, 13 talked to; those of people depend on their plan. [] = there is none.
func words_of(kind: int, number: int, who: int) -> Array:
	if kind == 3:
		return _of_room.get(str(number), [])
	if kind == 11:
		return days.words_of(number)
	if kind == 1:
		if state.flags[PortState.FIGHT_ON]:              # the start script means the scene of the fight, which has scripts of its own (PortFightScene); the story's file is given back
			return []
		return _of_scene.get(str(number), {}).get("", [])
	if not kind in [2, 4, 12, 13]:
		return []
	var lives := wild.words_of(who, kind, number)
	if lives:
		return lives
	var one: One = ones.get(PortSave.person(who))
	return _file_of(who).get(str(one.number if one else 1), {}).get(str(kind), {}).get(str(number), [])


## The file of a person with the scripts and texts of each of his plans, read when it is first asked for; {} = has none. A copy (123#1) has the file of its person.
func _file_of(who: int) -> Dictionary:
	var n := PortSave.person(who)
	if not _own.has(n):
		var path := data.path_join("scripts/people/%d.json" % n)
		_own[n] = PortPageNames.put(data, "scripts/people/%d.json" % n, PortKnown.take(path)) if Mods.content.exists(path) else {}
	return _own[n]


## Figures, pull and menus of all kinds ask these people from now on: when a room opens, and again when a saved game that was to take their place could not be opened.
func is_the_game() -> void:
	PortActor.walker = _walker
	PortPull.view = func() -> Array: return sight.view
	PortPage.speak_by(sound)


## The figure of somebody, null = not in this room.
func _walker(who: int) -> PortJack:
	if who == 1:
		return leader
	var one: One = ones.get(who)
	return one.actor if one else null


## Number of the figure of a thing somebody wears, for scripts: which 0 = weapon, 1, 2 = the others (Script_ResolveActor, 26de to 26e0 hex). Only films have them as figures (film.gd); here the word stays as it is, so nobody is meant.
func worn_figure(_who: int, which: int) -> int:
	return 0x26de + which


## Is he here and seen? fad (hex) is the flash of a kick.
func has_model(who: int) -> bool:
	if who & 0xffff == 0xfad:                              # the flash of a kick
		return flash > 0
	var one: One = ones.get(who)
	return one.actor.shown if one and one.actor else who == 1


## Is there a figure of him, seen or hidden?
func has_figure(who: int) -> bool:
	return has_model(who) or _walker(who) != null


## Whose plan and room count for a number. A copy of one of the 304 people has no plan of its own: 123#1, whom the door scripts of homes speak of, is where 123 is (Cond_DayPlan, Cond_Room, ActorValue_Room).
## Creatures and things have neither; their scripts ask which room is loaded instead.
func _planned(who: int) -> One:
	return ones.get(PortSave.person(who))


## The room somebody is in by his plan, or NOWHERE.
func room_of(who: int) -> int:
	var one := _planned(who)
	return room if who == 1 else one.room if one else NOWHERE


## A fighter is identified by person and copy. Departed actors stay in the port's history.
func _fighter_of(who: int) -> PortFighter:
	var entry := _battle_entry(who)
	return entry.actor as PortFighter if entry else null


func _battle_entry(who: int) -> PortFight.Fighter:
	if is_instance_valid(current_fight):
		for f in current_fight.fighters:
			if f.id == (who & 0xffff) and f.copy == (who >> 16 & 255):
				var a := f.actor as PortFighter
				if is_instance_valid(a) and not a.gone:
					return f
	return null


## Cond_Group (002c9500) checks the person number except for active fighters.
func in_group(who: int, which: int) -> bool:
	var id := who & 0xffff
	match which:
		0: return id == state.leads
		1: return (id == 0 and state.party.size() < 5) or state.party.any(func(x: Array) -> bool: return x[0] == id)
		2: return id > 0 and id < PortRecords.PEOPLE
		3: return id > 1000 and id < 1177
		4: return id > 2000 and id < 2251
		5: return id > 3000 and id < 3187
		6: return id > 4000 and id < 4300
		7: return _fighter_of(who) != null
	return false


## What scripts can ask of somebody (ActorValue_*): some are worked out here, HP, money and their like stand in the records, all others in his book, 0 if never set.
func value(who: int, which: int) -> int:
	if which in [0x0a, 0x0b, 0x46, 0x47]:
		var a := _fighter_of(who)
		if not a:
			return 0
		match which:
			0x0a: return a.counted[1]
			0x0b: return a.counted[0]
			0x46: return int(a.orders.at_hand()[0]) if a.orders and a.orders.at_hand() else 0
		return a.link.number if a.link and a.link.taken_in else 0
	# ActorValue queries use the same active roster in field, scene and film scripts.
	if which == 0x3e:
		var entry := _battle_entry(who)
		return entry.variant if entry else 0
	if which in [0, 1, 0xc, 0x3f] and is_instance_valid(current_fight):
		var body := _fighter_of(who)
		if not body:
			return 0
		match which:
			0: return int(body.values.record.hp)
			1: return body.values.most_hp()
			0xc: return body.effects.ailment
			0x3f: return body.volty.now()
	if which == 0x42:  # ActorValue_FirstItem reads the first slot even after its count reaches zero.
		var owner := _fighter_of(who)
		if not owner:
			return 0
		return owner.stolen[0] if owner.stolen else owner.last_stolen
	var one := _one(who)
	match which:
		0x18:
			var a := one.actor if one else null
			var m := _walker(who)
			return (1 if m and m.in_air() else 0) | (0x40 if a and a.on_way() else 0) | (a.marks if a else 0) | (2 if a and a.turning() else 0) | (4 if who == 1 and foot else 0) | (0x80 if a is PortBeast and (a as PortBeast).moved else 0)
		0x0e: return ground_piece(who)
		0x3c: return int(wild.touched.has(who) and not wild.calm)
		0x45: return int(one.actor.moves.time) if one and one.actor else 0
		0x19: return room_of(who)
		0x1a: return who
		0x1f, 0x34:
			var w := _walker(who)
			return w.moves.now % PortMoves.SET if w and w.moves else 0
		0x20:
			var m := _walker(who)
			return m.moves.kind_of_set() if m and m.moves else 0
		0x21: return int(part_done(one)) if one else 0
		0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a: return ground_value(who, which - 0x24)
		0x23: return int(who >= 0 and who < PortRecords.PEOPLE and _book.get(who, {}).get(which, 0) != 0)
		0x2b: return PortPersonValues.carried(state, data, who & 0xffff)
		0x33, 0x36, 0x39:
			if not is_instance_valid(current_fight):
				return int(which == 0x36)
			var fighter := _fighter_of(who)
			if not fighter:
				return 0
			if which == 0x33:
				return int(fighter.spell.need)
			if which == 0x36:
				return fighter.spell.level
			var item := current_fight.thing
			return item.number if item and item.by == fighter and not item.finished else 0
		0x38:
			var person := who & 0xffff
			return int(_book.get(person, {}).get(which, PortPersonValues.woman(data, person))) if person < PortRecords.PEOPLE else 0      # a script may have written another one (ActorValue_IsWoman)
		0x3d: return int(one.actor.percent()) if one and one.actor else 0
		0x40: return PortPersonValues.clothes(one)
		0x41: return int(not cast.is_empty() and not cast.has(who))      # a scene has a list of who is on stage, and he is not on it (ActorValue_NotListed)
	if which in PortRecords.NUMBERS:
		return PortRecords.value(state, data, who & 0xffff, which)
	return _book.get(who & 0xffff, {}).get(which, 0)


## What scripts ask of a thing (ItemValue_*): its kind, the sort of a weapon, or only its number. Nothing else is asked.
func thing_value(n: int, which: int) -> int:
	match which:
		0: return int(PortBag.thing(data, n).get("kind", 0))
		1: return int(PortBag.thing(data, n).get("word", 0)) >> 3 & 1
		2:                                             # ItemValue_CanUseNow selects the field or battle bit
			var shift := 2 if state.flags[PortState.FIGHT_ON] else 1
			return int(PortBag.thing(data, n).get("bits", 0)) >> shift & 1
		3: return int(PortBag.thing(data, n).get("bits", 0)) >> 7 & 1
		4: return int(PortBag.important(data, n))
		5:
			var t := PortBag.thing(data, n)
			return int(t["weapon"]["sort"]) if t.get("kind", 0) == 1 else -1
		6: return n
	return 0


## Sets such a value, with what the original does beside it for some of them.
func set_value(who: int, which: int, x: int) -> void:
	if which in [0x0a, 0x0b]:
		var a := _fighter_of(who)
		if a:
			a.counted[1 if which == 0x0a else 0] = x
		return
	if which in [0x46, 0x47]:
		return
	if which == 0x44:                                    # only noted, and only what is more; a second amount for the same person is lost until the first is given out (ActorValue_Experience, Level_Queue)
		var more := x - value(who, which)
		if more > 0 and not _learns.has(who & 0xffff):
			_learns[who & 0xffff] = more
		return
	if which in [0, 1, 0x3f] and is_instance_valid(current_fight):
		var body := _fighter_of(who)
		if body:
			# Fighter_SetHp ignores zero requests and fighters already at zero HP.
			if which == 0 and x != 0 and int(body.values.record.hp) != 0:
				body.values.record.hp = clampi(x, 0, body.values.most_hp())
			elif which == 0x3f:
				body.volty.set_to(x)
		return
	if which in [0x33, 0x36, 0x39, 0x3e, 0x42, JUST_LOADED]:
		return
	if which in [0x0f, 0x10, 0x11, 0x12, 0x13, 0x1d, 0x1e, 0x23, 0x38] and (who & 0xffff) >= PortRecords.PEOPLE:
		return
	if which == 0x23:
		if who >> 16:
			return
		x = int(x != 0)
	if which == 0x38:                                    # one bit
		x &= 1
	if which in PortRecords.NUMBERS:
		PortRecords.set_value(state, data, who & 0xffff, which, x)
		return
	var book: Dictionary = _book.get_or_add(who & 0xffff, {})
	match which:
		0x0f, 0x10:                                      # talks and kicks: the first one counts for two (ActorValue_SpokenTo)
			if x and not book.get(which, 0):
				x += 1
			x = 255 if x > 255 else x & 255
		0x11:                                            # another part of the day: not 0, there was one (ActorValue_DoingNow)
			if x != book.get(which, 0) and book.get(0x23, 0):
				for k: int in [0x0f, 0x10]:
					if book.get(k, 0) and not book.get(JUST_LOADED, 0):
						book[k] = 1
				book.erase(JUST_LOADED)
			x = mini(x, 255) & 255                     # ActorValue_DoingNow compares before storing a byte
		0x12, 0x1d, 0x1e: x = mini(x, 255) & 255     # personal story, script bits and duel result
		0x13: x = clampi(x, 0, 99999999)
	book[which] = x


## Gives out the experience that scripts have noted (Levels_Update). The original first loads its tables, a few rounds; here it is the next round.
func _give_experience() -> void:
	for who: int in _learns:
		PortRecords.give(state, data, who, _learns[who])
	_learns.clear()


## Condition 6: somebody within so many cm of somebody else or of a numbered place, with or without the height (Cond_Near).
func near(a: int, b: int, r: PortScripts.Run) -> bool:
	var one := _walker(scripts.actor(a & 0xffffff, r))
	if not one:
		return false
	var to := Vector3.ZERO
	var of := (a >> 24 & 255) | (b & 0xffff) << 8       # it lies across the two words
	if b >> 30 & 1:
		var spot := _known_spot(of & 0xffff, r)
		if not spot:                                     # no such place here: nobody is near it (Cond_Near 002c9830)
			return false
		to = spot[0]
	else:
		var other := _walker(scripts.actor(of & 0xffffff, r))
		if not other:
			return false
		to = other.at
	var d := one.at - to
	if b >> 31 & 1:
		d.y = 0
	# Cond_Near compares squares. Taking a square root can round a near miss down.
	var radius := b >> 16 & 0x3fff
	return d.length_squared() <= PortHarm.single(radius * radius)


## Command d5 outside of fights. Two effects are asked for there: the two names of one person (worn_deeds.gd), and 9013 (hex), which heals every ailment, but not somebody who is down. (Cmdd5_Effect, Effect_Start)
func _effect(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> void:
	if a.size() > 1 and not bits & 3 and PortWornDeeds.ordered(self, int(a[0]), int(a[1]), r.who):
		return
	if days.fighting or bits & 0x80 or int(a[0]) & 0xffff != CURE:
		lack("effect %x" % int(a[0]))
		return
	var k := 1 + (bits & 1)
	var whom := scripts.actor(int(a[k]) if bits & 2 and a.size() > k else 0, r) & 0xffff
	if whom <= 0 or whom > 304:
		return
	var record := PortRecords.of(state, data, whom)
	if record and int(record.get("ailment", 0)) != PortUse.DOWN:
		record["ailment"] = 0
		PortBonus.renew(state, data, whom)


## Number of his plan for this day, 0 = none.
func plan_of(who: int) -> int:
	var one := _planned(who)
	return one.number if one else 0


## The numbers of all who stand in the room as figures, the leader first.
func bodies_here() -> Array:
	var out := [1] if leader and (not leader is PortActor or (leader as PortActor).shown) else []
	for one: One in ones.values():
		if one.actor and one.actor.shown:
			out.append(one.id)
	return out


## Ground (3 numbers), events (3), camera area under somebody.
func ground_value(who: int, which: int) -> int:
	var w := _walker(who)
	if not w or not ground:
		return 0
	ground.under(w.at)
	if which == 6:
		return ground.camera
	return (ground.word if which < 3 else ground.event) >> 8 * (which % 3) & 255 if ground.word >= 0 else 0


## Number of the piece of floor somebody stands on, 0 = none. Lifts and doors with a floor of their own ask for it (ActorValue_GroundPiece).
func ground_piece(who: int) -> int:
	var w := _walker(who)
	if not w or not ground:
		return 0
	ground.under(w.at)
	return ground.pieces[ground.piece].number if ground.piece >= 0 else 0


## Is something of him still going on? 1 movement, 2 route, 4 and 8 turning, 10h how solid he is, 20h his colour, 40h his size changing, 100h gliding.
func busy(who: int, what: int) -> bool:
	var one := _one(who)
	if not one or not one.actor:
		return false
	var a := one.actor
	return what & 1 and a.has_motion() or what & 2 and a.on_way() or what & 12 and a.turning() or what & 0x70 and a.paint and (what & 0x10 and a.paint.running(PortPaint.OPACITY) or what & 0x20 and a.paint.running(PortPaint.COLOUR) or what & 0x40 and a.paint.running(PortPaint.SIZE)) or what & 0x100 and a.moves.time < 0


## A line of somebody with behaviour of their own, [] = not theirs.
func _said(who: int, line: int) -> Array:
	return wild.text_of(who, line)


## Commands 44 and c1 share the room switch and its blocking wait.
func _switch_room(bits: int, r: PortScripts.Run) -> void:
	leaving = true
	loose_go = bits & 2 != 0
	start_bits = bits >> 4
	if bits & 4:
		fade(1, 60)
	r.add_wait([9, 0, 0, true])


## A command that begins with somebody: [who, the words behind].
func _whom(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> Array:
	return [scripts.actor(int(a[0]), r), a.slice(1)] if bits & 1 and a else [r.who, a]


## Notes what a script asked for in vain; the sweep of the scenes lists it, and a check that has given a dictionary is told by which command.
func lack(what: String) -> void:
	lacks[what] = lacks.get(what, 0) + 1
	if ignored != null and _doing:
		var r: PortScripts.Run = _doing[2]
		var key := "%02x/%02x scene %d script %d.%d word %d: %s" % [_doing[0], _doing[1], scene, r.kind, r.number, r.pc, what]
		ignored[key] = ignored.get(key, 0) + 1


## Carries out a command for a check: whatever comes of nothing is noted with it.
func command_noted(op: int, bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	_doing = [op, bits, r]
	if op in OF_SOMEBODY and not _one(_whom(bits, a, r)[0]):
		lack("nobody there")
	var done := command(op, bits, a, r)
	if not done:
		lack("unknown")
	_doing = []
	return done


## A further set of movements; the scripts name it by part of the file and piece of it.
func _more_moves(one: One, place: int, name_of: String) -> void:
	if not one.actor.moves.add(data, place, name_of):
		lack("set " + name_of)


## false = not moved over yet.
func command(op: int, bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	if op in QUIET:
		lack("passed over %02x" % op)
		if op == 0xc3 and ones.has(r.who):
			ones[r.who].calm = bits >> 6
			if bits >> 2 & 3:
				ones[r.who].breaks = bits >> 2 & 3 == 2
		return true
	var x := _whom(bits, a, r)
	var one := _one(x[0])
	var w: PackedInt64Array = x[1]
	match op:
		0x3b:                                              # Cmd3b_HairDamping: for so many sixtieths his hair and cloth nearly only follow the motion
			if one and one.actor and one.actor.moves.hair and w:
				one.actor.moves.hair.damp = PortScripts.real(int(w[0]))
			return true
		0x06:
			if scene != int(a[0]) & 0x7fff:
				scene = int(a[0]) & 0x7fff
				scripts.file_changes()
				var path := data.path_join("scripts/scenes/%d.json" % scene)
				_of_scene = PortPageNames.put(data, "scripts/scenes/%d.json" % scene, PortKnown.take(path)) if Mods.content.exists(path) else {}
			return true
		0x5a, 0x60, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, 0x68, 0x69, 0x6a, 0x7c, 0x7d:
			return show.command(op, bits, a)
		0x8b:
			match bits >> 6:
				0: busts.hide_of(x[0])
				1: busts.show_of(x[0], bits >> 1 & 1, bits >> 4 & 3, _walker, 1.0)      # scripts run before the pictures of a round (World_Update)
				2: busts.leave_of(x[0], PortScripts.real(int(w[0])) if bits & 4 and w else PortBusts.GOES)
			return true
		0x13:                                             # the second clock is not there
			if bits & 3 < 2 and bits >> 6 in [1, 2]:
				state.clock_stands = bits >> 6 == 1
				clock_stopper = r
			return true
		0x82:
			PortPad.still()
			scripts.shakes = 0
			return true
		0x83:                                             # so many rounds, small motor, strength of the large one
			scripts.shakes = int(a[0]) >> 16 & 0xffff    # also without a controller
			PortPad.shake(scripts.shakes, int(a[0]) & 255, int(a[0]) >> 8 & 1 == 1)
			return true
		0x1b when int(a[0]) & 0xffff == 5:                # the name of the place
			if int(a[0]) >> 16 == 5:
				state.vars[18] = show.sign_state()
			else:
				show.sign_order(int(a[0]) >> 16, a, "%x" % room)
			return true
		0x1b:
			var window := int(a[0]) & 0xffff              # number of the window
			if _windows_go.has(window) and not PortLookGoes.running():
				_windows_go.erase(window)
				_windows[window] = -1
			match int(a[0]) >> 16:
				5:
					if window == 9 and not message.up and _windows.get(9, -1) == 0:
						_windows[9] = message.answer if message.answer else -1        # -1: left with circle
					if window == 1 and _jobs_shown and not message.up:
						_jobs_shown = false
						var taken := message.answer
						_windows[1] = 1 if taken > 0 and taken <= _jobs.size() else 2
						if _windows[1] == 1:
							state.vars[19] = _jobs[taken - 1]
					if window == 20 and _party_note and _windows.get(20, -1) == 0:
						_party_note_read()
					if window == 23 and pressed & 0x2000 and not plate:
						_windows[window] = 1
					if plate and window in [10, 23, 24] and _windows.get(window, -1) >= 0 and _plate_of == window:
						if plate.up:
							state.vars[18] = _windows[window]
							return true
						_plate_of = 0
						if window == 24:                     # one after the other, each with its note
							_give_next()
							state.vars[18] = _windows[window]
							return true
						_windows[window] = -1 if window == 10 else 1
					if plate and window == 2 and _windows.has(2) and _windows[2] >= 0:
						_windows[2] = plate.box
					state.vars[18] = _windows.get(window, -1)
					if window == 1 and _windows.get(1, -1) == 3:         # the sheet of the job he has: it would close by a button
						state.vars[18] = 1
						_windows[1] = -1
					if window == 12 and _windows.get(12, -1) > 0:        # told once, then the window is gone
						_windows[12] = -1
				6:
					if window == 1:
						_jobs = days.jobs()
						state.vars[18] = _jobs.size()
				1000 when window == 7:                   # which thing was handed over (Box_TakeChosen, FieldWindow_Tell1c)
					state.vars[18] = handed
				1001 when window == 7:                   # a second number of the window; what the scripts do with it leads nowhere (FieldWindow_Tell20)
					state.vars[18] = 0
				1:
					if window == 24:                         # "Obtained": opened, empty, not shown yet
						_windows[window] = 0
						_got = []
						_got_done = 0
					if window == 19:
						_windows[window] = 1
						saving.emit()
				7:
					if window == 9 and a.size() > 5 and int(a[1]) & 0xffff == 2:       # a question, or a note, with the scene's texts
						_windows[9] = 0
						_ask(_of_scene.get(str(r.number), {}).get("text", {}), int(a[1]) >> 16, int(a[4]), int(a[5]), _sides(a))
					elif window == 9 and a.size() > 5 and int(a[1]) & 0xffff == 1 and _own.has(r.who & 0xffff):       # with the texts of whose script it is
						_windows[9] = 0
						_ask(_own[r.who & 0xffff].get(str(plan_of(r.who)), {}).get("text", {}), int(a[1]) >> 16, int(a[4]), int(a[5]), _sides(a))
					elif window == 9 and a.size() > 5 and int(a[1]) & 0xffff == 3:       # with the texts of the room: floors of a lift, the way out of the lair (Question_SetContents)
						_windows[9] = 0
						_ask(_texts_of_room(), int(a[1]) >> 16, int(a[4]), int(a[5]), _sides(a))
					if window == 20 and a.size() > 1:        # somebody leaves the party or joins it, or all go
						_party_note = [scripts.actor(int(a[1]) & 0xffff, r) & 0xffff, int(a[1]) >> 16 & 1 == 1, int(a[1]) >> 17 & 1, int(a[1]) >> 18 & 1 == 1]
					if window == 18 and a.size() > 1:
						_windows[18] = 0
						_statue = int(a[1]) & 0xffff
					if window == 23 and a.size() > 1:        # the window of a new friend: a button closes it
						_windows[window] = 0
						sound.noise(0, NEW_FRIEND, PortPage.LOUD, 0)       # FriendNote_Build 00391560
						var called: String = names.get(str(file_of(scripts.actor(int(a[1]), r))), "Somebody")
						if plate:
							plate.friend(called)
							_plate_of = window
						else:
							hint = called + PortTell.word(data, 62, " added to Friend List")
					if window == 7 and a.size() > 1:
						var how := int(a[1])
						var k := 2
						var who := [r.who, r.who]
						for i in 2:
							if how >> i & 1 and k < a.size():
								who[i] = scripts.actor(int(a[k]), r)
								k += 1
						_box = [how >> 2 & 15, who[0], who[1], how >> 8 & 255]
						handed = -1
					if window == 10 and a.size() > 2:        # found, or given: it is put away at once
						_windows[window] = _found(int(a[1]) == 1, int(a[2]) if int(a[1]) == 1 else scripts.thing(int(a[2]), r))
					if window == 24 and a.size() > 1:
						_note_got(scripts.thing(int(a[1]) & 0xffff, r), int(a[1]) >> 16 & 0xffff)
				11:
					if window == 10:
						return true
					if window == 12:                         # without a page the reels are drawn all the same, he has paid
						_windows[12] = 0
						if not reels_page.is_valid() or not reels_page.call():
							_windows[12] = PortReels.begin(state, PortReels.is_lucky(state, data)).all_at_once(state)
						return true
					if window == 20:
						_windows[20] = 0
						_show_party_note()
						return true
					if window == 7:
						_windows[7] = 2
						boxing.emit(_box[0], _box[1], _box[2], _box[3])
						return true
					if window == 13:                         # 2 = the party is as before, also without anybody listening
						_windows[13] = 2
						companions_wanted.emit()
						return true
					if window == 18:
						_windows[18] = 1                             # left at once, if nobody shows the map or it sleeps
						if not state.flag(PortMap.NO_MAP):
							travelling.emit(_statue)
						return true
					if window == 17:
						_windows[17] = 1                             # left at once, if nobody shows it
						learning.emit()
						return true
					if window == 1:
						if job_page.is_valid() and job_page.call():
							return true
						_windows[1] = 3 if state.vars[19] else 0
						if not state.vars[19]:
							_show_jobs()
						return true
					if window == 24:
						_give_next()
						return true
					if window == 2 and plate:
						plate.money_box(value(state.leads, 0x06))
						_windows[2] = 0
						return true
					_windows[window] = 3 if window == 2 else 1           # money: 3 = it is up and has finished counting
				3 when window in [3, 4]: _windows[window] = 0
				12 when window in [7, 13, 17, 24] and PortLookGoes.running():
					_windows_go[window] = true           # it keeps its answer until then (Window_Update)
				2, 12:
					_windows[window] = -1
					_windows_go.erase(window)
					if window in [1, 7, 13, 17, 24]:
						PortLookGoes.drop()
					if plate and window == 2:
						plate.money_away()
					if plate and window == _plate_of:
						plate.clear_plate()
						_plate_of = 0
			return true
		0x89:
			var from_scene := bits >> 1 & 3 == 2 or bits >> 1 & 3 == 0 and r.kind == 1
			var of_room := bits >> 1 & 3 == 3
			var from_him: int = PortSave.person(x[0] if _file_of(x[0]) else r.who)      # whose texts: the copy of somebody says those of its person, but it is the copy that speaks (Script_OrderTexts)
			var said: Array = [] if not w else _texts_of_room().get(str(int(w[0]) & 0xffff), []) if of_room else _of_scene.get(str(r.number), {}).get("text", {}).get(str(int(w[0]) & 0xffff), []) if from_scene else _said(x[0], int(w[0]) & 0xffff) if _said(x[0], int(w[0]) & 0xffff) else _file_of(from_him).get(str(plan_of(x[0])), {}).get("text", {}).get(str(int(w[0]) & 0xffff), [])
			if not said:
				lack("line %d of %d" % [int(w[0]) & 0xffff, x[0]])
				missing = "%d of %d in plan %d (/%x)" % [int(w[0]) & 0xffff, x[0], plan_of(x[0]), bits]
			said = PortForge.asks(state, data, x[0], said)
			var from := "r%x" % room if of_room else "%d:%d" % [scene, r.number] if from_scene else "p%d:%d" % [from_him, wild.behaviour_of(x[0]) if _said(x[0], int(w[0]) & 0xffff) else plan_of(x[0])]
			busts.line(from, int(w[0]) & 0xffff)
			# whoever is named only lends the text: speaker 0 of a line is whose script this is, person and copy (Cmd89_Message)
			if message.start(int(w[0]) & 0xffff, said, func(n: int) -> String: return names.get(str(file_of(n)), ""), r.who, _text_marks.get(from, {}).get(str(int(w[0]) & 0xffff), []), _text_firm.get(from, {}).get(str(int(w[0]) & 0xffff), []), _text_answers.get(from, {}).get(str(int(w[0]) & 0xffff), {})):
				message.of_scene = r.number if from_scene else 0
				message.of_person = 0 if from_scene or of_room else from_him
				if bits & 0x40:
					_bars_to = 1
				_bars_go = bits & 0x80 != 0
			return true
		0x47:                                              # bits 4 and 5, shadows of a lamp, are only set for parts that are no lamps: nothing happens (Scene_FindLight)
			var kind := bits >> 6 & 3
			if kind == 1:
				show_part(_name(a), bits & 2 != 0, 0.0 if bits & 1 else 1.0)
			elif kind == 2:
				show_part(r.part, bits & 2 != 0, 0.0 if bits & 1 else 1.0)
			else:
				whole = not bits & 1
			return true
		0x20:
			if bits >> 6 == 2 or not w:                       # only orders files
				return true
			var who: int = x[0]
			if bits >> 6 == 1 or who >> 16 >= 200:            # one more of them
				var copy := 10 if who >> 16 >= 200 else who >> 16
				while ones.has(who & 0xffff | copy << 16) and ones[who & 0xffff | copy << 16].actor:
					copy += 1
				who = who & 0xffff | copy << 16
			elif not one and _wearer_of(who):                 # that sword is here already, in somebody's hand: no second one is made (Cmd20_ActorMake)
				return true
			if int(w[0]) & 1 or not one:
				one = _bring(who, int(w[1]) & 255 if int(w[0]) & 1 and w.size() > 1 else 255)
				if one and one.stripped and one.actor:
					one.stripped = false
					one.actor.shown = true
			state.vars[0x11] = who
			if not one or not one.actor:
				lack("figure %d" % (who & 0xffff))
				return true
			if int(w[0]) & 2 and w.size() > 1 + (int(w[0]) & 1):
				wild.behave(one, int(w[1 + (int(w[0]) & 1)]) & 0xffff)
			var k := 1 + (int(w[0]) & 1) + (int(w[0]) >> 1 & 1)
			for place in 8:
				if int(w[0]) >> 2 + place & 1 and k < w.size():
					_more_moves(one, place, "%d_%d_%d" % [file_of(one.id), int(w[k]) >> 10 & 63, int(w[k]) & 0x3ff])
					k += 1
			return true
		0xa0:                                             # an order to the script's own actor
			var own := _walker(r.who)
			if own:
				match bits & 63:
					4: own.pull = null
					8, 9:
						var mark := 8 if bits & 63 == 8 else 16
						own.marks = own.marks | mark if bits & 128 else own.marks & ~mark
			return true
		0x0a:
			if bits & 63 == 5:
				to_title = true
			elif bits & 63 in [2, 6] and days.fight and (changes_room() or days.night > 0 or days.fighting):
				state.flags[0] = 0                       # refused: the room changes, it is night, or a fight is under way already; the script goes on, no fight comes of it (Program_Begin)
			elif bits & 63 in [2, 6] and days.fight:
				days.fighting = true
				days.fight.plain = bits & 63 == 6        # six fights: no noise of the zoom, and the piece of the room is not kept (Fight_Enter, "without show")
				state.flags[0] = 1
				state.flags[0x63] = 1
			else:
				return false
			return true
		0x16:
			days.describe(a, r)
			return true
		0x17:
			days.against(x[0] & 0xffff, x[0] >> 16 & 255, w)      # person and copy apart, also for the script's own person (Script_ReadActor)
			return true
		0x18:
			days.party(scripts.actor(int(a[0]) & 0xffff, r) & 0xffff, bits & 3, bits & 0x80 != 0)
			return true
		0x19:
			state.vars[0x11] = days.things(PortSave.person(x[0]), bits, w, r)      # things belong to the person, whichever copy the script speaks of (Cmd19_Items)
			return true
		0x1a:
			days.wear(PortSave.person(x[0]), bits, int(w[0]), r)          # likewise (Cmd1a_Wear)
			if bits >> 6 and w:
				_switch_worn(x[0], scripts.thing(int(w[0]) & 0xffff, r), int(w[0]) >> 24 & 255, bits >> 6)
			return true
		0xc5:
			days.wake(int(a[0]), bits)
			r.add_wait([9, 1, 0, true])
			return true
		0xe0:
			if w:
				days.mark(x[0], int(w[0]) & 0xffff)
			return true
		0xe1:
			scripts.write(int(a[0]) & 0xffff, days.ask(int(a[0]) >> 16 & 0xffff, bits & 3), r)
			return true
		0xe2:
			days.put(int(a[0]) >> 16 & 0xffff, scripts.read(int(a[0]) & 0xffff, r))
			return true
		0x1c:
			if bits & 1:
				days.back = int(a[0]) & 0x3ff
			if bits & 2:
				_note_way_in(int(a[0]) >> 16, r)
			_note_place(a.slice(int(bits & 3 != 0)), bits)
			return true
		0x39:
			var who_all := []
			for k in mini(bits & 31, a.size()):
				who_all.append(scripts.actor(int(a[k]), r))
			if not who_all and bits & 0x80:
				_drop_cast()
			for n: int in who_all:
				if bits & 0x80:
					cast.erase(n)
				else:
					cast[n] = true
			if bits >> 5 & 3:                                # 1 at once, 2 they fade; it stays so
				_cast_fades = bits >> 5 & 3 == 2
			return true                                   # once the last is taken off, everybody is seen again (SceneCast_Apply)
		0x40:
			ordered = scripts.read(int(a[0]) & 0xffff, r) if bits & 0x80 else int(a[0]) & 0xffff
			return true
		0xd5:
			_effect(bits, a, r)
			return true
		0x42:
			start_bits = bits & 15
			if ordered >= 0 and ordered != room:             # not there yet: it comes now, before the scene goes on
				leaving = true
				r.add_wait([9, 0, 0, true])
				return true
			if bits & 1 and leader and not days.fighting:      # he is put in once more, by the way or at the place that is noted
				var spot := noted_place() if way_in == 0 else ground.entry(way_in)
				if spot:
					leader.enter(ground, spot[0], spot[1])
				if shot.on:                                  # the camera for walking follows him again (Room_Start)
					shot.leave(rails)
			if bits & 2:
				if set_up_waits:                               # by it the script opens the lids of emptied chests, some in its first part, which runs at once; it takes it off itself
					state.flags[0x63] = 1
					set_up_again = true
				set_up_waits = false
				if scripts.start(3, 0, 1):
					r.add_wait([7, 0, 3, true])
			return true
		0x43:                                            # the room is taken out of the picture until the next one comes (Cmd43_RoomDrop)
			if bits & 3 == 0:
				whole = false
				if air:                                      # nothing but black is left behind it (Room_TakeOut 002753b0)
					air.fade(Vector3.ZERO, 0, true)
			return true
		0x36:
			var o := _walker(x[0])
			if not o or not w:
				return true
			var ask := int(w[0]) >> 16 & 255                  # of a part of him it is his own place for now
			var got := 0
			match ask:
				0: got = 0 if has_model(x[0]) and (not o is PortActor or (o as PortActor).clear >= 0.5) else 1
				1, 2, 3, 4, 5, 6:
					r.place = o.at
					got = int(o.at[(ask - 1) % 3])
				7, 8, 9, 10, 11, 12:
					r.turn = Vector3(0, wrapf(o.heading, -PI, PI), 0) + (Vector3(o.lean.x, 0, o.lean.z) if o is PortActor else Vector3.ZERO)
					got = int(rad_to_deg(r.turn[(ask - 1) % 3]))
				14: got = int(o.moves.held(data, _name(w.slice(1)) if bits >> 1 & 3 == 1 else r.part)) if o.moves else 0
			var old := scripts.read(int(w[0]) & 0xffff, r)
			match bits >> 2 & 7:
				1: got += old
				2: got = old - got
				3: got *= old
				4: got = old / got if got else 0
				5: got = old % got if got else 0
				6: got &= old
				7: got |= old
			scripts.write(int(w[0]) & 0xffff, got, r)
			return true
		0x50:
			if rails and int(a[0]) & 0xffff != 0xffff and (bits & 3 == 0 or shot.on):      # that of walking is only taken from a scene's; it is what leads anyway without one
				var called := _camera_name((bits & 3) << 16 | int(a[0]) & 0xffff)
				shot.take(rails, called if called in parts else PortShot.OWN)      # 238 rooms have no camera for scenes
				shot.jumped = true                           # whatever stands before the camera goes or comes at once (Cmd50_CameraChoose)
			return bits & 3 < 2
		0x51:
			shot.jumped = shot.jumped or not bits & 15 in [2, 4]
			match bits & 15:
				0:
					if rails:
						shot.begin(rails)
					shot.stand()
				1:                                       # the camera of fights
					if rails:
						shot.begin(rails)
						shot.go_round(bits >> 4 & 3)
				3: shot.leave(rails, _real(a, 0))
				14, 15: shot.hang(bits & 15 == 14)
				6: pass                                  # nothing changes
				_: return false
			return true
		0x53:
			var three := [0.0, 0.0, 1.0]                     # from, to, how fast; a bit for each says that it is there
			var at := 0
			for i in 3:
				if bits >> i & 1:
					three[i] = _real(a, at)
					at += 1
			for which: int in [PortShot.TARGET, PortShot.PLACE]:
				var way := _flight(shot.camera + ("Target" if which == PortShot.TARGET else ""))
				if way and bits >> (6 if which == PortShot.TARGET else 7) & 1:
					shot.fly(which, way, three[0], three[1], three[2], bits & 0x20 != 0)
			return true
		0x52:
			var k := 0
			if rails:
				shot.begin(rails)
			if bits & 3 == 1 and a.size() > 2:
				shot.run(PortShot.PLACE, 0, [[_three(a, 0), 0]])
				k = 3
			elif bits & 3 == 2:
				k = _on_ring(a)
				shot.jumped = shot.jumped or int(a[0]) >> 16 == 0 and int(a[0]) & 0x1d != 0
			if bits & 4 and a.size() > k + 2:
				shot.run(PortShot.TARGET, 0, [[_three(a, k), 0]])
				k += 3
			if bits & 8:                                 # how much lower it gets when a wall brings it closer: no wall does here
				k += 1
			if bits & 16 and a.size() > k + 2:
				shot.limits = [_real(a, k), _real(a, k + 1), absf(_real(a, k + 2))]  # Cmd52_CameraPlace takes the magnitude of the braking rate
				if shot.ring:
					shot.ring.limits = shot.limits
			return true
		0x54:
			var k := 1
			var by := Vector3.ZERO
			if bits >> 2 & 3:
				by = _three(a, 1)
				k = 4
			var to := Vector3.INF
			var turned := 0.0
			match bits >> 5:
				0, 1:
					to = _room_camera(int(a[k]), bits >> 5 == 1)
				2: to = _three(a, k)
				3:
					var o := _walker(scripts.actor(int(a[k + 1]), r) if int(a[k]) & 1 else r.who)
					if o:
						to = o.at
						turned = o.heading
				5:
					var s := _spot(int(a[k]) & 0xffff, r)
					to = s[0]
					turned = s[1]
			if not to.is_finite():
				return false
			to += by.rotated(Vector3.UP, turned) if bits >> 2 & 3 == 2 else by
			shot.run(bits & 1, bits & 2, [[Vector3(int(to.x), int(to.y), int(to.z)), int(PortScripts.real(int(a[0])))]])
			return true
		0x57:
			for i in 2:
				if bits >> i & 1:
					shot.shake(i, a)
			return true
		0x58:
			for i in 2:
				if bits >> i & 1:
					shot.still(i)
			return true
		0x35:
			if not one or one == led or not w:
				return one != led
			var why := []
			var k := 1
			for i in 5:
				if int(w[0]) >> i & 1 and k < w.size():
					why.append([1 << i, scripts.signed(int(w[k])) if i == 0 else scripts.actor(int(w[k]), r) if int(w[k]) else one.id])
					k += 1
			one.leaves = [bits & 0x10 != 0, why] if why else []
			return true
		0x55:
			var what := int(a[0])
			var k := 1
			if what & 1 == 0:
				var rounds := PortScripts.real(int(a[1]))
				k = 3 if bits & 1 and rounds else 2
				shot.follow((scripts.actor(int(a[2]), r) if bits & 1 else r.who) if rounds else 0, rounds)
			if what & 2 and a.size() > k + 2:
				shot.beside = _three(a, k)
				shot.beside_turns = what & 4 != 0
				k += 3
			if what & 8:
				k += 3                                      # a turn of the target: only the camera that hangs on it would show it, and room 81, the one that asks, says 0 about all three axes
			if what & 16 and a.size() > k:
				shot.keep(1 - (int(a[k]) & 0xffff) / 100.0, int(a[k]) >> 16 & 0xffff)
				k += 1
			if what & 32 and a.size() > k + 1:
				shot.heights = Vector2(PortScripts.real(int(a[k])), PortScripts.real(int(a[k + 1])))
			return bits & 6 == 0                         # a part of him instead of himself: no script asks for it
		0x4a:                                            # the whole room swings; 0 ends it (Cmd4a_RoomShake)
			shot.still(PortShot.ROOM_SWINGS)
			if a and int(a[0]) and a.size() > 7:
				shot.shake(PortShot.ROOM_SWINGS, PackedInt64Array([a[1], a[0], a[2], a[3], a[4], a[5], a[6], a[7]]))
			return true
		0x11:                                            # hides people and room behind a page of a menu and puts them back: our pages cover everything anyway
			return true
		0x56:
			var keys := []
			for k in range(0, a.size() - 1, 2):
				var first := int(a[k])
				keys.append([Vector3(_short(first), _short(first >> 16), _short(int(a[k + 1]))) if bits >> 4 < 2 else Vector3(PortScripts.real(first), 0, 0), int(a[k + 1]) >> 16 & 0xffff])
			if bits >> 4 < 8:
				shot.run(bits >> 4, bits & 15, keys)
			return true
		0x8a:
			_bars_to = float(bits & 1) if bits != 2 else 1 - _bars_to
			if bits & 0x80:
				bars = _bars_to
			return true
		0x44:
			_switch_room(bits, r)
			return true
		0x45:
			var how := int(a[0]) & 0xffff
			var k := 1
			var called := ""
			if bits >> 3 & 3 == 1:
				called = _name(a.slice(k))
				k += 4
			elif bits >> 3 & 3 == 2:
				called = r.part
			var t: Array[float] = [0.0, 0.0, 1.0]
			var driver := 0
			for i in 3:
				if bits >> i & 1:
					if i == 2 and how & 0x8000:
						driver = scripts.actor(int(a[k]), r) if bits & 32 else r.who
					elif k < a.size():
						t[i] = PortScripts.real(int(a[k]))
					k += 1
			if motion and bits >> 3 & 3:
				motion.play(called, how, t[0], t[1], t[2], int(a[0]) >> 16 & 0xffff, driver)
			elif motion:
				motion.time = t[0]
			return true
		0x4d:
			if not paint:
				paint = PortPaint.of_tree(_tree)
			paint.order(a, bits, r.part, scripts.read(int(a[1]) & 0xffff, r) if bits & 0x10 else PortScripts.signed(int(a[1])))
			return true
		0x45 when motion == null:
			return true
		0x46, 0x4b:
			var called := _name(a) if bits & 3 == 1 else r.part if bits & 3 == 2 else ""
			if motion and op == 0x46:
				motion.stop(called, bits >> 4)
			elif motion:
				motion.hurry(called, bits >> 4, PortScripts.real(int(a[-1])))
			return true
		0x4c:
			if int(a[0]) & 4 and motion:
				motion.shift = 120.0 * int(a[3 if int(a[0]) & 2 else 1])
			if int(a[0]) & 8:
				days.fight_room = int(a[1 + (int(a[0]) & 2) + (int(a[0]) >> 2 & 1)]) & 0xffff
			return true
		0x59:
			if bits >> 4 >= 14:
				var c := []
				for k in (2 if bits & 8 else 1):
					c.append(Vector3(int(a[k]) & 255, int(a[k]) >> 8 & 255, int(a[k]) >> 16 & 255) / 255)
				if air:
					air.fade(c[-1], PortScripts.real(int(a[c.size()])), bits >> 4 == 14, c[0] if c.size() > 1 else Vector3.INF)
			elif bits >> 4 > 1 and bits >> 4 < 8:
				var k := 1 if bits & 8 else 0
				var rounds := PortScripts.real(int(a[k + 1]))
				var keys := [[Vector3(PortScripts.real(int(a[k])), 0, 0), int(rounds)]]
				if k and rounds > 0:
					keys.push_front([Vector3(PortScripts.real(int(a[0])), 0, 0), 0])
				shot.run(bits >> 4, bits & 6, [] if rounds < 0 else keys)
			return true                                  # the place (kind 0): three rooms put it at once somewhere without sense, and the camera of fights leads it again in the same round
		0x67:
			if bits >> 4 == 1:
				show.command(op, bits, a)
			elif bits >> 4:                                    # the only one of kind 2 says that the room of a fight is there; PortFightZoom sees that by itself (Fades_StartZoom)
				if bits >> 4 != 2 or not int(a[0]) >> 16 & 3:
					lack("67 kind %d" % (bits >> 4))
			else:
				if not int(a[0]) >> 18 & 1:
					match int(a[0]) >> 28 & 15:
						0: dark_colour = Color.BLACK
						1: dark_colour = Color8(0xe8, 0xe8, 0xe8)
				elif a.size() > 1:
					dark_colour = Color8(int(a[1]) & 255, int(a[1]) >> 8 & 255, int(a[1]) >> 16 & 255)
				var to := int(a[0]) >> 16 & 1
				var rounds := int(a[0]) & 0xffff
				dark = 1 - to if rounds else to          # it always begins at the full colour, or without any, whatever stood there before (FadeColour_Start)
				fade(to, rounds, int(a[0]) >> 17 & 1 == 1, mini(int(a[0]) >> 24 & 15, PortFade.DELAYS.size() - 1))
				dark_corners = PortFade.corners(dark, to, _dark_pattern)
			return true
		0x48:
			for p: Dictionary in ground.pieces:
				if p.layer == bits & 3 and p.number == int(a[0]) & 0xffff:
					p.off = bits >> 7
			return true
		0xc0:                                                # a plan belongs to the person, whichever copy the script speaks of (Cmdc0_Plan, Person_SetPlan)
			if x[0] >> 16:
				one = _planned(x[0])
			if one and w and r.plan:
				if give_plan(one, int(w[0]) & 0xffff, int(w[0]) >> 16 & 255):
					r.pc = 0
			elif one and w and days.dealing:
				days.give(one, int(w[0]) & 0xffff, int(w[0]) >> 16 & 255, r.who)
			elif one and w and int(w[0]) >> 16 & 255 >= one.weight:
				one.number = int(w[0]) & 0xffff
				one.weight = int(w[0]) >> 16 & 255 if one.number else 0
				one.giver = r.who if one.number else 0
				one.loads = LOADS if one.number else 0
				one.renewed = true
			return true
		0xc7:
			if one and one != led:
				var old: Array = one.with[mini(bits >> 6, 1)]
				if old and old[3] and ones.has(old[3]):
					_leave(ones[old[3]])
					ones.erase(old[3])
				one.with[mini(bits >> 6, 1)] = [int(w[0]) & 0xffff, int(w[1]) & 255, int(w[1]) >> 16, 0] if bits & 2 and w.size() > 1 else []
			return true
		0x21:
			var wearer: One = _wearer_of(x[0]) if not one and w and int(w[0]) & 1 else null
			if wearer:                                       # the figure of what he wears goes, and he is without it until it is shown again (WornEntry_ForgetActor)
				for n: int in wearer.held.keys():
					if PortWeapons.figure_of(data, n) == x[0]:
						wearer.held.erase(n)
				hang_worn(wearer)
			if one and w and int(w[0]) & 1 and one != led:
				_leave(one, bits & 0x80 != 0)
				if one.guest:
					ones.erase(one.id)
			elif one and w and one != led:                       # one letter further than in Actor_Release: 2 his model goes, 4 his scripts end; the rest only gives files back
				if int(w[0]) & 4:
					_takes_his_words(one.id)
					scripts.stop_all_of(one.id)
				if int(w[0]) & 2 and one.actor:
					one.stripped = one.stripped or one.actor.shown
					one.actor.shown = false
			return true
		0x70:
			if a.size() > 1:
				sound.music(bits & 3, int(a[0]) & 0xffff, int(a[0]) >> 16 & 0x7fff, int(a[1]) & 0xffff, int(a[1]) >> 16 & 0xffff, bits & 128 != 0)
			return true
		0x71:
			sound.back_to(bits & 3)
			return true
		0x72:
			sound.clear(bits & 3, int(a[0]) if a else 0, bits & 128 != 0)
			return true
		0x73:
			sound.volume(bits & 3, int(a[0]) & 0x7fff, int(a[0]) >> 16 & 0xffff)
			return true
		0x74:
			if bits & 31 != 31:
				sound.load_set(bits & 31, int(a[0]))
				return true
			sound.group = int(a[0])
			return true
		0x75:
			return _noise(bits, a, r)
		0x78:
			sound.set_echo(bits & 15)
			return true
		0x79:
			_ear(bits, a, r)
			return true
		0x7a:
			sound.mute(bits & 1 == 0)
			return true
		0x76:
			var who_of := int(a[0]) >> 24 & 3
			var mark := int(a[0]) >> 16 & 255
			var fits := 255 if bits & 1 else 0
			if who_of:
				fits |= 0xfffff00
				if bits >> 4 == 1:
					mark |= (int(a[1]) & 0xfffff) << 8 if who_of == 1 and a.size() > 1 else (r.kind << 16 | r.number) << 8
				elif bits >> 4 == 3:
					mark |= _mark_of(scripts.actor(int(a[1]) if who_of == 1 and a.size() > 1 else 0, r)) << 8
			sound.stop(bits >> 4, mark, fits, int(a[0]) & 0xffff)
			return true
		0xc1:
			if one:
				var destination := NOWHERE
				if bits & 2 and w:
					destination = scripts.read(int(w[0]) & 0xffff, r) if bits & 4 else int(w[0]) & 0xffff
				# Cmdc1_RoomOf orders a switch for the leader only.
				if bits & 0x80:
					if state and (int(x[0]) & 0xffff) == state.leads:
						if destination != NOWHERE and destination != room:
							ordered = destination
							_switch_room(0x7f, r)
					else:
						destination = NOWHERE
				one.room = destination
				if one.room == 9999:                         # with this room or bit 7 the original has him come along with Jack; no script on the disc asks for it
					one.room = NOWHERE
				one.sent = true
				if one.plan and one != led and one.id != PortDays.EVENT and not one.renewed and r != one.plan:      # his figure comes or goes at once (Cmdc1_RoomOf ends with Person_EnterLeave); his own plan is followed in _keep_time
					if one.room == room:
						_come(one)
					else:
						_note_leaving(one)
						_leave(one)                          # may end the very script that asks for it, after what it has to clean up
			return true
		0xc4:
			if one and w.size() > 1:
				for s: Array in [[0, int(w[0]) & 0xffff], [1, int(w[0]) >> 16], [3, int(w[1]) & 0xffff]]:
					if s[1] == 0:
						one.sets.erase(s[0])
					elif s[1] != 0xffff:
						one.sets[s[0]] = s[1]
				if int(w[1]) >> 16 & 255:
					one.clothes = int(w[1]) >> 16 & 255
			return true
	if op == 0x3a:
		return _tie(bits, a, r)
	if not op in [0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2d, 0x2f, 0x30, 0x31, 0x32, 0x33, 0x34]:
		return false
	var p := one.actor if one else null
	if not p and op in [0x22, 0x32]:
		p = _weapon_of_number(x[0])
	if not p:
		lack("nobody %d" % x[0])
		return true                                      # not here: the order goes nowhere, as in the game
	match op:
		0x22:
			p.shown = not bits & 0x80
			p.goes_by_motion = not bits & 4
			if bits & 0x40:
				_show_hung(x[0], p.shown)
		0x23:
			_motion(p, bits, w, r)
		0x24:
			if not w:
				return true
			var next := 1                                    # word that is read next
			if int(w[0]) & 3 == 1 and w.size() > 1:          # how fast the running movement goes, or the one laid over it (Cmd24_MotionSpeed)
				if bits >> 6:
					if p.moves.own_laid and p.moves.own_laid.runs():
						p.moves.own_laid._speed = PortScripts.real(int(w[1]))
					else:
						p.moves._second_speed = PortScripts.real(int(w[1]))
				else:
					p.motion_speed = PortScripts.real(int(w[1]))
				next = 2
			elif int(w[0]) & 3 == 2 and w.size() > 1:        # the length of a step
				p.stride = absf(PortScripts.real(int(w[1])))
				next = 2
			if int(w[0]) & 4 and not bits >> 6 and next < w.size():      # where it is; that of one laid over cannot be set
				p.moves.jump(PortScripts.real(int(w[next])))
			if int(w[0]) >> 3 & 3:                           # 1 the way in the running movement does not move him, 2 it does
				p.takes_way = int(w[0]) >> 3 & 3 == 2
			if int(w[0]) >> 5 & 3:                           # the same for the turn in it
				p.takes_turn = int(w[0]) >> 5 & 3 == 2
		0x26:
			if not bits & 16:                                # on somebody
				if bits & 0xc0 == 0xc0:
					return true
				var on := r.who
				var k := 0
				if bits & 2 and w:
					on = scripts.actor(int(w[0]), r)
					k = 1
				if not _walker(on) or on == x[0]:
					return true
				p.hang(on, _name(w.slice(k)) if bits >> 2 & 3 == 1 else r.part if bits >> 2 & 3 == 2 else "")
				if bits & 32 and _hold(p):                   # it stays where it is
					p.posed()
					var here := p.over.affine_inverse() * p.moves.matrices(p.at, p.heading, p.lean)[0]
					p.at = Vector3(here.origin.x, -here.origin.y, -here.origin.z) * 100
					var turned := here.basis.get_euler()
					p.heading = -turned.y
					p.lean = Vector3(turned.x, 0, turned.z)
				return true
			if bits >> 2 & 3 != 1:
				return false
			p.hang(0, "", _name(w))
			if parts.has(p.part) and not bits & 32:
				var m: Array = parts[p.part]
				p.at = Vector3(m[0] * p.at.x + m[1] * p.at.y + m[2] * p.at.z + m[3], m[4] * p.at.x + m[5] * p.at.y + m[6] * p.at.z + m[7], m[8] * p.at.x + m[9] * p.at.y + m[10] * p.at.z + m[11])
				p.heading = wrapf(p.heading + atan2(m[2], m[10]), -PI, PI)
		0x25:
			if bits >> 6:                                    # only the movement laid over it
				p.moves.end_second()
				p.own = null
			else:
				p.stop_moving()
		0x27:
			if not p.hung_on or bits & 0xc0 != 0xc0:
				p.let_go_of(bits & 16 != 0)
		0x2b:
			pass                                             # makes or frees what a set of movements needs in memory
		0x31:
			var from := PortFace.talk_from(int(w[0]), w.slice(1)) if w else []
			if from:
				p.talk_from = from
			if w and int(w[0]) & 0x60:                       # for all copies of him
				var first := p.copy_of if p.copy_of else p
				var index := _turn_index(w)
				if int(w[0]) & 0x20:
					first.turns_at = _real(w, index)
					index += 1
				if int(w[0]) & 0x40:
					first.stops_from = _real(w, index)
				for c: PortActor in _copies(first):
					if int(w[0]) & 0x20:
						c.turns_at = first.turns_at
					if int(w[0]) & 0x40:
						c.stops_from = first.stops_from
			if w and (int(w[0]) >> 10 & 3) in [1, 2]:
				p.footsteps = int(w[0]) >> 10 & 3
			if p.face and w:
				p.face.values(int(w[0]), w.slice(1))
			if w.size() > 2 and int(w[0]) & 0x1000:
				# Size is the last field, after the optional face and talk values.
				bodies.size_of(x[0], (int(w[-2]) & 0xffff) / 100.0, (int(w[-2]) >> 16 & 0xffff) / 100.0, (int(w[-1]) & 0xffff) / 100.0)
		0x28:
			var points := []
			for i in range(0, w.size() - 2, 3):
				var mark := int(w[i + 2])
				var at := Vector3(_short(int(w[i])), _short(int(w[i]) >> 16), _short(int(w[i + 1])))
				if int(w[i + 1]) >> 16 & 1:
					at = _spot(int(w[i]) & 0xffff, r)[0]
				points.append([at, (mark & 0xffff) / 1000.0, mark >> 16 & 255, mark >> 24 & 63, mark >> 30, 0.0])
			p.go(points, bits & 2 != 0, bits)
		0x29:
			match bits >> 1 & 3:
				0: p.hold(0)
				1: p.hold(1)
				2: p.hold(2)
		0x2a:
			if bits >> 4 in [4, 5, 8]:
				if not p.pull:
					p.pull = PortPull.new()
				if bits >> 4 == 8:                           # towards the camera or away from it, beside every other way
					p.pull.go_deep(w)
					return true
				if bits >> 4 == 4 and (int(w[0]) >> 16 & 3 < 2 or int(w[0]) & 255 == 255):
					_behind(x[0], p.pull.whom if int(w[0]) & 255 == 255 else scripts.actor(int(w[1]), r) if int(w[0]) >> 16 & 3 == 1 else r.who)
				if bits >> 4 == 5:
					if p.to < 0 and not p._drift and not p._rest and not p.arc:
						p.pull.push(w)
				elif int(w[0]) & 255 == 0:
					p.pull.how = 0
				else:
					var kind := int(w[0]) >> 16 & 3 if int(w[0]) & 255 != 255 else 0      # 0 the script's own, 1 the one named, 2 a part of the room, 3 the camera
					if kind == 2 or not p.pull.go_with(int(w[0]), scripts.actor(int(w[1]), r) if kind == 1 else r.who, w.slice(2 if kind == 1 else 1), kind == 3):
						lack("2a follows what is not moved over")
				return true
			if bits >> 4 in [3, 6]:                          # a throw; whoever is on his way already is not thrown (Mover_StartArc, Mover_StartArcTo)
				if p.to < 0 and not p._drift and not p._rest and not p.arc and not (p.pull and p.pull.pushed) and w.size() > 3:
					if bits >> 4 == 3:
						p.arc = PortArc.at_angle(p.heading, _real(w, 0), _real(w, 1), _real(w, 2), _real(w, 3))
					elif w.size() > 6:
						p.arc = PortArc.to_place(_three(w, 4) - p.at, int(w[0]) & 1 != 0, _real(w, 1), _real(w, 2))
				return true
			if bits >> 4:
				return false
			var share := 0.0
			match int(w[0]) & 3:
				0: share = int(w[0]) >> 16
				1: share = scripts.read(int(w[0]) >> 16, r)
				2: share = maxf(stretch_done(one), 0) if r.kind == 4 else 0.0
			var past := 0
			if int(w[0]) & 3 == 2 and r.kind == 4 and one.change == FIRST_WALK:      # as he comes in: not at the door
				one.change = 0
				share = maxf(share, 1)
				past = 1
			var unplaced := p.at == Vector3.ZERO and (int(w[0]) & 3 == 1 or int(w[0]) & 3 == 2 and r.kind == 4)      # who was not put anywhere yet; with a share written in the script he sets out from there
			p.set_out(share, unplaced or int(w[0]) & 3 == 0 and share >= 1, past)
		0x2d:
			return _look(p, bits, w, r)
		0x33:
			if p.face:
				if bits & 2:
					p.face.eyes_kind(int(w[0]) & 3)
				if bits & 4:
					match int(w[0]) >> 8 & 255:
						0, 1, 2: p.face.eyes(int(w[0]) >> 8 & 255)
						3: p.face.eyes_to(Vector2(_byte(int(w[0]) >> 16), _byte(int(w[0]) >> 24)), _real(w, 1))
						4: p.face.eyes(3)
						5: p.face.eyes(4)
		0x34:
			if p.face and w.size() > 1:
				var o := int(w[0])
				if o & 255 != 255:
					p.face.express(o & 255)
				if o >> 8 & 255 != 255:
					p.face.lids(o >> 8 & 255, (int(w[1]) >> 16 & 255) * 0.5)
				if o >> 16 & 255 != 255:
					p.face.mouth(o >> 16 & 255, int(w[1]) & 255, int(w[1]) >> 8 & 255)
		0x2f:
			if int(w[0]) & 1:
				p.bumps = int(w[1]) & 1 != 0
			p.ground_bits((int(w[1]) >> 1 & 1) if int(w[0]) & 2 else -1, not bits & 2)
			if int(w[0]) & 4:
				p.walls = int(w[1]) & 4 != 0
			if int(w[0]) & 8:
				p.starts_areas = int(w[1]) & 8 != 0
			if int(w[0]) & 0x40:
				p.can_be_kicked = int(w[1]) & 0x40 != 0
			p.remember_body(int(w[0]))
			if p is PortBeast:
				var b := p as PortBeast
				b.held_by_walls = int(w[1]) & 4 != 0 if int(w[0]) & 4 else b.held_by_walls
				b.slides = int(w[1]) & 0x100 != 0 if int(w[0]) & 0x100 else b.slides
		0x32:
			var rounds := scripts.read(int(w[1]) & 0xffff, r) if bits & 0x10 else PortScripts.signed(int(w[1]))
			_colour(p, x[0], w, bits, r.part, rounds)
		0x30:
			var spot: Array = _point(bits >> 5, w.slice(1), bits >> 1 & 3, r)
			if not spot:
				return false
			var offset := int(spot[2]) + 1
			var at: Vector3 = spot[0]
			if bits >> 3 & 3 and w.size() >= offset + 3:
				var by := Vector3(PortScripts.real(int(w[offset])), PortScripts.real(int(w[offset + 1])), PortScripts.real(int(w[offset + 2])))
				at += by if bits >> 3 & 3 == 1 else (spot[3] as Basis) * by if spot.size() > 3 else by.rotated(Vector3.UP, spot[1])
			if int(w[0]) & 0xffff:                       # not at once: speed, or with bit 18 the time
				var far := at - p.at                         # with the height, also for who keeps to the ground (Cmd30_Place)
				p.drift_to(at, int(w[0]) & 0xffff if int(w[0]) >> 18 & 1 else far.length() / (int(w[0]) & 0xffff))
				return true
			p.at = at
			if p is PortBeast:
				(p as PortBeast).level()
			if int(w[0]) & 0x10000:
				p._find_ground()
	return true


## Command 52 kind 2: angle, distance and height of the camera of fights round its target. Gives how many words it took (Cmd52_CameraPlace).
func _on_ring(a: PackedInt64Array) -> int:
	var how := int(a[0]) & 0xffff
	var time := int(a[0]) >> 16 & 0xffff
	var k := 1
	var ring := shot.ring
	if not ring:                                         # it does not lead now; what is set for it is not kept
		ring = PortShotRing.around(shot.eye, shot.target, 0, shot.limits)
	if how & 1:
		var angle := _real(a, k)
		k += 1
		if time == 0xffff:                               # no angle but a push
			ring.push(angle)
		else:
			var he := _walker(shot.follows) if how & 2 else null
			ring.turn_to(angle + (he.heading if he else 0.0), time == 0)
	for one: Array in [[4, &"far"], [8, &"high"]]:
		if how & int(one[0]):
			ring.change(one[1], _real(a, k), time)
			k += 1
	if how & 16:                                         # the whole distance: both by the same factor
		var by := _real(a, k) / maxf(Vector2(ring.far, ring.high).length(), 0.001)
		k += 1
		ring.change(&"far", ring.far * by, time)
		ring.change(&"high", ring.high * by, time)
	return k


## The name of a camera in the room's file. word: its number, and above that its kind.
static func _camera_name(word: int) -> String:
	return ["AnimCam", "RailCam", "BttlCam", "MirrCam"][word >> 16 & 3] + "%02d" % (word & 0xffff)


## The flight that lies in this room for a camera or for what it looks at (tools/export_camera_ways.py); null = none.
func _flight(node: String) -> PortTrack:
	var path := data.path_join("friends/camera_ways.json")
	var all: Dictionary = PortKnown.json(path).get("%x" % room, {}) if Mods.content.exists(path) else {}
	return PortTrack.open(all[node]) if all.has(node) else null


## Where a camera of the room stands, or what it looks at. word: its number, and above that its kind. Number 0 is the game's own camera, which lies unused at the room's zero; the only scene that asks for it (708:1) adds the whole place itself (Camera_FindPart).
func _room_camera(word: int, looks: bool) -> Vector3:
	var called := _camera_name(word) + ("Target" if looks else "")
	var m: Array = parts.get(called, []) if word & 0xffff else []
	return Vector3(m[3], m[7], m[11]) if m else Vector3.ZERO


## Three floats from word k on: a place or an offset.
static func _three(a: PackedInt64Array, k: int) -> Vector3:
	return Vector3(PortScripts.real(int(a[k])), PortScripts.real(int(a[k + 1])), PortScripts.real(int(a[k + 2])))


## Window 20 (PartyNote_MakePage, PartyNote_Disband, PartyNote_Apply): nothing is shown when the one who joins is there, or the one who leaves is not.
func _show_party_note() -> void:
	if not _party_note:
		return
	var there := state.first_four().any(func(p: Array) -> bool: return p[0] == _party_note[0])
	if not _party_note[3] and there != (_party_note[2] == 1):
		_party_note = []
		_windows[20] = 1
		return
	_makes_room = 0
	_join_told = false
	if _party_note[3]:
		_party_plate([_note_word(0x47, "The party goes its own ways.")], LEAVES)
	elif _party_note[2] == 0 and state.first_four().size() >= PortMakeRoomPage.PLACES:
		var may := state.first_four().filter(func(p: Array) -> bool: return PortMakeRoomPage.can_leave(state, p))
		if room_wanted.get_connections() and may:
			_makes_room = -1
			room_wanted.emit(_party_note[0])
		else:                                            # nobody there to be asked, or everybody has to stay
			make_room(may[0][0] if may else 0)
	else:
		_tell_party(_party_note[0], _party_note[2] == 0)


## The one chosen to leave for him who joins.
func make_room(who: int) -> void:
	_makes_room = who
	_tell_party(who if who else _party_note[0], who == 0)


## The plate "... joins the party." or "... leaves the party." with its noise.
func _tell_party(who: int, joins: bool) -> void:
	_join_told = joins
	_party_plate([names.get(str(file_of(who)), ""), _note_word(0x2e, " joins the party.") if joins else _note_word(0x2d, " leaves the party.")], JOINS if joins else LEAVES)


## Line n of the plates' texts, or the plain words where they were not exported.
func _note_word(n: int, plain: String) -> String:
	return plate._said(n, plain) if plate else plain


## Shows a note about the party on its plate; without the exported pictures as a usual message.
func _party_plate(text: Array, noise_of: int) -> void:
	sound.noise(0, noise_of, PortPage.LOUD, 0)
	if plate:
		plate.party(text)
		_plate_of = 20
	else:
		message.start(0, [[], [{who = 0, text = "".join(text), wait = -1, key = true}]], Callable(), 0)


## Once what stands there was read: "leaves" is followed by "joins", and then the party is changed.
func _party_note_read() -> void:
	if _makes_room < 0 or message.up or plate and plate.up:
		return
	if _makes_room and not _join_told:
		_tell_party(_party_note[0], true)
	else:
		_change_party()
		_windows[20] = 1


## Does what the note was about: somebody goes to make room, joins or leaves, or all go but the leader. PartyNote_Disband for the last.
func _change_party() -> void:
	if _party_note[3]:
		for p: Array in state.party.duplicate() if _party_note[1] else state.first_four():      # a fifth one stays, unless all have to go
			if p[0] != state.leads:
				days.party(p[0], 0, _party_note[1])
	else:
		if _makes_room > 0:
			days.party(_makes_room, 0, _party_note[1])
		days.party(_party_note[0], 0 if _party_note[2] == 1 else 1, _party_note[1])
	_party_note = []


## Window 1, a plain one: the jobs of the guild that are open, and at the end the way out.
func _show_jobs() -> void:
	_jobs = days.jobs()
	var rows := PackedStringArray(["Client List"])
	for n: int in _jobs:
		var said: Array = _job_texts.get(str(n), [])
		rows.append(" - ".join(PackedStringArray(said.slice(0, 2))) if said else "Job %d" % n)
	rows.append("Leave")
	_jobs_shown = true
	message.start(0, [[], [{who = 0, text = "\n".join(rows), wait = -1, key = true, choices = rows.size() - 1, leave = true, mark = rows[0].length() + 1}]], Callable(), 0)


## Notes a thing for window 24, five lines at the most (GotWindow_AddThing). Single things take a line each. A pile that is there already is raised, and gets a line
## of its own as well, as in the original, unless that brought it above 99.
func _note_got(n: int, many: int) -> void:
	if PortBag.single(data, n):
		for i in many:
			if _got.size() < GOT_LINES:
				_got.append([n, 1])
		return
	for e: Array in _got:
		if e[0] == n:
			e[1] += many
			if e[1] > PortBag.PILE:
				e[1] = PortBag.PILE
				return
	if _got.size() < GOT_LINES:
		_got.append([n, many])


## Hands the next line of window 24 to the leader and shows its note (GotSwap_Step, GotSwap_GiveLine). A pile counts as handed over as soon as some of it went in or he had
## some before: what is more than 99 is lost, as in the original. After the last line come those without any room on the page for swapping; without them the window answers 1. Where no page can be shown (tests without pictures) they go into the bag all the same.
func _give_next() -> void:
	while _got_done < _got.size():
		var e: Array = _got[_got_done]
		_got_done += 1
		var had: int = state.things.get(state.leads, {}).get(e[0], 0)
		var went := PortBag.add(state, data, state.leads, e[0], e[1])
		if went < e[1] and (PortBag.single(data, e[0]) or not went and not had):
			continue
		var n: int = e[0]
		e[1] = 0
		sound.noise(0, OBTAINED, PortPage.LOUD, 0)           # GotThing_Build 00394cf0
		if plate:
			plate.thing(n, PortBag.thing(data, n).get("name", "something"), true)
			_plate_of = 24
			return
		hint = "Obtained %s" % PortBag.thing(data, n).get("name", "something")
	var left := _got.filter(func(e: Array) -> bool: return e[1] > 0)
	_got = []
	_got_done = 0
	if left and swap_page.is_valid() and swap_page.call(left):
		return
	for e: Array in left:                                # nobody can choose: he gets it beyond the limit, so that no thing of the story is lost
		var has: Dictionary = state.things.get_or_add(state.leads, {})
		has[e[0]] = int(has.get(e[0], 0)) + int(e[1])
	_windows[24] = 1


## Money or one thing for whoever leads (GetNote_Give): 1 = they have it, 2 = there was no room.
func _found(money: bool, n: int) -> int:
	if money:
		sound.noise(0, OBTAINED, PortPage.LOUD, 0)           # GetNote_Build 00392d60
		set_value(state.leads, 0x06, clampi(value(state.leads, 0x06) + n, 0, PortRecords.MOST_MONEY))
		if plate:
			plate.money(n)
			_plate_of = 10
		else:
			hint = "Obtained %d dagols" % n
		return 1
	if PortBag.add(state, data, state.leads, n, 1):
		sound.noise(0, OBTAINED, PortPage.LOUD, 0)
		if plate:
			plate.thing(n, PortBag.thing(data, n).get("name", "something"), false)
			_plate_of = 10
		else:
			hint = "Obtained %s" % PortBag.thing(data, n).get("name", "something")
		return 1
	hint = "Your inventory is full."
	return 2


## A record on the phonograph, noted in variable 26 so that the room plays it again; 0 = quiet (Phonograph_Do).
func play_record(n: int) -> void:
	state.vars[26] = n
	if n:
		sound.music(0, n, 25000, 30, 0)
		sound.back_to(0)
	else:
		sound.clear(0, 0)


## From which side the paper of window 9 comes and to which it leaves: its places outside the picture, x and y in one word (Question_SetContents).
func _sides(a: PackedInt64Array) -> Array:
	var side := func(at: int, usual: Vector2) -> Vector2: return Vector2(signi((a[at] & 0xffff ^ 0x8000) - 0x8000), signi((a[at] >> 16 & 0xffff ^ 0x8000) - 0x8000)) if a.size() > at else usual
	return [side.call(6, Vector2.LEFT), side.call(8, Vector2.RIGHT)]


## Window 9: line n, and with answers the next one, a row for each.
## how, a byte each (Question_SetContents): the look, the sign beside it, 1 only a note, 2 with answers, 3 circle leaves it too, and the answer the hand begins at.
## noise: as the paper comes, its set and above that its number; set ffff = none (Question_Update).
func _ask(text: Dictionary, n: int, how: int, noise := 0xffff, sides := [Vector2.LEFT, Vector2.RIGHT]) -> void:
	var answers := how >> 16 & 255 in [2, 3]
	var first := how >> 24 & 255
	message.ask_with(how & 255, how >> 8 & 255, how >> 24 & 255, sides[0], sides[1])
	var line: Array = text.get(str(n), [[], []])
	var pages: Array = line[1].duplicate(true)
	var rows: Array = text.get(str(n + 1), [[], []])[1] if answers or not pages else []
	if pages and rows:
		var last: Dictionary = pages[-1]
		last["mark"] = str(last["text"]).length() + 1
		last["choices"] = str(rows[0]["text"]).count("\n") + 1
		last["leave"] = how >> 16 & 255 == 3
		last["first"] = first + 1
		last["ends"] = true                                 # the hand does not go round
		last["text"] = "%s\n%s" % [last["text"], rows[0]["text"]]
	elif rows:                                               # answers without a question: save, sleep, cancel
		pages = [{who = 0, text = rows[0]["text"], wait = -1, key = true, mark = 0, choices = str(rows[0]["text"]).count("\n") + 1, leave = how >> 16 & 255 == 3, first = first + 1, ends = true}]
	for page: Dictionary in pages if not rows else []:
		page["note"] = true                                  # nothing to choose: it stands on the paper all the same
		page["ends"] = true
	if message.start(n, [[], pages], Callable(), 0) and noise & 0xffff != 0xffff:
		sound.noise(noise & 0xffff, noise >> 16 & 0xffff, PortPage.LOUD, 0)


## 16 letters in four words, ended by 0.
static func _name(w: PackedInt64Array) -> String:
	var b := PackedByteArray()
	for i in mini(w.size() * 4, 16):
		var c := int(w[i / 4]) >> 8 * (i % 4) & 255
		if c == 0:
			break
		b.append(c)
	return b.get_string_from_ascii()


## Person and copy packed into the one number the sound wants.
static func _mark_of(who: int) -> int:
	return (who >> 16 & 0x7f) << 13 | who & 0x1fff


## Command 75: a noise out of a set, or a voice or shout that is a file of its own. Heard at a person, at a part of the room, or from a side.
func _noise(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	if a.size() < 3:
		return true
	var set_of := int(a[0]) >> 16 & 31
	var whose := int(a[0]) >> 21 & 7
	var who := scripts.actor(int(a[3]) if bits & 1 and a.size() > 3 else 0, r)
	var key := int(a[1])
	var rest := a.slice(3 + (1 if bits & 1 and bits >> 6 == 1 else 0))
	var at_node := ""
	if bits >> 6 == 1:
		if not has_figure(who):                              # hidden is enough: what he says is heard, and a noise as soon as he shows (Cmd75_Sound asks for the figure only)
			return true
		# Cmd75_Sound resolves the actor part before dispatching even a flat voice.
		at_node = _name(rest) if bits >> 1 & 3 == 1 else r.part if bits >> 1 & 3 == 2 else ""
		var w := _walker(who)
		if at_node and (not w or not w.moves or w.moves.numbered(at_node) < 0):
			return true
		if set_of != 31:
			key = key * 10000 + (who & 0xffff)
	elif set_of == 31:
		key += sound.group * 1000
	var mark := int(a[0]) >> 24 & 255 | whose << 28
	if whose == 1:
		mark |= (r.kind << 16 | r.number) << 8
	elif whose == 3 and bits >> 6 == 1:
		mark |= _mark_of(who) << 8
	if PortSound.KINDS.has(set_of):
		sound.say(PortSound.KINDS[set_of], key, int(a[2]) & 0xffff, mark)
		return true
	var place := Callable()
	var side := 64
	match bits >> 6:
		0:
			side = int(a[3]) & 0xffff if a.size() > 3 else 64
		1:
			place = func() -> Vector3: return PortSound.UNHEARD if _is_unheard(who) else _place_of(who, at_node)
		2:
			var called := _name(rest) if bits >> 1 & 3 == 1 else r.part if bits >> 1 & 3 == 2 else ""
			place = func() -> Vector3: return _part_place(called)
	var pitch := int(a[0]) & 0xffff
	sound.noise(set_of, int(a[1]), int(a[2]) & 0xffff, mark, place, side, pitch - 65536 if pitch > 32767 else pitch, int(a[2]) >> 16 & 0xffff, who)
	return true


## Command 79: from where things are heard. Bits 0 to 2: 1 the script's own person, 2 the one in the next word, 3 a part of the room, 4 the camera, 5 a place;
## bits 3 and 4: 1 the name of a part follows, 2 the script's own part; bit 6: only where that is now. The turn that follows a place is not read, as in the original.
func _ear(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> void:
	var how := bits & 7
	var who := scripts.actor(int(a[0]) if how == 2 and a else 0, r)
	var rest := a.slice(1 if how == 2 else 0)
	var called := _name(rest) if bits >> 3 & 3 == 1 else r.part if bits >> 3 & 3 == 2 else ""
	var at := Callable()
	match how:
		1, 2:
			at = func() -> Transform3D:
				var w := _walker(who)
				return _ear_of(_place_of(who, called), w.heading if w else 0.0)
		3:
			at = func() -> Transform3D: return _ear_of(_part_place(called), 0)
		5:
			if a.size() < 3:
				return
			var words := PackedByteArray()
			words.resize(12)
			for i in 3:
				words.encode_u32(4 * i, int(a[i]) & 0xffffffff)
			var there := _ear_of(Vector3(words.decode_float(0), words.decode_float(4), words.decode_float(8)), 0)
			at = func() -> Transform3D: return there
	sound.hear_from(at, bits & 0x40 != 0)


## An ear at a place of the room that looks along a heading (0 = along z), as a camera would stand there.
static func _ear_of(at: Vector3, heading: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -heading), Vector3(at.x, -at.y, -at.z) * 0.01)


## Where a part of the room is, "" = its middle.
func _part_place(called: String) -> Vector3:
	var i := motion._names.find(called) if motion else -1
	if i > 0 and motion.parts.has(i):
		motion.catch_up()
		return motion.parts[i].world.origin
	var m: Array = parts.get(called if called else "Root", [])
	return Vector3(m[3], m[7], m[11]) if m else Vector3.INF


## Is he hidden, off the list of who is on stage, or by a script's order less than half solid? Then nothing is heard that hangs on him (Sound_PlayAt). A colour that is made clear does not count, only the figure as a whole (command 32, bits 16 to 18).
func _is_unheard(who: int) -> bool:
	var a := _walker(who) as PortActor
	return has_figure(who) and (not has_model(who) or a != null and (not a.shown or a.staged <= 0 or a.paint != null and a.paint.value(PortPaint.WHOLE, 0, -1).x < 0.5))


## Where somebody is, or a part of him; INF = he is not there.
func _place_of(who: int, node := "") -> Vector3:
	var w := _walker(who)
	if not w or not has_model(who):
		return Vector3.INF
	var n := w.moves.numbered(node) if node else -1
	if n < 0 or n >= w._is.size():
		return w.at
	w.posed()
	var o: Vector3 = w._is[n].origin * 100
	return Vector3(o.x, -o.y, -o.z)


## 8 bits as a number with a sign.
static func _byte(x: int) -> int:
	x &= 255
	return x - 256 if x > 127 else x


## 16 bits as a number with a sign.
static func _short(x: int) -> int:
	x &= 0xffff
	return x - 65536 if x > 32767 else x


## Command 1c, the way in: a number, one of the variables of the script (1000 to 1009) or the door on whose floor he stands (1010).
## For a place without a number (1011 and above) that place is noted and the way in is 0 (Cmd1c_Return, Script_ResolvePlace).
func _note_way_in(way: int, r: PortScripts.Run) -> void:
	if way >= 1000 and way < 1010:
		way = r.vars[way - 1000]
	elif way == 1010:
		var w := _walker(r.who)
		ground.under(w.at if w else Vector3.INF)
		way = ground.word >> 16 & 255 if w and ground.word >= 0 else 0
	elif way > 1010:
		var spot := _spot(way, r)
		back_at = spot[0]
		back_turn = spot[1]
		way = 0
	way_in = way & 63


## Command 1c, bits 4 and 8: place (cm) and angles (radians, the middle one is where he looks), three numbers each. Only one of them given makes the other 0 (Cmd1c_Return).
func _note_place(w: PackedInt64Array, bits: int) -> void:
	if not bits & 12:
		return
	back_at = Vector3.ZERO
	back_turn = 0.0
	if bits & 4:
		back_at = Vector3(PortScripts.real(w[0]), PortScripts.real(w[1]), PortScripts.real(w[2]))
	if bits & 8:
		back_turn = PortScripts.real(w[4 if bits & 4 else 1])


## Where he comes in when no way in is noted: [place in cm, where he looks], else [] (Room_Start).
func noted_place() -> Array:
	return [] if way_in else [back_at, back_turn]


## A fight, the menu or saving: he comes back to where he stands now, by no way in (Fight_Enter, Program_ToMenu, SavePage_IsLoading).
func note_here() -> void:
	way_in = 0
	back_at = leader.at
	back_turn = leader.heading


## A fight takes everybody out of the room: whoever follows a plan of the day is noted where he stands, in whole cm and 4096ths of a turn, and his next figure begins there.
## So who was walking goes on from that place, instead of beginning at a point of his way (Fight_Enter, step 2; Person_EnterLeave; Cmd2a_Walk). Copies are not noted.
func note_stands() -> void:
	for one: One in ones.values():
		if one.actor and one.number and one.id > 1 and one.id <= PEOPLE:
			var at := one.actor.at
			one.put_at = [Vector3(int(at.x), int(at.y), int(at.z)), int(4096 * wrapf(one.actor.heading, -PI, PI) / TAU) * TAU / 4096] if Vector3i(at) != Vector3i.ZERO else []


## A numbered place: [where, which way]; the middle of the room for one that is not there.
func _spot(n: int, r: PortScripts.Run) -> Array:
	var s := _known_spot(n, r)
	return s if s else [Vector3.ZERO, 0.0]


## The same, [] = there is no such place (Script_ResolvePlace 002c7550).
func _known_spot(n: int, r: PortScripts.Run) -> Array:
	if n >= 1000 and n < 1010:
		n = r.vars[n - 1000]
	if n == 1010:                                        # the door he stands at
		var w := _walker(r.who)
		if w:
			ground.under(w.at)
			var door := ground.word >> 16 & 255
			var beside := ground.entry(250 + door)
			return beside if beside else ground.entry(door)
		return []
	if n == 1011:
		return [r.place, r.turn.y]
	if n == 1013:                                        # the two exchanged (Script_ResolvePlace)
		return [r.turn, r.place.y]
	return ground.entry(n)


## How a numbered place is tilted, or the one a variable of the script names. The other numbers (1010 to 1013) no script asks for in this way.
func _tilt_of(n: int, r: PortScripts.Run) -> Vector3:
	return ground.tilt(r.vars[n - 1000] if n >= 1000 and n < 1010 else n)


## [where, which way it is turned, words used], the turn of a part behind them; [] = there is nobody (Script_ReadPoint).
## kind 0 is whose script it is, not the one who is moved. part_of: 1 a part of him or of the room is named, 2 the one the script belongs to.
func _point(kind: int, w: PackedInt64Array, part_of: int, r: PortScripts.Run) -> Array:
	match kind:
		0, 1, 2:
			var used := 1 if kind == 1 else 0
			var called := _name(w.slice(used)) if part_of == 1 else r.part if part_of == 2 else ""
			used += 4 if part_of == 1 else 0
			if kind == 2:
				var m: Array = parts.get(called if called else "Root", [])
				return [Vector3(m[3], m[7], m[11]), 0.0, used, Basis(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10]))] if m else [Vector3.ZERO, 0.0, used]
			var o := _walker(scripts.actor(int(w[0]), r) if kind == 1 else r.who)
			if not o:                                    # nobody there: the original reckons with 0, 0, 0
				return [Vector3.ZERO, 0.0, used]
			var on := o as PortActor
			if not called and not (on and on.hung_on):
				return [o.at, o.heading, used]
			var n := o.moves.numbered(called) if called else 0
			if n < 0 or n >= o._is.size():
				return [o.at, o.heading, used] if n >= 0 else [Vector3.ZERO, 0.0, used]
			if on:
				on.posed()
			var t: Transform3D = o._is[n]
			const FLIP := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
			return [Vector3(t.origin.x, -t.origin.y, -t.origin.z) * 100, 0.0, used, FLIP * t.basis * FLIP]
		3: return _spot(int(w[0]) & 0xffff, r) + [1]
		4: return [Vector3(PortScripts.real(int(w[0])), PortScripts.real(int(w[1])), PortScripts.real(int(w[2]))), 0.0, 3]
	return []


## Command 23: a movement by number, w[1] with its place in the top byte (0 = the usual one from now on). A bit for each number that follows: 2 length of the glide, 4 where it starts (then without the glide), 8 where it ends, hex 10 speed, hex 20 how often; hex 40 or 80 lays it over the one that runs (Cmd23_Motion).
## Scripts have their turn before the movements (World_Update), so one ordered here stands at its start in this round, while a camera ordered with it has made its first step.
## A script beside his own movement runs behind that step: nothing more to wait for.
func _motion(p: PortActor, bits: int, w: PackedInt64Array, r: PortScripts.Run) -> void:
	if w.size() < 2:
		return
	var number := int(w[1]) & 0xffffff
	var in_place := int(w[1]) >> 24
	var k := 2
	var glide := 0.0
	var from := 0.0
	var speed := 1.0
	var times := 0
	var until := 0.0
	if bits & 2 and k < w.size():
		glide = PortScripts.real(int(w[k]))
		k += 1
	if bits & 4 and k < w.size():
		from = PortScripts.real(int(w[k]))
		glide = 0
		k += 1
	if bits & 8 and k < w.size():
		until = PortScripts.real(int(w[k]))
		k += 1
	if bits & 16 and k < w.size():
		speed = PortScripts.real(int(w[k]))
		k += 1
	if bits & 32 and k < w.size():
		times = PortScripts.signed(int(w[k]))
	if number >= 0x26de and number <= 0x26e7:
		number = r.vars[number - 0x26de] & 0xffff
	if bits >> 6:
		var laid := (in_place - 1) * PortMoves.SET + number
		if in_place and p.moves.has(laid):
			p.moves.lay_over(laid, glide, from, until, times, speed)
		elif in_place == OWN_PLACE + 1 and p.moves.own_laid and p.moves.own_laid.has(number):
			p.moves.end_second()
			p.moves.own_laid.play(number, from, until, times, speed)
		else:
			lack("movement %d of place %d laid over" % [number, in_place - 1])
		return
	if in_place == 0:
		if int(w[0]) & 1:
			p.usual_now(number, glide, speed, int(w[0]) & 2 != 0, int(w[0]) & 4 != 0)
		else:
			p.usual(number, speed, true, false, int(w[0]) & 2 != 0, int(w[0]) & 4 != 0)
			if glide:
				p._glide_once = glide
		p.motion_speed = speed                           # at once, also of an ordered one that runs to its end before (Cmd23_Motion)
	else:
		if not p.moves.has((in_place - 1) * PortMoves.SET + number):
			lack("movement %d of set %s of %d" % [number, p.moves.sets.get(in_place - 1, "in place %d" % (in_place - 1)), p.id & 0xffff])
			if p.moves.sets.has(in_place - 1):           # an empty place says only that the scene before this one was not played
				p.refuse()
			return
		var more := {from = from, until = until, speed = speed, alone = int(w[0]) & 0x20 != 0}
		if int(w[0]) >> 18 & 1:                          # the script beside the movement gets the variables, the place and the part of this one
			more.vars = r.vars.duplicate()
		if int(w[0]) >> 19 & 1:
			more.place = r.place
		if int(w[0]) >> 17 & 1:
			more.part = r.part
		var before := p.moves.begun
		p.play((in_place - 1) * PortMoves.SET + number, glide, from, times, int(w[0]) & 1 != 0, int(w[0]) & 2 != 0, int(w[0]) & 4 != 0, more)
		p.moves.fresh = p.moves.begun != before and not (r.kind == PortBeside.KIND and r.who == p.id)


## Who follows comes behind the one he follows, so that he sees where that one went in this round (Mover_Follow).
func _behind(who: int, whom: int) -> void:
	var order := ones.keys()
	if ones.has(who) and order.find(who) < order.find(whom):
		var one: One = ones[who]
		ones.erase(who)
		ones[who] = one
		One.changes += 1                                 # the order is another one


## Where he has to look to see a place or somebody, asked anew every round; NAN = he stands there. An empty one: nothing that could move.
static func _goal_of(p: PortActor, what: int, at: Vector3, other: PortJack, more: float, turned_with: bool) -> Callable:
	if what in [0, 2, 3]:
		return func() -> float: return atan2(at.x - p.at.x, at.z - p.at.z) + more if Vector2(at.x - p.at.x, at.z - p.at.z).length() > 0.01 else NAN
	if not what in [1, 9] or not other:
		return Callable()
	var beside := at - other.at                          # where he looks may lie beside them
	var turned := other.heading
	return func() -> float:
		var spot := other.at + (beside.rotated(Vector3.UP, other.heading - turned) if turned_with else beside)
		return other.heading + more if what == 9 else atan2(spot.x - p.at.x, spot.z - p.at.z) + more if Vector2(spot.x - p.at.x, spot.z - p.at.z).length() > 0.01 else NAN


## Command 3a: a part of somebody goes with a part of somebody else (Cmd3a_ActorTie).
func _tie(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	if bits >> 1 & 3 == 2 or bits >> 4 & 3 == 2 or int(a[0]) >> 21 & 0x13:
		return false                                     # parts named by the script itself, a turn, heights from the ground: nobody uses them
	var k := 1
	var one := _one(scripts.actor(int(a[k]), r) if bits & 1 else r.who)
	k += bits & 1
	var own := ""
	if bits >> 1 & 3 == 1:
		own = _name(a.slice(k))
		k += 4
	var whom := scripts.actor(int(a[k]) if bits & 8 else 0, r)
	k += bits >> 3 & 1
	var theirs := ""
	if bits >> 4 & 3 == 1:
		theirs = _name(a.slice(k))
		k += 4
	if not one or not one.actor:
		return true
	one.actor.ties.erase(int(a[0]) & 255)
	if int(a[0]) >> 8 & 255 == 0:
		one.actor.ties[int(a[0]) & 255] = [own, whom, theirs, Vector3(_real(a, k), _real(a, k + 1), _real(a, k + 2)) if int(a[0]) >> 19 & 1 else Vector3.ZERO, int(a[0]) >> 20 & 1 == 1]
	return true


## The angle from his place up to another one, below 0 = down; heights grow downwards.
static func _up_to(p: PortActor, at: Vector3) -> float:
	return atan2(p.at.y - at.y, Vector2(at.x - p.at.x, at.z - p.at.z).length())


## Command 2d: where he looks, with body or head (bit 200): at somebody, a part of the room, a place, an angle, along his way. false = a kind that is not here (Head_LookAt, Turner_FacePersonB).
## No script of a scene, a room or a plan takes over the turn of a named part (kind 9 with a name). Those of the things Jack uses in a fight do, and those of the swords of Nyx: thing_show.gd, kept.gd.
func _look(p: PortActor, bits: int, w: PackedInt64Array, r: PortScripts.Run) -> bool:
	var how := int(w[0])
	var head := how & 0x200 != 0
	if how >> 16 & 0xffff == 0:
		if not head and p is PortBeast:
			(p as PortBeast).halt()
		elif not head:
			p.look_away()
		elif p.face:
			p.face.straight(false)                       # the mark that a script moves it is gone, and without it the head is there at once (Head_Update)
		return true
	if not head and how & 15 == 7:                       # along his own way (Turner_FacePersonB)
		var turns_by := 1 + (how >> 6 & 1) + (how >> 7 & 1) + (how >> 8 & 1)
		p.keep_looking(p.along_his_way, -1 if how >> 16 & 0xffff == 0xffff else how >> 16 & 0xffff, _real(w, turns_by) if how & 0x1000 else 0.0, how >> 4 & 3 == 0, maxf(0, _real(w, turns_by + 1)) if how & 0x1000 else -1.0)
		return true
	var k := 1
	var by := Vector3.ZERO                               # angles added; they also say about which axes he turns
	for i in 3:
		if how >> i + 6 & 1:
			by[i] = _real(w, k)
			k += 1
	var fast := 0.0
	var duration := -1.0
	if how & 0x1000:
		duration = maxf(0, _real(w, k + 1))
		fast = _real(w, k)
		k += 2
	var what := how & 15
	var angle := p.heading
	var at := Vector3.INF
	var other: PortJack
	var beside := Vector3.ZERO                           # how far beside somebody the head looks (Head_SetOffset)
	if what in [1, 2, 9, 10]:
		var part_of := ""
		if bits >> 2 & 3 == 1:
			part_of = _name(w.slice(k))
			k += 4
		var offset := Vector3.ZERO
		if how & 0x400:
			offset = Vector3(_real(w, k), _real(w, k + 1), _real(w, k + 2))
			k += 3
		if what in [2, 10]:
			var m: Array = parts.get(part_of, [])
			if not m:                                    # no such part: he goes on looking as he did
				return true
			at = Vector3(m[3], m[7], m[11]) + offset
			angle = atan2(m[2], m[10])
		else:
			other = _walker(scripts.actor(int(w[k]) if bits & 2 and k < w.size() else 0, r))
			if not other:
				return true
			at = other.at + (offset.rotated(Vector3.UP, other.heading) if how & 0x800 and not head else offset)
			angle = other.heading
			beside = offset
	match what:
		0:
			at = Vector3(_real(w, k), _real(w, k + 1), _real(w, k + 2))
		3, 11:
			var spot := _spot(int(w[k]) & 0xffff, r)
			at = spot[0]
			if how & 0x400:
				var offset := Vector3(_real(w, k + 1), _real(w, k + 2), _real(w, k + 3))
				at += offset.rotated(Vector3.UP, spot[1]) if how & 0x800 else offset
			angle = spot[1]
		8:
			var to := Vector3.ZERO
			for i in 3:
				if how >> i + 6 & 1:
					to[i] = _real(w, k)
					k += 1
			by += to
			angle = 0
		6:
			return false                                     # as the stick says
		7:
			return true                                      # along his own way: every walk turns him so
	var way := how >> 4 & 3
	if head:
		if not p.face:
			return true
		if what in [0, 1, 2]:
			var rounds := -1.0 if how >> 16 & 0xffff == 0xffff else float(how >> 16 & 0xffff)
			var walker := other as PortActor
			var with_him := bits >> 11 & 1 != 0              # the offset is meant in his own axes
			p.face.look((func() -> Vector3: return walker.head_at() + (beside.rotated(Vector3.UP, walker.heading) if with_him else beside)) if walker else (func() -> Vector3: return at), way & 1 == 1, rounds)
			p.face.aside(Vector2(by.x, by.y))
		elif what == 8:
			p.face.turn(Vector2(by.x, by.y), way & 1 == 1)
		elif what == 15:
			p.face.straight()
		return true
	if p is PortBeast and (p as PortBeast).free:
		if what == 15 and how & 0x1c0 == 0x40:           # nose up, and off he flies
			(p as PortBeast).rise(by.x)
			return true
		(p as PortBeast).level()
	if what == 8 and p.id & 0xffff >= 1000:              # a thing can be turned any way
		p.lean = Vector3(by.x if how & 0x40 else p.lean.x, 0, by.z if how & 0x100 else p.lean.z)
	var way_there := -1.0 if way == 1 else float(way > 1) * (how >> 16 & 0xffff)      # rounds, 0 = at once
	var tilt := Vector3.ZERO                             # of a person; things have theirs in `lean`
	if p.id & 0xffff < 1000:
		tilt = Vector3(by.x, 0, by.z)
		if what == 15:                                   # as he is turned now
			tilt += p._tilt
		if what == 11:                                   # as that place is turned, about the axes the bits name
			var there := _tilt_of(int(w[k]) & 0xffff, r)
			tilt += Vector3(there.x if how & 0x40 else 0.0, 0, there.z if how & 0x100 else 0.0)
	if not how & 0x80:                                   # not about the upright axis
		if how & 0x140:
			p.tilt_to(tilt, way_there, way == 3)
		return true
	if what in [0, 1, 2, 3]:
		if Vector2(at.x - p.at.x, at.z - p.at.z).length() < 0.01:
			return true
		angle = atan2(at.x - p.at.x, at.z - p.at.z)
		if how & 0x40:                                   # up or down towards it as well (Angles_LookAt 001eaee0)
			tilt.x += _up_to(p, at)
	angle += by.y
	if p is PortBeast and (p as PortBeast).free and what == 1 and how & 0x40 and way == 0:
		(p as PortBeast).face_whole(_up_to(p, at) + by.x, angle)
		return true
	if p is PortBeast and (p as PortBeast).free:
		var goal := _goal_of(p, what, at, other, by.y, how & 0x800 != 0)
		(p as PortBeast).face_to(goal if goal.is_valid() else func() -> float: return angle, way, how >> 16 & 0xffff, fast, duration)
		return true
	var goal := _goal_of(p, what, at, other, by.y, how & 0x800 != 0)
	if way == 1 and duration >= 0 and (not goal.is_valid() or how >> 16 & 0xffff == 1):
		p.keep_looking(func() -> float: return angle, 1, fast, false, duration)
		p.tilt_to(tilt, way_there)
		return true
	if how >> 16 & 0xffff > 1 and way < 2 and goal.is_valid():      # he keeps looking there, wherever the two go
		p.keep_looking(goal, -1 if how >> 16 & 0xffff == 0xffff else how >> 16 & 0xffff, fast, way == 0, duration)
		p.tilt_to(tilt, way_there)
		if what == 1 and how & 0x40:
			p.leans_to = func() -> float: return _up_to(p, other.at) + by.x
		return true
	var rounds := 0.0
	if way == 1:
		rounds = maxf(absf(wrapf(angle - p.heading, -PI, PI)) / fast, 1) if fast > 0 else -1.0
	elif way > 1:
		rounds = how >> 16 & 0xffff
	p.turn_to(angle, rounds, way == 3)                   # 3 begins and ends softly
	p.tilt_to(tilt, way_there, way == 3)
	return true


## First turn parameter after the optional neck shares and head limits.
static func _turn_index(w: PackedInt64Array) -> int:
	var how := int(w[0])
	var k := 1
	if how & 1 and w.size() > 1:
		k += 1 + (int(w[1]) & 7)
	for bit: int in [2, 4, 8, 0x10]:
		if how & bit:
			k += 1
	return k


## Word k as a number with a fraction, 0 if there is none.
static func _real(w: PackedInt64Array, k: int) -> float:
	return PortScripts.real(int(w[k])) if k < w.size() else 0.0

