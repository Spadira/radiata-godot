extends SceneTree
## What parts hang on while a movement runs, in every movement of data/moves_hangs.json:  -s port/hangs_check.gd [-- SET]
## Round by round: the part hangs on the node its last key names, all nodes stand after what they hang on, and every node lies where it lies when its places are put
## together from the top down, one at a time. A hat that changes hands must not leap: the makers gave its places for the new hand so that it stays where it was, so a leap
## at such a moment means that the hands and the places do not belong together. Then: what stays when the next movement begins, tracks whose times are jumbled, and faces that movements change. Ends with "hangs_check: N WRONG".

const LEAP := 12.0  # cm a part may move more in the round of a change than in the rounds beside it
const OTHER_BODY := ["1284_1"]  # Gob in his other clothes has another body than the one these movements were made for: his hat leaps by 60 cm by its own keys

var wrong := 0  # how many tests failed
var _data := ""  # folder of the converted data


## One line of the result.
func tell(what: String, right: bool) -> void:
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## Runs all parts one after the other.
func _init() -> void:
	await process_frame                                  # figures can stand in a tree only then
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	var path := _data.path_join("moves_hangs.json")
	if not FileAccess.file_exists(path):
		tell("data/moves_hangs.json is there (tools/export_hangs.py)", false)
	else:
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var count := 0
		var changes := 0
		for name: String in all:
			if args and not name.begins_with(args[0]):
				continue
			for file: String in _figures(name.get_slice("_", 0)):
				var m := PortMoves.open(_data, file)
				if "_" in name and not m.add(_data, 1, name):
					tell("%s: there is no such set" % name, false)
					continue
				var from := PortMoves.SET if "_" in name else 0
				for k: String in all[name]:
					if m.has(from + int(k)):
						changes += _movement(m, from + int(k), all[name][k], "%s, movement %s, figure %s" % [name, k, file])
						count += 1
		tell("%d movements in which %d times something changes hands" % [count, changes], count > 0 and changes > 0)
	_stays()
	_jumbled()
	_faces()
	_wings()
	_sizes()
	print("hangs_check: %d WRONG" % wrong)
	PortStock.clear()
	quit(int(wrong > 0))


## All outfits of a figure.
func _figures(file: String) -> Array:
	return Array(DirAccess.get_directories_at(_data.path_join("persons"))).filter(func(f: String) -> bool: return f.get_slice("_", 0) == file and FileAccess.file_exists(_data.path_join("persons/%s/person.gltf" % f)))


## Where node i lies, put together from the top: only by what hangs on what, not by the order of the nodes. Metres.
static func _place_of(m: PortMoves, i: int) -> Transform3D:
	var q := m.turn[i]
	var own := Transform3D(Basis(Quaternion(-q.x, q.y, q.z, q.w)).scaled_local(m.size[i]), Vector3(m.place[i].x, -m.place[i].y, -m.place[i].z) * 0.01)
	return Transform3D.IDENTITY if i == 0 else _place_of(m, m.parent[i]) * own if m.parent[i] >= 0 else own


## One movement from its first to its last round. Gives how often something has changed hands.
func _movement(m: PortMoves, number: int, tracks: Dictionary, told: String) -> int:
	m.begin(number)
	var long := int(m.moves[number].length)
	var was := {}                                        # node -> its last places
	var off := 0
	var far := 0
	var order := 0
	var changes := 0
	var leaps := []
	for t in long + 1:
		m.time = t
		m.pose()
		var places := m.matrices(Vector3.ZERO, 0.0)
		for node: String in tracks:
			var i := m.numbered(node)
			if i <= 0:                                       # the figure has no such part
				continue
			var want := ""
			for key: Array in tracks[node][2]:
				if not want or key[0] <= t:
					want = key[1]
			off += int(m.numbered(want) >= 0 and m.parent[i] != m.numbered(want))
			far += int(places[i].origin.distance_to(_place_of(m, i).origin) > 0.001)
			var before: Array = was.get(i, [])
			before.append([places[i].origin, m.parent[i]])
			if before.size() > 4:
				before.pop_front()
			was[i] = before
			if before.size() == 4 and before[1][1] != before[2][1]:      # it changed between the second and the third of these four rounds
				changes += 1
				var leap: float = before[2][0].distance_to(before[1][0])
				var usual := maxf(before[1][0].distance_to(before[0][0]), before[3][0].distance_to(before[2][0]))
				if (leap - usual) * 100 > LEAP:
					leaps.append("%s at %d by %.0f cm, from %s to %s" % [node, t - 1, leap * 100, _name(m, before[1][1]), _name(m, before[2][1])])
		var at := {}
		for k in m.line.size():
			at[m.line[k]] = k
		for i in m.parent.size():
			order += int(m.parent[i] >= 0 and at[m.parent[i]] > at[i])
	if off or far or order or leaps and not told.get_slice("figure ", 1) in OTHER_BODY:
		tell("%s: hangs on something else in %d rounds, lies elsewhere in %d, stands before what it hangs on in %d; leaps %s" % [told, off, far, order, leaps], false)
	return changes


