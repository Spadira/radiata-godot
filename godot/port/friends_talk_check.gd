extends SceneTree
## Talks that give or take something for good, played from their beginning with what a player has and once without it: godot --headless -s port/friends_talk_check.gd -- [told]
## Who becomes a friend at all stands in recruit_check.gd.

const WAR := 0x418                 # a mark of the story behind the choice, side 1

var robot := PortFriendRobot.new()  # goes the ways
var wrong := 0                      # how many lines differ
var told := false                   # are all talks printed?


## Begins; the rest is _go().
func _initialize() -> void:
	_go()


## Every talk, one after the other.
func _go() -> void:
	await process_frame
	told = "told" in OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	Room.bare = true
	var field := PortField.new()
	root.add_child(field)
	field.start(data, Mods.new("", true), "a3", 1)
	robot.take(field)
	var s := field.state
	_way("Franklin with a woman beside him", 49, ["party 45", "talk 49", "talk 49"], 0, 0x3fd)
	tell("is a friend", robot.friend(49), true)
	_way("Franklin with a man beside him", 49, ["party 27", "talk 49", "talk 49", "talk 49"], 0, 0x3fd)
	tell("is a friend", robot.friend(49), false)
	_way("Paul with a woman beside him", 103, ["party 45", "talk 103", "talk 103"])
	tell("is a friend", robot.friend(103), true)
	_way("Paul alone with Jack", 103, ["talk 103", "talk 103", "talk 103"])
	tell("is a friend", robot.friend(103), false)
	_way("Martinez gets a record he likes", 198, ["talk 198", "talk 198", "give 723", "talk 198 : 1,723", "night", "talk 198"])
	tell("is a friend", robot.friend(198), true)
	tell("the record is his", field.people.days.count(1, 723), 0)
	_way("Martinez gets a record he does not like", 198, ["talk 198", "talk 198", "give 760", "talk 198 : 1,760", "night", "talk 198"])
	tell("is a friend", robot.friend(198), false)
	for n: int in [925, 929, 933]:
		_way("Thyme buys thing %d" % n, 136, ["give %d 2" % n, "money 1000", "talk 136 at 14:00 : 1"], 1, WAR)
		tell("money", field.people.value(1, 6), 1200)
		tell("Jack has it", field.people.days.count(1, n), 0)
	_way("Thyme buys the only piece, and has nothing to buy the next time", 136, ["give 925 1", "money 1000", "talk 136 at 14:00 : 1", "talk 136 : 1", "talk 136 : 1"], 1, WAR)
	tell("money", field.people.value(1, 6), 1100)
	tell("Jack has it", field.people.days.count(1, 925), 0)
	_way("Thyme has nothing to buy", 136, ["talk 136 at 14:00", "money 1000", "talk 136 : 1"], 1, WAR)
	tell("money", field.people.value(1, 6), 1000)
	_way("Few, a friend by now, buys three pieces", 184, ["friends 184", "give 894 3", "money 1000", "talk 184", "talk 184 : 1"], 2, 0x416)
	tell("money", field.people.value(1, 6), 1300)
	tell("Jack has it", field.people.days.count(1, 894), 0)
	robot.act("talk 184 : 1")
	robot.act("talk 184 : 1")
	tell("money after two more talks", field.people.value(1, 6), 1300)
	_way("Few is told no", 184, ["friends 184", "give 894 3", "money 1000", "talk 184", "talk 184 : 2"], 2, 0x416)
	tell("money", field.people.value(1, 6), 1000)
	tell("Jack has it", field.people.days.count(1, 894), 3)
	_way("Caesar is won with Gareth and Aldo beside him, who are seen only while they speak", 14, ["flag 11e0", "party 17 22", "talk 14 at 19:00"], 0, 0x417)
	var seen := []
	field.people.message.sound = null
	robot.watch = func() -> void:
		for who: int in [17, 22]:
			if _here(who) and not who in seen:
				seen.append(who)
	robot.act("talk 14 at 19:00")
	robot.watch = Callable()
	seen.sort()
	tell("is a friend", robot.friend(14), true)
	tell("they are there to speak, far out of sight", seen, [17, 22])
	tell("they still stand there", [_here(17), _here(22)], [false, false])
	robot.begin(0, 0x3f5, [])
	print("Marietta: three figures stand with her until it is dark")
	seen.clear()
	robot.watch = _note.bind(seen, [2105, 2106])
	robot.act("night")
	robot.act("room 295 at 10:00")
	tell("so many are seen, one after the other", seen, [3, 0])
	tell("is a friend", robot.friend(47), true)
	robot.begin(0, 0x417, [0x11e0])
	print("David at 22:05: what he has in his hands is gone when he is done, he stays")
	robot.watch = Callable()
	robot.hour("22:05")
	seen.clear()
	robot.watch = _note.bind(seen, [3014, 3017])
	robot.act("room 1fc")
	robot.play(60)
	tell("so many are seen, one after the other", seen, [2, 0])
	tell("he is still there", _here(25), true)
	robot.watch = Callable()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A game in which these conditions hold, and the orders in it.
func _way(what: String, _who: int, orders: Array, side := 0, mark := 0x3f5) -> void:
	print(what)
	robot.begin(side, mark, [])
	for order: String in orders:
		if not robot.act(order):
			tell("'%s' is done" % order, false, true)
	if told:
		for line: String in robot.log:
			print("      ", line)


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("  %s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## Does this one stand in the room, to be seen?
func _here(who: int) -> bool:
	var one: PortPeople.One = robot.field.people.ones.get(who)
	return one != null and one.actor != null and one.actor.shown


## Notes how many figures with these numbers are to be seen, whenever that changes; begins with the first that is.
func _note(seen: Array, numbers: Array) -> void:
	var n := robot.field.people.ones.values().filter(func(one: PortPeople.One) -> bool: return one.id & 0xffff in numbers and _here(one.id)).size()
	if (n or seen) and (not seen or seen[-1] != n):
		seen.append(n)
