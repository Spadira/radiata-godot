class_name PortScripts
extends RefCounted
## The language of the scripts (docs/story-scripts.md and story-commands.md of radiata-decomp): Script_Run, Script_Start, Script_Condition, Wait_GoesOn.
## Here is what concerns the script itself; what it does to people is in people.gd (stage.command).

const LEADER := 0x26ac  # this number means whoever leads

## One script that runs: where it stands, its own variables, and what it waits for.
class Run:
	var kind := 0  # 1 scene, 2 and 4 of a person, 3 room, b shared, c kicked, d talked to, f plan of a day (hexadecimal)
	var number := 0  # within its kind
	var who := 0                   # the actor it belongs to
	var words: PackedInt64Array  # as on the disc, 32 bits each
	var pc := 0                    # 0 = over
	var vars := PackedInt32Array()  # its own ten variables
	var place := Vector3.ZERO  # of its own, variable 1011
	var turn := Vector3.ZERO       # kept beside it (radians): a question about somebody's turn leaves it here
	var part := ""                 # of the room, command 15
	var waits: Array = []          # [kind, which, word, holds it up?]
	var paused := false  # waits until somebody lets it go on
	var cleaned := false           # it has passed its mark of kind 7, by itself or because it was stopped: what stands behind it is not done once more
	var file_gone := false         # of a scene file that another one has taken the place of: this is its last round
	var plan := false              # a plan of somebody's day: what it starts is only noted
	var answer := 0                # of a wait that only asked
	var again := false             # it was asked to start once more while it runs: a cupboard that is kicked shut, variable 44e
	var due := 0                   # beside a movement: the time in it at which the next turn is due (+2fc of the player)
	var waiting := 0               # when this round began: 2 held up, 1 waits run beside it, 0 none

	## Explicit and implicit waits share the same eight slots.
	func add_wait(entry: Array) -> void:
		if waits.size() < 8:
			waits.append(entry)

	## The marks behind the commands, in the order of the file.
	func labels() -> PackedInt64Array:
		var t := int(words[2])
		return words.slice(t + 1, t + 1 + (words[t] & 0xffff)) if t > 0 and t < words.size() else PackedInt64Array()

var state: PortState  # of the game
var stage: PortPeople              # who carries out what a script says about people
var shakes := 0  # rounds the controller still shakes by a script's order; with several calls a round it only ends earlier
var runs: Array[Run] = []  # all that run now
var holder: Run                # who last took the player's hands off the pad, or gave them back (flags 0 and 63)
var _packed := {}                  # number of a script of the room -> [its words as read, the same packed]
const ASKS_ON := 30                # rounds a question for a button counts: a script that waits for one asks again before
var asked_buttons := false         # a scene has just asked whether a button is pressed: it waits for the player (skip.gd)
var _asks_for := 0                 # rounds until that is forgotten
var unknown := {}                  # commands that are not moved over yet -> how often they came


## A word of the file as a number with a sign.
static func signed(x: int) -> int:
	return x - (1 << 32) if x & 0x80000000 else x


## 32 bits as a number with a fraction.
static func real(x: int) -> float:
	var b := PackedByteArray([0, 0, 0, 0])
	b.encode_u32(0, x)
	return b.decode_float(0)


## A script ready to run: three words of head (number, how long, place of the list of labels), then the commands. It is not in the list of those that run yet.
static func open(words: Array, kind: int, number: int, who: int) -> Run:
	var r := Run.new()
	r.kind = kind
	r.number = number
	r.who = who
	r.words = PackedInt64Array(words)
	r.pc = 3
	r.vars.resize(10)
	return r


