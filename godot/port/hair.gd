class_name PortHair
extends RefCounted
## Hair and cloth of one figure: locks, skirts, cloaks, tassels, ears, tails. Hair_Update of the game and what it calls.
## A figure's file names the bones that hang (points), the pieces between them, the bodies a piece is pushed out of and the walls
## a point may not pass (tools/export_hair.py). Once a round every point falls, is braked, the pieces are set back to their length
## and the bones are turned so that they point along the pieces. Places are the game's own: heights grow downwards, 1 = a centimetre.

const GRAVITY := 980.0             # times the squared time, without the half of the school formula
const SAME := 0.99999988           # cosine above which two directions count as one
const DAMPED := 0.95               # how strictly it follows the motion while it is damped
const FRESH := 8.0                 # for so long (1/60 s) after the figure was made
const PLACED := 60.0               # farther than this in a round: he was put there, and the hair goes along (Model_ShiftHair)
const NONE := 255                  # a point that is in no strand yet

static var winds: Array = []       # of the room: [strength, random part, direction] each, for everybody's hair
var _tubes: Array[PortWindTube] = []      # winds in a tube that blow in this round
static var in_fights := false      # a fight proper runs: the original then takes one step of 1/30 s for every two rounds (MainLoop 002b5320), and the brake takes its share once a step
static var off := false            # for comparing: nothing hangs
static var spent := 0              # millionths of a second all hair has taken so far, and for how many figures' rounds: read by speed_check.gd
static var stepped := 0
static var _files := {}            # figure -> what its file says, or null
static var _rooms := {}            # room -> its even winds, from data/hair/rooms.json

var pace := 1.0                    # how many sixtieths a step is: 1, in fights 2
var _ahead := false                # the last step was for two rounds, and this is the second of them
var _shown_turn: Array[Quaternion] = []    # of the bones of the hair, as they were seen last
var _shown_place: Array[Vector3] = []
var _step_turn: Array[Quaternion] = []     # and as the last step has them
var _step_place: Array[Vector3] = []
var damp := FRESH                  # time left in which it nearly only follows the motion (Model_SetHairDamping)
var floor_at := Callable()         # place -> height of the ground there, INF = none
var given := {}                    # node -> where it is in the room, for a check that knows it better than the bones above it say
var chains: Array[Chain] = []
var _bones := PackedInt32Array()   # every bone a point hangs on
var _needed := PackedInt32Array()  # the nodes whose place in the room is asked for, parents first
var _hung := PackedByteArray()     # per node: 1 = a bone of the hair or under one
var _bodies := {}                  # node -> [kind, radius, length, speed lost]
var _walls := {}                   # node -> [kind, speed lost, half sides ..]
var _rest: Array = []              # the file's own turns
var _w: Array[Transform3D] = []    # where the motion puts every needed node, in the room
var _now: Array[Transform3D] = []  # the same with what the hair has done, for those _all_at has gone through
var _lined := PackedInt32Array()   # the parents of the nodes `above` was made for
var _m: PortMoves                  # whose bones are worked on in this round
var _kept_turn: Array[Quaternion] = []     # what the motion gave the bones of the hair, to give back after the pose was taken
var _kept_place: Array[Vector3] = []
var _stood := Vector3.INF          # where his root was in the last round (cm), INF = not known
var _begun := false                # the points were put to their bones once


