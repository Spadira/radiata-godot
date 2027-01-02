class_name PortProgram
extends CanvasLayer
## What only the finished program needs (docs/package.md): its version, the folder of settings and saved games, a word after a run that broke off, and one while the graphics are prepared.

const VERSION := "0.55.3"          # also in export_presets.cfg; tools/make_program.py compares them
const DATA_FORM := 1               # grows when data/ made earlier no longer serves; tools/stamp_data.py writes it into data/form.json
const NEEDED := "res://port/needed.json"      # tables of data/ the scripts name, by tools/make_program.py: needed, and spared = name -> what is missing without it
const RUNS := "user://running.json"           # there while the program runs
const TAKEN := "user://taken_over"            # settings and saved games of the project have been looked for
const READY := "user://graphics_ready"        # for which program and graphics card the shaders were made
const OF_PROJECT := "Godot/app_userdata/Radiata room test"      # where PLAY.cmd keeps its own, in %APPDATA%
const SLOW := 1500                 # ms of preparing before it is said

static var _told: Array[String] = []      # tables the log has named as missing
static var broke_off := false      # the run before did not end by itself
static var _mine := false          # RUNS is of this run

var _word := Label.new()           # how far the graphics are
var _since := Time.get_ticks_msec()


## The first thing the finished program does.
static func begin(parent: Node) -> void:
	_take_over(OS.get_data_dir().path_join(OF_PROJECT))
	_mark()
	print("Radiata Stories, Godot port %s; %s; %s; %s; data: %s; settings and saved games: %s" % [VERSION, OS.get_version_alias(), RenderingServer.get_video_adapter_name(),
			RenderingServer.get_video_adapter_api_version(), PortHome.data(), OS.get_user_data_dir()])
	if DisplayServer.get_name() != "headless" and FileAccess.get_file_as_string(READY) != _graphics():
		parent.add_child(PortProgram.new())


## The end that was meant to be: nothing to tell next time.
static func end() -> void:
	if _mine:
		_mine = false
		DirAccess.remove_absolute(RUNS)


## Copies settings and saved games of the project (PLAY.cmd) once, on the first start. Those stay where they are; what is here already stays, too.
static func _take_over(from: String) -> void:
	if FileAccess.file_exists(TAKEN):
		return
	var all := true
	for name: String in ["card", "saves", "settings.json"]:
		var to := "user://" + name
		if not DirAccess.dir_exists_absolute(to) and not FileAccess.file_exists(to):
			all = _copy(from.path_join(name), to + ".taking") and all
			if all and (DirAccess.dir_exists_absolute(to + ".taking") or FileAccess.file_exists(to + ".taking")):
				all = DirAccess.rename_absolute(to + ".taking", to) == OK
	if all:                                              # else once more next time
		FileAccess.open(TAKEN, FileAccess.WRITE)


## Copies a file or a folder with all in it; what is not there counts as copied. Only a whole copy is true.
static func _copy(from: String, to: String) -> bool:
	if FileAccess.file_exists(from):
		return DirAccess.copy_absolute(from, to) == OK
	if not DirAccess.dir_exists_absolute(from):
		return true
	var good := DirAccess.make_dir_recursive_absolute(to) == OK
	for name in DirAccess.get_files_at(from) + DirAccess.get_directories_at(from):
		good = _copy(from.path_join(name), to.path_join(name)) and good
	return good


## Notes that the program runs. A note of before, whose program is gone, means that it broke off; one still running beside this keeps its own.
static func _mark() -> void:
	var old: Variant = JSON.parse_string(FileAccess.get_file_as_string(RUNS)) if FileAccess.file_exists(RUNS) else null
	if old is Dictionary and OS.is_process_running(int(old.get("process", 0))):
		return
	broke_off = old != null
	var file := FileAccess.open(RUNS, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({process = OS.get_process_id(), version = VERSION, since = Time.get_datetime_string_from_system(false, true)}))
		_mine = true


## What the title says after a run that broke off. saved: there is a game to go on with.
static func news(saved: bool) -> String:
	return "The game did not close properly last time.\n%sA report is in the folder logs beside the saved games (see README.txt)." % ("Continue goes on from the newest save. " if saved else "")


## Does data/ fit this program? One sentence for the player, "" = yes. No form.json counts as form 1. Without a folder "sound" the port is silent by choice.
## A table the game runs without is only told to the log.
static func data_fault(data: String) -> String:
	var path := data.path_join("form.json")
	var form := 1
	if FileAccess.file_exists(path):
		var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		form = int(said.get("form", 0)) if said is Dictionary else 0
	if form > DATA_FORM:
		return "The game's data is newer than this program. Get the newer program (see README.txt)."
	if form < DATA_FORM:
		return "The game's data is older than this program. " + PortHome.again()
	var lists: Variant = JSON.parse_string(FileAccess.get_file_as_string(NEEDED))
	var needed: Variant = lists.get("needed") if lists is Dictionary else null
	var spared: Dictionary = lists.get("spared", {}) if lists is Dictionary else {}
	for name: String in spared:
		if not name in _told and not FileAccess.file_exists(data.path_join(name)):
			_told.append(name)
			print("The game's data lacks %s: %s. The game runs without it." % [name, spared[name]])
	var sound := DirAccess.dir_exists_absolute(data.path_join("sound"))
	var gone: Array = (needed as Array).filter(func(name: String) -> bool: return (sound or not name.begins_with("sound/")) and not FileAccess.file_exists(data.path_join(name))) if needed is Array else []
	if gone:
		return "The game's data is older than this program or incomplete: %s is missing%s. %s" % [gone[0], " and %d more" % (gone.size() - 1) if gone.size() > 1 else "", PortHome.again()]
	return ""


## For which program, card and driver the shaders are made.
static func _graphics() -> String:
	return "%s|%s|%s" % [VERSION, RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()]


## A line at the lower edge, above everything.
func _ready() -> void:
	layer = 100
	_word.hide()
	_word.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_word.offset_top = -44
	_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_word.add_theme_font_size_override("font_size", 20)
	_word.add_theme_color_override("font_outline_color", Color.BLACK)
	_word.add_theme_constant_override("outline_size", 8)
	add_child(_word)


## Says how far PortWarm is, if it takes long; goes when it is done.
func _process(_delta: float) -> void:
	if not PortWarm.done:
		return
	if PortWarm.working:
		_word.visible = Time.get_ticks_msec() - _since > SLOW
		_word.text = "Preparing the graphics: %d %%. Only the first start takes this long." % roundi(PortWarm.share * 100)
		return
	var file := FileAccess.open(READY, FileAccess.WRITE)
	if file:
		file.store_string(_graphics())
	queue_free()