## Begins a script beside the others. percent: how much of its hour is over; it goes on behind the last mark (label of kind 2) not above that.
func start(kind: int, number: int, who: int, percent := 0.0, from: Run = null, hand := 0) -> Run:
	var words: Array = stage.words_of(kind, number, who)
	if not words:
		return null
	var once := int(words[1]) >> 1 & 3
	for o in runs:
		if o.pc and (once & 1 == 0 or o.kind == kind and o.number == number) and (once & 2 == 0 or o.who == who) and once:
			o.again = true                                  # it is told that somebody wanted it (Script_Start)
			return null
	var r := open([], kind, number, who)
	r.words = _packed_of(words, number) if kind == 3 else PackedInt64Array(words)
	if from:
		if hand & 4:
			r.vars = from.vars.duplicate()
		if hand & 8:
			r.place = from.place
			r.turn = from.turn
		if hand & 2:
			r.part = from.part
	if int(r.words[1]) & 1:                              # its first part at once, also of one that then goes on in the middle
		runs.append(r)
		run(r)
		if r.pc == 0:
			return r
	if percent > 0:
		for l in r.labels():
			var word := int(r.words[l]) if l < r.words.size() else 0
			if word >> 28 & 7 == 2:
				if (word >> 8 & 0xfffff) / 100.0 > percent:
					break
				r.pc = int(l) + 1
	if not runs.has(r):
		runs.append(r)
	return r


## The words of a script of the room as the runs keep them. Scripts of the floor begin anew in every round for everybody who stands on them, so they are turned over once only.
func _packed_of(words: Array, number: int) -> PackedInt64Array:
	var had: Array = _packed.get(number, [])
	if not had or not is_same(had[0], words):
		had = [words, PackedInt64Array(words)]
		_packed[number] = had
	return had[1]


## The first that runs with this kind, number and actor; below 0 = any. null = none.
func running(kind: int, number: int, who := -1, but: Run = null) -> Run:
	for r in runs:
		if r != but and r.pc and (kind < 0 or r.kind == kind) and (number < 0 or r.number == number) and (who < 0 or r.who == who):
			return r
	return null


const ACTOR_VALUES := 0x4b  # Cmd14_Set and Cond_ActorValue share this table.
const CLOSING_MOST := 5000         # turns; the original has no end here, a part that goes round for ever would stop the game


## Ends a script from outside. If it has a part for this case (label of kind 7), that runs to its end inside this call: what it waits for does not count (Script_Stop).
func stop(r: Run) -> void:
	if r.pc == 0:
		return
	for l in r.labels() if not r.cleaned else PackedInt64Array():
		if l < r.words.size() and int(r.words[l]) >> 28 & 7 == 7:
			r.pc = int(l)
			for guard in CLOSING_MOST:
				if r.pc == 0:
					break
				r.waits.clear()
				run(r)
			break
	_over(r)


## What a script would still do if it were ended now, as [command, its bits, its words]: the commands behind its mark of kind 7, up to its end or the first that asks something. Nothing is carried out.
static func closing(r: Run) -> Array:
	var out: Array = []
	if r.pc == 0 or r.cleaned:                           # behind the mark it does them itself, or has done them
		return out
	for l in r.labels():
		if l < r.words.size() and int(r.words[l]) >> 28 & 7 == 7:
			var at := int(l) + 1
			while at < r.words.size():
				var w := int(r.words[at])
				var n := w >> 8 & 255 if w & 255 < 0xf0 else 0
				if w & 255 < 3:                                  # its end, or a jump
					break
				out.append([w & 255, w >> 16 & 255, r.words.slice(at + 1, at + 1 + n)])
				at += 1 + n
			break
	return out


## The end of a script, by command 00, 01 or 05 or from outside. One of a scene takes the message of its own text with it (Cmd00_End).
func _over(r: Run) -> void:
	r.pc = 0
	if r.kind == 1:
		stage.scene_script_over(r.number)


## Another scene file has been ordered: all that run of the old one end with this round, also whoever ordered it; what is started from now on belongs to the new one (Script_RunAll, Script_StopScene).
func file_changes() -> void:
	for r in runs:
		if r.kind == 1:
			r.file_gone = true


## Ends what runs for somebody, but not scenes or scripts of the room.
func stop_all_of(who: int) -> void:
	for r in runs:
		if r.pc and r.who == who and r.kind != 3 and r.kind != 1:      # a scene may have made itself theirs (command 15)
			stop(r)


