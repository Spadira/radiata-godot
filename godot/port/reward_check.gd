extends SceneTree
## Levels, rewards and the ends of fights:  -s port/reward_check.gd -- FILE     FILE = records of people in saved games of the original,
## [person, level, experience, most HP, ATK, DEF, EVA, LUK, ...] each

var data := ProjectSettings.globalize_path("res://").path_join("../data")  # folder of the converted data
var right := {}  # test -> how often it was right
var wrong := {}  # test -> how often not


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test; the first four of a kind that differ are printed.
func tell(what: String, ours: Variant, real: Variant) -> void:
	var fits := str(ours) == str(real)
	var where: Dictionary = right if fits else wrong
	where[what] = where.get(what, 0) + 1
	if not fits and wrong[what] <= 4:
		print("%s: %s, should be %s" % [what, ours, real])


## Levels, what scripts read, fights.
func _go() -> void:
	await process_frame
	_levels()
	_scripts()
	_fights()
	_learning()
	_rising()
	_limits()
	_brought()
	_removed()
	_room_for_story()
	_healed_behind()
	_copies()
	_leader_down()
	print("right: ", right, "\nwrong: ", wrong)
	var bad := 0
	for what: String in wrong:
		bad += int(wrong[what])
	print("%d WRONG" % bad)
	OS.kill(OS.get_process_id())


## Everybody's level and values by experience beside those of saved games, given at once and in two parts; then all 99 levels.
func _levels() -> void:
	var file := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args() else ""
	if not file:
		return
	for x: Array in JSON.parse_string(FileAccess.get_file_as_string(file)):
		var who := int(x[0])
		var s := PortState.new()
		var r := PortRecords.of(s, data, who)
		if not r or int(x[2]) < r["experience"]:
			continue
		PortRecords.give(s, data, who, int(x[2]) - int(r["experience"]))
		tell("level by experience", r["level"], int(x[1]))
		if r["level"] == int(x[1]):
			var whole := PortState.new()                    # and in two parts it is the same
			var q := PortRecords.of(whole, data, who)
			var half := (int(x[2]) - int(q["experience"])) / 2
			PortRecords.give(whole, data, who, half)
			PortRecords.give(whole, data, who, int(x[2]) - int(q["experience"]))
			tell("in two parts", q, r)
			var more: bool = r["level"] > PortRecords._start[str(who)]["level"]
			tell("numbers after %s" % ("levels" if more else "nothing"), PortRecords.GROWS.map(func(k: String) -> int: return r[k]), x.slice(3, 8).map(func(n: float) -> int: return int(n)))
	for who in [1, 2, 3]:                                # all 99 levels, one after the other
		var s := PortState.new()
		var r := PortRecords.of(s, data, who)
		for l in range(int(r["level"]) + 1, 100):
			var to := PortRecords.needs(data, r["curve"], l)
			PortRecords.give(s, data, who, to - 1 - int(r["experience"]))
			var before: int = r["level"]
			PortRecords.give(s, data, who, 1)
			tell("every level", [before, r["level"]], [l - 1, l])


## What scripts read and write of a record, and the limits of it.
func _scripts() -> void:
	var s := PortState.new()
	PortRecords.set_value(s, data, 1, 0, 9999)
	tell("scripts", PortRecords.value(s, data, 1, 0), 89)
	PortRecords.set_value(s, data, 1, 0x44, 63)
	tell("scripts", PortRecords.value(s, data, 1, 0x43), 2 if PortRecords.needs(data, s.records[1]["curve"], 2) <= 63 else 1)
	tell("scripts", PortRecords.value(s, data, 1020, 0), 0)
	PortRecords.set_value(s, data, 2, 9, -5000)
	tell("scripts", PortRecords.value(s, data, 2, 9), -1000)


## A fight in a real room, without figures. rules: won, lost, third.
func _fight(rules: Array, s: PortState, foes: Array, with: Array = [1]) -> PortFight:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new(rules)
	var order := []
	for i in foes.size():
		order.append({who = foes[i][0] if foes[i] is Array else foes[i], copy = foes[i][1] if foes[i] is Array else i, words = [1 + i | PortFight.NO_SCRIPT << 16, 0, 1]})
	s.party = with.filter(func(n: int) -> bool: return n != 1).map(func(n: int) -> Array: return [n, false])
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, with, 1, {}, false, s)
	f.fighters[0].values.weapon = f.data.thing(_of_sort(f.data, 1))
	return f


