class_name Mods
## Reads the folders in mods/. Later folders (by name) win over earlier ones.
##   mods/<name>/textures/<key>.png   replaces the picture with that key in every room
##   mods/<name>/persons/<file>.glb   changed and new meshes of a figure, rooms/<room>.glb of a room (models.gd)
##   mods/<name>/rooms/<room>.json    {"hide": [...], "move": {"object": {"by": [x,y,z], "turn": degrees, "size": 1.0}}}

static var _mistakes := {}            # what is wrong in a mod -> whether the player has been told; for all that read one, threads too
static var _of_mistakes := Mutex.new()
static var content := preload("res://content_mods.gd").new()


## Main game only. Mount before PortKnown or movement readers start.
func mount(data: String) -> void:
	content = preload("res://content_mods.gd").new()
	content.mount(data, folder, active, wrong)
	PortPad.bind_keys(content.controls)
	PortPad.bind_buttons(content.buttons)


var active: Array[String] = []  # names of the folders that count
var folder := ""  # where they lie
var off := false  # only the original is shown
var _seen := 0                       # when the newest file was saved
var _looked := 0  # ms, when that was last asked
var enough := false  # look_over() stops
var _textures := {}  # picture -> file
var _good := {}  # file of a picture -> whether it can be used
var _lock := Mutex.new()  # for _good
var _rooms := {}  # room -> changes
var _music := {}                     # number of a piece -> file
var _models := {}                    # "persons/1083" -> files


## Reads all folders whose name does not begin with "off-".
func _init(where: String, only_original := false) -> void:
	folder = where
	off = only_original
	_seen = _stamp(folder)
	if only_original or not DirAccess.dir_exists_absolute(folder):
		return
	var names := Array(DirAccess.get_directories_at(folder))
	names.sort()
	for n: String in names:
		if n.begins_with("off-"):
			continue
		active.append(n)
		var base := folder.path_join(n)
		if DirAccess.dir_exists_absolute(base.path_join("textures")):
			for f in DirAccess.get_files_at(base.path_join("textures")):
				if f.get_extension().to_lower() == "png":
					_textures[f.get_basename()] = base.path_join("textures").path_join(f)
		if DirAccess.dir_exists_absolute(base.path_join("music")):
			for f in DirAccess.get_files_at(base.path_join("music")):
				if f.get_extension().to_lower() in ["ogg", "mp3", "wav"]:
					_music[int(f.get_basename().get_slice(" ", 0))] = base.path_join("music").path_join(f)
		for what: String in ["persons", "rooms"]:
			if DirAccess.dir_exists_absolute(base.path_join(what)):
				for f in DirAccess.get_files_at(base.path_join(what)):
					if f.get_extension().to_lower() in ["glb", "gltf"]:
						_models.get_or_add(what.path_join(f.get_basename()), []).append(base.path_join(what).path_join(f))
		if DirAccess.dir_exists_absolute(base.path_join("rooms")):
			for f in DirAccess.get_files_at(base.path_join("rooms")):
				if f.get_extension() != "json":
					continue
				var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(base.path_join("rooms").path_join(f)))
				if data is Dictionary:
					_rooms.get_or_add(f.get_basename(), []).append(_fit(data, base.path_join("rooms").path_join(f)))
				else:
					wrong(base.path_join("rooms").path_join(f), "%s: rooms/%s is not valid JSON" % [n, f])


## Something in a mod cannot be used: said in full where the program reports faults, and kept for the player, who is told at the title which mod and which file (news). path: the file.
static func wrong(path: String, said: String) -> void:
	push_error("Mod: " + said)
	var at := path.replace("\\", "/").rfind("/mods/")
	var parts := path.substr(at + 6).split("/") if at >= 0 else path.split("/").slice(-3)
	var short := parts[0] + ": " + "/".join(parts.slice(1))
	_of_mistakes.lock()
	if not _mistakes.has(short):
		_mistakes[short] = false
	_of_mistakes.unlock()


## The mistakes nobody has been told of yet, as "mod: file"; from now on they count as told.
static func news() -> PackedStringArray:
	var out := PackedStringArray()
	_of_mistakes.lock()
	for m: String in _mistakes:
		if not _mistakes[m]:
			out.append(m)
			_mistakes[m] = true
	_of_mistakes.unlock()
	return out


## Looks at every picture of the mods, so that a damaged one is known before it is wanted. Takes a while with many; for another thread.
func look_over() -> void:
	for key: String in _textures:
		if enough:
			return
		texture_path(key, "")


