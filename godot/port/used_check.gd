extends SceneTree
## Every thing that can be used in a fight, used once, without pictures: -s port/used_check.gd
## For each: is it taken from the bag, does its figure fly, does it work, on whom, how many rounds after the movement began, and does nothing stay behind. A list and "N WRONG".

const FOE := 1020  # creature
const LONGEST := 400               # rounds; everything is over by then
const SWORD := 81  # Jack's weapon
const HURT := 5  # HP left before something that heals

var data := ""  # folder of the converted data
var wrong := 0  # how many tests failed
var state: PortState  # of the game
var fight: PortFight  # the one that runs
var jack: PortFighter  # who uses them
var friend: PortFighter  # another of his side
var foe: PortFighter  # the first of the others


## Begins; the rest has to wait for pictures.
func _init() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_go.call_deferred()


## A new fight of Jack, person 2 and person 47 against two creatures; nobody acts by himself.
func _start() -> void:
	if fight:
		fight.free()
	state = PortState.new()
	state.things[1] = {SWORD: 1}
	state.worn[1] = {SWORD: 1}                           # with bare hands he has no movement for a throw
	fight = PortFight.new(data)
	root.add_child(fight)
	fight.end = PortFightEnd.new(PortFightEnd.USUAL)
	var order := []
	for i in 2:
		order.append({who = FOE, copy = i, words = [1 + i | PortFight.NO_SCRIPT << 16, 0, 1]})
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	fight.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, [1, 2, 47], 1, {}, false, state)
	jack = fight.led.actor
	for f in fight.fighters:
		(f.actor as PortFighter).brain = null
	friend = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 0 and f != fight.led)[0].actor
	foe = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor
	for i in 30:                                         # they come to stand
		fight.step()


## Uses thing n on this one. Returns [rounds until it was used up, rounds until something changed for him, rounds until nothing of it was left, changed for whom, missiles made].
func _use(n: int, on: PortFighter) -> Array:
	var out := [-1, -1, -1, [], fight.missiles.sent]
	var before := _all()
	fight.thing = PortFightThing.open(fight, n, jack, on)
	if not fight.thing:
		return out
	var gone := [false]
	fight.thing.used_up = func() -> void: gone[0] = true
	for i in LONGEST:
		fight.step()
		if gone[0] and out[0] < 0:
			out[0] = i
		var now := _all()
		for k in now.size():
			if now[k] != before[k]:
				if out[1] < 0:
					out[1] = i
				if not k in out[3]:
					out[3].append(k)
		if fight.card and out[1] < 0:
			out[1] = i
		if not fight.thing and not fight.things_used and not fight.missiles.all:
			out[2] = i
			break
		if fight.card:
			break
	out[4] = fight.missiles.sent - int(out[4])
	return out


## What can change for each fighter: HP, ailment, how many effects for a time, whether he stands, whether he runs away.
func _all() -> Array:
	return fight.fighters.map(func(f: PortFight.Fighter) -> Array:
		var a := f.actor as PortFighter
		return [int(f.values.record["hp"]), a.effects.ailment, a.effects._for_a_time.size(), a.defeated, fight.end.runs_away(a)])


## All of them.
func _go() -> void:
	PortHarm.luck = func() -> float: return 0.5
	var things: Array = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/things.json"))).keys()
	var many := 0
	for x: String in things:
		var n := int(x)
		_start()
		var t := fight.data.thing(n)
		if not PortFightThing.possible(t):
			continue
		many += 1
		var effect := int(t.effect) & 0xfff
		var on: PortFighter = foe if PortFightThing.whom(t) == PortFightThing.FIGHTER else friend
		var all_of_us := PortFightThing.whom(t) == PortFightThing.FRIENDS
		var figures := 1
		for f in fight.fighters:                         # so that there is something to mend
			if effect in [22, 92]:
				f.values.record["hp"] = HURT
			elif effect in range(10, 20) and f.side == 0 and (all_of_us or f.actor == on):
				(f.actor as PortFighter).effects._take(mini(effect - 9, 9), 5000.0)
		if effect == PortFightThing.NECTAR:
			friend._faints()
			friend.shown = false
		if all_of_us:
			figures = 3
		if PortThingShow.LIGHTS.get(n, 0):
			figures *= 2
		if n == PortThingShow.FLEE_BALL:
			figures = 2
		elif n == PortThingShow.NECTAR or not effect:
			figures = 0
		var holds := jack.effects.holds()                # he himself is not to be ill, or he uses nothing
		if holds or jack.effects.ailment:
			jack.effects.cure()
		var got := _use(n, null if all_of_us else on)
		var mine := [0, 1, 2] if all_of_us else [fight.fighters.find(fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor == on)[0])]
		if all_of_us and effect == 19:
			mine = [1, 2]                                # Jack was well already: he is made well before, or he could use nothing
		var right: bool = got[0] >= 0 and got[4] == figures
		if effect == PortFightThing.ANALYSIS:
			right = right and fight.card != null and fight.card.who == on
		elif effect:
			got[3].sort()
			if effect < 10:                              # a bag strikes everybody it touches: the other creature stands beside this one
				got[3] = got[3].filter(func(k: int) -> bool: return k != 4)
			right = right and got[3] == mine and got[2] >= 0
		if effect == PortFightThing.FLEE:
			right = got[0] >= 0 and got[3] == [0, 1, 2]
		if not right:
			wrong += 1
		print("%s  %s %s: effect %d, for %d; used up after %d rounds, works after %d on %s, over after %d; %d figures of %d" % ["right" if right else "WRONG", x, t["name"], effect, PortFightThing.whom(t), got[0], got[1], got[3], got[2], got[4], figures])
		if fight.card:
			print("       ", fight.card.texts)
	# powder on himself strikes nobody else; hit before the script begins the thing is not used up; a goal that falls gets nothing
	_start()
	var himself := _use(856, jack)
	_tell("powder on himself", himself[3], [0])
	_start()
	fight.thing = PortFightThing.open(fight, 856, jack, foe)
	var gone := [false]
	fight.thing.used_up = func() -> void: gone[0] = true
	for i in 10:
		fight.step()
	jack.throw_with(5, 1, 0)
	jack.hurt = PortFighter.FALLS
	for i in 5:
		fight.step()
	_tell("hit while he swings: the powder stays in the bag", [gone[0], fight.thing], [false, null])
	_start()
	friend.values.record["hp"] = HURT
	fight.thing = PortFightThing.open(fight, 823, jack, friend)
	for i in 8:
		fight.step()
	friend.die()
	for i in 200:
		fight.step()
	_tell("who falls before the light is there gets nothing, and it goes", [friend.defeated, fight.things_used.size(), fight.missiles.all.size()], [true, 0, 0])
	print("%d things; used_check: %d WRONG" % [many, wrong])
	OS.kill(OS.get_process_id())


## One line of the result: what is, and what it should be. Counts the wrong ones.
func _tell(what: String, here: Variant, there: Variant) -> void:
	if here != there:
		wrong += 1
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])
