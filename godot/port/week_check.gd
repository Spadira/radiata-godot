extends "res://port/friends_play_check.gd"
## Where everybody is on the days after real nights: godot --headless -s port/week_check.gd -- [DAYS] [STAGE] [control]
## One game runs on, round by round, through midnights while Jack walks, a night in bed, and saving and loading in between. At 48 times of each day a second game, loaded from the first at the
## beginning of that day, works out the same day afresh from the plans. Whoever is in another room in both of two times on end is named: a minute late is no fault, half an hour is.
## Jack goes to another room every hour. STAGE: 0 a new game, 1 before the choice of sides, 2 the end of the human side, 3 the end of the others. control: the second game is two hours ahead; then many have to be named.

const HALF := PortState.HOUR / 2
const HOME := "a3"
const ROOMS := ["a3", "bf", "9f", "1f5", "a0", "6e", "28b", "234", "1fa", "2a8"]      # where he goes in turn

var other: PortField               # works the days out afresh
var ahead := 0                     # so much later is it there, for the control
var alone := 0                     # looks in which somebody was elsewhere just once


## Runs the days.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	Room.bare = true
	var args := OS.get_cmdline_user_args()
	var days := int(args[0]) if args else 4
	var stage := int(args[1]) if args.size() > 1 else 0
	ahead = 2 * PortState.HOUR if "control" in args else 0
	if await open(HOME, 1, [], 22.0, 5):
		var marks: Array = [[], PortFriendRobot.MARKS, PortFriendRobot.MARKS + PortFriendRobot.HUMAN, PortFriendRobot.MARKS + PortFriendRobot.OTHER][stage]
		for m: int in marks:
			field.state.flags[m] = 1
		field.state.set_flag(SIDE, 2, maxi(stage - 1, 0))
		for day in days:
			await _one_day(day)
	print(preload("res://port/verdict.gd").line("week_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Loads a game into a field of its own.
func _load(d: Dictionary, replace := false) -> PortField:
	var loaded := PortSave.go_on(root, d, data, field.mods, field if replace else null)
	if loaded:
		loaded.set_physics_process(false)  # play() advances the clock by hand.
	else:
		tell("day snapshot loads", false, true)
	return loaded


## The night that leads to this day, then the day until ten in the evening.
func _one_day(day: int) -> void:
	var s := field.state
	var before := s.clock / PortState.DAY
	match day % 3:
		0: await play(20000, func() -> bool: return s.clock / PortState.DAY != before)      # nobody goes to bed
		1:
			field.people.days.wake(0x0700, 1)                                                 # the bed, with its scene
			await play(4000, func() -> bool: return s.clock / PortState.DAY != before and field.people.days.night == 0)
		2:                                                                                   # in the middle of the evening the game is saved and loaded, then midnight
			var loaded := _load(JSON.parse_string(JSON.stringify(PortSave.take(field))), true)
			if not loaded:
				return
			field = loaded
			s = field.state
			await play(20000, func() -> bool: return s.clock / PortState.DAY != before)
	await play(5)
	var kind: String = ["midnight", "bed", "loaded, midnight"][day % 3]
	tell("%s: one day later" % kind, s.clock / PortState.DAY, before + 1)
	other = _load(JSON.parse_string(JSON.stringify(PortSave.take(field))))
	if not other:
		return
	var last := {}                    # who was elsewhere the time before
	var asked := 0
	var apart := {}                   # person -> [times]
	var plans := 0
	for one: PortPeople.One in field.people.ones.values():
		var twin: PortPeople.One = other.people.ones.get(one.id)
		if twin and (twin.number != one.number or twin.weight != one.weight):
			plans += 1
			print("     %d has plan %d/w%d, afresh %d/w%d" % [one.id, one.number, one.weight, twin.number, twin.weight])
	var began: int = s.second() / HALF + 1
	for n in range(began, 48):
		await play(20000, func() -> bool: return s.second() >= n * HALF)
		other.state.clock = s.clock + ahead
		other.people.begin_day()
		var now := {}
		for one: PortPeople.One in field.people.ones.values():
			var twin: PortPeople.One = other.people.ones.get(one.id)
			if one.id > 304 or not twin or one.guest or not one.plan:
				continue
			asked += 1
			if one.room != twin.room:
				now[one.id] = [one.room, twin.room, one.kind, one.piece]
				if last.has(one.id):
					apart.get_or_add(one.id, []).append("%d:%02d in %x, afresh %x" % [n / 2, n % 2 * 30, maxi(one.room, 0), maxi(twin.room, 0)])
				else:
					alone += 1
		last = now
		if n % 2 == 0 and not field.state.flags[0] and not field.people.leaving and not field._busy:
			field.enter(ROOMS[n / 2 % ROOMS.size()], 1)
		if n == 43:
			break
	tell("   the saved game keeps the plan of everybody", plans, 0)
	tell("   nobody is elsewhere for half an hour or more, %d looks, %d of them late for once" % [asked, alone], apart.size(), 0)
	for who: int in apart:
		print("       %d, plan %d: %s" % [who, field.people.ones[who].number, apart[who].slice(0, 6)])
	other.queue_free()
