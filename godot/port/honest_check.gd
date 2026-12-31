extends "res://port/story_check.gd"
## The story played by an honest player:  FIGHTS=1 -s port/honest_check.gd -- LIST SECONDS SIDE FILE     LIST = docs/scenes.csv of radiata-decomp
## Like story_check, but he walks through doors and up to people with the stick, waits for the hour or sleeps in his bed, and fights with the strength he has,
## led by "Battle control: Auto". What the scene list says is what he knows of the story. A lost fight ends the run; the next one begins where the game was kept.
## FILE.lost counts how often each fight was lost. HELP=n: from n defeats on he is as strong in that fight as in story_check, so that the way goes on.

const BED := 73                    # variable with the room he sleeps in
const SMITHS := [112, 165, 116, 130, 214]      # who sells weapons and armour: Warc, Vladimir, Camuse, Lunbar, Goo
const STATUE := 2215               # the statues one travels with
const LUPUS_GATE := 14             # number of the one at the Lupus Gate (1f4)
const LEARNS_STATUE := 0x1276      # flag: Jarvis has explained it and waits until Jack travels to the Lupus Gate
const SWITCHES := {"277": [0x281, "276", 100]}      # room behind something that has to be opened first: flag that it is open, room and area of the switch
const FRIENDS := [146, 283, 44, 63, 68]      # who becomes a friend by being talked to twice: Sunset, Astor, Aidan, Cosmo, Clive
const NEAR := 7                    # so many doors away he looks for friends
const BOARD := 100                 # area of the board in the guild hall where one says who comes along
const HEALS := [22, 23]            # effects of things that give back HP
const PILLS := 852                 # Recovery Pills, 200 dagols
const STOCK := 6                   # so many of them he likes to have
## What a player does for each job of the guild (docs/quests.csv of radiata-decomp), again and again until the job is done: way as in the list of scenes,
## "examine AREA in ROOM", or "hunt CREATURE in ROOMS from HOUR to HOUR".
const JOBS := {      # the easy ones first (rank D, D, C, B, B)
	14: ["enter room 214 ", "enter room 14 ", "enter room 22 ", "enter room 21 ", "enter room 23 ", "enter room 214 "],
	1: ["talk to (51)"],                  # "speak to" is a kick in the list of scenes
	2: ["door 3 of room 25c ", "hunt 1001 in ed ee ef from 7 to 19", "door 3 of room 25c "],
	15: ["enter room 7 "],
	4: ["examine 106 in 29c", "floor area 100 of room 14c ", "enter room 15c ", "examine 205 in 15c"],
}
const INVITED := 0x7c7             # flag: the invitation to the ball is on its way (512.1); the next one: it lies at home
const WAKES := 2                   # answer "sleep" of the bed's question: save, sleep, cancel

var legs := PortWalker.new()       # moves him
var lost := {}                     # who was fought -> [lost, won]
var _enemies := ""                 # who is fought now
var _idle := 0                     # calls of _tick without a round played
var _rounds_then := 0              # rounds at the last of them
var _only_saves := false           # the bed has offered no sleep
var _shops_from := 0               # clock from which he looks at the shops again
var _smith_shut := -1              # scenes played when he could not get to the smith; the next one may have opened the way
var _rest_from := 0                 # clock from which he goes home to rest again
var _met := 0                      # fights so far
var _statues := 0                  # tries with the statue
var _supplies_from := 0            # the same for Recovery Pills
var _wanted := -1                  # at the counter: the job he takes, 0 = the first; -1 = he is not there
var _unused := 0                   # rounds since a door is in use that nobody uses
var _said: Array = []              # the flags that were on when it was last said
var _steps: Array = []              # his last steps in this room, for _watch_ground
var _steps_in := ""                 # the room they belong to
var _closed := 0                    # rounds he has stood on closed ground with nothing leading him
var _out := 0                      # days he has gone out for the invitation
var _went_on := 0                  # job of the saved game that he has gone on with
var _no_way := ""                   # why the step of the job before did not get there: twice the same, and he gives up
var _first := false                # he answers questions with the first answer
var _sellers: Array = []           # who sells Recovery Pills; found out once
var _called := 0                   # tries to get friends to come along
var _answers: Array = []           # lines he takes at the next questions, in this order; empty = as usual
var _replied := 0                  # the last of them, for as long as its question is up
var _replied_to := ""              # that question
var _bed := false                  # the next question is the bed's
var _night_from := 0               # day before the night


