extends RefCounted
## Built once before any background readers start. No writes to the installed data.
const LIMITS := {
	"rules": {"experience": [0, 100], "dagols": [0, 100], "clock": [0, 10]},
	"auto_battle": {"delay": [1, 600], "guard": [0, 600], "retry": [1, 600], "force": [1, 3600], "threat": [0, 5000]},
	"camera": {"distance": [0.25, 4], "height": [-1000, 1000], "fov": [0.5, 2], "battle_distance": [0.25, 4]}
}
var rules := {"experience": 1.0, "dagols": 1.0, "clock": 1.0}
var auto_battle := {}
var camera := {}
var controls := {}
var buttons := {}
var menu := {}
var dialogues := {}
var language_pack := false
var layers := {}
var stock := {}
var guests := {}
var _root := ""
var _warn: Callable


func mount(data: String, folder: String, active: Array[String], warn: Callable) -> void:
	_root = data.replace("\\", "/").simplify_path().trim_suffix("/") + "/"
	_warn = warn
	for name in active:
		var base := folder.path_join(name)
		var dir := base.path_join("data")
		if DirAccess.dir_exists_absolute(dir):
			_index(dir, "")
		var path := base.path_join("content.json")
		if not FileAccess.file_exists(path):
			continue
		var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not doc is Dictionary:
			_warn.call(path, "Expected an object in " + path)
			continue
		for section in doc:
			if section == "language_pack" and doc[section] == true:
				language_pack = true
				continue
			var rows: Variant = doc[section]
			if rows is Dictionary and LIMITS.has(section):
				for key: String in rows:
					var bounds: Array = LIMITS[section].get(key, [])
					if bounds and rows[key] is float and rows[key] >= bounds[0] and rows[key] <= bounds[1]:
						get(section)[key] = rows[key]
					else:
						_warn.call(path, "Invalid " + section + "." + key)
				continue
			if rows is Dictionary and section in ["controls", "menu", "buttons"]:
				get(section).merge(rows, true)
				continue
			if not rows is Dictionary or not section in ["patches", "shops", "characters", "dialogues"]:
				_warn.call(path, "Invalid section " + str(section))
				continue
			for key: String in rows:
				var row: Variant = rows[key]
				if not row is Dictionary:
					_warn.call(path, "Expected an object for " + key)
					continue
				match section:
					"patches":
						if _allowed(key) and key.ends_with(".json"):
							layers.get_or_add(_root + key, []).append([path, row])
						else:
							_warn.call(path, "Unsupported data path " + key)
					"shops":
						if key.is_valid_int() and _valid_stock(row):
							stock.get_or_add(int(key), []).append(row)
						else:
							_warn.call(path, "Invalid shop " + key)
					"dialogues":
						if key and row.get("text") is String and row.get("next", "") is String:
							dialogues[key] = row
						else:
							_warn.call(path, "Invalid dialogue " + key)
					"characters":
						if _valid_guest(key, row):
							guests[int(key)] = row
						else:
							_warn.call(path, "Invalid character " + key)


func _allowed(key: String) -> bool:
	if key.is_absolute_path() or key.contains("..") or key.contains("\\") or key.contains(":"):
		return false
	return key in ["names.json", "moves_numbers.json", "moves_hangs.json"] or key.get_slice("/", 0) in ["scripts", "battle", "rooms", "sound", "moves", "moves_axes"]


func _index(dir: String, prefix: String) -> void:
	var d := DirAccess.open(dir)
	if not d:
		return
	for file in d.get_files():
		var key := prefix + file
		if _allowed(key) and (file.ends_with(".json") or key.begins_with("sound/") and file.ends_with(".ogg")):
			layers.get_or_add(_root + key, []).append([dir.path_join(file), null])
	for child in d.get_directories():
		if not d.is_link(child):
			_index(dir.path_join(child), prefix + child + "/")


func _valid_stock(row: Dictionary) -> bool:
	for op: String in row:
		if not op in ["only", "add", "remove"] or not row[op] is Array:
			return false
		for n: Variant in row[op]:
			if not n is float or n < 1 or n > 65535 or int(n) != n:
				return false
	return true


