class_name PortSound
extends Node
## Music, voices and noises. Three places for music, one plays: 0 the room, 1 fights, 2 scenes (Sound_Update and Music_Play of the game; sound.md of radiata-decomp).
## The files are made by tools/export_sound.py; mods/<name>/music/<number>.ogg, .mp3 or .wav takes the place of a piece.

const FULL := 32767.0  # full loudness as scripts write it
const KINDS := {29: "voices", 30: "voices2", 31: "speech"}      # sets that are single files

## One of the places a piece of music can be ordered for (room, fight, scene); the highest that has one is heard.
class Place:
	var number := 0  # of the piece, 0 = quiet
	var loud := 0.0                # 0 to 32767, as scripts say it
	var fade_out := 0.0            # rounds, of the piece before
	var fade_in := 0.0  # rounds the piece takes to come
	var by_clock := false          # gets quiet when day and night change
	var kept := -1.0               # second where it was left (Music_Keep), -1 = it begins anew

## One noise or voice that sounds.
class Voice:
	var player: Node  # AudioStreamPlayer or AudioStreamPlayer3D
	var direction := Vector3.FORWARD
	var place := Callable()        # where it comes from, in the game's units; asked every round. UNHEARD = he is there but hidden, INF = he is gone
	var maker := 0                 # number of the object that `place` belongs to; 0 = none
	var bus := -1  # one with a panner, -1 = none
	var slot := -1                 # the set it is of, -1 = a file of its own
	var number := 0                # and which of that set
	var rises := 0.0               # rounds until it is as loud as it should be
	var mark := 0                  # whose it is, to stop it by
	var gain := 0.0  # how loud, 0 to 1
	var rounds := 0.0              # how long it still is
	var gone := 0.0  # rounds since it began
	var mouth: Array = []  # when the mouth is open: [from, to] in rounds
	var fade := 0.0                # rounds until it is silent; 0 = goes on
	var faded := 0.0               # rounds of that which are gone
	var wet: AudioStreamPlayer     # the same noise once more, for the echo; null = none is heard
	var wet_bus := -1
	var both := Vector2.ZERO       # left and right: of a place, minus = turned round, or of the side it was ordered for, 0 to 127
	var flat := false              # it has a side, no place
	var share := 1.0               # of its loudness that comes straight and not by the echo, 0 to 1
	var muted := false             # goes on unheard (command 7a)
	var leaves := false            # of the room before, with its last rounds counted
	var sleeps := false            # of the room of the morning, while the picture of the night is up: it is not heard yet
	var level := 1.0               # follows that, 0 to 1 within 12 rounds
	var group := 0                 # of these only so many sound at once; 0 = no limit
	var weight := 0                # the lower, the more important
	var lies := -1                 # a single voice: the first of its places
	var takes := 1                 # and how many it needs


const SPEECH := 2                  # kind of sound (bits 28 to 30 of the mark): what is said in a message
const OF_ROOM := 4                 # the endless noises of a room, and steps
const UNHEARD := Vector3(INF, 0, 0)      # answer of a `place`: whoever makes it is hidden just now, so it goes on without being heard (Sound_PlayAt, bits 0, 3 and 6 of +6c)
const LOADS := 6                   # rounds a single voice is on its way at least: one for its file, then the steps of DiscVoice_SendStep; only then the limit is asked
const SINGLE := 4                  # places for single voices, of 64 KB each; then the oldest gives way (DiscVoice_ChooseSlot)

## The music that changes, as the manager of the game goes through it (+68 of Sound_Update).
enum Change {NONE, FADES, ENDS, READS, BEGINS}

## What it is mixed for (Sound_SetOutput; numbers of the original, whose menu leaves out 2).
enum Output {STEREO = 0, MONO = 1, HEADPHONES = 3, SURROUND_51 = 4, SURROUND_71 = 5}

static var output := Output.STEREO
static var _requested := Output.STEREO
var _stage: SubViewport
static var _one_side: AudioEffectStereoEnhance = null      # makes one side of the two of music and films
var _mixed := Output.STEREO        # what the noises that sound are mixed for

var places: Array[Place] = [Place.new(), Place.new(), Place.new()]  # room, fight, scene
var playing := -1                  # the place that plays
var piece := 0                     # and what
var voices: Array[Voice] = []  # everything beside the music
var group := 0                     # which scene's lines are meant
var missed := {}  # what was asked for and is not there, for tests
var played := {}                   # set -> how many, for tests
var slots := {1: "a10001"}         # sets that scripts have loaded: place 1 to 7 -> name; the first is Jack's
## another one brings its own set of noises
var room := 0:
	set(x):
		room = x
		ready_set("r%x" % x)
var _sets_ready := {}  # sets that have been read or are being read
var _reading: Array = []           # [task, file -> stream]
var listener := Transform3D():     # the camera; the ear goes along with it unless a script has put it elsewhere
	set(x):
		listener = x
		if not _ear_at.is_valid() and _ear_goes != 0:
			_ear = x
			_ear_goes = maxi(_ear_goes - 1, -1)
var _ear := Transform3D()          # from where things are heard
var _ear_goes := -1                # rounds it still goes along; below 0 = without end
var _ear_at := Callable()          # gives the place of the ear if it is not the camera's
var echo := 0                      # row of ECHOES (command 78)
var _echo_bus := -1
var _places := {}                  # kind of voices -> key -> how many of the four places it takes, where it is more than one
var _limits := {}                  # set -> number -> [group, importance, rounds]; also for the kinds of single files
var notes: Array = []              # every order for a sound while noting is on: [set or kind, number, loudness, 1 it is heard or why not], for tests
var noting := false
var most := 0                      # how many sounded at once, for tests
var refused := 0                   # not played because more important ones of their group sound, for tests
var crowded := 0                   # not played because no place was free, for tests
var _noises := {}  # data/sound/noises.json
var _swells := {}                  # those of them that lie in the folder of swells: file -> [gain, loop, left]
var _borrowed := {}                # data/sound/borrowed.json: noises of set 0 on instruments of the room's set
var _streams := {}  # file -> noise that was read
static var _panned: Array[int] = []  # buses with a panner, for all games
var _buses: Array[int] = []        # free ones, each with a panner
var _wanted := -1                  # the place that shall play next
var _order := Place.new()  # the piece that comes next
var _hold := false                 # a scene has taken over: the room's music does not come back by itself
var _change_at := Change.NONE
var _faded := -1.0                 # rounds a change of the volume is on, -1 = none (+58)
var _fade_of := 0.0                # how many it takes (+5c)
var _fade_from := 0.0              # volumes (+60, +64)
var _fade_to := 0.0
var _now := 0.0                    # volume of the music as the sound processor has it, 0 to 16384 (+344 of the driver)
var _coming := 0.0                 # rounds the new piece takes to rise, and how many are gone
var _came := 0.0  # rounds it has
var _rest := 0.0                   # seconds the piece still has, INF = no end
var _line: Voice                   # what is being said in a message
var _files := {}  # data/sound/sound.json: lengths, loops, mouths
static var _with_japanese := {}    # folder of sounds -> has it Japanese voices
var _japan := {}                   # data/sound/japanese.json of tools/export_voices_japan.py: what differs in Japanese, by the same numbers. Empty = there are no such voices
var _spoken := 0                   # the language the noises read ahead are for
var _data := ""  # folder of the sounds
var _mods: Mods  # may bring other music
var _player := AudioStreamPlayer.new()  # the music
var _tunes := {}                   # number -> [task that reads it, what it has read]