## Everything as strong as it is; the defeats of earlier runs are read.
func _initialize() -> void:
	OS.set_environment("WEAK", "1")
	Engine.time_scale = 20                               # only for the dark between two rooms, which counts real time
	var args := OS.get_cmdline_user_args()
	if args.size() > 3:
		lost = kept(args[3] + ".lost")
	legs.tick = _tick
	Room.bare = true                                     # nothing is looked at: rooms without pictures load and run much faster
	super()


## A saved game of the player's kind, too: it has no list of scenes that were played.
func _load(path: String) -> void:
	var d := PortSave.read_file(path)
	if not d or not d.has("state"):
		super(path)
		return
	var old := field
	field = PortSave.go_on(root, d, old.data, old.mods, old)
	_quiet()


## Notes his steps in this room and tells them once he has stood for two seconds on closed ground (kind c3) with nothing leading him: from there no stick takes him away.
func _watch_ground() -> void:
	if field.room.id != _steps_in:
		_steps_in = field.room.id
		_steps.clear()
	if not _steps or field.jack.at.distance_to(_steps[-1][0]) > 12:
		_steps.append([field.jack.at, field._led, field.state.flags[9], field.state.flags[0x63], field.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind == 3).map(func(r: PortScripts.Run) -> Array: return [r.number, r.who, r.pc])])
		if _steps.size() > 60:
			_steps.pop_front()
	_closed = _closed + 1 if field.ground.word >= 0 and field.ground.word & 255 == 0xc3 and not field._led and not field.fight else 0
	if _closed == 120:
		print("CAUGHT on closed ground in %s at %s; the way there [place, led, flag 9, flag 63, door scripts]:" % [field.room.id, field.jack.at])
		for x: Array in _steps:
			print("   ", x)


## One round of walking about. Fights on the way are fought here. true = a scene has begun or the time is over.
func _tick() -> bool:
	_watch_ground()
	legs.field = field
	_idle = _idle + 1 if rounds == _rounds_then else 0
	_rounds_then = rounds
	if _idle in [3000, 200000]:                          # somebody asks and asks, and nothing is played
		print("      THE ROBOT LOOPS: busy %s, in %s" % [field._busy, field.room.id])
		print_stack()
	while field._busy:                                   # before the time is looked at. The way through a door and the dark behind it are rounds of the game: a robot that does not play them stands in the door for ever
		_step()
		rounds += 1
		if rounds % 60 == 0:
			await process_frame
		if not field._busy or field.fight or field.people.days.fighting:
			return false
	if Time.get_ticks_msec() - began > time:
		return true
	var m := field.people.message
	if m.up and m._pages:
		legs.heard = str(m._pages[m._page]["text"]).replace("\n", " ")
	if field.state.rounds % 6 == 0:
		if m.up:
			if m._choices():
				var only := _bed and m._choices() == 2 and str(m._pages[m._page]["text"]).begins_with("Save")
				_only_saves = _only_saves or only            # Fort Helencia and others: save or cancel, no sleep (scene 800.5 has a list of the rooms with all three)
				m._choice = (WAKES if m._choices() > 2 else 1) if _bed and not only else m._choices()
				if _wanted >= 0 and field.people._jobs_shown:
					m._choice = maxi(field.people._jobs.find(_wanted), 0) + 1
				elif not _bed and _reply(m):
					m._choice = clampi(_replied, 1, m._choices())
				elif _wanted >= 0 or _first:                 # "is it about work?" and "will you do it?"
					m._choice = 1      # at the bed: sleep, then yes; else he says no
			field._talk = true
		elif field.people.plate and field.people.plate.up:
			field._kick = true
	if field.page is PortPartyPage:
		_who_comes(field.page)
	_step()
	_doors_in_use()
	rounds += 1
	if rounds % 60 == 0:                                 # the engine clears away the sounds that are over once in a frame, each by a search through all of them
		await process_frame
	if field.fight or field.people.days.fighting or field.people.days.night and not _bed:      # a fight on the way: he is in its room already, so nobody must see him before it is over
		var hand := field.hand
		field.hand = Vector2.ZERO
		var had := done.size()
		if not await _play():
			return true
		_heal()
		if _weak() and field.state.clock >= _rest_from:      # he goes no further like that; _next sends him to bed
			return true
		field.hand = hand
		return done.size() > had
	return _scene_runs()


## Has he an answer of his own to this question? Then it is in _replied.
func _reply(m: PortMessage) -> bool:
	var asked := "%d %d %s" % [m.speaker(), m._choices(), m._pages[m._page]["text"]]
	if asked != _replied_to:
		_replied_to = asked
		_replied = _answers.pop_front() if _answers else 0
		print("        question of %d with %d lines, answer %s" % [m.speaker(), m._choices(), _replied if _replied else "as usual"])
	return _replied > 0


