class_name PortFightsCheck
extends SceneTree
## Does a fight begin in every room where somebody can be fought? All creatures of the room are called, one of each kind is met and kicked by Jack until its fight begins, and that must begin in a room that is there, with everybody on its floor; 90 rounds later still.
##   --headless --fixed-fps 60 -s port/fights_check.gd -- [NTH [FIRST]] | room=158 [say]
## About 25 minutes for all rooms; ends with "N WRONG". In six parts that may run beside each other: -- 6 0, then -- 6 1 and so on up to -- 6 5.

const FIGHT := 0x16                # command that describes a fight
const MARK := 0xe0                 # command that says which flag brings somebody
const CREATURES := 1000            # numbers above are no people
const WAITS := 900                 # rounds from the touch to the fight, with everything that is said before
const NEAR := 30.0                 # so far in front of it Jack stands
const ALONE := 301                 # if neither has begun it by then, its script for the fight is started as such
const LASTS := 90                  # rounds of the fight that are watched
const ROUND := 1.0 / 60

var wrong := 0
var fights := 0
var with_fights := 0               # rooms
var places := {}                   # room of a fight -> how many began there
var empty := []                    # rooms whose scripts name flags of creatures, but nobody to fight came
var says := false


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## All rooms, every nth of them, or one; at the end how many fights there were and in which rooms.
func _go() -> void:
	PortField.silent = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new(data.path_join("../mods"), false)
	var args := OS.get_cmdline_user_args()
	says = "say" in args
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms")))
	var by := 1
	var first := 0
	if args and args[0].begins_with("room="):
		rooms = [args[0].substr(5)]
	elif args:
		by = maxi(int(args[0]), 1)
		first = int(args[1]) if args.size() > 1 else 0
	for k in range(first, rooms.size(), by):
		await _room(rooms[k], data, mods)
	print("%d fights from %d rooms, in %d rooms of fights" % [fights, with_fights, places.size()])
	print("nobody to fight in %d rooms: %s" % [empty.size(), " ".join(empty)])
	if not fights:
		_wrong("not a single fight")
	print("%d WRONG" % wrong)
	quit()


## All commands of a script: [number, its words].
static func commands(words: Array) -> Array:
	var all := []
	var i := 3
	var end: int = words[2] if words[2] > 3 and words[2] < words.size() else words.size()      # a table of labels may lie behind
	while i < end:
		var op := int(words[i]) & 255
		var n := int(words[i]) >> 8 & 255 if op < 0xf0 else 0
		all.append([op, words.slice(i + 1, i + 1 + n)])
		i += 1 + n
	return all


## One room: a new game for each kind of creature in it, all marks of its scripts set so that everybody is there, and one fight with that kind.
func _room(id: String, data: String, mods: Mods) -> void:
	var path := data.path_join("scripts/rooms/%s.json" % id)
	if not FileAccess.file_exists(path):
		return
	var flags := []
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for words: Array in all.values():
		for c: Array in commands(words):
			if c[0] == MARK and c[1]:
				flags.append(int(c[1][0]) & 0xffff)
	if not flags:
		return
	var done := {}                                       # kinds that had their fight
	var any := false
	for turn in 12:                                      # a new game for each fight
		var title := PortTitle.open(root, data, mods)
		title._new_game()
		var f := _field()
		f.people.show_figures = false
		f.people.scripts.runs.clear()
		f.people.scene_over()
		f.state.flags[0] = 0                             # the scene at the beginning was cut off: it would keep everybody from a fight
		f.state.flags[0x63] = 0
		f.state.clock = 12 * PortState.HOUR
		for n: int in flags:
			f.state.flags[n] = 1
		if not f.enter(id, 1):
			await _away()
			break                                        # a home without scenery
		for i in 30:
			await physics_frame
		for i in WAITS:                                  # a scene at the door
			if not is_instance_valid(f) or not f.state.flags[0]:
				break
			if f.people.message.up:
				f.press_talk()
			await physics_frame
		if not is_instance_valid(f) or f.state.flags[0]:
			_wrong("room %s: the scene at the door does not end" % id)
			await _away()
			break
		var whom := _next(f, done)
		if whom:
			done[whom.id & 0xffff] = true
			any = await _fight(f, whom, id) or any
		if not whom:
			if not done:
				empty.append(id)
				if says:
					print("room %s: nobody to fight; there: %s; flags %s" % [id, f.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null).map(func(o: PortPeople.One) -> int: return o.id & 0xffff), flags])
			await _away()
			break
		await _away()
	with_fights += int(any)


