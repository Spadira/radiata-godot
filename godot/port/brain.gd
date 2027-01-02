class_name PortBrain
extends RefCounted
## Somebody in a fight who acts by a battle script from the disc: what he does stands in data/battle/scripts, this only follows it, one round of 1/60 s at a time.
## BattleScript_Update, BattleScript_Run and the instructions of the game; the language is described in docs/battle-scripts.md of radiata-decomp.

enum {OWN, STATE, TIMER, SHARED, EVENT, R, KEPT}
enum {W_NONE, W_BEHIND, W_CLOSE, W_FALLEN, W_MARKED}

const ARCHDEMON := 1089            # the creature question 16 is about
const GIVES_DUMPLING := 1005       # Tsuchinoko: once nothing ails it, it gives the leader a thing and leaves
const DUMPLING := 865              # that thing
const MOST_OF_ONE := 99            # so many of one thing fit into a bag
const NEVER := 2147483648.0  # rounds since something that has not happened
const MOST_INT := 0x7fffffff  # the largest number a script can take
const NOBODY := -1  # in a variable for a fighter
const DOING := [1, 1, 1, 6, 7, 2, 3, 5, 4, 4, 0, 0, 9, 6, 7, 6, 7, 6, 9, 9, 8, 1]      # what PortFighter.state() means to a script
## Usual chances, for those who have none of their own.
const PERCENTS := [20, 70, 80, 90, 95, 60, 40, 30, 20, 40, 60, 70, 80]
const NONE_FITS := 0x7fffffff  # no attack of the kind asked for
const GO_ON := -1  # attack: the next blow of the combo
const VOLTY_ATTACK := -4  # attack
const BIG_SPELL := -2  # attack
const MIRACLE := -3  # attack
const MODE_FOR_ORDER := [0, 3, 1, 2, 4, 5, 6, 0, 7, 0]  # lasting order -> mode of the script
const CEPHEID := 159               # the person who circles round the room
const ENDS_WAY := [0x2000, 0x2001, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a]      # these end the walk along a prepared way
const NO_USE := [PortEffects.CONFUSED, PortEffects.FROZEN, PortEffects.PETRIFIED]      # whom search 18 leaves out; one who is bound stays
const SKIPS_NEXT := 0x53           # effect of an attack: the one behind it is no use to a script

static var unknown := {}           # instructions met that do nothing here yet -> how often
static var event: Array = _zeros(8)       # these three are shared by all scripts, as in the original
static var r: Array = _zeros(16)  # results of instructions
static var kept: Array = _zeros(8)  # variables that stay
static var point := Vector3.ZERO     # the place the instructions 3000 and following speak of
static var _tasks := {}            # path -> [number of the task, what it has read]
static var _files := {}            # path -> [bytes, instructions read so far]
static var _shared := {}           # side and number of a table -> eight values
static var _list: Array[PortFighter] = []  # last list of fighters an instruction made

var me: PortFighter  # whom it leads
var all: Array[PortFighter] = []   # everybody in the fight
var ground: PortGround  # of the room
var percents: Array = PERCENTS     # what the script rolls against after hits
var own: Array = _zeros(12)  # his own variables
var handed: Array = _zeros(8)      # the variables "state"
var timer: Array = [0]  # counts down, one a round
var mode := -1  # part of the script he is in, -1 = none yet
var state := -1  # within the mode
var step := -1  # within the state
var fault := false                 # an impossible argument: from now on he only gets up
var remembered: PortFighter  # fighter the script has noted
var guards := false  # he wants to guard
var style: Array = []              # of Jack while the computer leads him: [% that he ends his combo with a volty blow, points for it] (played.gd)
var eager: PortAutoMind           # keeps him at it then, null = led by the script alone
var struck_at: PortFighter         # of Jack: whom his combo is meant for
var _rolled_at := -1               # the blow behind which that was decided
var _unmet := false                # the script has let a next blow follow, and since then none of his has met anybody unguarded
var chance := 0                    # percent, that the next blow of the combo follows
var spell_level := 0               # which big spell, 0 = any he can (instruction 202a)
var marked := -1.0                 # when the script noted a time
var dice := RandomNumberGenerator.new()  # its own, so that checks can repeat them
var rolled := 0                    # how many times, for checks
var _data := PackedByteArray()  # the script as on the disc
var _code := {}  # place -> instruction as read
var _fresh := true                 # the block that runs once after loading is due
var _again := true                 # the block on (re)start is due
var _new_mode := true  # its block on entry is due
var _new_state := true  # the same
var _jumped := false  # an instruction has changed the state in this round
var _mode_before := -1             # its block on entry does not run again
var _guard_wait := 0  # rounds until he lets go of the guard
var _guard_then := false  # and what comes then
var _seen_taken := -1.0            # time of the last hit he knows of
var _since_taken := NEVER  # rounds since the last hit
var _target_before: PortFighter  # target in the round before
var _marks := 0  # rounds until the noted time is forgotten
var _lies := -1.0  # how long he had lain when the block for that first ran
var _threw_down := false  # a script has thrown him down himself
var _table := -1  # number of the shared table in use
var way: PortRoundWay              # the way round the room, null = none was prepared
var _watches: Array = []           # [what, then, a, b, now, once]
var _hurried := false              # a watch has started the script again
var _moves: Array = []             # all he can choose from, as moves_of makes them
var _of_link := {}                 # the hit a member of his link has taken in this picture, {} = none
var _members_hit := {}             # member of the link he leads -> time of the last hit he knows of
var _ill := 0                      # ailment the last question for help was about, 0 = HP; the choice of a move goes by it
var _link_wish := -1               # the link instruction 2023 asked for in the block "which link"
var _asked := -1.0                 # rounds since the block "which command to give" last ran, below 0 = never


## A fight begins: what all battle scripts share is new, as in the original, where the first script of a fight makes the events, the answers,
## the kept values, the tables of the sides and the list of the search, and the last one frees them (BattleScript_Construct, SharedTables_Clear).
static func begin_fight() -> void:
	event = _zeros(8)
	r = _zeros(16)
	kept = _zeros(8)
	_shared = {}
	_list.clear()


## A list of n zeros.
static func _zeros(n: int) -> Array:
	var a := []
	a.resize(n)
	a.fill(0)
	return a


## Has another thread read a script for open().
static func order(path: String) -> void:
	if not _files.has(path) and not _tasks.has(path):
		var out := []
		_tasks[path] = [WorkerThreadPool.add_task(func() -> void: out.append(_bytes_of(path))), out]


