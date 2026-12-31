extends SceneTree
## Can everybody become a friend?   godot --headless -s port/recruit_check.gd -- [FIRST LAST | WHO,WHO..] [told] [bed | awake] [load]
## Goes the way of each (friend_ways.gd) in a game in which only its conditions hold, and looks whether he is a friend at the end. With "told" the talks are printed, too; else only of those who are not reached.
## bed: nights are slept in his bed with its scene, not ordered. awake: he stays up in the town until midnight comes by itself. load: after each night the game is saved and goes on from the file.

var robot := PortFriendRobot.new()  # goes the ways


## Begins; the field needs a picture first.
func _initialize() -> void:
	_go()


## Everybody who was asked for.
func _go() -> void:
	await process_frame
	var args: Array = Array(OS.get_cmdline_user_args())
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	Room.bare = true
	var field := PortField.new()
	root.add_child(field)
	field.start(data, Mods.new("", true), "a3", 1)
	robot.take(field)
	var told := "told" in args
	robot.by_bed = "bed" in args
	robot.awake = "awake" in args
	robot.loads = "load" in args
	args = Array(args).filter(func(a: String) -> bool: return a not in ["told", "bed", "awake", "load"])
	var some: Array = PortFriendWays.ALL.keys()
	some.sort()
	if args and "," in args[0] or args.size() == 1 and args[0].is_valid_int():
		some = some.filter(func(n: int) -> bool: return str(n) in args[0].split(","))
	elif args.size() > 1 and args[1].is_valid_int():
		some = some.filter(func(n: int) -> bool: return n >= int(args[0]) and n <= int(args[1]))
	var missed := []
	for who: int in some:
		var way: Array = PortFriendWays.ALL[who]
		var from := Time.get_ticks_msec()
		var before := robot.rounds
		robot.begin(way[1], way[2], way[3])
		var early := robot.friend(who)
		var at := ""
		for order: String in way.slice(4):
			robot.act(order)
			if not at and robot.friend(who):
				at = order
			await process_frame
		var won := robot.friend(who) and not early
		if not won:
			missed.append(who)
		print("%s  %d %s%s, %d rounds, %.1f s" % ["friend" if won else "NOT   ", who, way[0], " by '%s'" % at if at else "", robot.rounds - before, (Time.get_ticks_msec() - from) / 1000.0])
		if told or not won:
			for line: String in robot.log:
				print("      ", line)
	if robot.nights:
		print("%d nights in the bed or awake, %d of them wrong" % [robot.nights, robot.bad_nights])
	print("%d of %d are won, not: %s" % [some.size() - missed.size(), some.size(), missed])
	print(preload("res://port/verdict.gd").line("recruit_check", some.size(), missed.size() + robot.bad_nights, "persons"))
	OS.kill(OS.get_process_id())
