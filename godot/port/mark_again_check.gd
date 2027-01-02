extends SceneTree
## Is nothing of its last use seen on a figure of a sign, a spark or a trace that is taken again?   -s port/mark_again_check.gd [-- file,file..]
## The original makes a figure of its own each time (Figure_Create 00293550, Ailment_Show 2038f560). Here those that are over are taken again, so every movement
## behind every other one, with PortMark.begin_new() between them, has to give what a new figure gives: size, place and turn of each part, its colour, and whether it is seen.

const MORE := ["1997", "1998", "2060", "2010_1", "2010_2"]    # sparks, the way of a blade (fight_show.gd), traces on the ground (tread.gd)
const LOOKS := [1, 4, 12]          # rounds after which they are laid side by side
const TOLD := 12                   # so many faults are named

var _track: Array = []             # colours of a movement that is laid over a figure (looks.json)
var _wrong := 0                    # pairs of movements that differ
var _pairs := 0                    # and how many there were


## Begins; the lists have to be there first.
func _initialize() -> void:
	_run.call_deferred()


## What is seen of a figure in some rounds of a movement: a line for each part and round.
func _looks(m: PortMark, movement: int) -> Dictionary:
	var out := {}
	seed(7)
	m.play(movement)
	for r in range(1, LOOKS[-1] + 1):
		m.step()
		if r in LOOKS:
			m.show_between(1.0, Basis.IDENTITY)
			for i in m._names.size():
				var mesh: Node = m._figure._meshes.get(i)
				out["%s in round %d" % [m._names[i], r]] = [m._moves.size[i].snappedf(0.001), m._moves.place[i].snappedf(0.01), str(m._moves.turn[i].normalized()),
					mesh.visible if mesh else false, mesh.get_meta("tint", 0) if mesh else 0]
	return out


## Every figure of the lists, or those named behind --.
func _run() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", false)
	var files: Array = PortKnown.json(data.path_join("battle/signs.json"))["marks"].keys() + MORE
	for a in OS.get_cmdline_user_args():
		files = Array(a.split(","))
	var opened := 0
	var laid: Dictionary = PortKnown.json(data.path_join("battle/looks.json"))["laid"]
	for file: String in laid:
		for one: Array in laid[file].values():
			for tracks: Array in one[1].values():
				if not _track:
					_track = tracks.filter(func(o: Array) -> bool: return o[0] == "colour")
	for file: String in files:
		var m := PortMark.open(data, mods, file)
		if not m:
			continue
		opened += 1
		root.add_child(m)
		var should := {}
		for n: int in m._parts:
			var fresh := PortMark.open(data, mods, file)
			root.add_child(fresh)
			should[n] = _looks(fresh, n)
			_dispose(fresh)
		for before: int in should:
			for n: int in should:
				m.begin_new()
				_looks(m, before)
				_dress(m)
				m.begin_new()
				_pairs += 1
				var here := _looks(m, n)
				for k: String in here:
					if here[k] != should[n][k]:
						_wrong += 1
						if _wrong <= TOLD:
							print("WRONG  %s, movement %d behind %d, %s: %s, should be %s" % [file, n, before, k, here[k], should[n][k]])
						break
		_dispose(m)
	print("%d figures, %d pairs of movements" % [opened, _pairs])
	if not _pairs:
		_wrong += 1
	print("%d WRONG" % _wrong)
	PortStock.clear()
	await process_frame
	quit(mini(_wrong, 100))


## What a maker does to the look of a figure: its own colour, one on top, and a movement laid over it, here one that colours every part.
func _dress(m: PortMark) -> void:
	var parts := {}
	for name_: Variant in m._names:
		parts[str(name_)] = _track
	m.look_so({own = [0.4, 1.2, 0.1], extra = [1.5, 0.7, 0.9, 1.2], over = 1}, {"1": [60, parts]} if m._figure else {})
	m.step(false)
	m.show_between(1.0, Basis.IDENTITY)


## Release mesh references while their materials still exist in the dummy renderer.
func _dispose(m: PortMark) -> void:
	if DisplayServer.get_name() == "headless":
		for node in m.find_children("*", "MeshInstance3D", true, false):
			node.mesh = null
	m.free()
