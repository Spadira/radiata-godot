extends SceneTree
## The scripts beside movements outside of fights (beside.gd): do they do each thing in the round the disc says?
## godot --headless -s port/moves_beside_check.gd                 the rules, every order of the townspeople's plans whose movement makes noises, and figures of scenes
## godot --headless -s port/moves_beside_check.gd -- 601:9,416:16  these scenes, played: sparks, clang and shaking
## godot --headless -s port/moves_beside_check.gd -- cost         what a round of the people costs with 40 of them, half of them at such work

const NOISE := 0x75
const PLACE := {2: 1, 5: 3}  # part of a set in data/moves -> its place in a figure
## figure -> [set, movement, rounds, [[round, noise], ..], noises end when it goes]; rounds count from the order
const FIGURES := [[4062, 1, 1, 30, [[1, 200]], true], [4062, 1, 2, 30, [[1, 214]], false], [4129, 1, 1, 60, [[11, 219], [41, 139], [41, 116]], false],
		[4015, 1, 1, 60, [[11, 115], [11, 113]], false], [4026, 1, 2, 60, [[1, 214]], false]]

var _wrong := 0
var _cases := 0                    # and how many were tried
var _field: PortField              # the game that runs
var _people: Watch                 # its people


## People who note what scripts order.
class Watch extends PortPeople:
	var orders: Array = []         # [round, command, words, who, kind of the script]
	var now := 0                   # round

	## Notes it and does it.
	func command(op: int, bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
		if r.kind == PortBeside.KIND:
			orders.append([now, op, a.duplicate(), r.who])
		return super(op, bits, a, r)


## As it was before: no script beside a movement is run.
class Nobody extends PortBeside:
	## Nothing.
	func step(_who: int, _a: PortActor) -> void:
		pass


## One comparison.
func _say(ok: bool, what: String) -> void:
	if not ok or not what.begins_with("  "):
		print("%s %s" % ["right" if ok else "WRONG", what])
	_cases += 1
	_wrong += int(not ok)


## All of it.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	await process_frame
	Room.bare = true
	PortField.silent = true
	_field = PortField.new()
	_field.people.free()
	_people = Watch.new()
	_field.people = _people
	root.add_child(_field)
	_people.show_figures = false
	_field.set_physics_process(false)
	_field.set_process(false)
	_field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	_field.hand_out()
	if args and args[0] == "cost":
		_cost()
	elif args:
		await _scenes(args[0])
	else:
		_rules()
		_plans(data)
		_figures()
		_speeds()
	print(preload("res://port/verdict.gd").line("moves_beside_check", _cases, _wrong))
	OS.kill(OS.get_process_id())


## Somebody at the entrance with this set and nothing else to do.
func _body(who: int, part: int, set_of: int) -> PortPeople.One:
	var one := PortPeople.One.new()
	one.id = who
	one.guest = true
	one.sets = {PLACE[part]: set_of}
	_people.ones[who] = one
	if not _people._make(one):
		_people.ones.erase(who)
		return null
	one.actor.at = _field.jack.at
	one.actor.shown = true
	return one


## Command 23 as another script would give it. words behind the actor.
func _order(who: int, bits: int, words: Array) -> void:
	_people.command(0x23, bits & ~1, PackedInt64Array(words), PortScripts.open([0, 0, 0], 2, 1, who))


## So many rounds of this one alone.
func _run(one: PortPeople.One, rounds: int) -> void:
	for i in rounds:
		_people.now += 1
		if one.actor:
			one.actor.live()
			_people.beside_moves.step(one.id, one.actor)
			if one.actor:
				one.actor.note()


## He is sent away.
func _away(one: PortPeople.One) -> void:
	_people._leave(one)
	_people.ones.erase(one.id)


## What was ordered: [[round, noise], ..] since the last call.
func _heard() -> Array:
	var out := []
	for o: Array in _people.orders:
		if o[1] == NOISE:
			out.append([o[0], int(o[2][1])])
	_people.orders.clear()
	_people.now = 0
	return out


## The noises of a script by its table of marks: [[time, noise], ..].
func _table(words: Array) -> Array:
	var out := []
	var t := 0
	var i := 3
	while i < int(words[2]):
		var w := int(words[i])
		if w & 255 >= 0xf0:
			t = PortScripts.time_of(w) if w >> 28 & 7 == 3 else -1
			i += 1
			continue
		if w & 255 == NOISE:
			out.append([t, int(words[i + 2])])
		i += 1 + (w >> 8 & 255)
	return out


## The rules of a jump in time (Player_Rewind), with a script made up: noise 1 at 10, noise 2 from then on, noise 3 at 20, noise 9 at the end.
func _rules() -> void:
	var boundary := PortScripts.open([0, 0, 5, 0xb7fffff0, 0, 1, 3], PortBeside.KIND, 1, 1)
	_people.scripts.rewind(boundary, 0)
	_say(boundary.due == -524289 and PortScripts.time_of(0xb7fffff0) == 524287, "rewind and next event differ at the last positive 20-bit time")
	var words := [0, 0, 25, 0xb0000af0, 0x80000375, 0, 1, 100, 0xb0000af0, 0x00000375, 0, 2, 100, 0xb00014f0, 0x80000375, 0, 3, 100, 0x300014f0, 0xf00000f0, 0x00000375, 0, 9, 100, 0, 5, 3, 8, 13, 18, 19]
	var fast := PortActor.new()
	fast.moves = PortMoves.empty()
	fast.moves.sets[0] = "repeat_test"
	var clip := PortMoves.Move.new()
	clip.length = 30
	fast.moves.moves[2] = clip
	var beside := PortBeside.new(_people)
	beside._sets["repeat_test"] = {"2": words}
	_heard()
	fast.play(2, 0, 0, -1, true, true, true, {"speed": 65.0})
	beside.step(1, fast)
	fast._advance()
	beside.step(1, fast)
	var events := _heard().map(func(o: Array) -> int: return o[1])
	_say(events == [1, 2, 3, 1, 2, 3] and fast.moves.time == 5, "two whole passes and a partial one in a single round")

	var moves := PortMoves.empty()
	for row: Array in [[0.0, [], 10.0], [10.0, [1, 2], 20.0], [12.0, [2], 20.0], [20.0, [3], float(PortScripts.NEVER)], [25.0, [], float(PortScripts.NEVER)]]:
		var r := PortScripts.open(words, PortBeside.KIND, 1, 1)
		_heard()
		_people.scripts.rewind(r, row[0])
		var had := _heard().map(func(o: Array) -> int: return o[1])
		_say(had == row[1] and r.due == row[2], "put to time %d: noises %s, next at %s" % [row[0], had, r.due])
	var r := PortScripts.open(words, PortBeside.KIND, 1, 1)
	_people.scripts.rewind(r, 0)
	_heard()
	_people.scripts.go_by_time(r, 0, 9.5, moves)
	var before := _heard().size()
	_people.scripts.go_by_time(r, 9.5, 30, moves)
	_people.scripts.stop(r)
	_say(before == 0 and _heard().map(func(o: Array) -> int: return o[1]) == [1, 2, 3, 9], "each once on the way, the last at the end")


## Every order of command 23 in the plans that calls such a movement: each noise in the round its time in the movement is reached, again in each repeat.
func _plans(data: String) -> void:
	var all: Dictionary = PortKnown.json(data.path_join(PortBeside.OF_ROOMS))
	var orders := 0
	var who_all := {}
	var noises := {}
	for f: String in DirAccess.get_files_at(data.path_join("scripts/people")):
		var who := int(f)
		var number := PortPeople.file_of(who)
		var sets := all.keys().filter(func(k: String) -> bool: return k.begins_with("%d_2_" % number) and (FileAccess.file_exists(data.path_join("moves/%s.json" % k)) or FileAccess.file_exists(data.path_join("moves/%s.json.gz" % k))))
		if not sets:
			continue
		var plans: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/people/" + f)))
		for part: String in plans:
			if not plans[part] is Dictionary:
				continue
			for script: Variant in _scripts_in(plans[part]):
				for o: Array in _orders_in(script):
					var movement := int(o[1][1]) & 0xffffff
					for s: String in sets:
						if all[s].has(str(movement)) and _table(all[s][str(movement)]):
							orders += 1
							who_all[who] = true
							_one_order(who, int(s.get_slice("_", 2)), movement, o, all[s][str(movement)], noises)
							break
	_say(orders >= 42, "%d orders of %d people, noises %s" % [orders, who_all.size(), noises.keys()])


## All scripts of one plan: lists of words, some steps down.
func _scripts_in(x: Variant) -> Array:
	if x is Array:
		return [x]
	var out := []
	for key: String in x if x is Dictionary else {}:
		if key != "text":
			out.append_array(_scripts_in(x[key]))
	return out


## [[bits, words behind the actor], ..] of all commands 23 with a movement of work.
func _orders_in(words: Array) -> Array:
	var out := []
	var i := 3
	var end := int(words[2]) if int(words[2]) > 0 else words.size()
	while i < end:
		var w := int(words[i])
		if w & 255 >= 0xf0:
			i += 1
			continue
		var n := w >> 8 & 255
		var bits := w >> 16 & 255
		var a := words.slice(i + 1, i + 1 + n)
		if w & 255 == 0x23 and bits >> 6 == 0:
			if bits & 1:
				a = a.slice(1)
			if a.size() > 1 and int(a[1]) >> 24 == 2:
				out.append([bits, a])
		i += 1 + n
	return out


## One of them, played: rounds against the times of the table.
func _one_order(who: int, set_of: int, movement: int, o: Array, words: Array, noises: Dictionary) -> void:
	var one := _body(who, 2, set_of)
	if not one:
		_say(false, "%d has no figure" % who)
		return
	_heard()
	_order(who, o[0], o[1])
	var a := one.actor
	var speed := a.motion_speed
	var from: float = a.with_order.from
	var glide := a.moves._glide
	var end := a.moves.end()
	var again := a.again
	var rounds := int(end * (1 if again == 0 else 2) / speed + glide / speed) + 2
	_run(one, rounds)
	var want := []
	for turn in (1 if again == 0 else 2):
		for row: Array in _table(words):
			if row[0] >= 0 and row[0] <= end and (row[0] >= from):
				var at: float = (row[0] - from + glide + turn * (end - from)) / speed
				want.append([ceili(at - 0.0001) + 1, row[1]])      # the round of the order shows the start
				noises[row[1]] = true
	var had := _heard().filter(func(x: Array) -> bool: return x[0] <= rounds)
	var ok := had.size() == want.size()
	for i in mini(had.size(), want.size()):
		ok = ok and had[i][1] == want[i][1] and had[i][0] == want[i][0]
	_say(ok, "  %d movement %d speed %.1f glide %d from %d end %d again %d: %s, by the table %s" % [who, movement, speed, glide, from, end, again, had, want])
	_away(one)


## Figures that scenes bring.
func _figures() -> void:
	for row: Array in FIGURES:
		var one := _body(row[0], 5, row[1])
		if not one:
			_say(false, "%d has no figure" % row[0])
			continue
		_heard()
		_order(row[0], 0, [6, 4 << 24 | row[2]])
		_run(one, row[3])
		var had := _heard()
		_say(had == row[4], "figure %d movement %d: %s" % [row[0], row[2], had])
		_people.orders.clear()
		_away(one)
		_say(row[5] == _people.orders.any(func(o: Array) -> bool: return o[1] == 0x76), "  its noise ends when it goes: %s" % row[5])
	var stands := _body(4102, 5, 1)
	if stands:
		_order(4102, 0, [6, 4 << 24 | 1])
		_run(stands, 200)
		_say(stands.actor.moves.time == 51, "figure 4102 stands still at %s after 200 rounds" % stands.actor.moves.time)
		_away(stands)


## Command 23 with bit 10h, command 24 with 1: the running movement goes so fast; the next order has its own again.
func _speeds() -> void:
	var one := _body(1107 - 1082, 2, 11)
	var a := one.actor
	_order(one.id, 0x10, [6, 2 << 24 | 58, 0x40000000])
	_run(one, 11)                                       # the first round of an order only shows its start
	_say(a.moves.time == 20, "ordered with 2.0: at %s after 11 rounds" % a.moves.time)
	_people.command(0x24, 0, PackedInt64Array([1, 0x3f000000]), PortScripts.open([0, 0, 0], 2, 1, one.id))
	_run(one, 10)
	_say(a.moves.time == 25, "set to 0.5: at %s after 10 more" % a.moves.time)
	_heard()
	_people.command(0x24, 0, PackedInt64Array([4, 0x42be0000]), PortScripts.open([0, 0, 0], 2, 1, one.id))      # 95
	_run(one, 1)
	_say(a.moves.time == 95 and _heard() == [[1, 62]], "put to 95: there after one round, with the noise of that time")
	_order(one.id, 0, [7, 2 << 24 | 58])
	_run(one, 11)
	_say(a.moves.time == 10, "the next order without a speed: at %s after 11" % a.moves.time)
	_away(one)


## Scenes with their sparks. list: FILE:SCRIPT,...
func _scenes(list: String) -> void:
	for x in list.split(","):
		_field.state.flags.fill(0)
		_people.scripts.runs.clear()
		_field.state.after = [0, 0]
		_people.scene_over()
		_field.enter("a3", 1)
		_people.orders.clear()
		_people.play_scene(int(x.get_slice(":", 0)), int(x.get_slice(":", 1)))
		var i := 0
		var again := true                                # one with a way for its makers only brings its room and people at first (flag 1f40), then it is begun once more
		while i < 20000:
			i += 1
			if not _people.scripts.running(1, -1):
				if not again or not _people._of_scene.get(x.get_slice(":", 1), {}).get("", []).has(float(0x1f40)):
					break
				again = false
				_people.play_scene(int(x.get_slice(":", 0)), int(x.get_slice(":", 1)), false)
			_people.now = i
			_field._talk = i % 12 == 0
			_field._talk_way = randi() % 3 - 1                # some ask again until it is the right answer
			_field._physics_process(1.0 / 60)
			if _field._busy:
				await process_frame
		var seen := {}
		for o: Array in _people.orders:
			seen.get_or_add("%d %02x %s" % [o[3] & 0xffff, o[1], str(o[2][1]) if o[1] == NOISE else ""], []).append(o[0])
		_say(not seen.is_empty(), "scene %s, %d rounds: %s" % [x, i, seen])


## The time of one round of everybody, with 40 people in the room.
func _cost() -> void:
	var some := []
	for i in 40:
		var one := _body((1107 - 1082) | (i + 1) << 16, 2, 11)
		if one:
			some.append(one)
			if i % 2:
				_order(one.id, 0x20, [6, 2 << 24 | 58, 0xffffffff])
	var with := _people.beside_moves
	for go in 6:
		_people.beside_moves = with if go % 2 else Nobody.new(_people)
		var t := Time.get_ticks_usec()
		for i in 600:
			_people.step()
		print("%d people %s: %.3f ms a round" % [some.size(), "with the scripts" if go % 2 else "without", (Time.get_ticks_usec() - t) / 600000.0])
	print("noises ordered: %d" % _heard().size())