## The hair of one node of kind 17.
class Chain:
	var node := 0                  # of the figure: by its name a movement says how strictly this hair follows it
	var stiff := 0.0               # how strictly it follows the motion: 1 = no physics. The file's value until a movement gives another (PortMoves._lead_hair)
	var push := Vector3.ZERO
	var bone := PackedInt32Array()
	var wall := PackedInt32Array()
	var weight := PackedFloat32Array()
	var radius := PackedFloat32Array()
	var to_motion := PackedFloat32Array()
	var brake := PackedFloat32Array()
	var to_normal := PackedFloat32Array()
	var fixed := PackedByteArray()
	var bits := PackedByteArray()  # 1 falls, 2 braked, 4 pulled to its normal turn, 8 has a wall, 16 stops at the floor, 32 begins from the normal turn, 64 pushed
	var first := PackedInt32Array()    # per point: where its pieces begin; one more at the end
	var to := PackedInt32Array()       # per piece: the other point
	var spring := PackedByteArray()
	var springy := PackedFloat32Array()
	var thick := PackedFloat32Array()
	var marks := PackedByteArray()     # 1 hits bodies, 2 shortened, 4 shifted, 8 has a size of its own
	var cut := PackedVector2Array()    # shares left out at the start and at the end
	var shift := PackedVector3Array()
	var sizes := PackedVector3Array()   # along the axes of its bone, for those with 8
	var length := PackedFloat32Array()
	var turns := PackedByteArray()     # 1 = stiff and from a bone to its child: it turns the bone
	var bodies := PackedInt32Array()
	var strand := PackedByteArray()
	var hit := PackedByteArray()       # per strand: pushed by something in this round
	# what changes
	var at := PackedVector3Array()
	var was := PackedVector3Array()
	var speed := PackedVector3Array()
	var last: Array[Quaternion] = []   # turn of the bone after the last round
	var normal: Array[Quaternion] = []
	var goal: Array[Quaternion] = []   # turn the motion wants
	var lost := PackedFloat32Array()   # share of the speed lost at walls and bodies in this round
	var placed := PackedByteArray()    # another bone's turn puts it where it is
	var above := PackedInt32Array()    # the nodes the bones hang on, as far as they belong to the hair, parents first (_line_up)
	var early := PackedByteArray()     # a held point further down the list hangs on this bone: its matrix is made before the bone is turned back (see _turn_bones)


## The hair of a figure by its file name ("1083_1"), read once from data/hair. null = nothing hangs on this figure.
static func open(data: String, file: String) -> PortHair:
	if not _files.has(file):
		var path := data.path_join("hair/%s.json" % file)
		_files[file] = PortKnown.take(path) if FileAccess.file_exists(path) else null
	var from: Variant = _files[file]
	var tree: Array = PortMoves._trees.get(file, [])
	if off or not from or not tree:
		return null
	var h := PortHair.new()
	h._build(from, tree)
	return h


## Called when a room begins: its even winds (kind 1d of the room's scene) blow on all hair in it. Each is [strength, random part, direction].
static func enter(data: String, room: String) -> void:
	if not _rooms:
		var path := data.path_join("hair/rooms.json")
		_rooms = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {"": []}
	winds = []
	for w: Array in _rooms.get(room, []):
		winds.append([float(w[0]), float(w[1]), Vector3(w[2], w[3], w[4])])


