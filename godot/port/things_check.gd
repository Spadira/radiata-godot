extends SceneTree
## Kicks everything in the rooms that a kick starts something with, and then lets it happen: -s port/things_check.gd -- EVERY FIRST | room=ID,ID | only=ID:NUMBER,.. [each]
## For each of these places (events 202 to 255 of the floor) Jack is put 55 cm before it with his foot out, then the room goes on for up to 240 rounds. Counted are
## how many answer with a movement of a part of the room, a noise, a thing or money, the cloud at his foot, a shaking pad, and what is not over by then.

const LONG := 85000                # msec of work, then the run stops
const ROUNDS := 240
const PATIENCE := 3600             # more rounds for what is not over then: a minute


## Counts what would be heard.
class Ear extends PortSound:
	var heard := {}                # "set number" -> how often
	var lost := {}                 # the same, of what the port has no file for
	## Counts what is ordered, and what of it no file is there for.
	func noise(set_of: int, n: int, loud: float, mark: int, place := Callable(), side := 64, pitch := 0, rises := 0.0, who := 0) -> bool:
		heard["%d %d" % [set_of, n]] = heard.get("%d %d" % [set_of, n], 0) + 1
		var there := super(set_of, n, loud, mark, place, side, pitch, rises, who)
		if not there:
			lost["%d %d" % [set_of, n]] = true
		return there


var data := ""
var each := false
var state := PortState.new()
var people := PortPeople.new()
var ear := Ear.new()
var jack := PortActor.new()
var sums := {}
var only := {}                     # ROOM:NUMBER of the things asked for, empty = all
var notes := {}


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## All rooms, a part of them, or single things, until they are done or the time is up; then the sums.
func _run() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms")))
	each = args.has("each")
	var rooms_of := []
	var every := 1
	var first := 0
	if args and args[0].begins_with("only="):              # ROOM:NUMBER,.. : these things alone
		for x in args[0].substr(5).split(","):
			only[x] = true
			if not x.get_slice(":", 0) in rooms_of:
				rooms_of.append(x.get_slice(":", 0))
		rooms = rooms_of
	elif args and args[0].begins_with("room="):
		rooms = Array(args[0].substr(5).split(","))
	elif args:
		every = int(args[0])
		first = int(args[1]) if args.size() > 1 else 0
	people.show_figures = false
	people.sound.free()
	people.sound = ear
	root.add_child(people)
	jack.id = 1
	jack.shown = true
	jack.moves = PortMoves.open(data, "1083")
	people.leader = jack
	people.open(data, null, state)
	var began := Time.get_ticks_msec()
	for k in range(first, rooms.size(), every):
		if Time.get_ticks_msec() - began > LONG:
			print("time is up at %d" % k)
			break
		if FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % rooms[k])):
			_room(rooms[k])
	print("sums ", JSON.stringify(sums))
	for n: String in notes:
		print("note %s %d: %s" % [n, notes[n].size(), " ".join(notes[n])])
	print("done")
	OS.kill(OS.get_process_id())


## One more of this kind.
func _sum(what: String) -> void:
	sums[what] = sums.get(what, 0) + 1


## Somewhere something is remarkable: listed at the end by kind.
func _note(what: String, where: String) -> void:
	notes.get_or_add(what, []).append(where)


## One room: for every number of its floor that a kick can start something with, the places from which it can be kicked.
func _room(id: String) -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id)))
	var ground := PortGround.open(info)
	var areas := {}                                      # event -> middles of the pieces of floor that have it
	for p: Dictionary in ground.pieces:
		for i in p.tri.size():
			var t: PackedFloat32Array = p.tri[i]
			var middle := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			ground.under(middle)
			for s in 3:
				var n := ground.event >> 8 * s & 255
				if n >= 202:
					var into: Array = areas.get_or_add(n, [])
					into.append(middle)
					for c in 3:                          # near its corners and in the middle of its sides, too: a wide area is only reached at its edge
						var corner := Vector3(t[c * 3], t[c * 3 + 1], t[c * 3 + 2])
						var next := Vector3(t[(c * 3 + 3) % 9], t[(c * 3 + 4) % 9], t[(c * 3 + 5) % 9])
						into.append(corner.lerp(middle, 0.1))
						into.append(((corner + next) / 2).lerp(middle, 0.1))
	for n: int in areas:
		if only and not only.has("%s:%d" % [id, n]):
			continue
		_thing(id, info, n, areas[n])