## Reads the lists of data/sound and makes the buses of the 64 places, once for the whole program. false = there is no sound here.
func open(data: String, mods: Mods) -> bool:
	_data = data.path_join("sound")
	_mods = mods
	var path := _data.path_join("sound.json")
	if FileAccess.file_exists(path):
		_files = PortKnown.take(path)
	if FileAccess.file_exists(_data.path_join("noises.json")):
		_noises = PortKnown.take(_data.path_join("noises.json"))
		_add_swells()
	if FileAccess.file_exists(_data.path_join("limits.json")):
		_limits = PortKnown.take(_data.path_join("limits.json"))
	if FileAccess.file_exists(_data.path_join("voice_places.json")):
		_places = PortKnown.take(_data.path_join("voice_places.json"))
	if _noises and has_japanese(_data):
		_japan = PortKnown.take(_data.path_join("japanese.json"))
		(_noises["noises"] as Dictionary).merge(_japan["noises"])
	_spoken = PortSettings.now.language
	if not _player.get_parent():
		add_child(_player)
		_player.bus = PortSettings.bus("music")
		PortSettings.bus("voices")
		if not _panned:                                  # they stay for the next game
			var echoes := AudioServer.bus_count
			AudioServer.bus_count = echoes + 1
			AudioServer.set_bus_name(echoes, ECHO_BUS)
			AudioServer.set_bus_send(echoes, PortSettings.bus("noises"))
			AudioServer.add_bus_effect(echoes, AudioEffectReverb.new())
			for i in PLACES:
				var bus := AudioServer.bus_count
				AudioServer.bus_count = bus + 1
				AudioServer.set_bus_send(bus, PortSettings.bus("noises"))
				AudioServer.add_bus_effect(bus, AudioEffectPanner.new())
				AudioServer.add_bus_effect(bus, AudioEffectStereoEnhance.new())
				AudioServer.set_bus_effect_enabled(bus, 1, false)
				_panned.append(bus)
		_buses.assign(_panned)
		_echo_bus = AudioServer.get_bus_index(ECHO_BUS)
		_tune_echo()
	ready_set("0")
	ready_set(slots[1])
	return not _files.is_empty()


# ---- music

const HALF := 16384.0              # the general factor of the driver: a volume of 32767 becomes this
const SETTLED := 0x77ff / 32767.0   # where the envelope of all 9,023 single voices settles at once (053f 5fc3)
const RESUMED := 60.0              # rounds a kept piece takes to rise again


## A piece for a place (Music_Play): 0 the room, 1 fights, 2 scenes. loud 0 to 32767; the fades in rounds, of the old piece out and of the new one in.
## For the place that plays another number begins a change; the same number only changes the volume. A place that does not play only remembers it.
## Scripts of rooms say the same again every other round, so a change that is on goes on.
func music(place: int, number: int, loud: float, fade_out: float, fade_in: float, by_clock := false) -> void:
	if place > 2 or place < 0:
		return
	var p := places[place]
	if playing == place and (_wanted < 0 or _wanted == place):
		if p.number != number:
			_change(place, number, loud, fade_out, fade_in, by_clock)
			_hold = place == 2
		else:
			p.by_clock = by_clock
			if p.loud != loud or not by_clock:
				volume(place, loud, fade_out)
			p.fade_out = fade_out
			p.fade_in = fade_in
		return
	if p.number != number and playing != place:
		p.kept = -1
	p.number = number
	p.fade_out = fade_out
	p.fade_in = fade_in
	p.by_clock = by_clock
	if playing != place:
		p.loud = loud
	elif p.loud != loud:
		volume(place, loud, fade_out)


## Notes what shall play next. A change that has begun keeps its step: only its aim is another one.
func _change(place: int, number: int, loud: float, fade_out: float, fade_in: float, by_clock: bool) -> void:
	_wanted = place
	_order.number = number
	_order.loud = loud
	_order.fade_out = fade_out
	_order.fade_in = fade_in
	_order.by_clock = by_clock
	if number:
		var known: Array = _files.get("music", {}).get(str(number), [0.0, -1.0])
		_ready_tune(number, known[1])


## A piece is read by another thread while the one before it fades.
func _ready_tune(number: int, loop: float) -> void:
	if _tunes.has(number) or DisplayServer.get_name() == "headless":
		return
	for n: int in _tunes.keys():                         # wished for and never played
		_tune_of(n, loop)
	var out := []
	_tunes[number] = [WorkerThreadPool.add_task(func() -> void: out.append(_tune(number, loop))), out]


## A piece of music, from the thread that has read it ahead, or read now. loop: the second it goes back to, -1 = it ends.
func _tune_of(number: int, loop: float) -> AudioStream:
	if not _tunes.has(number):
		return _tune(number, loop)
	var t: Array = _tunes[number]
	_tunes.erase(number)
	PortStock.wait(t[0])
	return t[1][0] if t[1] else null


## The piece of a place plays again (Music_BackTo). While a scene has the music, room and fight cannot take it away.
func back_to(place: int) -> void:
	if place > 2 or playing == place or place != 2 and _hold:
		return
	_hold = place == 2
	var p := places[place]
	_change(place, p.number, p.loud, p.fade_out, p.fade_in, p.by_clock)


## Silence for a place (Music_Clear); keep = it can go on later from where it is now (Music_Keep), what other places had kept is given up.
func clear(place: int, rounds: float, keep := false) -> void:
	if place > 2 or keep and place != playing:
		return
	if place == playing:
		if keep:                                         # only one piece can be kept: the place of another is emptied (Music_Keep)
			for i in places.size():
				if i != place and places[i].kept >= 0:
					clear(i, rounds)
			places[place].kept = _player.get_playback_position()
		_change(place, 0, 0, rounds, 0, false)
	else:
		var p := places[place]
		p.number = 0
		p.loud = 0
		p.kept = -1
	if place == 2:
		_hold = false