## Makes the chains out of a figure's exported file (data/hair/FIGURE.json). tree: the figure's nodes as PortMoves keeps them: parents, .., rest turns;
## the length of every piece is the distance of its two bones at rest, as Hair_Prepare measures it after loading.
func _build(from: Dictionary, tree: Array) -> void:
	var parent: PackedInt32Array = tree[0]
	_rest = tree[3]
	var count := parent.size()
	_hung.resize(count)
	var need := PackedByteArray()
	need.resize(count)
	for k: String in from["bodies"]:
		_bodies[int(k)] = from["bodies"][k]
		need[int(k)] = 1
	for k: String in from["walls"]:
		_walls[int(k)] = from["walls"][k]
		need[int(k)] = 1
	var still: Array[Transform3D] = []         # as the file has him: the pieces are as long as they are there (Hair_Prepare)
	for i in count:
		var own := Transform3D(Basis((tree[3][i] as Quaternion).inverse()).scaled_local(tree[4][i]), tree[2][i])
		still.append(own if parent[i] < 0 or i == 0 else still[parent[i]] * own)
	for one: Dictionary in from["hairs"]:
		var c := Chain.new()
		c.node = int(one["node"])
		c.stiff = one["stiff"]
		c.push = Vector3(one["push"][0], one["push"][1], one["push"][2])
		var points: Array = one["points"]
		for p: Array in points:
			var b := int(p[0])
			if b >= count:
				return
			c.bone.append(b)
			c.wall.append(int(p[1]))
			c.weight.append(p[2])
			c.radius.append(p[3])
			c.to_motion.append(p[4])
			c.brake.append(p[5])
			c.to_normal.append(p[6])
			c.fixed.append(int(p[7]))
			c.bits.append(int(p[8]))
			c.normal.append(tree[3][b])
			c.last.append(tree[3][b])
			c.goal.append(tree[3][b])
			_bones.append(b)
			_hung[b] = 1
			need[b] = 1
		var n := points.size()
		c.at.resize(n)
		c.was.resize(n)
		c.speed.resize(n)
		c.lost.resize(n)
		c.placed.resize(n)
		c.strand.resize(n)
		c.early.resize(n)
		for i in n:
			for later in range(i + 1, n):
				if c.fixed[later] and parent[c.bone[later]] == c.bone[i]:
					c.early[i] = 1
		c.strand.fill(NONE)
		var k := 0
		for i in n:                                # the exporter has put the pieces in the order of their points
			c.first.append(k)
			while k < one["pieces"].size() and int(one["pieces"][k][0]) == i:
				var l: Array = one["pieces"][k]
				var other := int(l[1])
				c.to.append(other)
				c.springy.append(l[2])
				c.thick.append(l[3])
				c.spring.append(int(l[4]))
				c.marks.append(int(l[5]))
				c.cut.append(Vector2(l[6], l[7]))
				c.shift.append(Vector3(l[8], l[9], l[10]) if l.size() > 10 else Vector3.ZERO)
				c.sizes.append(Vector3(l[11], l[12], l[13]) if l.size() > 13 else Vector3.ONE)
				c.length.append(still[c.bone[i]].origin.distance_to(still[int(points[other][0])].origin))
				c.turns.append(1 if int(l[4]) == 0 and parent[int(points[other][0])] == c.bone[i] else 0)
				k += 1
		c.first.append(k)
		var strands := 0
		for i in n:
			if _mark(c, i, strands):
				strands += 1
		for i in n:
			if c.strand[i] == NONE:
				c.strand[i] = 0
		c.hit.resize(strands + 1)
		for b: int in one["bodies"]:
			c.bodies.append(b)
		chains.append(c)
	for i in count:                                # what hangs under a bone of the hair goes with it
		if parent[i] >= 0 and i and _hung[parent[i]]:
			_hung[i] = 1
	for i in range(count - 1, 0, -1):              # parents stand before their children
		if need[i] and parent[i] >= 0:
			need[parent[i]] = 1
	need[0] = 1
	for i in count:
		if need[i]:
			_needed.append(i)
	_w.resize(count)
	_now.resize(count)
	_kept_turn.resize(_bones.size())
	_kept_place.resize(_bones.size())
	for list: Array in [_shown_turn, _step_turn, _shown_place, _step_place]:
		list.resize(_bones.size())
	for k in _bones.size():
		_shown_turn[k] = tree[3][_bones[k]]
		_shown_place[k] = tree[2][_bones[k]]


## Hair_MarkStrand: a point and all that hang on it by stiff pieces from bone to child are one strand.
func _mark(c: Chain, i: int, number: int) -> bool:
	var found := false
	for j in range(c.first[i], c.first[i + 1]):
		var o := c.to[j]
		if c.strand[i] != NONE and c.strand[o] != NONE:
			return found
		if c.turns[j]:
			c.strand[i] = number
			c.strand[o] = number
			_mark(c, o, number)
			found = true
	return found


