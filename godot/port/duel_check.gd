extends SceneTree
## Duels of the leader against single persons: who is kicked often enough challenges him. Played with the player's own button from the first kick to the end of the words behind the fight.
## godot --headless -s port/duel_check.gd -- [FIRST LAST] [won] [lost] [fled] [told] [night] [load] [beside] [tomorrow] [agreed]          persons by number; without an ending all three
## For each person of the day who has such a fight (script 300 of kind 2) and each plan of his: the kick that starts it, who fights, the words afterwards, where both stand, his marks,
## and what comes when he is kicked once more. night, load: he sleeps, or the game is saved and loaded, between the first and the second kick; beside: somebody walks with him.
## tomorrow: the next day he can be challenged again. agreed: only the duels some of them agree to in a talk, with what comes of them.

const SIDES := [[0, 0x3f5], [1, 0x418], [2, 0x419]]      # side of the story, its last mark
const ENDINGS := ["won", "lost", "fled"]
## Whose words behind the fight have a part of their own when it was agreed in a talk and not begun by a kick (flag 208 is 0): how far his own story is then -> is he a friend after won, lost, fled?
const AGREED := {
	"9/1": {1: [0, 0, 0]}, "9/2": {5: [1, 0, 0]}, "12/1": {1: [1, 0, 0]}, "13/1": {1: [1, 0, 0]}, "15/1": {2: [1, 0, 0]}, "17/1": {1: [1, 0, 0]}, "23/1": {1: [1, 0, 0]}, "54/1": {1: [1, 0, 0]}, "62/1": {1: [1, 0, 0]},
	"71/1": {0: [1, 0, 0]}, "75/1": {1: [1, 0, 0]}, "76/1": {1: [0, 0, 0], 2: [0, 0, 0], 3: [0, 0, 0]}, "77/1": {1: [0, 0, 0], 5: [1, 0, 0]}, "78/2": {1: [1, 0, 0]}, "81/1": {2: [0, 0, 0]}, "85/1": {0: [1, 0, 0]},
	"94/1": {2: [1, 1, 1]}, "143/1": {0: [1, 0, 0]}, "179/5": {0: [1, 0, 0]}, "180/1": {3: [0, 0, 0], 4: [1, 1, 1]}, "189/5": {0: [0, 0, 0], 4: [1, 0, 0]}, "204/1": {0: [0, 0, 0]}, "208/1": {6: [1, 1, 1]}, "219/1": {0: [1, 0, 0]},
	"220/1": {3: [1, 0, 0]}, "221/1": {0: [1, 0, 0]}, "224/2": {0: [0, 0, 0]}, "226/1": {0: [1, 0, 0]}, "227/1": {0: [1, 0, 0]}, "247/1": {0: [1, 0, 0], 1: [1, 0, 0]}}
const STORY := 0x12                # value of a person: how far his own story is
const KICKED := 0x208              # flag: the last word was a kick
const DUEL := "300"                # his script that orders the fight
const BEHIND := [805, 1]           # scene and script behind every duel, and behind no other fight
const SILENT := ["97/1"]           # his lines for behind the fight are empty
const NO_BIT := ["60/2"]           # his script keeps nothing when he is beaten
const WORDS := "299"               # and the one with the words behind it
const GIVEN := 1                   # weight of a plan the check gives, as the scripts give theirs: his own scene may take it away again
const KICKS := 5                   # more than anybody needs
const NEAR := 25.0                 # cm he may stand beside the place he had before

var robot := PortFriendRobot.new()
var wrong := 0                     # how many cases have a fault
var played := 0                    # fights
var _direct := 0                   # kicks of the case at hand that did not come from the button, though the button was tried
var _by_hand := 0                  # cases with such a kick: they say nothing about the button and are no cases of the last line
var _cases := 0                    # all others
var never: Array = []              # persons nobody could be found for
var told := false                  # print everything that was said


## Begins; the rest is _go().
func _initialize() -> void:
	_go()


