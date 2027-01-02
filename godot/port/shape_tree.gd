class_name PortShapeTree
extends RefCounted
## The shapes of a figure as they hang together, and whether two figures touch: Shapes_HitShapes of the game, step by step. What counts is the FIRST pair it finds, and in which order
## it looks depends on both trees; so they stay as the file has them (battle/shape_sizes.json of tools/export_shape_sizes.py). Places are metres as Godot has them, sizes units of the game.

const STRIKES := 12                # kinds of shapes: the two that strike
const IS_HIT := 32                 # a body that can be struck
const WIDER := 1000.0              # Touch_SetSize makes the balls round what strikes so much larger than the blow


## One part of a figure.
class Part:
	var name := ""  # of the node it hangs on
	var own := 0                   # kinds of its own shapes
	var below := 0                 # kinds here and below
	var children: Array = []  # places in the list
	var shapes: Array = []         # [ball, half sides or radius (Vector3), middle (Vector3, as Godot has it, metres), number among the striking shapes of the figure or -1]
	var around: Array = []         # [radius, middle] of the ball round everything here and below, [] = not known: never keeps anybody out


## A figure in one test: its tree, where its parts are now, and which kinds of shapes count.
class Pose:
	var parts: Array  # Part
	var kinds := 0  # mask
	var where: Array[Transform3D] = []  # of each part
	var there: Array[bool] = []    # false = the figure has no such node
	var radius := 0.0              # of all balls that strike, 0 = as they are made (Touch_SetSize)
	var has_struck := false        # it has been given such a radius before: the ball round all of it is that large for good
	var sizes := {}                # number of a striking shape -> half sides now, where the movement changes them


static var _trees := {}            # what is asked for -> Array of Part


## The tree of a person's figure; own: his shapes as in battle/shapes.json, taken in their order when the file has no tree.
static func of_person(folder: String, who: int, model: int, own: Array) -> Array:
	var kinds: Dictionary = PortMissileShapes.known(folder).get("people", {}).get(str(who), {})
	return _open([folder, who, model], kinds.get(str(model), kinds.get("", [])), own)


## That of a figure that is sent off; own: `balls` of missiles.json.
static func of_figure(folder: String, file: int, own: Array) -> Array:
	return _open([folder, file], PortMissileShapes.known(folder).get("trees", {}).get(str(file), []), own)


## Only shapes in a row: all hang on one part without any.
static func of_shapes(own: Array) -> Array:
	return _open(null, [], own)


## key: null = not kept.
static func _open(key: Variant, from: Array, own: Array) -> Array:
	if key != null and _trees.has(key):
		return _trees[key]
	var out := []
	var strikes := 0
	for x: Array in from:
		var p := Part.new()
		p.name = x[0]
		p.own = int(x[1])
		p.below = int(x[2])
		p.children = x[3].map(func(n: float) -> int: return int(n))
		p.around = [float(x[5][0]), _metres(x[5], 1)]
		for s: Array in x[4]:
			p.shapes.append([s[0] != 0, Vector3(s[1], s[2], s[3]), _metres(s, 4), strikes if p.own & STRIKES else -1])
			strikes += int(p.own & STRIKES != 0)
		out.append(p)
	if not from:
		var top := Part.new()
		out.append(top)
		for s: Array in own:
			if out.size() == 1 or out[-1].name != s[0]:
				var p := Part.new()
				p.name = s[0]
				p.own = int(s[1])
				p.below = p.own
				top.below |= p.own
				top.children.append(out.size())
				out.append(p)
			out[-1].shapes.append([s[2] != 0, Vector3(s[3], s[4], s[5]), _metres(s, 6), strikes if int(s[1]) & STRIKES else -1])
			strikes += int(int(s[1]) & STRIKES != 0)
	if key != null:
		_trees[key] = out
	return out


## Three numbers of the game as a place in Godot.
static func _metres(from: Array, at: int) -> Vector3:
	return Vector3(from[at], -from[at + 1], -from[at + 2]) * 0.01


## An actor as he is posed now.
static func pose(parts: Array, kinds: int, actor: PortActor) -> Pose:
	var out := Pose.new()
	out.parts = parts
	out.kinds = kinds
	for p: Part in parts:
		var n := actor.moves.numbered(p.name) if p.name else -1
		out.there.append(n >= 0 and n < actor._is.size())
		out.where.append(actor._is[n] if out.there[-1] else Transform3D.IDENTITY)
	return out


## The first pair of parts that touch: [place of the one of a, place of the one of b] in their lists; [] = none.
static func touch(a: Pose, b: Pose) -> Array:
	var out := []
	if a.parts and b.parts:
		_look(a, 0, b, 0, out)
	return out


## One part of a, with all below it, against one of b.
static func _look(a: Pose, i: int, b: Pose, j: int, out: Array) -> bool:
	var p: Part = a.parts[i]
	var q: Part = b.parts[j]
	if not a.kinds & p.below or not b.kinds & q.below:
		return false
	if not a.there[i] and p.shapes or not b.there[j] and q.shapes:
		return false
	if a.there[i] and b.there[j] and p.around and q.around:
		var r := _around(a, i)
		var s := _around(b, j)
		if (a.where[i] * (r[1] as Vector3)).distance_to(b.where[j] * (s[1] as Vector3)) * 100 > r[0] * widest(a.where[i]) + s[0] * widest(b.where[j]):
			return false
	if p.shapes and q.shapes:
		if not a.kinds & p.own or not b.kinds & q.own:      # nothing below is looked at either
			return false
		for x: Array in p.shapes:
			for y: Array in q.shapes:
				if touches(a.where[i], _half(a, p, x), x[0], x[2], b.where[j], _half(b, q, y), y[0], y[2]):
					out.append_array([i, j])
					return true
	for k: int in q.children:
		if _look(a, i, b, k, out):
			return true
	for k: int in p.children:
		if _look(a, k, b, j, out):
			return true
	return false


