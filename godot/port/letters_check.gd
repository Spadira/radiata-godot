extends SceneTree
## Has every sign that the game can show a picture in its letters?  --headless -s port/letters_check.gd
## Goes through all texts of data/ (texts.txt, scripts, names, words of fights and menus) and through the words of our own pages. A sign that the letters lack would be a gap in a text of the
## game and a strange letter in a label; one whose place in the picture is empty would not be seen either. Both have happened with quotation marks.

## Of data/: what is read there, and with all below it for the scripts. In the others most tables hold names of meshes and no words.
const FOLDERS := {"": ["names.json"], "scripts": [], "battle": ["attack_names.json", "command_names.json", "command_notes.json", "rewards.json", "scenes.json"]}
const OURS := "res://port"         # where our own words are written
const NOT_OURS := ["message.gd"]   # has a list of signs, not words

var wrong := 0                     # signs without a picture
var seen := {}                     # sign -> [how many texts have it, the first of them, its file]


## Everything, one after the other.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var letters := PortLetters.of(data)
	if not letters:
		print("letters_check: NO VERDICT, no letters in data/flat")
		quit(1)
		return
	var full := FileAccess.file_exists(data.path_join("texts.txt"))
	var source := FileAccess.get_file_as_string(data.path_join("texts.txt")) if full else ""
	for line in source.split("\n"):
		if not line.begins_with("#") and not line.begins_with("["):
			_notes(line, "texts.txt")
	var texts := seen.size()
	for folder: String in FOLDERS:
		_files(data.path_join(folder), FOLDERS[folder])
	_own()
	var picture := letters.picture.get_image()
	var size := letters.font.fixed_size
	for c: String in seen:
		var fault := ""
		if not letters._of.has(c):
			fault = "has no picture"
		else:
			var place := letters.cut(c)
			var part := picture.get_region(Rect2i(Vector2i(place[0]), Vector2i.ONE * PortLetters.CELL))
			if part.get_used_rect().size.x < 2:
				fault = "has an empty picture"
			elif place[1] < 2:
				fault = "has no width"
			elif not letters.font.has_char(c.unicode_at(0)) or letters.font.get_glyph_size(0, Vector2i(size, 0), c.unicode_at(0)).x < 2:
				fault = "is missing in labels"
		if fault:
			wrong += 1
			print("WRONG  '%s' (U+%04X) %s: %d texts, the first in %s: %s" % [c, c.unicode_at(0), fault, seen[c][0], seen[c][2], seen[c][1].left(80).replace("\n", "/")])
	print("signs: %d in texts.txt, %d with all others" % [texts, seen.size()])
	if not full:
		print("Installed tables only, texts.txt unavailable")
		print(preload("res://port/verdict.gd").line("installed_letters", seen.size() if seen.size() > 60 else 0, wrong, "signs"))
	else:
		print(preload("res://port/verdict.gd").line("letters_check", seen.size() if texts > 60 else 0, wrong, "signs"))
	quit(int(wrong > 0))


## Notes the signs of one text as it is written with a controller and with the keyboard: signs of buttons become words (text_words.gd). Spaces and ends of lines have no picture.
func _notes(text: String, from: String) -> void:
	for c in PortTextWords.named(text, true) + (PortTextWords.named(text, false) if PortTextWords.has_signs(text) else ""):
		if c in " \n\r\t":
			continue
		if not seen.has(c):
			seen[c] = [0, text, from]
		seen[c][0] += 1


## The tables of a folder with these names; none = all, and those of the folders in it.
func _files(folder: String, names: Array) -> void:
	for name_: String in DirAccess.get_files_at(folder):
		if name_.ends_with(".json") and (not names or name_ in names):
			_words(JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(name_))), name_)
	for name_: String in DirAccess.get_directories_at(folder) if not names else PackedStringArray():
		_files(folder.path_join(name_), [])


## Every string in what was read, but not the names of its entries.
func _words(x: Variant, from: String) -> void:
	if x is String:
		_notes(x, from)
	elif x is Array:
		for v: Variant in x:
			if v is String or v is Array or v is Dictionary:
				_words(v, from)
	elif x is Dictionary:
		_words(x.values(), from)


## Our own words: what stands in quotes in the scripts of our pages, and all signs beyond the plain ones in the others.
func _own() -> void:
	var quoted := RegEx.create_from_string("\"((?:[^\"\\\\]|\\\\.)*)\"")
	for name_: String in DirAccess.get_files_at(OURS):
		if not name_.ends_with(".gd") or name_.ends_with("_check.gd") or name_ in NOT_OURS:
			continue
		var script := FileAccess.get_file_as_string(OURS.path_join(name_))
		var page := script.contains("\nextends PortPage\n") or script.begins_with("extends PortPage\n")
		for line in script.split("\n"):
			if line.strip_edges().begins_with("#"):
				continue
			for q in quoted.search_all(line.get_slice("  # ", 0)):
				var text := q.get_string(1).c_unescape()
				_notes(text if page else "".join(Array(text.split("")).filter(func(c: String) -> bool: return not c.is_empty() and c.unicode_at(0) > 126)), name_)
