class_name PortFriendRobot
extends RefCounted
## Goes the ways on which somebody becomes a friend, for recruit_check.gd: speaks to people, kicks them, goes into rooms, takes things, lets nights pass.
## Each way is a list of short orders (friend_ways.gd). He is put beside whoever he has to speak to, and the clock is set for him; all else runs in the real field with the buttons of the player.
## Fights count as won at once, unless field.fights is on.

const STAYS_NEAR := 40            # half seconds he waits for somebody who cannot be spoken to at once
const MOST := 9000                 # rounds an order may take
const CALM := 40                   # so many rounds nothing goes on: the order is carried out
const PERSONS := 304               # numbers above are creatures and things
const TOWN := "1f5"                # where he stays up
const LATE := 23 * PortState.HOUR + 50 * 3600      # seconds of the day, in 1/60: from here he waits for midnight
const SLEEP := 2                   # line of the question at the bed: 1 saves, 2 sleeps
const RECORD_LEVEL := 60           # level of Jack; the most any of them asks for is lower
const HOME := "a3"                 # the room he begins each day in
const RIGHT := {200: {26: 2, 27: 3, 28: 2, 29: 2, 30: 3, 31: 1, 32: 2, 33: 1, 34: 3, 35: 2, 36: 1},      # person who asks -> number of the question -> line of the right answer: what music Rika wants to hear
	285: {30: 2, 37: 1, 39: 1, 41: 3, 42: 2, 43: 1, 44: 3, 45: 2, 46: 1, 47: 3, 48: 2, 49: 1, 50: 2}}      # the quiz of Synelia
const RICH := 500000               # dagols he begins with
## The marks of the story in the order in which its scenes set them: those of both sides up to the choice, then those of each side.
const MARKS := [0x3e8, 0x3e9, 0x3ea, 0x3eb, 0x3ec, 0x3ed, 0x3ee, 0x3ef, 0x3f2, 0x3f3, 0x3f4, 0x3f5, 0x3f8, 0x415, 0x3f9, 0x3f6, 0x3f7, 0x3fc, 0x3fd, 0x3fa, 0x412, 0x417, 0x413, 0x3fe, 0x3ff, 0x400, 0x401, 0x402, 0x403]
const HUMAN := [0x404, 0x418, 0x414, 0x407, 0x40a, 0x40b, 0x40e, 0x40d, 0x411]
const OTHER := [0x419, 0x41d, 0x41e, 0x41f, 0x29e, 0x416, 0x420, 0x421, 0x422]

var by_bed := false                # nights are slept in his bed, with its question and its scene; else they are ordered
var awake := false                 # or he stays up until midnight comes by itself
var loads := false                 # after each night the game is saved and loaded
var nights := 0                    # slept in the bed or stayed up
var bad_nights := 0                # of them, those after which it was not the next day, or whose saved game did not open
var watch := Callable()            # called every round, for a check that has to see what is only there for a while
var field: PortField  # the game that runs
var log: Array = []                # what was said and what went wrong, for whoever is not reached
var answers: Array = []            # of this order: line for the first question, the second ..; behind the last always the first line
var by_line := {}                  # number of the text -> line of the answer, for questions that come in any order
var rounds := 0                    # played in all
var _asked := false                # a question is up and was answered
var _heard := ""                   # the page that was up last


## A game in which nothing has happened but what the way presumes. last = the last mark of the story that is set, side 0 before the choice, 1 human, 2 the others.
func begin(side: int, last: int, flags: Array) -> void:
	var s := field.state
	var p := field.people
	log.clear()
	if field.page:
		field.page.close(null)
	p.message.close()
	p.scripts.runs.clear()
	p.scene_over()
	p.days.night = 0
	p.days.fighting = false
	p.dark = 0
	p._dark_to = 0
	p._windows.clear()
	p._book.clear()
	p.leaving = false
	if p.plate:
		p.plate.clear()
	s.flags.fill(0)
	s.vars.fill(0)
	s.records.clear()
	s.things = _things.duplicate(true)
	s.worn = _worn.duplicate(true)
	s.marks = _marks_of_things.duplicate(true)
	s.party.assign([[1, false]])
	s.clock = 30 * PortState.DAY + 9 * PortState.HOUR
	p.days.begin()
	var story: Array = MARKS + ([[], HUMAN, OTHER][side] as Array)
	for m: int in story.slice(0, story.find(last) + 1):
		s.flags[m] = 1
	s.set_flag(0x305, 2, side)
	for f: int in flags:
		s.flags[f] = 1
	PortRecords.of(s, field.data, 1)["level"] = RECORD_LEVEL
	PortRecords.set_value(s, field.data, 1, 6, RICH)
	night(8)
	log.clear()