## The ball round a part. Whoever strikes has one that lets every shape through; the one round his whole figure stays as large from then on.
static func _around(a: Pose, i: int) -> Array:
	var p: Part = a.parts[i]
	if a.radius > 0 and p.own & STRIKES and p.shapes.any(func(s: Array) -> bool: return s[0]) or a.has_struck and i == 0:
		return [WIDER + a.radius, Vector3.ZERO]
	return p.around


## Half sides of a shape now, of a ball its radius.
static func _half(a: Pose, p: Part, shape: Array) -> Vector3:
	if a.radius > 0 and shape[0] and p.own & STRIKES:
		return Vector3.ONE * a.radius
	return a.sizes.get(shape[3], shape[1])


## How much a part enlarges what hangs on it: the largest of its three axes. A ball stays round and takes this one.
static func widest(t: Transform3D) -> float:
	var b := t.basis
	return sqrt(maxf(b.x.length_squared(), maxf(b.y.length_squared(), b.z.length_squared())))


## Two shapes: the part each hangs on (metres), half sides in cm (a ball its radius), whether it is a ball, and its middle. Touching counts, too (Shape_HitsShape).
## a is the one that asks: between two boxes the order matters (_boxes).
static func touches(a: Transform3D, a_half: Vector3, a_ball: bool, a_middle: Vector3, b: Transform3D, b_half: Vector3, b_ball: bool, b_middle: Vector3) -> bool:
	a.origin = a * a_middle
	b.origin = b * b_middle
	if a_ball and b_ball:                                # Ball_HitsBall
		return a.origin.distance_to(b.origin) * 100 <= a_half.x * widest(a) + b_half.x * widest(b)
	if a_ball:
		return _box_and_ball(b, b_half, a.origin, a_half.x * widest(a))
	if b_ball:
		return _box_and_ball(a, a_half, b.origin, b_half.x * widest(b))
	return _boxes(a, a_half, b, b_half)


## Box_HitsBall. The ball is brought into the space of the box, where the box is upright. box: its part, moved to the middle of the box; half: cm; place: of the ball, metres; radius: cm.
## Two things of the original count only for a part with a size of its own: the half sides are taken times that size, although the space has it already (at size 2 the box
## reaches four times as far), and the squared radius is divided by the size and not by its square.
static func _box_and_ball(box: Transform3D, half: Vector3, place: Vector3, radius: float) -> bool:
	if box.basis.determinant() == 0:                     # shrunk to nothing: there is no such space, nothing is ever in it
		return false
	var into := box.affine_inverse()
	var beyond := ((into * place).abs() * 100 - half * widest(box)).max(Vector3.ZERO)      # what lies beyond its sides
	return beyond.length_squared() <= radius * radius * widest(Transform3D(into.basis.transposed(), Vector3.ZERO))


## Box_HitsBox: is there a direction in which a gap lies between two turned boxes? The three axes of each and the nine that stand square on one axis of both. a, b: their parts,
## moved to the middles of the boxes; half sides in cm. The axes keep the size of their part, the half sides are taken times the larger size, as in the original.
## In the first of the nine the original takes a wrong number for the width of b (the second row for the first), so it sees gaps where the boxes touch:
## about 3 of 100 touching pairs, and others when a and b are exchanged. Copied, since who is hit follows from it.
static func _boxes(a: Transform3D, a_half: Vector3, b: Transform3D, b_half: Vector3) -> bool:
	var p := a_half * 0.01 * widest(a)
	var q := b_half * 0.01 * widest(b)
	var way := b.origin - a.origin
	var t := way * a.basis                               # the way along the axes of a
	var x := b.basis.x * a.basis                         # the axes of b along those of a
	var y := b.basis.y * a.basis
	var z := b.basis.z * a.basis
	var xs := x.abs()
	var ys := y.abs()
	var zs := z.abs()
	var gap := t.abs() - p - xs * q.x - ys * q.y - zs * q.z
	if gap.x > 0 or gap.y > 0 or gap.z > 0:
		return false
	gap = (way * b.basis).abs() - q - Vector3(p.dot(xs), p.dot(ys), p.dot(zs))
	if gap.x > 0 or gap.y > 0 or gap.z > 0:
		return false
	var wide := ys * q.z + zs * q.y                      # how far b reaches in the three directions
	wide.x = ys.y * q.z + zs.x * q.y                     # the wrong number: ys.y, where ys.x belongs
	gap = x.cross(t).abs() - _across(p, xs) - wide
	if gap.x > 0 or gap.y > 0 or gap.z > 0:
		return false
	gap = y.cross(t).abs() - _across(p, ys) - xs * q.z - zs * q.x
	if gap.x > 0 or gap.y > 0 or gap.z > 0:
		return false
	gap = z.cross(t).abs() - _across(p, zs) - xs * q.y - ys * q.x
	return gap.x <= 0 and gap.y <= 0 and gap.z <= 0


## How far a box with half sides p reaches in the directions square on its own axes and on one of the other's, given as `on`: that axis along the box's own, without signs.
static func _across(p: Vector3, on: Vector3) -> Vector3:
	return Vector3(p.y * on.z + p.z * on.y, p.x * on.z + p.z * on.x, p.x * on.y + p.y * on.x)