## Whom a scene script has brought in the middle of the fight: money and experience grow, but nothing is left behind and what the person before may leave stays noted. And none of a thing makes no line.
func _brought() -> void:
	var people: Dictionary = PortRecords.more(data)["people"]
	var paying := people.keys().filter(func(k: String) -> bool: return int(k) > 3 and people[k].has("pays") and int(people[k]["pays"][0]) > 0 and int(people[k]["pays"][1]) > 0)
	var one := int(paying[0])                            # two people who pay, each with a marked thing that comes in pieces and one that comes by luck
	var two := int(paying[1])
	var by_piece := int(PortRecords.more(data)["by_piece"][0])
	var s := PortState.new()
	for who: int in [one, two]:
		s.things[who] = {by_piece: 2, 838: 1}
		s.marks[who] = {by_piece: true, 838: true}
	var f := _fight([[12, 0], [5, 0], [0, 0]], s, [one, 1020, two])
	var foes := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != 0)
	var r := PortRewards.new(s, data)
	tell("the personal item is chosen at entry", (foes[0].actor as PortFighter).has_along, 838)
	var sample := PortState.new()
	var blade := _of_sort(f.data, 1)
	sample.things[one] = {blade: 3, 838: 1}
	sample.marks[one] = {blade: [0, 2], 838: true}
	sample.lies[one] = [blade, 838, blade, blade]
	var choices := PortTheft._marked_entries(sample, data, one)
	tell("two marked blades and one legacy mark have three chances", [choices.size(), choices.count(blade), choices.count(838)], [3, 2, 1])
	s.marks[one].erase(838)
	r._defeated(foes[0], f)
	tell("a listed person leaves", [r.things, r._lucky[0]], [[[by_piece, 2, one]], 838])
	for i: int in [1, 2]:
		var had := [r.dagols, r.experience, r.things.duplicate(true), r._lucky.duplicate()]
		foes[i].joined = true
		foes[i].values.record["leaves_chance"] = 100     # a creature that would surely leave its things
		r._defeated(foes[i], f)
		var what: String = ["", "a creature brought by the script", "a person brought by the script"][i]
		tell(what + " pays", [r.dagols > had[0], r.experience > had[1]], [true, true])
		tell(what + " leaves nothing", [r.things, r._lucky], had.slice(2))
	r._add(900, 0, 0)
	tell("none of a thing", r.things.size(), 1)
	f.queue_free()


## Fighters_Remove: who still falls when the fight is decided gives practice and nothing else. Rule 8: their leader is gone.
func _removed() -> void:
	var foe: Dictionary = PortFightData.new(data).record(1020)
	for late: int in [0, 20]:
		var s := PortState.new()
		var f := _fight([[8, 0], [5, 0], [0, 0]], s, [1020, 1020])
		var r := PortRewards.new(s, data)
		_play(f, {1: 5, 2: 5 + late}, r)
		tell("gone with their leader" if not late else "still falling when their leader is gone", [r.practice[0], r.dagols, r.experience], [2, int(foe["dagols"]) * (1 if late else 2), int(foe["experience"]) * (1 if late else 2)])
		f.queue_free()


## Items_Add: what belongs to the story has ten places of its own, and takes none of the hundred.
func _room_for_story() -> void:
	var story := range(1, 1000).filter(func(n: int) -> bool: return PortBag.important(data, n) and PortBag.thing(data, n).get("name", "") != "")
	var s := PortState.new()
	s.things[1] = {81: PortBag.PLACES - 1}
	for n: int in story.slice(0, 5):
		s.things[1][n] = 1
	var r := PortRewards.new(s, data)
	r.things = [[838, 3, 0], [81, 1, 0], [story[5], 1, 0]]
	var out := {left = []}
	r._into_bag(out)
	tell("99 places and 5 things of the story: a pile fits, another weapon not, one more of the story does", [s.things[1].get(838, 0), s.things[1][81], s.things[1].get(story[5], 0), out.left], [3, PortBag.PLACES - 1, 1, [[81, 1]]])


