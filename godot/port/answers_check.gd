extends SceneTree
## Every question of the disc, in talks of people and creatures, in scenes and in rooms: are there as many answers as the original counts (command 15.4 or 15.2 of the texts), does the pen stand before
## the first line of the one that is chosen, and does the script hear that one?  godot --headless -s port/answers_check.gd [-- FILE]
## FILE gets all answers as the port reads them, to be compared with the disc. Needs data/scripts/text_answers.json (tools/export_text_marks.py); another copy of it: PORT_TEXT_ANSWERS.
## An answer may run over several lines. Read as an answer each, the lines at the end of the text named the wrong ones.

const MOST_LINES := 22             # questions with such answers on the disc

var _wrong := 0
var _heard := -1                   # what the script gets
var _count := {}                   # "people", "wild", "scenes", "room_texts", "several lines", "own text", "own text over lines", "answers" -> how many
var _all := {}                     # "script line page" -> answers


## All of it, without pictures.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var people := PortPeople.new()
	people.show_figures = false
	people.leader = PortJack.new()
	people.open(data, null, PortState.new())
	var rows := people._text_answers
	var m := people.message
	m.look(data, Mods.new(data.path_join("../mods"), false))
	m.answered.connect(func(which: int) -> void: _heard = which)
	for kind: Array in [["people", "p"], ["wild", "p"], ["scenes", ""], ["room_texts", "r"]]:
		for file in DirAccess.get_files_at(data.path_join("scripts/" + kind[0])):
			var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/%s/%s" % [kind[0], file])))
			var sets := {"": {"text": all}} if kind[0] == "room_texts" else all
			for one: String in sets:
				if not sets[one] is Dictionary:
					continue
				var from: String = kind[1] + file.get_basename() + (":" + one if one else "")
				for line: String in (sets[one].get("text", {}) as Dictionary):
					_line(m, kind[0], from, line, sets[one]["text"][line], rows.get(from, {}).get(line, {}))
	_tell("questions with an answer over several lines", _count.get("several lines", 0), MOST_LINES)
	for from: String in rows:
		for line: String in rows[from]:
			for page: String in rows[from][line]:
				_tell("list and texts agree: %s, line %s, page %s" % [from, line, page], _all.has("%s %s %s" % [from, line, page]), true, false)
	print("found: ", _count)
	var out := OS.get_cmdline_user_args()
	if out:
		FileAccess.open(out[0], FileAccess.WRITE).store_string(JSON.stringify(_all))
	print("answers_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## All questions of one line of a script, each answer chosen once.
func _line(m: PortMessage, kind: String, from: String, line: String, said: Array, rows: Dictionary) -> void:
	if said.size() < 2:
		return
	for i: int in said[1].size():
		var page: Dictionary = said[1][i]
		var many := int(page.get("choices", 0))
		if not many:
			continue
		var name_of := "%s %s %d" % [from, line, i]
		_add(kind)
		for k in many:
			_begin(m, int(line), said, i, rows)
			var answers := m.answers()
			if not k:
				_all[name_of] = answers
				_look_at(m, name_of, page, many, answers)
			_choose(m, name_of, k + 1, answers)
			_add("answers")


## The number of answers, that none is empty, that a question whose answers all have one line reads as before, and that together they are the end of the text.
func _look_at(m: PortMessage, name_of: String, page: Dictionary, many: int, answers: PackedStringArray) -> void:
	var lines: PackedStringArray = str(m._pages[m._page]["text"]).split("\n")
	var each := m.rows_of()
	var used: int = each.reduce(func(all: int, n: int) -> int: return all + n, 0)
	_tell("%s: answers" % name_of, answers.size(), many, false)
	_tell("%s: none is empty" % name_of, "" in answers, false, false)
	_tell("%s: they end the text" % name_of, " ".join(answers), " ".join(lines.slice(lines.size() - used)), false)
	if used > many:
		_add("several lines")
		print("       %s: %s" % [name_of, " / ".join(answers)])
	else:
		_tell("%s: as before" % name_of, answers, lines.slice(-many), false)
	if used < lines.size():
		_add("own text")
		if lines.size() - used > 1:
			_add("own text over lines")
	if int(page.get("mark", 0)) == 0:                    # the text begins with the answers: nothing may stand over them as a question
		_tell("%s: no line is left over" % name_of, used, lines.size(), false)


## The question is up and listens.
func _begin(m: PortMessage, line: int, said: Array, page: int, rows: Dictionary) -> void:
	m.start(line, said, func(_n: int) -> String: return "Jack", 1, [], [], rows)
	m._open(page)
	_listens(m)
	m.step(false)


## Until it hears buttons: a paper has to stand first, and the pen to be where it goes.
func _listens(m: PortMessage) -> void:
	while m._deaf > 0:
		m.step(false)


## Moves to answer k and presses: the pen must stand at the height of its first line, and the script must hear k.
func _choose(m: PortMessage, name_of: String, k: int, answers: PackedStringArray) -> void:
	for i in k - 1:
		m.step(false, 1)
		_listens(m)
	if m._look and m._look._pen:
		var first := m.rows_of().slice(0, k - 1).reduce(func(all: int, n: int) -> int: return all + n, 0) as int
		var lines := m._look._paper.pieces.filter(func(p: PortFlat.Piece) -> bool: return p.text != "")
		var used: int = m.rows_of().reduce(func(all: int, n: int) -> int: return all + n, 0)
		var at: PortFlat.Piece = lines[lines.size() - used + first]
		_tell("%s: line at the pen for answer %d" % [name_of, k], answers[k - 1].begins_with(at.text), true, false)
		_tell("%s: height of the pen for answer %d" % [name_of, k], roundi(m._look._pen_at + 8 - PortSpeech.HIGH / 2 - at.at.y), 0, false)
	_heard = -1
	m.step(true)
	while m._slides_out:                                 # the script hears it when the paper is gone
		m.step(false)
	_tell("%s: the script hears" % name_of, _heard, k, false)
	m.close()


## One more of a kind.
func _add(what: String) -> void:
	_count[what] = _count.get(what, 0) + 1


## One result: what is, and what it should be. show: also when it is right.
func _tell(what: String, got: Variant, want: Variant, show := true) -> void:
	if got != want:
		_wrong += 1
	if show or got != want:
		print("%s  %s: %s%s" % ["right" if got == want else "WRONG", what, got, "" if got == want else ", should be %s" % [want]])
