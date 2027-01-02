extends SceneTree
## Small rules outside of fights that no other check asks for, each with the shortest case that fails without it:  -s port/small_check.gd

const COMPANION := 2
const FIFTH := 146                 # the story has put him on the fifth place
const OTHERS := [44, 63]
const PASSED := "105"              # a room whose door he only comes near,
const TAKEN := "106"               # and the one he goes through


## Counts what the engine calls an error: those of a script do not stop the check.
class Ears extends Logger:
	var heard := 0

	## Every error comes here.
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _notify: bool, _type: int, _traces: Array[ScriptBacktrace]) -> void:
		heard += 1

var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var mods := Mods.new("", false)
var ears := Ears.new()
var wrong := 0                     # how many answers were not as they should be


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## All of them; it ends the program itself.
func _go() -> void:
	await process_frame
	OS.add_logger(ears)
	PortField.silent = true
	_marks()
	_rails()
	await _room_not_taken()
	var field := _open()
	_camera_of_scene(field)
	_who_hangs(field.people)
	await _next_round_hangs(field.people)
	_lost_weapon(field.people)
	_fifth(field)
	_left_and_loaded(field)
	OS.remove_logger(ears)
	print("small_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A game that runs, stepped by hand. A game before it ended in a fight: hair goes at its usual pace all the same (1267).
func _open() -> PortField:
	var field := PortField.new()
	field.fights = false
	root.add_child(field)
	field.set_physics_process(false)
	field.set_process(false)
	PortHair.in_fights = true
	field.start(data, mods, "a3", 1)
	tell("hair in a game begun after a lost fight goes as in fights", PortHair.in_fights, false)
	return field


## A figure used again has forgotten the number of its movement (1271) and what was stretched (1278).
func _marks() -> void:
	var m := PortMark.new()
	m._begun = 3
	m._number_was = 4
	m.begin_anew()
	tell("a mark used again: movement begun, movement before", [m._begun, m._number_was], [-1, -1])
	m.free()
	var s := PortMarkSparks.new()
	s.stretched = {1: 2.0}
	s.as_new()
	tell("its particles: stretched", s.stretched, {})
	s.free()


## An area has asked for a quick change of rails; each new start of the walking camera says 60 rounds again (1277).
func _rails() -> void:
	var r := PortRails.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % PASSED))))
	r.begin()
	r.follow(Vector3.ZERO, 1 | 20 << 16)
	var asked := r._often
	r.begin()
	r.follow(Vector3.ZERO, 0)
	tell("rounds for a change of rails: as the floor asked, after a new start", [asked, r._often], [20.0, 60.0])


## The same while a scene has the camera (1277).
func _camera_of_scene(field: PortField) -> void:
	field.rails._often = 20.0
	field._area = 0
	field.people.shot.on = true
	field._physics_process(1.0 / 60)
	field.people.shot.on = false
	tell("rounds for a change of rails after a scene", field.rails._often, 60.0)


## He came near a door and took another: what was read of the room behind the first is let go (1268).
func _room_not_taken() -> void:
	var paths := ["walk.json", "motion.json"].map(func(n: String) -> String: return data.path_join("rooms/%s/%s" % [PASSED, n]))
	PortStock.order_room(data, PASSED, mods)
	var there := paths.filter(FileAccess.file_exists)
	var key := PortStock._key("room", PASSED, mods)
	# Fixed-fps headless runs can exhaust a frame budget before the loader finishes.
	var deadline := Time.get_ticks_msec() + 30000
	while not WorkerThreadPool.is_task_completed(PortStock._tasks[key][0]) or not there.all(PortKnown.have):
		if Time.get_ticks_msec() >= deadline:
			tell("room and side files finished loading before eviction", false, true)
			return
		OS.delay_msec(1)
		await process_frame
	var had := not there.is_empty() and there.all(PortKnown.have)
	PortStock.order_room(data, TAKEN, mods)
	tell("files of a room not entered: read, and still kept", [had, there.any(PortKnown.have)], [true, false])
	PortStock.room(data, TAKEN, mods).free()