## One round for all that run, or only for one kind. Those whose actor stands still in a scene wait. A script begun on the way has its first turn in the same round (Script_RunAll, Cmd04_Start).
func step(only := -1) -> void:
	shakes = maxi(shakes - 1, 0)
	if only in [-1, 1]:
		_asks_for = maxi(_asks_for - 1, 0)
		asked_buttons = _asks_for > 0
	var i := 0
	while i < runs.size():
		var r := runs[i]
		i += 1
		if only >= 0 and r.kind != only or r.kind != 1 and r.kind != 3 and stage.stands_still(r.who):
			continue
		if r.pc and not r.paused:
			if not _held(r):
				run(r)
			r.again = false                                 # known for one turn, also if that was spent waiting (Script_RunAll)
	for r in runs:
		if r.file_gone and r.pc:
			stop(r)
	runs = runs.filter(func(r: Run) -> bool: return r.pc != 0)


## Carries out commands until one has to wait.
func run(r: Run) -> void:
	for guard in 20000:                                  # a script that never waits would hang the game
		if r.pc <= 0 or r.pc >= r.words.size():
			r.pc = 0
			return
		var w := int(r.words[r.pc])
		var op := w & 255
		var n := w >> 8 & 255 if op < 0xf0 else 0
		var at := r.pc + 1
		r.pc = at
		var a := r.words.slice(at, at + n)
		var how := 0
		if op < 0xf0:
			how = _do(op, w >> 16 & 255, a, r)
		elif op == 0xf0:
			_mark(w, r)
		if r.pc == 0:
			return
		if how == 2:
			continue
		if how != 1:
			r.pc = at + n
		if how == 1 or not w & 0x80000000:
			return


## A mark is passed. Kind 7: the last part begins, stop() leaves it out from now on. (Cmdf0_Label)
func _mark(w: int, r: Run) -> void:
	match w >> 28 & 7:
		2: stage.has_done(r.who, w >> 8 & 0xfffff)       # so much of this part of somebody's day is behind him
		7: r.cleaned = true


## The script beside a movement is carried out from mark to mark: a turn goes on to a command without bit 31, and behind that stands the next mark, whose time says when it is due.
## All turns due in the time from `before` (not it itself) to `now`; ends early when a command has set the movement to another time (Player_Advance, Player_NextEvent).
## time: of the movement, 1/60 s. Runs every turn that is due by then. A mark of kind 7 is the end: what stands behind it waits for stop(). Player_NextEvent of the game.
func go_by_time(r: Run, before: float, now: float, moves: PortMoves) -> void:
	for guard in 1000:
		if not (before < r.due and r.due <= now) or moves.jumped:
			return
		_next_turn(r)


const NEVER := 0x7fffffff  # rounds: nothing more is due

## One turn of such a script, and when the next one is due. A turn that ends before anything but a mark leaves the time as it is (Player_NextEvent).
func _next_turn(r: Run) -> void:
	run(r)
	if r.pc <= 0 or r.pc >= r.words.size():
		r.due = NEVER
		return
	var w := int(r.words[r.pc])
	if w & 255 == 0xf0:
		match w >> 28 & 7:
			3: r.due = time_of(w)
			7: r.due = NEVER


## The movement is at a time it has not run to: its beginning, or where an order has put it. Finds the place in the script that fits and does what stands there (Player_Rewind).
## Marks stand in pairs: behind the first is what happens AT that time, behind the second what holds FROM then on, so between two times the second of the pair before counts.
func rewind(r: Run, time: float) -> void:
	r.pc = 0
	r.due = NEVER
	var labels := r.labels()
	var i := 0
	while i < labels.size():
		var w := int(r.words[labels[i]]) if labels[i] < r.words.size() else 0
		var kind := w >> 28 & 7
		if kind != 3 and kind != 7:
			i += 1
			continue
		r.due = time_of(w) if kind == 3 else NEVER
		if r.due == 0x7ffff:  # Player_Rewind uses >= here, Player_NextEvent uses >.
			r.due -= 0x100000
		if r.due == time:
			r.pc = labels[i]
			_next_turn(r)
			return
		if r.due > time:
			if i == 0:                                   # even the first is still to come: from the first command, when that is due
				r.pc = 3
				return
			r.pc = labels[i - 1]
			_next_turn(r)
			return
		i += 2


