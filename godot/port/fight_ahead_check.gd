extends SceneTree
## Is what a fight and a scene need read and built before their round (ahead.gd, scene_ahead.gd, fight_zoom.gd)?   -s port/fight_ahead_check.gd
## A room with creatures: whom their scripts would call to a fight is known before anybody is touched. The fight itself: behind the old picture its bodies are put in
## one piece a round, all are there before the new room shows, and nobody acts a round earlier or later than without. A mage begins to call: the figures of the
## spell are built before it strikes. A room that names scenes: their files are read. The parts with bodies and pictures need a window; without one only the rest.

const WILD := "113"                # room with creatures that start fights by themselves
const CREATURE := 1019             # one of them
const OUT := 0x1605                # flag that says one of them is out; four of a group of eight are on in a new game, which ones is chance
const WHERE := "119"               # and where those fights take place
const FOES := [1020, 1018]         # opponents of the fight
const MAGE := 47                   # who comes along and can cast
const WAITS: int = PortFightZoom.HOLDS + PortFightZoom.RUNS_OUT + PortFightOpening.LASTS      # rounds the way into a fight takes: the old picture, then the flight of the camera

var _wrong := 0                    # how many tests failed
var _data := ""                    # folder of the converted data
var _field: PortField              # the game


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints what came out, and what should have.
func _tell(what: String, here: Variant, there: Variant) -> void:
	_wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## All parts.
func _go() -> void:
	await process_frame
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_blows()
	_order()
	await _drawn_once()
	PortField.silent = true
	PortFightZoom.wanted = true
	_field = PortField.new()
	_field.fights = true
	_field.state.clock = 12 * PortState.HOUR
	root.add_child(_field)
	_field.set_physics_process(false)
	_field.set_process(false)
	if not _field.start(_data, Mods.new(_data.path_join("../mods"), false), "1", 1):
		print("WRONG  the room does not open\n1 WRONG")
		OS.kill(OS.get_process_id())
		return
	await _scenes()
	await _creatures()
	if DisplayServer.get_name() != "headless":
		await _fight()
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## So many rounds, with a breath for the threads.
func _rounds(many: int) -> void:
	for i in many:
		_field._physics_process(1 / 60.0)
		_field._process(1 / 60.0)
		await process_frame


## Sets of movements read by another thread give the same orders and bodies as those read here.
func _blows() -> void:
	var other := []
	var many := 0
	for f: String in Array(DirAccess.get_files_at(_data.path_join("battle/moves"))).slice(0, 60):
		var set_name := f.get_basename()
		var path := _data.path_join("battle/moves").path_join(f)
		PortBlows.order(_data, set_name)
		var ordered := PortBlows._tasks.has(path)
		var b := PortBlows.open(_data, set_name, {}, [], {})
		var here := PortBlows._read(JSON.parse_string(FileAccess.get_file_as_string(path)))
		many += 1
		if not ordered or b.orders != here[0] or b._bodies != here[1] or b._floors != here[2] or PortKnown.json(path) != here[3]:
			other.append(set_name)
	_tell("%d sets of movements read by other threads: those that differ" % many, other, [])


## The rooms of a scene are read in the order in which it goes to them, also those of the part it goes on as (Cmd01): the opening goes from part 1 to 13 before the rooms of part 1 come. And who
## has something on that his scripts show is known.
func _order() -> void:
	var stage := PortStageAhead.new()
	stage._look(JSON.parse_string(FileAccess.get_file_as_string(_data.path_join("scripts/scenes/500.json"))), 500, 1)
	_tell("rooms of the opening, in their order", stage._coming, ["6", "138", "180", "87"])
	var file := func(who: int) -> Variant: return JSON.parse_string(FileAccess.get_file_as_string(_data.path_join("scripts/people/%d.json" % who)))
	_tell("a weapon is shown by the scripts of 123 and 11", [PortWornAhead.shows(file.call(123)), PortWornAhead.shows(file.call(11))], [true, false])


## Several rounds before one picture: the display is drawn once, behind the last of them, with what that one has left; and so in rounds in which it stands still.
func _drawn_once() -> void:
	var flat := PortFlat.open(_data, "fight")
	root.add_child(flat)
	var piece := PortFlat.Piece.new()
	var thing := PortFlat.Thing.new(flat, 0)
	thing.pieces.append(piece)
	flat.things.append(thing)
	var seen := []                                      # how broad the piece was in each drawing
	flat.draw.connect(func() -> void: seen.append(piece.size.x))
	for i in 3:
		await process_frame
	for stands: bool in [false, true]:
		await physics_frame
		seen.clear()
		for i in 3:
			if stands:
				flat.rest()
			else:
				flat.step()
			piece.size.x += 1                                 # some of it is changed behind its round
		var broad := piece.size.x
		await process_frame                                # comes before the nodes have theirs
		await process_frame
		_tell("three rounds%s in one picture: the display is drawn" % (" of standing still" if stands else ""), seen, [broad])
	flat.queue_free()