## Fight_CountUp comes before Fight_AfterScene: a companion with Saint's Trophy who is poisoned at the end likes the leader no better for it, and is healed then.
func _healed_behind() -> void:
	var s := PortState.new()
	s.things[2] = {627: 1}
	s.worn[2] = {627: 1}
	var f := _fight([[12, 0], [5, 0], [0, 0]], s, [1020], [1, 2])
	var r := PortRewards.new(s, data)
	var over := _play(f, {2: 5}, r)
	var a := f.fighters[1].actor as PortFighter
	a.effects.fall_ill(PortEffects.POISONED, PortEffects.SURELY_FOREVER)
	var likes := int(s.records[2]["affection"])
	f.close()
	r.hand_out(f, over)
	tell("an ailment that goes behind the fight: friendship, ailment", [int(s.records[2]["affection"]) - likes, a.effects.ailment], [0, PortEffects.POISONED])
	a.effects.heal_after()
	tell("then he is well, and it is seen", [a.effects.ailment, int(s.records[2]["ailment"]), "cured" in a.signs_due], [0, 0, true])
	f.queue_free()


## Fighter_Setup: a copy that comes without the person himself has no ability; beside him it shares his.
func _copies() -> void:
	var usual := [[12, 0], [5, 0], [0, 0]]
	for x: Array in [[[[210, 101], [211, 101]], [0, 0]], [[[210, 0], [211, 0]], [20, 3]], [[[210, 101], [210, 0], [211, 0]], [20, 3]]]:
		var f := _fight(usual, PortState.new(), x[0])
		tell("abilities of %s" % [x[0]], [int((f.fighters[1].actor as PortFighter).effects.much(103)), int(f.fighters[-1].values.record["luk_bonus"])], x[1])
		f.queue_free()


## Fight_AfterScene: the player's own fighter stays and cheers, whatever his HP, and the camera takes him when the last striker is down himself.
func _leader_down() -> void:
	var s := PortState.new()
	var f := _fight([[12, 0], [5, 0], [0, 0]], s, [1020], [1, 2])
	var r := PortRewards.new(s, data)
	var over := _play(f, {2: 5}, r)
	var me := f.led.actor as PortFighter
	var friend := f.fighters[1].actor as PortFighter
	(f.fighters[2].actor as PortFighter).beaten_by = friend
	(f.fighters[2].actor as PortFighter).beaten_at = 5
	for a: PortFighter in [me, friend]:
		a.values.record["hp"] = 0
		a.defeated = true
		a._be_hurt(PortHarm.FALLS, 0, 0, false)
	f.close()
	var show := PortResultShow.new(f, data, r.hand_out(f, over), PortSound.new())
	show.step(false)
	tell("both are down: Jack is there and cheers, his friend is away, the camera takes Jack", [me.shown, me.moves.now, friend.shown, show._winner == me], [true, PortResultShow.CHEERS, false, true])
	show.free()
	f.queue_free()


## Plays it to its end; falls: number of the fighter -> the round in which they are defeated.
func _play(f: PortFight, falls: Dictionary, r: PortRewards, most := 3000) -> int:
	for i in most:
		for n: int in falls:
			if falls[n] == i:
				var a := f.fighters[n].actor as PortFighter
				a.values.record["hp"] = 0
				a.defeated = true
				a.taken["by"] = f.fighters[0].actor
				a.beaten_by = f.fighters[0].actor
				a._be_hurt(PortHarm.FALLS, 0, 0, false)
		if f.get_meta("changes", -1) == i:               # another weapon meanwhile
			f.fighters[0].values.weapon = f.data.thing(_of_sort(f.data, 2))
		f.step()
		var over := f.end.step(f)
		r.collect(f)
		if over:
			return over
	return 0


