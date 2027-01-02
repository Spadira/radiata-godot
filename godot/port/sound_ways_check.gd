extends SceneTree
## What ends sounds and what keeps them: the change of a room, the night, a closed message, a voice of the same group, and people who are hidden:
## --headless --fixed-fps 60 -s port/sound_ways_check.gd     (about half a minute)
## Told by the original: Room_SwitchUpdate, Night_Update, Message_Close, DiscVoice_ChooseSlot, Sound_PlayAt, Link_Update.

const HOME := "1f5"                # a room with noises without end
const LONG := 2.0                  # seconds a voice of these tests has to last at least

var wrong := 0  # how many tests failed
var _f: PortField  # the game
var _s: PortSound  # its sound


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## So many rounds of the sound alone.
func _rounds(n: int) -> void:
	for i in n:
		_s.step(_f.state.clock)


## So many rounds of the whole game.
func _game(n: int) -> void:
	for i in n:
		_f._physics_process(1 / 60.0)


## The whole check.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_f = PortField.new()
	root.add_child(_f)
	_f.start(data, Mods.new("", false), HOME, 1)
	_f.people.show_figures = false
	_f.set_physics_process(false)
	_f.set_process(false)
	_s = _f.people.sound
	_f.state.clock = 12 * PortState.HOUR
	_rooms()
	_groups()
	_cries()
	_messages()
	_places()
	_hidden()
	_night()
	_alone()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Everything that sounds ends now.
func _quiet() -> void:
	_s.stop(15, 0, 0, 1)
	_rounds(3)


## Voices of this kind that last long enough, one of each group: [number, group, weight].
func _some(kind: String) -> Array:
	var out := {}
	for k: String in _s._files[kind]:
		var known: Array = _s._limits.get(kind, {}).get(k, [0, 0])
		if known[0] and _s._files[kind][k][0] > LONG and not out.has(known[0]) and _s._places.get(kind, {}).get(k, 1) < 2:
			out[known[0]] = [int(k), int(known[0]), int(known[1])]
	return out.values()


## Orders a voice; the one that sounds then, or null.
func _voice(kind: String, key: int, mark := 0, place := Callable()) -> PortSound.Voice:
	return _s.voices[-1] if _s.say(kind, key, 112, mark, place) else null


## Is it still heard?
func _sounds(v: PortSound.Voice) -> bool:
	return v in _s.voices and not v.fade


## A change of the room ends what a person says by himself, but not the line of a message; so does a door, behind its whole dark (Room_SwitchUpdate, step 4).
func _rooms() -> void:
	var of_people := _some("voices")
	var line: Array = _some("speech").filter(func(x: Array) -> bool: return x[1] != of_people[0][1] and x[1] != of_people[1][1])[0]
	for by_door: bool in [false, true]:
		_quiet()
		var a := _voice("voices", of_people[0][0], 0)
		var b := _voice("voices", of_people[1][0], 1 << 28)
		var c := _voice("speech", line[0], PortSound.SPEECH << 28)
		if by_door:
			_s.door_darkens()
			_rounds(60)
		_s.leave_room()
		_rounds(3)
		_say(not a in _s.voices and not b in _s.voices, "%s the voices of people end" % ["behind a door" if by_door else "a script changes the room:"])
		_say(_sounds(c), "and the line of a message goes on")


## Of one group only one voice sounds: a less important one is not played, any other takes over the place (DiscVoice_ChooseSlot).
func _groups() -> void:
	var by := {}
	for kind: String in ["voices", "voices2", "speech"]:
		for k: String in _s._files[kind]:
			var known: Array = _s._limits.get(kind, {}).get(k, [0, 0])
			if known[0] and _s._files[kind][k][0] > LONG and _s._places.get(kind, {}).get(k, 1) < 2:
				(by.get_or_add(int(known[0]), {}) as Dictionary)[int(known[1])] = [kind, int(k)]
	var two: Dictionary = by.values().filter(func(d: Dictionary) -> bool: return d.size() > 1)[0]
	var weights := two.keys()
	weights.sort()
	var high: Array = two[weights[0]]
	var low: Array = two[weights[-1]]
	_quiet()
	var a := _voice(high[0], high[1])
	_say(_voice(low[0], low[1]) == null and _sounds(a), "a voice of rank %d is not played while one of rank %d of its group sounds" % [weights[-1], weights[0]])
	_quiet()
	var other: Array = _some("voices").filter(func(x: Array) -> bool: return x[1] != int(by.find_key(two)))[0]
	var first := _voice("voices", other[0])
	a = _voice(low[0], low[1])
	_rounds(2)
	var b := _voice(high[0], high[1])
	_say(a.fade > 0 and _sounds(b) and b.lies == a.lies and b.lies == 1 and _sounds(first), "a more important one cuts it off and takes its place, %d" % (b.lies if b else -1))
	var again := _voice(high[0], high[1])
	_say(b.fade > 0 and _sounds(again) and again.lies == 1, "and so does one of the same rank")


## A cry of somebody's own set and a voice of the same group: the voice is started like a noise, so the more important one is heard alone (Sound_CheckLimit).
func _cries() -> void:
	var cry: Array = _s._limits["a10001"]["1"]
	_s.slots[1] = "a10001"
	for kind: String in ["voices2", "speech"]:
		for k: String in _s._files[kind]:
			var known: Array = _s._limits[kind].get(k, [0, 0])
			if known[0] != cry[0] or _s._files[kind][k][0] < LONG or _s._places.get(kind, {}).get(k, 1) > 1 or (known[1] > cry[1]) != (kind == "speech"):
				continue
			_quiet()
			_say(_s.noise(1, 1, 112, 3 << 28), "a cry begins")
			var one := _s.voices[-1]
			var said := _voice(kind, int(k))
			if kind == "speech":
				_say(said == null and _sounds(one), "a line of rank %d is silent while a cry of rank %d of its group sounds" % [known[1], cry[1]])
				one.rounds = PortSound.LOADS
				said = _voice(kind, int(k))
				_say(said != null and _sounds(said) and _sounds(one), "but not when the cry is over before the line would have been read")
			else:
				_say(said != null and _sounds(said) and not _sounds(one), "a shout of rank %d cuts off the cry" % known[1])
			break
	_quiet()