## In the scenes of the guild's jobs (400 to 417) he says yes: at the bookshelf of 403.1 a no leaves the password unread, and nothing begins at the gate of 14c.
func _choose() -> void:
	super()
	if field.people.scene >= 400 and field.people.scene <= 417 and field.people.message.up and field.people.message._choices():
		field.people.message._choice = 1
		field._talk_way = 0


## A scene of the story runs; the questions at the bed are one too (800), but not while he goes to sleep.
func _scene_runs() -> bool:
	return field.people.scripts.running(1, -1) != null and not (_bed and field.people.scene == PortPeople.SLEEP_SCENE)


## Rounds of standing about.
func _wait(n: int) -> bool:
	legs.let_go()
	for i in n:
		if await _tick():
			return true
	return false


## What to do next, as in story_check; the walker needs to know the field, which is a new one after loading.
func _next() -> bool:
	legs.field = field
	if field.state.flags[LEARNS_STATUE] and _statues < 5:
		_statues += 1
		if await _statue(LUPUS_GATE):
			return true
	_heal()
	if _weak() and field.state.clock >= _rest_from and not field.state.flags[0]:
		_rest_from = field.state.clock + 6 * PortState.HOUR
		failed.clear()                                   # the way he was on has not been tried to its end
		print("      %d HP left: home to bed, day %d %s" % [PortRecords.of(field.state, field.data, field.state.leads)["hp"], field.state.clock / PortState.DAY, field.state.hour_text()])
		if await _sleep():
			return true
	if (field.state.vars[19] == 0 or _beaten()) and (await _outfit() or await _supplies() or await _company()):
		return true
	if field.state.flags[INVITED] and field.state.flag(0x698, 3) == 0 and _out < 4:      # the letter comes while he is out by day
		_out += 1
		await _night(8)
		if await legs.to_room("1f5"):
			await _wait(1200)
		print("out by day: %s, the letter is there: %d" % [field.state.hour_text(), field.state.flags[INVITED + 1]])
	if JOBS.has(field.state.vars[19]) and _went_on != field.state.vars[19]:      # taken before the game was saved
		_went_on = field.state.vars[19]
		await _job()
		await _desk()
		return true
	return await super()


## Uses things that give back HP, after every fight on the way and before the next step of the story, for everybody of the party below half, as long as there are any: the pages of the menu are left out, their rules are used.
func _heal() -> void:
	for p: Array in field.state.party:
		var r := PortRecords.of(field.state, field.data, p[0])
		while r and int(r["hp"]) < PortRecords.most_hp(r) / 2:
			var n := _healing(false)
			if n < 0 or not PortUse.helps(field.state, field.data, p[0], n) or not PortUse.use(field.state, field.data, [p[0]], n):
				break
			print("      %s for %d: HP %d" % [PortBag.thing(field.data, n).name, p[0], r["hp"]])


## Whether whoever is led has less than two fifths of his HP.
func _weak() -> bool:
	var r := PortRecords.of(field.state, field.data, field.state.leads)
	return r and int(r["hp"]) * 5 < PortRecords.most_hp(r) * 2


## The weakest thing in his bag that gives back HP and can be used now; -1 = none.
func _healing(fighting: bool) -> int:
	var best := -1
	for n: int in field.state.things.get(field.state.leads, {}):
		var t := PortBag.thing(field.data, n)
		if int(t.get("effect", 0)) & 0xfff in HEALS and PortUse.can(field.state, field.data, n, fighting) and (best < 0 or int(t.whole) < int(PortBag.thing(field.data, best).whole)):
			best = n
	return best


## In a fight: once a second he looks who of his side has less than 45 percent of his HP, and gives him something. As the menu of the fight does it.
func _help() -> void:
	if not PortFightMenu.may_open(field):
		return
	var n := _healing(true)
	if n < 0:
		return
	var worst: PortFight.Fighter = null
	for f in field.fight.fighters:
		if f.side == 0 and f.actor.shown and not f.actor.defeated and _share(f) < (_share(worst) if worst else 0.45):
			worst = f
	if worst:
		field.fight.thing = PortFightThing.open(field.fight, n, field.fight.led.actor, worst.actor)
		if field.fight.thing:
			PortFightMenu.take_out(field.state, field.fight.data, n)
			print("       %s for %d with %d HP" % [PortBag.thing(field.data, n).name, worst.id & 0xffff, worst.values.record["hp"]])