## Time of a mark of kind 3 in 1/60 s: 20 bits with a sign.
static func time_of(w: int) -> int:
	var t := w >> 8 & 0xfffff
	return t - 0x100000 if t & 0x80000 else t


## 0 go on behind the arguments, 1 leave the script now, 2 go on at the place that was set.
func _do(op: int, bits: int, a: PackedInt64Array, r: Run) -> int:
	match op:
		0x00:
			_over(r)
			return 1
		0x01:
			var c := int(a[0])
			if c >> 24 and not holds(c >> 24, int(a[1]), int(a[2]), r):
				return 0
			var words: Array = stage.words_of(bits & 15, c & 0xffff, r.who)
			if words:
				_over(r)
				r.words = PackedInt64Array(words)
				r.kind = bits & 15
				r.number = c & 0xffff
				r.file_gone = false
				r.cleaned = false
				r.waits.clear()
				r.pc = 3
				return 2
		0x02:
			var c := int(a[0])
			if c >> 24 == 0 or holds(c >> 24, int(a[1]), int(a[2]), r):
				r.pc += a.size() + (c & 0xffffff) - ((c & 0x800000) << 1)
				return 2
		0x03:
			_wait(bits, a, r)
		0x04:
			var c := int(a[0])
			var k := 1
			if c >> 24:
				if not holds(c >> 24, int(a[1]), int(a[2]), r):
					return 0
				k = 3
			var whom := actor(int(a[k]), r) if bits & 16 and k < a.size() else r.who
			if r.plan:
				stage.note_script(r.who, bits & 15, c & 0xffff)
				return 0
			var made := start(bits & 15, c & 0xffff, whom, 0.0, r, c >> 16 & 15)
			if bits & 0x80 and made and made.pc:      # for this one, not for one like it of somebody else; not when it ended at once or was refused (Cmd04_Start)
				r.add_wait([7, c & 0xffff, bits & 15, true, made])
		0x05:
			if holds(bits, int(a[0]), int(a[1]), r):
				_over(r)
				return 1
		0x0b:
			var c := int(a[0])
			if c >> 24 == 0 or holds(c >> 24, int(a[1]), int(a[2]), r):
				var k := bits & 15
				if k == r.kind and c & 0xffff == r.number:         # never one of its own kind and number, whoever it belongs to (Cmd0b_Stop)
					return 0
				var whose := -1
				if k == 2 or k == 4:                         # these belong to somebody: to him who is named, else to its own
					var named := 3 if c >> 24 else 1
					whose = actor(int(a[named]), r) if bits & 16 and named < a.size() else r.who
				var o := running(k, c & 0xffff, whose)
				if o:
					stop(o)
		0x0d: # Cmd0d_Table jumps to the label itself so its effects and pause bit run.
			var x := -1
			match bits & 7:
				0: x = signed(int(a[0]) & 0xffffffff)
				1: x = signed(state.flag(int(a[0]) & 0xffff, int(a[0]) >> 16) & 0xffffffff)
				2: x = read(int(a[0]), r)
				3: x = state.second() / 60
			if x < 0:
				return 0
			var exact := (bits & 8) != 0
			var to := r.pc + a.size()
			for l in r.labels():
				if l < 0 or l >= r.words.size():
					continue
				var word := int(r.words[l])
				if word >> 28 & 7 != bits >> 5:
					continue
				var v := word >> 8 & 0xfffff
				if v == x:
					r.pc = int(l)
					return 2
				if not exact and v > x:
					break
				to = int(l)
			if not exact:
				r.pc = to
				return 2
		0x0f, 0xff, 0xf1:
			pass
		0x10:
			var flag := int(a[0]) & 0xffff
			state.set_flag(flag, bits & 15, int(a[0]) >> 16)
			if flag in [0, 0x63]:
				holder = r
		0x12:
			var mode := bits >> 2 & 3
			var old := state.clock
			if mode == 1:
				write(int(a[0]), state.clock, r)
			elif (bits & 3) < 2:                       # the second clock is not there
				if mode == 2:
					state.clock = read(int(a[0]), r) & 0xffffffff
				elif mode == 0:
					state.set_clock(int(a[0]), bits & 16 != 0)
			if (bits & 3) < 2 and bits & 16 and old / PortState.DAY == state.clock / PortState.DAY:
				stage.follow_clock(state.clock <= old)
		0x14:
			_reckon(a, r)
		0x15:
			var k := 0
			if bits & 1:
				if r.kind != 2 and r.kind != 4:
					r.who = actor(read(int(a[0]), r) if bits & 0x80 else int(a[0]), r)
				k = 1
			if bits & 2:
				r.part = PortPeople._name(a.slice(k))
		_:
			if not (stage.command(op, bits, a, r) if PortPeople.ignored == null else stage.command_noted(op, bits, a, r)):
				unknown[op] = unknown.get(op, 0) + 1
	return 0


