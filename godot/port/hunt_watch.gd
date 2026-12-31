class_name PortHuntWatch
extends RefCounted
## What hunt.gd watches while it plays: script errors, places, people, pages, darkness, fights, numbers, the clock, saved games, memory.
## Each kind of finding is told once with the seed, the round and the last things that were done; how often it came is counted.

const LATELY := 14                 # so many actions are told with a finding
const PEOPLE_EVERY := 30           # rounds between two looks at everybody
const NUMBERS_EVERY := 60          # and at all the numbers
const GROWTH_EVERY := 600          # and at memory
const OFF_FLOOR := 10              # looks in a row, one in five rounds, that found no floor under him
const FALLS := 300                 # rounds of falling
const STANDS := 6                  # walks in vain, one after the other, that count as stuck
const DARK := 900                  # rounds of black
const LOCKED := 3000               # rounds without the player and without anything going on
const LIES := 1800                 # rounds one who is alive lies on the ground in a fight
const FIGHT := 18000               # rounds of one fight
const FAR := 100000.0              # cm from the middle: lost


## Takes every error the engine or a script reports, from any thread.
class Ear:
	extends Logger
	var heard: Array = []
	var lock := Mutex.new()

	## Notes an error or a warning with the lines that led to it.
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor: bool, type: int, traces: Array[ScriptBacktrace]) -> void:
		var at := "%s:%d %s" % [file.get_file(), line, function]
		var trace := ""
		for t in traces:
			for i in mini(t.get_frame_count(), 7):
				trace += "\n          %s:%d %s" % [t.get_frame_file(i).get_file(), t.get_frame_line(i), t.get_frame_function(i)]
		lock.lock()
		heard.append(["warning" if type == ERROR_TYPE_WARNING else "error", at, rationale if rationale else code, trace])
		lock.unlock()

	## What is only printed is no error.
	func _log_message(_message: String, _error: bool) -> void:
		pass

	## Hands over what was heard since the last time, and forgets it.
	func take() -> Array:
		lock.lock()
		var out := heard
		heard = []
		lock.unlock()
		return out


var hunt: SceneTree                # hunt.gd
var ear := Ear.new()
var found := {}                    # what -> [how often, seed, round]
var noted := {}                    # warnings -> how often
var rooms := {}                    # rooms reached -> how often
var pages := {}                    # pages reached -> how often
const MOST_MEMORY := 4 << 30        # bytes
var counts := {rooms = 0, fights = 0, won = 0, lost = 0, fled = 0, saved = 0, loaded = 0, days = 0, talks = 0, twins = 0, films = 0, links = 0}
var played := 0                    # rounds of all seeds
var fight_for := 0                 # rounds of the fight that runs
var _lately: Array = []
var _field: PortField
var _was := {}                     # values of the round before: clock, rounds, room, day
var _off := 0
var _falls := 0
var _film := 0                     # number of the volty film that was counted last
var _in_vain := 0
var _dark := 0
var _locked := 0
var _sign := 0                     # changes as long as anything goes on
var _growth: Array = []            # [nodes, orphans, MB, objects, ms a round]
var _since := 0                    # usec when the last look at memory was
var _told: Array = []              # lines of the seeds


## of: the hunt itself; its number of the seed and of the round stand in every finding.
func _init(of: SceneTree) -> void:
	hunt = of
	OS.add_logger(ear)


## A new seed: nothing of the one before is compared with it.
func begin(_n: int) -> void:
	_lately = []
	_field = null
	_was = {}
	_off = 0
	_falls = 0
	_in_vain = 0
	_dark = 0
	_locked = 0
	fight_for = 0
	_growth = []
	_since = Time.get_ticks_usec()


## Notes what was done, for the way to repeat a finding; the last LATELY are kept.
func did(what: String) -> void:
	_lately.append("%d %s" % [hunt.rounds, what])
	if _lately.size() > LATELY:
		_lately.pop_front()