## HP he has left, 0 to 1.
func _share(f: PortFight.Fighter) -> float:
	return float(f.values.record["hp"]) / maxf(f.values.most_hp(), 1)


## Recovery Pills up to STOCK, for what weapons and clothes have left of his money, from whoever sells them and can be reached; asked for with the other shopping. true = a scene has begun.
func _supplies() -> bool:
	if _count_of(PILLS) >= STOCK / 2 or field.state.clock < _supplies_from or field.state.flags[0]:
		return false
	_supplies_from = field.state.clock + PortState.DAY / 4
	if not _sellers:
		for one: PortPeople.One in field.people.ones.values():
			if one.id < PortRecords.PEOPLE and PortGoods.lines(field.state, field.data, PortGoods.BUY, one.id, 1).any(func(l: Dictionary) -> bool: return l.thing == PILLS):
				_sellers.append(one.id)
		print("      Recovery Pills are sold by ", _sellers)
	for who: int in _sellers:
		var one: PortPeople.One = field.people.ones[who]
		var id := "%x" % one.room
		if not one.room or one.room == PortPeople.NOWHERE or not legs.plan(id) and id != field.room.id:
			continue
		var line: Dictionary = PortGoods.lines(field.state, field.data, PortGoods.BUY, who, 1).filter(func(l: Dictionary) -> bool: return l.thing == PILLS)[0]
		var many := mini(STOCK - _count_of(PILLS), PortGoods.money(field.state, field.data, 1) / int(line.price))
		if many < 1:
			return false
		if not await legs.to_room(id) or not one.actor:
			if _scene_runs():
				return true
			continue
		var how := await legs.speak(one)
		if how == 1:
			return true
		if how == 0:
			PortGoods.trade(field.state, field.data, PortGoods.BUY, who, 1, line, many)
			print("      %d Recovery Pills from %d in %s; %d dagols left" % [_count_of(PILLS), who, id, PortGoods.money(field.state, field.data, 1)])
			return false
	return false


## How many of this thing Jack has.
func _count_of(n: int) -> int:
	return int(field.state.things.get(1, {}).get(n, 0))


## Has he lost to somebody he has not beaten since? Then he looks for better things and friends first, with a job in hand too.
func _beaten() -> bool:
	return lost.values().any(func(x: Array) -> bool: return int(x[0]) > 0 and int(x[1]) == 0)


## Weapons and clothes he has but does not wear, as lines of the page for selling, the cheapest first.
func _old_things() -> Array:
	var out := PortGoods.lines(field.state, field.data, PortGoods.SELL, 1, 1).filter(func(l: Dictionary) -> bool: return not l.worn and l.price > 0 and int(PortBag.thing(field.data, l.thing).get("kind", 0)) in [1, 2])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.price < b.price)
	return out


## Can he pay for this, if need be with what his old things bring?
func _can_have(line: Dictionary) -> bool:
	if PortGoods.refuses(field.state, field.data, 1, line) == 0:
		return true
	var more: int = _old_things().reduce(func(sum: int, l: Dictionary) -> int: return sum + l.price, 0)
	return PortBag.has_room(field.state, field.data, 1, line.thing) and line.price <= PortGoods.money(field.state, field.data, 1) + more


## Sells old things until he has the price.
func _sell_for(price: int) -> void:
	for l: Dictionary in _old_things():
		if PortGoods.money(field.state, field.data, 1) >= price:
			return
		PortGoods.trade(field.state, field.data, PortGoods.SELL, 1, 1, l, 1)
		print("      sold: %s for %d" % [PortBag.thing(field.data, l.thing).name, l.price])


## After a defeat he does not go alone again: he wins friends over with a word and takes them along at the board of the guild. true = a scene has begun.
func _company() -> bool:
	if not _beaten() or _called > 1 or field.state.party.size() >= PortPartyChoice.PLACES or not field.state.flags[0x3f5]:
		return false
	_called += 1
	for who: int in FRIENDS:
		var one: PortPeople.One = field.people.ones[who]
		if legs.plan("%x" % one.room).size() > NEAR:      # not through the wilderness for a friend, alone as he is
			continue
		for i in 3:                                      # the first word is only an introduction
			if PortRecords.value(field.state, field.data, who, PortPartyChoice.FRIEND) or not one.room or one.room == PortPeople.NOWHERE:
				break
			if not await legs.to_room("%x" % one.room) or not one.actor or await legs.speak(one) == 1:
				if _scene_runs():
					return true
				break
		print("      %d is %sa friend, room %x: %s" % [who, "" if PortRecords.value(field.state, field.data, who, PortPartyChoice.FRIEND) else "not ", one.room, legs.why])
	if not await legs.to_room("1f8"):
		return _scene_runs()
	field.set_meta("pages", true)
	await _examine(BOARD)
	field.set_meta("pages", false)
	print("      who comes along: %s" % [field.state.party.map(func(p: Array) -> int: return p[0])])
	return _scene_runs()


