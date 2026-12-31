extends SceneTree
## How long everything takes: -s port/speed_check.gd -- [title,rooms,fight] [,cold: shaders the computer has never seen, not warmed up; ,warm: the same, warmed up] [rooms=1f5,2] [foes=1020,1020] [coats=0: without fur and shine] [late=1: the room behind a fight is only read when he goes back] [volty=1: what it costs to read the film of the volty attack ahead; volty=2: the film without that] [ready=SECONDS the party has been known before the fight, 0.3 if not given]
## "round" = the rules of 1/60 s, "picture" = what is worked out before each picture; medians and worst, in ms. With --rendering-driver opengl3 also how far the pictures lie apart, without V-Sync.

## The field with a clock at each round and picture.
class Timed:
	extends PortField
	var rounds: Array[float] = []  # ms each took
	var pictures: Array[float] = []  # ms each took
	var late := false  # the room behind a fight is not read ahead, to compare

	## As always, unless the comparison is wanted.
	func _order_room_behind() -> void:
		if not late:
			super()

	## As always, with a clock; tells what was new in a round of more than 10 ms.
	func _physics_process(d: float) -> void:
		var had := [PortMoves._read.keys(), PortStock._bodies.keys(), people.sound._streams.keys(), people.sound.piece, people.sound.voices.size(), people.message.up, people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null).size()]
		var t := Time.get_ticks_usec()
		super(d)
		rounds.append((Time.get_ticks_usec() - t) / 1000.0)
		if rounds[-1] > 10:
			print("  slow round %.1f ms: moves %s, figures %s, noises %d, piece %d to %d, voices %d to %d, message %s to %s, people %d to %d" % [rounds[-1], PortMoves._read.keys().filter(func(k: String) -> bool: return not k in had[0]), PortStock._bodies.keys().filter(func(k: String) -> bool: return not k in had[1]),
				people.sound._streams.size() - had[2].size(), had[3], people.sound.piece, had[4], people.sound.voices.size(), had[5], people.message.up, had[6], people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null).size()])

	## As always, with a clock.
	func _process(d: float) -> void:
		var t := Time.get_ticks_usec()
		super(d)
		pictures.append((Time.get_ticks_usec() - t) / 1000.0)

const FOLLOWERS := [2, 47]  # companions in the fight

var _args := {}  # name -> what stands behind "="
var _data := ""  # folder of the converted data


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Middle, 99 of 100 and worst of these.
static func told(of: Array) -> String:
	if not of:
		return "-"
	var all := of.duplicate()
	all.sort()
	return "%.2f / %.2f / %.2f" % [all[all.size() / 2], all[int(all.size() * 0.99)], all[-1]]


