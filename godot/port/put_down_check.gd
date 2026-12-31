extends "res://port/special_check.gd"
## Saved in the middle of a lift's shaft or on a sand floor that sinks, loaded, and then something brings him back to the place that is noted for him: a fight won, fled or lost, midnight, another hour,
## the scene behind a lost duel, the room made anew, a fight that cannot begin, saving once more. Afterwards he must be free, stand on a floor and be able to take a step (docs/_phys.md, 1022).
## Each of them before he is put at an entry (round 30) and after it (round 200): put_down_check.gd -- [ROOM ..]

const RIDES := [["1be", 101], ["1c1", 101], ["1c3", 101], ["1cb", 101], ["1be", 100], ["1c3", 100], ["18a", 150], ["18a", 160], ["18a", 170], ["18a", 180]]      # room and script that carries him
const FOE := 1020                  # whoever is fought
const THERE := 0x142               # and where
const BEFORE := 30                 # rounds after loading: he is still in the shaft,
const AFTER := 200                 # he stands at the entry
const SAVES := [1, 2, 60, 118, 119, 120, 121]      # rounds after loading in which it is saved once more; the autosave writes the same (PortSave.take)

var _shafts := 0                   # games whose loading has put him down
var _refused := 0                  # moments in which one could not save


## Every ride, every way back.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	no_creatures = true
	var asked := OS.get_cmdline_user_args()
	for x: Array in RIDES:
		if asked and not x[0] in asked:
			continue
		var d := await _saved_on_it(x[0], x[1])
		if not d:
			tell("%s script %d: a game could be saved on it" % x, false, true)
			continue
		var name_ := "%s script %d" % x
		await _load(d)
		await _good(name_ + ", only loaded")
		for when: int in [BEFORE, AFTER]:
			for how: String in ["won", "fled", "lost", "scene", "midnight", "hour", "again", "cannot"]:
				await _load(d)
				await play(when)
				await _good("%s, %s in round %d" % [name_, how, when], await _happens(how))
		for when: int in SAVES:
			await _load(d)
			await play(when)
			if not field.may_open_menu():
				_refused += 1
				continue
			var again: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(field)))
			await _load(again)
			await _good("%s, saved again in round %d and loaded" % [name_, when])
	print("  %d of the rides end in a shaft without the help; %d times it could not be saved again" % [_shafts, _refused])
	print(preload("res://port/verdict.gd").line("put_down_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## A game saved while this script carries him: the one after whose loading no step is possible, else the last there was; {} = none.
func _saved_on_it(id: String, number: int) -> Dictionary:
	if not await open(id, 1):
		return {}
	if number == 101:                                    # he goes up first
		var up := field.people.scripts.start(3, 100, 1)
		await play(3600, func() -> bool: return up == null or up.pc == 0)
	var r := field.people.scripts.start(3, number, 1)
	var kept: Array[String] = []
	for i in 80:                                          # in 1be he walks 20 seconds to the lift first
		await play(30)
		if not r or not r.pc:
			break
		if field.may_open_menu():
			kept.append(JSON.stringify(PortSave.take(field)))
	for n in kept.size():
		var d: Dictionary = JSON.parse_string(kept[(n + kept.size() / 2) % kept.size()])      # the middle first
		await _load(d)
		await play(10)
		if field.ground.shut_in(field.jack.at):
			_shafts += 1
			return d
	return JSON.parse_string(kept[-1]) if kept else {}


## Goes on with this game, with real fights.
func _load(d: Dictionary) -> void:
	field.queue_free()
	await process_frame
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.fights = true
	field.saved = JSON.parse_string(JSON.stringify(d))
	if not field.start(data, Mods.new(data.path_join("../mods"), false), d.room, 1):
		tell("room %s is loaded" % d.room, false, true)
	seen_rooms = [d.room]


## Lets it happen, and says whether it did.
func _happens(how: String) -> bool:
	var day: int = field.state.clock / PortState.DAY
	var next_day := func() -> bool: return field.state.clock / PortState.DAY > day and not field.people.days.night
	match how:
		"midnight":
			field.state.clock = day * PortState.DAY + PortState.LATEST - 5
			return field.state.clock_stands or await play(400, next_day)
		"hour":
			field.people.days.wake(8 << 8, 0)
			return await play(400, next_day)
		"again":
			field._again(field.people.room)
			return true
	var days := field.people.days
	field.fights = how != "cannot"
	days.fight = {room = THERE, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = PortFightEnd.USUAL if how == "scene" else PortFightEnd.WILD}
	field.state.after = [805, 1] if how == "scene" else [0, 0]
	days.against(FOE, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	if how == "cannot":
		await play(2)
		return not days.fighting and not field.fight
	if not await play(400, func() -> bool: return field.fight != null):
		return false
	await play(60)
	field._leave_fight()
	field._between({won = PortFightEnd.WON | 12, fled = PortFightEnd.LOST | PortFightEnd.FLED, lost = PortFightEnd.LOST | 5, scene = PortFightEnd.LOST | 5}[how])
	return not field.fight


## He is free, and has a floor and a way.
func _good(what: String, did := true) -> void:
	for i in 60:                                         # texts of a scene are pressed away
		if await play(30, at_leisure) and i > 9:
			break
		field._on = true
		field._talk = field.people.message.up
	field._talk = false
	await play(150)
	var at := field.jack.at
	field.ground.under(at)
	var stands_ := field.ground.word >= 0 and absf(field.ground.y - at.y) < 30
	tell("%s: it happened, he is free, stands on a floor, can take a step (%s, %s)" % [what, field.room.id, at.round()], [did, field.may_open_menu(), stands_, not field.ground.shut_in(at)], [true, true, true, true])