## One round. The motion has just posed him; the bones of the hair get their own turns and places instead.
## stands, heading, lean, over: as for PortMoves.matrices. placed: he was put there, not moved.
func step(moves: PortMoves, stands: Vector3, heading: float, lean := Vector3.ZERO, over := Transform3D.IDENTITY, placed := false) -> void:
	_m = moves
	if moves.parent.size() != _hung.size():
		return
	var root := PortMoves.root_of(stands, heading, lean, over, Vector3.ONE)
	var turn := moves.turn
	var place := moves.place
	for k in _bones.size():
		_kept_turn[k] = turn[_bones[k]]
		_kept_place[k] = place[_bones[k]]
	var began := Time.get_ticks_usec()
	var there := Vector3(root.origin.x, -root.origin.y, -root.origin.z) * 100
	if _ahead and not placed:
		_ahead = false
		_show(1.0)
	else:
		var b := root.basis
		pace = 2.0 if in_fights else 1.0
		step_at(moves, Transform3D(Basis(Vector3(b.x.x, -b.x.y, -b.x.z), Vector3(-b.y.x, b.y.y, b.y.z), Vector3(-b.z.x, b.z.y, b.z.z)), there), placed)
		_ahead = in_fights
		for k in _bones.size():
			_step_turn[k] = turn[_bones[k]]
			_step_place[k] = place[_bones[k]]
		if _ahead and not placed:
			_show(0.5)
	for k in _bones.size():
		_shown_turn[k] = turn[_bones[k]]
		_shown_place[k] = place[_bones[k]]
	spent += Time.get_ticks_usec() - began
	stepped += 1


## A step of two rounds is shown in two halves: share = how far from what was seen last to what the step has made. Hair that a movement leads alone stands as the movement has it in every round.
func _show(share: float) -> void:
	var k := 0
	for c in chains:
		var free := c.stiff < 0.9999 or damp > 0
		for a in c.bone:
			if free:
				_m.turn[a] = _shown_turn[k].slerp(_step_turn[k], share)
				_m.place[a] = _shown_place[k].lerp(_step_place[k], share)
			k += 1


## The same with the root's place as the game has it.
func step_at(moves: PortMoves, root: Transform3D, placed := false) -> void:
	_m = moves
	var here := root.origin
	_w[0] = root
	var parent := moves.parent
	var turn := moves.turn
	var size := moves.size
	var place := moves.place
	if _lined != parent:
		_line_up(parent)
	for i in _needed:
		if i:
			_w[i] = _w[parent[i]] * Transform3D(Basis(turn[i].inverse()).scaled_local(size[i]), place[i])
	for i: int in given:
		_w[i] = given[i]
	if not _begun:
		_begun = true
		reset()
	elif _stood.is_finite() and (placed or here.distance_to(_stood) > PLACED * pace):
		shift(here - _stood)
	_stood = here
	var seconds := pace / 60.0
	_tubes = PortWindTube.all()
	for c in chains:
		if damp > 0:                               # HairDamped_Update
			var own := c.stiff
			c.stiff = DAMPED
			_round(c, seconds)
			c.stiff = own
		else:
			_round(c, seconds)
	damp = maxf(damp - pace, 0.0)


## After the pose was taken: the motion's own values come back, so that it finds them in the next round.
func give_back() -> void:
	for k in _bones.size():
		_m.turn[_bones[k]] = _kept_turn[k]
		_m.place[_bones[k]] = _kept_place[k]
	_m = null                                            # they hold this hair: holding them too would keep both in memory for ever


## Every point to its bone, without speed (HairPoint_Reset): when he is new or shown again. For the first FRESH sixtieths the hair then nearly only
## follows the motion, as Actor_BuildModel asks.
func reset() -> void:
	for c in chains:
		for i in c.bone.size():
			c.at[i] = _w_of(c.bone[i]).origin
			c.was[i] = c.at[i]
			c.speed[i] = Vector3.ZERO
			c.last[i] = _m.turn[c.bone[i]]
			c.goal[i] = c.last[i]
	damp = FRESH