## A finding. what names its kind, more is only told with the first of it.
func wrong(what: String, more := "") -> void:
	if found.has(what):
		found[what][0] += 1
		return
	found[what] = [1, hunt.number, hunt.rounds]
	print("WRONG  seed %d, round %d, room %s: %s%s\n       before: %s" % [hunt.number, hunt.rounds, _field.room.id if is_instance_valid(_field) and _field.room else "-", what, more, " | ".join(_lately)])


## What kind of page or object this is, without the prefix of the port's classes.
static func name_of(p: Object) -> String:
	var s: Script = p.get_script()
	return str(s.get_global_name()).trim_prefix("Port") if s else p.get_class()


## Counts a page that was reached.
func page(p: PortPage) -> void:
	pages[name_of(p)] = pages.get(name_of(p), 0) + 1


## Where everybody is and what he does, in one line.
static func trace(f: PortField) -> String:
	if f.fight:
		return "fight " + " ".join(f.fight.fighters.map(func(o: PortFight.Fighter) -> String: return "%d:%s:%d/%.1f:%d" % [o.id, o.actor.at.snappedf(0.1), o.actor.moves.now, o.actor.moves.time, o.values.record["hp"]]))
	return "clock %d jack %s:%d " % [f.state.clock, f.jack.at.snappedf(0.1), f.jack.moves.now] + " ".join(f.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null).map(func(o: PortPeople.One) -> String: return "%d:%s:%d" % [o.id, o.actor.at.snappedf(0.1), o.actor.moves.now]))


# ---- every round

## Everything that is looked at once a round; people, numbers and memory less often. f: the game that runs, null = none.
func look(f: PortField) -> void:
	played += 1
	for e: Array in ear.take():
		if e[0] == "warning":
			noted[e[1] + ": " + e[2]] = noted.get(e[1] + ": " + e[2], 0) + 1
		elif e[1].begins_with("material_storage.cpp") and e[2].contains("\"material\" is null"):      # the renderer without pictures forgets freed materials a round too early
			noted[e[2]] = noted.get(e[2], 0) + 1
		else:
			wrong("%s at %s: %s" % [e[0], e[1], e[2]], e[3])
	if not f or not f.room:
		_field = null
		return
	if f != _field:
		_field = f
		_was = {}
		fight_for = 0
	_look_at_time(f)
	var talks := f.people.talking()
	counts.talks += int(talks and not _was.get("talks", false))
	_was.talks = talks
	if f.room.id != _was.get("room", ""):
		counts.rooms += int(_was.has("room"))
		_was.room = f.room.id
		rooms[f.room.id] = rooms.get(f.room.id, 0) + 1
	if f.note.contains("not moved over") or f.note.contains("not converted"):
		wrong("missing: " + f.note.left(60), ": %s; fight %s, fight room %x" % [f.note, f.people.days.fight, f.people.days.fight_room])
	_look_at_fight(f)
	if not f.page:
		_look_at_picture(f)
	if not f.fight and not f.page:
		_look_at_place(f)
		if hunt.rounds % PEOPLE_EVERY == 0:
			_look_at_people(f)
	if hunt.rounds % NUMBERS_EVERY == 0:
		_look_at_numbers(f.state, f.data)
	if hunt.rounds % GROWTH_EVERY == 0:
		_measure()


## Clock and time played never run backwards, except in scenes.
func _look_at_time(f: PortField) -> void:
	var s := f.state
	if _was.has("clock") and s.clock < _was.clock and not s.flags[0] and not _was.get("scene", 0) and not f.people.scripts.running(1, -1):
		wrong("the clock runs backwards", ": %d to %d" % [_was.clock, s.clock])
	if _was.has("rounds") and s.rounds < _was.rounds:
		wrong("the time played gets less", ": %d to %d" % [_was.rounds, s.rounds])
	if _was.has("clock") and s.clock / PortState.DAY != _was.clock / PortState.DAY:
		counts.days += 1
	_was.clock = s.clock
	_was.rounds = s.rounds
	_was.scene = s.flags[0]