## Silence at once, as if nothing had been ordered yet: for a new game.
func begin_anew() -> void:
	_player.stop()
	places = [Place.new(), Place.new(), Place.new()]
	playing = -1
	piece = 0
	_wanted = -1
	_hold = false
	_change_at = Change.NONE
	_faded = -1
	_night = false
	end_noises()


## The place whose piece one hears, also when it only waits for a page to close; -1 = none. A saved game notes it (SavePage_OrderFiles hands it to Save_Fill).
func place_heard() -> int:
	if playing >= 0:
		return playing
	for i in places.size():
		if places[i].kept >= 0:
			return i
	return -1


## Has the last order for the music begun, or is there none? What is ordered then lets a fade run to its end; ordered before, it would replace that fade.
func under_way() -> bool:
	return _wanted < 0 or _change_at != Change.NONE


## Is a change of the music under way, from the order to the first sound of the new piece? (+68 of the original's sound)
func changing() -> bool:
	return _wanted >= 0 or _change_at != Change.NONE


## The volume of a place, over some rounds (Music_SetVolume). While a fade is on it is only noted.
func volume(place: int, loud: float, rounds: float) -> void:
	if place > 2:
		return
	if place == playing and _faded < 0:
		if rounds <= 0:
			_send(loud)
		else:
			_faded = 0
			_fade_of = rounds
			_fade_from = places[place].loud
			_fade_to = loud
	places[place].loud = loud


## A volume from 0 to 32767 for the sound processor (MusicStream_SetVolume).
func _send(loud: float) -> void:
	_now = clampf(floorf(HALF * floorf(loud) / FULL), 0, FULL)


## One round of the music (the first half of Sound_Update).
func _music_step(clock: int) -> void:
	if _faded >= 0:
		_send(lerpf(_fade_from, _fade_to, _faded / _fade_of) if _fade_of else 0.0)
		_faded = -1.0 if _faded >= _fade_of else minf(_faded + 1, _fade_of)
	match _change_at:
		Change.NONE:
			if _wanted < 0:
				if playing >= 0 and _rest <= 0:          # over; the place gives up
					_player.stop()
					playing = -1
					piece = 0
				elif playing >= 0 and places[playing].by_clock:
					var share := clock_share(clock)
					if share >= 0:
						_send(places[playing].loud * share)
			else:
				_change_at = Change.READS
				if playing >= 0:
					_change_at = Change.ENDS
					if _rest > 0:
						_change_at = Change.FADES
						_faded = 0
						_fade_of = _order.fade_out
						_fade_from = _now                    # the halved volume is halved once more: at once half as loud, as in the original
						_fade_to = 0
		Change.FADES:
			if _faded < 0 or _rest <= 0:
				_player.stop()
				_change_at = Change.ENDS
		Change.ENDS:
			_player.stop()
			_change_at = Change.READS
		Change.READS:                                    # silence needs no file and is there at once
			if _order.number:
				_change_at = Change.BEGINS
			else:
				_start(clock)
		Change.BEGINS:
			_start(clock)


## The piece itself, a matter of the sound processor: its time goes on and it fades in, also in a pause.
func _music_goes() -> void:
	if playing >= 0 and _player.playing:
		_came += 1
		loudness(_player, _now / FULL * (minf(_came / _coming, 1) if _coming else 1.0))


## The piece that was ordered begins, or silence.
func _start(clock: int) -> void:
	var p := places[_wanted]
	_change_at = Change.NONE
	_faded = -1
	if _order.number == 0:
		if p.kept < 0:
			p.number = 0
			p.loud = 0
		playing = -1
		piece = 0
		_wanted = -1
		return
	var from := maxf(p.kept, 0)
	p.number = _order.number
	p.loud = _order.loud
	p.by_clock = _order.by_clock
	playing = _wanted
	piece = p.number
	_wanted = -1
	var share := clock_share(clock) if p.by_clock else -1.0
	_send(p.loud * share if share >= 0 else p.loud)
	_coming = _order.fade_in if p.kept < 0 else RESUMED
	p.kept = -1
	_came = 0
	var known: Array = _files.get("music", {}).get(str(piece), [0.0, -1.0])
	_rest = INF if known[1] >= 0 else known[0] - from
	_player.stream = _tune_of(piece, known[1])
	if _player.stream and is_inside_tree():
		_player.volume_linear = 0.0 if _coming else _now / FULL
		_player.play(from)


## Reads a piece: from a mod if one has it, else from the converted ones. loop: second from which it repeats, below 0 = it ends. A mod's piece repeats from the second in the text beside it, else as a whole.
func _tune(number: int, loop: float) -> AudioStream:
	var own := _mods.music(number) if _mods else ""
	var path := own if own else _data.path_join("music/%d.ogg" % number)
	if not FileAccess.file_exists(path):
		return null
	var stream: AudioStream
	match path.get_extension().to_lower():
		"ogg": stream = AudioStreamOggVorbis.load_from_file(path)
		"mp3": stream = AudioStreamMP3.load_from_file(path)
		"wav": stream = AudioStreamWAV.load_from_file(path)
	if own and (not stream or stream.get_length() <= 0):  # a mod's piece that cannot be read: the original's plays
		Mods.wrong(own, "%s cannot be read" % own)
		own = ""
		path = _data.path_join("music/%d.ogg" % number)
		stream = AudioStreamOggVorbis.load_from_file(path) if FileAccess.file_exists(path) else null
	if own and loop >= 0:                                 # the whole file repeats, or from the second a text beside it names
		var text := path.get_basename() + ".txt"
		loop = float(FileAccess.get_file_as_string(text).get_slice(" ", 0)) if FileAccess.file_exists(text) else 0.0
	if stream is AudioStreamWAV:
		if loop >= 0:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_begin = int(loop * stream.mix_rate)
			stream.loop_end = int(stream.get_length() * stream.mix_rate)
	elif stream:
		stream.loop = loop >= 0
		stream.loop_offset = maxf(loop, 0)
	return stream


## Music tied to the clock gets quiet from 6:30 to 7:00 and from 18:00 to 18:30, a step each minute of the game's day (Music_ClockVolume). 1 to 0; below 0 = it is not such a time.
static func clock_share(clock: int) -> float:
	var minute := clock / 3600 % 1440
	for from: int in [390, 1080]:
		if minute > from and minute < from + 30:
			return 1 - (minute - from) / 30.0
	return -1.0


# ---- voices

