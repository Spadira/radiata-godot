extends SceneTree
## Saves without end, for tools/killed_saves.py, which ends this program at any moment and starts it again:  --headless -s port/killed_saves.gd -- FOLDER FIRST-NUMBER [seed]
## By hand into six places in turn and as the autosave, by another thread as in the game; two games take turns with the autosave, so that the last one of the other is set aside. Each saved game has a
## number, at its beginning and its end and as its time played. A line of hand.txt or auto.txt says that it begins, another one behind it that it is finished.
## Before that it looks at everything that is there, as the title does, and writes it into look.txt.

const PLACES := 6                  # written in turn
const RESTS := [20, 21]            # written once, with `seed`: nobody may touch them
const TURNS := 5                   # autosaves until the other game has its turn

var folder := ""                   # of this test
var number := 0                    # of the next saved game
var base := {}                     # a real saved game
var state_of_base := ""            # its state, without the time played
var _hand: FileAccess              # the notes of the main thread
var _auto: FileAccess              # and those of the thread that writes the autosave


## Begins; the rest has to wait for the first picture.
func _initialize() -> void:
	_go.call_deferred()


## A file to write on in, line by line.
func _notes(name: String) -> FileAccess:
	var path := folder.path_join(name)
	if not FileAccess.file_exists(path):
		FileAccess.open(path, FileAccess.WRITE).close()
	var f := FileAccess.open(path, FileAccess.READ_WRITE)
	f.seek_end()
	return f


## A line that is on the disc before anything else is done, whatever happens to this program.
static func _line(f: FileAccess, what: String) -> void:
	f.store_line(what)
	f.flush()


## A real saved game, made once.
func _base() -> void:
	var path := folder.path_join("../base.json").simplify_path()
	if not FileAccess.file_exists(path):
		var field := PortField.new()
		root.add_child(field)
		field.people.show_figures = false
		field.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", true), "a3", 1)
		field.hand_out()
		field.set_physics_process(false)
		FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(PortSave.take(field)))
		field.free()
	base = JSON.parse_string(FileAccess.get_file_as_string(path))
	state_of_base = _state(base)


## The state of a saved game as text, without the time played.
static func _state(d: Dictionary) -> String:
	var s: Dictionary = d.state.duplicate()
	s.erase("rounds")
	return JSON.stringify(s)


## The saved game with this number.
func _numbered(n: int, game: String) -> Dictionary:
	var d := base.duplicate()
	d.state = (base.state as Dictionary).duplicate()
	d.state.rounds = JSON.from_native(n)
	d["a_number"] = n
	d["zz_number"] = n
	d.game = game
	d.mark = "%s %d" % [game, n]
	d.date = Time.get_datetime_string_from_system(false, true)
	return d


## What is at a place: [number, game], number 0 = nothing, -1 = something that is not whole.
func _at(place: int) -> Array:
	if not PortSave.used(place):
		return [0, ""]
	var d := PortSave.read(place)
	if not d or d.get("a_number") != d.get("zz_number") or JSON.to_native(d.state.rounds) != int(d.a_number) or _state(d) != state_of_base:
		return [-1, ""]
	return [int(d.a_number), d.game]


## Everything that is there.
func _look() -> Dictionary:
	var out := {}
	for i: int in range(1, PLACES + 1) + RESTS + [PortSave.AUTO] + PortSave.earlier():
		out[str(i)] = _at(i)
	return out


## Looks, mends as the title does, looks again; then saves until somebody ends it.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	folder = args[0]
	number = int(args[1])
	PortSave.folder = folder.path_join("saves")
	DirAccess.make_dir_recursive_absolute(PortSave.folder)
	_base()
	_hand = _notes("hand.txt")
	_auto = _notes("auto.txt")
	var looks := _notes("look.txt")
	_line(looks, "looks %d" % OS.get_process_id())
	var before := _look()
	PortSave.newest()
	var told := PortSave.mend()
	_line(looks, "saw " + JSON.stringify({process = OS.get_process_id(), before = before, told = told, after = _look(), newest = PortSave.newest()}))
	if "seed" in args:
		for place: int in RESTS:
			_by_hand(place)
		_by_itself("rests")
		PortAuto.finish()
	var turn := randi() % 100
	while true:
		_by_itself("one" if turn / TURNS % 2 else "two")
		if turn % 3:                                     # else both are written at the same time
			PortAuto.finish()
		_by_hand(1 + turn % PLACES)
		PortAuto.finish()
		turn += 1


## As the page for saving does it.
func _by_hand(place: int) -> void:
	var n := number
	number += 1
	_line(_hand, "begins %d %d mine" % [n, place])
	var wrong := PortSave.write(place, _numbered(n, "mine"))
	_line(_hand, "%s %d %d mine %s" % ["failed" if wrong else "finished", n, place, wrong])


## As auto.gd does it.
func _by_itself(game: String) -> void:
	var n := number
	number += 1
	var d := _numbered(n, game)
	PortAuto._writes = WorkerThreadPool.add_task(func() -> void:
		_line(_auto, "begins %d 0 %s" % [n, game])
		var wrong := PortSave.write(PortSave.AUTO, d)
		_line(_auto, "%s %d 0 %s %s" % ["failed" if wrong else "finished", n, game, wrong]))
