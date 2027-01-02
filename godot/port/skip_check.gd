extends SceneTree
## Is the game after a skipped scene (skip.gd) the same as after a watched one?  -s port/skip_check.gd -- [FILE:SCRIPT,.. or new] [seconds=N] [say]
## Each scene is played twice from the same start: once with cross now and then, once skipped from its first round on. Questions get their first answer, plates are put away, a fight ends the comparison.

const SCENES := "new,500:5,501:1,502:15,505:1,509:2,512:1,514:1,515:6,516:2,654:5,754:6,508:4,513:1"
const MOST := 60000                # rounds of one scene
const ENDS := 60                   # rounds nobody has him: then it is over
const PRESSES := 30                # rounds between two presses of who watches

var field: PortField
var wrong := 0
var stops: Array = []              # what the player had to do on the way, in order
var says := false                  # "say": every stop is told when it comes
var _plays_made := 0               # each has a folder for its autosave
var ends := ""                     # how the scene ended


## Begins; the rest waits for pictures.
func _initialize() -> void:
	_go()


## All scenes, each twice.
func _go() -> void:
	var limit := 400
	var todo := SCENES
	for x in OS.get_cmdline_user_args():
		if x.begins_with("seconds="):
			limit = int(x.get_slice("=", 1))
		elif x == "say":
			says = true
		else:
			todo = x
	await process_frame
	var began := Time.get_ticks_msec()
	var done := 0
	for one in todo.split(","):
		if Time.get_ticks_msec() - began > limit * 1000:
			print("time over before ", one)
			wrong += 1
			break
		var both := []
		for skips: bool in [false, true]:
			var since := Time.get_ticks_msec()
			if not await _begin(one):
				wrong += 1
				break
			var n: int = _plays(skips)
			var took := Time.get_ticks_msec() - since
			both.append([_state(), stops.duplicate(), ends, n, took])
			PortAuto.finish()
			both[-1][0].merge(_autosave())
			field.free()
			field = null
			await process_frame
		if both.size() == 2:
			_compare(one, both[0], both[1])
			done += 1
	print("%s: %d scenes, %d differences" % ["WRONG" if wrong else "ends: all the same", done, wrong])
	OS.kill(OS.get_process_id())


## A game at the beginning of this scene.
func _begin(one: String) -> bool:
	seed(5)
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	PortAuto.on = true
	_plays_made += 1
	PortSave.folder = "user://skip_check/%d" % _plays_made
	DirAccess.make_dir_recursive_absolute(PortSave.folder)
	if FileAccess.file_exists(PortSave.path_of(PortSave.AUTO)):
		DirAccess.remove_absolute(PortSave.path_of(PortSave.AUTO))
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.fights = true
	field.set_physics_process(false)
	field.set_process(false)
	field.ended.connect(func() -> void: ends = "title")
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		return false
	field.skip.set_process(false)
	field.new_game()
	if one != "new":
		field.people.scripts.runs.clear()
		field.people.scene_over()
		field.enter("a3", 1)
		field.people.play_scene(int(one.get_slice(":", 0)), int(one.get_slice(":", 1)))
	return true


## Plays until the player has Jack for good, a fight begins or the title comes. Returns the rounds.
func _plays(skips: bool) -> int:
	stops = []
	ends = ""
	var free := 0
	var n := 0
	while n < MOST and free < ENDS and not ends:
		var need := field.skip.needs()
		if need == "fight":
			ends = "fight %s" % [field.people.days.fight.get("against", [])]
			break
		if skips and field.skip.can():
			field.skip.hide_away()
			while field.skip.state == PortSkip.RUNS and n < MOST:
				field.skip.round_of()
				n += 1
			field.skip._over()
			if PortSkip.now or root.disable_3d:
				_tell("skip leaves something behind", true, false)
			continue
		if need == "question":
			stops.append("question %d page %d" % [field.people.message.line, field.people.message._page])
		elif need == "plate" and (not stops or stops[-1] != "plate"):
			stops.append("plate")
		var told := need == "question"
		if told and field.people.message._choices():     # the paper that asks "sure?" has No marked; what comes a fourth time is answered otherwise
			field.people.message._choice = 1 + (stops.count(stops[-1]) - 1) / 3 % field.people.message._choices()
		var this := [field.people.message.begun, field.people.message._page]      # the next question can come in the very round in which this one is answered
		while told and field.people.message.asks() and this == [field.people.message.begun, field.people.message._page] and n < MOST:      # the answer, once it listens
			field._on = true
			_round()
			n += 1
		if told:
			if says:
				print("  round %d: %s answered" % [n, stops[-1]])
			continue
		field._on = n % PRESSES == 0 and field.people.message.up
		field._kick = need == "plate"
		field._talk = need == "button" and n % 2 == 0
		field.people.scripts.asked_buttons = false
		_round()
		n += 1
		free = 0 if field.skip._is_held() or field.people.scripts.running(1, -1) and field.state.flags[0] else free + 1
	if n >= MOST and free < ENDS and not ends:
		wrong += 1
		print("WRONG  scene exceeded the round limit (skipping: %s)" % skips)
	return n