## Title, rooms and fight, as asked.
func _go() -> void:
	var what := PackedStringArray(["title", "rooms", "fight"])
	for a in OS.get_cmdline_user_args():
		if "=" in a:
			_args[a.get_slice("=", 0)] = a.get_slice("=", 1)
		else:
			what = a.split(",")
	PortCoats.off = _args.get("coats", "1") == "0"
	PortField.silent = true
	PortWarm.done = "cold" in what
	if "cold" in what or "warm" in what:                 # as on a computer that has never seen these shaders: another text each time
		var other := "\nuniform float n%d;\n" % (Time.get_unix_time_from_system() * 1000)
		PortFlat.new().free()
		PortResultPage.soft()
		for s: Shader in [Room.SOLID, Room.CLEAR, Room.LIGHT, Room.DARK, Room.LIFT, preload("res://shade.gdshader"), PortFlat._look.shader, PortResultPage._soft_shader]:
			var at := s.code.find(";", s.code.find("shader_type")) + 1
			s.code = s.code.insert(at, other)
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("engine up after %d ms; all numbers: middle / 99 of 100 / worst, ms" % Time.get_ticks_msec())
	await process_frame
	if "warm" in what:                                   # the title stands longer than this
		var t := Time.get_ticks_usec()
		PortWarm.begin()
		while PortWarm.working:
			await process_frame
		print("warmed up in %.0f ms, one kind after the other: %s" % [(Time.get_ticks_usec() - t) / 1000.0, PortWarm.took.map(func(ms: float) -> int: return roundi(ms))])
	var mods := Mods.new(_data.path_join("../mods"), false)
	if "title" in what:
		var t := Time.get_ticks_usec()
		var title := PortTitle.open(root, _data, mods)
		await _seen()
		print("title: %.0f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
		t = Time.get_ticks_usec()
		title._new_game()
		var field: PortField
		while not field:                                  # the title grows dark first
			await _seen()
			for n in root.get_children():
				if n is PortField:
					field = n
		print("new game, until its first picture: %.0f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
		var worst := await _watch(4.0)
		print("  its first four seconds, between pictures: %s" % told(worst))
		field.queue_free()
		await process_frame
	var field := Timed.new()
	field.fights = true
	field.late = _args.has("late")
	field.state.clock = 12 * PortState.HOUR
	root.add_child(field)
	var began := Time.get_ticks_usec()
	field.start(_data, mods, "a3", 1)
	print("field in room a3: %.0f ms" % ((Time.get_ticks_usec() - began) / 1000.0))
	await _watch(0.5)
	if "rooms" in what:
		for id: String in _args.get("rooms", "a5,1f5,142,a5,1f5,2,1b6").split(","):
			PortStock.order_room(_data, id, field.mods)       # as a door does while the picture grows dark
			field._ahead.people_of(field, id)
			var dark := await _watch(PortField.DARKENS / 60)
			began = Time.get_ticks_usec()
			field.enter(id, 1)
			var took := (Time.get_ticks_usec() - began) / 1000.0
			var first := await _watch(0.3)
			PortHair.spent = 0
			PortHair.stepped = 0
			field.rounds.clear()
			field.pictures.clear()
			var apart: Array[float] = []
			for i in 8:                                       # round about, so that he does not leave
				field.hand = Vector2(0, -0.5).rotated(i * 2.1)
				apart.append_array(await _watch(0.2))
			field.hand = Vector2.INF
			print("room %-4s enters in %4.0f ms (while it grows dark %.0f at worst), first pictures worst %.0f; round %s; picture %s; between pictures %s; %d people" % [id, took, dark.max(), first.max(), told(field.rounds), told(field.pictures), told(apart), field.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null).size()])
			print("  hair and cloth: %.2f ms a round, %d figures' rounds in %d rounds" % [PortHair.spent / 1000.0 / maxi(1, field.rounds.size()), PortHair.stepped, field.rounds.size()])
	if "fight" in what:
		await _fight(field)
	OS.kill(OS.get_process_id())


## Until a picture has been drawn.
func _seen() -> void:
	await process_frame
	if DisplayServer.get_name() == "headless":
		await process_frame
	else:
		await RenderingServer.frame_post_draw


## Milliseconds between pictures for so many seconds.
func _watch(seconds: float) -> Array[float]:
	var out: Array[float] = []
	var began := Time.get_ticks_usec()
	var last := began
	while last - began < seconds * 1000000:
		await process_frame
		var now := Time.get_ticks_usec()
		out.append((now - last) / 1000.0)
		last = now
	return out


## In a running fight: three seconds with an empty gauge, three with one in which the films are being read, and the first three of Jack's film. again: 1 in the second fight, when all has been read.
func _volty(field: Timed, again: int) -> void:
	var jack: PortFighter
	for f in field.fight.fighters:
		var a := f.actor as PortFighter
		if f.id == 1:
			jack = a
		f.values.record["hp_most"] = 60000               # nobody falls while it is measured
		f.values.record["hp"] = 60000
	for sort in range(1, 5):                             # Jack has learned the attack of every kind of weapon
		field.state.flags[PortVolty.LEARNED + sort] = 1
	for points: int in ([0, PortAhead.NEARLY_FULL] if _args["volty"] == "1" else [0]):
		field.rounds.clear()
		field.pictures.clear()
		var apart: Array[float] = []
		var stop := Time.get_ticks_msec() + 3000
		while Time.get_ticks_msec() < stop:
			jack.volty.put(points)                       # his blows fill it
			field.fight.strike = true
			apart.append_array(await _watch(0.1))
		print("  gauge at %d: round %s; picture %s; between pictures %s, over 20 ms: %d" % [points, told(field.rounds), told(field.pictures), told(apart), apart.filter(func(ms: float) -> bool: return ms > 20).size()])
	field.fight.strike = false
	field.hand = Vector2.INF
	await _watch(1.5)
	field.rounds.clear()
	var stop := Time.get_ticks_msec() + 12000            # for five seconds after the gauge became full nothing is broken off for it
	while field.fight and not field.fight.blast and Time.get_ticks_msec() < stop:
		jack.volty.put(PortVolty.FULL)
		if not jack.target:
			jack.target = field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side != 0)[0].actor
		jack.asks_blast = true
		await process_frame
	if field.fight and not field.fight.blast:
		print("  cannot begin: %s" % [[PortBlast.has(jack), jack.volty.now(), jack.effects.lets(PortEffects.LETS_ATTACK), jack.state(), jack.volty.waits, jack.link, jack.target]])
	var film := await _watch(3.0)
	print("  the film%s: %s, longest round %.0f, between pictures %s, over 20 ms: %d" % [" for the second time" if again else "", "runs, %d read ahead" % field._ahead._filmed.size() if field.fight and field.fight.blast else "NOT BEGUN", field.rounds.max(), told(film), film.filter(func(ms: float) -> bool: return ms > 20).size()])
	stop = Time.get_ticks_msec() + 40000
	while field.fight and field.fight.blast and Time.get_ticks_msec() < stop:
		await process_frame