var _things := {}                  # what everybody has in a new game, and what they wear
var _worn := {}
var _marks_of_things := {}


## Takes a field that was started: silent, without figures, and with everybody's things of a new game.
func take(f: PortField) -> void:
	field = f
	_quiet()
	field.hand_out()
	_things = field.state.things.duplicate(true)
	_worn = field.state.worn.duplicate(true)
	_marks_of_things = field.state.marks.duplicate(true)


## The field goes on only when the robot says so, without figures and sounds.
func _quiet() -> void:
	field.set_physics_process(false)
	field.set_process(false)
	field.set_meta("pages", true)
	field.hand = Vector2.ZERO
	field.people.show_figures = false
	field.people.message.sound = null


## Is this person a friend now? (value d)
func friend(who: int) -> bool:
	return PortRecords.value(field.state, field.data, who, 0x0d) == 1


## Carries out one order. false = it could not be carried out; what was wrong stands in the log.
func act(order: String) -> bool:
	answers = Array(order.get_slice(" : ", 1).split(",")).map(func(x: String) -> int: return int(x)) if " : " in order else []
	var w := order.get_slice(" : ", 0).strip_edges().split(" ", false)
	log.append("> " + order)
	match w[0]:
		"again":                                             # again N ORDER WHO ..: until WHO is a friend, for games of luck
			for i in int(w[1]):
				if friend(int(w[3])):
					break
				log.clear()
				act(order.split(" ", false, 2)[2])
			return true
		"show":
			log.append("  value %s of %s is %d" % [w[2], w[1], field.people.value(int(w[1]), w[2].hex_to_int())])
			var one: PortPeople.One = field.people.ones.get(int(w[1]))
			if one:
				log.append("    room %x, plan %d weight %d, kind %d piece %d, begins %d ends %d, started %s, figure %s, he is in %s at %s" % [one.room, one.number, one.weight, one.kind, one.piece, one.begins, one.ends, one.started, one.actor != null, field.room.id, field.state.hour_text()])
		"where":
			var last := ""
			for h in 24:
				for m: String in [":00", ":30"]:
					hour("%d%s" % [h, m])
					var one: PortPeople.One = field.people.ones.get(int(w[1]))
					var there := "%x plan %d doing %d" % [one.room, one.number, PortRecords.value(field.state, field.data, one.id, 0x11)] if one else "nowhere"
					if there != last:
						log.append("  %d%s %s" % [h, m, there])
					last = there
		"runs":
			for r: PortScripts.Run in field.people.scripts.runs:
				if r.kind != 4:
					log.append("  %d.%d of %d at %d, waits %s" % [r.kind, r.number, r.who, r.pc, r.waits])
		"talk": return _to(int(w[1]), w, false)
		"quiz":
			by_line = RIGHT[int(w[1])]
			var heard := _to(int(w[1]), w, false)
			by_line = {}
			return heard
		"kick":
			for i in int(w[2]):
				if not _to(int(w[1]), w, true):
					return false
			return true
		"night": night(int(w[1]) if w.size() > 1 else 8)
		"wait": play(int(w[1]))
		"room": return _into(w[1], w)
		"floor": return _onto(int(w[1]), false)
		"boot": return _onto(int(w[1]), true)
		"place":                                         # x z, a run there that takes no time
			field.jack.enter(field.ground, Vector3(float(w[1]), field.jack.at.y, float(w[2])) if w.size() < 4 else Vector3(float(w[1]), float(w[2]), float(w[3])), 0)
			play(60)
			return _until_calm()
		"near": return _near(int(w[1]))
		"take": return _take(int(w[1]), w)
		"give": PortBag.add(field.state, field.data, 1, int(w[1]), int(w[2]) if w.size() > 2 else 1)
		"wear":
			PortBag.add(field.state, field.data, 1, int(w[1]), 1)
			field.people.days.wear(1, 2, int(w[1]) | 1 << 16)
		"flag": field.state.flags[w[1].hex_to_int()] = int(w[2]) if w.size() > 2 else 1
		"party": field.state.party.assign([[1, false]] + Array(w.slice(1)).map(func(x: String) -> Array: return [int(x), false]))
		"friends":
			for x: String in w.slice(1):
				var ends := x.split("-")
				for n in range(int(ends[0]), int(ends[-1]) + 1):
					PortRecords.set_value(field.state, field.data, n, 0x0d, 1)
		"level": PortRecords.of(field.state, field.data, int(w[1]))["level"] = int(w[2])
		"value": field.people.set_value(int(w[1]), w[2].hex_to_int(), int(w[3]))
		"scene":
			field.people.play_scene(int(w[1]), int(w[2]), false)
			return _until_calm()
		"var": field.state.vars[int(w[1])] = int(w[2])
		"money": PortRecords.set_value(field.state, field.data, 1, 6, int(w[1]))
		"hp": PortRecords.set_value(field.state, field.data, 1, 0, PortRecords.value(field.state, field.data, 1, 1) * int(w[1]) / 100)
		_:
			log.append("no such order")
			return false
	return true