## What the file holds; nothing when it is not there.
static func _bytes_of(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()


## null = there is no such script.
static func open(path: String, who: PortFighter, everybody: Array[PortFighter], floor_: PortGround, rolls: Array) -> PortBrain:
	if not _files.has(path):
		if _tasks.has(path):
			var t: Array = _tasks[path]
			_tasks.erase(path)
			PortStock.wait(t[0])
			_files[path] = [t[1][0], {}]
		else:
			_files[path] = [_bytes_of(path), {}]
	var b := PortBrain.new()
	b._data = _files[path][0]
	b._code = _files[path][1]
	if b._data.size() < 0x44 or b._data.slice(0, 4).get_string_from_ascii() != "1bcb":
		return null
	b.me = who
	b.all = everybody
	b.ground = floor_
	if rolls:
		b.percents = rolls
	b._moves = moves_of(who.blows)
	return b


## AiMoves_Build, AiMove_FromHit: the attacks a script chooses from, each as [number, kind, movement, what it mends as bits: bit 0 gives HP, bit n cures ailment n, 1 = for himself only].
## Kinds: 0 blow, 1 shot, 2 help, 3 others, 4 and 5 miracles.
static func moves_of(blows: PortBlows) -> Array:
	var found := []
	var skip := false
	for k: String in blows.attacks:
		if skip:
			skip = false
			continue
		var kind := int(blows.attacks[k]["kind"])
		var n := int(k)
		if kind in [2, 8, 9] or n != 14 and (n < 25 or n > 34):
			continue
		if n != 14:
			for h: Dictionary in blows.attacks[k]["hits"]:
				if h["effects"].any(func(e: Array) -> bool: return int(e[0]) & 0xfff == SKIPS_NEXT):
					skip = true
			if blows.combo.slice(1).has(float(n - 25)):
				continue
		var sort: int = {0: 0, 1: 1, 3: 2, 4: 3, 5: 3, 10: 3, 6: 4, 7: 5}.get(kind, -1)
		if sort >= 0:
			found.append([-3 if kind in [6, 7] else -2 if n == 14 else n - 25, sort, n, _mends(blows.attacks[k]) if sort in [2, 5] else 0, int(int(blows.attacks[k]["target"]) == 1)])
	return found


## What the first hit of a helping move mends: bit 0 = gives HP (effects 22 and 23), bit n = cures ailment n (effects 10 to 18, and 19 for all).
static func _mends(attack: Dictionary) -> int:
	var bits := 0
	for e: Array in attack["hits"][0]["effects"] if attack["hits"] else []:
		var n := int(e[0]) & 0xfff
		if n >= 10 and n <= 18:
			bits |= 1 << n - 9
		elif n == 19:
			bits |= 0x3fe
		elif n in [22, 23]:
			bits |= 1
	return bits


## What all moves of f mend together, bits as of a move. others: only what works on others; now: without miracles in the pause after one. The leader of the party counts as one who can heal others and cure
## every ailment of theirs, whatever he has (the last lines of AiMoves_Build).
static func mends_of(f: PortFighter, others: bool, now := true) -> int:
	if others and f.head:
		return 0x3ff
	var bits := 0
	for m: Array in f.brain._moves if f.brain else moves_of(f.blows):
		if not (now and m[0] == MIRACLE and f.spell.pause > 0) and not (others and m[4]):
			bits |= m[3]
	return bits


## 32 bits of the script. At its head stand the places of its blocks: 10 every round, 14 (re)start, 1c target lost, 20 new order, 28 lies, 30 was hit, 34 which command, 38 which link (hex), 18 once after loading.
func _word(at: int) -> int:
	return _data.decode_u32(at)


## The block that runs once after loading. At the beginning of a fight it has run for everybody before anybody acts (ScriptBrain_Prepare, called by Fight_SetUpEnemies through Fighter_Setup): so the head
## of the octopus finds all arms counted in its first look. Who comes later does it on his own.
func prepare() -> void:
	if not _fresh or fault:
		return
	_fresh = false
	if _word(0x18):
		_run(_word(0x18))


## One picture of the script (BattleScript_Update). by: the rounds of 1/60 s it stands for; its times go by that, the guard time and the marked time count pictures.
func think(by := 1.0) -> void:
	if eager and eager.step(by):
		return
	if fault:
		return
	prepare()
	if _asked >= 0:
		_asked += by
	_watch()
	var note := me.taken
	if note["time"] >= 0 and note["time"] != _seen_taken:
		_seen_taken = note["time"]
		_since_taken = 0
	_jumped = false
	if remembered and not remembered.shown:
		_remembered_left()
	var of_link := _link_was_hit()
	_of_link = of_link
	if (_since_taken == 0 or of_link) and _word(0x30):     # of the link's hit only who and how: the damage and the count stay those of his own last one
		event[0] = note["damage"]
		event[1] = key(of_link["by"]) if of_link else key(note["by"]) if _fair(note["by"]) else NOBODY
		event[2] = of_link["kind"] if of_link else note["kind"]
		event[3] = 0
		event[4] = note["count"]
		_run(_word(0x30))
	if me.state() == 10:
		if not _threw_down and _word(0x28):
			if _lies < 0:
				_lies = me.lies_since
			event[0] = me.lies_since - _lies
			_run(_word(0x28))
	else:
		_lies = -1
	var whom := me.target
	if _target_before and _target_before != whom or whom and not _fair(whom):
		if _word(0x1c):
			_run(_word(0x1c))
		me.target = null
	if me.orders and me.orders.changed:
		me.orders.changed = false
		if _word(0x20):
			var now := me.orders.at_hand()
			event[0] = now[0] if now else 0
			_run(_word(0x20))
	if _again:
		_again = false
		if _word(0x14):
			_run(_word(0x14))
		if mode == -1:
			mode = 0
			state = 0
			step = 0
		_jumped = false
	_run_state()
	if _word(0x10):
		_run(_word(0x10))
	if way:
		way.step()
	if _guard_wait > 0:
		_guard_wait -= 1
		if _guard_wait == 0:
			guards = _guard_then
	timer[0] = float(timer[0]) - by
	if _marks > 0:
		_marks -= 1
		if _marks == 0:
			marked = -1
	if _since_taken == 0:
		_threw_down = false
	if _since_taken < NEVER:
		_since_taken += by
	_target_before = me.target


## The one the script has noted leaves the fight: somebody else of that one's side takes his place, by chance; nobody if there is none or he himself is defeated (BattleScript_FighterGone).
func _remembered_left() -> void:
	var gone := remembered
	remembered = null
	if me.defeated:
		return
	var left := all.filter(func(f: PortFighter) -> bool: return f != gone and f.id < 2000 and f.side == gone.side and f.side != 15 and f.shown and not f.defeated)
	if left:
		remembered = left[_roll(0, left.size())]


## Leader of a link: the hit another member has taken since the last picture, as in PortFighter.taken; {} = none. A member who has just come is only looked at.
func _link_was_hit() -> Dictionary:
	if not me.links or not me.links.leads(me):
		_members_hit.clear()
		return {}
	var hit := {}
	for m: PortFighter in me.link.all():
		if m == me or not _in_link(m):
			continue
		var time: float = m.taken["time"]
		if time > _members_hit.get(m, time):
			hit = m.taken
		_members_hit[m] = time
	return hit


## The block on entry of a new mode, the one of a new state, the step, the state, the mode. A jump in the first three ends it.
func _run_state() -> void:
	var m := 0x40 + 16 * mode
	var s := _word(m + 4) + 20 * state
	var steps := _word(s) >> 16
	if step >= steps:                                    # never in the original's files
		fault = true
		return
	var now := _word(_word(s + 4) + 4 * step)
	if _new_mode:
		_new_mode = false
		if _mode_before < 0 or _mode_before != mode:
			_watches = []
			_hurried = false
			spell_level = 0                              # BattleScript_Update: the wished level of the big spell goes with the old mode
			if _word(m + 8):
				_run(_word(m + 8))
				if _jumped:
					return
	if _new_state:
		_new_state = false
		if _word(s + 8):
			_run(_word(s + 8))
			if _jumped:
				return
	if now:
		_run(now)
		if _jumped:
			return
	if _word(s + 12):
		_run(_word(s + 12))
	if _word(m + 12):
		_run(_word(m + 12))


## Leaving the state at hand: its closing block runs, if it has one, and a guard ends.
func _leave() -> void:
	if mode == -1:
		return
	var s := _word(0x40 + 16 * mode + 4) + 20 * state
	if _word(s + 16):
		_run(_word(s + 16))
	_set_guard(false)


## Leaves state and mode (mode -1 = none). With keep_mode the mode he was in is remembered to come back to.
func _reset(keep_mode: bool) -> void:
	_leave()
	if not keep_mode:
		_mode_before = -1
	elif mode != -1:
		_mode_before = mode
	mode = -1
	state = -1
	step = -1
	_marks = 0
	marked = -1
	chance = 0
	_again = true
	_new_mode = true
	_new_state = true
	_threw_down = false                                  # who lies then is told so by his script again
	handed.fill(0)


## Somebody else leads him from now on, or he leads himself again: the script leaves its state, drops target, walk, watches and the one it has noted, and begins anew.
## Hits up to now count as known (BattleScript_Interrupt; its own twelve variables stay). only_script: he holds somebody meanwhile, and keeps target and way.
func interrupt(only_script := false) -> void:
	if fault:
		return
	_reset(false)
	if not only_script:
		me.halt()
		me.target = null
	_target_before = null
	remembered = null
	_watches = []
	_hurried = false
	guards = false
	_guard_wait = 0
	_seen_taken = me.taken["time"]
	_since_taken = NEVER
	_members_hit.clear()
	_asked = -1
	_ill = 0


## Changes to a mode and a state of the script; a new mode clears the values handed from state to state.
func _go(to_mode: int, to_state: int) -> void:
	_leave()
	if mode != to_mode:
		handed.fill(0)
		_new_mode = true
	_new_state = true
	mode = to_mode
	state = to_state
	step = 0
	_jumped = true


## The script's wish to guard or to stop guarding; a wish that is already waiting is not noted twice.
func _set_guard(on: bool) -> void:
	if on == guards or _guard_wait > 0 and _guard_then == on:
		return
	if on:
		_guard_wait = 0
		guards = true
	else:
		_guard_wait = 3
		_guard_then = false


## No guard, and no wish for one that is on its way.
func _drop_guard() -> void:
	guards = false
	_guard_wait = 0


## After each blow another may follow: Script_MayGoOn.
func may_go_on() -> bool:
	if style:
		return _by_style()
	if _roll(0, 100) >= chance:
		return false
	chance = 0
	_unmet = true
	return true


## A blow of his has met somebody who did not guard: from now on question 5 tells what it did (ScriptBrain_NoteBlowMet).
func blow_met() -> void:
	_unmet = false


## Jack's combo is the player's: it is struck to its end as by hand, whether a blow meets, throws the other over or not, as long as that one has HP.
## Begun without a target, because the other had just fallen, it goes on where he stands, as by hand too.
func _by_style() -> bool:
	return me.blows.at(me.made) >= 0 and (struck_at == null or struck_at.shown and not struck_at.without_hp())


## Nothing more of his combo: a volty blow behind it? Decided once for each blow.
func ends_with_volty() -> bool:
	if me.planned == PortVolty.BLOW or me._stopped or not me._may_ask or _rolled_at == me.given["count"] or me.blows.at(me.made) >= 0 or not _fair(me.target) or me.target.without_hp():
		return false
	_rolled_at = me.given["count"]
	return me.can_volty() and me.gauge >= maxf(style[1], PortVolty.PRICE) and _roll(0, 100) < style[0]


## A whole number from `from` up to, but not including, `to`; counts the rolls so that checks can follow the dice.
func _roll(from: int, to: int) -> int:
	rolled += 1
	return dice.randi_range(from, maxi(to - 1, from))


# --- people

## The number scripts know a fighter by: copy in the upper half, person in the lower; NOBODY for none.
static func key(f: PortFighter) -> int:
	return f.copy << 16 | f.id if f else NOBODY


## The fighter an argument means: 0 the leader of the party, whomever the player leads just now (Brain_ReadFighter), -2 himself, -3 his target, -4 the one remembered, -5 the leader of his side, else as `key`; null = nobody.
func _whom(n: int) -> PortFighter:
	match n:
		0:
			for f in all:
				if f.head:
					return f
		-1:
			return null
		-2:
			return me
		-3:
			return me.target
		-4:
			return remembered
		-5:
			for f in all:
				if f != me and f.side == me.side and f.leads:
					return f
		_:
			for f in all:
				if f.id == n & 0xffff and f.copy == n >> 16 & 255:
					return f
	return null


## Fighter_IsFair: whether one may fight him now. Who is defeated may be, until he lies; only the searches leave him out at once.
static func _fair(f: PortFighter) -> bool:
	return f != null and f.shown and not f.returning and f.state() != 10 and not f.grab and f.aimable()


## Distance between two bodies in units, seen from above, both radii taken off.
static func apart(a: PortFighter, b: PortFighter) -> float:
	return Vector2(a.at.x - b.at.x, a.at.z - b.at.z).length() - a.wide - b.wide


## The heading in radians from a towards b, seen from above.
static func _way(a: PortFighter, b: PortFighter) -> float:
	return atan2(b.at.x - a.at.x, b.at.z - a.at.z)


# --- values

## The list a script value lives in, by its kind: his own values, those of the state, timers and the others.
func _place(kind: int, n: int) -> Array:
	match kind:
		OWN:
			return own
		STATE:
			return handed
		TIMER:
			return timer
		SHARED:
			var of := Vector2i(me.side, _table)
			if not _shared.has(of):
				_shared[of] = _zeros(maxi(8, n + 1))
			return _shared[of]
		EVENT:
			return event
		R:
			return r
	return kept


## Reads one operand of an instruction: a number written in the script itself (whole or real), or a value or a single bit of a list.
func _value(at: int, marks: int) -> Variant:
	if marks & 1:
		return _data.decode_float(at) if marks & 2 else _data.decode_s32(at)
	var n := _data[at + 1]
	var v: Variant = _place(_data[at], n)[n]
	if _data[at + 2] != 0xff:
		return int(v) >> _data[at + 2] & 1
	return v


## The bits of a way of walking. Whoever is in a link goes round enemies only (Script_WalkTo and its kin ask Fighter_InLink).
func _way_bits(at: int, marks: int) -> int:
	return int(_value(at, marks)) | (PortFighter.ONLY_ENEMIES if _in_link(me) else 0)


## Writes one value, or a single bit of it, where the operand at this byte points.
func _put(at: int, v: Variant) -> void:
	var n := _data[at + 1]
	var a := _place(_data[at], n)
	var bit := _data[at + 2]
	if bit == 0xff:
		a[n] = v
	else:
		a[n] = int(a[n]) & ~(1 << bit) | (1 << bit if v else 0)


# --- the instructions

## Runs a block of instructions from this byte until it ends; at most 5000 instructions, so that a faulty script cannot hang the fight.
func _run(at: int) -> void:
	var pc := at
	for i in 5000:
		var c: Array = _code.get(pc, [])
		if not c:
			var w := _data.decode_u32(pc)
			var marks := w >> 24
			var a := pc + 4
			if w >> 16 & 0x80:
				marks |= (_data.decode_u32(a) & 0xffff) << 8
				a += 4
			c = [w & 0xffff, marks, a, a + 4 * (w >> 16 & 0x7f)]
			_code[pc] = c
		pc = _do(c[0], c[1], c[2], c[3])
		if pc < 0 or fault:
			return
	push_warning("battle script does not come to an end")
	fault = true


## -1 = the block is over, else where it goes on.
func _do(op: int, marks: int, a: int, next: int) -> int:
	if way and op in ENDS_WAY:
		way.stop()
	match op:
		0x0000:
			return -1
		0x0001:
			_reset(true)
			me.halt()
			return -1
		0x0002:
			step += 1
			return -1
		0x0003:
			step = _data.decode_u16(a)
			return -1
		0x0004:
			_go(_data.decode_u16(a), _data.decode_u16(a + 2))
			return -1
		0x0005:
			var m := clampi(_data.decode_s32(a) + int(_value(a + 4, marks)), 0, (_word(8) >> 16) - 1)
			_go(m, clampi(int(_value(a + 8, marks >> 2)), 0, (_word(0x40 + 16 * m) >> 16) - 1))
			return -1
		0x0006:
			r[0] = _roll(_data.decode_s32(a), _data.decode_s32(a + 4))
		0x000a:
			var t := int(PortFighter.clock)
			r[0] = t
			r[1] = t / 216000
			r[2] = t / 3600
			r[3] = t / 60
		0x0012:
			_table = int(_value(a, marks))
		0x0013:
			_which_attack(int(_value(a, marks)))
		0x0014:
			var o := int(_value(a, marks))
			r[0] = MODE_FOR_ORDER[o] if o >= 0 and o < 10 else -1
		0x0015:
			var aside := [event.duplicate(), kept.duplicate()]
			if _word(0x34):
				_run(_word(0x34))
				_asked = 0
			event.assign(aside[0])
			kept.assign(aside[1])
			r[0] = int(me.orders != null and me.orders.giving != -1)
		0x0016:
			var aside := [event.duplicate(), kept.duplicate()]
			_link_wish = -1
			if _word(0x38) and me.links:
				_run(_word(0x38))
				if _link_wish >= 0:
					me.links.begin(me, _link_wish, all)
			event.assign(aside[0])
			kept.assign(aside[1])
			r[0] = int(me.links != null and me.links.leads(me) > 0)
		0x1000:
			_put(a, _value(a + 4, marks))
		0x1001:
			_put(a, _value(a, 0) + _value(a + 4, marks))
		0x1002:
			_put(a, _value(a, 0) - _value(a + 4, marks))
		0x1003:
			_put(a, _value(a, 0) * _value(a + 4, marks))
		0x1004:
			var by: Variant = _value(a + 4, marks)
			_put(a, _value(a, 0) / by if by else 0)
		0x1005:
			_put(a, int(_value(a, 0)) & int(_value(a + 4, marks)))
		0x1006:
			_put(a, int(_value(a, 0)) | int(_value(a + 4, marks)))
		0x1007:
			_put(a, int(_compare(_data[a + 3], _value(a + 4, 0), _value(a + 8, marks))))
		0x1008:
			point = Vector3(_value(a, marks), _value(a + 4, marks >> 2), _value(a + 8, marks >> 4))
		0x1009:
			var v: bool = int(_value(a + 4, marks)) != 0
			if v != (marks & 4 != 0):
				return _data.decode_u32(a)
		0x100a:
			r[0] = absf(float(_value(a, marks)))
		0x100b:
			var turn := fposmod(float(_value(a + 4, marks >> 2)), 360) - fposmod(float(_value(a, marks)), 360)
			if absf(turn) > 180:
				turn -= signf(turn) * 360
			r[0] = absf(turn)
			r[1] = turn
		0x2000:
			me.halt()
		0x2001:
			var f := _whom(int(_value(a + 12, marks >> 6)))
			if not f:
				fault = true
			elif f != me:
				me.walk_to(f, _value(a + 4, marks >> 2), deg_to_rad(_value(a + 8, marks >> 4)), Vector3.ZERO, _way_bits(a + 16, marks >> 8))
				me.goes_instead()
		0x2002:
			# BattleScript_WalkToPoint validates the order before stopping a prepared route.
			var gait := int(_value(a, marks))
			var speed := float(_value(a + 4, marks >> 2))
			var number := int(_value(a + 12, marks >> 6))
			var spot: Array = ground.entry(number) if number > 0 else [point]
			if gait < 0 or gait > 4 or speed < 0 or not spot:
				fault = true
			else:
				if way:
					way.stop()
				me.walk_to(null, speed, deg_to_rad(_value(a + 8, marks >> 4)), spot[0], _way_bits(a + 16, marks >> 8))
				me.goes_instead()
		0x2003:
			if way:                                         # without a prepared one nothing happens
				way.begin(_value(a + 4, marks >> 2), _way_bits(a + 8, marks >> 4), 0 if me.target else _roll(2, 5) * (1 if _roll(0, 2) else -1))
		0x2004:
			me.walk_ahead(_value(a + 4, marks >> 2), deg_to_rad(_value(a + 8, marks >> 4)), _way_bits(a + 12, marks >> 6))
			me.goes_instead()
		0x2005:
			_attack(int(_value(a, marks)))
		0x2006:
			me.halt()                                        # the walk up to an attack ends, and the attack with it (BattleScript_TurnTo)
			me.face_to(_whom(int(_value(a + 4, marks >> 2))), deg_to_rad(_value(a, marks)))
		0x2008:
			me.halt()
			me.may_rise = true
			_threw_down = false
		0x2009:
			if me.plan == PortFighter.APPROACH:                # the same for a dodge
				me.halt()
			else:
				me.dodge()
		0x200a:
			me.throw_down(int(_value(a, marks)) != 0)
			_threw_down = true
		0x200b:
			_set_target(_whom(int(_value(a, marks))))
		0x200c:
			var f := _whom(int(_value(a, marks)))
			r[0] = key(f.target) if f else NOBODY
		0x200d:
			remembered = _whom(int(_value(a, marks)))
		0x200f:
			_set_guard(int(_value(a, marks)) != 0)
		0x2010:
			r[0] = int(guards)
		0x2011, 0x2012:
			pass
		0x2013:
			var f := _whom(int(_value(a, marks)))
			if f:
				var distance := float(_value(a + 4, marks >> 2))
				var angle := deg_to_rad(float(_value(a + 8, marks >> 4)))
				point = f.at + Vector3(sin(angle), 0, cos(angle)) * distance
			else:
				fault = true
		0x2014:
			var f := _whom(int(_value(a, marks)))
			if f:
				r[0] = fposmod(rad_to_deg(f.heading), 360)
			else:
				fault = true
		0x2015:
			var f := _whom(int(_value(a, marks)))
			if f:
				r[0] = DOING[f.state()]
				r[1] = 0
				r[2] = int(f.can_attack())
			else:
				fault = true
		0x2016:
			var f := _whom(int(_value(a + 4, marks >> 2)))
			if f:
				var answer := _answer(int(_value(a, marks)), f)
				r[0] = answer[0]
				r[1] = answer[1]
			else:
				fault = true
		0x2017:
			var sum := 0
			for f in _list:
				sum += int(_answer(int(_value(a, marks)), f)[0])
			r[0] = sum / _list.size() if _list else 0
		0x2018:
			var f := _whom(int(_value(a, marks)))
			if f:
				r[0] = f.side
				r[1] = int(f.leads)
				r[2] = all.filter(func(o: PortFighter) -> bool: return o.side == f.side and o.shown).size()
				if me.links:                             # what flies counts for the side of the one who sent it (Fighters_OfSide goes over all of them)
					r[2] += me.links.flying.call(f.side)
				r[4] = NOBODY
				for o in all:
					if o.leads and o.shown:
						r[4] = key(o)
						break
			else:
				fault = true
		0x201a:
			_last_taken(_whom(int(_value(a, marks))))
		0x201b:
			var f := _whom(int(_value(a, marks)))
			if f and f != me:
				r[0] = apart(me, f)
			else:
				fault = true
		0x201c, 0x201d, 0x201e:
			var f := _whom(int(_value(a, marks)))
			if f and f != me:
				var direction := fposmod(_way(me, f), TAU)
				if op == 0x201c:
					r[0] = rad_to_deg(direction)
				else:
					if op == 0x201e:
						direction = fposmod(direction + PI, TAU)
					var turn := fposmod(me.heading, TAU) - direction
					if absf(turn) > PI:
						turn -= signf(turn) * TAU
					r[1] = rad_to_deg(turn)
					r[0] = absf(r[1])
			else:
				fault = true
		0x201f:
			_search(int(_value(a, marks)), int(_value(a + 4, marks >> 2)), int(_value(a + 8, marks >> 4)))
		0x2020:
			var f := _whom(int(_value(a, marks)))
			if not f:
				fault = true
			else:
				var o: Array = f.orders.at_hand() if f.orders else []
				r[0] = o[0] if o else 0
				r[1] = key(o[1]) if o else NOBODY
		0x2021:
			var command := int(_value(a, marks))
			if command >= 31 or not me.leads:
				fault = true
			else:
				r[0] = int(me.orders != null and me.orders.start(command, _whom(int(_value(a + 4, marks >> 2))), _whom(int(_value(a + 8, marks >> 4))), all))
		0x2024:
			if me.flight:                                   # no effect on those who walk
				me.flight.set_height(_value(a, marks), PortFlight.CLIMB)
		0x2023:
			var wanted := int(_value(a, marks))
			if wanted > 10 or wanted < 0 or not me.leads:
				fault = true
			else:
				_link_wish = wanted
		0x2022:
			var command := int(_value(a, marks))
			if command >= 31:
				fault = true
			elif me.orders:
				me.orders.done(command)
		0x2026:
			var what := int(_value(a, marks))
			if what == W_NONE:
				_watches = []
				_hurried = false
			elif _watches.size() < 4:
				_watches.append([what, int(_value(a + 4, marks >> 2)), float(_value(a + 8, marks >> 4)), float(_value(a + 12, marks >> 6)), false, false])
		0x2027:
			var what := int(_value(a, marks))
			r[0] = 0
			r[1] = 0
			for w: Array in _watches:
				if w[0] == what:
					r[0] = int(w[4])
					r[1] = int(w[5])
		0x2028:
			if _marks == 0:
				marked = PortFighter.clock
			_marks = 2
		0x2029:
			chance = maxi(chance, int(_value(a, marks)))
		0x202a:
			spell_level = clampi(int(_value(a, marks)), 0, 3)
		0x202b:
			var f := _whom(int(_value(a + 4, marks >> 2)))
			if f:
				f.values.record["hp"] = mini(int(f.values.record["hp"]) + int(_value(a, marks)) * f.values.most_hp() / 100, f.values.most_hp())
			else:
				fault = true
		0x202d:
			var f := _whom(int(_value(a, marks)))
			if f:
				f.effects.cure()
			else:
				fault = true
		0x202c:
			me.near = _value(a, marks)
		0x3000:
			var spot: Array = ground.entry(int(_value(a, marks)))
			if spot:
				point = spot[0]
				r[0] = rad_to_deg(spot[1])
			else:
				fault = true
		0x3001:
			r[0] = int(_has_room(point))
		0x3003:
			_nearest_edge()
		0xe001:
			var f := _whom(int(_value(a, marks)))
			r[0] = int(f != null and f == _whom(int(_value(a + 4, marks >> 2))))
		0xe002:
			var f := _whom(int(_value(a, marks)))
			var o := _whom(int(_value(a + 4, marks >> 2)))
			r[0] = int(f != null and o != null and f.side == o.side and f.side != 15)
		_:
			unknown[op] = unknown.get(op, 0) + 1
	return next


## One of the six comparisons of the scripts (equal, not equal, ...), chosen by `how` modulo 6.
static func _compare(how: int, x: Variant, y: Variant) -> bool:
	match how % 6:
		0:
			return x == y
		1:
			return x != y
		2:
			return x <= y
		3:
			return x < y
		4:
			return x >= y
	return x > y


## Gives him a target as the script asks; a confused one gets anybody, and a watch that was triggered may put another one first.
func _set_target(f: PortFighter) -> void:
	if _hurried:                                         # one whose script has noted a time comes first
		var last := -1.0
		for o in all:
			if o.side != me.side and _fair(o) and not o.defeated and o.brain and o.brain.marked > last:
				last = o.brain.marked
				f = o
	if me.effects.at_work() == PortEffects.CONFUSED and f:      # behind the bait: that has no hold on a confused one
		f = me.effects.anybody()
	r[0] = 0
	if not f or _fair(f):
		me.target = f
		r[0] = 1


## Answers the script what the last hit on f was: damage to r0, who struck to r1, and so on. No fighter = the script has a fault.
## Asked about himself, the leader of a link hears of the hit a member has taken in this picture: who, how, and just now; damage and count stay his own (BattleScript_LastHitTaken).
func _last_taken(f: PortFighter) -> void:
	if not f:
		fault = true
		return
	var note := f.taken
	r[0] = note["damage"]
	r[1] = key(note["by"]) if _fair(note["by"]) else NOBODY
	r[2] = note["kind"]
	r[3] = int(minf(_since_taken if f == me else PortFighter.clock - note["time"], MOST_INT))
	r[4] = note["count"]
	if f == me and _of_link:
		r[1] = key(_of_link["by"])
		r[2] = _of_link["kind"]
		r[3] = 0


## Answers the script whether he has an attack of this sort: r0 the sort, with 200 and 201 the one that helps, r1 = 1 if so; both 0 if not (BattleScript_WhichAttack).
func _which_attack(sort: int) -> void:
	var found := _help_for(sort) if sort in [200, 201] else sort if _moves else NONE_FITS
	r[0] = found if found != NONE_FITS else 0
	r[1] = int(found != NONE_FITS)


## 200: what cures the ailment of the remembered one, 201: what gives HP. The answer is the sort of the first move that does: 102 a skill, 105 a miracle, NONE_FITS = he has no ailment.
## Without a remembered one, or when no move of his mends that, the script is at fault (Script_PickMove).
func _help_for(sort: int) -> int:
	_ill = 0
	if sort == 200:
		if not remembered:
			fault = true
			return NONE_FITS
		_ill = remembered.effects.ailment
		if not _ill:
			return NONE_FITS
	for m: Array in _moves:
		if m[3] & 1 << _ill and not (m[0] == MIRACLE and me.spell.pause > 0):
			return 102 if m[1] == 2 else 105
	fault = not style
	return NONE_FITS


## Jack has to have learned the volty attack for his kind of weapon; in the original his pad asks that (PadBrain_Update), and no script leads him. All others have theirs.
func _knows_blast() -> bool:
	if not style or not me.links or not me.links.state:
		return true
	return me.links.state.flags[PortVolty.LEARNED + int(me.values.weapon["weapon"]["sort"] if me.values.weapon else 0)] == 1


## Script_PickMove and BattleScript_Attack.
func _attack(sort: int) -> void:
	var walked_up := me.plan == PortFighter.APPROACH     # then the order only ends that walk, and the attack is refused for this once (Fighter_CanAttack asks for the plan, which falls later)
	me.halt()
	chance = 0
	r[0] = 0
	if sort in [200, 201]:
		sort = _help_for(sort)
		if sort == NONE_FITS:
			return
	var n := sort
	var movement := 0
	if sort == 106:
		n = VOLTY_ATTACK
	elif sort >= 100:
		if not _moves:
			return
		if sort in [100, 101, 108] and me.can_go_on():
			n = GO_ON
		elif sort in [100, 101, 103, 104, 108]:
			var fit := _moves.filter(func(m: Array) -> bool: return (m[1] in [0, 1] if sort == 108 else m[1] == sort - 100) and not (m[1] == 4 and me.spell.pause > 0))
			if not fit:
				return
			var one: Array = fit[_roll(0, fit.size())]
			n = one[0]
			movement = one[2]
		elif sort in [102, 105]:                             # the first that mends what was asked for last, also when it is asked for directly
			if not remembered:
				fault = true
				return
			n = NONE_FITS
			for m: Array in _moves:
				if m[1] == sort - 100 and m[3] & 1 << _ill and not (m[0] == MIRACLE and me.spell.pause > 0):
					n = m[0]
					movement = m[2]
					break
		elif sort == 107:
			r[0] = int(me.opens_guard())
			return
		else:
			return
	if n == VOLTY_ATTACK:
		me.asks_blast = PortBlast.possible(me) and _knows_blast() and not all.any(func(o: PortFighter) -> bool: return o.asks_blast or o.waits_for_blast)      # one wish at a time in the whole fight (Fight_AskForBlast)
		me.could_blast = me.asks_blast
		r[0] = int(me.asks_blast)
		return
	if style and sort in [100, 101, 108] and n != GO_ON and me.blows.at(0) >= 0:      # his script asks for a blow: the first of his combo; with an empty combo the one the script has picked
		n = me.blows.at(0)
	struck_at = me.target
	if walked_up:
		return
	if me.instead.is_valid():
		var done: int = me.instead.call(n)
		if done >= 0:
			r[0] = done
			return
	if n == BIG_SPELL:
		r[0] = int(me.spell.big(me, spell_level, me.target))
		return
	if n == MIRACLE:
		r[0] = int(me.spell.pray(me, movement))
		return
	if n == NONE_FITS or n < GO_ON:
		return
	r[0] = int(me.attack(n))


## BattleScript_Answer: [answer, second].
func _answer(question: int, f: PortFighter) -> Array:
	match question:
		0:
			var share := int(100.0 * PortHarm.cut(float(f.values.record["hp"]) / f.values.most_hp()))      # cut before it is made a percentage, so 70 of 100 are 69
			return [maxi(share, 1) if not f.defeated else share, 0]
		1:
			return [f.id, f.copy]
		2:
			return [1 << f.effects.ailment - 1 if f.effects.ailment else 0, 0]
		3:
			return [f.gauge if f.can_break_off() and f.effects.ailment != PortEffects.CONFUSED and not _in_link(f) else 0, 0]
		4:
			return [f.gauge, 0]
		5:
			return [f.given["kind"] if f.state() == 13 and not _unmet else 0, 0]      # what the blow at hand has done, and just before a first blow what the last one did; the mark is that of who asks, not of f
		6:
			var blow := _has(f, [0])
			var shot := _has(f, [1, 4])
			return [2 if blow and shot else 0 if blow else 1 if shot else 3, 0]
		7:
			return [int(_has(f, [3])), 0]
		8:
			return [int(f.leads and f.orders != null and f.orders.can_command(all)), 0]
		10:
			return [int(_has(f, [4]) and f.spell.pause <= 0), 0]
		11:
			return [int(f.may_guard()), 0]
		12, 14:                                          # can he give HP; 14: to others
			return [_mends_for(f, question == 14) & 1, 0]
		13, 15:                                          # the ailments he can cure, bits as in question 2; 15: of others
			var cures := _mends_for(f, question == 15) >> 1
			return [cures, 0]
		16 when f.id == ARCHDEMON:                       # each creature means something else by it; he: does he show the look he has below half of his HP?
			return [int(f.look_now == PortLasting.LAST_LOOK), 0]
		16 when f.id == GIVES_DUMPLING:                  # she: can the leader take one more of her dumplings?
			var state: PortState = f.links.state if f.links else null
			return [int(state != null and int(state.things.get(state.leads, {}).get(DUMPLING, 0)) < MOST_OF_ONE and PortBag.has_room(state, f.links.data, state.leads, DUMPLING)), 0]
		17:
			return [int(f.lies_since), 0]
		18:
			return [int(f.walks()), 0]
		20:
			return [int(_asked) if _asked >= 0 else MOST_INT, 0]
		21:
			return [f.made, 0]
		22:
			return [int(_percents(f)[clampi(9 + _hits(f, 0) - 1, 9, 12)]) if f.may_guard() else 0, 0]
		23:
			return [int(_percents(f)[clampi(5 + _hits(f, 0) - 1, 5, 8)]), 0]
		24:
			return [int(_percents(f)[clampi(_hits(f, 1) - 1, 0, 4)]), 0]
		25:
			return [int(f.orders != null and f.orders.giving != -1), 0]
		26:
			return [f.stands_at, 0]
		16 when f.id == CEPHEID:                         # he has his way round the room made; his script does not read the answer
			if way:
				way.stop()
			way = PortRoundWay.new(me, ground)
			return [0, 0]
		29:
			return [f.links.away(f) if f.links else -1, 0]
		19:                                              # more than 10 above or below where he belongs
			f.ground.under(f.at)
			return [int(f.ground.word >= 0 and absf(f.ground.y - (f.flight.height if f.flight else 0.0) - f.at.y) > 10), 0]
		9:
			return [int(f.links != null and not f.links.leads(f) and not f.links.can(f, 0xffff, all).is_empty()), 0]
		27:
			return [f.links.leads(f) if f.links else 0, 0]
		28:
			return [int(f.links.time_of(f)) if f.links else -1, 0]
	return [0, 0]


## What f can mend, as the script is told. Jack counts as one who heals everybody, and no script leads him in the original; the one he borrows hears what he really can,
## else it asks him for a healing he does not have, and that is a fault for which a script is thrown away (Script_PickMove).
func _mends_for(f: PortFighter, others: bool) -> int:
	if not (style and f == me and others):
		return mends_of(f, others)
	return _moves.reduce(func(bits: int, m: Array) -> int: return bits if m[4] or m[0] == MIRACLE and me.spell.pause > 0 else bits | m[3], 0)


## Does he have attacks at all? One without keeps his place in the lists of helpers, as in the original.
static func _knows_moves(f: PortFighter) -> bool:
	return f.blows != null and not f.blows.attacks.is_empty()


## Whether f has an attack of one of these kinds.
static func _has(f: PortFighter, kinds: Array) -> bool:
	return (f.brain._moves if f.brain else moves_of(f.blows)).any(func(m: Array) -> bool: return m[1] in kinds)


## The chances his script rolls against after hits (Percents_Take); the usual ones for a fighter without a script.
static func _percents(f: PortFighter) -> Array:
	return f.brain.percents if f.brain else PERCENTS


## Makes, narrows or sorts the list all scripts share.
func _search(what: int, a: int, b: int) -> void:
	if not what & 0x10000:
		_list.assign(all.filter(func(f: PortFighter) -> bool: return f.shown and not f.defeated and not f.returning and f.aimable() and (what & 0x80000 or f.state() != 10 and not f.grab)))
	var from := me
	if what & 0x40000:
		var f := _whom(int(event[0]))
		if f:
			from = f
	var turned := what & 0x20000 != 0
	match what & 0xffff:
		0, 6:
			_sort(func(f: PortFighter) -> float: return from.at.distance_squared_to(f.at), turned)
		1:
			_sort(func(f: PortFighter) -> float: return float(f.values.record["hp"]) / f.values.most_hp(), turned)
		2:                                               # with one of these ailments, the worst first
			_keep(func(f: PortFighter) -> bool: return f.effects.ailment > 0 and a >> f.effects.ailment - 1 & 1, false)
			_sort(func(f: PortFighter) -> float: return -PortEffects.WORST_FIRST[f.effects.ailment], turned)
		18:
			_keep(func(f: PortFighter) -> bool: return not f.effects.ailment in NO_USE, turned)
		23:
			_keep(_in_link, turned)
		3:
			for i in range(1, _list.size()):
				var j := _roll(0, i + 1)
				var f := _list[i]
				_list[i] = _list[j]
				_list[j] = f
		4:
			_sort(func(f: PortFighter) -> float: return -f.values.defence, turned)
		5:
			_sort(func(f: PortFighter) -> float: return f.id, turned)
		7:
			_sort(func(f: PortFighter) -> float: return float(f.values.record["hp"]), turned)
		10:
			_keep(func(f: PortFighter) -> bool: return f.id == a and (b < 0 or f.copy == b), turned)      # a copy below 0 = all of them, as the Archdemon counts his balls
		11:
			_keep(func(f: PortFighter) -> bool: return f.target == from, turned)
		13:
			_keep(func(f: PortFighter) -> bool: return f != from and f.side == from.side and f.side != 15, turned)
		14:
			_keep(func(f: PortFighter) -> bool: return f.side == from.side if from.side != 15 else f == from, turned)
		15:
			_keep(func(f: PortFighter) -> bool: return f.side != from.side if from.side != 15 else f != from, turned)
		16:
			var aims := {}
			for f in all:
				if f.target and f.id < 2000:             # missiles and helpers do not count (Fighters_KeepPeople)
					aims[f.target] = aims.get(f.target, 0) + 1
			var least := MOST_INT
			for f in _list:
				least = mini(least, aims.get(f, 0))
			_keep(func(f: PortFighter) -> bool: return aims.get(f, 0) == least, false)
		17:
			_keep(func(f: PortFighter) -> bool: return f.orders.has(a) if f.orders else a == 0, turned)
		19:
			_keep(func(f: PortFighter) -> bool: return f.brain != null and f.brain._watches.any(func(w: Array) -> bool: return w[0] == a), turned)
		20:                                              # who can help the one it is seen from. The original tests the number of the ailment, not its bit, and so takes wrong ones too
			var ill := from.effects.ailment
			_keep(func(f: PortFighter) -> bool: return not _knows_moves(f) or (ill & mends_of(f, true, false) >> 1 if ill else mends_of(f, true, false) & 1) != 0, false)
		21:
			_keep(func(f: PortFighter) -> bool: return f.head, turned)
		24:                                              # those with this figure: the head of the octopus is another one than its arms
			_keep(func(f: PortFighter) -> bool: return f.model == a, turned)
		22:
			var middle := from.heading + deg_to_rad(a)
			_keep(func(f: PortFighter) -> bool: return absf(wrapf(_way(from, f) - middle, -PI, PI)) <= deg_to_rad(b >> 1), turned)
	for i in 16:
		r[i] = key(_list[i]) if i < _list.size() else NOBODY


## Hits in a row, taken (0) or guarded (1). For the leader of a link those of all its members are added up.
func _hits(f: PortFighter, which: int) -> int:
	if not f.links or not f.links.leads(f):
		return f.hits[which][0]
	var sum := 0
	for m: PortFighter in f.link.all():
		if m == f or _in_link(m):
			sum += m.hits[which][0]
	return sum


## Would he touch nobody at that place? The way there is not looked at. Those one walks through, the defeated and the held do not count, but he himself counts as a body even when he is walked through (BattleScript_IsPlaceFree, Fighter_HasRoomAt).
func _has_room(at: Vector3) -> bool:
	return all.all(func(f: PortFighter) -> bool: return f == me or not f.shown or not PortFight.bumps(f) or Vector2(f.at.x - at.x, f.at.z - at.z).length() >= f.wide + me.wide)


## Narrows the shared list to those that fit; `turned` keeps those that do not.
func _keep(fits: Callable, turned: bool) -> void:
	_list.assign(_list.filter(func(f: PortFighter) -> bool: return bool(fits.call(f)) != turned))


## Sorts the shared list by a number, smallest first; `turned` = largest first.
func _sort(by: Callable, turned: bool) -> void:
	_sort_part(by, not turned, 0, _list.size() - 1)


## Is he taken into a link that has begun its work? Not yet on his way into it (Mind_IsInLink).
static func _in_link(f: PortFighter) -> bool:
	return f.link != null and f.link.taken_in


## The sort of the original from one place to another (Fighters_SortHpShareRange and its like). Which of two equal ones comes first depends on its way: largest first, equal ones change places too.
func _sort_part(by: Callable, usual: bool, from: int, to: int) -> void:
	if to - from < 3:
		for pair: Array in [[from, from + 1], [from, from + 2], [from + 1, from + 2]]:
			if pair[1] <= to and (by.call(_list[pair[1]]) < by.call(_list[pair[0]])) == usual:
				_swap(pair[0], pair[1])
		return
	var middle := from
	var measure := _list[from]
	for i in range(from + 1, to + 1):
		if (by.call(_list[i]) < by.call(measure)) == usual:
			middle += 1
			_swap(middle, i)
	_swap(from, middle)
	_sort_part(by, usual, from, middle - 1)
	_sort_part(by, usual, middle + 1, to)


## Two of the shared list change places.
static func _swap(a: int, b: int) -> void:
	var f := _list[a]
	_list[a] = _list[b]
	_list[b] = f


## BattleScript_UpdateWatches.
func _watch() -> void:
	var before := _hurried
	_hurried = false
	for w: Array in _watches.duplicate():
		var now := false
		match w[0]:
			W_BEHIND, W_CLOSE:                           # looks for "this very round" after that round is over: never true, in the original too
				pass
			W_FALLEN:
				now = me.side != 15 and int(me.departures.get(me.side, 0)) >= (int(w[2]) & 0xff)
			W_MARKED:
				now = all.any(func(f: PortFighter) -> bool: return f.side != me.side and f.shown and not f.defeated and not f.returning and f.aimable() and f.brain != null and f.brain.marked >= 0)
		w[4] = now
		if now:
			w[5] = true
			if w[1] in [1, 2] and int(me.values.record.hp) * 10 <= me.values.most_hp() * 3:
				# BattleScript_UpdateWatches checks resistance, then applies without a random roll.
				var which := PortEffects.CONFUSED if w[1] == 1 else PortEffects.BOUND
				if me.effects.ailment != which and me.effects.possible(which):
					me.effects.fall_ill(which, -1.0)
			elif w[1] == 3:
				if not before:
					_reset(true)
				_hurried = true


## Looks for the nearest point of the edge of the ground he can walk on, for scripts that flee to the edge.
func _nearest_edge() -> void:
	var here := Vector2(me.at.x, me.at.z)
	var near := INF
	var there := here
	for p: Dictionary in ground.pieces:
		if p.layer or p.off:
			continue
		for w: PackedFloat32Array in p.walls:
			var e := Vector2(w[0], w[1])
			var f := Vector2(w[2], w[3])
			if Vector2(e.y - f.y, f.x - e.x).dot(here - e) <= 0:
				continue
			var on := Geometry2D.get_closest_point_to_segment(here, e, f)
			if here.distance_to(on) < near:
				near = here.distance_to(on)
				there = on
	r[0] = near - me.wide if near < INF else NEVER
	r[1] = rad_to_deg(atan2(there.x - here.x, there.y - here.y)) if near < INF else 0.0
