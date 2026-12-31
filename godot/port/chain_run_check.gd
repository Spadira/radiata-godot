extends "res://port/jobs_run_check.gd"
## A chain of scenes beside the main story, on foot out of a saved game, for flags that friend_ways.gd sets by hand: does the usual game come to set them?
##   HELP=0 FIGHTS=1 -s port/chain_run_check.gd -- LIST SECONDS SIDE FILE STEPS FLAG,FLAG..     FILE = a state of story_check.gd or a saved game; only read
## STEPS, with ";" between: "job 10" takes that job from Thanos, does and reports it; "sleep"; "to 77" = walk to that room, "by 5" = through door 5 of the room he is in; everything else as in the column "starts" of scenes.csv, as "enter room 141 " or "talk to (232)";
## "hear 201" speaks to somebody and writes down what he says, whether a scene comes of it or not. After each step stands what it has changed: dagols, things of Jack, friends and who goes with him.
## "quick kick:206,on:201,door:4" does several things without a pause, for what waits only for a moment, as the caps of room 123: kick:AREA, on:AREA, door:NUMBER, each tried again for 20 seconds, then once more from the part before.
## "say 1,2" are the lines he takes at the next questions of scenes; without them always the first. "kick 212" kicks that area and waits for all that comes of it.
## "from FILE" goes on with another state, after which a chain that had broken off is forgotten; "is 1216,115a" asks for flags on the way.
## At the end every one of the FLAGS (hexadecimal) has to be on.

var _way: Array = []               # what is still to be done


## The steps stand behind the file; the number of a job is taken from them.
func _initialize() -> void:
	super()
	_number = 0
	_way = Array(OS.get_cmdline_user_args()[4].split(";"))


## Everything in its order, then the flags.
func _next() -> bool:
	if _begun:
		return false
	_begun = true
	legs.field = field
	_owned = _owns()
	print("CHAIN from day %d %s in %s, party %s, level %s" % [field.state.clock / PortState.DAY, field.state.hour_text(), field.room.id, field.state.party, PortRecords.of(field.state, field.data, 1)["level"]])
	while _way:
		var step: String = _way.pop_front()
		await _to_the_end()
		print("STEP %s, day %d %s in %s" % [step, field.state.clock / PortState.DAY, field.state.hour_text(), field.room.id])
		var had := done.size()
		if step.begins_with("from "):
			_load(step.substr(5))
			legs.field = field
			side = field.state.flag(0x305, 2)
			_owned = _owns()
			_broken = false
			print("   day %d %s in %s, party %s, level %s" % [field.state.clock / PortState.DAY, field.state.hour_text(), field.room.id, field.state.party, PortRecords.of(field.state, field.data, 1)["level"]])
			continue
		if _broken:
			print("   left out")
			continue
		if step.begins_with("is "):
			for f: String in step.substr(3).split(","):
				_tell(field.state.flags[f.hex_to_int()] == 1, "flag %s is %d" % [f, field.state.flags[f.hex_to_int()]])
			continue
		if step.begins_with("job "):
			await _whole_job(int(step.get_slice(" ", 1)))
		elif step == "sleep":
			await _pass_day()
		elif step.begins_with("hear "):
			_heard_now.clear()
			await _do("talk to (%s)" % step.get_slice(" ", 1), "")
			await _to_the_end()
			print("   heard: ", " | ".join(_heard_now))
		elif step.begins_with("by "):
			var how := 1
			for i in 8:                                  # a fight on the road comes between
				how = await legs.door(int(step.get_slice(" ", 1)))
				if how != 1 or _of_the_chain(had):
					break
				await _to_the_end()
			print("   by the door: %d, now in %s %s" % [how, field.room.id, legs.why if how == 2 or how == 0 else ""])
		elif step.begins_with("say "):
			_lines = Array(step.substr(4).split(",")).map(func(x: String) -> int: return int(x))
			_asked = ""
			continue
		elif step.begins_with("kick "):
			_tell(await _quick("kick", int(step.substr(5))), "%s: %s" % [step, legs.why])
			await _wait(900)
		elif step.begins_with("quick "):
			var parts := step.substr(6).split(",")
			var at := 0
			var tries := 0
			while at < parts.size():
				if await _quick(parts[at].get_slice(":", 0), int(parts[at].get_slice(":", 1))):
					at += 1
					continue
				tries += 1
				print("   %s: %s; once more from the part before" % [parts[at], legs.why])
				if tries > 8:
					_tell(false, "%s is not done" % parts[at])
					_broken = true
					break
				at = maxi(at - 1, 0)                     # a fight has outlasted what waited for him: it is kicked again
			print("   now in %s at %s" % [field.room.id, Vector3i(field.jack.at)])
		elif step.begins_with("to "):
			for i in 8:
				if await legs.to_room(step.get_slice(" ", 1)) and field.room.id == step.get_slice(" ", 1):
					break
				await _to_the_end()
			print("   now in ", field.room.id)
		else:
			for i in 12:                                 # fights and scenes on the road come between
				legs.why = ""
				await _do(step, "")
				await _to_the_end()
				if _of_the_chain(had):
					break
				await _wait(600)
			if not _of_the_chain(had):
				_tell(false, "no scene came: " + step)
				_broken = true
		await _to_the_end()
		print("   scenes: ", done.keys().slice(had))
		_tell_gains()
	_keep_end()
	for f: String in OS.get_cmdline_user_args()[5].split(","):
		print("%s  flag %s is %d" % ["right" if field.state.flags[f.hex_to_int()] else "WRONG", f, field.state.flags[f.hex_to_int()]])
	return false