## The name of a node.
static func _name(m: PortMoves, i: int) -> String:
	return str(m._numbers.find_key(i))


## What a movement has hung on something else stays there when one begins that says nothing of it, and goes back with the one that does.
func _stays() -> void:
	var m := PortMoves.open(_data, "1251")
	var hat := m.numbered("hat")
	var head := m.numbered("Bip01 Head")
	if not m.add(_data, 1, "1251_2_1") or hat < 0 or m.numbered("MoveBox") < 0:
		tell("the hat of figure 1251 is there", false)
		return
	m.begin(PortMoves.SET + 51)
	m.time = m.moves[PortMoves.SET + 51].length
	m.pose()
	tell("the hat of figure 1251 lies on the ground at the end of movement 51", m.parent[hat] == m.numbered("MoveBox"))
	var other := 0
	for k: int in m.moves:
		if not m.moves[k].hangs and not other:
			other = k
	m.begin(other, 10)
	m.pose()
	m.time = 5
	m.pose()
	tell("and still in movement %d, which says nothing of it" % other, m.parent[hat] == m.numbered("MoveBox"))
	m.begin(PortMoves.SET + 53)
	m.time = 230
	m.pose()
	tell("movement 53 puts it on the head again", m.parent[hat] == head)
	var fresh := PortMoves.open(_data, "1251")
	tell("somebody else of the same looks has his own", fresh.parent[hat] == head and PortMoves._trees["1251"][0][hat] == head)


## Tracks with jumbled times, step by step as FindPair of the original does it.
func _jumbled() -> void:
	var h := PortHangs.new()
	tell("empty attachment leaves the current parent alone", h.at(0) == -1)
	h.times = PackedFloat32Array([0, 2])
	h.on = PackedInt32Array([0, 1])
	var actor := PortMoves.new()
	actor.parent = PackedInt32Array([-1, 0, 0])
	actor.size.assign([Vector3.ONE, Vector3.ONE, Vector3.ONE])
	var move := PortMoves.Move.new()
	move.hangs[2] = h
	move.sizes[2] = PortTrack.open(["line", 0, 0, [[0, 1, 1, 1], [4, 5, 5, 5]]])
	actor._hand_on(move, 1.5)
	tell("scale before a handoff uses whole time", actor.size[2] == Vector3.ONE * 2)
	actor._hand_on(move, 2.5)
	tell("compare the old parent before reassignment", actor.parent[2] == 1 and actor.size[2] == Vector3.ONE * 3)
	actor.size[2] = Vector3.ONE * 3.5
	actor._hand_on(move, 2.5)
	tell("keep fractional scale once attached", actor.size[2] == Vector3.ONE * 3.5)
	var t := PortTrack.open(["line", 0, 0, [[0, 0], [10, 1], [30, 2], [20, 3], [40, 4], [50, 5]]])
	var i := 0
	var off := 0
	for x in range(0, 50) + range(49, -1, -1) + [35, 5, 25, 45, 15]:
		while i > 0 and x < t.times[i]:
			i -= 1
		while i + 1 < 6 and not x < t.times[i + 1]:
			i += 1
		var a: float = t.times[mini(i, 4)]
		var b: float = t.times[mini(i, 4) + 1]
		var u: float = (x - a) / (b - a) if b > a else 0.0
		off += int(not is_equal_approx(t.number(x), lerpf(t.keys[mini(i, 4)][0], t.keys[mini(i, 4) + 1][0], u)))
	tell("a track with jumbled times goes from the pair found last", off == 0)
	t.number(45)
	t.forget()
	tell("and from the first key on when the movement begins anew", is_equal_approx(t.number(5), 0.5))


