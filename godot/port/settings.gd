class_name PortSettings
extends PortPage
## The settings, reached from the title and the menu. What is chosen here is kept beside the saved games. A new setting needs its usual value, its values and a line in LINES.

const USUAL := {full_screen = false, vsync = true, scale = 100, volume = 10, music = 10, noises = 10, voices = 10, vibration = true, camera = 0, stick = 0, battle = 0, turbo = 3, away = true, speech = 0, language = 0, output = 0}  # value of each setting when nothing was chosen
const VALUES := {scale = [50, 75, 100, 125, 150, 200], camera = [0, 2], stick = [0, 1, 2], battle = [0, 1], turbo = [2, 3, 4, 6, 8, 16], speech = [2, 0, 1], language = [0, JAPANESE], output = [1, 0, 3, 4, 5]}      # all other numbers go from 0 to 10
const LINES := [["full_screen", "Display mode"], ["vsync", "V-Sync"], ["scale", "Render scale"], ["volume", "Master volume"], ["music", "Music"], ["noises", "Sound effects"], ["voices", "Voice volume"], ["speech", "Voices"], ["output", "Sound"], ["vibration", "Vibration"], ["camera", "Battle camera"], ["stick", "Camera control"], ["battle", "Battle control"], ["turbo", "Turbo speed"], ["away", "Auto pause"]]  # [setting, what the page calls it]
## what stands below the list
const ABOUT := {full_screen = "F11 or Alt+Enter also switches this.", vsync = "Prevents tearing.", scale = "Higher is sharper, lower is faster.", volume = "", music = "", noises = "Steps, doors, hits.",
		voices = "", vibration = "Only with a controller.", camera = "", stick = "What turns the camera in fights.", battle = "Auto: the computer fights for you.", turbo = "How fast turbo runs. Music keeps its speed.", away = "Pauses when the window loses focus or the controller disconnects.", speech = "", language = "Spoken voices only. Text stays English.", output = "", controls = "What each button does.", usual = "Resets all settings."}
const LANGUAGE := ["language", "Voice language"]      # its line stands below "Voices", and only when the Japanese voices are there (lines)
const JAPANESE := 1
const SPEECH := [[26, "Voice + Text", 27, "Every voice, and every line as text."], [28, "Text Only", 29, "No voices, only text."],
		[24, "Voice Only", 25, "Text only where nobody speaks aloud."]]      # the original's setting of the voices, by its value: its line in the words of the settings, and that of what it means
const OUTPUT := {1: [16, "Mono", -1, "For one speaker."], 0: [18, "Stereo", -1, "For two speakers or a stereo system."],
		3: [20, "Headphones", 21, "For headphones."],
		4: [-1, "5.1 Surround", -1, "Front, center, rear and subwoofer."],
		5: [-1, "7.1 Surround", -1, "Front, center, side, rear and subwoofer."]}      # the same for its sound (SettingSound_Values); -1 = our own words: lines 17 and 19 there speak of a mono and a stereo television, and this is a PC
const BUSES := {music = "Music", noises = "Noises", voices = "Voices"}  # setting -> bus of the sound

static var kept_in := "user://settings.json"  # one for all saved games; tests that change settings take a file of their own
static var now := USUAL.duplicate()  # the values in force
static var _known := false  # the file has been read
static var _damaged := false  # there is a file, but nothing in it can be read
static var _unsaved := ""  # why the last change could not be written, "" = it was

var begins := false                # stands before a new game: its last line begins that one, and circle leads back to the title (Title_Settings)
var _about: Label  # explains the line
var _by_pad := false               # buttons are named after a controller
var _hand := ""                    # after which one (PortControls.in_hand)


## The lines of the page, without "Controls" and what follows.
static func lines() -> Array:
	if not PortSound.has_japanese(PortLook.data.path_join("sound")):
		return LINES
	var all := LINES.duplicate()
	all.insert(LINES.find_custom(func(l: Array) -> bool: return l[0] == "speech") + 1, LANGUAGE)
	return all


## Reads the file once; what is missing or damaged keeps its usual value, numbers are brought into range. A file that was written whole but not yet put in its place counts when the other one is gone.
static func _read() -> void:
	if _known:
		return
	_known = true
	var json := JSON.new()
	for path: String in [kept_in, kept_in + ".new"]:
		if not FileAccess.file_exists(path) or json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
			continue
		for k: String in now:
			var x: Variant = json.data.get(k)
			if now[k] is bool and x is bool:
				now[k] = x
			elif now[k] is int and x is float:
				now[k] = clampi(int(x), 0, 10) if not VALUES.has(k) else int(x) if int(x) in VALUES[k] else USUAL[k]
		return
	_damaged = FileAccess.file_exists(kept_in)