## A night passes, and it is this hour of the next day; he is in the room he wakes in at the beginning.
func night(hour: int) -> void:
	if by_bed:
		_to_bed(hour)
	elif awake:
		_midnight(hour)
	else:
		field.people.days.wake(hour << 8, 0)
		field.enter(HOME, 1)
		play(20)
		_until_calm()
	if loads:
		_load()


## The same as the player does it: his bed asks (scene 800.5), he says that he will sleep, the night has its picture, and he gets up at seven. Then it becomes the hour that was asked for.
func _to_bed(hour_then: int) -> void:
	field.enter(HOME, 1)
	play(20)
	_until_calm()
	var day := field.state.clock / PortState.DAY
	answers = [SLEEP]
	field.people.play_scene(800, 5, false)
	for i in MOST:
		_round(i)
		if field.state.clock / PortState.DAY != day and field.people.days.night == 0 and not field.people.scripts.running(1, -1):
			break
	answers = []
	_until_calm()
	if field.state.clock / PortState.DAY != day + 1:
		log.append("  THE BED: day %d, then day %d at %s" % [day, field.state.clock / PortState.DAY, field.state.hour_text()])
		bad_nights += 1
	nights += 1
	hour("%d:00" % maxi(hour_then, 7))


## He does not go to bed: it gets midnight while he is in the town. Then it becomes the hour that was asked for.
func _midnight(hour_then: int) -> void:
	field.enter(TOWN, 1)
	play(20)
	_until_calm()
	var day := field.state.clock / PortState.DAY
	if field.state.second() < LATE:
		field.state.clock += LATE - field.state.second()
		field.people.follow_clock(false)
	for i in MOST:
		_round(i)
		if field.state.clock / PortState.DAY != day and field.people.days.night == 0:
			break
	play(20)
	_until_calm()
	if field.state.clock / PortState.DAY != day + 1:
		log.append("  MIDNIGHT: day %d, then day %d at %s" % [day, field.state.clock / PortState.DAY, field.state.hour_text()])
		bad_nights += 1
	nights += 1
	hour("%d:00" % hour_then)


## The game is saved and goes on from the file, in a field of its own.
func _load() -> void:
	var f := PortSave.go_on(field.get_parent(), JSON.parse_string(JSON.stringify(PortSave.take(field))), field.data, field.mods, field)
	if not f:
		log.append("  THE SAVED GAME does not open")
		bad_nights += 1
		return
	field = f
	_quiet()
	play(20)
	_until_calm()


## Another hour of the same day; everybody goes on in his plan, or begins it anew when it is earlier.
func hour(text: String) -> void:
	var s := field.state
	var to := int(text.get_slice(":", 0)) * PortState.HOUR + int(text.get_slice(":", 1)) * 3600
	var back := to < s.second()
	s.clock += to - s.second()
	field.people.follow_clock(back)
	play(6)                                              # until whoever is in this room stands there


## Lets the game run for n rounds and presses the button for whatever is said, asked or shown.
func play(n: int) -> void:
	for i in n:
		_round(i)


## The same until nothing goes on any more. false = it did not end.
func _until_calm() -> bool:
	var calm := 0
	for i in MOST:
		_round(i)
		var p := field.people
		var busy := field.fight != null or field._led or p.talking() or p.message.up or p.days.fighting or p.days.night > 0 or p.leaving or field.state.flags[0] or field.page != null or p.scripts.running(12, -1) or p.scripts.running(1, -1) or p.plate and p.plate.up
		calm = 0 if busy else calm + 1
		if calm > CALM:
			return true
	var r := field.people.scripts.runs.filter(func(x: PortScripts.Run) -> bool: return x.kind in [1, 2, 3, 12, 13])
	log.append("  STAYS: led %s, flags %d %d, fight %s, night %d, leaving %s, page %s, plate %s, he moves %s, %s" % [field._led, field.state.flags[0], field.state.flags[0x63], field.fight != null or field.people.days.fighting, field.people.days.night, field.people.leaving, field.page, field.people.plate and field.people.plate.up, [field.jack.moves.now, field.jack.moves.time, field.jack.order, field.jack.again, field.jack.moves.ended, field.jack.waiting, field.jack.to], r.map(func(x: PortScripts.Run) -> String: return "%d.%d of %d at %d, waits %s" % [x.kind, x.number, x.who, x.pc, x.waits])])
	return false