## The clock was put by the tester, it may be earlier now.
func clock_put() -> void:
	_was.erase("clock")


## So was he: that is no way he walked.
func put() -> void:
	_in_vain = 0


## Fights end, HP and gauge stay within their limits, nobody is lost or lies for ever; and how the last one ended.
func _look_at_fight(f: PortField) -> void:
	if not f.fight:
		if fight_for:
			fight_for = 0
			var r: int = f.people.days.last_fight
			counts.won += int(r >> 8 & 0x7f == 1)
			counts.lost += int(r >> 8 & 0x7f == 2)
			counts.fled += int(r & PortFightEnd.FLED != 0)
		return
	if not fight_for:
		counts.fights += 1
	fight_for += int(not f.page)
	if f.fight.blast and f.fight.blast.film and f.fight.blast.film.get_instance_id() != _film:
		_film = f.fight.blast.film.get_instance_id()
		counts.films += 1
	if fight_for == FIGHT:
		wrong("a fight does not end", ": %s" % [f.fight.fighters.map(func(o: PortFight.Fighter) -> Array: return [o.id, o.side, o.values.record["hp"], o.actor.shown, o.actor.at])])
	if not is_finite(f.fight.angle):
		wrong("the camera of a fight looks nowhere")
	for o in f.fight.fighters:
		var hp := int(o.values.record["hp"])
		if hp < 0 or hp > o.values.most_hp():
			wrong("HP in a fight outside 0 to the most", ": %d has %d of %d" % [o.id, hp, o.values.most_hp()])
		var v := (o.actor as PortFighter).volty.points
		if v < 0 or v > PortVolty.FULL:
			wrong("volty points outside 0 to 100", ": %d has %d" % [o.id, v])
		if not o.actor.at.is_finite() or o.actor.at.length() > FAR:
			wrong("a fighter is lost", ": %d at %s" % [o.id, o.actor.at])
		_look_at_pose(o.actor, "%d in a fight" % o.id)
		if (o.actor as PortFighter).lies_since == LIES and not o.actor.defeated:
			wrong("a living fighter does not get up", ": %d, in a link %s" % [o.id, o.actor.link != null])


## No part of anybody is anywhere but in the room.
func _look_at_pose(a: PortActor, who: String) -> void:
	for i in a._is.size():
		if not a._is[i].is_finite():
			wrong("a part without a place: " + who, ": part %d of movement %d at %s, speed %s, place %s, heading %s, size %s, turn %s, lean %s" % [i, a.moves.now, a.moves.time, a.moves.speed, a.at, a.heading, a.moves.size[i] if i < a.moves.size.size() else "-", a.moves.turn[i] if i < a.moves.turn.size() else "-", a.lean])
			return


## Black for long, or locked without anything going on.
func _look_at_picture(f: PortField) -> void:
	_dark = _dark + 1 if not f.people.show.film and maxf(f.people.dark, f._dark.modulate.a) > 0.98 else 0
	if _dark == DARK:
		wrong("the picture stays black", ": scripts %s" % [_runs(f)])
	var free := f.may_open_menu() or f.fight != null
	var now := hash([f.people.message.line, f.people.message._page, f.people.message._shown, f.people.scene, f.people.show.film, int(f.people.show.film_at * 4), f.people.sound.speaking(), f.people.scripts.runs.map(func(r: PortScripts.Run) -> Array: return [r.kind, r.number, r.who, r.pc] if r.kind in [1, 3, 12, 13] else [])])
	_locked = _locked + 1 if not free and now == _sign else 0
	_sign = now
	if _locked == LOCKED:
		wrong("the player does not get him back", ": led %s, talking %s, message %s, night %d, leaving %s, dark %.2f, busy %s; %s; scripts %s" % [f._led, f.people.talking(), f.people.message.up, f.people.days.night, f.people.leaving, f.people.dark, f._busy, _told_of(f.jack), _runs(f)])