## The number of a thing; ten numbers stand for the script's own variables (Script_ItemNumber).
func thing(n: int, r: Run) -> int:
	var k := n - 0x26ac
	return r.vars[k] if k >= 0 and k < 10 and k < r.vars.size() else n


## The five places of the party, the lowest level first; an empty place counts as level 0, those of one level stay in their order (ResolvePerson).
func _by_level(there: Array) -> Array:
	var out := []
	var levels := []
	for i in 5:
		var who: int = there[i]
		var level := int(PortRecords.of(state, stage.data, who).get("level", 0)) if who else 0
		var at := levels.size()
		while at > 0 and level < levels[at - 1]:
			at -= 1
		levels.insert(at, level)
		out.insert(at, who)
	return out


## The number of a person or figure, with its copy in the bits above 16.
func actor(word: int, r: Run) -> int:
	var packed := _actor_word(word, r)
	var copy := packed >> 16 & 255
	if copy < 0xc8:
		return packed
	# Script_ResolveActor reads script-created copies from the last variable byte backwards.
	copy -= 0xc7
	if copy <= 40:
		var offset := 40 - copy
		copy = (r.vars[offset / 4] >> (8 * (offset % 4))) & 255 if offset / 4 < r.vars.size() else 0
	return (packed & 0xffff) | (copy << 16)


func _actor_word(word: int, r: Run) -> int:
	var n := word & 0xffff
	if n == 0:
		return r.who
	if n == LEADER:
		return (state.leads if state else 1) | word & 0xff0000                       # with the number of a second figure of him, which stands ready while he himself is seen (Script_ReadActor)
	if n >= 0x26ad and n <= 0x26b7 and n != 0x26b2:      # who is in the party, by place or by level
		var there := [0, 0, 0, 0, 0]
		for i in mini(state.party.size(), 5):
			there[state.place_of(i)] = state.party[i][0]
		if n > 0x26b2:
			there = _by_level(there)
		n = (n - 0x26ad) % 6
		return there[n] | word & 0xff0000
	if n == 0x26b2:
		return (stage.message.speaker() & 0xffff if stage.message.up else n) | word & 0xff0000      # only the person is filled in, the copy stands in the word itself (ResolvePerson)
	if n in [0x26f2, 0x26f3]:                            # what the script's own person has with them
		return stage.carried(r.who, n - 0x26f2)
	if n >= 0x26de and n <= 0x26e0:                      # what he wears: figure of his weapon, shield, third thing
		return stage.worn_figure(r.who, n - 0x26de)
	if n >= 0x26e1 and n <= 0x26ea:
		return r.vars[n - 0x26e1] & 0xffffff
	return 0 if n >= 0x26de else word & 0xffffff


## A variable: 1000 to 1009 the script's own, 44c and 44d (hex) what its waits say, 44e whether it was asked to start again, 0 chance, else one of the game.
func read(n: int, r: Run) -> int:
	if n >= 1000 and n < 1010:
		return r.vars[n - 1000]
	if n == 0x44c:
		return r.waiting
	if n == 0x44d:
		return r.answer
	if n == 0x44e:
		return int(r.again)
	if n == 0:
		var drawn := state.vars[0]                       # the one drawn the last time; it is saved, so a game that is loaded goes on with it (Script_GetVar)
		state.vars[0] = PortState.draw()
		return drawn
	return state.vars[n] if n >= 0 and n < 256 else 0