## Everybody asked for.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var numbers := Array(args).filter(func(x: String) -> bool: return x.is_valid_int()).map(func(x: String) -> int: return int(x))
	var ends := ENDINGS.filter(func(x: String) -> bool: return x in args)
	told = "told" in args
	between = ["night", "load"].filter(func(x: String) -> bool: return x in args)
	beside = "beside" in args
	tomorrow = "tomorrow" in args
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	Room.bare = true
	var field := PortField.new()
	root.add_child(field)
	field.start(data, Mods.new("", true), "a3", 1)
	robot.take(field)
	field.fights = true
	for who in range(numbers[0] if numbers else 2, (numbers[1] if numbers.size() > 1 else numbers[0] if numbers else PortPeople.PEOPLE) + 1):
		if "agreed" in args:
			_agreed(who, ends if ends else ENDINGS)
		else:
			_person(who, ends if ends else ENDINGS)
		await process_frame
	print("not met on any side: %s" % [never])
	print("%d fights in %d s; %d cases in which the button did not reach him and the kick was given directly" % [played, Time.get_ticks_msec() / 1000, _by_hand])
	print(preload("res://port/verdict.gd").line("duel_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Somebody is looked for in every hour of the day, and Jack goes into his room. false = he is not to be seen.
func _meet(who: int) -> bool:
	robot.watch = _note_place.bind(who)
	_there = false
	var met := _look_for(who)
	_there = true
	return met


## Goes to his room at every full hour until he can be spoken to.
func _look_for(who: int) -> bool:
	var f := robot.field
	for h: int in range(8, 24) + range(0, 8):
		robot.hour("%d:20" % h)
		var one: PortPeople.One = f.people.ones.get(who)
		if not one or one.room == PortPeople.NOWHERE:
			continue
		if f.people.room != one.room or not one.actor:
			if not f.enter("%x" % one.room, 1):
				continue
			robot.play(6)
			robot._until_calm()
			one = f.people.ones.get(who)
		for i in PortFriendRobot.STAYS_NEAR:             # he may just be busy, or walk past something
			if one and one.actor and one.actor.shown and f.people.temper(one) < 3 and robot._before(one):
				return true
			if not one or not one.actor:
				break
			robot.play(30)
	return false


## All plans of one person in which he has a duel, each on the first side of the story on which he follows it.
func _person(who: int, ends: Array) -> void:
	var file: Dictionary = robot.field.people._file_of(who)
	var plans := file.keys().filter(func(k: String) -> bool: return file[k].get("2", {}).has(DUEL) and _challenges(file[k].get("12", {})))
	if not plans:
		return
	var seen := {}
	for side: Array in SIDES:
		if seen.size() == plans.size():
			break
		robot.begin(side[0], side[1], [])
		var one: PortPeople.One = robot.field.people.ones.get(who)
		if not one or not str(one.number) in plans or seen.has(one.number):
			continue
		var plan := one.number
		for i in ends.size():
			if i or told:
				robot.begin(side[0], side[1], [])
			if not _duel(who, plan, side[0], ends[i]):
				break
			seen[plan] = true
	for plan: String in plans:                           # what he follows at another time of the story only
		if seen.has(int(plan)):
			continue
		for ending: String in ends:
			robot.begin(0, SIDES[0][1], [])
			var one: PortPeople.One = robot.field.people.ones.get(who)
			if one and robot.field.people.give_plan(one, int(plan), GIVEN) and _duel(who, int(plan), 0, ending):
				seen[int(plan)] = true
		if not seen.has(int(plan)):
			never.append("%d/%s" % [who, plan])


## The duels of one person that were agreed in a talk: the fight and the words behind it, for every point of his own story at which there is one, on each plan that has it.
func _agreed(who: int, ends: Array) -> void:
	var f := robot.field
	var p := f.people
	for key: String in AGREED.keys().filter(func(x: String) -> bool: return int(x.get_slice("/", 0)) == who):
		var plan := int(key.get_slice("/", 1))
		var stories: Dictionary = AGREED[key]
		var met := false
		for story: int in stories:
			for ending: String in ends:
				var side := _with_plan(who, plan)
				if side < 0:
					continue
				var one: PortPeople.One = p.ones[who]
				met = true
				f.state.flags[KICKED] = 0
				p.set_value(who, STORY, story)
				p.scripts.start(2, int(DUEL), who)
				for i in 300:
					robot._round(i)
					if f.fight:
						break
				if not f.fight:
					_tell(who, plan, side, ending, ["the fight does not begin"], "agreed, story %d" % story)
					continue
				played += 1
				var room := f._home[0] as int
				_end(ending)
				var said := robot.log.size()
				for i in 6000:
					robot._round(i)
					if not f.fight:
						break
				var why := []
				if f.fight or not robot._until_calm():
					why.append("does not end: %s" % robot.log[-1])
				var again := f.fight != null
				var friend := int(robot.friend(who))
				if friend != stories[story][ENDINGS.find(ending)]:
					why.append("friend %d" % friend)
				if f.people.dark > 0:
					why.append("dark")
				one = p.ones.get(who)
				_tell(who, plan, side, ending, why, "agreed, story %d, then %d; bits %x, friend %d, room %x then %x, plan %d, seen %s%s" % [story, p.value(who, STORY), p.value(who, 0x1d), friend, room, p.room, one.number,
						one.actor != null and one.actor.shown, ", another fight" if again else ""])
				if told:
					print("          ", robot.log.slice(said))
		if not met:
			never.append(key)


## A new game on the side of the story on which he follows this plan and can be met; if there is none, he is given the plan. -1 = not to be met.
func _with_plan(who: int, plan: int) -> int:
	for side: Array in SIDES:
		robot.begin(side[0], side[1], [])
		var one: PortPeople.One = robot.field.people.ones.get(who)
		if one and one.number == plan and _meet(who):
			return side[0]
	robot.begin(0, SIDES[0][1], [])
	var one: PortPeople.One = robot.field.people.ones.get(who)
	return 0 if one and robot.field.people.give_plan(one, plan, GIVEN) and _meet(who) else -1


## Does a script for a kick name the one that orders the fight? 16 of them do not, though there is a fight: those persons can be kicked for ever.
func _challenges(kick: Dictionary) -> bool:
	return kick.values().any(func(words: Array) -> bool: return words.any(func(w: Variant) -> bool: return int(w) == int(DUEL)))


## The button to kick, as close before him as a kick reaches. false = he was not hit, or does not answer.
func _boot(who: int) -> bool:
	var f := robot.field
	var one: PortPeople.One = f.people.ones.get(who)
	if not one or not one.actor:
		return false
	for far: float in [90.0, 70.0, 110.0]:
		for k in 8:
			if not one.actor:                            # he has left the room
				return false
			var a := one.actor.heading + k * TAU / 8
			var at := one.actor.at + Vector3(sin(a), 0, cos(a)) * far
			f.ground.under(at)
			var on := f.ground.word >> 16 & 255 if f.ground.word >= 0 else 0
			if f.ground.piece < 0 or on and on <= 100:
				continue
			f.jack.enter(f.ground, at, atan2(-sin(a), -cos(a)))
			f._kick = true
			for i in 40:
				robot._round(1)
				if f.people.scripts.running(12, -1, who):
					return true
				if f.people.message.up or f.state.flags[0]:
					robot._until_calm()
					return false
	return false


## The kick itself, where the button has not reached him: the rest of the case can still be seen, but it is no case for the button.
func _directly(one: PortPeople.One) -> bool:
	if not one.actor:
		return false
	robot._before(one)
	var taken := robot.field.people.kicked(one)
	_direct += int(taken)
	return taken


## One duel to its end. false = he was not to be met.
func _duel(who: int, plan: int, side: int, ending: String) -> bool:
	var f := robot.field
	var p := f.people
	var why: Array = []
	_direct = 0
	if beside:
		f.state.party.assign([[1, false], [45 if who != 45 else 27, false]])
	_over = false
	robot.watch = _note_place.bind(who)
	_there = false
	if not robot._to(who, PackedStringArray(["kick", str(who)]), true) or not p.ones.get(who) or not p.ones[who].actor:
		print("      %d plan %d: %s" % [who, plan, robot.log[-1]])
		return false
	if p.ones[who].number != plan:                       # 191 is on plan 2 only until his scene is over
		_tell(who, plan, side, ending, why, "a scene of his has given him plan %d before anybody can kick him" % p.ones[who].number)
		return true
	var kicks := 1
	var counts := [p.value(who, 0x10)]
	var by_button := 0
	if between:
		var had: int = counts[0]
		if "night" in between:
			robot.night(8)
			had = 0 if p.value(who, 0x23) else had       # a few begin anew every night
		if "load" in between:
			robot._load()
			f = robot.field
			p = f.people
			f.fights = true
		var now := p.value(who, 0x10)
		counts.append(now)
		if now != had:
			why.append("after %s the count is %d, not %d" % [between, now, had])
		if not _meet(who):
			if why:
				_tell(who, plan, side, ending, why, "not met again after %s" % [between])
				return true
			print("      %d plan %d: not met again after %s" % [who, plan, between])
			return true
	_there = false                                       # until his script orders the fight
	while kicks < KICKS and not (f.fight and _there):
		p._rest_from_talk = 0
		robot.play(60)
		if f.fight and not _there:                       # somebody who walks about has caught Jack meanwhile
			robot._until_calm()
		var hit := _boot(who)
		by_button += int(hit)
		if not hit:
			var one: PortPeople.One = p.ones.get(who)
			if not one or not one.actor or not _directly(one):
				why.append("takes no kick %d (talk %d, temper %d, marks %d)" % [kicks + 1, one.talk if one else -1, p.temper(one) if one else -1, one.actor.marks if one and one.actor else -1])
				break
		kicks += 1
		for i in 1500:
			robot._round(i)
			if f.fight and _there or not f.fight and not p.holds_leader() and not p.days.fighting and not f.state.flags[0] and i > 5:
				break
		counts.append(p.value(who, 0x10))
	if not f.fight and counts.max() == 0:                # at this point of the story his script says something and counts nothing
		_tell(who, plan, side, ending, why, "%d kicks, his script does not count them: no fight" % kicks)
		return true
	if not f.fight:
		_tell(who, plan, side, ending, why + ["no fight after %d kicks, counts %s" % [kicks, counts]], "")
		return true
	played += 1
	_over = true
	var one: PortPeople.One = p.ones[who]
	var room := f._home[0] as int
	var foes := f.fight.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.side == 1).map(func(x: PortFight.Fighter) -> int: return x.id)
	var ours := f.fight.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.side == 0).map(func(x: PortFight.Fighter) -> int: return x.id)
	if ours != [1]:                                      # whoever walks with him stays out of it
		why.append("on his side: %s" % [ours])
	if not foes:
		why.append("against nobody")
	var jack_at: Vector3 = p.back_at
	var hp := [p.value(1, 0), 0]                         # Jack's before the fight and after its first half second
	robot.play(30)
	hp[1] = f.fight.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.id == 1).map(func(x: PortFight.Fighter) -> int: return x.values.record["hp"])[0] if f.fight else -1
	_end(ending)
	var said := robot.log.size()
	var rounds := 0
	while f.fight and rounds < 6000:
		robot._round(rounds)
		rounds += 1
	if f.fight:
		_tell(who, plan, side, ending, why + ["the fight does not end"], "")
		return true
	var first := p.ones.get(who) as PortPeople.One      # as the room shows again
	var stood: Vector3 = _places.get(who, Vector3.INF)
	var there := first.actor.at if first and first.actor else Vector3.INF
	var calm := robot._until_calm()
	var result := p.days.last_fight
	var lines := robot.log.slice(said).filter(func(x: String) -> bool: return x.begins_with("  %d:" % who))
	if not calm:
		why.append("STAYS: %s" % robot.log[-1])
	if f.room.id != "%x" % room:
		why.append("back in room %s, not %x" % [f.room.id, room])
	if Vector2(f.jack.at.x - jack_at.x, f.jack.at.z - jack_at.z).length() > NEAR:
		why.append("Jack stands %.0f cm away" % jack_at.distance_to(f.jack.at))
	one = p.ones.get(who)
	var went := one and not one.actor and one.room != room      # he was on the last piece of his way out: that counts as gone, and scene 805 waits a second for him and says nothing, in the original too
	var speaks: bool = p._file_of(who).get(str(plan), {}).get("2", {}).has(WORDS)      # a dozen plans have the fight and nothing for behind it: no words, no bit
	if not lines and not went and speaks and not "%d/%d" % [who, plan] in SILENT:
		why.append("says nothing")
	var is_friend := robot.friend(who)                   # person 208 counts kicks in his own story and is a friend after the fifth
	if p.value(who, 0x1e) != int(ending == "won") and not went and speaks:
		why.append("value 1e is %d" % p.value(who, 0x1e))
	if (p.value(who, 0x1d) & 128 != 0) != (ending == "won") and not went and speaks and not is_friend and not "%d/%d" % [who, plan] in NO_BIT:
		why.append("own bits %x" % p.value(who, 0x1d))
	var moved := ""                                      # his script puts him back to where this part of it begins, as the original's does
	if went:
		moved = "has left for room %x" % one.room
	elif not one or not one.actor:
		why.append("is gone: room %x, kind %d piece %d, %s to %s, his clock %s, change %d" % [one.room if one else -1, one.kind if one else -1, one.piece if one else -1, one.begins / 3600 if one else 0, one.ends / 3600 if one else 0,
				one.clock / 3600 if one else 0, one.change if one else -1])
	else:
		if one.talk:
			why.append("still in a talk")
		if stood.is_finite() and there.is_finite() and there.distance_to(stood) > NEAR:
			moved = "%.0f cm (%s to %s, kind %d piece %d)" % [there.distance_to(stood), stood.round(), there.round(), one.kind, one.piece]
	var after := ""
	if one and one.actor and not is_friend:
		p._rest_from_talk = 0
		robot.play(60)
		var from := robot.log.size()
		var now := p.ones.get(who) as PortPeople.One
		if now and now.actor:                            # who is late for the next part of his day does not answer (Person_React)
			after = "late, no answer" if now.hurries else "no answer: does %d, talk %d, marks %d, kind %d piece %d, runs %s" % [p.value(who, 0x11), now.talk, now.actor.marks, now.kind, now.piece, p.scripts.runs.filter(func(x: PortScripts.Run) -> bool: return x.who == who).map(func(x: PortScripts.Run) -> String: return "%d.%d at %d" % [x.kind, x.number, x.pc])]
		else:
			after = "gone meanwhile"
		var forgot: bool = p.value(who, 0x23) and p.value(who, 0x10) == 1      # another part of his day has begun since: his kicks count from 1 again (ActorValue_DoingNow)
		if p.ones.get(who) and p.ones[who].actor and (_boot(who) or p.ones.get(who) and _directly(p.ones[who])):
			for i in 1500:
				robot._round(i)
				if f.fight or not p.holds_leader() and not p.days.fighting and not f.state.flags[0] and i > 5:
					break
			var again := f.fight != null
			after = "again: %s%s" % ["fight" if again else "words", ", he does something else now and has forgotten the kicks" if forgot else ""]
			if again == (forgot or ending == "won" and speaks):
				why.append("kicked again: %s" % ["a fight" if again else "none"])
			if again:
				_end("won")
				for i in 6000:
					if not f.fight:
						break
					robot._round(i)
				robot._until_calm()
			if told:
				print("          ", robot.log.slice(from))
	if tomorrow and not is_friend and not went:
		robot.night(8)
		if p.value(who, 0x1d) & 128:                     # his script of the night takes it back, for 274 of them
			why.append("still counts as beaten the next day")
		var count := p.value(who, 0x10)
		if _meet(who):
			p._rest_from_talk = 0
			if not _boot(who) and p.ones.get(who):
				_directly(p.ones[who])
			for i in 1500:
				robot._round(i)
				if f.fight or not p.holds_leader() and not p.days.fighting and not f.state.flags[0] and i > 5:
					break
			after += "; next day count %d, then %d: %s" % [count, p.value(who, 0x10), "fight" if f.fight else "words"]
			if (f.fight != null) != (count >= 2):
				why.append("the next day: %s" % ["a fight" if f.fight else "none"])
			if f.fight:
				_end("won")
				for i in 6000:
					if not f.fight:
						break
					robot._round(i)
				robot._until_calm()
	_tell(who, plan, side, ending, why, "room %x, kicks %d (%d by button) %s, foes %s, result %x, friend %s, HP %s and %d, moved %s, %s" % [room, kicks, by_button, counts, foes, result, is_friend, hp, p.value(1, 0), moved if moved else "no", after])
	if told:
		for l: String in robot.log:
			print("          ", l)
	return true


