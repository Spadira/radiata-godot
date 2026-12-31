extends SceneTree
## The noises of a room without end (wind, water, fire) in its fights, behind them, and under menu and map:  --headless --fixed-fps 60 -s port/room_sounds_check.gd     (no pictures; about a minute)
## A fight is held in each of some rooms; what sounds there is laid beside the same room when one walks in it. Then the same fight beside a lesson, which orders none.
## Told by the original: words 165 and 166 of script 1 of the scenes 1 to 4 beside a fight, Fight_Free, Program_ToMenu, Sound_MuteAll.

const ROOMS := ["142", "10", "12c", "81", "185", "1f7"]      # of fights; 81 has an opening script of its own (350) with the same orders, in 185 and 1f7 noises come by chance too
const HOME := "1f5"                # where he walks before and after: has noises without end
const JARVIS := 5                  # scene of a lesson
const FAR := Transform3D(Basis.IDENTITY, Vector3(900, 0, 900))      # where a scene has left the ear

var wrong := 0  # how many tests failed
var _f: PortField  # the game


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## So many rounds of the game.
func _rounds(n: int) -> void:
	for i in n:
		_f._physics_process(1 / 60.0)


## The noises without end that sound now and are not fading: number -> how many.
func _endless() -> Dictionary:
	var out := {}
	var numbers := []
	for v in _f.people.sound.voices:
		if v.rounds == INF and not v.fade:
			numbers.append(v.number)
	numbers.sort()
	for n: int in numbers:
		out[n] = out.get(n, 0) + 1
	return out


## The whole check.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_f = PortField.new()
	_f.fights = true
	root.add_child(_f)
	_f.start(data, Mods.new("", false), HOME, 1)
	_f.people.show_figures = false
	_f.set_physics_process(false)
	_f.set_process(false)
	_f.hand_out()
	_f.state.party = [[1, false]]
	_f.state.clock = 12 * PortState.HOUR
	for id: String in ROOMS:
		_fight(id)
	_lesson()
	_without_show()
	_echo()
	_no_part()
	await _pages()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Orders a fight in this room, beside this scene, and waits until its room shows.
