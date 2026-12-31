extends SceneTree
## Proves of music and noises what can be proved without ears:  godot --headless -s port/sound_check.gd      (about half a minute)
## Every expected number is a rule of the original (docs/sound.md, docs/sound-processor.md of radiata-decomp) or was read from a recording of it.

const NOWHERE := 0                 # clock, midnight
const LONG := {183: 0x14, 249: 0x113, 316: 0x14a, 307: 0xde, 273: 3, 243: 0xc7, 263: 0x236}      # endless noises with a long score -> a room that has them
const FIRST_FILM := 128.4          # seconds
const TWO_MINUTES := 7200          # rounds
const LAKE := ["f0", Vector3(2039, 640, 932)]      # a room with deep water, and the place where it is deepest

var _wrong := 0
var _s: PortSound
var _field: PortField              # the game of the last test


## Reads nothing ahead.
class NothingAhead:
	extends PortAhead

	## Does nothing in its round.
	func step(_field: PortField) -> void:
		pass


## One line; what is not right is counted.
func _say(right: bool, text: String) -> void:
	_wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", text])


## So many rounds of sound at this clock.
func _rounds(n: int, clock := NOWHERE) -> void:
	for i in n:
		_s.step(clock)


## Every part, one after the other; nothing is listened to, only the numbers are looked at.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	_s = PortSound.new()
	root.add_child(_s)
	_s.open(data, Mods.new(data.path_join("../mods"), false))
	_s.noting = true
	_music()
	_louder()
	_single()
	_steps_of_loudness()
	_doors()
	_limits()
	_ear()
	_maker_goes()
	await _outputs()
	_swells(data)
	_mute()
	_four_voices()
	_long_voices()
	await _turbo()
	await _room_and_fight(data)
	_first_film()
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## The order of the places of music: an order said again and again, kept and gone on with, and a scene before a fight.
func _music() -> void:
	_s.music(0, 6, 25000, 30, 0)
	_s.back_to(0)
	_rounds(5)
	_say(_s.piece == 6 and _s._now == 12500, "a piece begins, volume %d of 16384 (the original sends 12500)" % _s._now)
	for i in 80:                                         # the script of a room says it again every other round
		if i % 2 == 0:
			_s.music(0, 45, 25000, 30, 0)
			_s.back_to(0)
		_rounds(1)
	_say(_s.piece == 45, "an order said again and again still changes the piece: %d" % _s.piece)
	_s.clear(0, 60, true)
	_rounds(80)
	_say(_s.playing < 0 or _s.piece <= 0 or _s._now == 0, "kept and silent after a second")
	_say(_s.places[0].kept >= 0, "its place is kept: %.2f" % _s.places[0].kept)
	_s.back_to(0)
	_rounds(90)
	_say(_s.piece == 45 and _s._now == 12500, "and it goes on, volume %d" % _s._now)
	_s.music(2, 23, 25000, 0, 0)
	_s.back_to(2)
	_rounds(5)
	_s.music(1, 29, 25000, 0, 0)
	_s.back_to(1)
	_rounds(5)
	_say(_s.piece == 23, "the piece of a scene is not taken away by a fight's")
	_s.clear(2, 0)
	_s.back_to(0)
	_rounds(60)
	_say(_s.piece == 45, "after the scene the room's piece again")
	_pause_and_keep()
	_s.clear(0, 0)
	_rounds(20)


## A pause holds a change of the music (World_Update); only one piece is kept, and a place that does not play cannot be (Music_Keep). Piece 45 plays in place 0.
func _pause_and_keep() -> void:
	_s.music(0, 6, 25000, 30, 0)
	_s.back_to(0)
	_rounds(10)
	var loud := _s._now
	var came := _s._came
	for i in 100:
		_s.step(NOWHERE, true)
	_say(_s.piece == 45 and loud > 0 and _s._now == loud and _s._came == came + 100, "a pause of 100 rounds holds the fade at %d, now %d, and the piece goes on" % [loud, _s._now])
	_rounds(40)
	_say(_s.piece == 6, "behind it the change goes on: %d" % _s.piece)
	_s.clear(0, 0, true)
	_rounds(5)
	_s.music(2, 23, 25000, 0, 0)
	_s.back_to(2)
	_rounds(5)
	_s.clear(1, 0, true)
	_s.clear(0, 0, true)
	_say(_s._hold and _s.places[0].number == 6 and _s.places[0].kept >= 0, "keeping a place that does not play changes nothing")
	_s.clear(2, 0, true)
	_rounds(5)
	_say(_s.places[0].number == 0 and _s.places[0].loud == 0 and _s.places[0].kept < 0 and _s.places[2].kept >= 0, "a second piece is kept: the first is given up, its place empty")
	_s.clear(2, 0)
	_rounds(5)


