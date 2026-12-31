class_name PortOrders
extends RefCounted
## The commands a leader gives in a fight and the orders his people have from them: the rule side, no pictures and no voices.
## Fighter_StartCommand, Fighter_CommandWorks, Fighter_Order, Fighter_OrderDone, Orders_Add and Orders_Update of the game; the commands are listed in docs/effects.md of radiata-decomp, their numbers stand in data/battle/commands.json (tools/export_commands.py).

enum {ATTACK_ENEMY = 1, CURE_FRIEND, BACKUP, BE_BAIT, BACK_AWAY, PLAY_DEAD, GO_NUTS, USE_VOLTY, EVERYONE_GO_NUTS}
enum {POWER_INJECTION = 13, FAST_SPEED = 15, ENDURANCE, LAST_RESORT = 18, HEAVENS_GATE = 20, CIRCLE_SONG, LIFE_SONG, BLACK_MAGIC_SONG, TOADSTOOL_SONG, MINT_SONG, CRUSH_SONG, GOBLIN_SONG, EARTHQUAKE = 29, STOP}

const WAIT := 120.0                # rounds between the leader's remark and the command taking hold
const REMARK := 1                  # rounds until the remark is heard; measured once, in the original it is the sound that decides
const HELPER := 55                 # rounds a helper figure needs to bring an effect, used only when that figure is not in the data (helpers.gd)
const LASTING := 2                 # so many orders without an end are kept, and one with a time
const NO_COMMAND := {cost = 0, whom = 0, time = -1, forbids = 0x400, hits = []}  # for numbers that are none
const GOBLINS := [0xca, 0xe7]  # first and last person the Goblin Song works on
const FULL := 100.0  # gauge that Use Volty needs

static var commands := {}  # number -> price, whom, time, hits
static var known := {}             # number of a fighter -> word of the commands he knows, bit n = command n (battle/known.json of tools/export_known.py)

var me: PortFighter  # whose orders these are
var knows := -1                    # the word of the commands he knows himself; -1 = all, when nothing is known about him
var learned: Callable              # (command) -> bool: the leader has learned it; then his companions know it too (not in the original, where only the word counts)
var lasting: Array = []            # [order, about whom], the first is the one at hand
var timed: Array = []              # [order, about whom, rounds left]
var giving := -1                   # the command he is giving, -1 = none
var on: PortFighter                # to whom, null = all of his side
var about: PortFighter  # whom the command is about
var left := 0.0  # rounds until it takes hold
var changed := false               # the order at hand is another one: his script hears of it in the next round
var quakes := false                # the command earthquake is still at work
var _remark := 0  # rounds until the remark is heard
var said := -1                     # number of what he calls out with it, while that waits to be heard
var _coming: Array = []            # [rounds, whom, effect, value] that helpers are bringing
var missiles: PortMissiles         # where the helper figures live
var quake: PortHelpers.Quake  # the earthquake he has called
var songs: Array[PortHelpers.Song] = []      # helpers of his Black Magic Song on their way
var doubt := PortOrderDoubt.new()  # whether the player's fighter does what he was told


## Reads the table of commands (battle/commands.json) once.
static func read(folder: String) -> void:
	if not commands:
		var path := folder.path_join("battle/commands.json")
		if FileAccess.file_exists(path):
			commands = PortKnown.take(path)
		path = folder.path_join("battle/known.json")
		if FileAccess.file_exists(path):
			known = PortKnown.take(path)


## The row of a command: cost, whom it asks for, effects, helper; NO_COMMAND for an unknown number.
static func info(command: int) -> Dictionary:
	return commands.get(str(command), NO_COMMAND)


## Command_AsksWhom: whether the player has to choose somebody the command is about.
static func asks_whom(command: int) -> bool:
	return int(info(command)["whom"]) in [1, 2]


## The order he follows now, [] = none; the first of those that last.
func at_hand() -> Array:
	return lasting[0] if lasting else []


## Fighter_CannotCommand: busy with a hit, his ailment forbids it, or a link runs.
func cannot() -> bool:
	return me.state() in [7, 8, 9, 10, 11, 12] or not me.effects.lets(PortEffects.LETS_COMMAND) or me.link != null


## Fighter_CanCommand: nobody in the whole fight is giving one.
func can_command(all: Array) -> bool:
	if giving != -1 or quakes or cannot():
		return false
	return not all.any(func(f: PortFighter) -> bool: return f.orders != null and f.orders.giving != -1)


## Fighter_StartCommand: to one companion or to all (to = null). The whole price has to be in the gauge. false = not now.
func start(command: int, to: PortFighter, whom: PortFighter, all: Array) -> bool:
	if not can_command(all):
		return false
	var cost := me.effects.price(int(info(command)["cost"]))
	if me.gauge < int(info(command)["cost"]):            # the full price has to be there, even when less is taken
		return false
	me.gauge -= cost
	giving = command
	on = to
	about = whom
	left = WAIT
	_remark = REMARK
	said = -1
	if me.calls:                                         # what the others have not answered yet would talk into it
		for f: PortFighter in all:
			if f.side == me.side:
				for n: int in [PortCalls.YES, PortCalls.NO, PortCalls.NOTHING, PortCalls.NOT_NOW]:
					me.calls.take_back(f, n)
		var words := command + (PortCalls.TO_JACK if to and to.id == 1 else 0)
		if me.calls_out(words):
			said = words
	return true