## One round with what a player would press.
func _round(i: int) -> void:
	if field.is_queued_for_deletion():                   # game over, or the end: the title is there and this game is gone
		if not log or log[-1] != "  THE GAME IS OVER":
			log.append("  THE GAME IS OVER")
		return
	if watch.is_valid():
		watch.call()
	var m := field.people.message
	if m.up:
		var said := str(m._pages[m._page]["text"])
		if said != _heard:
			_heard = said
			log.append("  %d: %s" % [m.speaker(), said.replace("\n", " / ").left(150)])
			_asked = false
		if m._choices() and not _asked:
			_asked = true
			var usual := m._choices() if said.ends_with("Quit") or said.ends_with("Leave") else 1      # out of shops
			m._choice = clampi(by_line[m.line] if by_line.has(m.line) else answers.pop_front() if answers else usual, 1, m._choices())
			log.append("  answer %d" % m._choice)
	else:
		_heard = ""
	if field.page:
		_page()
		return
	if i % 5 == 0:
		if m.up or field.fight and (field.showing or field._lost):
			field._talk = true
		elif field.people.plate and field.people.plate.up:
			field._kick = true
	if field.people.show and field.people.show.film and field.people.show.film_at > 2:
		field.people.show.end_film()
	field._physics_process(1.0 / 60)
	rounds += 1


## A page of the menu is open: something is handed over or put into a box, taking the thing named among the answers (its number); any other page is left.
func _page() -> void:
	var p := field.page
	if p is PortBoxPage and answers and not p.above:
		for k: int in p._shown.size():
			if p._shown[k][0] == answers[0]:
				answers.pop_front()
				p.list.at = k
				p.act("yes")
				if p.above:
					p.above.act("yes")
				return
		log.append("  thing %d is not on the page" % answers[0])
	p.close(2)
	PortLookGoes.drop()                                  # no picture comes between these rounds, so nothing would ever have slid out


## In front of somebody, looking at him, where he can be spoken to and no sign or such lies under Jack, for that would be read instead. false = no such place.
func _before(one: PortPeople.One) -> bool:
	var p := field.people
	var t: Array = one.actor.talk_from if one.actor.talk_from else p.bodies.of(one.id).get("talk", [300, -120, 120, 0, 0])
	var spot := one.actor.at + Vector3(t[3], 0, t[4]).rotated(Vector3.UP, one.actor.heading)
	for far: float in [0.0, 90.0, 130.0, 200.0, 280.0]:
		for k in 12:
			var at := spot + Vector3(sin(one.actor.heading + k * TAU / 12), 0, cos(one.actor.heading + k * TAU / 12)) * far
			var to := one.actor.at - at
			field.ground.under(at)
			var on := field.ground.word >> 16 & 255 if field.ground.word >= 0 else 0
			if Vector2(to.x, to.z).length() < 40 or far > t[0] or on and on <= 100:       # he would go through that door
				continue
			field.jack.enter(field.ground, at, atan2(to.x, to.z))
			if p.whom_to_talk_to() == one and not _reads(field.jack.at):
				return true
	return false


## Does the floor here start a script that asks for circle, like that of a sign?
func _reads(at: Vector3) -> bool:
	var numbers := field.ground.areas(at)
	while numbers:
		var words: Array = field.people.words_of(3, numbers & 255, 1) if numbers & 255 else []
		for i in range(2, words.size() - 1):                 # "end if not": command 5, asked of the buttons, condition 3
			if int(words[i]) & 0xff == 5 and int(words[i]) >> 16 & 127 == 3:
				return true
		numbers >>= 8
	return false