## Spoken lines and shouts at their usual 112 and at 127: whole numbers of the sound processor (05:126c), then the envelope of their tone.
func _single() -> void:
	for c: Array in [["speech", 112, 8599], ["voices2", 127, 7497]]:
		_say(_s.say(c[0], int(_s._files[c[0]].keys()[0]), c[1]), "no %s" % c[0])
		var is_now: float = _s.voices[-1].gain * 16383 / PortSound.SETTLED
		_say(absf(is_now - c[2]) < 0.5, "%s at %d: %.1f, not %d" % [c[0], c[1], is_now, c[2]])
	for v in _s.voices:
		if v.slot < 0:
			_s._end(v, 0)
	_rounds(60)


## A missed blow is ordered with more than 127, which the sound processor does not cut.
func _louder() -> void:
	_s.end_noises()
	_rounds(60)
	for loud: int in [127, PortFightShow.MISSED_LOUD]:
		_s.noise(0, PortFightShow.MISSED, loud, 0)
	var two := _s.voices.filter(func(v: PortSound.Voice) -> bool: return v.number == PortFightShow.MISSED)
	_say(two.size() == 2 and absf(two[1].gain / two[0].gain - 220 / 127.0) < 0.01, "a missed blow is louder than full: %s" % [two.map(func(v: PortSound.Voice) -> float: return v.gain)])
	_s.end_noises()
	_rounds(60)


## What sounds when a room is left: orders by kind, the rounds after which each is silent.
func _doors() -> void:
	_s.room = 0x14
	var ends := func(kinds: Array, by_door: bool) -> Dictionary:
		_s.end_noises()
		_rounds(60)
		for kind: int in kinds:
			_s.noise(0, [1, 12, 0, 54, 56, 60][kind], 112, kind << 28)
			_s.voices[-1].rounds = 200                       # each long enough to be cut
		_say(_s.voices.filter(func(v: PortSound.Voice) -> bool: return not v.fade).size() == kinds.size(), "a noise of each kind sounds")
		var out := {}
		if by_door:
			_s.door_darkens()
			_rounds(60)
		_s.leave_room()
		for i in 210:
			for v in _s.voices:
				if v.fade == 0 or v.faded < v.fade:
					out[v.mark >> 28 & 7] = i
			_rounds(1)
		return out
	var got: Dictionary = ends.call([0, 1, 3, 4, 5], true)
	_say(got.get(3, 0) == 0 and got.get(4, 0) == 0, "through a door: people and steps are silent when it is dark: %s" % [got])
	_say(got.get(0, 0) <= 1 and got.get(1, 0) <= 1, "the door's own noise ends with the old room: %s" % [got])
	_say(got.get(5, 0) > 130, "what belongs to the pages goes on: %s" % [got])
	got = ends.call([0, 1, 3, 4, 5], false)
	_say(range(0, 5).all(func(k: int) -> bool: return got.get(k, 0) <= 1) and got.get(5, 0) > 190, "a change ordered by a script: they end at once: %s" % [got])


## No more of one kind at once than its group allows, and every noise gives its place back.
func _limits() -> void:
	_s.room = 0x45
	_s.end_noises()
	_rounds(3)
	for i in 12:
		_s.noise(8, 8, 32, 0, Callable())
	var steps := _s.voices.filter(func(v: PortSound.Voice) -> bool: return v.number == 8 and v.group > 0).size()
	_say(steps == 8, "twelve steps in one round: %d sound (group 89 hexadecimal = 8)" % steps)
	_s.end_noises()
	_rounds(40)
	_say(_s.voices.is_empty(), "all ended: %d left" % _s.voices.size())
	var free := _s._buses.size()
	for i in 200:
		_s.noise(0, 1, 112, 0, Callable())
		_rounds(7)
	_rounds(400)
	_say(_s._buses.size() == free and _s.voices.is_empty(), "two hundred noises give their buses back: %d of %d" % [_s._buses.size(), free])