## Hair_Shift: he is put elsewhere, and his hair with him, so that it does not fly behind. by: cm in the room.
func shift(by: Vector3) -> void:
	for c in chains:
		for i in c.at.size():
			c.at[i] += by
			c.was[i] += by


## Where a node is now, with what the hair has done to its bones so far.
func _w_of(i: int) -> Transform3D:
	if not _hung[i]:
		return _w[i]
	var up := _m.parent[i]
	return (_w_of(up) if _hung[up] else _w[up]) * Transform3D(Basis(_m.turn[i].inverse()).scaled_local(_m.size[i]), _m.place[i])


## Where a node's own place is in the room (cm), whatever its turn is.
func _at_of(i: int) -> Vector3:
	var up := _m.parent[i]
	return (_w_of(up) if _hung[up] else _w[up]) * _m.place[i]


## Finds for every chain the nodes its bones hang on, each behind its own parent. parent: of every node, as the figure has them now.
func _line_up(parent: PackedInt32Array) -> void:
	_lined = parent.duplicate()
	for c in chains:
		c.above.clear()
		for b in c.bone:
			var way := PackedInt32Array()
			var k := parent[b]
			while k >= 0 and _hung[k] and not c.above.has(k):
				way.append(k)
				k = parent[k]
			way.reverse()
			c.above.append_array(way)


## Puts the points of a chain where their bones are now, as _at_of says for each; but every node they hang on is worked out once and not once for each bone under it.
## Only while no bone turns in between. held: also the points that are held.
func _all_at(c: Chain, held: bool) -> void:
	var parent := _m.parent
	var turn := _m.turn
	var size := _m.size
	var place := _m.place
	for i in c.above:
		var up := parent[i]
		_now[i] = (_now[up] if _hung[up] else _w[up]) * Transform3D(Basis(turn[i].inverse()).scaled_local(size[i]), place[i])
	var at := c.at
	var bone := c.bone
	var fixed := c.fixed
	for i in bone.size():
		if held or not fixed[i]:
			var up := parent[bone[i]]
			at[i] = (_now[up] if _hung[up] else _w[up]) * place[bone[i]]