## A fight in which everybody falls whose number is in `falls`; before(fight) sets it up. [what was handed out, the fight, the rewards, the state].
func _won(s: PortState, foes: Array, with: Array, falls: Dictionary, before := Callable()) -> Array:
	var f := _fight([[12, 0], [5, 0], [0, 0]], s, foes, with)
	if before.is_valid():
		before.call(f)
	var r := PortRewards.new(s, data)
	var over := _play(f, falls, r)
	var out := r.hand_out(f, over)
	f.queue_free()
	return [out, f, r, s]


## Number of the first weapon of this sort.
func _of_sort(of: PortFightData, sort: int) -> int:
	for n in range(1, 1000):
		var t := of.thing(n)
		if t and int(t["kind"]) == 1 and int(t["weapon"]["sort"]) == sort:
			return n
	return 0


## Fight_CountUp: a companion who was in a link and stands at the end of a won fight is counted, and with the 15th fight the leader learns that companion's ability, once.
func _learning() -> void:
	var s := PortState.new()
	var linked := func(f: PortFight) -> void: (f.fighters[1].actor as PortFighter).was_linked = true
	var mine := int(PortRecords.of(s, data, 2)["ability"])
	var flags := PortRewards.ABILITIES + (mine - 1) * 3
	var x: Array = _won(s, [1020], [1, 2], {2: 5})
	tell("without a link nothing is counted", s.records[2]["links"], 0)
	x = _won(s, [1020], [1, 2], {1: 5, 2: 9}, linked)
	tell("who has fallen is not counted", s.records[2]["links"], 0)
	for i in 14:
		x = _won(s, [1020], [1, 2], {2: 5}, linked)
	tell("14 fights in a link", [s.records[2]["links"], s.flag(flags, 2), x[0].learned], [14, 0, []])
	var kept := PortState.new()                          # as a saved game keeps it
	for name: String in PortSave._kept(s):
		kept.set(name, JSON.to_native(JSON.parse_string(JSON.stringify(JSON.from_native(s.get(name))))))
	x = _won(kept, [1020], [1, 2], {2: 5}, linked)
	tell("the 15th, after loading", [kept.records[2]["links"], kept.flag(flags, 2), x[0].learned], [15, 1, [mine]])
	tell("not in use by itself", kept.records[1]["ability"], s.records[1]["ability"])
	tell("on the pages", [mine in PortCombo.abilities(kept, data), mine in PortCompanion.abilities(kept, data, 47)], [true, true])
	kept.set_flag(flags, 2, 3)
	x = _won(kept, [1020], [1, 2], {2: 5}, linked)
	tell("once only, and never lowered", [kept.records[2]["links"], kept.flag(flags, 2), x[0].learned], [16, 3, []])
	kept.records[2]["links"] = 100
	_won(kept, [1020], [1, 2], {2: 5}, linked)
	tell("counted to 100", kept.records[2]["links"], 100)
	var show := PortResultShow.new(x[1], data, {}, PortSound.new(), null, false, null)
	show.won = {people = [], abilities = [], learned = [mine], link = 0, attacks = [], mastered = [], left = []}
	var said := show._tell()
	tell("told on the page", [said.size(), said[0].what, said[0].how], [1, PortRecords.more(data)["abilities"][mine - 1], "ability"])


## An ability that rises with the fight counts at once: the bonus in the record is that of the new level.
func _rising() -> void:
	var s := PortState.new()
	var r := PortRecords.of(s, data, 1)
	var ability := 0
	for k: String in PortBag.more(data).abilities:       # one that adds to a value, and more with the second level
		var of: Array = PortBag.more(data).abilities[k]
		if PortBonus.NAMES.get(int(of[0]), "") == "atk" and int(of[2]) > int(of[1]):
			ability = int(k)
	r["ability"] = ability
	r["ability_level"] = 1
	r["ability_points"] = 6
	PortBonus.renew(s, data, 1)
	var before: int = r["atk_bonus"]
	var x: Array = _won(s, [1020], [1], {1: 5})
	var of: Array = PortBag.more(data).abilities[str(ability)]
	tell("a risen ability counts at once", [x[0].abilities, r["atk_bonus"] - before], [[[1, ability, 2]], int(of[2]) - int(of[1])])