## Left and right, near and far, from a listener in the middle.
func _ear() -> void:
	_s.listener = Transform3D(Basis.IDENTITY, Vector3.ZERO)
	var front := _s.sides(Vector3(0, 0, 200)).abs()
	var right := _s.sides(Vector3(300, 0, 0)).abs()
	var far := _s.sides(Vector3(0, 0, 3000))
	_say(is_equal_approx(front.x, front.y), "straight ahead both sides are alike: %s" % front)
	_say(absf(right.x - right.y) > 0.1, "at the side they differ: %s" % right)
	_say(far.length() < front.length(), "far off it is softer: %.3f, near %.3f" % [far.length(), front.length()])


## So long by the clock on the wall, for what is mixed goes by that.
func _wait(long: int) -> void:
	var end := Time.get_ticks_msec() + long
	while Time.get_ticks_msec() < end:
		await process_frame


## Stereo, mono and headphones: the shares of the sound processor, and what really comes out of a bus for a tone from ahead, the right and behind.
func _outputs() -> void:
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = 48000
	tone.loop_mode = AudioStreamWAV.LOOP_FORWARD
	tone.loop_end = 480
	var wave := PackedByteArray()
	wave.resize(960)
	for i in 480:
		wave.encode_s16(i * 2, int(16384 * sin(TAU * i / 48.0)))
	tone.data = wave
	var bus: int = _s._buses[0]
	var ears := AudioEffectCapture.new()
	AudioServer.add_bus_effect(AudioServer.get_bus_index(PortSettings.bus("noises")), ears)
	var player := AudioStreamPlayer.new()
	player.stream = tone
	player.bus = AudioServer.get_bus_name(bus)
	root.add_child(player)
	player.play()
	for kind: int in [PortSound.Output.MONO, PortSound.Output.HEADPHONES, PortSound.Output.STEREO]:
		PortSound.put_out(kind)
		_say(AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index(PortSettings.bus("music")), 0) == (kind == 1), "output %d: music on one side only for mono" % kind)
		for both: Vector2 in [Vector2(0.7, 0.7), Vector2(-0.3, 0.9), Vector2(0.8, -0.8)]:
			var asked := PortSound.of_place(both)
			_s._pan(bus, asked)
			await _wait(250)
			ears.clear_buffer()
			await _wait(150)
			var best := Vector2.ZERO
			for x in ears.get_buffer(ears.get_frames_available()):
				if x.length() > best.length():
					best = x
			best *= 2
			if best.x * asked.x < 0:                         # half a wave later
				best = -best
			_say(best.distance_to(asked) < 0.03, "output %d, a tone at %s: %s comes out, %s asked for" % [kind, both, best, asked])
	player.free()
	AudioServer.remove_bus_effect(AudioServer.get_bus_index(PortSettings.bus("noises")), AudioServer.get_bus_effect_count(AudioServer.get_bus_index(PortSettings.bus("noises"))) - 1)
	PortSound.put_out(PortSound.Output.MONO)
	_say(is_equal_approx(PortSound.of_side(Vector2(127, 0)).y, 90 / 63.5) and absf(linear_to_db(PortSound.middle()) - 3.1) < 0.05, "mono: 90 of 127 on both sides, %.2f dB more in the middle" % linear_to_db(PortSound.middle()))
	_s.noise(0, 1, 112, 0)
	_rounds(1)
	var v: PortSound.Voice = _s.voices[-1]
	var loud := AudioServer.get_bus_volume_linear(v.bus)
	PortSound.put_out(PortSound.Output.HEADPHONES)
	_rounds(1)
	_say(is_equal_approx(PortSound.of_side(Vector2(127, 0)).x, 255 / 127.0) and is_equal_approx(PortSound.of_side(Vector2(63, 64)).y, 181 / 127.0), "headphones: 255 at the side, 181 for 64")
	PortSound.put_out(PortSound.Output.STEREO)
	_rounds(1)
	_say(absf(AudioServer.get_bus_volume_linear(v.bus) / loud - 63.5 / 90) < 0.001, "what sounds already is mixed anew: mono %.3f, stereo %.3f" % [loud, AudioServer.get_bus_volume_linear(v.bus)])
	_s.end_noises()
	_rounds(40)


