extends SceneTree
## Japanese voices beside the English ones, with a small list of our own, so no Japanese disc is needed: which wave is taken, with which length, mouth, limit and places; the cries in the sets of noises;
## the change while the game runs; and the line in the settings, which is only there when the voices are.
##     --headless --fixed-fps 60 -s port/japan_check.gd
## With a folder as argument also what tools/export_voices_japan.py has written there: every wave is there and as long as the list says.

const OWN := "user://japan_check"  # the data of this test: lists of sounds and a few waves
const FILE := "user://japan_check.json"      # settings of this test
const LINE := 10101001            # a spoken line
const OTHER := 10101002            # one that is the same on both discs
const CRY := "a10001"              # Jack's set of cries

var wrong := 0  # how many tests failed
var _s: PortSound  # the sound


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## The length of what sounds since last.
func _long() -> float:
	return snappedf(_s.voices[-1].player.stream.get_length(), 0.01)


## Plays that and ends everything again.
func _heard(play: Callable) -> PortSound.Voice:
	_s.stop(15, 0, 0, 1)
	for i in 4:
		_s.step(0)
	return _s.voices[-1] if play.call() else null


## The whole check.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortSettings.kept_in = FILE
	PortSettings._known = true
	PortSettings.now = PortSettings.USUAL.duplicate()
	var has := OS.get_cmdline_user_args()
	if has:
		_whole(has[0])
	var from := data.path_join("sound")
	var to := ProjectSettings.globalize_path(OWN).path_join("sound")
	for d: String in ["speech", "noises", "japanese/speech", "japanese/noises"]:
		DirAccess.make_dir_recursive_absolute(to.path_join(d))
	for f: String in ["sound.json", "noises.json", "limits.json"]:
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for n: int in [LINE, OTHER]:
		DirAccess.copy_absolute(from.path_join("speech/%d.ogg" % n), to.path_join("speech/%d.ogg" % n))
	DirAccess.copy_absolute(from.path_join("speech/%d.ogg" % (LINE + 5)), to.path_join("japanese/speech/%d.ogg" % LINE))
	DirAccess.copy_absolute(from.path_join("speech/%d.ogg" % (LINE + 5)), to.path_join("japanese/noises/japan.ogg"))
	var noises: Dictionary = PortKnown._read(from.path_join("noises.json"))
	DirAccess.copy_absolute(from.path_join("noises/%s.ogg" % noises.sets[CRY]["0"]), to.path_join("noises/%s.ogg" % noises.sets[CRY]["0"]))
	for f: String in noises.sets["0"].values():      # the page of the settings makes them
		if f:
			DirAccess.copy_absolute(from.path_join("noises/%s.ogg" % f), to.path_join("noises/%s.ogg" % f))
	var list := {speech = {str(LINE): [4.3, 90, [7, 9], 2, [0x600, 25]]}, voices = {}, voices2 = {}, sets = {CRY: {"0": "japan"}}, noises = {"japan": [1.0, -1, 0.4922]}, limits = {CRY: {"0": [0x600, 24, 100]}}}
	var kept := to.path_join("japanese.json")
	if FileAccess.file_exists(kept):
		DirAccess.remove_absolute(kept)
	var bare := PortSound.new()
	root.add_child(bare)
	bare.open(ProjectSettings.globalize_path(OWN), Mods.new("", false))
	PortSettings.now.language = PortSettings.JAPANESE
	_say(bare.say("speech", LINE, 0x70) and bare.voices[-1].player.stream.get_length() < 4.2, "chosen, but the voices are not there: English")
	bare.free()
	PortLook.data = ProjectSettings.globalize_path(OWN)
	_say(PortSettings.lines() == PortSettings.LINES, "without them the settings have no line for it")
	FileAccess.open(kept, FileAccess.WRITE).store_string(JSON.stringify(list))
	PortSound._with_japanese.clear()
	PortSettings.now.language = 0
	_s = PortSound.new()
	root.add_child(_s)
	_s.open(ProjectSettings.globalize_path(OWN), Mods.new("", false))
	_s.slots[1] = CRY
	var line := func() -> bool: return _s.say("speech", LINE, 0x70, PortSound.SPEECH << 28)
	var cry := func() -> bool: return _s.noise(1, 0, 0x70, 0)
	var v := _heard(line)
	var english := _long()
	_say(v.mouth != [7.0, 9.0] and v.takes == 1 and v.group != 0x600, "English: its own mouth, place and group, %.2f s" % english)
	_heard(cry)
	var short := _long()
	_say(_s._file_of(CRY, "0") == noises.sets[CRY]["0"], "English cry, %.2f s" % short)
	v = _heard(line)
	PortSettings.change("language", PortSettings.JAPANESE)
	_s.step(0)
	_say(not v.fade and v.player.is_inside_tree() and _long() == english, "changed while it speaks: this line ends in English")
	v = _heard(line)
	_say(v.mouth == [7.0, 9.0] and v.takes == 2 and v.group == 0x600 and v.weight == 25 and v.rounds == 4.3 * 60 and _long() != english, "the next is Japanese, with its own mouth, length, places and group: %.2f s" % _long())
	v = _heard(cry)
	_say(_s._file_of(CRY, "0") == "japan" and _long() != short and v.group == 0x600 and v.rounds >= 100, "the cry of his set too, with its limit: %.2f s" % _long())
	_say(_heard(func() -> bool: return _s.say("speech", OTHER, 0x70)) != null, "what is the same on both discs is still heard")
	_say(_s._file_of("0", "1") == noises.sets["0"]["1"], "noises of the menus stay")
	PortPage.look(ProjectSettings.globalize_path(OWN), Mods.new("", false))
	var page := PortSettings.new()
	root.add_child(page)
	var at := PortSettings.lines().find(PortSettings.LANGUAGE)
	_say(PortSettings.lines()[at - 1][0] == "speech" and page.list.texts[at].slice(0, 2) == ["Voice language", "< Japanese >"], "the line stands below the voices: %s" % [page.list.texts[at]])
	page.list.at = at
	page._moved()
	page._sideways(1)
	_say(PortSettings.now.language == 0 and page.list.texts[at][1] == "< English >", "right goes round to English")
	page._sideways(-1)
	PortSettings._known = false
	PortSettings.now = PortSettings.USUAL.duplicate()
	PortSettings._read()
	_say(PortSettings.now.language == PortSettings.JAPANESE, "and it is kept in the file")
	page._chosen(PortSettings.lines().size() + 1)
	_say(PortSettings.now.language == 0, "Restore defaults: English")
	page.free()
	PortSettings.change("language", PortSettings.JAPANESE)
	var waves := to.path_join("japanese/speech")
	DirAccess.rename_absolute(waves, waves + "_away")
	PortSound._with_japanese.clear()
	var later := PortSound.new()
	root.add_child(later)
	later.open(ProjectSettings.globalize_path(OWN), Mods.new("", false))
	_say(later.say("speech", LINE, 0x70) and snappedf(later.voices[-1].player.stream.get_length(), 0.01) == english and PortSettings.lines() == PortSettings.LINES, "chosen and kept, but the waves are gone and the list is still there: English, and no line for it")
	later.free()
	DirAccess.rename_absolute(waves + "_away", waves)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## What the exporter wrote: lengths of list and waves, and the kinds of numbers the game knows.
func _whole(data: String) -> void:
	var at := data.path_join("sound")
	var japan: Dictionary = PortKnown._read(at.path_join("japanese.json"))
	var known: Dictionary = PortKnown._read(at.path_join("sound.json"))
	for kind: String in ["speech", "voices", "voices2"]:
		var off := 0
		var strange := 0
		for k: String in japan[kind]:
			var wave := AudioStreamOggVorbis.load_from_file(at.path_join("japanese/%s/%s.ogg" % [kind, k]))
			off += int(not wave or absf(wave.get_length() - float(japan[kind][k][0])) > 0.03)
			strange += int(not known[kind].has(k) or japan[kind][k].size() != 5)
		_say(off + strange == 0 and japan[kind].size() > 1000, "%s: %d voices, %d not as long as the list says, %d without an English one" % [kind, japan[kind].size(), off, strange])
	var lost := 0
	for k: String in japan.noises:
		lost += int(not AudioStreamOggVorbis.load_from_file(at.path_join("japanese/noises/%s.ogg" % k)))
	_say(lost == 0, "%d cries of sets, %d missing" % [japan.noises.size(), lost])