## One round, after the script: the command being given, the orders he has, and what is on its way to him.
func tick(all: Array) -> void:
	if giving != -1:
		if on and not on.shown:                              # who has left the fight is named by no command (Fighter_MindForget): it is for all then
			on = null
		if about and not about.shown:
			about = null
		if cannot():
			_end()
		elif said >= 0 and me.calls and me.calls.waits(me, said):
			pass
		elif _remark > 0:
			_remark -= 1
		else:
			left -= 1
			if left <= 0:
				_works(all)
				_end()
	if quake and quake.tick(all, missiles, info(EARTHQUAKE)):
		quake = null
		quakes = false
	songs = songs.filter(func(s: PortHelpers.Song) -> bool: return not s.tick())
	doubt.tick(me, lasting, all)
	if doubt.over:                                       # BackupOrder_Doubt, CureOrder_Doubt: the friend has left the fight
		lasting = lasting.filter(func(o: Array) -> bool: return not is_same(o, doubt.over))
	_forget_the_gone()
	for o: Array in lasting.duplicate():                  # Attack Enemy is over when that one is defeated
		if o[0] == ATTACK_ENEMY and (o[1] == null or o[1].defeated):
			lasting.erase(o)
	for o: Array in timed.duplicate():
		o[2] -= 1
		if o[2] <= 0:
			timed.erase(o)
			_timed_ends()
	for c: Array in _coming.duplicate():
		c[0] -= 1
		if c[0] <= 0:
			_coming.erase(c)
			(c[1] as PortFighter).effects.start(c[2], me)
			(c[1] as PortFighter).effects.say_felt(me)


## Who is taken out of the fight is no longer named by any order: it stays and is about nobody, and his script looks for somebody else.
## Not yet at the defeat, while he still falls and fades (Fighter_BodyForget).
func _forget_the_gone() -> void:
	for o: Array in lasting + timed:
		if o[1] and not (o[1] as PortFighter).shown:
			o[1] = null


## The command is over or was broken off; if the leader still waits to call it out, he does not.
func _end() -> void:
	if said >= 0 and me.calls:
		me.calls.take_back(me, said)
	said = -1
	giving = -1
	on = null
	about = null


## Fighter_CommandWorks: everybody it is meant for gets the order; who refuses gets nothing of its effect either.
func _works(all: Array) -> void:
	var data := info(giving)
	var people: Array = [on] if on else all.filter(func(f: PortFighter) -> bool: return f.side == me.side and f.shown and not f.defeated)
	if not about:
		match int(data["whom"]):
			2:
				about = me
			3:
				about = me.target
	var took := []
	var answers := []
	people.shuffle()
	for f: PortFighter in people:
		var says := f.orders.take(giving, me, about) if f.orders else -1
		if says == 0:
			took.append(f)
			if f.told_command.is_valid():
				f.told_command.call()
		answers.append([f, says])
	_answer(answers)
	if giving == GOBLIN_SONG:
		took = took.filter(func(f: PortFighter) -> bool: return f.id >= GOBLINS[0] and f.id <= GOBLINS[1])
	elif giving == BLACK_MAGIC_SONG:
		took.erase(me)
	if giving in [13, 15, 16, 18, 20, 21, 22, 23, 24, 25, 26, 27]:       # a helper flies to each one, its touch gives the effects
		for f: PortFighter in took:
			if PortHelpers.send(missiles, me, giving, data, f):
				continue
			var song := PortHelpers.Song.begin(missiles, me, f, data) if giving == BLACK_MAGIC_SONG else null
			if song:
				songs.append(song)
				continue
			for h: Dictionary in data["hits"]:
				for e: Array in h["effects"]:
					_coming.append([HELPER, f, _of_command(e)])
	elif giving == EARTHQUAKE:
		quake = PortHelpers.Quake.new()
		quake.by = me
		quakes = true
	elif giving == STOP:                                 # hits everybody at once, his own side too
		for f: PortFighter in all.filter(func(f: PortFighter) -> bool: return f.shown and not f.defeated and not f.grab):      # one who holds somebody is spared
			for h: Dictionary in data["hits"]:
				for e: Array in h["effects"]:
					f.effects.start(_of_command(e))          # by nobody: the leader's luck does not help it


## One of them answers: rather a refusal than "I do not know how", rather that than yes.
func _answer(answers: Array) -> void:
	if not me.calls:
		return
	var best: Array = [null, 0, 0]
	for a: Array in answers:
		var how: Array = {0: [1, PortCalls.YES], -2: [2, PortCalls.NO], -3: [3, PortCalls.NOTHING], -4: [3, PortCalls.NOT_NOW]}.get(a[1], [0, 0])
		if a[0] != me and how[0] > best[1] and me.calls.can(a[0], PortCalls.YES):
			best = [a[0], how[0], how[1]]
	if not best[0]:
		return
	if me.calls.heard >= 0 and me.calls.row[0].kind == PortCalls.COMMAND:
		me.calls.end_heard()
	(best[0] as PortFighter).calls_out(best[2])