## Somebody who makes a noise and can be taken away while it plays.
class Maker:
	extends Node
	var at := Vector3(300, 0, 200)      # where he is, cm

	## The function a voice asks for his place; it belongs to him.
	func where() -> Callable:
		return func() -> Vector3: return at


## Whoever makes a noise is freed while it plays, and other objects take his memory: the noise goes on as it was heard last, on the same side (Sound_ForgetObject).
func _maker_goes() -> void:
	_s.end_noises()
	_rounds(40)
	_s.listener = Transform3D(Basis.IDENTITY, Vector3.ZERO)
	var makers: Array[Maker] = []
	for i in 8:
		makers.append(Maker.new())
		_s.noise(0, 1, 112, 0, makers[i].where())
	_rounds(2)
	var voices := _s.voices.duplicate()
	var sides := voices.map(func(v: PortSound.Voice) -> float: return (AudioServer.get_bus_effect(v.bus, 0) as AudioEffectPanner).pan)
	for m in makers:
		m.free()
	var others := []
	for i in 200:
		others.append(Node.new())
	_rounds(2)
	var stay := voices.filter(func(v: PortSound.Voice) -> bool: return v in _s.voices and v.rounds > 0 and v.maker == 0).size()
	_say(voices.size() > 0 and stay == voices.size(), "their makers are gone, the noises play on: %d of %d" % [stay, voices.size()])
	_say(sides == voices.map(func(v: PortSound.Voice) -> float: return (AudioServer.get_bus_effect(v.bus, 0) as AudioEffectPanner).pan), "and come from where they came from: %s" % [sides])
	for o: Node in others:
		o.free()
	_s.end_noises()
	_rounds(40)


## A player is set only when its loudness changes by a step of the sound processor, and is never further than one step from what is wanted; silence is whole.
func _steps_of_loudness() -> void:
	var p := AudioStreamPlayer.new()
	for from: float in [1.0, 0.3, 0.02]:                 # loud, usual, hardly heard
		for rounds: int in [12, 45, 1800]:                 # a step dies away, a door, half a minute
			p.volume_linear = from
			var off := 0.0
			var set_ := 0
			for i in range(1, rounds + 1):
				var wanted := from * (1 - float(i) / rounds)
				set_ += int(PortSound.loudness(p, wanted))
				off = maxf(off, absf(p.volume_linear - wanted))
			var due := mini(rounds, ceili(from / PortSound.STEP))      # as many as the sound processor would have made
			_say(off < PortSound.STEP and p.volume_linear == 0 and set_ >= due / 2, "from %.2f to silence in %d rounds: at most %.2f steps off, set %d times" % [from, rounds, off / PortSound.STEP, set_])
	p.volume_linear = 0.4
	var again := range(100).filter(func(_i: int) -> bool: return PortSound.loudness(p, 0.4)).size()
	_say(again == 0, "a loudness that stays is set again %d times in 100 rounds" % again)
	_say(PortSound.loudness(p, 0.0) and not PortSound.loudness(p, 0.0), "silence is set once")
	_say(process_frame.get_connections().filter(func(c: Dictionary) -> bool: return c["callable"] == Callable(PortSoundGuard, "wait")).size() == 1, "in every picture the thread of the sound is waited for once (sound_guard.gd)")
	_say(PortSound.loudness(p, PortSound.STEP * 1.5) and p.volume_linear > 0, "and one and a half steps are heard again")
	p.free()


## Noises that need the instruments of their room, and noises that never end; and every file of the tables is there.
func _swells(data: String) -> void:
	var walks := 0
	var lost := 0
	for name_of: String in _s._noises["sets"]:
		if name_of.begins_with("r"):
			walks += 1
			lost += int(not _s._noises["sets"][name_of].has("1") and _s._noises["sets"][name_of].has("0") and _s._noises["sets"][name_of].has("2"))
	_say(lost == 0, "rooms whose second kind of slow step has no noise: %d of %d" % [lost, walks])
	var here := _s.room
	for r: int in [0x45, 1]:                              # the set of the first lends its instruments, that of the second does not
		_s.room = r
		_say(_s.noise(0, 264, 40, 0) == (r == 0x45), "noise 264, which needs instruments of the room, in room %x: %s" % [r, _s._file_of("0", "264")])
	_s.room = 0x14
	_say(_s.noise(8, 183, 40, 0) and _s.voices.back().rounds == INF, "a noise with a long score begins again for ever")
	_endless()
	_s.room = here
	_s.end_noises()
	_rounds(60)
	var gone := 0
	for file: String in _s._noises["noises"]:
		gone += int(not FileAccess.file_exists(data.path_join("sound/%s/%s.ogg" % [_s.folder(file), file])))
	_say(gone == 0, "noises whose file is missing: %d of %d" % [gone, _s._noises["noises"].size()])