## Volume of a single voice in the sound processor (05:126c), whole numbers as there: share, curve, main factor and velocity full, then the loudness asked for (0 to 127).
static func _single(loud: float) -> int:
	return ((127 * 127 * 127 * 127 >> 21) * int(loud) * 127 * 127 >> 21) * 127 * 127 >> 14


## One of the three kinds of single files. mark = whose it is. place = where it comes from (a function), or none: from the middle, as nearly all of them do. false = there is none.
func say(kind: String, key: int, loud: float, mark := 0, place := Callable()) -> bool:
	if PortSkip.now:
		return false
	var own: Array = _in_japanese(kind, str(key), [])
	var known: Array = own if own else _files.get(kind, {}).get(str(key), [])
	if not known:
		missed[kind] = missed.get(kind, 0) + 1
		_note(kind, key, loud, "no file")
		return false
	var v := Voice.new()
	v.takes = int(own[3]) if own else int(_places.get(kind, {}).get(str(key), 1))
	var limit: Array = own[4] if own else _limits.get(kind, {}).get(str(key), [])
	if v.takes > SINGLE:
		_note(kind, key, loud, "too long")
		return false
	v.mark = mark
	v.rounds = known[0] * 60
	v.mouth = known[2]
	var full := _single(loud)
	v.gain = mini(63 * int(known[1]) * full >> 6, 16383) / 16383.0 * SETTLED
	v.player = _new_player(true)
	var voice_path := _data.path_join("%s%s/%d.ogg" % ["japanese/" if own else "", kind, key])
	v.player.stream = Mods.content.wave(voice_path)
	if Mods.content.has(voice_path) and v.player.stream:
		v.rounds = v.player.stream.get_length() * 60
	v.player.volume_linear = v.gain * middle()
	v.player.bus = PortSettings.bus("voices")
	if _before(v, limit):
		v.player.free()
		_note(kind, key, loud, "more important ones sound")
		return false
	if not _make_place(v):
		v.player.free()
		_note(kind, key, loud, "no place in a row")
		return false
	if not _has_room(v, limit, LOADS):      # then it is started like any noise: a cry of his set gives way to it, or keeps it silent (Sound_CheckLimit)
		v.player.free()
		_note(kind, key, loud, "a more important noise sounds")
		return false
	_note(kind, key, loud)
	if place.is_valid() and _buses:                      # as a noise at a place: the instrument's own left and right do not count then
		v.gain = full / 128.0 * SETTLED
		v.bus = _buses.pop_back()
		AudioServer.set_bus_send(v.bus, PortSettings.bus("voices"))
		v.player.bus = AudioServer.get_bus_name(v.bus)
		v.place = place
		v.maker = place.get_object_id()
		if not _put(v):
			v.rounds = 0
		v.player.volume_linear = v.gain * v.share
	_attach(v)
	if is_inside_tree():
		v.player.play()
	voices.append(v)
	return true


## A single voice whose group sounds already ends that one and takes over its place (v.lies), unless the one that sounds is more important; then true = it is not played (DiscVoice_ChooseSlot).
## Of single voices only one of a group sounds, whatever the group's number says of others.
func _before(v: Voice, known: Array) -> bool:
	if not known or not int(known[0]):
		return false
	v.group = known[0]
	v.weight = known[1]
	for o in voices:
		if o.slot < 0 and o.group == v.group and o.rounds > 0:
			if v.weight > o.weight:
				refused += 1
				return true
			_end(o, 1)
			o.group = 0
			v.lies = o.lies
			return false
	return false


## Finds the first free places beside each other that are enough for a voice. When there are none the oldest ends, and so on until there is enough behind the place that one had
## (DiscVoice_ChooseSlot, steps 2 to 5 of DiscVoice_SendStep): so a long voice can end several, also one that would not have been in its way.
## One that takes over the place of its group's last voice (lies) looks no further when it does not fit there, but ends the oldest, too.
## A slip of the original stays: it only looks behind the last one it ended, so a long voice after four short ones ends them all and is not heard itself. false = that.
func _make_place(v: Voice) -> bool:
	var there: Array[Voice] = []                           # single voices, in the order they began
	for o in voices:
		if o.slot < 0 and not o.fade:
			there.append(o)
	for at in SINGLE if v.lies < 0 else 0:
		if _is_free(there, at, v.takes):
			v.lies = at
			return true
	if v.lies >= 0 and _is_free(there, v.lies, v.takes):
		return true
	while there:
		var old: Voice = there.pop_front()
		_end(old, 1)
		v.lies = old.lies
		if _is_free(there, v.lies, v.takes):
			return true
	return false


## Are `many` places from this one on there, and free of these voices?
static func _is_free(of: Array[Voice], at: int, many: int) -> bool:
	return at + many <= SINGLE and of.all(func(o: Voice) -> bool: return o.lies + o.takes <= at or o.lies >= at + many)


## How many of a group sound at once (the limit of the sound processor, docs/sound-processor.md 4.2): group / 16, from 300 (hexadecimal) on one.
## If that many sound already, the least important of them ends, the first among equals; if all of them are more important than the new one, that is not played.
## So nobody speaks with two voices, a crowd makes no more than eight steps at once, and of the endless noises of a room the last six remain.
## later: what is over by itself within so many rounds does not count.
func _has_room(v: Voice, known: Array, later := 0) -> bool:
	if not known or not int(known[0]):
		return true
	v.group = known[0]
	v.weight = known[1]
	var free := maxi(v.group >> 4, 1) if v.group < 0x300 else 1
	var least: Voice = null
	for o in voices:
		if o.group == v.group and o.rounds > later:
			free -= 1
			if o.weight > (least.weight if least else 0):
				least = o
	if free > 0 or not least:
		return true
	if v.weight > least.weight:
		refused += 1
		return false
	_end(least, 1)
	least.group = 0
	return true


## Fades somebody out within some rounds, unless he is quiet sooner already.
func _end(v: Voice, rounds: float) -> void:
	if v.fade and v.fade - v.faded <= rounds:
		return
	v.fade = maxf(rounds, 1) / maxf(1 - (v.faded / v.fade if v.fade else 0.0), 0.01)
	v.faded = v.fade - maxf(rounds, 1)


## Command 7a: everything that sounds goes on unheard, or is heard again; only a fifth kind stays (Sound_MuteAll, Sound_UnmuteAll).
func mute(on: bool) -> void:
	for v in voices:
		if not on or v.mark >> 28 & 7 != 5:
			v.muted = on


## Everything that has an end is over at once; the endless noises of the room go on (skip.gd).
func end_single() -> void:
	for v: Voice in voices.duplicate():
		if v.rounds != INF:
			_let_go(v)


## For tests, while noting is on: [set or kind, number, volume, why it was not heard or ""].
func _note(of: String, n: int, loud: float, why := "") -> void:
	if noting:
		notes.append([of, n, loud, why])