## Hair_Update: one step of a chain. t = seconds of the round (1/60 in rooms, 1/30 in fights); the original takes ONE step of whatever length,
## so hair swings a little differently in fights. Order: goals of the motion, points move (HairPoint_Move), pieces to their length
## (HairLink_Rigid, HairLink_Spring), bones turned, pieces out of bodies, points before walls and above the floor, bones of pushed strands turned
## again, new speed = way of the round / t.
func _round(c: Chain, t: float) -> void:
	var n := c.bone.size()
	var turn := _m.turn
	var bone := c.bone                                 # the lists themselves, not copies: looked up once instead of for every point
	var at := c.at
	var was := c.was
	var speed := c.speed
	var last := c.last
	var fixed := c.fixed
	var weight := c.weight
	var first := c.first
	var lost := c.lost
	if c.stiff >= 0.9999:                              # the motion alone: the speed is noted, so that the physics can take over smoothly
		_all_at(c, true)
		for i in n:
			speed[i] = (at[i] - was[i]) / t
			last[i] = turn[bone[i]]
		return
	if c.stiff > 0:                                    # a turn the motion has changed is the new goal
		for i in n:
			if c.to_motion[i] > 1e-6 and turn[bone[i]] != last[i]:
				c.goal[i] = turn[bone[i]]
	for i in n:                                        # HairPoint_Move
		c.placed[i] = 0
		was[i] = at[i]
		var bits := c.bits[i]
		if fixed[i]:
			turn[bone[i]] = last[i]
			at[i] = _at_of(bone[i])
		else:
			var p := at[i]
			if bits & 1:
				p.y += GRAVITY * t * t
			if bits & 64:
				p += c.push * t
			if bits & 2:
				p -= speed[i] * (c.brake[i] * t)
			p += speed[i] * t
			turn[bone[i]] = last[i]
			at[i] = p
		for w: Array in winds:                         # WindEven_Force: it moves the place, not the speed, also of points the head holds
			var f: float = w[0] + w[1] * randf()
			at[i] += w[2] * (f * t / weight[i] if weight[i] > 0 else f * t)
		for w in _tubes:
			at[i] += w.force(at[i], randf()) * (t / weight[i] if weight[i] > 0 else t)
	for i in n:                                        # every piece back to its length
		for j in range(first[i], first[i + 1]):
			var o := c.to[j]
			c.placed[o] = 1
			if fixed[i] and fixed[o]:
				continue
			var d := at[o] - at[i]
			var far := d.length()
			var w0 := weight[i]
			var w1 := weight[o]
			if fixed[i]:
				w1 = 0.0
				w0 = 1.0
			elif fixed[o]:
				w0 = 0.0
				w1 = 1.0
			var over := far - c.length[j]
			if c.spring[j]:
				over *= c.springy[j] * t
			if far > 0:
				d /= far
			if w0 == 0.0 and w1 == 0.0:
				at[i] += d * (0.5 * over)
				at[o] -= d * (0.5 * over)
			else:
				var k := over / (w0 + w1)
				at[i] += d * (w1 * k)
				at[o] -= d * (w0 * k)
	_turn_bones(c, t, false)
	c.hit.fill(0)
	var touched := false
	if c.bodies:
		for i in n:
			for j in range(first[i], first[i + 1]):
				if c.marks[j] & 1:
					touched = _out_of_bodies(c, i, j) or touched
	for i in n:
		if fixed[i]:
			continue
		if c.bits[i] & 8 and _walls.has(c.wall[i]):
			var wall: Array = _walls[c.wall[i]]
			var out: Variant = _before_wall(wall, _w[c.wall[i]], at[i], c.radius[i])
			if out != null:
				at[i] = out
				lost[i] += wall[1] if wall[1] != null else 0.0
				touched = true
				c.hit[c.strand[i]] = 1
		if c.bits[i] & 16 and floor_at.is_valid():     # Floor_StopsHair
			var ground: float = floor_at.call(Vector3(at[i].x, at[i].y + c.radius[i] - 50, at[i].z))
			if ground < at[i].y + c.radius[i]:
				at[i].y = ground - c.radius[i]
				lost[i] += 0.5
				touched = true
				c.hit[c.strand[i]] = 1
	if touched:
		_turn_bones(c, t, true)
	for i in n:                                        # the new speed is the way of this round; what was lost at walls is taken off, above 1 it bounces
		var v := (at[i] - was[i]) / t
		if lost[i] > 0:
			v *= 1.0 - minf(1.9, lost[i])
		speed[i] = v
		last[i] = turn[bone[i]]


