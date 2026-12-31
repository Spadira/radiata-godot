class_name PortSway
extends RefCounted
## Somebody led by hand works stick and buttons to get free, and one sees it: his body jerks a few centimetres to the side and back (PadBrain_Shake, PadBrain_UpdateShake).
## The original moves one node of his figure, and what hangs on it follows; what hangs beside it, as the shape for walking, stays.

const FROM := 0.5                  # so much work in one round shows
const TIME := 6.0                  # rounds one swing lasts
const FAR := 4.0                   # cm, times a sine, added in each picture
const BODY := "Bip01"              # the node: the root of the bones

var _left := 0.0                   # rounds the swing goes on
var _side := 0.0                   # cm added since the swing began
var _step := 0.0                   # cm this picture adds, 0 = none
var _new := false                  # that step has not been put on the node yet
var _placed := Vector3.INF         # where the node was put last, cm under its parent: a movement that has set it anew since then has taken the step away


## worked: how much stick and buttons were worked in this round, 1 = a push all the way or a button. One swing at a time.
func work(worked: float) -> void:
	if worked > FROM and _left == 0:
		_left = TIME


## One picture of so many rounds: how far it moves the node (PadBrain_UpdateShake). The last one takes back all that was added.
func picture(rounds: float) -> void:
	_step = 0.0
	if _left == 0:
		return
	_left = maxf(_left - rounds, 0)
	_step = FAR * sin(TAU / TIME * _left) if _left else -_side
	_side = _side + _step if _left else 0.0
	_new = true


## Adds the step to the place of the node under its parent, along the parent's x, and to all that hangs on it as it stands in this round.
## The step is added to where the movement has just put the node. A movement that sets it in every round so shows one step at a time; one that has only one key for it
## sets it only when it begins, and then the steps add up. In a round without a new picture the last step is still there.
func move(a: PortActor) -> void:
	var n := a.moves.numbered(BODY) if _step else -1
	if n < 0 or n >= a._is.size() or not _new and a.moves.place[n] == _placed:
		return
	_new = false
	a.moves.place[n].x += _step
	_placed = a.moves.place[n]
	var up := a.moves.parent[n]
	var off := (a._is[up].basis if up >= 0 else Basis.IDENTITY) * Vector3(_step * 0.01, 0, 0)
	var hit := {}
	for i in a.moves.line:
		if i == n or hit.has(a.moves.parent[i]):
			hit[i] = true
			a._is[i].origin += off
