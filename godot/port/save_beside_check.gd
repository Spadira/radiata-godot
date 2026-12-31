extends SceneTree
## Saved while a script runs beside the player, who is free to open the menu: -s port/save_beside_check.gd [-- lifts | watch | sands | met | old .. | every [ROOM ..]]
## A saved game holds no script. What such a script has only half done must not stay so for good: the clock it has stopped, the mark of a floor that is just sinking.
## The lifts of the Dwarf Tunnel both ways, Joaquel's watch and the sand floors of the City of White Nights are saved every second, loaded, and must then be as if the script had been ended.

const LIFTS := ["1be", "1c0", "1c1", "1c3", "1cb"]      # rooms with a lift
const SANDS := "18a"
const WATCH := ["30b", 83]         # Joaquel's room and he

var wrong := 0
var _cases := 0                    # and how many were tried
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var field: PortField               # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## All tests, one after the other.
func _go() -> void:
	await process_frame
	var asked := OS.get_cmdline_user_args()
	for room: String in LIFTS if not asked or "lifts" in asked else []:
		for number: int in [100, 101]:
			await _beside(room, 3, number, 1, func() -> bool: return field.state.clock_stands)
	if not asked or "watch" in asked:
		await _beside(WATCH[0], 2, 100, WATCH[1], func() -> bool: return field.state.clock_stands)
	for number: int in range(150, 198, 2) if not asked or "sands" in asked else []:
		await _beside(SANDS, 3, number, 1, func() -> bool: return true)
	for room: String in (LIFTS if asked.size() < 2 else Array(asked.slice(1))) if asked and asked[0] == "every" else []:
		for number: int in [100, 101]:
			await _every(room, number)
	if not asked or "met" in asked:
		_met()
	if not asked or "old" in asked:
		_old()
	print(preload("res://port/verdict.gd").line("save_beside_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## One line of the check.
func _say(right: bool, what: String) -> void:
	_cases += 1
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## A game that stands in this room, on day 40 at 9:00, free to walk.
func _open(room: String) -> void:
	if is_instance_valid(field):
		field.free()
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(data, Mods.new("", false), room, 1)
	field.people.message.sound = null
	field.hand_out()
	field.state.clock = 40 * PortState.DAY + 9 * PortState.HOUR
	_rounds(200)


## Rounds of the game in which no creature begins a fight: one that walks by would take him from the player by chance, and that is no fault of the saving (_met looks after it).
func _rounds(n: int) -> void:
	for i in n:
		field.people.wild.calm = 60
		field._physics_process(1.0 / 60)


## Marks of the sand floors that are on.
func _sinking() -> Array:
	return ([0x109] + range(0x24c, 0x25f) + range(0x260, 0x264)).filter(func(f: int) -> bool: return field.state.flags[f] != 0)


## Lets this script run, saves every second in which the menu would open and the thing in question is so, and loads each of these games.
func _beside(room: String, kind: int, number: int, who: int, asks: Callable) -> void:
	_open(room)
	if number == 101 and kind == 3:                      # he goes up first
		var up := field.people.scripts.start(kind, 100, who)
		for i in 3600:
			field._physics_process(1.0 / 60)
			if up.pc == 0:
				break
	var one: PortPeople.One = field.people.ones.get(who)
	if kind == 2 and not one.actor:
		field.people.command(3, 1, PackedInt64Array([who, 0x10001]), PortScripts.open([0, 0, 0], 1, 0, 1))
	var r := field.people.scripts.start(kind, number, who)
	var kept := []
	var i := 0
	var each := 300 if room == SANDS else 60             # 24 floors, and each goes on as long as he lies on it
	while r and r.pc and i < (720 if room == SANDS else 2400):
		field._physics_process(1.0 / 60)
		i += 1
		if i % 60 == 0:
			await process_frame
			if i % each == 0 and field.may_open_menu() and asks.call():
				kept.append([i / 60, JSON.stringify(PortSave.take(field))])
	var name := "%s script %d.%d" % [room, kind, number]
	if not kept:
		_say(false, name + ": there was no second to save in, it ran %d rounds" % i)
		return
	var bad := []
	for k: Array in kept:
		var next := PortSave.go_on(root, JSON.parse_string(k[1]), data, Mods.new("", false), field)
		if not next:
			bad.append("second %d cannot be loaded" % k[0])
			continue
		field = next
		field.people.show_figures = false
		field.set_physics_process(false)
		field.set_process(false)
		field.people.message.sound = null
		_rounds(150)
		var was := field.state.clock
		_rounds(120)
		if field.state.clock == was:
			bad.append("second %d: the clock stands" % k[0])
		if _sinking():
			bad.append("second %d: floors marked %s" % [k[0], _sinking()])
		if not field.may_open_menu():
			bad.append("second %d: he is not free" % k[0])
	_say(bad.is_empty(), "%s: saved %d times in %d seconds and loaded%s" % [name, kept.size(), i / 60, ", all goes on" if not bad else ": " + ", ".join(bad)])


const FREE_WITHIN := 1200          # rounds, 20 s: so long the longest ride and the way off the lift last
const SLOW := 40                   # milliseconds every task of the threads is made to wait in every second load

## Saves in EVERY round of the ride in which the menu would open, and loads each of these games twice, one right after the other, the second time while the threads are kept busy.
## He must be free within FREE_WITHIN and stay so for a second, the clock must run then, he must stand on ground and be able to take a step.
func _every(room: String, number: int) -> void:
	_open(room)
	if number == 101:
		var up := field.people.scripts.start(3, 100, 1)
		for i in 3600:
			field._physics_process(1.0 / 60)
			if up.pc == 0:
				break
	var r := field.people.scripts.start(3, number, 1)
	var kept := []
	for i in 2400:
		if not r or not r.pc:
			break
		field._physics_process(1.0 / 60)
		if field.may_open_menu():
			kept.append([i, JSON.stringify(PortSave.take(field)), field.jack.at.round()])
	var bad := []
	var latest := 0
	var held := {}                                       # why he was not free 270 rounds after loading -> [how often, first round of the ride]
	for k: Array in kept:
		for time in 2:
			if time:
				for n in 24:
					WorkerThreadPool.add_task(func() -> void: OS.delay_msec(SLOW), true)
			var next := PortSave.go_on(root, JSON.parse_string(k[1]), data, Mods.new("", false), field)
			if not next:
				bad.append("round %d cannot be loaded" % k[0])
				continue
			field = next
			field.people.show_figures = false
			field.set_physics_process(false)
			field.set_process(false)
			field.people.message.sound = null
			var free := 0
			var n := 0
			while n < FREE_WITHIN and free < 60:
				_rounds(1)
				n += 1
				free = free + 1 if field.may_open_menu() and (free or n >= PortField.FREE_AFTER + 30) else 0
				if n == 270 and not field.may_open_menu():
					var why := "air %s, flags %d %d, answers %s, busy %s, leaving %s, dark %.1f, scripts %s" % [field.jack.in_air(), field.state.flags[0], field.state.flags[0x63], field.people.holds_leader(),
							field._busy, field.people.leaving, field.people.dark, field.people.scripts.runs.filter(func(x: PortScripts.Run) -> bool: return x.pc > 0 and x.kind == 3).map(func(x: PortScripts.Run) -> int: return x.number)]
					held.get_or_add(why, [0, k[0], field.jack.at.round()])[0] += 1
			latest = maxi(latest, n)
			var was := field.state.clock
			field._physics_process(1.0 / 60)
			field.ground.under(field.jack.at)
			var faults := []
			if free < 60:
				faults.append("he is not free after %d rounds" % n)
			if field.state.clock == was:
				faults.append("the clock stands")
			if field.ground.word < 0 or absf(field.ground.y - field.jack.at.y) > 30:
				faults.append("no ground under him")
			if field.ground.shut_in(field.jack.at):
				faults.append("shut in")
			if faults:
				bad.append("round %d at %s, load %d, now at %s: %s" % [k[0], k[2], time + 1, field.jack.at.round(), ", ".join(faults)])
		await process_frame
	for why: String in held:
		print("       270 rounds after loading %d times not free, first from round %d, at %s: %s" % [held[why][0], held[why][1], held[why][2], why])
	_say(bad.is_empty() and not kept.is_empty(), "%s script 3.%d: saved in each of %d rounds, loaded twice; free after %d rounds at the latest" % [room, number, kept.size(), latest])
	for b: String in bad.slice(0, 8):
		print("       ", b)
	if bad:
		print("       %d in all" % bad.size())


## Whoever is put at an entry because the game was saved in a shaft has the whole time without fights from there on, even if every creature of the room stands on him at once.
## Without that a fight could begin a second after he was set down, and he was not free (Port: 1022).
func _met() -> void:
	var tried := 0
	for room: String in LIFTS:
		_open(room)
		var up := field.people.scripts.start(3, 100, 1)
		var kept: Array[String] = []
		for i in 3600:
			field._physics_process(1.0 / 60)
			if i % 60 == 59 and field.may_open_menu():
				kept.append(JSON.stringify(PortSave.take(field)))
			if not up or up.pc == 0:
				break
		var set_down := 0                                  # the round in which he was put at an entry; from some heights of the ride he can walk off by himself
		var began := 0
		for d: String in kept:
			field = PortSave.go_on(root, JSON.parse_string(d), data, Mods.new("", false), field)
			field.people.show_figures = false
			field.set_physics_process(false)
			field.set_process(false)
			field.people.message.sound = null
			field.note = ""
			for n in range(1, 900):
				if not set_down and n > PortField.FREE_AFTER + 1:
					break
				var before := field.jack.at
				if set_down:
					for one: PortPeople.One in field.people.ones.values():
						if one.actor and one.id & 0xffff > 1000:
							field.people.wild.touched[one.id] = true
				field._physics_process(1.0 / 60)
				if not set_down and n >= PortField.FREE_AFTER and field.jack.at.distance_to(before) > 100:
					set_down = n
					_say(field.people.back_at.distance_to(field.jack.at) < 1, "%s: that entry is where he comes back to from now on" % room)
				if field.note:
					began = n
					break
			if set_down:
				break
		if not set_down:
			print("       %s: at every height of the way he can walk off by himself" % room)
			continue
		tried += int(began > 0)
		if began:                                          # the fight has counted as won, and the room was made anew
			_rounds(300)
			_say(not field.ground.shut_in(field.jack.at), "%s: after that fight he can take a step, at %s" % [room, field.jack.at.round()])
		_say(not began or began >= set_down + PortField.CALM, "%s: %d games of the way, put at an entry in round %d, all creatures touch him from then on: %s" % [room, kept.size(), set_down,
				"a fight in round %d" % began if began else "nobody fights him"])
	_say(tried > 0, "in %d rooms with a lift a creature fights him after that" % tried)


## Games saved with an older version: a clock and floors that a script has left so are set right, but a clock that the story has stopped goes on standing.
func _old() -> void:
	for x: Array in [["after 508.8, before 507.1", [0x3eb, 0x3ec, 0x3ed, 0x3f4, 0x3f5, 0x3f8, 0x3f9], false], ["at the end of the human side", [0x3eb, 0x3ed, 0x3f5, 0x3f7, 0x3fd, 0x401, 0x417, 0x404, 0x418, 0x408, 0x42c, 0x411], false],
			["at the beginning, 500.5", [], true], ["502.2", [0x3eb, 0x3ec], true], ["750.1", [0x3eb, 0x3ec, 0x3ed, 0x41a], true]]:
		_open("a3")
		for f: int in x[1]:
			field.state.flags[f] = 1
		field.state.flags[0x109] = 1
		field.state.flags[0x25e] = 1
		var d: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(field)))
		d.state.clock_stands = true
		var got: Dictionary = PortSave._values(d).state
		_say(got.clock_stands == x[2] and not got.flags[0x109] and not got.flags[0x25e], "an old game, %s: the clock %s, the floors are free" % [x[0], "goes on standing" if got.clock_stands else "runs"])