## At the list of friends: the highest levels onto the free places, then the end.
func _who_comes(p: PortPartyPage) -> void:
	if p.above:
		p.act("yes")
	elif p.asked:
		if p.who() == 0 or p.choice.is_in(p.who()):
			p.act("down")
		else:
			p.act("yes")
	elif p.choice.draft.size() < PortPartyChoice.PLACES and p.choice.lines.any(func(who: int) -> bool: return who != 0 and not p.choice.is_in(who)):
		p.act("yes")
	else:
		p.act("no")


## What there is to do for job n; empty = he does not know.
func _steps_of(n: int) -> Array:
	return JOBS.get(n, [])


## Does the job he has taken: all its steps, twice if need be; the scenes that begin on the way are played. What he cannot do stays undone and is told.
func _job() -> void:
	var n: int = field.state.vars[19]
	if not _steps_of(n):
		print("   job %d: he does not know how" % n)
		return super()
	for i in 2:
		for way: String in _steps_of(n):
			print("   job %d: %s, HP %s, day %d %s" % [n, way, PortRecords.of(field.state, field.data, 1)["hp"], field.state.clock / PortState.DAY, field.state.hour_text()])
			var had := done.size()
			_no_way = ""
			_heal()
			if _kept and not _scene_runs() and not field.state.flags[0]:      # the game can be saved anywhere
				_save(_kept)
			_first = true
			if way.begins_with("hunt"):
				await _hunt(int(way.get_slice(" ", 1)), way.get_slice(" in ", 1).get_slice(" from", 0).split(" "), int(way.get_slice("from ", 1).get_slice(" ", 0)), int(way.get_slice(" to ", 1)))
			elif way.begins_with("examine"):
				if await legs.to_room(way.get_slice(" in ", 1)):
					await _examine(int(way.get_slice(" ", 1)))
			else:
				legs.why = ""
				await _do(way, "")
				var place := way.get_slice("room ", 1).get_slice(" ", 0)
				for more in 40:                      # fights on the road and scenes that lead elsewhere come between
					while _scene_runs() or field.fight:
						if not await _play():
							return
					if legs.why and legs.why == _no_way or field.room.id == place or done.size() > had or field.state.vars[20] == n or Time.get_ticks_msec() - began > time:
						break
					_no_way = legs.why
					_heal()
					legs.why = ""
					await _do(way, "")
			legs.seeks = 0
			_first = false
			while _scene_runs() or field.fight:
				if not await _play():
					return
			if field.state.vars[20] == n:
				print("   JOB %d IS DONE" % n)
				return
			if Time.get_ticks_msec() - began > time:
				print("   JOB %d: TIME OVER" % n)
				return
	print("   JOB %d IS NOT DONE: %s" % [n, legs.why])


## Looks for a creature in these rooms and walks into it; one fight won is enough.
func _hunt(kind: int, rooms: Array, from: int, to: int) -> void:
	if field.state.second() / PortState.HOUR >= to - 1 or field.state.second() / PortState.HOUR < from:
		await _night(from)
	legs.seeks = kind
	for id: String in rooms:
		if not await legs.to_room(id):
			print("      ", legs.why)
			if _scene_runs():
				return
			continue
		for one: PortPeople.One in field.people.ones.values():
			if one.id & 0xffff == kind and one.actor and one.actor.shown:
				await legs.go(one.actor.at, 60, 0, func() -> Vector3: return one.actor.at if one.actor else Vector3.INF)
				if str(kind) in _enemies and int(lost.get(_enemies, [0, 0])[1]) > 0:
					print("      fought %s in %s" % [_enemies, id])
					return
		print("      no %d met in %s" % [kind, id])


