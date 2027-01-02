extends SceneTree
## Talks to every creature, guard, sign and thing a room places with a script for it: -s port/thing_talk_check.gd -- [EVERY FIRST] [each] [kick]   (kick: they are kicked; all takes six runs: 6 0 to 6 5; the environment variable ONLY=1061 takes one number alone)
## Out of the scripts of all rooms: who is made with which set of behaviour (command 20). Each is put 90 before Jack in his room and spoken to; what he says is read, the
## first answer is taken. Counted: answered (says something, gives something or gives orders), nothing in his script, refused, does not end.
## Then those without a script for it: nobody may start anything. And the distances command 31 sets.

const LONG := 100000               # msec, then it stops
const EMPTY := 7                   # words of a script that only asks something and ends
const ONLY_IN := 0x808c0205        # first word of the script of the evening bloom, which ends at once outside room f9
const ONLY_ROOM := 0xf9
const MOST := 3000                 # rounds a talk may take

var data := ""
var state := PortState.new()
var people := PortPeople.new()
var kind := 13                     # of the scripts that are tried: 13 spoken to, 12 kicked
var _orders := {}                  # placing -> bits and words of the command that makes it
var _read := {}                    # number -> its scripts
var slowest := 0                   # rounds from a kick to the fight, at most
var wrong := 0                     # lines that are not as they should be


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## All placings, one after the other.
func _run() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	people.show_figures = false
	var jack := PortActor.new()
	jack.id = 1
	jack.shown = true
	jack.moves = PortMoves.open(data, "1083")
	people.leader = jack
	people.open(data, null, state)
	var each := OS.get_cmdline_user_args().has("each")
	kind = 12 if OS.get_cmdline_user_args().has("kick") else 13
	var places := _places()
	if OS.has_environment("ONLY"):
		places = places.filter(func(x: Array) -> bool: return x[1] & 0xffff == int(OS.get_environment("ONLY")))
	var sums := {}
	var began := Time.get_ticks_msec()
	var rooms := {}
	var once := {}
	var mute := {}                                       # those without a script: number -> [room, set]
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return x.is_valid_int())
	var every := int(args[0]) if args.size() > 1 else 1
	for i in range(int(args[1]) if args.size() > 1 else 0, places.size(), every):
		var p: Array = places[i]
		if Time.get_ticks_msec() - began > LONG:
			wrong += 1
			print("WRONG time is up at ", p)
			break
		var words := _script_of(p)
		if words <= EMPTY:                               # of these one placing for each number is enough
			if once.has(p[1] & 0xffff):
				sums["the same number elsewhere, nothing to say"] = sums.get("the same number elsewhere, nothing to say", []) + ["%x:%d:%d" % [p[0], p[1] & 0xffff, p[2]]]
				continue
			once[p[1] & 0xffff] = true
		var how: String = _talk(p)
		if how == "no script":
			mute[p[1]] = p
			continue
		for hour: int in [20, 22, 1, 4] if how == "ends without a word" else []:      # some answer only while they shine, at night
			how = _talk(p, 90, hour)
			if how != "ends without a word":
				break
		sums[how] = sums.get(how, []) + ["%x:%d:%d" % [p[0], p[1] & 0xffff, p[2]]]
		rooms[p[0]] = true
		if each:
			print("%x:%d:%d %s" % (p + [how]))
	var all := 0
	for k: String in sums:
		all += sums[k].size()
		print(k, " ", sums[k].size(), ": ", " ".join(sums[k].slice(0, 12 if k == "empty script" or k.begins_with("the same") else 200)))
	if kind == 12:
		print("from the kick to the fight: %d rounds at most" % slowest)
	print("%d with a script for it in %d rooms; %d numbers without one" % [all, rooms.size(), mute.size()])
	if not OS.has_environment("ONLY"):
		tell("placings with a script for a talk", all * every > 100, true)
	tell("refused or without an end", sums.get("refused", []).size() + sums.get("does not end", []).size(), 0)
	if kind == 13:
		_distances()
	print(preload("res://port/verdict.gd").line("thing_talk_check", all, wrong, "placings"))
	OS.kill(OS.get_process_id())


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## [room, number, set of behaviour] of every creature or thing some script of a room makes, each once.
func _places() -> Array:
	var out := []
	for f in DirAccess.get_files_at(data.path_join("scripts/rooms")):
		var of: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/rooms").path_join(f)))
		for k: String in of:
			if not of[k] is Array:
				continue
			var w: Array = of[k]
			var end := int(w[2]) if w.size() > 2 and 0 < w[2] and w[2] < w.size() else w.size()
			var i := 3
			while i < end:
				var op := int(w[i]) & 255
				var n := int(w[i]) >> 8 & 255 if op < 0xf0 else 0
				if op == 0x20 and int(w[i]) >> 16 & 1 and n > 2 and int(w[i]) >> 22 & 3 < 2 and int(w[i + 2]) & 2:
					var who := int(w[i + 1]) & 0xffffff
					var spot := [f.get_basename().hex_to_int(), who, int(w[i + 3 + (int(w[i + 2]) & 1)]) & 0xffff]
					if who & 0xffff > PortPeople.PEOPLE and not _orders.has(spot):
						out.append(spot)
						_orders[spot] = [int(w[i]) >> 16 & 63, PackedInt64Array(w.slice(i + 1, i + 1 + n))]
				i += 1 + n
	out.sort()
	return out