## Changes of a face by a movement: they reach the mesh, stay when it is over, and leave a face alone that lives by itself.
func _faces() -> void:
	for one: Array in [["1521", "1521_3_1", 19, "ds_body01", 0], ["1393_1", "1393_1_3", 1, "MorphObject", 9]]:
		var m := PortMoves.open(_data, one[0])
		var figure := Person.open(_data, one[0], Mods.new("", false))
		if not m.add(_data, 1, one[1]) or not figure or not m.has(PortMoves.SET + one[2]):
			tell("figure %s with set %s is there" % [one[0], one[1]], false)
			continue
		var face := PortFace.open(_data, one[0], m, figure)
		var node := m.numbered(one[3])
		m.begin(PortMoves.SET + one[2])
		m.time = m.moves[PortMoves.SET + one[2]].length
		m.pose()
		m.show_faces(figure, face)
		var seen := -1.0
		for i: int in figure._faces:
			if figure._faces[i][0] == figure._meshes.get(node) and figure._number_of(i) == one[4]:
				seen = figure._faces[i][0].get_blend_shape_value(figure._faces[i][1])
		tell("movement %d of figure %s changes %s: %.2f" % [one[2], one[0], one[3], seen], is_equal_approx(seen, 1.0))
		figure.free()
	var jack := PortMoves.open(_data, "1083")
	var looks := Person.open(_data, "1083", Mods.new("", false))
	var living := PortFace.open(_data, "1083", jack, looks)
	tell("Jack's own face keeps its shapes", living and living.keeps(jack.numbered("MorphObject"), 0) and not living.keeps(0, 0))
	looks.free()


## The wings of a beetle in a room: gone while it sits, there once it has flown up, gone again when it has come down.
func _wings() -> void:
	for file: String in ["1506", "1508", "1509", "1426", "1427"]:
		var figure := Person.open(_data, file, Mods.new("", false))
		var m := PortMoves.open(_data, file)
		var parts := PortParts.open(_data, file, figure)
		if not figure or not parts:
			tell("figure %s has parts that come and go" % file, false)
			continue
		root.add_child(figure)
		var seen := []
		for number: int in [1, 11, 161]:
			m.begin(number)
			m.time = m.moves[number].length
			m.pose()
			parts.show(m, figure, 1.0)
			for n: String in parts._nodes:
				if "Wing" in n:
					seen.append(parts._nodes[n][1])
		tell("wings of figure %s sitting, up in the air, down again: %s" % [file, seen], seen == [0.0, 0.0, 1.0, 1.0, 0.0, 0.0])
		figure.free()


## A size glides in like a place, in the movement below and in one that is laid over it: figure 1519, set 3, its smoke.
func _sizes() -> void:
	for file: String in _figures("1519").slice(0, 1):
		var m := PortMoves.open(_data, file)
		if not m.add(_data, 1, "1519_3_1"):
			continue
		var i := m.numbered("P_smoke01")
		var to := 0
		for k: int in m.moves:
			if k >= PortMoves.SET:
				m.moves[k].open()
				if m.moves[k].sizes.has(i) and not m.moves[k].sizes[i].place(0).is_equal_approx(m.size[i]):
					to = k
					break
		if not to:
			continue
		var before := m.size[i]
		var first: Vector3 = m.moves[to].sizes[i].place(0)
		m.begin(to, 8)
		m.pose()
		var starts := m.size[i]
		m.time = -4
		m.pose()
		var half := m.size[i]
		m.time = 0
		m.pose()
		tell("1519: the size of its smoke glides from %s by %s to %s" % [before, half, first], starts.is_equal_approx(before) and not half.is_equal_approx(before) and not half.is_equal_approx(first) and m.size[i].is_equal_approx(first))
		m.size[i] = Vector3.ONE * 5
		m.lay_over(to, 8, 0, -1, 0, 1)
		m._pose_second()
		var over := m.size[i]
		m._second_shown = 0
		m._pose_second()
		tell("  and in a movement laid over: %s, then %s" % [over, m.size[i]], over.is_equal_approx(Vector3.ONE * 5) and m.size[i].is_equal_approx(first))
		return
	tell("no size to glide was found", false)