## What somebody is about, for a finding.
static func _told_of(a: PortActor) -> String:
	return "%d at %s, movement %d at %.1f, order %d, on point %d of %s, rest %s, drift %s, pull %s, held %s, halted %s, turns %s" % [a.id, a.at, a.moves.now, a.moves.time, a.order, a.to, a.route, a._rest, a._drift, [a.pull.how, a.pull.pushed] if a.pull else "none", a.held, a.moves.halted, a._swing]


## The scenes and scripts of the room that run, for the line of a finding.
func _runs(f: PortField) -> Array:
	return f.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind in [1, 3, 12, 13]).map(func(r: PortScripts.Run) -> String: return "%d:%d of %d at %d waits %s" % [r.kind, r.number, r.who, r.pc, r.waits])


## What lies under a place, asked apart from the game: its own answer is always that of the last one who asked, often a foot.
static func _floor(f: PortField, at: Vector3) -> PortGround:
	var g := PortGround.new()
	g.pieces = f.ground.pieces
	g.under(at)
	return g


## While the player has him Jack stands on the floor, does not fall for ever and is seen.
func _look_at_place(f: PortField) -> void:
	var j := f.jack
	if not j.at.is_finite() or j.at.length() > FAR:
		wrong("Jack is lost", ": %s" % j.at)
	if not f.may_open_menu():
		_off = 0
		_falls = 0
		return
	_off = _off + 1 if hunt.rounds % 5 == 0 and _floor(f, j.at).word < 0 else 0 if hunt.rounds % 5 == 0 else _off
	if _off == OFF_FLOOR:
		wrong("Jack stands outside the floor in room " + f.room.id, ": %s" % j.at)
	_falls = _falls + 1 if j.falling else 0
	if _falls == FALLS:
		wrong("Jack falls and falls in room " + f.room.id, ": %s" % j.at)
	if not j.shown:
		wrong("the player has him, but he is not seen, in room " + f.room.id)


## A walk is over: how far did he get?
func walked(f: PortField, from: Vector3, rounds: int) -> void:
	if rounds < 60:
		return
	_in_vain = _in_vain + 1 if from.distance_to(f.jack.at) < 20 else 0
	if _in_vain == STANDS:
		wrong("Jack is stuck in room " + f.room.id, ": at %s, floor %x, movement %d, bumped %s" % [f.jack.at, f.ground.word, f.jack.moves.now, f.jack.bumped])


## Whoever is seen has a figure, a sound pose and a place on the floor, and is there once only.
func _look_at_people(f: PortField) -> void:
	var here := {}
	for one: PortPeople.One in f.people.ones.values():
		var a := one.actor
		if not a or not a.shown or not f.people.on_stage(one.id):
			continue
		var called := "%d in room %s" % [one.id, f.room.id]
		_look_at_pose(a, called)
		if not a.at.is_finite() or a.at.length() > FAR:
			wrong("somebody is lost: " + called, ": %s" % a.at)
			continue
		if not a.figure and PortPeople.figure_of(f.data, one.id, maxi(one.clothes, 1)):
			wrong("somebody without a figure: " + called)
		if a.at == Vector3.ZERO and not a.hung_on and a.part == "" and one.id & 0xffff < 1000 and not f.state.flags[0]:
			wrong("somebody at the middle of the room: " + called, ": plan %d, kind %d, piece %d" % [one.number, one.kind, one.piece])
		if one.id & 0xffff < 1000 and a.clear > 0.5:
			var n := one.id & 0xffff
			if here.has(n) or n == 1:
				wrong("the same person twice: " + called)
			here[n] = true
		if a.on_ground and not a.hung_on and a.part == "" and f.ground:
			var y := _floor(f, a.at)
			if y.word >= 0 and a.at.y > y.y + 100:
				wrong("somebody under the floor: " + called, ": %.0f, floor %.0f" % [a.at.y, y.y])


