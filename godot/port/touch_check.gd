extends SceneTree
## A fight begins by touching: godot --headless -s port/touch_check.gd -- ROOM[,ROOM..] | all [hour]
## Every group is there. The leader is put beside one of each kind in a room, and walks into it, stands before it with his back to it, or kicks it (many are peaceful: only a kick makes them fight).
## Printed: does a fight begin, by surprise, against whom; then what becomes of the creature's own flag when it is won, lost and fled.

const DAY := 5184000  # 24 hours of the clock
var data := ProjectSettings.globalize_path("res://").path_join("../data")  # folder of the converted data
var people: PortPeople  # of the game that runs
var field: PortField  # that game


## Three ways to meet each kind; stops by itself after 50 s.
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var rooms := args[0].split(",") if args[0] != "all" else DirAccess.get_directories_at(data.path_join("rooms"))
	var hour := int(args[1]) if args.size() > 1 else 12
	var n := {}                                          # way -> tries, fights, surprises
	var seen := {}
	var bad := 0
	for name: String in rooms:
		if not FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % name)) or Time.get_ticks_msec() > 50000:
			continue
		_enter(name, hour)
		var kinds := {}
		for one: PortPeople.One in people.ones.values():
			var b := one.actor as PortBeast
			if b and b.free and b.shown and people.wild.words_of(one.id, 2, 10) and not seen.has(one.id & 0xffff):
				kinds[one.id & 0xffff] = one.id
				seen[one.id & 0xffff] = true
		field.free()
		for who: int in kinds.values():
			for way: String in ["walks into it", "his back to it", "kicks it"]:
				_enter(name, hour)
				var after := _try(people.ones[who], way)
				var f: Dictionary = people.days.fight
				var count: Array = n.get_or_add(way, [0, 0, 0])
				count[0] += 1
				if after < 0:
					print("%s %d#%d, %s: no fight" % [name, who & 0xffff, who >> 16, way])
				else:
					count[1] += 1
					count[2] += int(f.surprise)
					print("%s %d#%d, %s: after %d rounds, surprise %s, flag %x, order %s" % [name, who & 0xffff, who >> 16, way, after, f.surprise, f.by, f.order.map(func(o: Dictionary) -> int: return o.who)])
					var flag: int = f.by
					for result: int in [PortFightEnd.LOST, PortFightEnd.LOST | PortFightEnd.FLED, PortFightEnd.WON]:
						if flag > 0:
							field.state.flags[flag] = 1
							people.days.win(result)
							if field.state.flags[flag] != int(result != PortFightEnd.WON):
								bad += 1
				field.free()
	print(n, ", kinds ", seen.size(), ", flag wrong afterwards ", bad)
	OS.kill(OS.get_process_id())


## Rounds until the fight begins, -1 = none within two seconds.
func _try(one: PortPeople.One, how: String) -> int:
	var b := one.actor as PortBeast
	var jack := field.jack
	var s: Dictionary = people.bodies.of(one.id)
	var way := b.heading + (PI if how == "walks into it" else 0.0)
	jack.at = b.at + Vector3(sin(b.heading), 0, cos(b.heading)) * (float(s["radius"]) + (30 if how == "kicks it" else 120))
	jack.heading = way + (PI if how == "kicks it" else 0.0)
	for i in 120:
		if not one.actor:
			return -1
		var from := jack.at
		if how == "walks into it":
			jack.heading = atan2(b.at.x - jack.at.x, b.at.z - jack.at.z)
			jack.at += Vector3(sin(jack.heading), 0, cos(jack.heading)) * 12
		jack.at.y = b.at.y
		people.stop_leader(from)
		people.foot = how == "kicks it" and i % 40 > 2 and i % 40 < 7
		if people.foot:
			people.floor_events()
		people.step()
		if people.days.fighting:
			return i
	return -1


## A new game in this room, with every group there and the leader far away.
func _enter(name: String, hour: int) -> void:
	field = PortField.new()
	field.data = data
	people = field.people
	people.show_figures = false
	field.jack.moves = PortMoves.open(data, "1083")
	people.leader = field.jack
	people.open(data, null, field.state)
	field.state.clock = DAY * 10 + hour * 216000
	for i in range(0x1388, 0x1c00):
		field.state.flags[i] = 1
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % name)))
	var ground := PortGround.open(info)
	people.motion = PortMotion.open(data.path_join("rooms/%s" % name), info, field.state.clock)
	field.jack.enter(ground, Vector3(90000, 0, 90000), 0)
	people.enter(name.hex_to_int(), ground, info)
	for flag in [0, 0x63]:
		field.state.flags[flag] = 0
	for i in 8:
		people.step()
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