## Kicks the statue of this room and travels to another one (scene 800.4). The map does not open without a window, so its answer is given here: the number
## of the statue + 2, as the map gives it (PortMap). true = he is in another room or a scene runs.
func _statue(to: int) -> bool:
	var here := field.room.id
	for one: PortPeople.One in field.people.ones.values():
		if one.id & 0xffff == STATUE and one.actor:
			print("to the statue in %s, day %d %s" % [here, field.state.clock / PortState.DAY, field.state.hour_text()])
			var choose := func(_from: int) -> void: field.people._windows[18] = to + 2
			field.people.travelling.connect(choose, CONNECT_ONE_SHOT)
			var how := await legs.speak(one, true)
			for i in 1500:
				if field.room.id != here or how == 1 and i > 1200:
					return true
				if how == 1:
					if not await _play():
						return true
				elif await _tick():
					how = 1
			if field.people.travelling.is_connected(choose):
				field.people.travelling.disconnect(choose)
			print("      the statue does not carry him: ", legs.why)
			return false
	return false


## What this weapon or armour would add to Jack's attack or defence, by the page of the shop (PortShopPage.compared). 0 for all other things.
func _gain(n: int) -> int:
	var kind := int(PortBag.thing(field.data, n).get("kind", 0))
	if not kind in [1, 2]:
		return 0
	var v := PortMenu.values_of(field.state, field.data, 1)
	var had := v.attack if kind == 1 else v.defence
	var worn := field.state.worn_by(1).filter(func(x: int) -> bool: return int(PortBag.thing(field.data, x).get("kind", 0)) != kind)
	worn.append(n)
	PortMenu.try_on(v, field.data, worn, field.state.clock)
	return (v.attack if kind == 1 else v.defence) - had


## Better weapons and clothes for the money he has earned: on foot to the smith who sells the best he can pay, a word with him, then the trade by the shop's own rules
## (the page itself is left out: without a window it does not open). Asked for once in half a day (again after the next scene when a door was shut), and only for a gain that is worth the way.
func _outfit() -> bool:
	if field.state.clock < _shops_from and _smith_shut in [-1, done.size()] or field.state.flags[0] or not PortRecords.of(field.state, field.data, 1):
		return false
	_shops_from = field.state.clock + PortState.DAY / 2
	_smith_shut = -1
	for kind: int in [1, 2]:
		var best := {}
		var from: PortPeople.One = null
		for who: int in SMITHS:
			var one: PortPeople.One = field.people.ones.get(who)
			if not one or not one.room or one.room == PortPeople.NOWHERE or not legs.plan("%x" % one.room) and "%x" % one.room != field.room.id:
				continue
			for line: Dictionary in PortGoods.lines(field.state, field.data, PortGoods.BUY, who, 1):
				if int(PortBag.thing(field.data, line.thing).get("kind", 0)) == kind and _can_have(line):
					var gain := _gain(line.thing)
					if gain > maxi(best.get("gain", 0), 4):
						best = {gain = gain, line = line, who = who}
						from = one
		if not best:
			continue
		var name_of: String = PortBag.thing(field.data, best.line.thing).name
		print("shopping: %s for %d dagols of %d, +%d, from %d in %x, day %d %s" % [name_of, best.line.price, PortGoods.money(field.state, field.data, 1), best.gain, best.who, from.room, field.state.clock / PortState.DAY, field.state.hour_text()])
		var fights := _met
		if not await legs.to_room("%x" % from.room) or not from.actor:
			if _scene_runs() or _met > fights:             # held up on the way: he tries again as soon as he can
				_shops_from = field.state.clock + PortState.HOUR / 4
			if _scene_runs():
				return true
			print("      not at the shop: ", legs.why)
			_smith_shut = done.size()
			continue
		var how := await legs.speak(from)
		if how == 1:
			return true
		if how:
			print("      the seller is not reached: ", legs.why)
			continue
		_sell_for(best.line.price)
		PortGoods.trade(field.state, field.data, PortGoods.BUY, best.who, 1, best.line, 1)
		PortGoods.put_on(field.people.days, 1, best.line.thing)
		print("      bought and worn; %d dagols left" % PortGoods.money(field.state, field.data, 1))
	return false


## The computer leads Jack; the last defeats decide whether he gets help.
func _fights(i: int) -> void:
	if field.fight and not _in_fight:
		_met += 1
		var kinds := {}                                  # how many there are does not matter for the count
		for f in field.fight.fighters:
			if f.side != 0:
				kinds["%d" % (f.id & 0xffff)] = true
		var names := kinds.keys()
		names.sort()
		_enemies = ",".join(names)
		var helped := int(lost.get(_enemies, [0, 0])[0]) >= int(OS.get_environment("HELP")) if OS.has_environment("HELP") else false
		if helped:
			OS.unset_environment("WEAK")
			print("     HELPED against ", _enemies)
		else:
			OS.set_environment("WEAK", "1")
		if not int(field.people.days.fight.get("scene", 1)) in PortFightScene.LESSONS:
			field.fight.played.set_auto(true, true)
		for f in field.fight.fighters:
			print("       %d:%d level %d, HP %d of %d, attack %d, defence %d" % [f.id & 0xffff, f.side, int(f.values.record.get("level", 0)), int(f.values.record["hp"]), f.values.most_hp(), f.values.attack, f.values.defence])
	if field.fight and not field.showing and i % 60 == 0:
		_help()
	var was := _in_fight
	super(i)
	if was and not _in_fight:
		_count(1)
	if field._lost and _enemies:
		_count(0)
		print("     LOST against %s after %.0f s" % [_enemies, _fought / 60.0])
		_enemies = ""
		time = 0


