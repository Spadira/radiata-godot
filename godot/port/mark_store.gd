class_name PortMarkStore
extends Node3D
## The figures attacks and spells send off or only show (mark.gd), so that none has to be built in the round it is needed: they are built one a round from the
## moment somebody begins to call a spell, and those that can be made as good as new are kept when they are gone and used again. docs/_speed.md.
## Which can: PortMark.reusable(), held against freshly built ones, property by property, by mark_store_check.gd. All others are built anew each time.

const MOST := 60                   # kept, all together
const OF_ONE := 8                  # of one file

var built := 0                     # how many have been built, ahead or not; for checks
var late := 0                      # those of them that nobody had ordered in time
var _data := ""                    # folder of the game's data
var _mods: Mods                    # may replace their pictures
var _spare := {}                   # file -> those that wait here, out of sight
var _wanted: Array[String] = []    # files still to be built, one a round


## An empty store for one fight.
static func open(data: String, mods: Mods) -> PortMarkStore:
	var s := PortMarkStore.new()
	s._data = data
	s._mods = mods
	return s


## Somebody will need these soon: file -> how many at once. What waits here already counts.
func order(files: Dictionary) -> void:
	for file: String in files:
		if FileAccess.file_exists(_data.path_join("persons/%s/person.gltf" % file)):      # else only a light or a noise
			for i in mini(files[file], OF_ONE) - _spare.get(file, []).size() - _wanted.count(file):
				_wanted.append(file)


## Once a round: one of those that were ordered.
func step() -> void:
	if _wanted and _many() < MOST:
		var file: String = _wanted.pop_front()
		var m := _build(file)
		if m:
			_put_away(m)


## One of these figures under `under`, as if it had just been built; null = there is none of that file.
func take(file: String, under: Node) -> PortMark:
	var m: PortMark = _spare[file].pop_back() if _spare.get(file) else null
	if m:
		remove_child(m)
		m.visible = true
	else:
		_wanted.erase(file)                              # it was ordered, but too late
		m = _build(file)
		late += int(m != null)
	if m:
		under.add_child(m)
	return m


## It is gone: kept for its next use if nothing of this one stays on it, else thrown away. Whoever had it must forget it.
func give(m: PortMark) -> void:
	if not m.reusable() or _many() >= MOST or _spare.get(m.file, []).size() >= OF_ONE:
		m.queue_free()
		return
	m.get_parent().remove_child(m)
	m.as_new()
	_put_away(m)


## Builds one.
func _build(file: String) -> PortMark:
	var m := PortMark.open(_data, _mods, file)
	if m:
		built += 1
		m.remember()
	return m


## Into the store, out of sight.
func _put_away(m: PortMark) -> void:
	m.visible = false
	add_child(m)
	_spare.get_or_add(m.file, []).append(m)


## How many wait here.
func _many() -> int:
	return get_child_count()