## The changes of a room that can be made; what is written wrongly is named and left out, for one mistake must not shut the room.
static func _fit(data: Dictionary, where: String) -> Dictionary:
	var out := {hide = [], move = {}}
	var hide: Variant = data.get("hide", [])
	if hide is Array:
		for n: Variant in hide:
			if n is String:
				out.hide.append(n)
			else:
				wrong(where, "%s: \"hide\" takes names, not %s" % [where, n])
	else:
		wrong(where, "%s: \"hide\" must be a list of names" % where)
	var move: Variant = data.get("move", {})
	if not move is Dictionary:
		wrong(where, "%s: \"move\" must be {\"object\": {...}}" % where)
		return out
	for n: String in move:
		var m: Variant = move[n]
		var by: Variant = m.get("by", [0, 0, 0]) if m is Dictionary else null
		if by is Array and by.size() == 3 and by.all(_number) and _number(m.get("turn", 0.0)) and _number(m.get("size", 1.0)):
			out.move[n] = m
		else:
			wrong(where, "%s: '%s' needs {\"by\": [x, y, z], \"turn\": degrees, \"size\": number}" % [where, n])
	return out


## JSON makes every number a float.
static func _number(x: Variant) -> bool:
	return x is float or x is int


## Has anything been saved since? Looks once a second.
func stale() -> bool:
	if off or Time.get_ticks_msec() - _looked < 1000:
		return false
	_looked = Time.get_ticks_msec()
	return _stamp(folder) != _seen


## Changes whenever a file does.
static func _stamp(where: String) -> int:
	var all := 0
	if not DirAccess.dir_exists_absolute(where):         # the folder may be missing beside the finished program
		return all
	for f in DirAccess.get_files_at(where):
		all = hash([all, f, FileAccess.get_modified_time(where.path_join(f))])
	for d in DirAccess.get_directories_at(where):
		all = hash([all, d, _stamp(where.path_join(d))])
	return all


## Files of a mod for "persons/1083" or "rooms/a3".
func models(what: String) -> Array:
	return _models.get(what, [])


## File for a piece, "" = none.
func music(number: int) -> String:
	return _music.get(number, "")


## File for a picture: a mod's, else the original, also when the mod's is no whole PNG. Each is looked at once, when it is first wanted; several threads ask.
func texture_path(key: String, original: String) -> String:
	var own: String = _textures.get(key, "")
	if not own:
		return original
	_lock.lock()
	if not _good.has(own):
		_good[own] = _is_picture(own)
		if not _good[own]:
			wrong(own, "%s is damaged or no PNG picture" % own)
	var good: bool = _good[own]
	_lock.unlock()
	return own if good else original


## Does this file begin and end as a PNG does?
static func _is_picture(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() < 57:               # the smallest there can be
		return false
	var head := file.get_buffer(8)
	file.seek(maxi(file.get_length() - 1024, 0))         # some programs write a few words of their own behind the end
	return head == PackedByteArray([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) and "49454e44" in file.get_buffer(1024).hex_encode()      # IEND


## The same rules as in the game (player_mods.cpp in radiata-recomp/engine): an object turns and grows about its own pivot, and what hangs on it
## moves with it; a hidden object leaves what hangs on it where it is.
func apply(room: String, objects: Node3D, info: Dictionary) -> int:
	var changed := 0
	var pivot: Dictionary = info.get("pivot", {}).duplicate()
	var on: Dictionary = info.get("on", {})
	for data: Dictionary in _rooms.get(room, []):
		for n: String in data.get("hide", []):
			var o := objects.get_node_or_null(NodePath(n)) as Node3D
			if o:
				o.visible = false
				changed += 1
			else:
				push_warning("Room %s has no object '%s'" % [room, n])
		for n: String in data.get("move", {}):
			if not pivot.has(n):
				push_warning("Room %s has no object '%s'" % [room, n])
				continue
			var m: Dictionary = data["move"][n]
			var by: Array = m.get("by", [0, 0, 0])
			var p := _v(pivot[n])
			var turned := Basis(Vector3.UP, deg_to_rad(m.get("turn", 0.0))) * float(m.get("size", 1.0))
			var t := Transform3D(turned, p + _v(by) - turned * p)
			for k: String in pivot:
				if k == n or _hangs(k, n, on):
					var q := t * _v(pivot[k])
					pivot[k] = [q.x, q.y, q.z]
					var o := objects.get_node_or_null(NodePath(k)) as Node3D
					if o:
						o.transform = t * o.transform
			changed += 1
	return changed


## Three numbers as a place.
static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


## Does k hang on n, perhaps over others?
static func _hangs(k: String, n: String, on: Dictionary) -> bool:
	while on.has(k):
		k = on[k]
		if k == n:
			return true
	return false