## The scenes a room names are read while he is in it, and forgotten in a room that names others.
func _scenes() -> void:
	await _rounds(40)
	var named := []
	PortSceneAhead.named_in(JSON.parse_string(FileAccess.get_file_as_string(_data.path_join("scripts/rooms/1.json"))), named)
	var paths := named.map(func(n: int) -> String: return PortSceneAhead._file(_data, n)).filter(func(p: String) -> bool: return FileAccess.file_exists(p))
	OS.delay_msec(200)
	_tell("scenes room 1 names", paths.size() > 0, true)
	_tell("those that are not read ahead", paths.filter(func(p: String) -> bool: return not PortKnown.have(p)), [])
	_field.people.command(PortSceneAhead.BEGINS, 0, PackedInt64Array([named[0]]), PortScripts.open([0, 0, 0], 1, 0, 1))
	_tell("the first of them begins and was taken from there", PortKnown._tasks.has(PortSceneAhead._file(_data, named[0])), false)
	_tell("its scripts", _field.people._of_scene.is_empty(), false)
	_field.people.scene = 0


## Creatures stand about: whom their scripts name is read, and the room of the fight.
func _creatures() -> void:
	_field.state.flags[OUT] = 1
	_field._through(WILD, 1)
	for i in 400:
		await _rounds(1)
		if _field.room.id == WILD and _field._ahead._beasts:
			break
	await _rounds(120)
	_tell("in room", _field.room.id, WILD)
	_tell("creature %d was looked at" % CREATURE, _field._ahead._beasts.keys().any(func(k: Array) -> bool: return k[0] == CREATURE), true)
	_tell("where they would fight is ordered", PortStock._tasks.has(PortStock._key("room", WHERE, _field.mods)) or DisplayServer.get_name() == "headless", true)
	var set_name := "%d_3_" % PortPeople.file_of(CREATURE)
	_tell("their blows are read", (PortBlows._tasks.keys() + PortBlows._known.keys()).any(func(p: String) -> bool: return p.get_file().begins_with(set_name)), true)
	_tell("no fight yet", _field.fight == null, true)


## One fight with its way in.
func _fight() -> void:
	_field.hand_out()
	_field.state.party.clear()
	_field.state.party.append([MAGE, 0])
	var days := _field.people.days
	days.back = _field.people.room
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	for k in FOES.size():
		days.against(FOES[k], k, PackedInt64Array([160 + k, 20, 1]))
	days.fighting = true                                 # named and decided in the same round, as scripts do
	await _rounds(1)
	var fight := _field.fight
	if not fight or not is_instance_valid(_field.zoom):
		_tell("the fight has begun behind the old picture", false, true)
		return
	_tell("bodies in the round it begins", fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor.figure != null).size(), 0)
	var pieces := fight.later.size()
	var most := 0
	var waited := 1
	var stood := 0                                       # rounds in which the old picture did not move yet: it waits for the first pictures of the new room
	var clock := 0.0
	var bare := 0
	while is_instance_valid(_field.zoom) and waited < 1000:
		var before := fight.later.size()
		await _rounds(1)
		waited += 1
		if is_instance_valid(_field.zoom) and _field.zoom.visible:
			stood += int(_field.zoom._time == clock)
			clock = _field.zoom._time
		most = maxi(most, before - fight.later.size())
		if is_instance_valid(_field.zoom) and _field.zoom._time > PortFightZoom.HOLDS + PortFightZoom.RUNS_OUT:
			bare += int(fight.later.size() > 0)
	_tell("%d pieces; put in in one round at most" % pieces, most, 1)
	_tell("rounds the new room shows without all of them", bare, 0)
	_tell("fighters without a body", fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor.figure == null).size(), 0)
	_tell("Jack holds what he wears", fight.led.arms != null and not fight.led.arms._arms.is_empty(), true)
	_tell("the mark and %d sparks lie ready" % 7, [_field.fight_show._mark != null, _field.fight_show._spent[PortFightShow.SWING].size() + _field.fight_show._spent[PortFightShow.SPARK].size()], [true, 7])
	_tell("the way in is as long as the original's, %d rounds, %d of them standing" % [waited, stood], absi(waited - stood - WAITS) <= 3, true)
	await _spell(fight)


## The mage calls: what the spell sends off is built meanwhile.
func _spell(fight: PortFight) -> void:
	var mage: PortFighter
	for f in fight.fighters:
		(f.actor as PortFighter).brain = null
		f.values.record["hp"] = f.values.most_hp()
		if f.id == MAGE:
			mage = f.actor
	mage.halt()
	var foe: PortFighter = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor
	mage.target = foe
	mage.at = foe.at + Vector3(0, 0, 300)
	mage._find_ground()
	var store := fight.missiles.store
	var began := false
	for i in 200:
		began = began or mage.spell.big(mage, 1, foe)
		if began:
			break
		await _rounds(1)
	_tell("the mage begins to call", began, true)
	var late := store.late
	var built := store.built
	var cast := mage.spell.cast
	var before := 0
	for i in 600:
		mage.spell.hold = i < 60                             # long enough for one figure a round
		if mage.spell.cast == cast:
			before = store.built - built
		await _rounds(1)
	_tell("he has let it go", mage.spell.cast > cast, true)
	_tell("figures built while he called", before > 0, true)
	print("   %d figures; %d more when it struck, %d of all built when they were needed; %d wait for the next spell" % [before, store.built - built - before, store.late - late, store._many()])
	_tell("those that were built late", store.late - late, 0)
