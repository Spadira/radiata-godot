extends "res://port/honest_check.gd"
## Friends who take several steps or days, won as a player wins them: on foot out of a saved game of the story robot, through the doors, at the hours at which they can be met, and with nights slept in Jack's bed.
##   HELP=0 FIGHTS=1 -s port/friends_run_check.gd -- LIST SECONDS SIDE FILE WHO,WHO..     LIST = docs/scenes.csv of radiata-decomp; FILE is only read. SECONDS is for all of them together
## A number above 1000 is another way for the same person, 1083 for 83.
## recruit_check.gd goes the same ways with the clock set by hand. Here nothing is set but Jack's level, which has to be near that of the friend, his money, and the thing "get" puts into his bag;
## each is told. HELP=0: he wins every fight. "WRONG" = a step cannot be done, or he is no friend at the end; a word too early, "not yet", is right.

## name, then steps: talk WHO FROM-TO [ROOM] [: answers], kick WHO FROM-TO [ROOM], look AREA ROOM FROM-TO, take THING ROOM (it lies there), get THING, door N yes (or no: whether it lets him through from where he stands), won (the rest is tried once he is a friend), with WHO.. (they are friends and in the party), sleep, not (he must be no friend yet), beaten (the next fight is lost), go ROOM FROM-TO,
## later (the rest is done in another run, with LATER=1, when the story has gone on; KEEP=FILE keeps the state for it).
## The hours are those of recruiting.csv of radiata-decomp; 0-24 = whenever he can be reached.
const WAYS := {
	50: ["Johan, five days", "talk 50 0-24", "talk 50 0-24", "talk 50 0-24", "sleep", "talk 50 0-24", "sleep", "talk 50 0-24", "sleep", "talk 50 0-24", "not", "sleep", "talk 50 0-24"],
	48: ["Ernest, a record lent", "talk 48 0-24", "get 750", "talk 48 0-24 : 750", "sleep", "talk 48 0-24", "not", "get 760", "talk 48 0-24 : 760", "not", "sleep", "talk 48 0-24"],
	22: ["Aldo, a book given", "talk 22 0-24", "talk 22 0-24", "not", "get 787", "talk 22 0-24"],
	77: ["Alba, two duels, one of them lost", "talk 77 0-24", "beaten", "talk 77 0-24", "talk 77 0-24", "not", "sleep", "talk 77 0-24", "not", "sleep", "talk 77 0-24"],
	94: ["Nina, refused, then two duels", "go ad 8-15", "talk 94 15-18 d0", "talk 94 15-18 d0 : 2", "not", "talk 94 15-18 d0", "not", "sleep", "go ad 8-15", "talk 94 15-18 d0 : 1", "not", "sleep", "go ad 8-15", "talk 94 15-18 d0 : 1"],      # the castle gate is open from 7 to 17
	122: ["Morfinn, his medicine", "talk 122 10-11 233", "talk 122 10-11 233 : 2", "talk 122 10-11 233 : 1", "not", "sleep", "talk 122 10-11 233 : 1"],
	35: ["Morgan, four gifts of money", "talk 35 12-17 28b", "talk 35 12-17 28b", "talk 35 12-17 28b : 2", "talk 35 12-17 28b : 1", "sleep", "talk 35 12-17 28b", "talk 35 12-17 28b : 1", "sleep", "talk 35 12-17 28b", "talk 35 12-17 28b : 1", "not", "sleep", "talk 35 12-17 28b", "talk 35 12-17 28b : 1"],
	80: ["Pinky, kicked awake at night", "sleep", "kick 80 21-24 302"],      # he kicks once a second until she wakes, which is the third time
	41: ["Claudia, a horn and three looks", "talk 41 17-18 3da", "talk 41 17-18 3da", "talk 41 17-18 3da : 2", "get 903", "talk 41 17-18 3da : 903", "sleep", "look 100 3da 17-18", "sleep", "look 100 3da 17-18", "not", "sleep", "look 100 3da 17-18"],
	19: ["Walter, word from his wife in the dungeon of the castle", "talk 19 0-24", "talk 19 0-24", "go 83 8-16", "door 8 no", "talk 19 0-24"],
	9: ["Rocky, after job 13", "sleep", "talk 9 0-24 56 : 1"],
	123: ["Bligh, his pipe back from Brie", "talk 123 15-21", "talk 123 15-21", "talk 204 0-24 79", "talk 204 0-24 79", "take 932 7a", "talk 123 15-21"],
	204: ["Brie, after Bligh, two mages with him", "with 35 50", "talk 204 0-24", "talk 204 0-24"],
	83: ["Joaquel, the quarrel of Gerald and Nocturne missed", "talk 83 17-23 30b", "door 3 no", "talk 83 0-24 30b : 1", "go 30b 0-24", "go 30b 0-24", "go 30b 0-24", "won", "door 3 no"],
	1083: ["Joaquel, the vault behind him seen while Jack stands guard, and won two days later: the first talk after it is a scolding", "talk 83 17-23 30b", "talk 83 0-24 30b : 1", "door 3 yes", "sleep", "talk 83 17-23 30b", "sleep", "talk 83 17-23 30b", "talk 83 0-24 30b : 1", "go 30b 0-24", "go 30b 0-24", "go 30b 0-24"],
	85: ["Elmo, the quarrel of Gerald and Nocturne missed", "talk 85 0-24", "talk 85 0-24"],
	283: ["Astor, in the banquet hall of the castle", "talk 283 0-24 9a", "talk 283 0-24 9a"],
	288: ["Putt and Patrick on the same evening", "sleep", "go 172 8-16", "talk 287 20-22 172", "talk 288 20-22 173 : 1", "talk 287 20-22 172 : 1", "talk 287 20-22 172 : 1"],
	285: ["Synelia, a quiz answered wrong, then right the next day", "talk 285 0-24", "talk 285 0-24 : 3,3,3", "not", "sleep", "quiz 285 0-24"],
	28: ["Daniel, after job 1", "talk 28 0-24", "talk 28 0-24"],
	56: ["Dwight, after job 2: he confesses to Jack", "talk 56 0-24", "sleep", "go 25e 19-21", "talk 56 0-24"],
	60: ["Elena, after jobs 1 and 2: three visits to her brother", "talk 60 0-24", "talk 291 0-24 234", "talk 291 0-24 234", "sleep", "talk 291 0-24 234", "not", "sleep", "talk 291 0-24 234", "talk 60 0-24"],
	64: ["Grant, after job 2: his church bulletins", "talk 64 0-24", "talk 64 0-24", "talk 129 0-24", "talk 131 0-24", "talk 130 0-24", "talk 135 0-24", "talk 135 0-24", "talk 127 0-24", "talk 127 0-24", "talk 129 0-24", "talk 131 0-24", "talk 130 0-24", "talk 64 0-24"],
	137: ["Elef, after job 15: the plans of the bridge", "talk 137 0-24", "talk 137 0-24", "talk 121 0-24", "talk 121 0-24", "talk 121 0-24", "talk 137 0-24", "later", "talk 137 0-24", "talk 137 0-24"],
}
const TOGETHER := {137: [138, 139], 288: [287]}      # who has to be a friend with him: the same talk, the same evening
const PEOPLE_LEVEL := 5            # so many levels Jack may be below a friend
const RICH := 60000                # dagols for Morgan, whatever a player would have earned by then

