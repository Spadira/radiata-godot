extends SceneTree
## When each of the 28 keepers sells and where, over a whole day in steps of five minutes, and when he answers nobody:  --headless -s port/keeper_hours_check.gd [-- WHO WHO ..]
## The hours were read from the scripts of the original. A keeper sells while the number of what he is doing (value 11 hex, set by the script of his part of the day) is one that his talk script
## has a shop for; in the last minutes before he goes most of them are deaf (manner 3). Each part of his day is entered once, then every five minutes are laid beside the hours below.
## Then the shop of Keane and Marsha, which is shut while the two quarrel.

const STEP := 5                    # minutes
const DEAF := 3                    # manner: answers neither a word nor a kick
const UNSET := 77                  # a number no script sets
const SIDE := 0x305                # flag, 2 bits: the side of the story; 2 = nonhumans
const FORT := 0x29e                # flag: the shops stand in Fort Helencia
const QUARREL := 0x11a1            # flag: Keane and Marsha quarrel
const KEEPERS := [                 # person, plan, numbers of what he is doing that sell, hours and room he sells, hours and room he is deaf in though the number is right
	[112, 1, [2], "7:10-20:00 214", ""],  # Warc
	[112, 2, [1], "0:00-24:00 214", ""],  # Warc
	[113, 1, [4, 7], "6:40-12:00 2aa, 14:00-19:00 2aa, 20:00-21:00 2aa", "21:00-21:05 2aa"],  # Robin
	[115, 1, [4], "10:00-20:50 215", "20:50-20:55 215"],  # Jasmine
	[115, 2, [], "", ""],  # Jasmine
	[116, 1, [2], "8:00-19:50 2ac", "19:50-19:55 2ac"],  # Camuse
	[117, 1, [2], "5:35-17:50 2e6", "17:50-17:55 2e6"],  # Lantana
	[119, 1, [2, 4], "1:50-12:00 3ae, 14:00-22:00 3ae", ""],  # Rose
	[120, 1, [3], "8:00-20:00 3b0", ""],  # Josef
	[124, 1, [4], "8:35-19:00 235", ""],  # Freija
	[125, 1, [2], "6:10-22:50 239", "22:50-22:55 239"],  # Nask
	[126, 1, [2], "3:55-21:00 237", "21:00-21:05 237"],  # Cherie
	[130, 1, [2], "5:15-19:55 367", "19:55-20:00 367"],  # Lunbar
	[131, 1, [2], "5:00-21:50 370", "21:50-21:55 370"],  # Sonia
	[133, 1, [2], "7:40-18:50 304", "18:50-18:55 304"],  # Brood
	[134, 1, [8], "2:10-10:00 365", "10:00-10:10 365"],  # Garbella
	[136, 1, [4], "7:05-16:55 320", "16:55-17:00 320"],  # Thyme
	[165, 1, [2], "7:00-19:00 19", ""],  # Vladimir
	[165, 5, [1], "3:05-23:00 133", ""],  # Vladimir; with number 2 only during two stories
	[165, 2, [], "", ""],  # Vladimir
	[166, 1, [2], "2:00-22:00 18", ""],  # Yevgeni
	[183, 1, [4], "0:00-2:50 f4, 11:05-15:50 f4, 17:00-21:55 f4, 23:05-24:00 f4", "2:55-3:00 f4, 11:00-11:05 f4, 15:50-16:00 f4, 21:55-22:00 f4, 23:00-23:05 f4"],  # Pitt
	[186, 1, [4], "8:00-22:00 f3", "22:00-22:05 f3"],  # Keane
	[186, 5, [2], "4:20-22:00 134", ""],  # Keane
	[186, 3, [], "", ""],  # Keane
	[186, 2, [], "", ""],  # Keane
	[195, 1, [2], "3:10-20:50 106", "20:50-21:00 106"],  # Marsha
	[195, 4, [1], "0:00-24:00 106", ""],  # Marsha
	[195, 5, [1], "0:00-24:00 135", ""],  # Marsha
	[195, 3, [], "", ""],  # Marsha
	[195, 2, [], "", ""],  # Marsha
	[212, 1, [1, 3, 5], "0:00-4:00 7a, 7:50-12:00 7a, 15:50-20:00 7a", ""],  # Gabe
	[214, 1, [1, 3, 4], "0:00-24:00 7a", ""],  # Goo; only for a friend
	[215, 1, [4], "9:00-16:00 79", "16:00-16:10 79"],  # Donkey
	[222, 1, [2], "6:00-22:00 128", ""],  # Marco; with 1 and 3 only while he waits for the book
	[222, 2, [], "", ""],  # Marco
	[224, 1, [2], "7:00-21:00 129", ""],  # Danny; only for a friend, one day in three
	[224, 2, [], "", ""],  # Danny
	[224, 3, [], "", ""],  # Danny
	[295, 1, [2], "4:15-9:30 50, 10:20-20:00 40", "9:30-9:35 50, 20:00-20:05 40"],  # Mint
	[299, 1, [1], "0:00-24:00 aa", ""],  # Theresa
	[299, 2, [1], "0:00-24:00 aa", ""],  # Theresa
	[304, 1, [2], "2:20-22:00 4f", ""],  # Louis
	[304, 2, [2], "0:00-24:00 8", ""],  # Louis
	[304, 3, [2], "0:00-24:00 13a", ""],  # Louis
]

