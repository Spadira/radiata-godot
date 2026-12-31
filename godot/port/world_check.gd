extends SceneTree
## Small rules of the world beside those of the original, each with made-up scripts or one source of particles: godot --headless -s port/world_check.gd

const GO := 1 << 31  # top bit of a command: the next one in the same turn

var wrong := 0  # how many lines differ


## People who only hand out the scripts of this check.
class Stage:
	extends PortPeople
	var files := {}                # [kind, number] -> words

	## The words of a script, [] = there is none.
	func words_of(kind: int, number: int, _who: int) -> Array:
		return files.get([kind, number], [])


## Every part, one after the other.
func _initialize() -> void:
	_go()


## The parts; the last one has to wait for pictures.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_speakers()
	_born_bits(data)
	_scripts()
	_particles(data)
	_cameras()
	_usual_moves(data)
	await process_frame
	await _doors_and_pace(data)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## One command with its arguments. bits: its eight bits; go: the next one follows at once.
func _c(op: int, bits: int, a: Array, go := true) -> Array:
	return [op | a.size() << 8 | bits << 16 | (GO if go else 0)] + a


## A file with these commands. closing: the part for being stopped, with a label of kind 7 before it.
func _file(commands: Array, closing: Array = []) -> Array:
	var w := [0x445645, 0, 0]
	for c: Array in commands:
		w.append_array(c)
	if closing:
		var label := w.size()
		w.append(7 << 28 | 0xf0)
		for c: Array in closing:
			w.append_array(c)
		w[2] = w.size()
		w.append_array([1, label])
	return w


## Sets a flag of the game.
func _flag(n: int) -> Array:
	return _c(0x10, 0, [0x10000 | n])


## Who speaks: the number for whoever leads is Jack, 0 the one the script belongs to.
func _speakers() -> void:
	var m := PortMessage.new()
	root.add_child(m)
	var name_of := func(who: int) -> String: return "person %d" % who
	var out := []
	for n in [1, 2, 3]:
		m.start(0, [[PortScripts.LEADER, 0, 7], [{who = n, text = "?", wait = -1, key = true}]], name_of, 20)
		out.append([m.speaker(), m._name.text])
	tell("a line knows the leader, its own person and others as speakers", out, [[1, "person 1"], [20, "person 20"], [7, "person 7"]])
	m.free()


## What the file of a figure says of its body: people stand on the ground, a thing of the story stays where a script puts it, and a script may change that.
func _born_bits(data: String) -> void:
	var all := PortBodies.open(data)
	var out := []
	for who in [1, 2083, 4282]:                          # Jack, a figure that can be kicked, the light round Ridley in 760:3
		var bits := all.bits_of(who, 1)
		var a := PortBeast.new()
		a.moves = PortMoves.empty()
		a.embody(int(bits[0]), int(bits[1]) == 1)
		out.append([a.on_ground, a.bumps, a.can_be_kicked])
		a.ground_bits(1, true)
		out[-1].append(a.on_ground)
		a.let_go()
		out[-1].append(a.on_ground)
	tell("held by the ground, bumps, can be kicked, held after an order, held when let go", out, [[true, true, true, true, true], [true, true, true, true, true], [false, false, false, true, false]])