## Notes a defeat (0) or an end that let the story go on (1).
func _count(how: int) -> void:
	if not _enemies:
		return
	var x: Array = lost.get(_enemies, [0, 0])
	x[how] = int(x[how]) + 1
	lost[_enemies] = x
	if _kept:
		keep(_kept + ".lost", lost)


## Goes to the room he sleeps in, onto the floor beside the bed, and asks for the night. true = a scene has begun, or he has slept.
func _sleep() -> bool:
	var id := "%x" % field.state.vars[BED]
	var day := field.state.clock / PortState.DAY
	if not await legs.to_room(id):
		print("      no way to his bed in %s: %s" % [id, legs.why])
		return false
	if field.people.scripts.running(1, -1):
		return true
	if field.room.id != id:
		return false
	for n: String in field.people.scripts_of_room(field.people.room):
		var words: Array = field.people.scripts_of_room(field.people.room)[n]
		if not PortPeople.SLEEP_SCENE in words.map(func(w: float) -> int: return int(w)) or not legs.places(int(n), true):
			continue
		var how := await legs.onto(int(n))
		if how == 1:
			return true
		if how:
			print("      not at his bed in %s: %s" % [id, legs.why])
			continue
		for side_ in 8:                                  # the bed asks which way he looks
			if not legs.stands_on(int(n)) and await legs.onto(int(n)) == 1:
				return true
			if await legs.face(side_ * TAU / 8):
				return true
			if OS.has_environment("DOORS"):
				print("        bed %s: at %s, looks %.2f, on it %s, runs %s" % [n, field.jack.at, field.jack.heading, legs.stands_on(int(n)), field.people.scripts.runs.map(func(x: PortScripts.Run) -> String: return "%d.%d@%d" % [x.kind, x.number, x.pc])])
			_bed = true
			field._talk = true
			for i in 3000:
				if await _tick():
					_bed = false
					print("      slept in %s, and a scene begins: day %d %s" % [id, field.state.clock / PortState.DAY, field.state.hour_text()])
					return true
				if i > 20 and not field.people.scripts.running(1, -1) and not field.state.flags[0] and not field.people.days.night:
					break
			_bed = false
			if _only_saves:
				_only_saves = false
				print("      in %s one can save, not sleep" % id)
				return false
			if field.state.clock / PortState.DAY != day or field.people.scripts.running(1, -1):
				print("      slept in %s: day %d %s" % [id, field.state.clock / PortState.DAY, field.state.hour_text()])
				return true
	print("      the bed of %s does not take him: at %s, areas %x" % [id, field.jack.at, field.ground.event])
	return false


## Waits until it is this hour; if it is later than that, he sleeps first.
func _night(hour: int) -> void:
	if field.state.second() / PortState.HOUR >= hour + 6:
		await _sleep()
	while field.state.second() / PortState.HOUR < hour:
		if await _wait(600):
			return


## A day passes: to bed, and up again.
func _pass_day() -> void:
	if not await _sleep():
		await _wait(3600)


## On foot.
func _to_room(id: String) -> void:
	if not await legs.to_room(id):
		print("      ", legs.why)



## Says when a door says it is in use (flags 1 to 1f) though no script of the room, of a door or of a scene has run for two seconds: such a door stays dead.
func _doors_in_use() -> void:
	if field._busy or field.fight or field.state.flags.slice(1, 0x20).count(1) == 0 or field.people.scripts.running(3, -1) or field.people.scripts.running(1, -1):
		_unused = 0
		return
	_unused += 1
	if _unused == 120:
		var on := range(1, 0x20).filter(func(f: int) -> bool: return field.state.flags[f] != 0)
		if on != _said:
			print("      LEFT ON: flags %s in %s at %s, no door is used" % [on, field.room.id, field.state.hour_text()])
			_said = on