## Two that can be hung on somebody: the first two people who are here.
func _two(p: PortPeople) -> Array:
	for who in [COMPANION, OTHERS[0]]:
		p._bring(who, 255)
	return [p.ones[COMPANION], p.ones[OTHERS[0]]]


## Who hangs on whom is looked up once in a round, however often it is asked (1273).
func _who_hangs(p: PortPeople) -> void:
	var two := _two(p)
	two[1].actor.hung_on = COMPANION
	p._hangs_since = -1
	var found: bool = two[1].actor in p.carried_by(COMPANION)[1]
	tell("he hangs on him; asked twice in a round, looked up once", [found, is_same(p._hanging(), p._hanging())], [true, true])


## And in the next round it is looked up anew (1273).
func _next_round_hangs(p: PortPeople) -> void:
	var two := _two(p)
	two[1].actor.hung_on = 0
	var now := Engine.get_physics_frames()
	while Engine.get_physics_frames() == now:
		await physics_frame
	tell("in the next round he hangs there no more", two[1].actor in p.carried_by(COMPANION)[1], false)


## The weapon of somebody with a live picture is gone: the picture lets go of its copy (1272).
func _lost_weapon(p: PortPeople) -> void:
	var a: PortActor = _two(p)[0].actor
	var b := PortBusts.Bust.new()
	b.who = COMPANION
	b.arms = PortWeapons.new()
	b.arms_of = PortWeapons.new()
	b.arms_of.free()
	var was := p.busts.carries
	p.busts.carries = func(_who: int) -> Array: return [null, []]
	var before := ears.heard
	p.busts._carry(b, a, 0.0)
	p.busts.carries = was
	tell("a live picture whose weapon is gone: its copy, errors", [b.arms == null, ears.heard - before], [true, 0])
	b.view.free()
	b.picture.free()
	b.holder.free()


## The one on the fifth place is put on one of the first four, and there are fewer than four (1269).
func _fifth(field: PortField) -> void:
	var s := field.state
	s.party = [[1, true], [COMPANION, false], [OTHERS[0], false], [OTHERS[1], false], [FIFTH, false]]
	s.leads = 1
	var c := PortPartyChoice.new()
	c.state = s
	c.data = data
	c.draft = [[1, true], [FIFTH, false]]
	var before := ears.heard
	c.apply(field.people.days)
	tell("the fifth moves up to a party of two: who is with him, errors", [s.party.map(func(p: Array) -> int: return p[0]), ears.heard - before], [[1, FIFTH], 0])


## A companion with an ability the player chose gives it back when he leaves, by whatever way, and has it again when he returns; games kept before that rule are put right when loaded (1260).
func _left_and_loaded(field: PortField) -> void:
	var s := field.state
	s.party = [[1, true], [COMPANION, false]]
	var has := func(of: PortState) -> int: return int(PortRecords.of(of, data, COMPANION)["ability"])
	var own: int = has.call(s)
	var lent := 1 if own != 1 else 2
	s.flags[PortCombo.LEVELS + (lent - 1) * 3] = 1
	PortCompanion.use_ability(s, data, COMPANION, lent)
	var got := [has.call(s)]
	field.people.days.party(COMPANION, 0, true)
	got.append(has.call(s))
	field.people.days.party(COMPANION, 1, false)
	got.append(has.call(s))
	tell("his ability: chosen, sent away, back again", got, [lent, own, lent])
	s.part(1)                                            # as before the rule: he is gone and has kept it
	var still: int = has.call(s)
	var kept: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(field)))
	field.free()
	var again := PortSave.go_on(root, kept, data, mods)
	tell("a game kept with him gone and the chosen one still his: before and after loading", [still, has.call(again.state)], [lent, own])