## The noises whose score is long and begins again for ever: each is still there after two minutes, played by its player and not only noted.
func _endless() -> void:
	for n: int in LONG:
		_s.end_noises()
		_rounds(60)
		_s.notes.clear()
		_s.room = LONG[n]
		_s.noise(8, n, 40, 0)
		var one: PortSound.Voice = _s.voices.back() if _s.voices else null
		_rounds(TWO_MINUTES)
		var file := _s._file_of("r%x" % LONG[n], str(n))
		var goes_on: bool = _s._noises["noises"][file][1] >= 0 if file else false
		_say(one in _s.voices and one.number == n and one.rounds == INF and goes_on, "endless noise %d of room %x is still there after two minutes" % [n, LONG[n]])


## Five shouts of five people: the original has room for four single voices, the oldest gives way.
func _four_voices() -> void:
	var keys: Array = (_s._files["voices"] as Dictionary).keys()
	var groups := {}                                       # group -> a shout of it: those of one group end each other anyway
	for k: String in keys:
		var known: Array = _s._limits.get("voices", {}).get(k, [0])
		if known[0] and not groups.has(known[0]) and _s._files["voices"][k][0] > 1:
			groups[known[0]] = k
	for k: String in groups.values().slice(0, 5):
		_s.say("voices", int(k), 100)
		_rounds(1)
	_rounds(2)
	var sound_now := _s.voices.filter(func(v: PortSound.Voice) -> bool: return v.slot < 0)
	_say(groups.size() >= 5 and sound_now.size() == 4, "of five voices four sound: %d (%d groups)" % [sound_now.size(), groups.size()])
	for v: PortSound.Voice in sound_now:
		_s._end(v, 1)
	_rounds(60)


## A long voice takes two or three of the four places, and the oldest end until it has them (DiscVoice_ChooseSlot, DiscVoice_SendStep).
func _long_voices() -> void:
	for row: Array in [[[1, 1, 2, 1], [1, 2, 3], [1, 2, 0]], [[1, 1, 1, 1, 2], [], []], [[2, 2, 1], [1, 2], [2, 0]], [[1, 3, 2], [2], [1]], [[2, 1, 3], [], []], [[3, 1, 3], [1, 2], [3, 0]]]:
		var all: Array[PortSound.Voice] = []
		for many: int in row[0]:
			var v := PortSound.Voice.new()
			v.takes = many
			v.rounds = 100
			v.player = AudioStreamPlayer.new()
			_s.add_child(v.player)
			if not _s._make_place(v):
				v.fade = 1
			_s.voices.append(v)
			all.append(v)
		var left := range(all.size()).filter(func(i: int) -> bool: return not all[i].fade)
		var lies := left.map(func(i: int) -> int: return all[i].lies)
		_say(left == row[1] and lies == row[2], "voices of %s places: %s stay, at %s" % [row[0], left, lies])
		for v in all:
			_s._end(v, 1)
		_rounds(5)
	var known: Dictionary = _s._places.get("speech", {})
	_say(known.values().count(2.0) == 930 and known.values().count(3.0) == 17, "947 lines need more than one place: %d" % known.size())