## The same fight twice: the first reads everything, the second finds it there.
func _fight(field: Timed) -> void:
	for again in 2:
		field.hand_out()
		field.state.party.clear()
		for who: int in FOLLOWERS:
			field.state.party.append([who, 0])
		if _args.has("ready"):
			await _watch(float(_args["ready"]))
		var days := field.people.days
		days.back = field.people.room
		days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
		var place := 160
		for who: String in _args.get("foes", "1020,1020,1018,1023").split(","):
			days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
			place += 1
		await _watch(0.3)
		days.fighting = true
		var began := Time.get_ticks_usec()
		while not field.fight:
			await process_frame
		var first := await _watch(0.3)
		print("fight %d: until it stands %.0f ms, first pictures worst %.0f" % [again + 1, (Time.get_ticks_usec() - began) / 1000.0 - 300, first.max()])
		if _args.has("volty"):
			await _volty(field, again)
		PortHair.spent = 0
		PortHair.stepped = 0
		field.rounds.clear()
		field.pictures.clear()
		var apart: Array[float] = []
		var stop := Time.get_ticks_msec() + 6000
		var n := 0
		while field.fight and not field.showing and Time.get_ticks_msec() < stop:
			field.hand = Vector2(0, -1).rotated(n * 0.7)
			field.fight.strike = true
			apart.append_array(await _watch(0.35))
			n += 1
		print("  round %s; picture %s; between pictures %s" % [told(field.rounds), told(field.pictures), told(apart)])
		print("  hair and cloth: %.2f ms a round, %d figures' rounds in %d rounds" % [PortHair.spent / 1000.0 / maxi(1, field.rounds.size()), PortHair.stepped, field.rounds.size()])
		field.hand = Vector2.INF
		if field.fight:
			field.press_talk()                                # counts as won
			while field.fight and not field.showing:
				await process_frame
			print("  the pages of the result, pictures worst %.0f" % (await _watch(3.0)).max())
			field.rounds.clear()
			var gaps: Array[float] = []
			while field.fight:
				field.press_talk()
				field._kick = true
				gaps.append_array(await _watch(0.1))
			gaps.append_array(await _watch(0.3))
			print("  back in the room: longest round %.0f, longest between pictures %.0f" % [field.rounds.max(), gaps.max()])
