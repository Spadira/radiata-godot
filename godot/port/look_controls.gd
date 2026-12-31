class_name PortLookControls
extends PortLookLines
## The page of the buttons: the sheet of the settings, with the small signs of L1 and R1 beside its caption.

const SIGNS := [[0x204, 0x208], [0x206, 0x20a]]      # L1 and R1: built, swings (PageCursor_Build)
const LINE_OF := 3                 # part of the sheet with the caption
const BESIDE := [312.0, 352.0]     # columns from the caption to them

var _turn: Array[Thing] = []       # the two signs


## The signs come when the sheet has come in, as in the book of friends (FriendBook_Step), and go along with it.
func step() -> void:
	super()
	if not _turn and not _rows.runs.has(0):
		for of: Array in SIGNS:
			_turn.append(put(of[0], of[1]))
	for i in _turn.size():
		_turn[i].side = _rows.side
		_turn[i].at = _rows.at + _rows.part(LINE_OF).at + Vector2(BESIDE[i], 0)