## The average luck without whom a scene has brought, an empty place in the list of links, and the most points of an ability.
func _limits() -> void:
	var s := PortState.new()
	var f := _fight([[12, 0], [5, 0], [0, 0]], s, [1020], [1, 2])
	var helper: PortFight.Fighter = f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.id == 2)[0]
	for x: PortFight.Fighter in f.fighters:
		if x.side == 0:
			x.values.record["luk"] = 999 if x == helper else 8
			x.values.record["luk_bonus"] = 0
	var usual := PortHarm.luck
	PortHarm.luck = func() -> float: return 0.0          # 0 + 1 against 2 * 20, and 503 / 8 = 62 with the helper
	for joined: bool in [false, true]:
		helper.joined = joined
		var r := PortRewards.new(s, data)
		r._lucky = [838, 20]
		r._luck(f)
		tell("the luck of one %s" % ("brought by a scene does not count" if joined else "from the beginning counts"), r.things.size(), int(not joined))
	PortHarm.luck = usual
	s = PortState.new()
	s.set_flag(PortRewards.LINK_ORDER + 4, 3, 3)         # the first place is empty
	s.set_flag(PortRewards.LINK_COUNT, 7, PortRewards.LINK_EVERY - 1)
	var out := {link = 0}
	PortRewards.new(s, data)._link(out)
	tell("an empty place of the links is passed over", [out.link, s.flags[PortRewards.LINKS], s.flags[PortRewards.LINKS + 3]], [3, 0, 1])
	var one := PortRecords.of(s, data, 1)
	one["ability"] = 1
	one["ability_level"] = 5
	one["ability_points"] = 159
	for i in 2:
		PortRewards.new(s, data)._ability(1, one, true, {abilities = []})
	tell("an ability counts to 160", [one["ability_points"], s.flag(PortRewards.ABILITY_POINTS, 7)], [160, 160])


