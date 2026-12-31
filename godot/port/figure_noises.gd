class_name PortFigureNoises
extends RefCounted
## What is heard of the figures of a fight, and how they shake the picture: arrows that leave the bow, balls that burst, the hum of a light, falling stones.
## Two scripts order it: the figure's own, by what happens to it, and the one beside its movement, by the time of that. Both are read by tools/export_figure_orders.py
## into orders/figure_orders.json (commands 75, 76, 57, 58, 4a). missiles.gd and shown.gd tell what happens.

const NOISE := 0x75
const HUSH := 0x76
const SHAKES := 0x57
const STEADY := 0x58
const ROOM_SHAKES := 0x4a
const NUMBER := 2000               # a figure is this much less here than as the game counts actors
const FILE := "orders/figure_orders.json"

## One figure that is there.
class Heard:
	var who := 0                   # as an actor: its number, and which copy in the upper half
	var story := 0                 # number of its own script, for noises that belong to that
	var phases: Dictionary         # phase of that script -> rows [pictures since it began, command, bits, words]
	var phase := ""                # the one that runs, "" = none
	var time := 0                  # pictures since it began
	var landed := 0                # hits so far that were answered
	var minds := true              # its script asks whether it has struck somebody; one that does not goes on after a hit as if nothing had been
	var over := false              # its way is over
	var moves: Dictionary          # movement -> rows [time in it, command, bits, words]; time -1: when it is left
	var now := 0                   # its movement, 0 = none
	var at := 0.0                  # and the time in it, below 0 = nothing of it was done yet

var sound: PortSound               # null in checks of the rules: nothing is heard
var shakes: PortFightOrders        # takes the shaking; null likewise
var done := {}                     # command -> how often, for checks
var _own := {}                     # figure -> number of its script -> phases
var _moves := {}                   # file -> movement -> rows
var _all := {}                     # missile or shown figure -> Heard


## Reads what figures order.
static func open(folder: String) -> PortFigureNoises:
	var n := PortFigureNoises.new()
	var path := folder.path_join(FILE)
	if FileAccess.file_exists(path):
		var d: Dictionary = PortKnown.json(path)
		n._own = d["own"]
		n._moves = d["moves"]
	return n


## A figure is there from now on. one: whatever stands for it, with its place `at`; figure: as the data counts; script: its own one, 0 = none; copy: which of several equal ones;
## minds: its script asks for hits (command 02, question 13 hex; "hit" of battle/missiles.json).
func begin(one: Object, figure: int, file: String, script: int, copy: int, minds := true) -> void:
	var h := Heard.new()
	var number := figure if figure > 4000 else figure + NUMBER
	h.who = number | copy << 16
	h.story = script
	h.minds = minds
	h.phases = _own.get(str(number), {}).get(str(script), {})
	h.moves = _moves.get(file.get_slice("_", 0), {})
	if not h.phases and not h.moves:
		return
	_all[one] = h
	h.phase = "start"


## One picture of its own script. landed: hits so far; over: its way has ended.
func step(one: Object, landed: int, over: bool) -> void:
	var h: Heard = _all.get(one)
	if not h or not h.phases:
		return
	_due(one, h)
	if h.minds and landed > h.landed:
		h.landed += 1
		_enter(one, h, "hit%d" % h.landed)
	elif over and not h.over:
		h.over = true
		if not h.landed:
			_enter(one, h, "end")


## The next phase of its script begins; what the last one still had to do is not done any more.
func _enter(one: Object, h: Heard, phase: String) -> void:
	h.phase = phase
	h.time = 0
	_due(one, h)


## Does what the phase says for this picture.
func _due(one: Object, h: Heard) -> void:
	for r: Array in h.phases.get(h.phase, []):
		if int(r[0]) == h.time:
			_do(one, h, r, PortNoiseOrders.OF_FIGURE, h.story)
	h.time += 1


## Its own script still has something to do later in this phase. Until then the figure is there: the script takes it away only behind its last wait (Cmd21), as 4136 does,
## which lets room and camera swing without an end, waits ten pictures and ends both itself. One that asks for hits has no such wait: it turns to the hit at once.
func owes(one: Object) -> bool:
	var h: Heard = _all.get(one)
	return h != null and not h.minds and h.phases.get(h.phase, []).any(func(r: Array) -> bool: return int(r[0]) >= h.time)


## Its movement and the time in it after this picture. What stands behind a time is done when that is reached.
func moved(one: Object, number: int, time: float) -> void:
	var h: Heard = _all.get(one)
	if not h or not h.moves:
		return
	if number != h.now or time < h.at:
		_left(one, h)
		h.now = number
		h.at = -1.0
	for r: Array in h.moves.get(str(number), []):
		if r[0] >= 0 and r[0] <= time and r[0] > h.at:
			_do(one, h, r, PortNoiseOrders.BESIDE, number)
	h.at = time


## Its movement is left: what stands behind the label of the end.
func _left(one: Object, h: Heard) -> void:
	for r: Array in h.moves.get(str(h.now), []):
		if r[0] < 0:
			_do(one, h, r, PortNoiseOrders.BESIDE, h.now)


## The figure goes away.
func gone(one: Object) -> void:
	var h: Heard = _all.get(one)
	if h:
		_left(one, h)
		_all.erase(one)


## Carries out one row.
func _do(one: Object, h: Heard, r: Array, kind: int, number: int) -> void:
	var a := PackedInt64Array(r[3])
	done[int(r[1])] = done.get(int(r[1]), 0) + 1
	match int(r[1]):
		NOISE:
			if sound:
				var here: WeakRef = weakref(one)
				var last: Array[Vector3] = [one.get("at")]                             # it may be gone before its noise is
				PortNoiseOrders.begin(sound, int(r[2]), a, h.who, kind, number, func() -> Vector3:
					var o: Object = here.get_ref()
					if o:
						last[0] = o.get("at")
					return last[0])
		HUSH:
			if sound:
				PortNoiseOrders.end(sound, int(r[2]), a, h.who, kind, number)
		SHAKES:
			if shakes:
				shakes.shake(int(r[2]), a)
		STEADY:
			if shakes:
				shakes.steady(int(r[2]))
		ROOM_SHAKES:
			if shakes:
				shakes.shake_room(a)
