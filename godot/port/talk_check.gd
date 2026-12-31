extends SceneTree
## Talks to everybody once, without pictures: does each script end, and is something said?   godot --headless -s port/talk_check.gd -- [FIRST LAST] [kick]   (kick: kicks them)

var answers := 0  # given in this talk


## Everybody at the first of seven hours at which he can be met; stops by itself after 45 s.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var kicks := "kick" in OS.get_cmdline_user_args()
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return x != "kick")
	var kind := 12 if kicks else 13
	var longest := [0, 0]                                 # rounds without a word, and who
	var state := PortState.new()
	var people := PortPeople.new()
	people.show_figures = false
	var jack := PortActor.new()                          # as in the game: he is asked whether he is seen
	jack.id = 1
	jack.shown = true
	jack.moves = PortMoves.open(data, "1083")
	people.leader = jack
	people.open(data, null, state)
	people.message.answered.connect(func(_which: int) -> void: answers += 1)
	var said := 0
	var silent := []
	var why := {}
	var hang := []
	var begun := Time.get_ticks_msec()
	var grounds := {}
	for one: PortPeople.One in people.ones.values():
		if args.size() > 1 and (one.id < int(args[0]) or one.id > int(args[1])):
			continue
		if Time.get_ticks_msec() - begun > 45000:
			print("time is up at person ", one.id)
			break
		var found := false
		for hour in [12, 9, 15, 19, 7, 22, 2]:
			state.clock = hour * PortState.HOUR
			people.begin_day()
			var path := data.path_join("rooms/%x/walk.json" % one.room)
			if one.room < 0 or not one.piece or not FileAccess.file_exists(path):
				continue
			var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
			people.enter(one.room, PortGround.open(info), info)
			for i in 4:
				people.step()
			if one.actor and one.actor.shown:
				found = true
				break
		if not found:
			continue
		people.leader.at = one.actor.at + Vector3(0, 0, -90)
		people.leader.heading = 0
		people._rest_from_talk = 0
		var line := ""
		people.missing = ""
		if people.whom_to_talk_to() != one:                # somebody nearer
			for o: PortPeople.One in people.ones.values():
				if o != one and o.actor:
					o.actor.shown = false
		if kicks and people.words_of(12, 0, one.id).is_empty():
			continue
		if not (people.kicked(one) if kicks else people.talk()):
			silent.append(one.id)
			why["no script or refused"] = why.get("no script or refused", []) + [one.id]
			continue
		var n := 0
		answers = 0
		while people.scripts.running(kind, 0) and n < 3000:
			people.message.step(n % 8 == 0, -1 if n % 8 == 4 and answers > 0 and people.message._choice == 1 else 0)      # the first time the first choice, then the last
			people.step()
			if people.message.up and not line:
				line = people.message._name.text + ": " + people.message._pages[0]["text"].replace("\n", " ")
			n += 1
		if not line and n > longest[0]:
			longest = [n, one.id]
		if n >= 3000:
			hang.append(one.id)
			var h := people.scripts.running(kind, 0)
			print("hangs: ", one.id, " at ", h.pc, " waits ", h.waits, " runs ", people.scripts.runs.map(func(r: PortScripts.Run) -> Array: return [r.kind, r.number, r.who, r.pc]))
		elif line:
			said += 1
			if said % 12 == 1:
				print("%d in %x at %s  %s" % [one.id, one.room, state.hour_text(), line])
		else:
			silent.append(one.id)
			var w := "line %s not there" % people.missing if people.missing else "script ended after %d rounds" % n
			why[w] = why.get(w, []) + [one.id]
	print("longest without a word: %d rounds, person %d" % longest)
	print(preload("res://port/verdict.gd").line("talk_check", said + silent.size() + hang.size(), hang.size(), "persons"))
	print("%d spoke, %d did not: %s, %d hang: %s" % [said, silent.size(), silent, hang.size(), hang])
	for k: String in why:
		print("  ", k, ": ", why[k].size(), " ", why[k].slice(0, 25))
	print("not moved over yet: ", people.scripts.unknown)
	quit()