## A line of the scene that is on.
func line(number: int) -> bool:
	hush()
	if not say("speech", group * 1000 + number, 0x70, SPEECH << 28):
		return false
	_line = voices[-1]
	return true


## What is being said fades within 6 rounds, also what a script has ordered as speech (Message_Close, MessageCmd_Page: Sound_StopKind 2).
func hush() -> void:
	stop(SPEECH, 0, 0, 6)
	_line = null


## Does a line of speech still sound?
func speaking() -> bool:
	return _line != null


## Is his mouth open? Asked nine rounds ahead, because opening takes time (Sound_MouthAt).
func mouth_open() -> bool:
	if not _line:
		return false
	var open := false
	for t: float in _line.mouth:
		if t >= _line.gone + 9:                          # the last round of an entry still belongs to it: a very short word opens the mouth, too
			break
		open = not open
	return open


## Ends by kind and mark (command 76, Sound_Stop); bits say which parts of the mark count, rounds = how long it takes to fade.
func stop(kind: int, mark: int, bits: int, rounds: float) -> void:
	for v in voices:
		if (kind == 15 or v.mark >> 28 & 7 == kind) and v.mark & bits == mark & bits:
			_end(v, rounds)


# ---- noises

const AHEAD := 500.0               # the listener stands this far before the camera
const REACH := 1000.0              # as loud as it can be up to here, then falling with the square of the way
const PLACES := 64                 # panned buses: 48 noises sound at once in the original, some of them twice for the echo
const ECHO_BUS := &"Echo"
## What command 78 chooses (table 146960 of the original): kind of room, strength (of 32768), share of the echo near and far (of 127), distances from and to.
## The far distance of row 0 is a slip of the original (34464 with the wrong sign): beyond 50 m everything comes by the echo.
const ECHOES := [[5, 8191, 1, 126, 5000, -31072], [1, 8191, 1, 126, 1000, 20000], [2, 8191, 1, 126, 1000, 20000], [3, 12287, 1, 126, 1000, 15000],
	[4, 16383, 1, 126, 500, 10000], [5, 12287, 40, 126, 1, 20000], [5, 20479, 60, 126, 1, 10000], [6, 16383, 50, 126, 1, 10000]]
## The engine's reverb set so that it answers a click like the echo of the sound chip (measured with its registers): size, milliseconds before it begins, factor for the same energy.
const ROOMS := {1: [0.2, 7.5, 1.27], 2: [0.2, 7.5, 1.27], 3: [0.4, 37.0, 0.96], 4: [0.77, 39.0, 0.75], 5: [0.8, 41.0, 0.587], 6: [0.8, 41.0, 0.587]}
const STEP := 1.0 / 16383            # the smallest change of loudness the sound processor knows (3fff is full)
const FAINT := 0.004               # an echo below this is not worth a player
const BETWEEN := [[45.0, 135.0, 90.0, 0.0], [135.0, 220.0, 180.0, 151.0], [220.0, 320.0, 151.0, 119.0], [320.0, 405.0, 119.0, 90.0]]      # two loudspeakers, and what the angle between them becomes


## Command 74 for places 1 to 7; 9 = one set in place of them all.
func load_set(slot: int, number: int) -> void:
	if slot == 9:
		slots = {1: "c%d" % number}
	else:
		slots[slot] = ("b%d" if slot == 7 else "a%d") % number
	ready_set(slots.get(1 if slot == 9 else slot, ""))


## The noises of a set are read by another thread before the first is heard. Whoever is too early reads his own.
func ready_set(name_of: String) -> void:
	if not _noises or _sets_ready.has(name_of) or DisplayServer.get_name() == "headless":
		return
	_sets_ready[name_of] = true
	var files: Array = _noises["sets"].get(name_of, {}).keys().map(func(n: String) -> String: return _file_of(name_of, n)).filter(func(f: String) -> bool: return f and not _streams.has(f))
	if files:
		var out := {}
		_reading.append([WorkerThreadPool.add_task(func() -> void:
			for f: String in files:
				out[f] = _noise_file(f)), out])


## What the other thread has read by now is put where the noises look for it.
func _take_read() -> void:
	for t: Array in _reading.duplicate():
		if WorkerThreadPool.is_task_completed(t[0]):
			PortStock.wait(t[0])
			_streams.merge(t[1])
			_reading.erase(t)


## Noises whose volume moves while they sound (steps that swell) come from a table of their own: tools/export_sound_swells.py.
func _add_swells() -> void:
	var path := _data.path_join("swells.json")
	_add_borrowed()
	if not FileAccess.file_exists(path):
		return
	var more: Dictionary = PortKnown.take(path)
	_swells = more["noises"]
	(_noises["noises"] as Dictionary).merge(_swells, true)
	for name_of: String in more["sets"]:
		var set_of: Dictionary = _noises["sets"].get_or_add(name_of, {})
		set_of.merge(more["sets"][name_of])


## Noises of set 0 that need instruments of the room's set: tools/export_sound_borrowed.py.
func _add_borrowed() -> void:
	var path := _data.path_join("borrowed.json")
	if FileAccess.file_exists(path):
		_borrowed = PortKnown.take(path)
		(_noises["noises"] as Dictionary).merge(_borrowed["noises"])


## The file of a noise, "" = none. Some of set 0 are whole only in rooms whose set brings the instruments, elsewhere silent or thinner.
func _file_of(name_of: String, n: String) -> String:
	if name_of == "0" and _borrowed and "%x" % room in _borrowed["rooms"].get(n, []):
		return _borrowed["files"][n]
	return _in_japanese("sets", name_of, {}).get(n, _noises["sets"].get(name_of, {}).get(n, ""))


## Are there Japanese voices in this folder of sounds? The list alone is not enough: without the waves everybody would be silent.
## Looked for once: Setup may still be making them while the game runs, and then they are there from the next start on.
static func has_japanese(folder_of: String) -> bool:
	if not _with_japanese.has(folder_of):
		_with_japanese[folder_of] = FileAccess.file_exists(folder_of.path_join("japanese.json")) and ["speech", "noises"].all(func(d: String) -> bool: return DirAccess.dir_exists_absolute(folder_of.path_join("japanese/" + d)))
	return _with_japanese[folder_of]


## What the Japanese disc has in place of the usual: a voice of a kind, or the noises or limits of a set that differ. usual = it is the same there, or English is chosen.
func _in_japanese(what: String, which: String, usual: Variant) -> Variant:
	return _japan[what].get(which, usual) if _japan and PortSettings.now.language == PortSettings.JAPANESE else usual