var _whom: Array = []              # who is still to be won
var _loses := false                # the next fight is lost
var _bad := 0                      # steps that went wrong
var _cases := 0                    # and how many were tried
var _nights := 0                   # slept on the way to this friend
var _records: Array = []           # things for the page on which something is handed over


## Who is to be won stands behind the file.
func _initialize() -> void:
	_whom = Array(OS.get_cmdline_user_args()[4].split(",")).map(func(x: String) -> int: return int(x))
	super()


## Nothing is kept: the saved game it begins with stays as it is.
func _save(_path: String, _playing := []) -> void:
	pass


## Everybody of the list, one after the other; then the run is over.
func _next() -> bool:
	if not _whom:
		return false
	legs.field = field
	field.set_meta("pages", true)
	while _whom:
		_cases += 1
		await _win(_whom.pop_front())
	if OS.has_environment("KEEP"):
		super._save(OS.get_environment("KEEP"))
	print(preload("res://port/verdict.gd").line("friends_run_check", _cases, _bad, "persons"))
	return false


## The way of one of them.
func _win(who: int) -> void:
	var s := field.state
	var way: Array = WAYS[who]
	who %= 1000
	var jack := PortRecords.of(s, field.data, 1)
	var level := int(PortRecords.of(s, field.data, who)["level"]) - PEOPLE_LEVEL
	print("FRIEND %d %s: day %d %s in %s, Jack's level %d" % [who, way[0], s.clock / PortState.DAY, s.hour_text(), field.room.id, jack["level"]])
	if int(jack["level"]) < level:
		jack["level"] = level
		print("   his level is set to %d" % level)
	jack["money"] = maxi(int(jack["money"]), RICH)
	_nights = 0
	var later := way.find("later")
	var steps := way.slice(later + 1 if later > 0 and OS.has_environment("LATER") else 1)
	var won := steps.slice(steps.find("won") + 1) if "won" in steps else []
	steps = steps.slice(0, steps.find("won")) if won else steps
	for i in steps.size():
		var step: String = steps[i]
		if step == "later":
			print("   the rest comes later in the story")
			return
		if Time.get_ticks_msec() - began > time:
			_wrong(who, step, "the time is over")
			return
		if _friend(who) and ("not" in steps.slice(i) or TOGETHER.get(who, []).all(_friend)):
			if "not" in steps.slice(i):
				_wrong(who, step, "he is a friend already")
				return
			break
		if not await _step_of(who, step):
			return
	if _friend(who) and TOGETHER.get(who, []).all(_friend):
		print("right  %d is a friend on the %d. day" % [who, _nights + 1])
		for step: String in won:
			if not await _step_of(who, step):
				return
	else:
		_wrong(who, "the end", "he is no friend")