## Sets a variable of the game or of the script; all others cannot be written.
func write(n: int, x: int, r: Run) -> void:
	if n >= 1000 and n < 1010:
		r.vars[n - 1000] = x
	elif n >= 0 and n < 256:                             # 0 as well: the next number that is asked for (Script_SetVar)
		state.vars[n] = x


## One side of a sum. kind: 0 flags, 1 variable, 2 value of somebody (number in the top byte), 3 value of the game, 4 value of a thing, 5 the noted place, 15 the number itself.
func _side(kind: int, w: int, r: Run) -> int:
	match kind:
		0: return state.flag(w & 0xffff, w >> 16 & 255)
		1: return read(w & 0xffff, r)
		2: return stage.value(actor(w & 0xffffff, r), w >> 24) if w >> 24 < ACTOR_VALUES else 0
		3:                                                   # of the game
			match w & 0xffff:
				0: return int(stage.wide)
				0x0d: return int(stage.changes_room() or stage.days.night > 0)      # the room is being changed
				2: return 305                                # how many people there are
				4: return state.rounds / 60                  # the time played, in seconds
				5: return int(stage.days.fight.get("surprise", false))
				6: return state.party.size()
				0x0c: return 1                               # the program: walking
		4: return stage.thing_value(thing(w & 0xffff, r), w >> 24)
		5: return int(stage._spot(w & 0xffff, r)[0][mini(w >> 24 & 3, 2)])      # a turn is cut to whole radians, though it is written in degrees: as in the original (Cmd14_Set)
		15: return signed(w)
	return 0


## Command that sets a value: = + - x / rest and or, the target of the same kinds as _side. Dividing by 0 gives 0.
func _reckon(a: PackedInt64Array, r: Run) -> void:
	var k := int(a[0])
	var target := int(a[1])
	var kind := k >> 4 & 15
	# Cmd14 reads both operands left to right even for assignment. Reading variable zero advances it.
	var old := _side(kind, target, r)
	var x := _side(k >> 8 & 15, int(a[2]), r)
	match k & 7:
		1: x = old + x
		2: x = old - x
		3: x = old * x
		4: x = old / x if x else 0
		5: x = old % x if x else 0
		6: x = old & x
		7: x = old | x
	match kind:
		0: state.set_flag(target & 0xffff, target >> 16 & 255, x)
		1: write(target & 0xffff, x, r)
		2 when target >> 24 < ACTOR_VALUES: stage.set_value(actor(target & 0xffffff, r), target >> 24, x)
		5:
			if target & 0xffff == 1011 and target >> 24 & 3 < 3:
				r.place[target >> 24 & 3] = x
			elif target & 0xffff == 1013 and target >> 24 & 3 < 3:
				r.turn[target >> 24 & 3] = deg_to_rad(x)


## A condition; bit 7 of its kind turns the answer round (Script_Condition).
func holds(kind: int, a: int, b: int, r: Run) -> bool:
	return (kind & 127) < 20 and (_asks(kind & 127, a, b, r) != (kind & 128 != 0))


## Compares with a number, or with a variable when bit 31 is set; bits 29 and 30 say how: equal, at least, more.
func _compare(x: int, a: int, b: int, r: Run) -> bool:
	var y := read(b, r) if a >> 31 & 1 else signed(b)
	match a >> 29 & 3:
		0: return x == y
		2: return x >= y
		3: return x > y
	return false