func _valid_guest(key: String, row: Dictionary) -> bool:
	if not key.is_valid_int() or int(key) < 305 or int(key) >= 1000:
		return false
	if not row.get("room") is String or not row.room.is_valid_hex_number(false) or not row.get("name") is String:
		return false
	if not row.get("at") is Array or row.at.size() != 3 or not row.at.all(func(x: Variant) -> bool: return x is float and is_finite(x)):
		return false
	if not row.get("figure") is String or not row.figure.is_valid_filename() or not row.get("heading", 0.0) is float:
		return false
	if not row.get("text") is String or not row.get("scene", 0.0) is float or not row.get("part", 1.0) is float:
		return false
	if not row.get("dialogue", "") is String:
		return false
	if row.has("quest"):
		var q: Variant = row.quest
		if not q is Dictionary or not q.get("id") is String or not q.id or not q.get("done") is String:
			return false
		if not q.get("reminder", "") is String:
			return false
		for k in ["need", "reward"]:
			if not q.get(k) is float or q[k] < 1 or q[k] > 65535 or int(q[k]) != q[k]:
				return false
	return true


func _key(path: String) -> String:
	return path.replace("\\", "/").simplify_path()


func has(path: String) -> bool:
	return not layers.is_empty() and layers.has(_key(path))


func exists(path: String) -> bool:
	return has(path) or FileAccess.file_exists(path)


## A dictionary can address entries of a table or indices in an array.
## Build fresh containers along the edited path so a rejected patch is atomic.
func _merge(base: Variant, patch: Variant, error: Array) -> Variant:
	if patch is Dictionary and (base is Dictionary or base is Array):
		var out: Variant = base.duplicate()
		for k: String in patch:
			if base is Array:
				if not k.is_valid_int() or int(k) < 0 or int(k) >= base.size():
					error.append(k)
					return base
				out[int(k)] = _merge(base[int(k)], patch[k], error)
			else:
				out[k] = _merge(base.get(k), patch[k], error)
		return out
	if base != null and typeof(base) != typeof(patch):
		error.append("type")
	return patch.duplicate(true) if patch is Dictionary or patch is Array else patch


func read(path: String, original := "") -> Variant:
	if layers.is_empty():
		return JSON.parse_string(original if original else FileAccess.get_file_as_string(path))
	var text := original
	if not text and FileAccess.file_exists(path):
		text = FileAccess.get_file_as_string(path)
	var result: Variant = JSON.parse_string(text) if text else null
	for layer: Array in layers.get(_key(path), []):
		var errors := []
		var next: Variant
		if layer[1] == null:
			next = JSON.parse_string(FileAccess.get_file_as_string(layer[0]))
		else:
			next = _merge(result, layer[1], errors)
		if errors or not (next is Dictionary or next is Array) or result != null and typeof(next) != typeof(result):
			_warn.call(layer[0], "Bad JSON or incompatible patch for " + path)
			continue
		result = next
	return result


func wave(path: String) -> AudioStreamOggVorbis:
	if has(path):
		var files: Array = layers[_key(path)]
		for i in range(files.size() - 1, -1, -1):
			var stream := AudioStreamOggVorbis.load_from_file(files[i][0])
			if stream:
				return stream
			_warn.call(files[i][0], "Cannot read Ogg Vorbis file")
	return AudioStreamOggVorbis.load_from_file(path)


func shop(seller: int, entries: Array) -> Array:
	for changes: Dictionary in stock.get(seller, []):
		if changes.has("only"):
			entries = []
		for item in changes.get("only", []) + changes.get("add", []):
			entries.append([int(item), 1, false, -1])
		for item in changes.get("remove", []):
			entries = entries.filter(func(e: Array) -> bool: return e[0] != int(item))
	return entries


## Resolve the entire chain before showing it. Reject loops and broken links.
func sequence(first: String) -> Array:
	var seen := {}
	var pages := []
	while first:
		if seen.has(first) or not dialogues.has(first):
			return []
		seen[first] = true
		var row: Dictionary = dialogues[first]
		pages.append(row.text)
		first = row.get("next", "")
	return pages