## In which folder of data/sound the wave of a noise lies.
func folder(file: String) -> String:
	return "swells" if _swells.has(file) else "borrowed" if _borrowed and _borrowed["noises"].has(file) else "japanese/noises" if _japan and _japan["noises"].has(file) else "noises"


## The wave of a noise, with the place it goes back to if it never ends. Nothing if the file is not there.
func _noise_file(file: String) -> AudioStreamOggVorbis:
	var known: Array = _noises["noises"][file]
	var stream := Mods.content.wave(_data.path_join("%s/%s.ogg" % [folder(file), file]))
	if stream:
		stream.loop = known[1] >= 0
		stream.loop_offset = maxf(known[1], 0)
	return stream


## A film gives its own sound away again before it was opened: then the player of the music hangs nowhere, and nobody else would free it.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_player) and not _player.get_parent():
		_player.free()


## Waits for its threads, or they would write into nothing.
func _exit_tree() -> void:
	for t: Array in _reading + _tunes.values():
		PortStock.wait(t[0])
	_reading.clear()
	_tunes.clear()


const ROOM_SET := 8                # the place of the room's own set

## Number n of a set: 0 always there, 1 to 7 loaded by scripts, 8 the room's, 9 = 1, 15 = that of person `who`.
## place = where it comes from (a function), or none: then side says it, 0 left, 64 middle, 127 right. pitch: 8192 = an octave.
func noise(set_of: int, n: int, loud: float, mark: int, place := Callable(), side := 64, pitch := 0, rises := 0.0, who := 0) -> bool:
	if not _noises:
		return false
	if set_of == 9:
		set_of = 1
	if set_of == 15:
		var own: Variant = slots.find_key("a%d" % (10000 + (who & 0xffff)))
		if own == null:
			return false
		set_of = own
	var name_of: String = "0" if set_of == 0 else "r%x" % room if set_of == ROOM_SET else slots.get(set_of, "")
	var file := _file_of(name_of, str(n))
	if not file:
		missed[name_of] = missed.get(name_of, 0) + 1
		_note(name_of, n, loud, "no file")
		return false
	if PortSkip.now and _noises["noises"][file][1] < 0:      # a scene that is skipped: only what has no end is still there when it is seen again
		return true
	var v := Voice.new()
	var limit: Array = _in_japanese("limits", name_of, {}).get(str(n), _limits.get(name_of, {}).get(str(n), []))
	if folder(file) == "borrowed":
		limit = _borrowed["limits"].get(str(n), [])
	if not _buses:
		crowded += 1
		_note(name_of, n, loud, "no free place")
		return false
	var stream: AudioStreamOggVorbis = _streams.get(file)
	if not stream:
		stream = _noise_file(file)
		if not stream:
			missed[name_of] = missed.get(name_of, 0) + 1
			_note(name_of, n, loud, "no file")
			return false
		_streams[file] = stream
	if not _has_room(v, limit):
		_note(name_of, n, loud, "more important ones sound")
		return false
	_note(name_of, n, loud)
	var known: Array = _noises["noises"][file]
	played[name_of.left(1)] = played.get(name_of.left(1), 0) + 1
	v.mark = mark
	v.slot = set_of
	v.number = n
	v.place = place
	v.maker = place.get_object_id()
	v.rises = rises
	var fast := pow(2, pitch / 8192.0)
	v.rounds = INF if known[1] >= 0 else stream.get_length() * 60 / fast + 2
	if limit and v.rounds != INF:
		v.rounds = maxf(v.rounds, limit[2])                  # it counts until its score is over
	v.gain = known[0] * minf(loud, 255) / 127             # eight bits, not seven: a missed blow is ordered with 220 and is that much louder than full
	v.sleeps = _night and mark >> 28 & 7 == OF_ROOM
	v.bus = _buses.pop_back()
	v.player = _new_player(place.is_valid())
	v.player.stream = stream
	v.player.pitch_scale = fast
	v.player.bus = AudioServer.get_bus_name(v.bus)
	_attach(v)
	if not place.is_valid():
		v.flat = true
		v.gain *= float(known[2])
		_give(v, Vector2(127 - side, side))
	elif not _put(v):
		v.rounds = 0
	v.player.volume_linear = 0.0 if rises or v.sleeps else v.gain * v.share
	if is_inside_tree():
		v.player.play()
	voices.append(v)
	most = maxi(most, voices.size())
	return true


## Command 79, where the ear is. at = a function that gives its place and turn, or none: the camera. once = it stays where that is now, so that a scene can cut without the noises jumping.
func hear_from(at := Callable(), once := false) -> void:
	_ear_at = Callable()
	if at.is_valid():
		_ear = at.call()
		_ear_goes = 0
		if not once:
			_ear_at = at
	else:
		_ear_goes = 1 if once else -1


## Command 78: the echo of the room, a row of ECHOES.
func set_echo(row: int) -> void:
	if row < ECHOES.size() and row != echo:
		for v in voices:                                 # another echo ends all that sounds, and what is ordered from here on has it (Sound_Update, order 9). A door's own noise has its time already: the dark is shorter here
			if not v.leaves:
				_end(v, 0)
		echo = row
		_tune_echo()


## The hall of the row that is set. Godot's reverb was fitted to the responses worked out from the registers of the sound chip.
func _tune_echo() -> void:
	if _echo_bus < 0:
		return
	var r: AudioEffectReverb = AudioServer.get_bus_effect(_echo_bus, 0)
	var how: Array = ROOMS[ECHOES[echo][0]]
	r.room_size = how[0]
	r.predelay_msec = how[1]
	r.predelay_feedback = 0
	r.damping = 0.5
	r.spread = 1
	r.hipass = 0
	r.dry = 0
	r.wet = 1
	AudioServer.set_bus_volume_linear(_echo_bus, how[2] * ECHOES[echo][1] / 32768.0)


## Which part of a noise at this distance comes by the echo, 1 to 126 of 127 (Sound_Direction).
func echo_share(far: float) -> float:
	var e: Array = ECHOES[echo]
	if far < e[4]:
		return e[2]
	if far > e[5]:
		return e[3]
	return floorf(clampf(remap(far, e[4], e[5], e[2], e[3]), 1, 126))


## Where the ear is, in the game's units.
func ear() -> Vector3:
	var o := _ear.origin * 100
	return Vector3(o.x, -o.y, -o.z)


## A place as the ear has it: x to the side, z ahead, from the point before it that counts.
func _seen(at: Vector3) -> Vector3:
	var p := _ear.affine_inverse() * (Vector3(at.x, -at.y, -at.z) * 0.01) * 100
	p.z = -p.z - AHEAD
	return p