## Everything the game counts, against the limits of the original.
func _look_at_numbers(s: PortState, data: String) -> void:
	for who: int in s.records:
		var r: Dictionary = s.records[who]
		if not r.has("hp"):
			continue
		_within("HP", who, r["hp"], 0, PortRecords.most_hp(r))
		_within("the most HP", who, r["hp_most"], 0, maxi(int(r["hp_limit"]), 9999))
		_within("money", who, r["money"], 0, PortRecords.MOST_MONEY)
		_within("experience", who, r["experience"], 0, PortRecords.MOST_EXPERIENCE)
		_within("level", who, r["level"], 1, PortRecords.MOST_LEVEL)
		for k: String in ["atk", "def", "eva", "luk"]:
			_within(k, who, r[k], 0, 999)
		_within("affection", who, r["affection"], -1000, 1000)
	for who: int in s.things:
		for n: int in s.things[who]:
			var many := int(s.things[who][n])
			var single := PortBag.single(data, n)
			_within("number of a thing", who, many, 1, PortBag.PLACES if single else PortBag.PILE)
			if s.wears(who, n) > many:
				wrong("more in use than there is", ": %d has %d of %d, wears %d" % [who, many, n, s.wears(who, n)])
		if PortBag.places(s, data, who) > PortBag.PLACES:
			wrong("more than 100 places taken", ": by %d" % who)
	for who: int in s.worn:
		for n: int in s.worn[who]:
			if not s.things.get(who, {}).has(n):
				wrong("wears what he does not have", ": %d wears %d" % [who, n])
		if who == 1:
			var kinds := {}
			for n: int in s.worn_by(who):                    # scene 800 puts two weapons on some of the others; that is the original's
				var k := int(PortBag.thing(data, n).get("kind", 0))
				kinds[k] = kinds.get(k, 0) + 1
			for k: int in [1, 2]:
				if kinds.get(k, 0) > 1:
					wrong("two %s at once" % ["", "weapons", "clothes"][k], ": %d wears %s" % [who, s.worn_by(who)])
	var who_is_with := {}
	for p: Array in s.party:
		if who_is_with.has(p[0]):
			wrong("twice in the party", ": %d" % p[0])
		who_is_with[p[0]] = true
	if s.party.size() > 5:
		wrong("more than five in the party")
	if s.party and not who_is_with.has(1) or s.leads != 1 and not who_is_with.has(s.leads):
		noted["party without its leader or Jack: %s, leads %d" % [s.party, s.leads]] = 1


## A number of somebody lies between these two. who: person, for the finding.
func _within(what: String, who: int, x: int, least: int, most: int) -> void:
	if x < least or x > most:
		wrong("%s outside %d to %s" % [what, least, "the most" if what == "HP" else str(most)], ": %d has %d of %d" % [who, x, most])


# ---- saved games