func _begin(id: String, scene: int, plain := false) -> void:
	var days := _f.people.days
	days.back = _f.people.room
	_f.state.after = [0, 0]
	days.fight = {scene = scene, room = id.hex_to_int(), by = -1, makes_room = false, against = [], music = 29, surprise = false, rules = PortFightEnd.WILD, order = [], plain = plain}
	days.against(1023, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	for i in 60:
		_rounds(1)
		if _f.fight:
			break
	_rounds(20)


## The room's own noises in its fight, once each, with the ear at the camera; behind it those of the room he comes back to, and none of the fight's.
func _fight(id: String) -> void:
	_f.enter(id, 1)
	_rounds(60)
	var walking := _endless()
	_f.enter(HOME, 1)
	_rounds(60)
	var before := _endless()
	_f.people.sound.hear_from(func() -> Transform3D: return FAR)
	_begin(id, PortFightScene.USUAL)
	_say(_f.fight != null and walking.size() > 0 and _endless() == walking, "a fight in %s: noises without end %s, when one walks there %s" % [id, _endless(), walking])
	_say(not _f.people.sound._ear.is_equal_approx(FAR), "a fight in %s: the ear is with the camera, not where the scene had left it" % id)
	_f._leave_fight()
	_f._between(PortFightEnd.WON)
	_rounds(90)
	_say(_f.room.id == HOME and before.size() > 0 and _endless() == before, "back in %s: %s, before the fight %s" % [_f.room.id, _endless(), before])


## A lesson puts the ear back in its own script and orders no noises of the room.
func _lesson() -> void:
	_begin(ROOMS[0], JARVIS)
	_say(_f.fight != null and _f.fight_scene != null and _endless().is_empty(), "a lesson: no noises of the room: %s" % [_endless()])
	_f._leave_fight()
	_f._between(0)
	_f.people.scripts.runs.clear()
	_f.people.scene_over()
	_f.state.flags[0] = 0
	_f.state.flags[0x63] = 0


## Six fights of the story come without show (program 6): no noise 63, and the piece of the room is not kept for afterwards (Fight_Enter, step 2). Every other has both.
func _without_show() -> void:
	for plain: bool in [false, true]:
		_f.enter(HOME, 1)
		_rounds(90)
		var s := _f.people.sound
		_begin(ROOMS[0], PortFightScene.USUAL, plain)
		var swish := s.voices.any(func(v: PortSound.Voice) -> bool: return v.number == PortField.SWISH and not v.fade)
		_say(_f.fight != null and swish != plain and (s.places[0].kept < 0) == plain, "a fight %s show: noise 63 %s, the piece of the room is kept from %.1f s" % ["without" if plain else "with", swish, s.places[0].kept])
		_rounds(60)
		_say(s.playing == 1, "and its own piece plays: place %d" % s.playing)
		_f._leave_fight()
		_f._between(PortFightEnd.WON)
		_rounds(30)


## Another echo ends all that sounds, the same one nothing; the noise of a door keeps the time it has (Sound_Update, order 9).
func _echo() -> void:
	var s := _f.people.sound
	_f.enter(HOME, 1)
	_rounds(60)
	var were := s.voices.duplicate()
	s.set_echo(s.echo)
	_rounds(3)
	_say(were.size() > 1 and were.all(func(v: PortSound.Voice) -> bool: return v in s.voices), "the same echo again: %d noises go on" % were.size())
	s.noise(0, 1, 112, 0)
	var door: PortSound.Voice = s.voices[-1]
	door.rounds = 30
	door.set("leaves", true)
	s.set_echo((s.echo + 1) % PortSound.ECHOES.size())
	_rounds(3)
	_say(door in s.voices and were.all(func(v: PortSound.Voice) -> bool: return not v in s.voices), "another echo: all have ended but that of the door")


## A noise at a part that the figure does not have is not heard (Cmd75_Sound).
func _no_part() -> void:
	var s := _f.people.sound
	_f.enter(HOME, 1)
	_rounds(60)
	for part: String in ["FootBox_R1", "NoSuchPart"]:
		var name := part.to_ascii_buffer()
		name.resize(16)
		var words := PackedInt64Array([0, 1, 112, PortScripts.LEADER])
		for i in 4:
			words.append(name.decode_u32(4 * i))
		var n := s.voices.size()
		_f.people._noise(1 << 6 | 1 << 1 | 1, words, PortScripts.open([0, 0, 0], 1, 0, 1))
		_say(s.voices.size() - n == int(part == "FootBox_R1"), "a noise at his part %s: %d begin" % [part, s.voices.size() - n])


## Menu and map silence what sounds, but neither the music nor their own noises; when they close it is heard again.
func _pages() -> void:
	var s := _f.people.sound
	_f.state.vars[PortMap.HERE] = 0
	for what: String in ["menu", "map"]:
		_f.enter(HOME, 1)
		_rounds(120)
		_f.jack.shown = true
		var loud := s._now
		s.noise(0, 1, 112, 0)
		s.voices[-1].rounds = 400                        # one that ends by itself, long enough to be heard again
		var were := s.voices.duplicate()
		if what == "menu":
			var e := InputEventKey.new()
			e.physical_keycode = KEY_ESCAPE
			e.pressed = true
			_f._unhandled_input(e)
		else:
			_f.open_map()
		if not _f.page:
			_say(false, "the %s opens" % what)
			continue
		_rounds(2)
		_say(were.any(func(v: PortSound.Voice) -> bool: return v.level > 0), "%s: they do not break off at once" % what)
		_rounds(13)
		var heard := were.filter(func(v: PortSound.Voice) -> bool: return v in s.voices and v.level > 0)
		_say(were.size() > 2 and heard.is_empty(), "%s: of %d noises of the room %d are heard" % [what, were.size(), heard.size()])
		_say(s.piece > 0 and s._now == loud, "%s: the music goes on as loud as before: %d, %d" % [what, s._now, loud])
		_f.page.noise(PortPage.MOVE)
		_say(s.voices.size() > 0 and not s.voices[-1].muted and s.voices[-1].number == PortPage.MOVE, "%s: its own noise is heard" % what)
		_f.page.close(null)
		await process_frame
		await process_frame
		_rounds(14)
		var again := s.voices.filter(func(v: PortSound.Voice) -> bool: return v.level < 1)
		_say(_f.page == null and again.is_empty() and were.any(func(v: PortSound.Voice) -> bool: return v in s.voices), "%s: closed, all are heard again, %d are not" % [what, again.size()])