## How many words his script for a talk has, 0 = none.
func _script_of(p: Array) -> int:
	var n: int = p[1] & 0xffff
	if not _read.has(n):
		var path := data.path_join("scripts/wild/%d.json" % n)
		_read[n] = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	return _read[n].get(str(p[2]), {}).get(str(kind), {}).get("0", []).size()


## Enters the room, puts him before Jack and presses the button. Returns what came of it. waits: so many rounds it is left alone first; hour: of the day.
func _talk(p: Array, waits := 5, hour := 12) -> String:
	state.flags.fill(0)
	state.clock = hour * PortState.HOUR
	people.message.close()
	people._rest_from_talk = 0
	people.days.fight = {}
	people.days.fighting = false
	people.scripts.runs.clear()                          # a scene somebody before him has begun would let him stand still
	people.scene_over()
	var path := data.path_join("rooms/%x/walk.json" % p[0])
	if not FileAccess.file_exists(path):
		return "room not there"
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var ground := PortGround.open(info)
	(people.leader as PortActor).enter(ground, _somewhere(ground), 0)
	people.enter(p[0], ground, info)
	match p[1] & 0xffff:                                 # what of the story they ask for
		2215:                                            # signs: that somebody told him of them, and the region of each once found
			for flag in range(0x1231, 0x124b):
				state.flags[flag] = 1
			state.flags[0x1279] = 1
		2236:                                            # fragments: that person 72 looks for them
			people.set_value(72, 0x12, 2)
	people.command(0x20, _orders[p][0], _orders[p][1], PortScripts.open([0, 0, 0], 3, 99, 1))
	var one: PortPeople.One = people.ones.get(p[1])
	if not one or not one.actor:
		return "no figure"
	people.scripts.stop_all_of(one.id)
	people.scripts.start(2, 1, one.id)                   # what it does when nobody disturbs it: that also tells a sign its region, and lets a light shine at times
	one.actor.at = people.leader.at + Vector3(0, 0, 90)
	for i in waits:
		people.step()
	if not one.actor:
		return "goes away by itself"
	for o: PortPeople.One in people.ones.values():
		if o != one and o.actor:
			o.actor.shown = false
	one.actor.shown = true
	one.actor.at = people.leader.at + Vector3(0, 0, 90)
	people.leader.heading = 0
	if kind == 12 and people.days.fighting:
		return "begins a fight before anybody kicks it"
	var has := not people.words_of(kind, 0, one.id).is_empty()
	var before := [state.flags.duplicate(), state.vars.duplicate()]
	var starts := people.talk() if kind == 13 else people.wild._react(one)
	if not has:
		if starts or people.scripts.running(kind, 0):
			wrong += 1
			print("WRONG somebody without a script answers: ", p)
		return "no script"
	if not starts and kind == 12:
		return "over at once"
	if not starts:
		return "refused"
	var said := false
	var gave := false
	var n := 0
	while people.scripts.running(kind, 0) and n < MOST and not people.days.fighting:
		n += 1
		people.message.step(n % 8 == 0, 0, false)
		people.step()
		said = said or people.message.up
		gave = gave or not people._got.is_empty()
	if kind == 12 and people.days.fighting:              # with the fight everything here ends
		slowest = maxi(slowest, n)
		return "begins a fight"
	if n >= MOST and people.scripts.running(kind, 0):
		var r := people.scripts.running(kind, 0)
		print("does not end: ", p, " at ", r.pc, " waits ", r.waits)
		people.scripts.stop(r)
		return "does not end"
	if _script_of(p) <= EMPTY:
		return "empty script"
	if _read[p[1] & 0xffff][str(p[2])][str(kind)]["0"][3] == ONLY_IN and p[0] != ONLY_ROOM:
		return "only answers in another room"
	if kind == 12 and not said and n > 300:
		print("holds him for %d rounds without a word: %s" % [n, p])
	return "says something" if said else "gives something" if gave else "changes something" if before[0] != state.flags or before[1] != state.vars else "ends without a word"


## A place in the room on which one may stand.
func _somewhere(ground: PortGround) -> Vector3:
	var at := ground.at_door(1)
	if at != Vector3.INF:
		return at
	for p: Dictionary in ground.pieces:
		if p.layer == 0:
			for i in p.tri.size():
				var t: PackedFloat32Array = p.tri[i]
				if not p.no[i] & 0x80:
					return Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
	return Vector3.ZERO


## What command 31 sets about talking counts before what the figure's file says.
func _distances() -> void:
	tell("words of command 31", PortFace.talk_from(0x203, PackedInt64Array([1, 0, 0, 300 << 16, 0x012cff88, 0x00c800c8])), [300, -120, 300, 200, 200])
	var one: PortPeople.One = null
	for o: PortPeople.One in people.ones.values():       # the last one of the round above, or anybody of his room
		if o.actor and o.id > 1 and not people.words_of(13, 0, o.id).is_empty():
			one = o
	if not one:
		tell("somebody to try the distances with", false, true)
		return
	for o: PortPeople.One in people.ones.values():
		if o.actor:
			o.actor.shown = o == one
	one.calm = 0
	one.actor.talk_from = []
	one.actor.at = people.leader.at + Vector3(0, 0, 400)
	tell("400 away is too far", people.whom_to_talk_to() == null, true)
	people.command(0x31, 1, PackedInt64Array([one.id, 0x200, 500 << 16, 0x0078ff88, 0]), PortScripts.open([0, 0, 0], 2, 0, one.id))
	tell("not when he may be 500 away", people.whom_to_talk_to() == one, true)
	one.actor.at.z -= 200
	one.actor.at.y += 200
	tell("but not 200 lower", people.whom_to_talk_to() == null, true)