var wrong := 0                     # what failed
var _cases := 0                    # and how many were tried
var field: PortField               # the game, its rounds made by hand


## The engine calls it at the start.
func _initialize() -> void:
	_go()


## One line of the result. Counts the wrong ones.
func tell(what: String, got: Variant, want: Variant) -> void:
	var right: bool = str(got) == str(want)
	_cases += 1
	wrong += int(not right)
	print("%s  %s: %s%s" % ["right" if right else "WRONG", what, got, "" if right else ", should be %s" % [want]])


## From the first keeper to the last; it ends the program itself.
func _go() -> void:
	await process_frame
	PortField.silent = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(data, Mods.new("", true), "a3", 1)
	field.hand_out()
	_rounds(60)
	var only := OS.get_cmdline_user_args()
	for k: Array in KEEPERS:
		if not only or str(k[0]) in only:
			_day(k)
			await process_frame
	if not only or "186" in only:
		_quarrel()
	print(preload("res://port/verdict.gd").line("keeper_hours_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## So many rounds of the game.
func _rounds(n: int) -> void:
	for i in n:
		field._physics_process(1.0 / 60)


## "4:15"
static func _hour(minute: int) -> String:
	return "%d:%02d" % [minute / 60, minute % 60]


## His day from its beginning up to this minute.
func _set_minute(one: PortPeople.One, minute: int) -> void:
	var s := field.state
	s.clock = s.clock / PortState.DAY * PortState.DAY + minute * PortPeople.MINUTE
	field.people._leave(one)
	one.plan.pc = 3
	one.ends = 0
	field.people._catch_up(one)


## What a part of his day comes to when Jack walks in: [the number, does he answer nobody].
func _part(one: PortPeople.One) -> Array:
	var p := field.people
	if one.room <= 0:
		return [UNSET, false]
	p.set_value(one.id, 0x11, UNSET)                     # before he comes: his script begins with the room
	field.enter("%x" % one.room, 1)
	field.state.party.assign([[1, 0]])
	var part := [one.kind, one.piece]
	var got := [UNSET, false]
	for i in 1200:
		_rounds(1)
		if [one.kind, one.piece] != part:                # who has packed up goes on to the next part before its hour
			break
		got = [p.value(one.id, 0x11), one.calm == DEAF]
		if i > 20 and got[0] != UNSET and not got[1]:    # some are deaf only while they get ready
			break
	return got


## The hours in which this holds, as text: "4:15-9:30 50, 10:20-20:00 40".
static func _spans(of: Array) -> String:
	var lines := PackedStringArray()
	var from := 0
	for i in of.size() + 1:
		if i == of.size() or of[i] != of[from]:
			if of[from]:
				lines.append("%s-%s %s" % [_hour(from * STEP), _hour(i * STEP), of[from]])
			from = i
	return ", ".join(lines)


## One keeper with one of his plans.
func _day(k: Array) -> void:
	var one: PortPeople.One = field.people.ones[k[0]]
	one.weight = 0
	field.people.give_plan(one, k[1], 0)
	if not one.plan:
		tell("%d has plan %d" % [k[0], k[1]], false, true)
		return
	var parts := {}                                      # room, kind and piece -> what came of it
	var sells := []                                      # for each step the room, "" = he does not
	var deaf := []
	for i in 24 * 60 / STEP:
		_set_minute(one, i * STEP + 1)
		var part := [one.room, one.kind, one.piece]
		if not parts.has(part):
			parts[part] = _part(one)
			if one.kind == 2 and parts[part][0] == UNSET:
				print("       %d, plan %d, %s: part %s sets no number" % [k[0], k[1], _hour(i * STEP), part])
		var got: Array = parts[part]
		var there := "%x" % one.room if one.room >= 0 and int(got[0]) in k[2] else ""
		sells.append("" if got[1] else there)
		deaf.append(there if got[1] else "")
	var name_of := "%s (%d), plan %d" % [PortMenu.name_of(field.data, k[0]), k[0], k[1]]
	tell("%s sells" % name_of, _spans(sells), k[3])
	tell("%s is deaf" % name_of, _spans(deaf), k[4])


## Keane and Marsha: the night gives both the plan of the quarrel, the first night after it their shops.
func _quarrel() -> void:
	var s := field.state
	var p := field.people
	s.set_flag(SIDE, 2, 2)
	s.set_flag(FORT, 0, 1)
	s.vars[3] = 0                                        # no scene of the story holds the days back
	for quarrel in [1, 0]:
		s.set_flag(QUARREL, 0, quarrel)
		p.days.new_day()
		p.begin_day()
		for who in [186, 195]:
			var one: PortPeople.One = p.ones[who]
			tell("%d: plan with%s the quarrel" % [who, "" if quarrel else "out"], one.number, 3 if quarrel else 5)
			if quarrel and one.plan:
				_set_minute(one, 12 * 60)
				tell("%d: and he stands in" % who, "%x" % one.room, "134")