## Hair_TurnBones: every bone is turned by the arc from where its child lies to where the child's point has gone; then it is pulled towards its
## normal turn (to_normal a second) and, for hair that follows the motion, towards the motion's turn. t = seconds.
## again: the second time in a round, only for the strands that were pushed, and without the pull back.
## An oddity of the original that is kept: a bone on which a held point further down the list hangs has its matrix made while that point is
## placed, with the turn of the last round. When the bone is then set back to its normal turn the matrix is not made again, so the arc is
## measured from the old direction and put onto the normal turn. 30 figures have such bones (the knight Sergei's hair, for one).
func _turn_bones(c: Chain, t: float, again: bool) -> void:
	var n := c.bone.size()
	var turn := _m.turn
	var place := _m.place
	var bone := c.bone
	var at := c.at
	var bits := c.bits
	var first := c.first
	var normal := c.normal
	for i in n:
		var a := bone[i]
		for j in range(first[i], first[i + 1]):
			if not c.turns[j]:
				continue
			var o := c.to[j]
			if again and not c.hit[c.strand[i]] and not c.hit[c.strand[o]]:
				continue
			var here: Transform3D
			var known := false                         # it was asked for before the bone was turned back
			if not again and bits[i] & 32:
				if c.early[i] and j == first[i]:
					here = _w_of(a)
					known = true
				turn[a] = normal[i]
			if not known:
				here = _w_of(a)
			var lies := place[bone[o]]                         # where the child's bone lies under this one
			var wanted := here.affine_inverse() * at[o]
			var u := lies.normalized()
			var v := wanted.normalized()
			var cosine := u.dot(v)
			if cosine < SAME:                          # the arc between them is put onto its turn
				var half := sqrt(2 + 2 * cosine)
				if half > 0:
					var axis := v.cross(u) / half
					turn[a] = (Quaternion(axis.x, axis.y, axis.z, half * 0.5) * turn[a]).normalized()
			if again:
				continue
			if bits[i] & 4:
				turn[a] = turn[a].slerp(normal[i], minf(c.to_normal[i] * t, 1.0))
			var strict := c.stiff * c.to_motion[i]
			if c.stiff > 1e-6 and strict > 1e-6:
				turn[a] = turn[a].slerp(c.goal[i], minf(strict * t, 1.0))
	for i in n:                                        # points no other bone places: their bone goes there
		if not c.placed[i] and not c.fixed[i]:
			var a := bone[i]
			place[a] = _w_of(_m.parent[a]).affine_inverse() * at[i] if _m.parent[a] >= 0 else at[i]
	if not again:
		c.lost.fill(0.0)
	_all_at(c, false)                                  # the points take the places the bones really have


## A piece (from point i, number j) against every capsule of its hair, in the room (HairCapsule_HitsPiece): pushed out by how deep it is in,
## and both ends lose speed. true = it was pushed. Pieces with a size of their own are tested the same way; the original tests those in the
## space of their bone.
func _out_of_bodies(c: Chain, i: int, j: int) -> bool:
	var o := c.to[j]
	var pushed := false
	var moved := Vector3.ZERO
	if c.marks[j] & 4:
		moved = _w_of(c.bone[i]).basis * c.shift[j]
	for node: int in c.bodies:
		var body: Array = _bodies.get(node, [])
		if not body or body[0] != 1:
			continue
		if c.marks[j] & 8:
			pushed = _out_of_body_by_axes(c, i, j, node) or pushed
			continue
		var from := c.at[i] + moved
		var way := c.at[o] - c.at[i]
		var left := 0.0
		if c.marks[j] & 2:
			left = c.cut[j].x + c.cut[j].y
			from += way * c.cut[j].x
			way -= way * left
		var w := _w[node]
		var near := _nearest(w.origin, w.basis * Vector3(0, -body[2], 0), from, way)
		var reach: float = body[1] + c.thick[j]
		if near.x > reach * reach:
			continue
		var where := c.cut[j].x + near.z * (1.0 - left) if c.marks[j] & 2 else near.z
		var out := (from + way * near.z) - (w.origin + w.basis * Vector3(0, -body[2], 0) * near.y)
		_push_out(c, i, o, out.normalized(), where, reach - sqrt(near.x))
		c.lost[i] += 0.5 * body[3]
		c.lost[o] += 0.5 * body[3]
		c.hit[c.strand[i]] = 1
		c.hit[c.strand[o]] = 1
		pushed = true
	return pushed