## The conditions by their number: 1 flags, 2 variable, 3 buttons, 4 time, 5 answer to a message, 6 near, 7 value of somebody, 8 group, 9 looks at, 10 script, 11 ground, 12 room, 13 plan, 14 has a model, 15 last fight, 16 how many of a thing, 17 wall between. (Cond_Near, Cond_Facing and their like.)
func _asks(kind: int, a: int, b: int, r: Run) -> bool:
	match kind:
		0: return true
		1: return _compare(state.flag(a & 0xffff, a >> 16 & 15), a, b, r)
		2: return _compare(read(a & 0xfff, r), a, b, r)
		3:
			if r.kind == 1:
				asked_buttons = true
				_asks_for = ASKS_ON
			var down: int = stage.pressed if a >> 17 & 1 else stage.held_down
			# Cond_Buttons removes locked actions before expansion. Raw masks stay intact.
			if state.flags[0x37b]:
				b &= ~4
			if state.flags[0x37c]:
				b &= ~8
			if stage.fading() or stage.dark > 0:
				down &= ~0xf000
			var mask := a & 0xffff
			for i in 4:                                  # what it is for, and the button that lies on it
				if b >> i & 1:
					mask |= [0x4000, 0x2000, 0x2000, 0x4000][i]
			return down & mask == mask if a >> 16 & 1 else down & mask != 0
		4:
			var t := state.clock
			var x := 0
			for i in 4:                                  # any choice of second, minute, hour, day
				if a >> i & 1:
					x += t - t % PortState.DAY if i == 3 else t % [3600, PortState.HOUR, PortState.DAY][i] - t % [60, 3600, PortState.HOUR][i]
			return _compare(x, a, b, r)
		5: return _compare(stage.message.choice_rounds if a & 1 else stage.message.choice_answer(), a, b, r)
		6: return stage.near(a, b, r)
		7:
			var which := a >> 16 & 255
			var value := stage.value(actor(a & 0xffff, r), which) if which < ACTOR_VALUES else 0
			return _compare(value, a, b, r)
		8: return stage.in_group(actor(a & 0xffff, r), a >> 24)
		9: return stage.faces(a, b, r)
		10:
			var number := read(b & 0xffff, r) if b >> 29 & 1 else b & 0xffff
			var of := actor(a & 0xffffff, r) if b >> 30 & 1 else -1
			var sort := a >> 24 if b >> 31 & 1 else -1
			if b >> 28 & 1:
				return not stage.words_of(maxi(sort, 0), number, of if of > 0 else r.who).is_empty()
			if sort == 3 and number == 0 and stage.areas.opening:      # the room is still being set up
				return true
			return running(sort, number, of, r) != null        # who asks does not count himself
		11 when a >> 28 & 1:                              # one of all who are here fits (Cond_Ground); no script turns this question round, which the original does wrongly
			return stage.bodies_here().any(func(who: int) -> bool: return _compare(stage.ground_value(who, a >> 24 & 15), a, b, r))
		11:
			var who := actor(a & 0xffffff, r)
			# Cond_Ground reports no comparison when the named actor is absent.
			return stage._walker(who) != null and _compare(stage.ground_value(who, a >> 24 & 15), a, b, r)
		12:
			if b >> 29 & 7:                                  # which room is loaded in a place, counted from 1; here there is only the first (Cond_Room: the top bits of the word with the room)
				return b >> 29 & 7 == 1 and stage.room == b & 0xffff
			return stage.room_of(actor(a & 0xffff, r)) == b & 0xffff
		13:
			var who := PortSave.person(actor(a & 0xffff, r))
			if who < 0 or who >= PortRecords.PEOPLE:
				return false
			var plan := int(state.previous_plans.get(who, 0)) if b & 0x80000000 else stage.plan_of(who)
			return plan == (b & 0xffff)
		14:
			var who := actor(a & 0xffffff, r)
			return stage.has_model(who)
		15:
			var was: int = stage.days.last_fight
			# Cond_LastFight: 0x80xx asks for flight under rule xx regardless of result list.
			var want := a & 0xffff
			if not (want & 0xff):
				was &= 0xff00
			if not (want & 0x8000):
				was &= 0x7fff
			elif want >> 8 == 0x80:
				was &= 0x80ff
			return was == want
		17: return stage.wild.wall_between(a, b, r)
		18: # Cond_Height, positive above the floor in the original downward Y coordinates.
			var height := 0
			if stage.ground:
				if a & 0x10000000:
					var spot := stage._known_spot(a & 0xffff, r)
					if spot:
						stage.ground.under(spot[0])
						height = int(stage.ground.y - spot[0].y)
				else:
					var walker := stage._walker(actor(a & 0xffffff, r))
					if walker:
						stage.ground.under(walker.at)
						height = int(stage.ground.y - walker.at.y)
			return _compare(height, a, b, r)
		19: # Cond_HitsLanded. Missing bodies fail even when testing for zero.
			if not state.flags[PortState.FIGHT_ON]:
				return false
			var body := stage._fighter_of(actor(a & 0xffffff, r))
			if not body:
				return false
			return _compare(body.landed + (0 if a & 0x10000000 else body.guarded_landed), a, b, r)
		16: # Cond_Items resolves a person record, shared by all copies.
			var person := PortSave.person(actor(a & 0x3fff, r))
			var count := stage.days.count(person, thing(a >> 14 & 0x3fff, r)) if person >= 0 and person < PortRecords.PEOPLE else 0
			return _compare(count, a, b, r)
	unknown["asks %x" % kind] = unknown.get("asks %x" % kind, 0) + 1
	return false