## An effect of a command in the form effects.gd takes: where it comes from in the upper bits, then its two numbers.
static func _of_command(e: Array) -> Array:
	return [PortEffects.COMMAND << 12 | int(e[0]) & 0xfff, e[1], e[2]]


## Whose word of known commands this is: that of fighter number `who`. Who has no word in his file of attacks knows none.
func is_of(who: int) -> void:
	if known:
		knows = int(known.get(str(who), 0))


## Whether he obeys this command when another gives it: his own word says so (AttackRequest_Take reads it from his
## file of attacks), or the leader has learned the command.
func knows_it(command: int) -> bool:
	return knows < 0 or (knows >> command & 1) == 1 or learned.is_valid() and learned.call(command)


## Fighter_Order: 0 = taken, -2 = he does not know it, -3 = not able, -4 = not now.
func take(command: int, giver: PortFighter, whom: PortFighter) -> int:
	if giver != me and not knows_it(command):
		return -2
	match command:
		CURE_FRIEND:
			if not PortBrain.mends_of(me, whom != me, false) & 1:      # for somebody else a move that gives HP to others, for himself one that gives him HP
				return -3
		USE_VOLTY:
			if not me.can_break_off():
				return -3
			if me.gauge < FULL:
				return -4
		LAST_RESORT:
			if float(me.values.record["hp"]) / me.values.most_hp() <= 0.3:
				return -4
	if int(info(command)["forbids"]) >> me.effects.ailment & 1 and me.effects.ailment:
		return -4
	var before := at_hand()
	_give(command, whom)
	var now := at_hand()
	if now and not is_same(before, now):
		changed = true
	return 0


## Orders_Add: the new one is at work in place of the last; the oldest goes when the list is full.
func _give(command: int, whom: PortFighter) -> void:
	var time := float(info(command)["time"])
	if time < 0:
		if lasting.size() >= LASTING:
			lasting.pop_back()
		lasting.push_front([command, whom])
	else:
		if timed:
			_timed_ends()
		timed = [[command, whom, time]]


## OrderBase_End: an order with a time is over or another takes its place, and with it goes everything commands have given him. What the new one gives comes later, with its helper.
func _timed_ends() -> void:
	me.effects.end_from(PortEffects.COMMAND)


## Fighter_OrderDone: this order is carried out, -1 = all of them.
func done(command: int) -> void:
	var before := at_hand()
	if command < 0:
		lasting = []
		if timed:
			_timed_ends()
		timed = []
	elif float(info(command)["time"]) < 0:
		lasting = lasting.filter(func(o: Array) -> bool: return o[0] != command)
	else:
		var stay := timed.filter(func(o: Array) -> bool: return o[0] != command)
		if stay.size() < timed.size():
			_timed_ends()
		timed = stay
	if before and not is_same(before, at_hand()):
		changed = true


## He comes back into the fight as a new fighter: he has no orders and gives none, and his script, which begins anew, hears of no change.
func forget() -> void:
	_end()
	done(-1)
	changed = false


## Fighters_KeepOrder: has this order at hand or with a time; 0 = has none.
func has(command: int) -> bool:
	var first := int(lasting[0][0]) if lasting else 0
	var second := int(timed[0][0]) if timed else 0
	if command == 0:
		return not first and not second
	return command in [first, second]


# --- the player's side: one function for each command of the menu; false = not now

## Command to one companion: attack the leader's enemy. True = the leader begins to call it.
func attack_enemy(to: PortFighter, all: Array) -> bool:
	return start(ATTACK_ENEMY, to, null, all)


## Command to one companion: cure `whom`.
func cure_friend(to: PortFighter, whom: PortFighter, all: Array) -> bool:
	return start(CURE_FRIEND, to, whom, all)


## Command to one companion: stay with `whom` and protect him.
func backup(to: PortFighter, whom: PortFighter, all: Array) -> bool:
	return start(BACKUP, to, whom, all)


## Command to one companion: draw the enemies upon himself.
func be_bait(to: PortFighter, all: Array) -> bool:
	return start(BE_BAIT, to, null, all)


## Command to one companion: keep away from the enemies.
func back_away(to: PortFighter, all: Array) -> bool:
	return start(BACK_AWAY, to, null, all)


## Command to one companion: lie down as if defeated.
func play_dead(to: PortFighter, all: Array) -> bool:
	return start(PLAY_DEAD, to, null, all)


## Command to one companion: attack without holding back.
func go_nuts(to: PortFighter, all: Array) -> bool:
	return start(GO_NUTS, to, null, all)


## Command to one companion: use his volty blow.
func use_volty(to: PortFighter, all: Array) -> bool:
	return start(USE_VOLTY, to, null, all)


## The same wild attack for the whole party.
func everyone_go_nuts(all: Array) -> bool:
	return start(EVERYONE_GO_NUTS, null, null, all)


## The commands for all with a price: Power Injection to Stop, by their numbers above.
func to_all(command: int, all: Array) -> bool:
	return start(command, null, null, all)
