class_name PortLentMove
extends RefCounted
## Fits a movement of one body to another. Only the playtest's additions need it: mages who learned a spell of somebody else, and companions who borrow Jack's blows (played.gd).
## Every movement of the disc is made for one body: it also says how long each bone is, where the face sits on the head and how skirt and hair are laid. On another body the face
## of Felix hung 80 cm before his head, and coats stood open. So only what the donor does is taken: the turns of his bones, his way, and weapons that change hands.
## All else goes on as in the own stance of whoever makes the movement.

const BONES := "Bip01"             # what every body has, by the same names
const HIPS := "Bip01"              # the node all other bones hang on
const FEET := "Bip01 Footsteps"    # stands still under them, nothing is drawn there
const HELD := ["Weapon", "Shield"]
const DISC := "enban"              # what Genius floats on; his own movements hold his body above it
const RIDES := 20.0                # cm: so much higher than the donor stands who rides on something


## The movement `from` for the body whose own stance is `stands`. lender: the stance of the donor, for how tall he is; names: node -> name of the body that gets it.
static func fit(from: PortMoves.Move, stands: PortMoves.Move, lender: PortMoves.Move, names: Dictionary) -> PortMoves.Move:
	for m: PortMoves.Move in [from, stands, lender]:
		m.open()
	var tall := 1.0                                      # as many times as tall as the donor
	if stands.way and lender.way and absf(lender.way_at(0).y) > 1:
		tall = stands.way_at(0).y / lender.way_at(0).y
	var rises := 0.0                                     # heights grow downwards
	for i: int in stands.places:
		if names.get(i, "") == HIPS and lender.places.has(i):
			rises = stands.places[i].place(0).y - lender.places[i].place(0).y * tall
	if absf(rises) < RIDES:
		rises = 0
	var out := PortMoves.Move.new()
	out.length = from.length
	out.places = stands.places.duplicate()
	out.turns = stands.turns.duplicate()
	out.sizes = stands.sizes.duplicate()
	out.hangs = from.hangs
	for i: int in from.places:
		var name: String = names.get(i, "")
		if name == PortMoves.WAY:                        # the way itself stays as long as the attack has it, only the height is his own
			out.way = _times(from.places[i], tall, true)
			out.places[i] = out.way
		elif name == HIPS:
			out.places[i] = _times(from.places[i], tall, false, rises)
		elif _is_held(name) and (from.hangs.has(i) or not from.places[i].still()):
			out.places[i] = from.places[i]
	for i: int in out.places:
		if names.get(i, "") == DISC and rises:
			out.places[i] = _at_first(out.places[i])     # it swings in the time of his stance, so it would leave his feet
	out.turns_way = from.turns_way
	for i: int in from.turns:
		var name: String = names.get(i, "")
		if name.begins_with(BONES) and name != FEET or _is_held(name) and (from.hangs.has(i) or not from.turns[i].still()):
			out.turns[i] = from.turns[i]
	return out


## Something held in a hand.
static func _is_held(name: String) -> bool:
	return HELD.any(func(w: String) -> bool: return name.begins_with(w))


## Stands still where this track begins.
static func _at_first(t: PortTrack) -> PortTrack:
	var out := PortTrack.new()
	out.form = t.form
	out.times = PackedFloat32Array([0])
	var first := t.keys[0].duplicate()
	for n in range(3, first.size()):                     # the slopes behind the place
		first[n] = 0
	out.keys.append(first)
	return out


## The same track with all its numbers times so much, or only the heights; rises: put on top of each height.
static func _times(t: PortTrack, much: float, heights: bool, rises := 0.0) -> PortTrack:
	var out := PortTrack.new()
	out.form = t.form
	out.before = t.before
	out.after = t.after
	out.times = t.times
	for k: PackedFloat32Array in t.keys:
		var one := k.duplicate()
		for n in one.size():
			if not heights or n % 3 == 1:
				one[n] *= much
		one[1] += rises
		out.keys.append(one)
	return out