## Finds somebody and speaks to him or kicks him, w: [order, who, "at", "HH:MM", "in", room]. Without an hour every one of the day is tried.
func _to(who: int, w: PackedStringArray, kick: bool) -> bool:
	var p := field.people
	var at := w.find("at")
	var room := w[w.find("in") + 1] if w.has("in") else ""
	var hours: Array = [w[at + 1]] if at >= 0 else [""] + range(8, 24).map(func(h: int) -> String: return "%d:10" % h) + range(0, 8).map(func(h: int) -> String: return "%d:10" % h)
	var why := "is nowhere"
	for h: String in hours:
		if h:
			hour(h)
		var one: PortPeople.One = p.ones.get(who)
		if not one or one.room == PortPeople.NOWHERE or room and one.room != room.hex_to_int():
			continue
		if field.room.id != "%x" % one.room or not one.actor:
			if not field.enter("%x" % one.room, 1):
				why = "room %x is not there" % one.room
				continue
			play(6)
			_until_calm()
		one = p.ones.get(who)
		if not one or not one.actor or not one.actor.shown:
			why = "is in %s, but not seen" % field.room.id
			continue
		p._rest_from_talk = 0
		var stands := _before(one)
		for i in STAYS_NEAR:                                 # he may just be busy, or walk past something
			if stands or not one.actor:
				break
			play(30)
			stands = one.actor and _before(one)
		if not stands:
			why = "cannot be spoken to in %s at %s" % [field.room.id, field.state.hour_text()]
			continue
		log.append("  %d in room %s at %s, plan %d" % [who, field.room.id, field.state.hour_text(), one.number])
		if kick:
			if not p.kicked(one):
				why = "takes no kick"
				continue
		else:
			field._talk = true
		return _until_calm()
	log.append("  %d %s" % [who, why])
	return false


## Into a room, w: [order, room, "at", "HH:MM", "by", way].
func _into(id: String, w: PackedStringArray) -> bool:
	if w.has("at"):
		hour(w[w.find("at") + 1])
	if not field.enter(id, int(w[w.find("by") + 1]) if w.has("by") else 1):
		log.append("  no such room")
		return false
	return _until_calm()


## Beside a person, a creature or a thing of this room, wherever there is floor; what happens there begins by itself.
func _near(who: int) -> bool:
	play(6)
	for id: int in field.people.ones.keys():
		var one: PortPeople.One = field.people.ones.get(id)
		if id & 0xffff != who or not one or not one.actor or one.room != field.people.room:
			continue
		for far: float in [120.0, 60.0, 200.0, 300.0, 400.0]:
			for k in 12:
				var at := one.actor.at + Vector3(sin(k * TAU / 12), 0, cos(k * TAU / 12)) * far
				field.ground.under(at)
				if field.ground.piece < 0:
					continue
				field.jack.enter(field.ground, at, k * TAU / 12 + PI)
				play(30)
				return _until_calm()
	log.append("  %d is not in room %s" % [who, field.room.id])
	return false


## Onto the first piece of floor with this number of an event, and presses the button to speak or to kick there; its script runs.
func _onto(area: int, boot: bool) -> bool:
	for p: Dictionary in field.ground.pieces:
		if p.layer > 1 or p.off:
			continue
		for i in p.tri.size():
			var t: PackedFloat32Array = p.tri[i]
			var at := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			field.ground.under(at)
			var g := field.ground
			if not [0, 1, 2].any(func(k: int) -> bool: return g.event >> 8 * k & 255 == area or g.word >= 0 and g.word >> 8 * k & 255 == area):
				continue
			for turn in 32:
				field.jack.enter(g, at, turn * TAU / 32)
				if not boot and field.people.whom_to_talk_to():
					continue
				if boot:
					field._kick = true
				else:
					field._talk = true
				play(30 if boot else 4)
				if field._led or field.people.message.up or field.state.flags[0]:
					return _until_calm()
	log.append("  no such piece of floor in %s" % field.room.id)
	return false


## A thing that lies about, w: [order, thing, "in", room, "at", hour]: speaks to everything in the room that is no person until he has one more of it.
func _take(thing: int, w: PackedStringArray) -> bool:
	if w.has("at"):
		hour(w[w.find("at") + 1])
	if w.has("in"):
		if not field.enter(w[w.find("in") + 1], 1):
			return false
		play(6)
		_until_calm()
	var had := field.people.days.count(1, thing)
	for id: int in field.people.ones.keys():
		var one: PortPeople.One = field.people.ones.get(id)
		if id & 0xffff <= PERSONS or not one or not one.actor or not one.actor.shown:
			continue
		field.people._rest_from_talk = 0
		if _before(one):
			field._talk = true
			_until_calm()
			if field.people.days.count(1, thing) > had:
				return true
	log.append("  thing %d is not to be found in room %s" % [thing, field.room.id])
	return false
