class_name PortLoosePieces
extends RefCounted
## Parts of a figure that come loose and fall to the ground: the three little men over the head of somebody who is no longer confused.
## FallingPiece_Construct and FallingPiece_Update of the game. They stay parts of their figure and go on with its movement, only their place is their own.

const SIDEWAYS := 4.0              # cm in a round, away from the middle of the figure
const UP := 6.0
const WEIGHT := 1.0                # so much faster downwards in every round
const DRAG := 0.92                 # what is left of the speed sideways after each
const FALLS := ["Dummy01", "Dummy02", "Dummy03"]      # what the pieces hang on

var _mark: PortMark                # the figure
var _ground: PortGround            # they fall onto; null = they fall for ever
var _pieces: Array = []            # [name of the part, place as the game counts, speed, does it lie on the ground]
var _was := Vector3.ZERO           # where the figure was in the round before


## They come loose where they are now. mark: a figure that has already begun its last movement.
static func of(mark: PortMark, ground: PortGround) -> PortLoosePieces:
	var l := PortLoosePieces.new()
	l._mark = mark
	l._ground = ground
	l._was = mark.at
	for n: String in FALLS:
		var ways := mark.part_and_parent(n)
		if not ways:
			continue
		var away := (ways[0] - ways[1]).normalized() * SIDEWAYS
		l._pieces.append([n, ways[0], Vector3(away.x, -UP, away.z), false])
	return l


## One round. Heights count downwards. What has reached the ground belongs to the figure again and moves along with it.
func step() -> void:
	for p: Array in _pieces:
		_mark.puts_before[p[0]] = p[1]
		if p[3]:
			p[1] += _mark.at - _was
		else:
			p[1] += p[2]
			p[2] = Vector3(p[2].x * DRAG, p[2].y + WEIGHT, p[2].z * DRAG)
			if p[2].y > 0 and _ground:
				_ground.under(p[1])
				if _ground._open() and _ground.y <= p[1].y:
					p[1].y = _ground.y
					p[3] = true
		_mark.puts[p[0]] = p[1]
	_was = _mark.at


## How many lie on the ground, and where they all are.
func lying() -> Array:
	return [_pieces.filter(func(p: Array) -> bool: return p[3]).size(), _pieces.map(func(p: Array) -> Vector3: return p[1])]