## Is he one now?
func _friend(who: int) -> bool:
	return PortRecords.value(field.state, field.data, who, PortPartyChoice.FRIEND) == 1


## Counts and tells what went wrong.
func _wrong(who: int, step: String, why: String) -> void:
	_bad += 1
	print("WRONG  %d, %s: %s; day %d %s in %s" % [who, step, why, field.state.clock / PortState.DAY, field.state.hour_text(), field.room.id])


## One step. false = it could not be done.
func _step_of(who: int, step: String) -> bool:
	var s := field.state
	var w := step.get_slice(" : ", 0).split(" ")
	print("   %s, day %d %s in %s, HP %s" % [step, s.clock / PortState.DAY, s.hour_text(), field.room.id, PortRecords.of(s, field.data, 1)["hp"]])
	_answers = Array(step.get_slice(" : ", 1).split(",")).map(func(x: String) -> int: return int(x)) if " : " in step else []
	_records = _answers.duplicate() if _answers and _answers[0] > 20 else []
	if _records:
		_answers = [1]
	_replied_to = ""                                    # the same question may come again and want another answer
	match w[0]:
		"get":
			PortBag.add(s, field.data, 1, int(w[1]), 1)
			print("      put into his bag: ", PortBag.thing(field.data, int(w[1])).name)
			return true
		"beaten":
			_loses = true
			return true
		"with":
			s.party.assign([[1, false]] + Array(w.slice(1)).map(func(x: String) -> Array: return [int(x), false]))
			for x in w.slice(1):
				PortRecords.set_value(s, field.data, int(x), PortPartyChoice.FRIEND, 1)
			print("      with him now, without having been asked: ", w.slice(1))
			return true
		"door":
			var here := field.room.id
			await legs.door(int(w[1]))
			await _wait(90)
			print("      door %s of %s: now in %s; %s %s" % [w[1], here, field.room.id, legs.why.left(150), legs.heard.left(100)])
			await _calm()
			if (field.room.id != here) == (w[2] == "yes"):
				return true
			_wrong(who, step, "the door did the opposite")
			return false
		"not":
			return true                                  # he was asked before the step
		"sleep":
			var day := s.clock / PortState.DAY
			for i in 3:
				await _pass_day()
				await _calm()
				if field.state.clock / PortState.DAY != day:      # the story sets the date back in some nights
					_nights += 1
					return true
			_wrong(who, step, "he cannot sleep: " + legs.why)
			return false
	if w[0] == "take":
		w = PackedStringArray(["take", w[1], w[2], "0-24"])
	if w[0] == "go":
		w = PackedStringArray(["go", "0", w[1], w[2]])
	var place := w[0] in ["look", "go", "take"]
	var hours := (w[3] if place else w[2]).split("-")
	var room := w[2] if place else w[3] if w.size() > 3 else ""
	_right = w[0] == "quiz"
	var done_it := await _go_and(w[0], int(w[1]), room, int(hours[0]), int(hours[1]))
	_right = false
	if done_it:
		return true
	_wrong(who, step, legs.why)
	return false


var _right := false                # the questions of the quiz are answered well


## At a question of the quiz: the line friend_robot.gd knows.
func _reply(m: PortMessage) -> bool:
	if _right and PortFriendRobot.RIGHT[285].has(m.line):
		_answers = []
		_replied = PortFriendRobot.RIGHT[285][m.line]
		return true
	return super(m)


