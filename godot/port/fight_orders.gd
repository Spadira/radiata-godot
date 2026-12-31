class_name PortFightOrders
extends RefCounted
## What the scripts beside the movements of fighters order besides blows and figures: the face (34), the end of noises (76) and shaking of the picture (57, 58).
## A script goes by the time of its movement: what stands behind a label is done when the time reaches it. What stands behind the label of the end is done when the movement is left,
## whether it was over, broken off, or is begun anew (Player_NextEvent, Player_Rewind, Player_Next). The noises that begin are read by fight_show.gd.

const FACE := 0x34
const HUSH := 0x76
const SHAKES := 0x57
const STEADY := 0x58
const READS := [FACE, HUSH, SHAKES, STEADY]  # commands that are carried out here
const LABEL := 0xf0                # command of a label
const AT := 3                      # kind of a label with a time
const LEFT := 7                    # and of the one for the end
const NEVER := 1 << 20             # more rows than any label has
const PICTURE := 2.0               # rounds of 1/60 s in one picture of a fight

## The script beside one movement.
class Beside:
	var times: Array[float] = []   # of the labels, rising; what comes before the first label belongs to it
	var rows: Array = []           # for each of them [[command, its byte of bits, words] ..]
	var only_then: Array[int] = [] # so many of the first rows of each label are done only when its time is hit: they stand between its two marks
	var last: Array = []           # rows for the end

## Where a fighter's movement stood in the round before.
class Seen:
	var begun := -1                # which of his movements it was, counted (PortMoves.begun)
	var number := 0                # of that movement
	var time := 0.0                # rounds
	var put := 0                   # how often its time had been set (PortMoves.put)
	var orders: Beside             # beside it, null = none

var quake := PortShot.new()        # only its swings are used: they are added to the camera of the fight
var done := {}                     # command -> how often, for checks
var _sound: PortSound              # plays and ends noises
var _words := {}                   # fighter -> movement -> words of its script, as they lie in the file
var _read := {}                    # fighter -> movement -> Beside, read when he makes that movement for the first time
var _seen := {}                    # fighter -> Seen


## For one fight.
static func open(sound: PortSound) -> PortFightOrders:
	var o := PortFightOrders.new()
	o._sound = sound
	return o


## A fighter has the movements of another weapon or other clothes now, or has just come: what was known of him goes.
func forget(f: PortFight.Fighter) -> void:
	_words[f] = {}
	_read[f] = {}


## The words of the script beside movement `number` of a fighter.
func take(f: PortFight.Fighter, number: int, words: Array) -> void:
	_words[f][number] = words


## A script in the form it is carried out: rows under the time of their label.
static func read(w: Array) -> Beside:
	var s := Beside.new()
	var to: Array = []
	s.times.append(-INF)
	s.rows.append(to)
	s.only_then.append(0)
	var end: int = w[2] if w[2] > 0 and w[2] < w.size() else w.size()
	var i := 3
	while i < end:
		var word := int(w[i])
		var op := word & 255
		if op >= LABEL:
			var kind := word >> 28 & 7
			if op == LABEL and kind == LEFT:
				to = s.last
			elif op == LABEL and kind == AT:
				var t := float((word >> 8 & 0xfffff) - ((word >> 8 & 0x80000) << 1))
				if s.times[-1] == -INF and not to:
					s.times[-1] = t
				elif t != s.times[-1]:                       # every label stands there twice
					s.times.append(t)
					to = []
					s.rows.append(to)
					s.only_then.append(0)
				else:                                        # without the top bit the script stops at the second one
					s.only_then[-1] = to.size() if word >> 31 & 1 else NEVER
			i += 1
			continue
		var many := word >> 8 & 255
		if op in READS:
			to.append([op, word >> 16 & 255, PackedInt64Array(w.slice(i + 1, i + 1 + many))])
		i += 1 + many
	return s


## The script beside the movement he makes, null = none.
func _script_of(f: PortFight.Fighter, number: int) -> Beside:
	var known: Dictionary = _read[f]
	if not known.has(number):
		known[number] = read(_words[f][number]) if _words[f].has(number) else null
	return known[number]