## Takes the game away, and a title it may have ended at.
func _away() -> void:
	PortHuntWatch.bound("fights_check")
	for c in root.get_children():
		if c is PortField or c is PortTitle:
			c.queue_free()
	await physics_frame
	await physics_frame


## The game that runs; null = there is none.
func _field() -> PortField:
	for c in root.get_children():
		if c is PortField and not c.is_queued_for_deletion():
			return c
	return null


## The next creature with a fight in its scripts that had none yet.
func _next(f: PortField, done: Dictionary) -> PortPeople.One:
	for one: PortPeople.One in f.people.ones.values():
		if one.id & 0xffff > CREATURES and one.actor and one.actor is PortBeast and not done.has(one.id & 0xffff) \
				and fights_in(f.people.wild._of(one.id)):
			return one
	return null


## The scripts of this set that describe a fight: [kind, number] each. Being near or a kick starts them, that is their own affair.
static func fights_in(all: Dictionary) -> Array:
	var found := []
	for kind: String in all:
		if kind != "text":
			for n: String in all[kind]:
				if commands(all[kind][n]).any(func(c: Array) -> bool: return c[0] == FIGHT):
					found.append([int(kind), int(n)])
	return found


## Goes up to somebody and kicks him until the fight begins, then looks for 90 rounds whether everybody has a floor. false = no fight has begun.
func _fight(f: PortField, whom: PortPeople.One, id: String) -> bool:
	var who := whom.id & 0xffff
	for i in WAITS:
		if is_instance_valid(whom.actor) and whom.actor and i % 30 == 0 and not f._busy and not f.people.leaving:
			f.jack.enter(f.ground, whom.actor.at + Vector3(sin(whom.actor.heading), 0, cos(whom.actor.heading)) * NEAR, whom.actor.heading + PI)
		elif i % 30 == 2:
			f.people.wild.kick()
		elif i == ALONE:
			for x: Array in fights_in(f.people.wild._of(whom.id)):
				if not f.people.scripts.running(x[0], x[1], whom.id):
					f.people.scripts.start(x[0], x[1], whom.id)
		await physics_frame
		if not is_instance_valid(f) or f.fight:
			break
		if f.people.message.up:
			f.press_talk()
		if f.note.contains("counts as won"):
			break
	if not is_instance_valid(f) or not f.fight:
		_wrong("room %s, %d: no fight (%s), room of the fights %x, scripts %s" % [id, who, f.note.left(60) if is_instance_valid(f) else "no game", f.people.days.fight_room if is_instance_valid(f) else 0,
				f.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.pc and r.who == whom.id).map(func(r: PortScripts.Run) -> String: return "%d:%d at %d" % [r.kind, r.number, r.pc]) if is_instance_valid(f) else []])
		return false
	fights += 1
	places[f.room.id] = places.get(f.room.id, 0) + 1
	if says:
		print("room %s, %d: fight in %s against %d" % [id, who, f.room.id, f.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != 0).size()])
	for i in LASTS:
		if i in [0, LASTS - 1]:
			for o: PortFight.Fighter in f.fight.fighters:
				var g := PortGround.new()                # its own, the game's would remember this question
				g.pieces = f.ground.pieces
				if o.actor.at.is_finite():
					g.under(o.actor.at)
				if not o.actor.at.is_finite() or g.word < 0:
					_wrong("room %s, %d: %d of the fight in %s has no floor at %s, round %d" % [id, who, o.id, f.room.id, o.actor.at, i])
		await physics_frame
		if not is_instance_valid(f) or not f.fight:
			break
	return true


## A line that counts as wrong.
func _wrong(what: String) -> void:
	wrong += 1
	print("WRONG  ", what)