## Rounds come faster while the player wants it, but music and noises keep to the clock on the wall.
func _turbo() -> void:
	_s.music(0, 6, 25000, 0, 0)
	_s.back_to(0)
	_rounds(5)
	var player := _s._player
	PortTurbo.turn(true)
	await create_timer(0.5).timeout
	var came := _s._came                                   # rounds of the piece
	var beside := AudioStreamPlayer.new()                 # nobody touches it: the driver of the tests falls behind the clock on a busy computer, for both alike
	beside.stream = player.stream
	root.add_child(beside)
	beside.play(player.get_playback_position())
	var from := player.get_playback_position()
	var from_beside := beside.get_playback_position()
	var since := Time.get_ticks_usec()
	var asked := 0                                         # rounds of the game
	while Time.get_ticks_usec() - since < 2000000:
		await physics_frame
		_s.step(NOWHERE)
		asked += 1
	var real := (Time.get_ticks_usec() - since) / 1000000.0
	var went := player.get_playback_position() - from
	var usual := beside.get_playback_position() - from_beside
	beside.queue_free()
	PortTurbo.turn(false)
	_say(went > 0 and absf(went / usual - 1) < 0.05 and player.pitch_scale == 1.0, "turbo: %d rounds of the game in %.2f s, the piece went on %.2f s, an untouched one %.2f s" % [asked, real, went, usual])
	_say(_s._came - came <= real * 60 + 4, "and the sound made %d rounds" % (_s._came - came))


## A link silences what sounds, but not its own noises.
func _mute() -> void:
	_s.noise(0, 1, 112, 0)
	_s.noise(0, 2, 112, 0x50000000)
	_s.mute(true)
	_rounds(1)
	_say(_s.voices.size() == 2 and _s.voices[0].muted and not _s.voices[1].muted, "a link silences what sounds, but not its own noises")
	_s.mute(false)
	_say(not _s.voices.any(func(v: PortSound.Voice) -> bool: return v.muted), "and lets it be heard again")
	_rounds(60)