## d: what was read from the file just now, f: the game that has begun with it. What people have must be the same to the last piece;
## flags, variables and plans may be changed by the scripts that a room starts with, so of them only is told.
func loaded(f: PortField, d: Dictionary) -> void:
	counts.loaded += 1
	_field = f
	_was = {}
	var now: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(f)))
	if now.room != d.room:
		wrong("loading: another room", ": %s, was %s" % [now.room, d.room])
	if Vector3(now.at[0], now.at[1], now.at[2]).distance_to(Vector3(d.at[0], d.at[1], d.at[2])) > 5:
		wrong("loading: he stands elsewhere", ": %s, was %s" % [now.at, d.at])
	if absf(angle_difference(now.heading, d.heading)) > 0.01:
		wrong("loading: he looks elsewhere", ": %s, was %s" % [now.heading, d.heading])
	for k: String in d.state:
		var a: Variant = JSON.to_native(d.state[k])
		var b: Variant = JSON.to_native(now.state.get(k))
		if k in ["flags", "vars"]:
			for i in mini(a.size(), b.size()):
				if a[i] != b[i] and (i > PortSave.FLEETING if k == "flags" else i > 0):
					var what := "after loading %s %x is %d, was %d" % [k, i, b[i], a[i]]
					noted[what] = noted.get(what, 0) + 1
		else:
			_compare("state." + k, a, b)
	var plans := 0
	for who: String in d.plans:
		plans += int(now.plans.get(who) != d.plans[who])
	if plans:
		noted["after loading other plans"] = noted.get("after loading other plans", 0) + plans
	var book: Dictionary = JSON.to_native(d.book)
	var book_now: Dictionary = JSON.to_native(now.book)
	for who: Variant in book:
		for k: Variant in book[who]:
			if k != PortPeople.JUST_LOADED and book_now.get(who, {}).get(k) != book[who][k]:
				var what := "after loading value %x of somebody is another" % k
				_say("value %x of %s: %s, was %s, plan %s, was %s" % [k, who, book_now.get(who, {}).get(k), book[who][k], now.plans.get(str(who)), d.plans.get(str(who))])
				noted[what] = noted.get(what, 0) + 1


## Where a game stands, for the comparison of one that was loaded with the same one that went on.
func course(f: PortField) -> Dictionary:
	var flags := {}
	for i in range(PortSave.FLEETING + 1, f.state.flags.size()):
		if f.state.flags[i]:
			flags[i] = f.state.flags[i]
	var where := {}
	var there := []
	for one: PortPeople.One in f.people.ones.values():
		if one.guest:                                    # the script of the room brings him or does not, by its flags: as for one who comes back
			continue
		where[one.id] = [one.room, one.number, one.ends]
		if one.actor and one.id != 1:
			there.append(one.id)
	return {room = f.room.id, at = f.jack.at, flags = flags, party = str(f.state.party), things = str(f.state.things), worn = str(f.state.worn), where = where, there = there,
		clock = f.state.clock / 3600, free = f.may_open_menu(), scene = f.state.flags[0], words = f.people.message.up}


## A line for whoever wants every action written down.
func _say(what: String) -> void:
	if hunt.says:
		print("   " + what)


## More memory than any of these checks may take: it says so and ends the program, before the computer has none left for others. where: what was going on.
static func bound(where: String) -> void:
	if OS.get_static_memory_usage() > MOST_MEMORY:
		print("WRONG  more than 4 GB of memory: %s" % where)
		print("1 WRONG")
		OS.kill(OS.get_process_id())


## A game was loaded in the middle of this.
func odd(what: String) -> void:
	counts["in " + what] = counts.get("in " + what, 0) + 1


## Both should have come to the same. People walk about by chance: whoever is only in another room for a moment is noted, not called wrong.
func same_course(a: Dictionary, b: Dictionary) -> void:
	counts.twins += 1
	if a.room != b.room:
		noted["twins: another room"] = noted.get("twins: another room", 0) + 1
		_say("twins: room %s, was %s, he stood at %s, a scene %d" % [b.room, a.room, a.at, a.scene])
		return
	for k: String in ["party", "things", "worn"]:
		if a[k] != b[k]:
			wrong("twins: %s is another after loading" % k, ": %s, was %s" % [b[k].left(300), a[k].left(300)])
	if absi(a.clock - b.clock) > 60:
		noted["twins: another time"] = noted.get("twins: another time", 0) + 1
	if a.free and not b.free:
		noted["twins: he is not free"] = noted.get("twins: he is not free", 0) + 1
		_say("twins: not free in room %s, a scene %d, words %s; was %d, %s" % [b.room, b.scene, b.words, a.scene, a.words])
	for i: int in a.flags.keys() + b.flags.keys():
		if a.flags.get(i, 0) != b.flags.get(i, 0):
			var what := "twins: flag %x is %d in place of %d" % [i, b.flags.get(i, 0), a.flags.get(i, 0)]
			noted[what] = noted.get(what, 0) + 1
	var gone: Array = a.where.keys().filter(func(who: int) -> bool: return not b.where.has(who))
	if gone:
		wrong("twins: people are missing after loading", ": %s" % [gone])
	for who: int in a.where:
		if b.where.has(who) and a.where[who][1] != b.where[who][1]:
			noted["twins: another plan"] = noted.get("twins: another plan", 0) + 1
	gone = a.there.filter(func(who: int) -> bool: return not who in b.there and not (b.where.has(who) and b.where[who][0] != a.where[who][0]))
	if gone:
		var what := "twins: in the room, but not after loading"
		noted[what] = noted.get(what, 0) + 1
		if hunt.says:
			print("   not there after loading: %s, room %s" % [gone, a.room])