## A piece with a size of its own along each axis of its bone against one body: looked at in the space of that bone, where the start of the body comes nearer or goes further off by those
## sizes (HairCapsule_HitsPieceScaled, Hair_Update). true = it was in it and has been pushed out. A slip of the original, copied: with a share cut off at the start the place of the hit counts too little.
func _out_of_body_by_axes(c: Chain, i: int, j: int, node: int) -> bool:
	var o := c.to[j]
	var body: Array = _bodies[node]
	var bone := _w_of(c.bone[i])
	var into := bone.affine_inverse()
	var from := Vector3.ZERO
	var way := into * c.at[o]
	var left := 1.0
	if c.marks[j] & 2:
		left = 1.0 - (c.cut[j].x + c.cut[j].y)
		from = way * c.cut[j].x
		way *= left
	var w := into * _w[node]
	var reach: float = body[1] + c.thick[j]
	var start := w.origin
	for k in 3:
		start[k] *= reach / (c.sizes[j][k] * c.thick[j] + body[1])
	var along := w.basis * Vector3(0, -body[2], 0)
	var near := _nearest(start, along, from, way)
	if near.x > reach * reach:
		return false
	var where := c.cut[j].x + near.z * (1.0 - left) if c.marks[j] & 2 else near.z
	var out := (from + way * near.z) - (start + along * near.y)
	_push_out(c, i, o, bone.basis * out.normalized(), where, reach - sqrt(near.x))
	c.lost[i] += 0.5 * body[3]
	c.lost[o] += 0.5 * body[3]
	c.hit[c.strand[i]] = 1
	c.hit[c.strand[o]] = 1
	return true


## HairLink_PushOut: moves the two ends of a piece out of a body. way: 1 long, out of the body; deep: cm; where: 0 = hit at this point, 1 = at the other end.
func _push_out(c: Chain, i: int, o: int, way: Vector3, where: float, deep: float) -> void:
	if c.fixed[i] and c.fixed[o]:
		return
	var by := way * (deep * 0.5)
	if not c.fixed[i] and not c.fixed[o]:              # like a lever
		c.at[i] += by * (1.0 - where)
		c.at[o] += by * where
	elif c.fixed[i]:
		c.at[o] += by * 100.0 if where < 0.01 else by / where
	else:                                              # the original divides by "where" here too, where the lever is 1 - where
		c.at[i] += by * 100.0 if where > 0.99 else by / where


## Where a wall puts a point with radius r (cm), or null if it leaves it alone. w: where the wall's node is in the room.
## HairPlane_Push, HairBox_Push, HairRect_Push.
static func _before_wall(wall: Array, w: Transform3D, p: Vector3, r: float) -> Variant:
	match int(wall[0]):
		2:                                             # a box it is kept in
			var s := w.affine_inverse() * p
			var out := s
			var moved := false
			for k in 3:
				var half: float = wall[2 + k]
				if s[k] - r < -half:
					out[k] = -half + r
					moved = true
				elif not s[k] + r <= half:
					out[k] = half - r
					moved = true
			return w * out if moved else null
		1, 3:                                          # a plane, endless or only as far as a rectangle
			var normal := (w.basis * Vector3(0, -1, 0))
			var far := (p - w.origin).dot(normal) - r
			if far > 0:
				return null
			if int(wall[0]) == 3:
				var s := w.affine_inverse() * p
				if s.x - r < -wall[2] or not s.x + r <= wall[2] or s.z - r < -wall[3] or not s.z + r <= wall[3]:
					return null
			return p - normal * far
	return null


## Two pieces of a line, each a start and a way: (squared distance, share on the first, share on the second) of their nearest places.
static func _nearest(p: Vector3, d: Vector3, q: Vector3, e: Vector3) -> Vector3:
	var r := p - q
	var a := d.length_squared()
	var f := e.length_squared()
	var c := d.dot(r)
	var g := e.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-9 and f <= 1e-9:
		return Vector3(r.length_squared(), 0, 0)
	if a <= 1e-9:
		t = clampf(g / f, 0, 1)
	elif f <= 1e-9:
		s = clampf(-c / a, 0, 1)
	else:
		var b := d.dot(e)
		var det := a * f - b * b
		if det >= 1e-5:
			s = clampf((b * g - c * f) / det, 0, 1)
		t = (b * s + g) / f
		if t < 0:
			t = 0.0
			s = clampf(-c / a, 0, 1)
		elif t > 1:
			t = 1.0
			s = clampf((b - c) / a, 0, 1)
	return Vector3(((p + d * s) - (q + e * t)).length_squared(), s, t)