## Lays a damaged file aside, before the next change would write over it. What the player should know, "" = nothing.
static func mend() -> String:
	_read()
	if not _damaged:
		return ""
	_damaged = false
	PortSave.move(kept_in, kept_in + ".damaged")
	return "The file with your settings was damaged.\nThe usual settings are in effect now."


## The bus for music, noises or voices; made when it is asked for the first time. A bus is added by setting bus_count, everywhere: add_bus() does it without the lock, while the thread of the sound may go through them.
static func bus(of: String) -> StringName:
	PortSoundGuard.begin()
	if AudioServer.get_bus_index(BUSES[of]) < 0:
		AudioServer.bus_count += 1
		AudioServer.set_bus_name(AudioServer.bus_count - 1, BUSES[of])
		_read()
		AudioServer.set_bus_volume_linear(AudioServer.bus_count - 1, now[of] / 10.0)
	return BUSES[of]


static var _master_limiter: AudioEffectHardLimiter


## Puts everything into force: loudness, size of the picture, full screen, V-Sync. Without a window full screen and V-Sync are left alone.
static func apply() -> void:
	_read()
	# Catch peaks when voices, music and effects sum above full scale.
	if not _master_limiter:
		_master_limiter = AudioEffectHardLimiter.new()
		_master_limiter.ceiling_db = -0.3
		AudioServer.add_bus_effect(0, _master_limiter)
	AudioServer.set_bus_volume_linear(0, now.volume / 10.0)
	for k: String in BUSES:
		AudioServer.set_bus_volume_linear(AudioServer.get_bus_index(bus(k)), now[k] / 10.0)
	PortSound.put_out(now.output)
	(Engine.get_main_loop() as SceneTree).root.scaling_3d_scale = now.scale / 100.0
	if DisplayServer.get_name() != "headless":
		var full := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
		if full != now.full_screen:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if now.full_screen else DisplayServer.WINDOW_MODE_WINDOWED)
		var sync := DisplayServer.VSYNC_ENABLED if now.vsync else DisplayServer.VSYNC_DISABLED
		if DisplayServer.window_get_vsync_mode() != sync:
			DisplayServer.window_set_vsync_mode(sync)


## Writes all settings, first beside the old file and then in its place, so that a full disk does not cost the old ones (PortSave.put). What went wrong, "" = nothing.
static func _write() -> String:
	var fresh := kept_in + ".new"
	var told := PortSave.put(fresh, JSON.stringify(now))
	if told:
		return told.trim_suffix(".")
	return PortSave.LOCKED.trim_suffix(".") if PortSave.move(fresh, kept_in) else ""


## One setting: at once in force, written to the file, and shown on the page if it is open. If it cannot be written it still counts until the game is closed, and the player is told:
## on the page, or over the picture of a game that runs, there only the first time.
static func change(what: String, to: Variant) -> void:
	_read()
	now[what] = to
	if what == "turbo" and PortTurbo.on:
		PortTurbo.turn(true)
	apply()
	var before := _unsaved
	_unsaved = _write()
	var page := (Engine.get_main_loop() as SceneTree).root.find_child("SettingsPage", true, false) as PortSettings
	if page:
		page._fill()
		page._moved()
	elif _unsaved and not before:
		for n in (Engine.get_main_loop() as SceneTree).root.get_children():
			if n is PortField:
				n.tell("Settings could not be saved: " + _unsaved)


## It grows dark before it is gone (Settings_StartClose 00417f20).
func close(answer: Variant) -> void:
	if _is_dark:
		super(answer)
	else:
		_grow_dark_first(answer, COMES)


## Those that stand before a new game; the answer is true once the game is to begin.
static func before_game() -> PortSettings:
	var p := PortSettings.new()
	p.begins = true
	return p


## The lines, then "Controls", "Restore defaults" and "Back". Before a new game "Start game" stands in its place ("End" in the original); the cursor begins at the top, and up leads to it.
func _ready() -> void:
	name = "SettingsPage"
	_by_pad = PortPad.by_pad
	_hand = PortControls.in_hand()
	_read()
	list = Rows.new(lines().size() + 3, 520, 20)
	_about = words(" ", 16, GREY)
	_fill()
	_moved()
	ground(box(column([words("Settings", 28, GOLD), list, _about])))