## To Thanos behind his counter on foot, and through his questions: job `wanted`, else the first of the list.
func _desk(wanted := 0) -> void:
	await _to_room("1f8")
	var him: PortPeople.One = field.people.ones.get(32)
	if field.room.id != "1f8" or not him or not him.actor:
		print("      Thanos is not there at %s: %s" % [field.state.hour_text(), legs.why])
		await _wait(3600)
		return
	_wanted = wanted
	if not wanted:
		for n: int in JOBS:                              # those he can do
			if n in field.people.days.jobs():
				_wanted = n
				break
	var how := await legs.speak(him)
	_wanted = -1
	if how:
		print("      not at the counter: ", legs.why)


## Stands on area n of the events and examines what is there, turning until something answers; what lies on closed ground he kicks. true = something has.
func _examine(n: int) -> bool:
	if not legs.places(n, true):
		if await legs.strike(n) != 1:
			print("      area %d is not kicked: %s" % [n, legs.why])
			return false
		for j in 1200:                                   # its script may go over into a scene
			if await _tick() or not field.people.scripts.running(3, n) and not field.state.flags[0]:
				break
		return true
	if await legs.onto(n) == 2:
		print("      area %d is not reached: %s" % [n, legs.why])
		return false
	for i in 8:
		if await legs.face(i * TAU / 8):
			return true
		field._talk = true
		for j in 10:
			if await _tick():
				return true
		if field.state.flags[0]:                         # Jack does it by himself now
			for j in 1200:
				if await _tick() or not field.state.flags[0]:
					break
			return true
	return false


## Does what the list says begins a scene, as a player would.
func _do(way: String, wanted: String) -> bool:
	var place := way.get_slice("room ", 1).get_slice(" ", 0) if "room " in way else ""
	print("      in %s, day %d %s: %s" % [field.room.id, field.state.clock / PortState.DAY, field.state.hour_text(), way.left(60)])
	if place:
		if SWITCHES.has(place) and not field.state.flags[SWITCHES[place][0]] and await legs.to_room(SWITCHES[place][1]):
			if await _examine(SWITCHES[place][2]):
				print("      he has worked the switch in ", field.room.id)
		if not await legs.to_room(place):
			print("   NOT REACHED: ", legs.why)
			return false
		if field.people.scripts.running(1, -1):
			return true
		if field.room.id != place:                       # a fight on the road came between; the list is asked again
			print("      on the way in ", field.room.id)
			return true
	if way.begins_with("door"):
		var how := await legs.door(int(way.get_slice(" ", 1)))
		if how == 1 or field.people.scripts.running(1, -1):
			return true
		if how == 0:
			print("   the door stays shut: ", legs.why)
		elif how == 2:
			print("   NOT REACHED: ", legs.why)
	elif way.begins_with("floor area"):
		var there := await legs.onto(int(way.get_slice(" ", 2)))
		if there == 0 and not await _wait(60) and not field.people.scripts.running(1, -1):       # some answer only to a kick, from beside them
			print("   he %s area %s at %v and nothing begins, he kicks it" % ["stands on" if legs.stands_on(int(way.get_slice(" ", 2))) else "is beside", way.get_slice(" ", 2), field.jack.at])
			there = await legs.strike(int(way.get_slice(" ", 2)))
		if there == 2:
			print("   NOT REACHED: ", legs.why)
	elif way.begins_with("talk to") or way.begins_with("speak to"):
		var who := int(way.get_slice("(", 1))
		for hour in 24:                                  # he is somewhere at some hour
			var one: PortPeople.One = field.people.ones.get(who)
			if one and one.room != PortPeople.NOWHERE and one.room:
				if await legs.to_room("%x" % one.room):
					if field.people.scripts.running(1, -1):
						return true
					if one.actor:
						var how := await legs.speak(one, way.begins_with("speak"))
						if how == 1:
							return field.people.scripts.running(1, -1) != null
						if how == 0:
							break
			print("      %d is not to be had at %s (room %x): %s" % [who, field.state.hour_text(), one.room if one else 0, legs.why])
			if await _wait(3600):
				return field.people.scripts.running(1, -1) != null
	elif way.begins_with("story director"):
		for i in 5:
			if await _sleep() and field.people.scripts.running(1, -1):
				return true
			if await _wait(200):
				return true
			for hour in 16:                              # some come at an hour of the day
				if await _wait(3600):
					return true
	if field.people.scripts.running(1, -1) or await _wait(200):
		return field.people.scripts.running(1, -1) != null
	print("   does not begin (in room %s, %s)" % [field.room.id, field.state.hour_text()])
	return false