## A message that closes ends all speech, also what a script has ordered by itself; without a message nothing ends (Message_Close).
func _messages() -> void:
	var some := _some("voices")
	for up: bool in [false, true]:
		_quiet()
		var by_script := _voice("voices", some[0][0], PortSound.SPEECH << 28)
		var other := _voice("voices", some[1][0], 1 << 28)
		_f.people.message.up = up
		_f.people.message.close()
		_say(_sounds(by_script) != up and _sounds(other), "%s ends %s" % ["a message that closes" if up else "closing none", "what was said, and nothing else" if up else "nothing"])
		_rounds(8)
		_say((by_script in _s.voices) != up, "within 6 rounds")


## Only one voice comes from a place: what Jack calls at a link (Link_Update). It is heard on his side.
func _places() -> void:
	var call_of := int((_s._files["voices2"] as Dictionary).keys()[0])
	var ear := _s._ear
	for side: float in [-1.0, 1.0]:
		_quiet()
		var there := ear * Vector3(side * 8, 0, -20) * 100       # before the camera, in the game's units
		var at := Vector3(there.x, -there.y, -there.z)
		var v := _voice("voices2", call_of, 0, func() -> Vector3: return at)
		var pan: float = (AudioServer.get_bus_effect(v.bus, 0) as AudioEffectPanner).pan
		_say(pan * side > 0.1, "a voice %s him: pan %.2f" % ["left of" if side < 0 else "right of", pan])
		_say(AudioServer.get_bus_send(v.bus) == PortSettings.bus("voices"), "it obeys the loudness of voices")
		var bus := v.bus
		_quiet()
		_say(AudioServer.get_bus_send(bus) == PortSettings.bus("noises"), "and the bus goes back to the noises")


## What a hidden person does is not heard, and is as soon as he shows; what he says is heard (Sound_PlayAt, Cmd75_Sound).
func _hidden() -> void:
	_quiet()
	_f.jack.shown = true
	var order := PackedInt64Array([0, 1, 112, PortScripts.LEADER])
	var run := PortScripts.open([0, 0, 0], 1, 0, 1)
	_f.jack.shown = false
	var n := _s.voices.size()
	_f.people._noise(1 << 6 | 1, order, run)
	_say(_s.voices.size() == n + 1, "a noise at somebody hidden begins")
	if _s.voices.size() == n + 1:
		var v: PortSound.Voice = _s.voices[-1]
		v.rounds = 300
		_rounds(5)
		var low := AudioServer.get_bus_volume_linear(v.bus)
		_f.jack.shown = true
		_rounds(5)
		var high := AudioServer.get_bus_volume_linear(v.bus)
		_say(low < 0.001 and high > 0.001, "it is not heard, %.3f, until he shows, %.3f" % [low, high])
	_f.jack.shown = true
	_quiet()


## At night the noises of the room fade within 30 rounds, then it is silent until waking up (Night_Update, steps 1 and 10).
func _night() -> void:
	_f.enter(HOME, 1)
	_game(60)
	_f.state.clock = 5 * PortState.DAY + 23 * PortState.HOUR + 59 * 3600 - 60
	var loud := func() -> float:
		var most := 0.0
		for v in _s.voices:
			if v.mark >> 28 & 7 == PortSound.OF_ROOM and v.rounds == INF:
				most = maxf(most, v.player.volume_linear)
		return most
	var i := 0
	while not _s._night and i < 400:
		_say(loud.call() > 0, "the room is heard in the evening") if i == 0 else null
		_game(1)
		i += 1
	_say(_s._night, "the night begins")
	var curve := []
	i = 0
	while _s._night and i < 1000:
		curve.append(loud.call())
		_game(1)
		i += 1
	_say(curve.size() > 15 and curve[15] > 0 and curve[15] < curve[0], "its noises fade: %.3f, after 15 rounds %.3f" % [curve[0] if curve else -1.0, curve[15] if curve.size() > 15 else -1.0])
	_say(curve.size() >= 30 and curve[28] < 0.01, "and are gone after 30, %d rounds before the morning is heard" % (curve.size() - 30))
	_game(5)
	_say(loud.call() > 0, "the morning is heard at waking up, %d days" % (_f.state.clock / PortState.DAY))
	_say(_f.people.days.night > 0, "and then the picture of the night is still there")


## A page without a game has a speaker of its own: its rounds are sixtieths of a second at every picture rate, so nothing it plays is cut off early.
func _alone() -> void:
	PortPage.speak_by(null)
	var page := PortPage.new()
	root.add_child(page)
	page.noise(PortPage.CHOOSE)
	var own: PortSound = PortPage._speaker
	var gone := []
	for rate: int in [144, 30]:
		var was: float = own.voices[0].gone
		for i in rate / 6:
			page._process(1.0 / rate)
		gone.append(roundi(own.voices[0].gone - was))
	_say(gone.all(func(n: int) -> bool: return absi(n - 10) <= 1), "a sixth of a second is ten rounds of its noise at 144 and at 30 pictures: %s" % [gone])
	PortPage.speak_by(_s)
	page.free()