## How loud left and right a sound at this place is (Sound_Direction); minus = turned round, for all that is not ahead.
func sides(at: Vector3) -> Vector2:
	var p := _seen(at)
	var loud := minf(REACH * REACH / maxf(p.length_squared(), 1), 1)
	var angle := rad_to_deg(atan2(p.z, p.x))
	if angle < 45:
		angle += 360
	for b: Array in BETWEEN:
		if angle <= b[1]:
			var d := deg_to_rad(remap(angle, b[0], b[1], b[2], b[3]))
			var both := Vector2(cos(d), sin(d))
			return (-both if both.x < 0 and both.y < 0.707 else both) * loud
	return Vector2.ONE * loud * sqrt(0.5)


## Loudness at both ears and in the echo for where it comes from now (Sound_Place). Whoever made it is gone: it stays where it was heard last; false = it was never heard anywhere.
func _put(v: Voice) -> bool:
	if not is_instance_id_valid(v.maker):                 # the figure or the film is no more: its memory may be somebody else's, so the function is not even asked whether it is valid
		v.place = Callable()
		v.maker = 0
		return v.gone > 0
	var at: Vector3 = v.place.call()
	if at == UNHEARD:
		_give(v, Vector2.ZERO)
		if v.wet:
			_pan(v.wet_bus, Vector2.ZERO)
		return true
	if not at.is_finite():                                # whoever made it is gone: it goes on as it was heard last (Sound_ForgetObject)
		v.place = Callable()
		v.maker = 0
		return v.gone > 0
	var both := sides(at)
	var relative := _seen(at)
	var share := echo_share(relative.length()) / 127
	v.direction = Vector3(relative.x, 0, -relative.z).normalized()
	if v.direction == Vector3.ZERO:
		v.direction = Vector3.FORWARD
	v.share = 1 - share
	_give(v, both)
	_wet(v, both, share)
	return true


## The echo hears a noise by a player of its own, as the original takes two voices for it.
func _wet(v: Voice, both: Vector2, share: float) -> void:
	if not v.wet:
		if maxf(absf(both.x), absf(both.y)) * share * v.gain * ECHOES[echo][1] / 32768 < FAINT or not _buses:
			return
		v.wet_bus = _buses.pop_back()
		AudioServer.set_bus_send(v.wet_bus, ECHO_BUS)
		v.wet = AudioStreamPlayer.new()
		v.wet.stream = v.player.stream
		v.wet.pitch_scale = v.player.pitch_scale
		v.wet.bus = AudioServer.get_bus_name(v.wet_bus)
		v.wet.volume_linear = 0
		add_child(v.wet)
		if is_inside_tree():
			v.wet.play(v.player.get_playback_position() if v.player.playing else 0.0)
	_pan(v.wet_bus, of_place(both) * share)


## Puts the loudness of left and right on the bus of a noise.
func _give(v: Voice, both: Vector2) -> void:
	v.both = both
	if v.player is AudioStreamPlayer3D:
		v.player.position = v.direction
		# Keep the original distance curve. The 3D mixer distributes that power.
		_pan(v.bus, Vector2.ONE * both.length())
		return
	_pan(v.bus, of_side(both) if v.flat else of_place(both))


## The audio driver owns the hardware layout. Keep the preference across device changes.
static func resolve_output(kind: int, layout: int) -> Output:
	if kind not in [Output.SURROUND_51, Output.SURROUND_71]:
		return kind as Output
	match layout:
		AudioServer.SPEAKER_SURROUND_71: return Output.SURROUND_71
		AudioServer.SPEAKER_SURROUND_51: return Output.SURROUND_51
	return Output.STEREO


func _new_player(spatial: bool) -> Node:
	if not spatial or output not in [Output.SURROUND_51, Output.SURROUND_71]:
		return AudioStreamPlayer.new()
	var emitter := AudioStreamPlayer3D.new()
	emitter.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	emitter.attenuation_filter_db = 0
	emitter.panning_strength = 2.0
	return emitter


func _attach(v: Voice) -> void:
	if v.player is AudioStreamPlayer3D:
		# _seen has already applied the camera transform. Keep a fixed listener in a
		# private world so the game camera cannot rotate or attenuate the mix twice.
		if not _stage:
			_stage = SubViewport.new()
			_stage.size = Vector2i(2, 2)
			_stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_stage.own_world_3d = true
			_stage.audio_listener_enable_3d = true
			add_child(_stage)
			_stage.add_child(Camera3D.new())
		v.player.position = v.direction
		_stage.add_child(v.player)
	else:
		add_child(v.player)


func _reroute(v: Voice) -> void:
	var spatial := not v.flat and output in [Output.SURROUND_51, Output.SURROUND_71]
	if spatial == (v.player is AudioStreamPlayer3D):
		return
	var old := v.player
	var resume: bool = old.playing
	var at: float = old.get_playback_position() if resume else 0.0
	v.player = _new_player(spatial)
	v.player.stream = old.stream
	v.player.pitch_scale = old.pitch_scale
	v.player.volume_linear = old.volume_linear
	v.player.bus = old.bus
	old.stop()
	old.queue_free()
	_attach(v)
	if resume:
		v.player.play(at)


## Another output (Sound_SetMode): music and films at once, noises and voices with their next round.
static func put_out(kind: int) -> void:
	_requested = kind as Output
	output = resolve_output(kind, AudioServer.get_speaker_mode())
	var bus := AudioServer.get_bus_index(PortSettings.bus("music"))
	if not _one_side:
		_one_side = AudioEffectStereoEnhance.new()
		_one_side.pan_pullout = 0
		AudioServer.add_bus_effect(bus, _one_side, 0)
	AudioServer.set_bus_effect_enabled(bus, 0, output == Output.MONO)


## Left and right of a place for this output (05:126c of the sound processor): mono takes the middle of both, only headphones keep the minus.
static func of_place(both: Vector2) -> Vector2:
	match output:
		Output.MONO: return Vector2.ONE * (absf(both.x) + absf(both.y)) / 2
		Output.HEADPHONES: return both
	return both.abs()


## The same for a side: mono takes 90 of 127 for both, headphones a curve that keeps the power. In the middle both are 3 dB louder than stereo.
static func of_side(both: Vector2) -> Vector2:
	match output:
		Output.MONO: return Vector2.ONE * 90 / 63.5
		Output.HEADPHONES: return Vector2(int(255 * sin(both.x / 127 * PI / 2)), int(255 * sin(both.y / 127 * PI / 2))) / 127
	return both / 63.5


## So much louder than in stereo is for this output what comes from the middle and has no bus of its own.
static func middle() -> float:
	return of_side(Vector2(63, 64)).x / (63 / 63.5)