## Waits for the hours, walks to him (or to the place) and does it. Whoever is just under way is followed to the next room. false = not within a day.
func _go_and(what: String, whom: int, room: String, from: int, to: int) -> bool:
	var end := field.state.clock + PortState.DAY + PortState.HOUR * 2
	var told := legs.why
	while field.state.clock < end and Time.get_ticks_msec() - began < time:
		if legs.why != told and not legs.why.begins_with("nobody can be met"):   # what holds him up is told once
			told = legs.why
			print("      %s: %s" % [field.state.hour_text(), told.left(320)])
		await _calm()
		var hour := field.state.second() / PortState.HOUR
		var one: PortPeople.One = null if what in ["look", "go", "take"] else field.people.ones.get(whom)
		var id := room if room else "%x" % one.room if one else ""
		if one and one.room not in [0, PortPeople.NOWHERE] and room and hour >= from and hour < to and "%x" % one.room != room:
			legs.why = "he is in %x, not in %s" % [one.room, room]
			await _wait(300)
			continue
		if hour < from - 1 or hour >= to or not one and not what in ["look", "go", "take"] or one and one.room in [0, PortPeople.NOWHERE]:
			legs.why = "nobody can be met at %s" % field.state.hour_text()
			await _wait(300)
			continue
		if not await legs.to_room(id):
			await _calm()
			await _wait(120)
			continue
		if field.state.second() / PortState.HOUR < from:   # he waits in the room for the hour
			await _wait(300)
			continue
		if what == "go" and field.room.id != id:             # a remark on the way has stopped him
			await _calm()
			continue
		if what == "go":
			await _wait(600)
			await _calm()
			return true
		if what == "take":
			if await _pick_up(whom):
				return true
			legs.why = "thing %d is not found in %s" % [whom, id]
			await _wait(300)
			continue
		if what == "look":
			if await _examine(whom):
				await _calm()
				return true
			await _wait(120)
			continue
		if not one.actor or not one.actor.shown:
			legs.why = "he is not to be seen in %s" % id
			await _wait(120)
			continue
		var how := await legs.speak(one, what == "kick")
		if how in [0, 1]:
			print("      %s %d in %s, day %d %s: %s" % [what, whom, field.room.id, field.state.clock / PortState.DAY, field.state.hour_text(), legs.heard.left(110)])
			await _calm()
			return true
		await _wait(60)
	return false


## Goes to everything that lies in the room, until he has the thing in his bag.
func _pick_up(thing: int) -> bool:
	var had := field.people.days.count(1, thing)
	for id: int in field.people.ones.keys():
		var one: PortPeople.One = field.people.ones.get(id)
		if id & 0xffff <= PortFriendRobot.PERSONS or not one or not one.actor or not one.actor.shown:
			continue
		await legs.speak(one, false)
		await _calm()
		if field.people.days.count(1, thing) > had:
			print("      picked up: ", PortBag.thing(field.data, thing).name)
			return true
	return false


## Plays whatever has begun to its end.
func _calm() -> void:
	for i in 60:
		if not await _tick() and not field.fight and not field.people.message.up and not _scene_runs():
			if i > 20:
				return
			continue
		if _scene_runs() or field.fight or field.people.days.fighting:
			await _play()


## One round; a page on which something is handed over is filled as wanted, any other is closed.
func _tick() -> bool:
	var p := field.page
	if p and field.state.rounds % 10 == 0 and not p is PortPartyPage and not p is PortMakeRoomPage:
		if p is PortBoxPage and _records and not p.above:
			for k: int in p._shown.size():
				if p._shown[k][0] == _records[0]:
					print("      handed over: ", PortBag.thing(field.data, _records.pop_front()).name)
					p.list.at = k
					p.act("yes")
					if p.above:
						p.above.act("yes")
					return false
		print("      page %s is closed" % p.get_script().get_global_name())
		p.close(2)
		return false
	return await super()


## The one fight that is to be lost: Jack has one HP in it, and nobody helps him.
func _fights(i: int) -> void:
	if field.fight and _loses:
		_loses = false
		_losing = true
		OS.set_environment("HELP", "1000")
	if _losing and field.fight:
		for f in field.fight.fighters:
			if f.side == 0 and not f.actor.defeated:
				f.values.record["hp"] = mini(int(f.values.record["hp"]), 1)
	super(i)
	if _losing and not field.fight:
		_losing = false
		OS.set_environment("HELP", "0")


var _losing := false               # it is going on