## What was saved (a) and what is there after loading (b) are the same; else the finding names the entries that differ.
func _compare(what: String, a: Variant, b: Variant) -> void:
	if a == b:
		return
	var more := ""
	if a is Dictionary and b is Dictionary:
		for k: Variant in a:
			if not b.has(k) or b[k] != a[k]:
				more += " %s: %s, was %s;" % [k, str(b.get(k, "nothing")).left(160), str(a[k]).left(160)]
		for k: Variant in b:
			if not a.has(k):
				more += " %s is new: %s;" % [k, str(b[k]).left(160)]
	elif a is PackedByteArray and b is PackedByteArray:
		var which := []
		for i in mini(a.size(), b.size()):
			if a[i] != b[i]:
				which.append("%x: %d" % [i, b[i]])
		more = " " + ", ".join(which.slice(0, 20))
	else:
		more = " %s, was %s" % [str(b).left(200), str(a).left(200)]
	wrong("after loading %s is another" % what, ":" + more.left(900))


## The state the story robot keeps (story_check.gd), as a saved game.
static func of_robot(path: String, data: String) -> Dictionary:
	var was: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not was is Dictionary or not was.has("flags") or not was.get("room"):
		return {}
	var s := PortState.new()
	for i: float in was.flags:
		s.flags[int(i)] = 1
	s.vars = PackedInt32Array(was.vars)
	s.clock = int(was.clock)
	s.leads = 1
	for p: Array in was.party:
		s.party.append([int(p[0]), p[1]])
	for name: String in ["things", "worn"]:
		var to := {}
		for who: String in was.get(name, {}):
			to[int(who)] = {}
			for k: String in was[name][who]:
				to[int(who)][int(k)] = int(was[name][who][k])
		s.set(name, to)
	for who: String in was.get("records", {}):
		var r: Dictionary = was.records[who]
		for k: String in r:
			if r[k] is float:
				r[k] = int(r[k])
		if r.has("hp"):                                  # the robot makes Jack stronger than he can be
			r["hp"] = mini(r["hp"], PortRecords.most_hp(r))
		s.records[int(who)] = r
	for who: int in s.worn:                              # older states still have things in use that were taken away
		for n: int in s.worn[who].keys():
			if not s.things.get(who, {}).has(n):
				s.worn[who].erase(n)
	var state := {}
	for name: String in PortSave._kept(s):
		state[name] = JSON.from_native(s.get(name))
	var plans := {}
	for who: String in was.get("plans", {}):
		plans[who] = [int(was.plans[who][0]), int(was.plans[who][1]), 0, 0]
	var walk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % was.room)))
	var g := PortGround.open(walk)
	var spot := g.entry(1)
	if not spot and g.spots:
		spot = g.entry(int(g.spots.keys()[0]))
	if not spot:
		return {}
	return {format = PortSave.FORMAT, version = PortSave.VERSION, date = "", room = was.room, at = [spot[0].x, spot[0].y, spot[0].z], heading = spot[1], by_bed = true, level = 1, music = [-1, 0],
		state = state, plans = plans, book = JSON.from_native({}), days = JSON.from_native({last_fight = 0, fight_room = 0, back = -1, marks = {}})}


