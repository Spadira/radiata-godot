extends SceneTree
## Lets the people live in many rooms, without pictures, and looks for scripts that hang and people who get lost:
## godot --headless -s port/day_check.gd -- ROUNDS [EVERY]


## Every EVERY-th room, each at another hour, for so many rounds; stops by itself after 45 s.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	var state := PortState.new()
	var people := PortPeople.new()
	people.show_figures = false
	people.leader = PortActor.new()
	people.leader.moves = PortMoves.open(data, "1083")
	people.open(data, null, state)
	var rooms := DirAccess.get_directories_at(data.path_join("rooms"))
	var seen := 0
	var most := 0
	var lost := 0
	var slowest := 0.0
	var stuck := []
	var begun := Time.get_ticks_msec()
	for i in range(0, rooms.size(), int(args[1]) if args.size() > 1 else 1):
		var path := data.path_join("rooms/%s/walk.json" % rooms[i])
		if not FileAccess.file_exists(path):
			continue
		if Time.get_ticks_msec() - begun > 45000:
			print("time is up at room ", rooms[i])
			break
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		state.clock = (6 + i % 16) * PortState.HOUR
		people.begin_day()
		people.enter(rooms[i].hex_to_int(), PortGround.open(info), info)
		var t := Time.get_ticks_usec()
		for k in int(args[0]):
			people.step()
		var here := 0
		for one: PortPeople.One in people.ones.values():
			if one.actor:
				here += 1
				if not one.actor.at.is_finite() or one.actor.at.length() > 100000:
					lost += 1
					print("lost: ", one.id, " in ", rooms[i], " ", one.actor.at)
		if here:
			slowest = maxf(slowest, (Time.get_ticks_usec() - t) / 1000.0 / float(args[0]))
		if people.scripts.running(3, 0):
			stuck.append(rooms[i])
		seen += here
		most = maxi(most, here)
	print("%d people, at most %d in a room, %d lost, slowest room %.2f ms a round, %d start scripts still wait: %s" % [seen, most, lost, slowest, stuck.size(), stuck.slice(0, 20)])
	print("not moved over yet: ", people.scripts.unknown)
	quit()