## Loudness left and right of a bus. The panner of this Godot makes 1 - pan and 1 + pan of the two, so the louder side is not left as it is (sound_check.gd listens). One of them below 0 = turned round: then only the left goes in and is spread, for nothing in Godot turns one side round by itself.
func _pan(bus: int, both: Vector2) -> void:
	var turned := both.x * both.y < 0
	if AudioServer.is_bus_effect_enabled(bus, 1) != turned:
		AudioServer.set_bus_effect_enabled(bus, 1, turned)
	if turned:
		var least := 0.01 * (absf(both.x) + absf(both.y))
		var sum := both.x + both.y if absf(both.x + both.y) > least else least
		(AudioServer.get_bus_effect(bus, 0) as AudioEffectPanner).pan = -1
		(AudioServer.get_bus_effect(bus, 1) as AudioEffectStereoEnhance).pan_pullout = (both.x - both.y) / sum
		AudioServer.set_bus_volume_linear(bus, absf(sum) / 2)
		return
	both = both.abs()
	var sum := maxf(both.x + both.y, 0.00001)
	var panner: AudioEffectPanner = AudioServer.get_bus_effect(bus, 0)
	panner.pan = (both.y - both.x) / sum
	AudioServer.set_bus_volume_linear(bus, sum / 2)


## A new room, or all of a set: they end.
func end_noises(slot := -1) -> void:
	for v in voices:
		if v.slot >= 0 and (slot < 0 or v.slot == slot):
			_end(v, 6)


var _night := false                # it is night: nothing of the morning is heard yet
var _nap := 0.0                    # rounds until the noises of the evening are gone
var _up := false                   # waking up has begun, but they are not gone yet
const NIGHT_FADES := 30.0          # rounds the noises of the evening take to fade

## The night begins: the endless noises of the room and steps fade within half a second. Those of the morning are not heard until the picture of the night comes to waking up (Night_Update, steps 1 and 10):
## the original has no new room before, here it stands at once.
func falls_asleep() -> void:
	if _night:
		return
	_nap = NIGHT_FADES
	_up = false
	stop(OF_ROOM, 0, 0, NIGHT_FADES)
	for v in voices:
		v.leaves = v.leaves or v.mark >> 28 & 7 == OF_ROOM
	_night = true


## Waking up: the noises of the morning begin, but not before those of the evening are gone. The original reads its new day from the disc for longer than that.
func wakes() -> void:
	_up = _night
	if not _night or _nap > 0:
		return
	_night = false
	for v in voices:
		if v.sleeps:
			v.sleeps = false
			v.gone = 0


const STEPS_FADE := 45.0           # rounds of the dark of a door in which the noises of people and their steps fade

## A door begins to get dark: what people and their steps are heard with (kinds 3 and 4) fades (Room_SwitchUpdate, step 1).
func door_darkens() -> void:
	for kind in [3, 4]:
		stop(kind, 0, 0, STEPS_FADE)


## The old room goes: noises and single voices of kinds 0, 1, 3 and 4 and all of the room's own set end at once (Room_SwitchUpdate, step 4). Speech (kind 2) and what belongs to the pages go on.
## What fades since the night began goes on fading.
func leave_room() -> void:
	for v in voices:
		var kind := v.mark >> 28 & 7
		if v.slot != ROOM_SET and not kind in [0, 1, 3, 4] or v.leaves and _night:
			continue
		_end(v, 1)


# ---- once a round

## One round of 1/60 s (Sound_Update): the music, then every noise and voice. clock: time of the day in rounds, for pieces that fade towards the hour.
## stands: a pause; the orders of the music wait, and what sounds goes on (World_Update leaves Sound_Update out).
func step(clock: int, stands := false) -> void:
	if PortTurbo.sound_waits():
		return
	if _reading:
		_take_read()
	if _ear_at.is_valid():
		var there: Transform3D = _ear_at.call()
		if there.is_finite():
			_ear = there
	if playing >= 0 and _change_at < Change.ENDS:
		_rest -= 1 / 60.0
	if not stands:
		_music_step(clock)
	_music_goes()
	if _night:
		_nap -= 1
		if _up:
			wakes()
	if _spoken != PortSettings.now.language:             # from the next voice on; what is being said ends as it began
		_spoken = PortSettings.now.language
		_sets_ready.clear()
		for of: String in slots.values():
			ready_set(of)
	if _requested in [Output.SURROUND_51, Output.SURROUND_71]:
		output = resolve_output(_requested, AudioServer.get_speaker_mode())
	if _mixed != output:
		_mixed = output
		for v in voices:
			_reroute(v)
			if v.bus >= 0:
				_give(v, v.both)
			if v.wet:
				_wet(v, v.both, 1 - v.share)
	for v: Voice in voices.duplicate():
		v.gone += 1
		v.rounds -= 1
		if v.maker and v.rounds > 0 and not _put(v):
			v.rounds = 0
		v.level = move_toward(v.level, 0.0 if v.muted else 1.0, 1 / 12.0)
		var loud := v.gain * (middle() if v.bus < 0 else 1.0) * v.level * (minf(v.gone / v.rises, 1) if v.rises else 1.0)
		if v.fade:
			v.faded += 1
			loud *= maxf(1 - v.faded / v.fade, 0)
			if v.faded > v.fade:                          # a round behind its silence, or the cut would be heard
				v.rounds = 0
		if v.sleeps:
			loud = 0
		loudness(v.player, loud * v.share)
		if v.wet:
			loudness(v.wet, loud)
		if v.rounds <= 0:
			_let_go(v)


## Makes a player that sounds so loud (0 to 1); false = it is so loud already, to less than one STEP, and nothing was done. The sound processor cuts the fractions of a step off (sound-processor.md), so nothing gets lost.
## Not for speed: at every change Godot throws its old values away and frees them two pictures later, without asking whether the thread of the sound still reads them. On a full computer that
## ends the program without a word (docs/_hunt.md, "The thread of the sound").
static func loudness(player: Node, loud: float) -> bool:
	var now: float = player.volume_linear
	if absf(now - loud) < STEP and (loud > 0 or now == 0):      # silence is always made whole
		return false
	player.volume_linear = loud
	return true


## Its players and buses are free for others.
func _let_go(v: Voice) -> void:
	v.player.queue_free()
	if v.bus >= 0:
		AudioServer.set_bus_send(v.bus, PortSettings.bus("noises"))
		_buses.append(v.bus)
	if v.wet:
		v.wet.queue_free()
		AudioServer.set_bus_send(v.wet_bus, PortSettings.bus("noises"))
		_buses.append(v.wet_bus)
	voices.erase(v)
	if v == _line:
		_line = null