var between: Array = []            # what happens between the first and the second kick
var tomorrow := false              # he is kicked again the next day
var beside := false                # somebody walks with him
var _places := {}                  # person -> where he stood when the fight began


var _there := true                 # his script has ordered the fight; before that every fight is one with others on the way, and is won


## Keeps where he stands, until the fight has begun.
func _note_place(who: int) -> void:
	if (robot.field.people.days.fighting or robot.field.fight) and robot.field.state.after == BEHIND:
		_there = true
	if robot.field.fight and not _there:
		if told:
			print("          another fight in room %x against %s, Jack has %d HP" % [robot.field.people.room, robot.field.fight.fighters.map(func(x: PortFight.Fighter) -> int: return x.id), robot.field.people.value(1, 0)])
		_end("won")
	var one: PortPeople.One = robot.field.people.ones.get(who)
	if not robot.field.fight and not robot.field._home and one and one.actor and not _over:
		_places[who] = one.actor.at


var _over := false                 # the fight has been, his place is kept


## The fight ends in this way in its next round, by its own rules.
func _end(ending: String) -> void:
	var fight := robot.field.fight
	for x in fight.fighters:
		var a := x.actor as PortFighter
		if ending == "fled":
			if x.side == 0:
				fight.end.fled[x] = true
		elif (x.side == 1) == (ending == "won"):
			x.values.record["hp"] = 0
			a.defeated = true
			a.gone = true


## One line for a case.
func _tell(who: int, plan: int, side: int, ending: String, why: Array, what: String) -> void:
	wrong += int(not why.is_empty())
	_cases += int(_direct == 0)
	_by_hand += int(_direct > 0)
	print("%s %d plan %d side %d %s: %s %s" % ["WRONG" if why else "direct" if _direct else "right", who, plan, side, ending, what, "; ".join(why)])