## Command 03. Bits 6 and 7: 0 holds the script up, 1 only noted, 2 asks once whether it goes on (read as 44d), 3 takes back the waits of this kind. At most eight at once (Cmd03_Wait).
func _wait(bits: int, a: PackedInt64Array, r: Run) -> void:
	if not a:
		return
	var kind := int(a[0]) & 0xff
	var which := int(a[0]) >> 16
	var word := int(a[1]) if a.size() > 1 else 0
	var one := [kind, which, word, bits >> 6 == 0]
	if kind == 1:
		one[2] = real(word)
	elif kind == 11:
		one[2] = real(word)
	elif kind == 6:
		one[2] = actor(word, r)
	elif kind == 10:
		one[2] = PortPeople._name(a.slice(1)) if bits & 1 else r.part
	elif kind == 7:
		one = [7, word & 0xffff, word >> 16 & 255, bits >> 6 == 0]
	match bits >> 6:
		0, 1:
			r.add_wait(one)
		2: r.answer = 1 if _goes_on(one) else 0
		3: r.waits = r.waits.filter(func(x: Array) -> bool: return x[0] != kind)


## Goes through the waits at the beginning of a round. true = one holds the script up.
func _held(r: Run) -> bool:
	var held := false
	var left := []
	for x: Array in r.waits:
		if _goes_on(x):
			left.append(x)
			held = held or x[3]
	r.waits = left
	r.waiting = 2 if held else 1 if left else 0
	return held


## Is this one still going on? kind: 1 time, 3 fading, 4 message, 5 camera, 6 an actor, 7 a script, 9 change of room, 10 part of the room, 11 film, 12 sprites (Wait_GoesOn).
func _goes_on(x: Array) -> bool:
	match x[0]:
		1:
			# The original tests a temporary wait the same way as a queued one.
			x[2] -= 1
			return x[2] > 0
		2: return stage.loading()
		4: return stage.message.up and (x[1] == 0 or stage.message.mark < x[1])
		3: return x[1] & 1 == 0 and stage.fading()       # with 1 only until the old picture is caught, and here it is at once
		5: return stage.shot.busy(x[1])
		6: return stage.busy(x[2], x[1])
		11: return stage.show != null and not stage.show.film_met(x[1], x[2])      # the title has none: its script stands still under its film
		12: return stage.show.layers.busy(x[2] & 255, x[2] >> 8 & 255, x[2] >> 16 & 255)
		7 when x.size() > 4: return runs.has(x[4]) and x[4].pc != 0 and x[4].kind == x[2] and x[4].number == x[1]      # the very one that was started
		7: return running(x[2] if x[2] != 255 else -1, x[1] if x[1] != 0xffff else -1) != null
		8: return shakes > 0
		13: return stage.sound.changing() or x[1] == 0 and stage.sound.playing >= 0
		9: return (x[1] == 0 and stage.changes_room()) or (x[1] == 1 and stage.days.night > 0)
		10: return x[1] & 1 and stage.motion != null and stage.motion.moving(x[2], x[1] & 0x8000 != 0) or stage.paint != null and (x[1] & 2 and stage.paint.running(PortPaint.OPACITY) or x[1] & 4 and stage.paint.running(PortPaint.COLOUR) or x[1] & 8 and stage.paint.running(PortPaint.SIZE))
	return false                                         # everything else is there at once here
