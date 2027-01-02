class_name PortClouds
extends RefCounted
## The answers of a talk as the leader's thoughts: a cloud for each, the chosen one full and in front, the others half to be seen through, their letters trembling,
## and small bubbles that rise from the leader's portrait to the chosen cloud (MessageMarks_MakeBoxes, _Choose, _StepHands, Message_MakeChoices, Message_ChoiceColour).
## Two to four answers. The clouds stand on the side of his portrait, at the left when there is none; where he himself is in the picture does not count.
## Questions of window 9 have paper and pen instead (speech.gd).

const FEWEST := 2
const MOST := 4
const CLOUD := 3                   # moving pictures of the sheet of speech (tools/export_speech_mark.py): a cloud
const BUBBLE := 4                  # and a bubble that rises to it
const SIZE := Vector2(0x100, 0x8b)       # the letters stand in the middle of this, from the upper left corner of a cloud on
const PLACES := {                  # number of answers -> upper left corner of each cloud, from the middle of the picture (table 3510dc, MessageMarks_Place)
	2: [Vector2(-119, -154), Vector2(-90, -44)],
	3: [Vector2(-146, -199), Vector2(-84, -102), Vector2(-68, 6)],
	4: [Vector2(-167, -230), Vector2(-82, -144), Vector2(-96, -44), Vector2(-49, 62)],
}
const FROM := {                    # where the bubbles begin on their way to each of them
	2: [Vector2(-160, -30), Vector2(-160, -30)],
	3: [Vector2(-143, -66), Vector2(-120, -23), Vector2(-94, 33)],
	4: [Vector2(-160, -30), Vector2(-160, -30), Vector2(-160, -30), Vector2(-160, -30)],
}
const TO := {                      # and where they arrive
	2: [Vector2(-99, -84), Vector2(-70, 26)],
	3: [Vector2(-102, -82), Vector2(-74, -22), Vector2(-50, 50)],
	4: [Vector2(-147, -160), Vector2(-62, -74), Vector2(-76, 26), Vector2(-29, 132)],
}
const FRONT := 0x37                # order of the cloud in front; each one behind it 2 more, its letters lie between
const BUBBLES := 0x40              # order of the bubbles, behind all clouds
const LATER := 20                  # rounds each cloud is further on in its movement than the one before, so that they do not breathe together
const BUBBLE_LATER := 10           # the same for the second bubble
const WAY := 1.5                   # percent of its way a bubble goes in a round
const INK := [0x40303030, 0x80102030]      # colour of the letters: of an answer that is not chosen, of the chosen one
const SEEN := [0x40 / 128.0, 1.0]  # opacity of the clouds, the same
const SCALE := Vector2(0.7, 1.4)   # of the letters, as those of speech
const LINE := 44.0                 # height of a line of letters
const UP := 20.0                   # so much closer lie the lines of one answer (text command 4.1 behind each new line)
const HIGHER := 4.0                # so much above the middle they stand (Message_SetStyle 002eb620 begins narrow letters at 0, -4)
const TREMBLES := [10, 19]         # rounds between two movements of the letters of an answer: from, to
const STEP := [-300, 299]          # how far they may go at once, in hundredths of a dot; only whole dots count, so mostly 2 and hardly ever 3
const FAR := 5                     # so far from their place they do not come

var chosen := 0                    # 1 the first
var _flat: PortFlat                # the sheet of speech
var _clouds: Array[PortFlat.Thing] = []
var _letters: Array[PortFlat.Piece] = []
var _at: Array[Vector2] = []       # where the letters of each answer belong
var _off: Array[Vector2i] = []     # and how far they are from it
var _order: Array[int] = []        # of each cloud: 0 in front
var _bubbles: Array[PortFlat.Thing] = []
var _share: Array[float] = []      # percent of its way each bubble has gone
var _right := false                # they come from the right side
var _waits: Array[int] = []        # rounds until the letters of each answer move again


## flat: the pack "speech"; it draws them.
func _init(flat: PortFlat) -> void:
	_flat = flat


## Can these answers stand in clouds? The pictures have to be there, and a text wider than a cloud would land far outside in the original (Message_MakeChoices); none of the disc is.
func can(answers: PackedStringArray) -> bool:
	if answers.size() < FEWEST or answers.size() > MOST:
		return false
	# show wraps the cloud time and uses the first piece of both animations.
	var cloud := _flat.move(CLOUD)
	if cloud[0] <= 0 or cloud[2] < 1 or _flat.move(BUBBLE)[2] < 1:
		return false
	return Array(answers).all(func(a: String) -> bool: return _wide(a) <= SIZE.x)


