extends SceneTree
## Are figures of spells and attacks that are used again as good as new (mark_store.gd)?   -s port/mark_store_check.gd -- [file,file..]
## Each is used as hard as a fight can: every movement and those laid over it, other sizes, colours, places, particles in the air. Then it is made as new and laid beside a freshly built
## one: every variable, every node, its materials with all their values, its bones, its living particles. Then both play the same movement with the same chance and
## are laid side by side again. What it finds different must not be used again: PortMark.reusable(). With a window (particles exist only there); without one only the rest.

const ROUNDS := 24                 # of each movement
const AGAIN := 30                  # of the one both play afterwards
const DEEP := 14                   # how far values are followed into each other
const TOLD := 12                   # so many faults are named

var _looks := {}                   # file -> movements that may be laid over it (looks.json)
var _lamps: PortRoomLamps          # of a room with a lamp that shines on everything, so that those lamps can reach have been lit
var _wrong := 0                    # how many tests failed
var _seen := {}                    # pairs of objects already laid side by side


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints what came out, and what should have.
func _tell(what: String, here: Variant, there: Variant) -> void:
	_wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## All figures, or those named behind --.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", true)
	var files := _files(data)
	_looks = PortKnown.json(data.path_join("battle/looks.json"))["laid"]
	for a in OS.get_cmdline_user_args():
		files = Array(a.split(","))
	var eye := Camera3D.new()
	root.add_child(eye)
	var store := PortMarkStore.open(data, mods)
	root.add_child(store)
	var shadows := PortShadows.new()
	root.add_child(shadows)
	shadows.open(data)
	var room: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/23e/walk.json")))
	shadows.enter("23e", PortGround.new(), PortMotion.open(data.path_join("rooms/23e"), room, 0))
	_lamps = PortRoomLamps.open(data, "23e", null, shadows)
	var other := {}
	var not_again := []
	var used := 0
	var took := [0.0, 0.0, 0.0]
	for file: String in files:
		var m := store.take(file, root)
		if not m:
			continue
		_use(m)
		if not m.reusable():
			not_again.append(file)
			m.free()
			continue
		used += 1
		var t := [Time.get_ticks_usec()]
		store.give(m)
		t.append(Time.get_ticks_usec())
		var again := store.take(file, root)
		t.append(Time.get_ticks_usec())
		var fresh := PortMark.open(data, mods, file)
		t.append(Time.get_ticks_usec())
		for i in 3:
			took[i] += (t[i + 1] - t[i]) / 1000.0
		root.add_child(fresh)
		for i in fresh._figure._turns.size():             # the number of the one made last: no two have the same (PortFigureOrder)
			if again._figure._turns[i][6] < fresh._figure._turns[i][6]:
				again._figure._turns[i][6] = fresh._figure._turns[i][6]
		_seen.clear()
		var found := _unlike(again, fresh, file, 0) if again == m else "%s: it was not kept" % file
		if not found:
			for one: PortMark in [again, fresh]:
				seed(5)
				var n: int = one._parts.keys()[0] if one._parts else 1
				one.play(n)
				for i in AGAIN:
					one.step(false)
					one.show_between(0.5, Basis.IDENTITY)
			_seen.clear()
			found = _unlike(again, fresh, file + " played", 0)
		if found:
			other[file] = found
		again.free()
		fresh.free()
		if used % 40 == 0:
			await process_frame
	for file: String in other.keys().slice(0, TOLD):
		print("  ", other[file])
	_tell("%d figures used again: those that differ from new ones" % used, other.size(), 0)
	print("on average %.2f ms to put one away, %.2f to take it again, %.2f to build it" % took.map(func(x: float) -> float: return x / maxi(used, 1)))
	print("%d are built anew each time: %s" % [not_again.size(), ", ".join(not_again)])
	await _ahead(data, mods, files)
	print(preload("res://port/verdict.gd").line("mark_store_check", used, _wrong, "figures used again"))
	OS.kill(OS.get_process_id())


## The files of everything attacks send off or show.
func _files(data: String) -> Array:
	var all := {}
	for name: String in ["missiles", "link_figures", "used_things", "miracles"]:
		var d: Dictionary = PortKnown.json(data.path_join("battle/%s.json" % name))
		for f: Variant in d.get("figures", d).values():
			if f is Dictionary and f.has("file"):
				all[f["file"] if f["file"] is String else str(int(f["file"]))] = true
	for movements: Dictionary in PortKnown.json(data.path_join("battle/shown.json"))["sets"].values():
		for rows: Array in movements.values():
			for r: Dictionary in rows:
				all[str(int(r["file"]))] = true
	return all.keys()


## Everything a fight may do to it.
func _use(m: PortMark) -> void:
	seed(3)
	var laid: Dictionary = _looks.get(m.file, {})
	for n: int in (m._parts.keys() if m._parts else [1]):
		m.at = Vector3(100 + n, -50, 30)
		m.heading = 1.0 + n
		m.lean = Vector3(0.2, 0, 0.1)
		m.large = Vector3(2, 1.5, 0.5)
		m.tone = Vector3(0.5, 1.5, 1)
		m.tilt = Basis(Vector3.UP, 0.7)
		m.play(n)
		m.look_so({own = [0.4, 1.2, 0.1], extra = [1.5, 0.7, 0.9, 1.2], over = int(laid.keys()[n % laid.size()]) if laid else 0}, laid)
		m._moves.speed = 1.5
		m.spin()
		if m._names.size() > 1:
			m.swells = [m._names[1], 1.7]
			m.puts = {m._names[1]: Vector3(5, 6, 7)}
			m.drifts = {m._names[1]: Vector2(0.3, 0.4)}
		m.bare = n % 5 == 4
		for i in ROUNDS:
			m.clear = 1.0 - 0.5 * i / ROUNDS
			m.step(i % 2 == 0)
			m.show_between(0.4, Basis(Vector3.RIGHT, 0.3))
			_lamps.show_marks([m] if m.is_in_group(PortRoomLamps.MARKS) else [])
	m.rest()
	m.visible = false