## A room, the menu, a fight, and the room again; then ten minutes on the run.
func _room_and_fight(data: String) -> void:
	_s.queue_free()
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.fights = true
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	_field = field
	_s = field.people.sound
	_s.noting = true
	for i in 120:
		field._physics_process(1 / 60.0)
	var piece := _s.piece
	_say(piece > 0, "the room plays piece %d" % piece)
	var save := PortSavePage.to_save(field)
	PortPage.speak_by(_s)
	field._show_page(save)
	for i in 90:
		field._physics_process(1 / 60.0)
	_say(_s._now == 0, "while games are saved it is silent: %d" % _s._now)
	save.closed.emit(null)
	save.queue_free()
	await process_frame
	await process_frame
	for i in 120:
		field._physics_process(1 / 60.0)
	_say(_s.piece == piece and _s._now == 12500, "then the piece goes on: %d, volume %d" % [_s.piece, _s._now])
	_s.notes.clear()
	field._kick = true
	for i in 60:
		field._physics_process(1 / 60.0)
	_say(_heard("0", PortField.KICKS) == 1, "a kick is heard once: %d" % _heard("0", PortField.KICKS))
	await _buttons(field)
	_meets(field)
	_s.notes.clear()
	field.jack._jump()
	_thuds(field, 90, "who jumps in a room")
	_plunge(field)
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x45, by = -1, makes_room = false, against = [], music = 29, surprise = false, order = []}
	for i in 2:
		field.people.days.against(1023, i, PackedInt64Array([160 + i, 20, 1]))
	field.people.days.fighting = true
	_s.notes.clear()
	for i in 200:
		field._physics_process(1 / 60.0)
		await process_frame
		if field.fight:
			break
	_say(_heard("0", PortField.SWISH) == 1, "the swish before a fight: %d" % _heard("0", PortField.SWISH))
	for i in 60:
		field._physics_process(1 / 60.0)
	_say(_s.piece == 29, "the fight has its piece: %d" % _s.piece)
	_s.notes.clear()
	for f in field.fight.fighters:
		if f.side:
			var a := f.actor as PortFighter
			a.die()                                          # who stands only falls over, without a landing (Fighter_LoseHpAndFall); so he is thrown as well
			a.throw_with(5.0, 0.96, a.heading + PI)
			break
	var feet := field.people.steps.made
	_thuds(field, 400, "who is thrown in a fight")
	var steps := _s.notes.filter(func(x: Array) -> bool: return x[0] == "r45" and x[2] == PortSteps.LOUD and x[1] != PortTread.PLUNGE).size()
	_say(steps > 0 and steps == field.people.steps.made - feet, "every foot in the fight is heard once: %d of %d" % [steps, field.people.steps.made - feet])
	_say(_heard("0", PortFightShow.FADES_AWAY) == 1, "who fades away is heard once: %d" % _heard("0", PortFightShow.FADES_AWAY))
	field._leave_fight()
	field.enter("%x" % field.people.room, 1)             # whose start script orders its piece again: leaving the fight orders none
	for i in 200:
		field._physics_process(1 / 60.0)
	_say(_s.piece == piece, "after the fight the room's piece again: %d" % _s.piece)
	_s.noting = false
	for i in 1200:
		field._physics_process(1 / 60.0)
	await process_frame
	field._ahead = NothingAhead.new()                    # what is read before it is needed fills its stores for a whole day, some 60 MB; here only the noises are to be counted
	var before := [_s.get_child_count(), AudioServer.bus_count, OS.get_static_memory_usage()]
	var grew := []                                       # bytes after every two minutes
	for i in 36000:
		field._physics_process(1 / 60.0)
		if i % 600 == 0:
			await process_frame
		if i % 7200 == 7199:
			grew.append(OS.get_static_memory_usage())
	await process_frame
	var after := [_s.get_child_count(), AudioServer.bus_count, OS.get_static_memory_usage()]
	_say(after[0] <= before[0] + 12 and after[1] == before[1], "ten minutes: players %d then %d, buses %d then %d" % [before[0], after[0], before[1], after[1]])
	var streams := 0
	for f: String in _s._streams:
		streams += (_s._streams[f] as AudioStreamOggVorbis).packet_sequence.packet_data.size()
	print("memory %s MB, %d noises read, %d pages, %d tunes, %d objects, %d nodes" % [grew.map(func(x: int) -> int: return int((x - before[2]) / 1e6)), _s._streams.size(), streams, _s._tunes.size(), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	_say(grew[4] - grew[0] < 20e6, "memory grew by %.1f MB from the second to the tenth minute, at most %d noises at once" % [(grew[4] - grew[0]) / 1e6, _s.most])


## A new game begins with a film: under it neither music nor noise of the room that waits, and the film is as long as on the disc.
func _first_film() -> void:
	_field.new_game()
	_s.notes.clear()
	var loud := 0                                        # rounds in which something sounds
	var rounds := 0
	while rounds < 60 or _field.people.show.film and rounds < 9000:
		_field._physics_process(1 / 60.0)
		rounds += 1
		if rounds > 10:
			loud += int(_s.playing >= 0 or not _s.voices.is_empty())
	_say(absf(rounds / 60.0 - FIRST_FILM) < 1, "the first film takes %.1f s" % (rounds / 60.0))
	_say(loud == 0 and _s.notes.is_empty(), "nothing else is heard under it: %d rounds, %d orders" % [loud, _s.notes.size()])


## How often this noise was ordered since the notes were emptied.
func _heard(set_of: String, n: int) -> int:
	return _s.notes.filter(func(x: Array) -> bool: return x[0] == set_of and x[1] == n and not x[3]).size()


## So many rounds in which somebody lands: a thud, never two in one round.
func _thuds(field: PortField, rounds: int, who: String) -> void:
	var all := 0
	var most := 0
	for i in rounds:
		var before := _s.notes.size()
		field._physics_process(1 / 60.0)
		var now := _s.notes.slice(before).filter(func(x: Array) -> bool: return x[0] == "0" and x[1] >= PortTread.THUD and x[1] <= PortTread.THUD + 3).size()
		all += now
		most = maxi(most, now)
	_say(all > 0 and most == 1, "%s makes a thud: %d in all, %d at once" % [who, all, most])


## Jack falls into water twice and then wades. Steps_Update of the game splashes when he goes through the surface at 2 cm in 1/60 s or more, and again when he lands in water, if a round without either
## lies between. He sinks for some rounds, so each fall is heard twice: at the surface and at the ground, never both in one round, and never with a thud. Standing and wading are not.
func _plunge(field: PortField) -> void:
	var home := ["%x" % field.people.room, field.jack.at, field.jack.heading]
	field.enter(LAKE[0], 1)
	var place: Vector3 = LAKE[1]
	field.ground.under(place)
	var high := field.ground.surface()
	_say(high < INF and field.ground.y - high > PortTread.DEEP, "the water in room %s is %.0f cm deep" % [LAKE[0], field.ground.y - high])
	for i in 2:
		_s.notes.clear()
		field.jack.at = Vector3(place.x, high - 100, place.z)
		var when := []                                   # the rounds that splash
		for k in 120:
			var before := _plunges()
			field._physics_process(1 / 60.0)
			for n in _plunges() - before:
				when.append(k)
		_say(when.size() == 2 and when[0] < when[1], "fall %d into it is heard at the surface and at the ground: rounds %s" % [i + 1, when])
		_say(field.jack.at.y > high and not _s.notes.any(func(x: Array) -> bool: return x[0] == "0" and x[1] >= PortTread.THUD and x[1] <= PortTread.THUD + 3), "he stands in it, and there was no thud")
	_s.notes.clear()
	var from := field.jack.at
	var way := 0.0
	for k in 240:                                        # in a circle, so that he stays in it
		field.hand = Vector2.from_angle(k * 0.05)
		field._physics_process(1 / 60.0)
		way += field.jack.at.distance_to(from)
		from = field.jack.at
	field.hand = Vector2.INF
	_say(_plunges() == 0 and way > 50, "wading %.0f cm: %d splashes" % [way, _plunges()])
	field.enter(home[0], 1, home.slice(1))
	for k in 60:
		field._physics_process(1 / 60.0)


## How many splashes were ordered since the notes were emptied.
func _plunges() -> int:
	return _s.notes.filter(func(x: Array) -> bool: return str(x[0]).begins_with("r") and x[1] == PortTread.PLUNGE).size()


## Triangle and R1 while walking: the page opens and is heard once.
func _buttons(field: PortField) -> void:
	for what: String in ["triangle", "R1"]:
		_s.notes.clear()
		var e := InputEventKey.new()
		e.physical_keycode = PortPad.KEYS[what][0]
		e.pressed = true
		field._unhandled_input(e)
		var page := field.page
		_say(page != null and _heard("0", PortFightPause.OPENS) == 1, "%s: %s opens, heard %d times" % [what, page.get_script().get_global_name() if page else "nothing", _heard("0", PortFightPause.OPENS)])
		if page:
			page.closed.emit(null)
			page.queue_free()
			await process_frame


## A kick at a wall and one at nothing; and the other noise while flag 378 is set.
func _meets(field: PortField) -> void:
	var jack := field.jack
	var home := [jack.at, jack.heading]
	var wall := [Vector3.INF, 0.0]
	for i in 4000:                                       # a place in front of a wall, looked for around him
		var way := i * 0.55
		var to: Vector3 = home[0] + Vector3(sin(way), 0, cos(way)) * (i % 400)
		field.ground.under(to)
		var y := field.ground.y
		if field.ground.word < 0:
			continue
		var from := Vector3(to.x, y, to.z)
		if field.people._kicks_wall(from, from + Vector3(sin(way), 0, cos(way)) * 10):
			wall = [from, way]
			break
	_say(wall[0].is_finite(), "a wall was found: %s" % [wall[0]])
	for i in 31:                                         # the menu was open just now: for 30 rounds no kick (Program_ToMenu)
		field._physics_process(1 / 60.0)
	for flag in [0, 1]:
		field.state.flags[0x378] = flag
		jack.at = wall[0]
		jack.heading = wall[1]
		jack.wish_heading = wall[1]
		_s.notes.clear()
		var seen: int = field.people.steps.tread.made.get("2009 1", 0)
		field._kick = true
		for i in 60:
			field._physics_process(1 / 60.0)
		seen = field.people.steps.tread.made.get("2009 1", 0) - seen
		_say(seen == 1, "a kick at the wall is seen once: %d" % seen)
		_say(_heard("0", PortField.MEETS) == 1 - flag and _heard("0", PortField.MEETS_OTHER) == flag, "a kick at the wall, flag 378 %d: the usual noise %d times, the other %d" % [flag, _heard("0", PortField.MEETS), _heard("0", PortField.MEETS_OTHER)])
	field.state.flags[0x378] = 0
	jack.at = home[0]
	jack.heading = home[1]
	_s.notes.clear()
	field._kick = true
	for i in 60:
		field._physics_process(1 / 60.0)
	_say(_heard("0", PortField.KICKS) == 1 and _heard("0", PortField.MEETS) == 0, "a kick at nothing: only the swing")
