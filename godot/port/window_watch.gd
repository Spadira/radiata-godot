class_name PortWindowWatch
extends RefCounted
## For tests with a window: hears every error of the engine and of the scripts, and notes where the moving pictures (PortFlat) lie once they stand still.
## Movements of the game are counted from where a piece is, so one that is begun a second time, or cut off in the middle, leaves its piece in a wrong place for good:
## the same picture then has more and more resting places.

const EVERY := 5                   # pictures from one look to the next
const MANY := 6                    # so many resting places of one piece are told

var ear := PortHuntWatch.Ear.new()
var tree: SceneTree
var heard := {}                    # what went wrong -> how often
var places := {}                   # picture and piece -> resting place -> how often it was seen there
var _pictures := 0                 # counted for EVERY


## Begins to listen and to look.
static func of(tree_: SceneTree) -> PortWindowWatch:
	var w := PortWindowWatch.new()
	w.tree = tree_
	OS.add_logger(w.ear)
	tree_.process_frame.connect(w._look)
	return w


## New errors since the last call, each kind once in all: [what, where from].
func errors() -> Array:
	var out := []
	for e: Array in ear.take():
		if e[0] == "warning":
			continue
		var key := "%s: %s" % [e[1], str(e[2]).left(200)]
		if not heard.has(key):
			out.append([key, e[3]])
		heard[key] = heard.get(key, 0) + 1
	return out


## All moving pictures below this node.
static func flats(from: Node) -> Array[PortFlat]:
	var out: Array[PortFlat] = []
	for c in from.get_children():
		if c is PortFlat:
			out.append(c)
		out.append_array(flats(c))
	return out


## Who shows it: the scripts from the picture up to the game.
static func owner_of(flat: PortFlat) -> String:
	var out := flat._pack
	var n: Node = flat
	while n and not n is PortField:
		var s := n.get_script() as Script
		if s:
			out += " < " + s.resource_path.get_file()
		n = n.get_parent()
	return out


## Does it stand still? What begins again and again, like the blinking of a bar, does not count as moving.
static func rests(t: PortFlat.Thing) -> bool:
	return not t.leaves and t.pieces_shown and t.runs.values().all(func(r: PortFlat.Run) -> bool: return r.move[1] != 0 and r.often != 0)


## Where the pieces of one lie that are to be seen: piece -> place and scale.
static func lies(t: PortFlat.Thing) -> Dictionary:
	var out := {}
	for i in t.pieces.size():
		var q := t.pieces[i]
		if not q.bits & PortFlat.HIDDEN:
			out[i + 1] = [q.at.snappedf(0.1), q.scale.snappedf(0.01)]
	return out


## Notes the resting places of this picture.
func _look() -> void:
	_pictures += 1
	if _pictures % EVERY:
		return
	for flat in flats(tree.root):
		var whose := ""
		for t in flat.things:
			if not rests(t):
				continue
			whose = whose if whose else owner_of(flat)
			var at := lies(t)
			for n: int in at:
				var seen: Dictionary = places.get_or_add("%s, %d, piece %d" % [whose, t.built, n], {})
				seen[at[n]] = seen.get(at[n], 0) + 1


## The pieces with many resting places. Lists and hands have them by right: one for each line.
func wandering() -> PackedStringArray:
	var out := PackedStringArray()
	for k: String in places:
		var seen: Dictionary = places[k]
		if seen.size() >= MANY:
			out.append("%s: %d places, %s" % [k, seen.size(), str(seen.keys().slice(0, 5))])
	return out
