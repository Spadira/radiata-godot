class_name PortPose
extends RefCounted
## What the script beside a pose after a fight orders: most repeat their last stretch without end, some leave one out, and some change the face (commands 24 and 34 of the game,
## Fight_AfterScene plays the pose). battle/beside_fights.json of tools/export_beside_fights.py.

var _rows: Array                   # [time in 1/60 s, "to", time] or [time, "face", two words], in the order of their times
var _done := -1.0                  # everything up to this time has been done; below 0 = nothing yet


## The rows of pose `number` (won or lost) of a set of movements; without any nothing is done.
static func open(data: String, set_name: String, number: int) -> PortPose:
	var p := PortPose.new()
	p._rows = PortKnown.json(PortKnown.tried(data.path_join("battle/beside_fights.json"))).get("poses", {}).get(set_name, {}).get(str(number), [])
	return p


## Behind a round of him: what has come due. The time is below 0 while he still glides into the pose; what stands at 0 is done at once.
func step(a: PortActor) -> void:
	var now := maxf(a.moves.time, 0)
	for r: Array in _rows:
		if r[0] <= _done or r[0] > now:
			continue
		if r[1] == "to":
			a.moves.go_to(r[2])
			_done = r[2]
			return
		if a.face:
			a.face.order(PackedInt64Array([int(r[2]), int(r[3])]))
	_done = now
