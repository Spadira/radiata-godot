class_name PortLookReels
extends PortLook
## The four reels and the plate for a win (Reels_Build, Reels_ShowSign, ReelsWin_Build).

const REELS := [0xbe, 0xc0, 0xc2]  # built, comes, goes
const PLATE := [0xcc, 0xce, 0xd0]
const STOPS := [0xc4, 0xc6, 0xc8, 0xca]      # movement of each reel that comes to stand
const FIRST := 3                   # part with the sign of the first reel
const SIGNS := [Vector2(0, 210), Vector2(31, 210), Vector2(62, 210), Vector2(93, 210)]      # where each sign lies on the sheet

var _reels: Thing                  # the four of them
var _plate: Thing                  # after a win
var _ends := false                 # it is over: when nothing moves any more it goes
var _goes := false                 # it is going


## Its pictures lie in the pack of the windows.
func _own() -> String:
	return "screens"


## They come in.
func _build() -> void:
	_reels = put(REELS[0], REELS[1])


## A reel stands and shows this sign, 0 to 3.
func stop(reel: int, sign_: int) -> void:
	_reels.part(FIRST + reel).cut = SIGNS[sign_]
	play(_reels, STOPS[reel])
	queue_redraw()


## The game is over. After a win a plate comes first.
func finish(won: bool) -> void:
	if won:
		_plate = put(PLATE[0], PLATE[1])
	_ends = true


## Does something move, so that a press does not count?
func busy() -> bool:
	return things.any(func(t: Thing) -> bool: return not t.runs.is_empty())


## Has it gone from the picture?
func gone() -> bool:
	return _goes and not things.has(_reels)


## One round; begins the going as soon as the plate has been seen.
func step() -> void:
	super()
	if _ends and not _goes and not busy():
		_goes = true
		away(_plate, PLATE[2])
		away(_reels, REELS[2])