## A round as the game has it; pages slide out with the pictures, which are not here.
func _round() -> void:
	field._physics_process(1 / 60.0)
	PortLookGoes.drop()


## What is left of the scene: everything that is saved, who is where, camera, dark, bars, music.
func _state() -> Dictionary:
	var s := field.state
	var p := field.people
	var out := {things = s.things.duplicate(true), worn = s.worn.duplicate(true), party = s.party.duplicate(true), records = s.records.duplicate(true), leads = s.leads, after = s.after.duplicate(),
		chosen = s.chosen.duplicate(true), day = s.clock / PortState.DAY, clock = s.clock, room = p.room, scene = p.scene, camera = p.shot.on, bars = p._bars_to, dark = p._dark_to, night = p.days.night,
		music = [p.sound._order.number if p.sound._wanted >= 0 else p.sound.piece, p.sound.playing], clothes = p.led.clothes, wears = p.led.wears, cast = p.cast.keys(), jack = field.jack.at.round(),
		message = p.message.up, stands = s.clock_stands}
	out.places = {}
	for one: PortPeople.One in p.here():
		out.places[one.id] = one.actor.at
	var by_chance := {0x1254: true}                                  # of these groups only how many are on is told, which ones is thrown each day; 1254 is thrown each day too
	for g: Array in p.days._groups:
		out["group %d" % g[0]] = p.days._on(g)
		for f: float in g[4]:
			by_chance[int(f)] = true
	for i in s.flags.size():
		if s.flags[i] and not by_chance.has(i):
			out["flag %x" % i] = 1
	for i in range(1, s.vars.size()):                    # 0 is the next number by chance, 17 the copy a script has made last
		if s.vars[i] and i != 17:
			out["variable %d" % i] = s.vars[i]
	for one: PortPeople.One in p.ones.values():
		if one.id < PortPeople.NO_RECORD:
			out["person %d" % one.id] = [one.room, one.number]
	return out


## How many of those who are here stand more than a metre elsewhere, and who.
func _elsewhere(a: Dictionary, b: Dictionary) -> String:
	var both: Array = a.places.keys().filter(func(who: int) -> bool: return b.places.has(who))
	var off := both.filter(func(who: int) -> bool: return (a.places[who] as Vector3).distance_to(b.places[who]) > 100)
	return "%d of %d people elsewhere %s" % [off.size(), both.size(), off]


## The autosave the game has made behind the scene, as it is in its file: what is in it besides the names of the state, those by themselves.
func _autosave() -> Dictionary:
	var d := PortSave.read(PortSave.AUTO) if FileAccess.file_exists(PortSave.path_of(PortSave.AUTO)) else {}
	var out := {"autosave there": not d.is_empty()}
	for k: String in d:
		if k == "state":
			for name_: String in d.state:
				if not name_ in ["flags", "vars", "clock", "rounds"]:      # chance and time are in them; the first two are compared one by one, in _state
					out["autosave state " + name_] = JSON.stringify(d.state[name_])
		elif k == "at":
			out["autosave jack"] = Vector3(d.at[0], d.at[1], d.at[2])
		elif not k in ["date", "game", "heading"]:
			out["autosave " + k] = JSON.stringify(d[k])
	return out


## Tells every difference.
func _compare(one: String, a: Array, b: Array) -> void:
	print("%s: watched %d rounds in %d ms, skipped %d in %d ms; ends %s; stops %s; autosave %s; %s" % [one, a[3], a[4], b[3], b[4], a[2] if a[2] else "free", b[1], "made" if b[0]["autosave there"] else "none", _elsewhere(a[0], b[0])])
	_tell(one + " end", b[2], a[2])
	_tell(one + " stops", b[1], a[1])
	for k: String in a[0].keys() + b[0].keys().filter(func(x: String) -> bool: return not a[0].has(x)):
		if k == "places":                                # told in the line above: who walks about by himself is never at the same place twice
			continue
		if k.ends_with("jack") and a[0].has(k) and b[0].has(k):
			if (a[0][k] as Vector3).distance_to(b[0][k]) > 100:
				_tell("%s %s" % [one, k], b[0][k], a[0][k])
		elif k == "clock":                               # it runs between two scenes and while he is free
			if absi(a[0][k] - b[0][k]) > PortState.HOUR / 2:
				_tell("%s %s" % [one, k], b[0][k], a[0][k])
		elif k == "bars" and a[2].begins_with("fight"):  # they slide out before any fight (clear_for_fight)
			pass
		else:
			_tell("%s %s" % [one, k], b[0].get(k), a[0].get(k))


## A line where they are not the same.
func _tell(what: String, is_: Variant, should: Variant) -> void:
	if str(is_) != str(should):
		wrong += 1
		print("  %s: skipped %s, watched %s" % [what, str(is_).left(150), str(should).left(150)])
