extends SceneTree
## Compares where people stand with saved moments of the real game: godot --headless -s port/people_check.gd -- MOMENTS.json
## [{room, time, people: [[number, plan, step, [x, y, z, ..], kind, ...]]}]; prints one line per person.


## Who is led, without a figure. The game has an actor here, who can be hidden and walked through.
class Leader extends PortJack:
	var shown := true  # he is seen
	var bumps := true  # one bumps into him


## Every moment. Lines: P who is here as there, M who is missing, X who is only here.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var state := PortState.new()
	var people := PortPeople.new()
	people.show_figures = false
	people.leader = Leader.new()
	print("opened ", people.open(data, null, state))
	for m: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])):
		var path := data.path_join("rooms/%s/walk.json" % m["room"])
		if not FileAccess.file_exists(path):
			continue
		state.clock = int(m["time"])
		for one: PortPeople.One in people.ones.values():
			one.weight = 0
			one.weight = 0
			people.give_plan(one, 1, 0)
		for p: Array in m["people"]:                       # the plans the story had given them
			if people.ones.has(int(p[0])) and p[1] != 1:
				people.give_plan(people.ones[int(p[0])], int(p[1]), 0)
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		people.begin_day()
		people.enter(m["room"].hex_to_int(), PortGround.open(info), info)
		for i in 5:
			people.step()
		var here := {}
		for one: PortPeople.One in people.ones.values():
			if one.actor:
				here[one.id] = one
		for p: Array in m["people"]:
			var one: PortPeople.One = here.get(int(p[0]))
			if one:
				if one.kind == 4 and one.ends > one.begins and p[3]:      # a walker: where his own clock says
					var there := one.actor.place_at(100.0 * (p[6] - one.begins) / (one.ends - one.begins))
					one.actor.at = Vector3(there.x, one.actor.at.y, there.z)
				print("P ", JSON.stringify([m["room"], m["time"], p[0], one.actor.at.x, one.actor.at.y, one.actor.at.z, one.actor.heading, one.kind, one.piece, one.actor.moves.now, one.actor.shown]))
			else:
				print("M ", JSON.stringify([m["room"], m["time"], p[0], people.ones[int(p[0])].room if people.ones.has(int(p[0])) else -9]))
			here.erase(int(p[0]))
		for n: int in here:
			print("X ", JSON.stringify([m["room"], m["time"], n]))
	print("unknown ", people.scripts.unknown)
	quit()