## The rules for scripts that start, stop and ask for each other.
func _scripts() -> void:
	var stage := Stage.new()
	var s := PortScripts.new()
	s.state = PortState.new()
	s.stage = stage
	stage.state = s.state
	stage.scripts = s
	var waits := _c(3, 0, [1, 0x42c80000], false)        # 100 rounds
	var stands := _file([waits, waits, waits])
	stage.files = {[2, 5]: stands, [4, 6]: _file([waits, _c(0, 0, [])], [waits, _flag(0x701), waits, _flag(0x702), _c(0, 0, [])]),
		[4, 7]: _file([_flag(0x703), waits]), [4, 8]: _file([_c(4, 4, [7]), waits]),
		[4, 9]: _file([_c(0xb, 2, [5]), waits]), [4, 10]: _file([_c(0xb, 2 | 16, [5, 23]), waits]), [2, 11]: _file([_c(0xb, 2, [11]), waits])}
	var r := s.start(4, 6, 20)
	s.step()
	s.stop(r)
	tell("the closing part goes to its end over two waits", [s.state.flags[0x701], s.state.flags[0x702], r.pc], [1, 1, 0])
	s.start(4, 8, 20)
	s.step()
	tell("a script begun by command 04 has its turn in the same round", s.state.flags[0x703], 1)
	s.runs.clear()
	for who in [21, 22, 23]:
		s.start(2, 5, who)
	s.start(4, 9, 22)
	s.step()
	tell("command 0b ends the script of its own person only", s.runs.filter(func(x: PortScripts.Run) -> bool: return x.kind == 2).map(func(x: PortScripts.Run) -> int: return x.who), [21, 23])
	s.start(4, 10, 21)
	s.step()
	tell("or that of the person who is named", s.runs.filter(func(x: PortScripts.Run) -> bool: return x.kind == 2).map(func(x: PortScripts.Run) -> int: return x.who), [21])
	s.runs.clear()
	s.start(2, 11, 30)
	s.start(2, 11, 31)
	s.step()
	tell("never one of its own kind and number", s.runs.size(), 2)
	s.runs.clear()
	r = s.start(2, 5, 21)
	tell("who asks whether a script runs does not count himself", [s.holds(10, 2 << 24, 1 << 31 | 5, r), s.holds(10, 2 << 24, 1 << 31 | 5, s.start(4, 7, 20))], [false, true])
	stage.free()


## A source whose particles are spread along its way, and one whose cone lets them fade: made with the numbers of the disc.
func _particles(data: String) -> void:
	var file := data.path_join("particles/f_2212.json")
	var from: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	var row: Dictionary = from["sources"].filter(func(x: Dictionary) -> bool: return x["name"] == "P_fireball01")[0].duplicate(true)
	row["shape"] = 0
	row["rate"] = 600.0
	row["even"] = 100.0
	row["size_of_shape"] = [0, 0, 0]
	row["speed"] = [0, 0, 0]
	row["speed_pm"] = [0, 0, 0]
	row["ahead"] = 0
	row["at_birth"] = 0
	var p := _one(row, from, data)
	var s: PortParticles.Source = p.sources[0]
	for i in 3:
		s.fixed.origin.x = 50.0 * i
		p.step()
	var xs := []
	for n in s.store.most:
		if s.store.rows[n * s.store.wide * 4 + 3] == 2:      # born in the third round
			xs.append(snappedf(s.store.rows[n * s.store.wide * 4], 0.1))
	xs.sort()
	print("     at 50 cm a round, born at x: ", xs)
	tell("they lie evenly over the last 50 cm", [xs.size() > 1, xs[-1], snappedf(xs[0], 0.1)], [true, 100.0, snappedf(50 + 50.0 / xs.size(), 0.1)])
	p.free()
	# dust under a helicopter: 100 % inside a cone of 20 degrees, nothing outside 50
	var dust: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("particles/1f3.json")))
	row = dust["sources"].filter(func(x: Dictionary) -> bool: return x["name"] == "EVA_Pdust04")[0].duplicate(true)
	row["most"] = 2000
	row["colour_kind"] = 0
	row["colour"] = [255, 255, 255, 128]                 # on the disc these begin with opacity 0, so there the rule changes nothing
	p = _one(row, dust, data)
	s = p.sources[0]
	s.store.now = 1
	p.emit(s, 2000)
	var worst := 0.0
	var seen := 0
	var whole: float = row["colour"][3]
	var o := cos(deg_to_rad(25)) ** 2
	var i_ := cos(deg_to_rad(10)) ** 2
	for n in s.store.most:
		var at := n * s.store.wide * 4
		var d := Vector3(s.store.rows[at], s.store.rows[at + 1], s.store.rows[at + 2]) - s.store.inverse * s.at.origin
		if d.length() < 1 or whole == 0:
			continue
		var h: float = row["weaker_at"]
		var c := (s.store.home.basis * d).normalized().dot(s.at.basis.y.normalized())
		var k := h / (h + d.length()) if int(row["weaker"][2]) == 0 else h * h / (h * h + d.length_squared())
		worst = maxf(worst, absf(s.store.rows[at + 15] - whole * k * clampf((c * c - o) / (i_ - o), 0, 1)))
		seen += int(s.store.rows[at + 15] > 0.5)
	print("     %d of %d of the dust can be seen, whole opacity %.0f" % [seen, s.store.most, whole])
	tell("their opacity goes by half the angles, and some can be seen", [worst < 0.1, seen > 100], [true, true])
	p.free()


