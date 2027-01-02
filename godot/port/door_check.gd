extends SceneTree
## Puts Jack in front of every door with a script of its own, presses the button for it and waits until he has gone through.
## godot --headless -s port/door_check.gd -- [every nth room] [first]        or: -- room=1f


const MAX_ROUNDS := 2400  # Room 90 door 5 still has a visitor walking at round 900.


## Every door of the chosen rooms; stops by itself after 50 s. Prints how many he got through and why not at the others.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	var state := PortState.new()
	var people := PortPeople.new()
	people.show_figures = false
	var jack := PortActor.new()
	jack.id = 1
	jack.shown = true
	jack.moves = PortMoves.open(data, "1083")
	jack.moves.add(data, 1, "1083_2_1")
	people.leader = jack
	people.open(data, null, state)
	var asker := PortScripts.open([0, 0, 0], 3, 0, 1)
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms")))
	var only := ""
	if args and args[0].begins_with("room="):
		only = args[0].substr(5)
		rooms = Array(only.split(","))
	var nth := int(args[0]) if args and not only else 1
	var first := int(args[1]) if args.size() > 1 else 0
	var through := 0
	var rounds := 0
	var slowest := 0
	var bad := {}
	var began := Time.get_ticks_msec()
	for k in range(first, rooms.size(), nth):
		if Time.get_ticks_msec() - began > 50000:
			print("time is up at room ", rooms[k])
			break
		var file := data.path_join("rooms/%s/walk.json" % rooms[k])
		if not FileAccess.file_exists(file):
			continue
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
		var done := {}
		for d: Array in info["doors"]:
			var n := int(d[0])
			if done.has(n) or not d[4].all(func(c: Array) -> bool: return people.scripts.holds(int(c[0]), int(c[1]), int(c[2]), asker)):
				continue
			done[n] = true
			if not int(d[1]) or not d[2]:
				continue
			var ground := PortGround.open(info)
			state.flags.fill(0)
			state.clock = 12 * PortState.HOUR
			var motion := PortMotion.open(data.path_join("rooms").path_join(rooms[k]), info, state.clock)
			motion.driver_speed = func(who: int) -> float:
				var w := people._walker(who)
				return w.moves.speed if w else 1.0
			people.motion = motion
			var spot := ground.at_door(n)
			if spot == Vector3.INF:
				bad.get_or_add("no floor for it", []).append("%s:%d" % [rooms[k], n])
				continue
			jack.let_go()
			jack.enter(ground, spot, 0)
			people.enter(rooms[k].hex_to_int(), ground, info)
			for i in 400:                                      # until the room is bright and nobody greets him any more
				people.step()
				people.message.step(i % 8 == 0)
				if people.message.up:
					continue
				if i > 20 and not people.fading() and not state.flags[0]:
					break
			if only:
				print("   before: flag 0 %d, dark %.2f, jack %s %s, running %s" % [state.flags[0], people.dark, jack.at.snappedf(1), rad_to_deg(jack.heading), people.scripts.runs.map(func(x: PortScripts.Run) -> Array: return [x.kind, x.number, x.who, x.pc, x.waits])])
			state.flags[0x63] = 0
			var r: PortScripts.Run = null
			for i in 32:                                       # which way he has to look for it
				jack.heading = i * TAU / 32
				people.pressed = 0x2000
				people.scripts.start(3, int(d[1]), 1)
				r = people.scripts.running(3, int(d[1]), 1)
				if r:
					break
			people.pressed = 0
			var why := "does not begin"
			if r:
				why = ""
				people.scene = -1
				var opened := 0
				var said := false
				var last := 0
				for i in MAX_ROUNDS:
					var t := Time.get_ticks_usec()
					people.message.step(i % 16 == 15)
					jack.live()
					people.step()
					motion.step(state.clock)
					slowest = maxi(slowest, Time.get_ticks_usec() - t)
					said = said or people.message.up
					last = r.pc if r.pc else last
					opened = maxi(opened, motion.orders.size())
					if people.leaving:
						through += 1
						rounds += i
						if not opened:
							why = "nothing moved"
						break
					if only and i < 12:
						print("   round %d at %d waits %s, v0 %d, flag 0 %d, 63 %d, bits %x, message %s" % [i, r.pc, r.waits, people.scripts.read(0x3e8, r), state.flags[0], state.flags[0x63], people.value(1, 0x18), people.message.answer])
					if not r.pc and people.scene >= 0 and i < MAX_ROUNDS - 1 and (state.flags[0] or people.message.up or people.scripts.running(1, -1)):
						continue                                 # the scene that refuses him
					if not r.pc:
						why = ("refused with a scene" if said and not state.flags[0] and not state.flags[0x63] else "scene %d does not end well" % people.scene) if people.scene >= 0 else "refused with words" if said else "script ended at " + str(last)
						break
					if i == MAX_ROUNDS - 1:
						why = "hangs at %d %s" % [r.pc, r.waits]
			if only:
				print("door %d script %d: %s, Jack at %s, dark %.1f" % [n, d[1], why if why else "through", jack.at.snappedf(1), people.dark])
			if why:
				bad.get_or_add(why, []).append("%s:%d" % [rooms[k], n])
	print("%d doors gone through, %d rounds on average, slowest round %.2f ms" % [through, rounds / maxi(through, 1), slowest / 1000.0])
	for why: String in bad:
		print("  %s: %d %s" % [why, bad[why].size(), bad[why].slice(0, 12)])
	print("noises: played ", people.sound.played, " (0 always there, r room, a b c loaded), not found ", people.sound.missed)
	people.free()
	PortStock.clear()
	quit()