## One part of a quick step, tried again until it is done or 20 seconds are over; fights on the way are fought out.
func _quick(what: String, n: int) -> bool:
	var here := field.room.id
	var end := field.state.rounds + 1200
	while field.state.rounds < end:
		if field.fight or field.people.days.fighting or _scene_runs():
			await _to_the_end()
			end += 1200
		var how := 2
		match what:
			"kick": how = 0 if await legs.strike(n) == 1 else 2
			"on": how = 0 if await legs.onto(n) != 2 else 2
			"door": how = await legs.door(n)
		if field.room.id != here or how == 0 and not what == "door" and not field.fight and not field.people.days.fighting:
			return true
		for i in 6:
			await _tick()
	return false


var _lines: Array = []             # what he answers next
var _line := 1                     # what he answers now
var _asked := ""                   # and to which question
var _owned := {}                     # what he owned before the step
var _broken := false               # a scene did not come, so the rest of this chain is left out
var _heard_now: Array = []              # the pages of the talk that is on


## Every round the page that is up is noted.
func _tick() -> bool:
	var over := await super()
	var m := field.people.message
	if m.up and m._pages:
		var line := "%d: %s" % [m.speaker(), str(m._pages[m._page]["text"]).replace("\n", " / ")]
		if not _heard_now or _heard_now[-1] != line:
			_heard_now.append(line)
	return over


## What a step can bring: {"dagols": n, "thing 7": n, "friend 238": 1, "with him": ..}.
func _owns() -> Dictionary:
	var s := field.state
	var x := {"dagols": int(PortRecords.of(s, field.data, 1)["money"]), "with him": str(s.party.map(func(p: Array) -> int: return p[0]))}
	for n: int in s.things.get(1, {}):
		x["thing %d" % n] = s.things[1][n]
	for one: PortPeople.One in field.people.ones.values():
		if one.id < 1000 and field.people.value(one.id, 0x0d):
			x["friend %d" % one.id] = 1
	return x


## Tells what is another than before the step.
func _tell_gains() -> void:
	var now := _owns()
	var told := []
	for k: String in now.merged(_owned):
		var a: Variant = _owned.get(k, 0)
		var b: Variant = now.get(k, 0)
		if str(a) != str(b):
			told.append("%s %s -> %s" % [k, a, b])
	print("   changed: ", ", ".join(told) if told else "nothing")
	_owned = now


## The scenes since number `from` of the list that are no midnight, bed, statue or inn (800, 810): those come whenever they like.
func _of_the_chain(from: int) -> Array:
	return done.keys().slice(from).filter(func(x: String) -> bool: return x.get_slice(".", 0) not in ["800", "810"])


## Plays what has begun, and what follows at once.
func _to_the_end() -> void:
	for i in 90:
		if _scene_runs() or field.fight or field.people.days.fighting:
			if not await _play():
				return
		elif await _tick():
			continue
		elif i > 60 and not _scene_runs() and not field.fight and not field.people.message.up:
			return


## A job as it is offered now: the marks of the others stay.
func _whole_job(n: int) -> void:
	_number = n
	if field.state.flag(OFFERS + 2 * (n - 1), 1) != 1:
		_tell(false, "is not offered: its mark is %d" % field.state.flag(OFFERS + 2 * (n - 1), 1))
		return
	for i in 4 if field.state.vars[19] != n else 0:      # he may have it already
		await _till_he_is_up()
		await _desk(n)
		if field.state.vars[19] == n:
			break
	if _tell(field.state.vars[19] == n, "taken from Thanos"):
		for day in 4:                                    # what has to be hunted is not there every day
			await _job()
			await _to_the_end()
			if field.state.flag(OFFERS + 2 * (n - 1), 1) == 2:
				break
			await _pass_day()
			await _to_the_end()
		_tell(field.state.flag(OFFERS + 2 * (n - 1), 1) == 2, "done")
		_tell_gains()
		_heard_now.clear()
		for i in 4:                                      # and now the report, on which some are paid
			await _till_he_is_up()
			await _desk(n)
			await _to_the_end()
			if field.state.vars[20] == 0:
				break
		_tell(field.state.vars[20] == 0, "reported: %s" % " | ".join(_heard_now))


## Waits until Thanos is behind his desk.
func _till_he_is_up() -> void:
	while field.state.second() / PortState.HOUR < 7 or field.state.second() / PortState.HOUR >= 22:
		await _wait(600)
		await _to_the_end()


## Whoever asks in a scene is told what "say" has ordered, else yes: the first line. A no ends most of these chains for good.
func _choose() -> void:
	var m := field.people.message
	if m.up and m._pages and m._choices():
		var asked := "%d %s" % [m.speaker(), m._pages[m._page]["text"]]
		if asked != _asked:
			_asked = asked
			_line = _lines.pop_front() if _lines else 1
		m._choice = clampi(_line, 1, m._choices())
		field._talk_way = 0