## One thing, in a room that has just been entered, so that nothing is left of the one before. inside: he stands in the area itself, as whoever comes before a
## door that opens by itself; tried when it does nothing for a kick from outside, or when there is no place outside.
func _thing(id: String, info: Dictionary, n: int, middles: Array, inside := false) -> void:
	state.flags.fill(0)
	people.message.close()                               # what the thing before has said
	state.clock = 12 * PortState.HOUR
	var ground := PortGround.open(info)
	var motion := PortMotion.open(data.path_join("rooms").path_join(id), info, state.clock)
	people.motion = motion
	jack.enter(ground, middles[0], 0)
	people.enter(id.hex_to_int(), ground, info)
	for i in 5:
		people.step()
	if not people.words_of(3, n, 1):
		_sum("no script")
		return
	var stood := false
	for middle: Vector3 in middles if inside else []:
		ground.under(middle)
		if ground.word >= 0 and not ground.word & 0x80:
			stood = true
			jack.enter(ground, Vector3(middle.x, ground.y, middle.z), 0)
			break
	for middle: Vector3 in [] if inside else middles.slice(0, 120):
		for turn in 16:
			var way := turn * TAU / 16
			var at := middle - Vector3(sin(way), 0, cos(way)) * 55
			ground.under(at)
			if ground.word < 0 or ground.word & 0x80 or [0, 1, 2].any(func(s: int) -> bool: return ground.event >> 8 * s & 255 == n):
				continue
			at.y = ground.y
			ground.under(at + Vector3(sin(way), 0, cos(way)) * 55)
			if not [0, 1, 2].any(func(s: int) -> bool: return ground.event >> 8 * s & 255 == n):      # from here his foot does not reach it
				continue
			stood = true
			jack.enter(ground, at, way)
			jack.heading = way
			break
		if stood:
			break
	var where := "%s:%d" % [id, n]
	if not stood:
		if not inside:
			_thing(id, info, n, middles, true)
			return
		_sum("cannot be stood before")
		_note("cannot be stood before", where)
		return
	state.flags[0] = 0
	ear.heard.clear()
	ear.lost.clear()
	people._got = []
	for one: PortPeople.One in people.ones.values():      # nobody and nothing stands before it and takes the kick himself
		if one.actor:
			one.actor.shown = false
	people.flash = 0
	people.foot = true
	people.floor_events()
	people.foot = false
	var dusty := people.flash > 0
	var ordered := 0
	var helpers := 0
	var over := -1
	var got := false                                     # a thing, money or words
	for r in ROUNDS:
		if inside:                                       # what lies under him starts in every round
			people.floor_events()
		ordered = maxi(ordered, motion.orders.size())
		people.step()
		ordered = maxi(ordered, motion.orders.size())
		motion.step(state.clock)
		if people.message.up:                                # he reads on every half second
			people.message.step(r % 30 == 29, 0, false)
		got = got or not people._got.is_empty() or people.message.speaker() >= 0 and people.message.writing()
		if people.ones.has(0xfad) or people.ones.keys().any(func(w: int) -> bool: return w & 0xffff == 0xfad):
			helpers += 1
		if ordered and not people.scripts.running(3, n, 1) and over < 0:
			over = r
	if not ordered and not inside:
		_thing(id, info, n, middles, true)
		return
	_sum("things")
	if inside:
		_note("only for who stands in it", where)
	if ordered:
		_sum("a part moves")
	else:
		_note("nothing moves", where)
	if ear.heard:
		_sum("noise")
	else:
		_note("silent", where)
	if ear.lost:
		_note("noise without a file", where + " " + ",".join(ear.lost.keys()))
	if dusty or helpers:
		_sum("cloud")
	if got:
		_sum("something comes out or is said")
	if ordered and over < 0:
		var run := people.scripts.running(3, n, 1)
		var waits := str(run.waits) if run else "nothing"
		var more := 0
		while more < PATIENCE and people.scripts.running(3, n, 1):
			more += 1
			people.step()
			motion.step(state.clock)
			if people.message.up:
				people.message.step(more % 30 == 29, 0, false)
		if not people.scripts.running(3, n, 1):
			_note("over later", "%s=%d" % [where, ROUNDS + more])
		elif _again(n, motion):
			_note("ends with a second kick", where)
		else:                                            # does it end at least when he leaves the room?
			people.enter(0x3 if id != "3" else 0x16, ground, info)
			_note("goes on for ever" if not people.scripts.running(3, n, 1) else "goes on even in the next room", "%s(waits %s)" % [where, waits])
	if each:
		print("%s: orders %d, noises %s, cloud %d, script over %d, got %s" % [where, ordered, ear.heard, helpers, over, got])


## Kicks the same thing once more, up to 20 s long every second: a cupboard that is open waits for that and closes. True = its script is over.
func _again(n: int, motion: PortMotion) -> bool:
	for i in 1200:
		if i % 60 == 0:
			people.foot = true
			people.floor_events()
			people.foot = false
		people.step()
		motion.step(state.clock)
		if people.message.up:
			people.message.step(i % 30 == 29, 0, false)
		if not people.scripts.running(3, n, 1):
			return true
	return false