## How long a change of rails takes is asked once; a scene's camera begins without zoom and roll.
func _cameras() -> void:
	var r := PortRails.new()
	for n in 2:
		var x := PortRails.Rail.new()
		x.number = n + 1
		x.eye = Vector3(n * 100, 0, 0)
		x.target = Vector3(n * 100, 0, 50)
		r.rails.append(x)
	r.follow(Vector3.ZERO, 1 | 30 << 16)
	r.follow(Vector3.ZERO, 2 | 90 << 16)
	var rounds := 1
	while r.changes() and rounds < 200:
		r.follow(Vector3.ZERO, 2 | 90 << 16)
		rounds += 1
	tell("a change of rails takes what the floor said at the beginning", rounds, 30)
	r.begins = true
	r.rails[1].angle = 45.0
	r.follow(Vector3.ZERO, 1 | 30 << 16)
	r.follow(Vector3.ZERO, 3)
	tell("the floor asks for a rail the room does not have: it stays on the one before", [r.eye.x, r.changes()], [0.0, false])
	var seen := []
	for i in 31:
		r.follow(Vector3.ZERO, 2)
		if i in [0, 10, 30]:
			seen.append([snappedf(r.eye.x, 0.01), snappedf(r.view, 0.01)])
	tell("a change of rails, rounds 1, 11 and 31: [place, view], the view eased twice (Rails_Blend)", seen, [[0.0, 33.4], [25.93, 35.33], [100.0, 45.0]])
	r.begins = true
	r.follow(Vector3.ZERO, 0)
	tell("a new start forgets what the floor asked for and changes at once", [r.eye.x, r.changes()], [0.0, false])
	var s := PortShot.new()
	s.take(r)
	s.numbers[PortShot.ZOOM2] = 3.0
	s.numbers[PortShot.ROLL] = 0.5
	s.begin(r)
	tell("a new place alone leaves zoom and roll", [s.numbers[PortShot.ZOOM2], s.numbers[PortShot.ROLL]], [3.0, 0.5])
	s.take(r, PortShot.OWN)
	tell("without a camera in the room the game's own one sees 40 degrees", snappedf(rad_to_deg(s.numbers[PortShot.ANGLE]), 0.01), 40.0)
	s.take(r)
	tell("a camera taken anew has no zoom and no roll", [s.numbers[PortShot.ZOOM2], s.numbers[PortShot.ROLL]], [1.0, 0.0])