## A value as the page writes it.
func _shown(k: String, x: Variant) -> String:
	var text := ""
	match k:
		"full_screen": text = "Full screen" if x else "Windowed"
		"scale": text = "%d %%" % x
		"camera": text = "Homing" if x == 2 else "Manual"
		"stick": text = [PortControls.called("look", _by_pad), "Both", PortControls.called("L2R2", _by_pad)][x]
		"battle": text = "Auto" if x else "Manual"
		"output": text = said(PortLook.data, "settings", OUTPUT[x][0], OUTPUT[x][1])
		"speech": text = said(PortLook.data, "settings", SPEECH[x][0], SPEECH[x][1])
		"language": text = "Japanese" if x == JAPANESE else "English"
		"turbo": text = "Unlimited" if x == 16 else "x%d" % x
		_: text = ("On" if x else "Off") if x is bool else "%d" % x
	return text


## Writes all lines with their values.
func _fill() -> void:
	var rows := lines().map(func(l: Array) -> Array: return [l[1], "< %s >" % _shown(l[0], now[l[0]]), true])
	list.fill(rows + [["Controls", "", true], ["Restore defaults", "", now != USUAL], ["Start game" if begins else "Back", "", true]])


## Names the buttons anew when the player takes up another thing.
func _process(delta: float) -> void:
	super(delta)
	if PortControls.in_hand() != _hand:
		_hand = PortControls.in_hand()
		_by_pad = PortPad.by_pad
		_fill()
		_moved()


## Explains the line under the cursor, with its usual value; instead of that, what went wrong if the settings could not be saved.
func _moved() -> void:
	var n := list.at
	_about.text = ABOUT[lines()[n][0]] if n < lines().size() else ABOUT.controls if n == lines().size() else ABOUT.usual if n == lines().size() + 1 else ""
	if n < lines().size() and lines()[n][0] == "camera":     # the two the original offers
		_about.text = _line_of(33, "Automatic camera that generally follows your target.") if now.camera == 2 else _line_of(31, "Control the camera yourself.")
	if n < lines().size() and lines()[n][0] == "output":
		_about.text = _line_of(OUTPUT[now.output][2], OUTPUT[now.output][3])
		var active := PortSound.resolve_output(now.output, AudioServer.get_speaker_mode())
		if active != now.output:
			_about.text = "Using %s. Set the speaker layout in Windows and restart." % OUTPUT[active][1]
	if n < lines().size() and lines()[n][0] == "speech":
		_about.text = _line_of(SPEECH[now.speech][2], SPEECH[now.speech][3])
	if n < lines().size():
		_about.text = (_about.text + "\n" if _about.text else "") + "Default: " + _shown(lines()[n][0], USUAL[lines()[n][0]])
	elif not _about.text:
		_about.text = " "
	if _unsaved:
		_about.text = "Settings could not be saved: %s.\nThey stay in effect until you quit." % _unsaved


## Line n of the original's own words about its settings, broken where the original breaks it.
static func _line_of(n: int, plain: String) -> String:
	return said(PortLook.data, "settings", n, plain)


## Left and right: the next value of this line, with the noise of a choice when one was stored (MenuSetting_Pressed 00419d80).
func _sideways(by: int) -> void:
	if list.at < lines().size() and _step(lines()[list.at][0], by):
		noise(CHOOSE)


## The next value of setting k; false = it stands at its end. Two values go round, longer lists and numbers stop at their ends.
func _step(k: String, by: int) -> bool:
	var was: Variant = now[k]
	if was is bool:
		change(k, not was)
	elif VALUES.has(k):
		var all: Array = VALUES[k]
		change(k, all[wrapi(all.find(was) + by, 0, all.size())] if all.size() == 2 else all[clampi(all.find(was) + by, 0, all.size() - 1)])
	else:
		change(k, clampi(was + by, 0, 10))
	if k == "vibration" and now.vibration and not was:
		PortPad.shake(10, 0xc0)                          # so that one feels it (Vibration_Switch)
	elif k == "vibration" and not now.vibration:
		PortPad.still()                                  # Pad_AllowVibration 0012c830
	return now[k] != was


## Opens the page of the buttons, sets everything back, leaves, or switches a line with few values.
func _chosen(n: int) -> void:
	match n - lines().size():
		0: over(PortControls.new())
		1:
			for k: String in USUAL:
				now[k] = USUAL[k]
			change("turbo", USUAL.turbo)                 # the only one that needs more than apply(): its speed may be running now
			list.move(1)
			_moved()
		2:
			if begins:
				close(true)
			else:
				_left()
		_:
			if now[lines()[n][0]] is bool or VALUES.has(lines()[n][0]):
				_step(lines()[n][0], 1)