## The first thing in which two values differ, as a sentence; "" = nothing. deep: how far it has gone already.
func _unlike(a: Variant, b: Variant, where: String, deep: int) -> String:
	if typeof(a) != typeof(b):
		return "%s: %s, new: %s" % [where, a, b]
	if a is Callable or deep > DEEP:
		return ""
	if a is Dictionary:
		if a.size() != b.size():
			return "%s has %s, new: %s" % [where, a.keys(), b.keys()]
		for k: Variant in a:
			if k is Object:
				continue
			if not b.has(k):
				return "%s has %s, a new one does not" % [where, k]
			var found := _unlike(a[k], b[k], "%s[%s]" % [where, k], deep + 1)
			if found:
				return found
		return ""
	if a is Array:
		if a.size() != b.size():
			return "%s has %d, new: %d" % [where, a.size(), b.size()]
		for i in a.size():
			var found := _unlike(a[i], b[i], "%s[%d]" % [where, i], deep + 1)
			if found:
				return found
		return ""
	if a is Object and a and b:
		return _unlike_things(a, b, where, deep)
	return "" if a == b or a is float and is_nan(a) and is_nan(b) else ("%s: %s, new: %s" % [where, a, b]).left(200)


## The same for two objects: whatever a script or the engine keeps of them. What both share is the same.
func _unlike_things(a: Object, b: Object, where: String, deep: int) -> String:
	if is_same(a, b) or _seen.has(a):
		return ""
	_seen[a] = b
	if a.get_class() != b.get_class():
		return "%s is a %s, new: %s" % [where, a.get_class(), b.get_class()]
	if a is PortParticles.Store and a.fresh and b.fresh:      # its picture is written anew before anybody draws with it; behind the movement they are compared
		_seen[a.texture] = b.texture
		_seen[a.image] = b.image
	if a is Texture2D:                                   # of the particles
		return "" if a.get_image().get_data() == b.get_image().get_data() else where + ": another picture"
	if a is PortTrack:                                   # what else it has only tells where it looked last; the movement played afterwards shows that it finds the same
		return _unlike([a.times, a.keys], [b.times, b.keys], where, deep + 1)
	if a is ShaderMaterial:
		if a.shader != b.shader:
			return where + " has another shader"
		for u: Dictionary in a.shader.get_shader_uniform_list():
			var found := _unlike(a.get_shader_parameter(u.name), b.get_shader_parameter(u.name), "%s %s" % [where, u.name], deep + 1)
			if found:
				return found
		return ""
	for p: Dictionary in a.get_property_list():
		var name_: String = p.name
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and name_ != "_first" or p.usage & PROPERTY_USAGE_STORAGE and not name_ in ["name", "script", "owner", "multiplayer", "unique_name_in_owner", "scene_file_path"] and not name_.begins_with("metadata/"):
			var found := _unlike(a.get(name_), b.get(name_), where + "." + name_, deep + 1)
			if found:
				return found
	for k: StringName in a.get_meta_list():
		if not b.has_meta(k):
			return "%s has the note %s, a new one does not" % [where, k]
		var found := _unlike(a.get_meta(k), b.get_meta(k), "%s note %s" % [where, k], deep + 1)
		if found:
			return found
	if a is Node:
		if a.get_meta_list().size() != b.get_meta_list().size() or a.get_child_count() != b.get_child_count():
			return "%s has other notes or children: %s %d, new: %s %d" % [where, a.get_meta_list(), a.get_child_count(), b.get_meta_list(), b.get_child_count()]
		for i in a.get_child_count():
			var found := _unlike(a.get_child(i), b.get_child(i), "%s/%s" % [where, b.get_child(i).name], deep + 1)
			if found:
				return found
	return ""


## The store itself: what is ordered is there when it is asked for, one built a round, and building takes nothing of the chance the fight rolls with.
func _ahead(data: String, mods: Mods, files: Array) -> void:
	var some := files.filter(func(f: String) -> bool: return FileAccess.file_exists(data.path_join("persons/%s/person.gltf" % f))).slice(0, 5)
	var store := PortMarkStore.open(data, mods)
	root.add_child(store)
	var want := {}
	for f: String in some:
		want[f] = 2
	seed(9)
	var chance := randf()
	seed(9)
	store.order(want)
	var most := 0
	for i in 2 * some.size():
		var before := store.built
		store.step()
		most = maxi(most, store.built - before)
	_tell("building takes no chance", randf(), chance)
	_tell("built in one round at most", most, 1)
	for f: String in some:
		for i in 2:
			var m := store.take(f, root)
			if m:
				m.free()
			else:
				_tell("ordered figure %s was not built" % f, false, true)
	_tell("%d ordered: those that were not ready" % (2 * some.size()), store.late, 0)