## Shows them, the first one chosen. answers: a new line inside one is a new line of it; right: the leader's portrait stands at the right (MessageMarks_MakeBoxes).
func show(answers: PackedStringArray, right: bool) -> void:
	close()
	_right = right
	var n := answers.size()
	for i in n:
		var t := _flat.make(CLOUD)
		t.begin(CLOUD)
		var run: PortFlat.Run = t.runs[0]
		run.time = LATER * i
		run.time = fmod(run.time, run.move[0])
		t._keys(run)
		t.part(1).show()                                 # its movement leaves that to the game
		t.place = _place(PLACES[n][i], SIZE.x)
		var p := PortFlat.Piece.new()
		p.text = answers[i]
		p.size = Vector2(32, 32)
		p.scale = SCALE
		p.shadow = Vector2.ZERO                          # none, unlike what is said (the same function sets its colour to 0)
		p.gap = LINE - UP
		var rows := answers[i].count("\n") + 1
		p.at = Vector2(floorf((SIZE.x - _wide(answers[i])) / 2), floorf((SIZE.y - (LINE * rows - UP * (rows - 1))) / 2) - HIGHER)
		t.pieces.append(p)
		_clouds.append(t)
		_letters.append(p)
		_at.append(p.at)
		_off.append(Vector2i.ZERO)
		_waits.append(1)
		_order.append(i)
	for k in 2:
		var t := _flat.make(BUBBLE)
		t.begin(BUBBLE)
		(t.runs[0] as PortFlat.Run).time = BUBBLE_LATER * k
		t._keys(t.runs[0])
		t.part(1).show()
		t.part(1).order = BUBBLES + k
		_bubbles.append(t)
		_share.append(50.0 * (1 - k))
	choose(1)
	_rise()


## The width of an answer, that of its longest line.
func _wide(answer: String) -> float:
	var most := 0.0
	for r in answer.split("\n"):
		most = maxf(most, _flat.wide(r, SCALE.x))
	return most


## A place from the tables, or the one opposite. wide: how far the thing reaches to the right of its place (MessageMarks_Place).
func _place(p: Vector2, wide := 0.0) -> Vector2:
	return Vector2(-wide - p.x, p.y) if _right else p


## Are they there?
func up() -> bool:
	return not _clouds.is_empty()


## Answer n is the chosen one, 1 the first: it comes to the front, those that were before it go one back (MessageMarks_Choose, Message_ChoiceColour).
func choose(n: int) -> void:
	if n == chosen or n < 1 or n > _clouds.size():
		return
	chosen = n
	var was := _order[n - 1]
	for i in _clouds.size():
		if _order[i] < was:
			_order[i] += 1
	_order[n - 1] = 0
	for i in _clouds.size():
		var is_it := int(i == n - 1)
		_clouds[i].part(1).order = FRONT + 2 * _order[i]
		_clouds[i].part(1).colour(Color(1, 1, 1, SEEN[is_it]))
		_letters[i].order = FRONT + 2 * _order[i] - 1
		_letters[i].colour(PortFlat.Thing.tone(INK[is_it]))
	_flat.queue_redraw()


## One round: the letters tremble, the bubbles rise. The clouds themselves are moved by the sheet.
func step() -> void:
	if not up():
		return
	for i in _letters.size():
		_waits[i] -= 1
		if _waits[i] <= 0:
			_waits[i] = randi_range(TREMBLES[0], TREMBLES[1])
			var by := Vector2i(randi_range(STEP[0], STEP[1]) / 100, randi_range(STEP[0], STEP[1]) / 100)
			_off[i] = Vector2i((_off[i].x + by.x) % FAR, (_off[i].y + by.y) % FAR)
			_letters[i].at = _at[i] + Vector2(_off[i])
	_rise()


## Both bubbles go on towards the chosen cloud, growing and becoming clearer; when the first is there the second takes its place and a new one begins (MessageMarks_StepHands).
func _rise() -> void:
	var n := _clouds.size()
	var there := false
	for k in 2:
		var share := _share[k] / 100
		var t := _bubbles[k]
		t.place = _place((FROM[n][chosen - 1] as Vector2).lerp(TO[n][chosen - 1], share)).round()
		t.part(1).scale = Vector2.ONE * (0.5 + 0.8 * share)
		t.part(1).colour(Color(1, 1, 1, share))
		_share[k] += WAY
		there = there or _share[k] >= 100
	if there:
		_share[0] = _share[1]
		_share[1] = 0
		for t in _bubbles:
			t.part(1).was = []                           # a leap: nothing is drawn between


## Which answer lies at this point of the picture, 1 the first, 0 = none; where clouds overlap the one in front. For the mouse, which the original does not have.
func under(point: Vector2) -> int:
	var p := _flat.from_middle(point)
	var best := 0
	for i in _clouds.size():
		var inside := (p - _clouds[i].place - Vector2(128, 64)) / Vector2(118, 54)      # a cloud is about an oval in its picture of 256 x 128
		if inside.length() < 1 and (not best or _order[i] < _order[best - 1]):
			best = i + 1
	return best


## They go at once.
func close() -> void:
	for t in _clouds + _bubbles:
		_flat.things.erase(t)
	for a: Array in [_clouds, _letters, _at, _off, _order, _bubbles, _share, _waits]:
		a.clear()
	chosen = 0
	_flat.queue_redraw()