## Short fights with every way to end, and what they bring.
func _fights() -> void:
	PortHarm.luck = func() -> float: return 0.0          # every die falls on its lowest
	var all := func(rules: Array, falls: Dictionary, foes: Array, with: Array = [1]) -> Array:
		var s := PortState.new()
		var f := _fight(rules, s, foes, with)
		var r := PortRewards.new(s, data)
		var over := _play(f, falls, r)
		return [over, f, r, s, r.hand_out(f, over)]
	var usual := [[12, 0], [5, 0], [0, 0]]
	var foe: Dictionary = PortFightData.new(data).record(1020)
	var x: Array = all.call(usual, {1: 5, 2: 9}, [1020, 1020])
	tell("won", x[0], 0x10c)
	tell("pays", [x[4].dagols, x[4].experience], [2 * int(foe["dagols"]), 2 * int(foe["experience"])])
	tell("purse", PortRecords.value(x[3], data, 1, 6), x[4].dagols)
	tell("experience of Jack", x[3].records[1]["experience"], x[4].experience)
	tell("practice", x[2].practice, [2, 0, 0, 0])
	tell("equal things in one line", x[4].things, [[838, 2, 0]])
	var r := PortRewards.new(PortState.new(), data)
	for e: Array in [[838, 3, 0], [723, 200, 5], [81, 2, 0], [723, 100, 6], [838, 1, 7]]:      # 81 is a weapon
		r._add(e[0], e[1], e[2])
	tell("lines", r.things, [[838, 4, 0], [723, 255, 5], [81, 1, 0], [81, 1, 0]])
	r._add(81, 40, 0)
	r._add(900, 1, 0)
	r._add(838, 1, 0)
	tell("30 lines, and they still grow", [r.things.size(), r.things[0]], [30, [838, 5, 0]])
	print("things: ", x[4].things, "  leaves: ", foe["leaves"], " ", foe["leaves_chance"])
	var sword := func(f: PortFight) -> void: f.set_meta("changes", 7)      # the first falls by the sword he comes with, the second by a weapon of the second kind
	x = _won(PortState.new(), [1020, 1020], [1], {1: 5, 2: 9}, sword)
	tell("practice by the weapon at each defeat", [x[2].practice, x[3].vars[PortRewards.PRACTICE], x[3].vars[PortRewards.PRACTICE + 1]], [[1, 1, 0, 0], 1, 1])
	for led in 2:                                        # who is in the player's hand: 0 Jack, 1 the companion; the computer leads the other
		for by in 2:                                     # and whose blow it is
			var g := _fight(usual, PortState.new(), [1020], [1, 2])
			g.led = g.fighters[led]
			var foe_of := g.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != 0)[0].actor as PortFighter
			foe_of.defeated = true
			foe_of.beaten_by = g.fighters[by].actor
			var of := PortRewards.new(PortState.new(), data)
			of.collect(g)
			tell("practice, %s led by the player, struck by %s" % [["Jack", "the companion"][led], ["Jack", "the companion"][by]], of.practice, [int(by == 0), 0, 0, 0])
			g.queue_free()
	x = all.call(usual, {0: 5}, [1020])
	tell("the leader is down", x[0], 0x205)
	x = all.call([[12, 0], [0, 0], [36, 0]], {0: 5}, [1020])
	tell("no rule for it: over", [x[0], x[4], x[3].records[1]["hp"], x[3].records[1]["experience"]], [0x400, {}, 1, 0])
	x = all.call([[0, 0], [0, 0], [4, 1800]], {}, [1020])
	tell("the orcs of 502.14, time", [x[0], int(x[1].end.time), x[4]], [0x304, 1800, {}])
	x = all.call([[0, 0], [4, 1800], [0, 0]], {1: 5}, [1020, 1020])
	tell("502.30, time", x[0], 0x204)
	x = all.call(usual, {1: 5, 2: 20}, [1020], [1, 2])       # fighters: 0 Jack, 1 the companion, 2 the foe
	tell("a companion falls", [x[0], x[3].records[2]["hp"], x[3].records[2]["experience"] - int(PortRecords._start["2"]["experience"]), x[3].records[2]["affection"]], [0x10c, 1, 0, 75])
	x = all.call(usual, {2: 20}, [1020], [1, 2])
	tell("a companion stands", [x[3].records[2]["experience"] - int(PortRecords._start["2"]["experience"]), x[3].records[2]["affection"]], [int(foe["experience"]), 101])
	x = all.call(usual, {5: 20}, [1020], [1, 2, 3, 8, 47])   # the leader counts beside four others here, for he is not in the list
	tell("four with a place", x[4].people.map(func(p: Dictionary) -> int: return p.who), [1, 2, 3, 8, 47])
	var sorted := PortState.new()
	x = _won(sorted, [1020], [1, 2, 3, 47], {4: 20}, func(_f: PortFight) -> void: sorted.party = [[1, 0], [47, 0], [3, 0], [2, 0]])
	tell("the rows stand as the party does", x[0].people.map(func(p: Dictionary) -> int: return p.who), [1, 47, 3, 2])
	x = _won(PortState.new(), [1020], [1, 2, 3, 8, 47, 5], {4: 5, 5: 6, 6: 20})
	tell("a fifth is a guest", [x[0].people.map(func(p: Dictionary) -> int: return p.who), x[3].records[5]["experience"] - int(PortRecords._start["5"]["experience"]), x[3].records[47]["affection"] - int(PortRecords.more(data)["people"]["47"]["affection"]), x[3].records[5]["affection"] - int(PortRecords.more(data)["people"]["5"]["affection"])], [[1, 2, 3, 8, 47], 0, -25, 0])
	for side in 2:                                       # running away
		var s := PortState.new()
		var f := _fight(usual, s, [1020, 1020], [1, 2])
		var from := f.fighters[0 if side == 0 else 2].actor.at
		tell("may flee", f.end.flee(f, side), true)
		var over := _play(f, {}, PortRewards.new(s, data), 200)
		print("side %d ran %.0f cm in %d rounds: %x" % [side, from.distance_to(f.fighters[0 if side == 0 else 2].actor.at), f.end.time, over])
	PortHarm.luck = func() -> float: return randf()
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var ground := PortGround.open(info)
	var near := 0
	for k: String in ground.spots:
		var at: Vector3 = ground.entry(int(k))[0]
		var to := PortFightEnd.edge(ground, at)
		near += int(to.is_finite())
	print("a wall found from %d of %d places" % [near, ground.spots.size()])
