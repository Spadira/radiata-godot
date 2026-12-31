class_name PortSheets
extends RefCounted
## The pictures all flat pages are cut from: menus, bars of a fight, windows. Kept for all pages together, since each page of the menu is made anew with every press and would read them
## from the disc again. No more than MOST; what was not used for longest goes. A whole pack can be read beforehand by another thread.

const MOST := 32 << 20             # bytes on the graphics card: menu and fight together need 31 million
const EACH_PICTURE := 2            # so many are handed to the graphics card in one picture of the game

static var _have := {}             # path -> [picture, bytes]; the one used last stands last
static var _bytes := 0             # of all of them
static var _tasks := {}            # pack and paper -> [number of the task, path -> Image]
static var _read := {}             # path -> Image that another thread has read and nobody has asked for yet


## The picture of this file, null when it cannot be read.
static func picture(path: String) -> Texture2D:
	var image: Image = _read.get(path)
	_read.erase(path)
	var had: Array = _have.get(path, [])
	if had:
		_have.erase(path)
		_have[path] = had
		return had[0]
	if not image:
		image = PortButtonSigns.sheet() if path == PortButtonSigns.path() else Image.load_from_file(path)
	if not image:
		return null
	_keep(path, image)
	return _have[path][0]


## Makes a picture of it and lets go of the oldest ones until all fit.
static func _keep(path: String, image: Image) -> void:
	var size := image.get_data_size()
	_have[path] = [ImageTexture.create_from_image(image), size]
	_bytes += size
	while _bytes > MOST and _have.size() > 1:
		var oldest: String = _have.keys()[0]
		_bytes -= _have[oldest][1]
		_have.erase(oldest)


## Has another thread read all sheets the pieces of this pack are ever cut from.
static func order(data: String, pack: String, mods: Mods) -> void:
	var key := pack + PortFlat.aged()
	if _tasks.has(key) or DisplayServer.get_name() == "headless":
		return
	var moves: Dictionary = PortKnown.json(PortKnown.tried(data.path_join("flat/%s.json" % pack)))
	var paper := PortFlat.aged()
	var had := {}                                        # the names only: a thread may not look into what changes meanwhile
	for path: String in _have:
		had[path] = true
	var out := {}
	_tasks[key] = [WorkerThreadPool.add_task(_read_pack.bind(data.path_join("flat"), pack, moves, paper, mods, had, out)), out]
	var tree := Engine.get_main_loop() as SceneTree
	if not tree.process_frame.is_connected(_hand_over):
		tree.process_frame.connect(_hand_over)


## The work of that thread: which sheets, then their files.
static func _read_pack(folder: String, pack: String, moves: Dictionary, paper: String, mods: Mods, had: Dictionary, out: Dictionary) -> void:
	for name_of: String in _named(pack, moves, paper):
		if PortStock.over:
			return
		var path := folder.path_join(name_of)
		var better := path.replace("/paper_", "/sheet_")     # as PortFlat.sheet takes them
		if FileAccess.file_exists(better):
			path = better
		if mods:
			path = mods.texture_path(path.get_file().get_basename(), path)
		if not had.has(path) and FileAccess.file_exists(path):
			var image := Image.load_from_file(path)
			if image:
				out[path] = image


## The files the movements of a pack name: sheet, way to read it, colours.
static func _named(pack: String, moves: Dictionary, paper: String) -> Array:
	var names: Dictionary = moves.get("sheets", {"1": "common"})
	var found := {}
	for one: Variant in moves.values():
		if not one is Array:
			continue
		for key: Array in one[3]:
			for change: Array in key[1]:
				for w: Array in change[1]:
					if int(w[0]) == 8 and int(w[2]) & 255 != 255:
						var from: String = names.get(str(int(w[2]) & 255), pack)
						if from == PortFlat.YOUNG and pack == "menu":
							from = paper
						found["%s_%x_%d.png" % [from, int(w[2]) >> 8 & 255, int(w[2]) >> 20]] = true
	return found.keys()


## Once a picture while something was ordered: takes over what has been read, a few at a time.
static func _hand_over() -> void:
	for key: String in _tasks.keys():
		if WorkerThreadPool.is_task_completed(_tasks[key][0]):
			PortStock.wait(_tasks[key][0])
			_read.merge(_tasks[key][1])
			_tasks.erase(key)
	for path: String in _read.keys().slice(0, EACH_PICTURE):
		picture(path)
	if not _tasks and not _read:
		(Engine.get_main_loop() as SceneTree).process_frame.disconnect(_hand_over)