## Does what is due since the round before. While the picture belongs to a volty film only what a left movement ends is done (only_ends): his time stands then.
func step(f: PortFight.Fighter, only_ends := false) -> void:
	var m := f.actor.moves
	var was: Seen = _seen.get(f)
	if not was:
		was = Seen.new()
		_seen[f] = was
	if m.begun != was.begun or not f.actor.shown:
		if was.orders:
			_do_all(f, was.orders.last, was.number)
			was.orders = null
		if only_ends or not f.actor.shown:
			was.begun = -1
			return
		was.begun = m.begun
		was.number = m.now
		was.put = m.put[0]
		was.orders = _script_of(f, m.now)
		var gone := m.time - m.began_at                      # since it began; somebody else may have put it further on at once
		was.time = m.began_at if gone >= 0 and gone <= PICTURE * m.speed else m.time
		if was.orders:
			_rewind(f, was)
			_between(f, was, was.time, m.time)
	elif only_ends:
		return
	elif m.put[0] != was.put:                                # a script has set the time: only the label that counts there is done, whatever was left out or comes once more (Player_Rewind)
		was.put = m.put[0]
		if was.orders and m.put[1] != was.time:              # who is held at one time does it once
			was.time = m.put[1]
			_rewind(f, was)
		if was.orders:
			_between(f, was, was.time, m.time)
	elif was.orders:
		if m.time < was.time:                                # it goes round once more: first what was left of the last time
			_between(f, was, was.time, INF)
			was.time = 0.0
			_rewind(f, was)
		_between(f, was, was.time, m.time)
	was.time = m.time


## A movement that begins, or begins once more: of all labels up to its time only the last one counts, the ones before are passed over (Player_Rewind).
## Past its time only what stands behind its second mark is done: a face that lasts, but no noise of that very moment.
func _rewind(f: PortFight.Fighter, s: Seen) -> void:
	for i in range(s.orders.times.size() - 1, -1, -1):
		if s.orders.times[i] <= s.time:
			var rows: Array = s.orders.rows[i]
			_do_all(f, rows if s.orders.times[i] == s.time else rows.slice(mini(s.orders.only_then[i], rows.size())), s.number)
			return


## All labels behind time a, up to and with b.
func _between(f: PortFight.Fighter, s: Seen, a: float, b: float) -> void:
	for i in s.orders.times.size():
		if s.orders.times[i] > a and s.orders.times[i] <= b:
			_do_all(f, s.orders.rows[i], s.number)


## Carries out rows of the script beside movement `number`.
func _do_all(f: PortFight.Fighter, rows: Array, number: int) -> void:
	for r: Array in rows:
		var a: PackedInt64Array = r[2]
		done[r[0]] = done.get(r[0], 0) + 1
		match r[0]:
			FACE:
				if f.actor.face:
					f.actor.face.order(a)
			HUSH:
				PortNoiseOrders.end(_sound, r[1], a, f.id | f.copy << 16, PortNoiseOrders.BESIDE, number % PortMoves.SET)
			SHAKES:
				shake(r[1], a)
			STEADY:
				steady(r[1])


## Command 57: bit 0 the camera swings, bit 1 what it looks at. Cmd57_CameraShake.
func shake(bits: int, a: PackedInt64Array) -> void:
	for i in 2:
		if bits >> i & 1 and a.size() > 7:
			quake.shake(i, a)


## Command 58 ends that. Cmd58_CameraShakeEnd.
func steady(bits: int) -> void:
	for i in 2:
		if bits >> i & 1:
			quake.still(i)


## Command 4a: the whole room swings; a first word of 0 ends it. The length comes before the bits here. Cmd4a_RoomShake.
## The room has one swing only: a new one takes the place of the old.
func shake_room(a: PackedInt64Array) -> void:
	quake.still(PortShot.ROOM_SWINGS)
	if a and a[0] and a.size() > 7:
		quake.shake(PortShot.ROOM_SWINGS, PackedInt64Array([a[1], a[0], a[2], a[3], a[4], a[5], a[6], a[7]]))


## One round of the swings. The original takes a step of two rounds for each picture of a fight, and that shows: a swing of a quarter turn a round comes to rest in every picture,
## so the hardest shakes of its scripts (the falling stone 4025, the bolt 4042) cannot be seen in a fight.
func swing() -> void:
	if PortFight.picture():
		quake.swing(PICTURE)