# ---- growth, and the end

## Notes nodes, nodes without a parent, memory in MB, objects and ms a round since the last time.
func _measure() -> void:
	var now := Time.get_ticks_usec()
	_growth.append([Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT), (now - _since) / 1000.0 / GROWTH_EVERY])
	_since = now


## A seed is over: its line with memory and time.
func end() -> void:
	look(null)
	var g := _growth
	var first: Array = g[0] if g else [0, 0, 0, 0, 0]
	var most := first.duplicate()
	for x: Array in g:
		for i in 5:
			most[i] = maxf(most[i], x[i])
	print("seed %d: %d rounds; at its end %d nodes without a parent, %.0f MB, %d objects; nodes %d, at most %d; %.1f ms a round, at most %.1f; so far %d rooms entered, %d of them different, %d fights, %d loaded, at most %.0f MB" % [hunt.number, hunt.rounds, Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT), first[0], most[0], first[4], most[4], counts.rooms, rooms.size(), counts.fights, counts.loaded, OS.get_static_memory_peak_usage() / 1048576.0])


## One line about the memory in the middle of a long seed.
func memory() -> void:
	print("   seed %d, round %d: %.0f MB, %d objects, %d nodes without a parent, %d rooms" % [hunt.number, hunt.rounds, OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), rooms.size()])


## Which stores of the game (static variables) hold how many objects, the most first. What grows from seed to seed is one of them.
func holds() -> void:
	var all := []
	var stores := []
	for name in DirAccess.get_files_at("res://port"):
		if name.get_extension() != "gd" or name.ends_with("_check.gd"):
			continue
		var from := load("res://port/" + name) as GDScript
		for p: Dictionary in from.get_property_list():
			var x: Variant = from.get(p.name)
			if p.name in ["script", "script/source"] or not (x is Array or x is Dictionary):
				continue
			stores.append(x)
			var n := _objects(x)
			if n > 50:
				all.append([n, "%s %s (%d)" % [name, p.name, x.size()]])
	all.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	print("   all stores together %d objects, the running game %d, the engine counts %d" % [_objects(stores), _objects((Engine.get_main_loop() as SceneTree).root), Performance.get_monitor(Performance.OBJECT_COUNT)])
	print("   holds: ", ", ".join(all.slice(0, 12).map(func(a: Array) -> String: return "%s %d" % [a[1], a[0]])))


## Objects in a store: in lists, in their own script's variables, and children of nodes. Each once.
static func _objects(first: Variant) -> int:
	var seen := {}
	var left := [first]
	while left:
		var x: Variant = left.pop_back()
		if x is Array:
			for e: Variant in x:
				if e is Object or e is Array or e is Dictionary:
					left.append(e)
		elif x is Dictionary:
			for e: Variant in x.values():
				if e is Object or e is Array or e is Dictionary:
					left.append(e)
		elif is_instance_valid(x) and not seen.has(x.get_instance_id()):
			seen[x.get_instance_id()] = true
			if x is Node:
				left.append_array(x.get_children(true))
			if x.get_script():
				for p: Dictionary in x.get_property_list():
					if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
						left.append(x.get(p.name))
	return seen.size()


## All seeds are over: rooms and pages reached, what was done, warnings, and every kind of finding once.
func report() -> void:
	print("played %.2f hours of the game; %d rooms: %s" % [played / 216000.0, rooms.size(), " ".join(rooms.keys())])
	print("pages: %s" % [pages])
	print("done: %s" % [counts])
	for w: String in noted:
		print("note, %d times: %s" % [noted[w], w.left(300)])
	print("---- found")
	for w: String in found:
		print("%5d times, first with seed %d in round %d: %s" % [found[w][0], found[w][1], found[w][2], w.left(260)])
	print("%d WRONG" % found.size())