## Every outfit with bones of its own stands on its own feet in its usual movement: the pelvis is as high above the floor as the figure is made for, not as the first outfit is.
func _usual_moves(data: String) -> void:
	var own: Dictionary = PortKnown.json(data.path_join("scripts/usual_moves.json"))
	var wrong_ones := []
	var seen := 0
	for file: String in own:
		if not FileAccess.file_exists(data.path_join("persons/%s/person.gltf" % file)):
			continue
		var m := PortMoves.open(data, file)
		var pelvis := m.numbered("Bip01 Pelvis")
		if pelvis < 0 or not m.has(PortJack.STAND) or m.moves.size() == 1:      # a single one is a pose of its own: 1088_1 lies
			continue
		var high := m.matrices(Vector3.ZERO, 0)[pelvis].origin.y * 100      # as the figure is built, centimetres
		m.begin(PortJack.STAND)
		m.pose()
		seen += 1
		var stands := m.matrices(Vector3.ZERO, 0)[pelvis].origin.y * 100
		if m.sets.get(0) != own[file] or absf(stands - high) > high * 0.25:
			wrong_ones.append([file, roundi(high), roundi(stands)])
	print("     %d outfits with usual movements of their own" % seen)
	tell("each stands at its own height", [seen > 0 or own.is_empty(), wrong_ones], [true, []])


## Jack walks on into a plain door while it gets dark; and an earring makes him faster.
func _doors_and_pace(data: String) -> void:
	var f := PortField.new()
	root.add_child(f)
	f.people.show_figures = false
	f.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	tell("his pace", f.jack.own_pace, 1.2)
	f.state.things[1] = f.state.things.get(1, {})
	f.state.things[1][622] = 1
	f.state.worn[1] = f.state.worn.get(1, {})
	f.state.worn[1][622] = 1
	f._dress()
	tell("with the Feather Earring", f.jack.own_pace, 1.5)
	var tried := 0
	for id: String in ["a3", "bf", "9f", "1f", "20", "a0", "6e", "139", "1f5"]:
		if not f.enter(id, 1):
			continue
		for d: Array in f._doors:
			var spot := f.ground.at_door(int(d[0]))
			if int(d[1]) or not d[2] or spot == Vector3.INF or tried > 3 or f.room.id != id:
				continue
			for i in 90:
				await physics_frame
			f.jack.enter(f.ground, spot, 0)
			f.jack.door = int(d[0])
			f._left_door = true
			var from := f.jack.at
			var rounds := f.state.rounds
			var t := Time.get_ticks_msec()
			var far := 0.0
			var held := 1
			var moving := {}
			f._through(d[2], int(d[3]))
			while f._goes_in:
				await physics_frame
				if f.room.id != id:
					break
				far = maxf(far, f.jack.at.distance_to(from))
				moving[f.jack.moves.now] = true
				held = mini(held, f.state.flags[0x63])
			var dark := Time.get_ticks_msec() - t
			while f._busy:
				await process_frame
			tried += 1
			print("     door %d of %s to %s: %d ms dark, %d rounds went on, he went %.0f cm with %s" % [d[0], id, f.room.id, dark, f.state.rounds - rounds, far, moving.keys()])
			tell("he walks into it, and is there", [far > 5, held, f.room.id, f.state.flags[0x63], f._led], [true, 1, d[2], 0, false])
			break
	tell("doors were tried", tried > 1, true)
	f.enter("a3", 1)                                     # something else takes him away while the door is under way
	f._through("c9", 1)
	await physics_frame
	f.enter("bf", 1)
	f.state.flags[0x63] = 0
	for i in 20:                                         # script 0 of bf makes it bright
		await physics_frame
	tell("then the door no longer counts", [f.room.id, f._busy, f.people.dark, f.state.flags[0x63]], ["bf", false, 0.0, 0])


## One source alone, at rest in the room, with its store.
func _one(row: Dictionary, from: Dictionary, data: String) -> PortParticles:
	var p := PortParticles.new()
	var s := PortParticles.Source.new()
	s.row = row
	s.fixed = PortParticles._place(row["place"])
	s.at = s.fixed
	row["drawn"] = 3                                     # without its picture
	row["picture"] = null
	s.store = p._store(row, from["pictures"], data, null, 0.0)
	s.store.home = Transform3D.IDENTITY
	s.store.inverse = Transform3D.IDENTITY
	p.sources[0] = s
	return p
