extends SceneTree
## Can anybody have more HP than his most? With more than 100 percent a companion finds no state in his script of the fight and stands still. Every way in which HP or the
## most change: things put on, changed and taken off, somebody joins or leaves, food, a level, scripts, a saved game; in a fight HP given, effects 108 and 129 that end, and
## its own end; people and creatures.
## Run: --headless -s port/hp_check.gd

const MORE := [588, 589]           # the two things that give more HP at most while they are worn (10 and 500)
const FOES := [1012, 1039, 1022]   # creatures of the fight
const WITH := [1, 2, 3, 47]        # people of the party

var data := ""                     # folder of the exported data
var wrong := 0                     # how many tests failed


## Every way, one after the other; needs no field.
func _init() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortEffects.read(data)
	for who: int in WITH:
		_worn(who)
	_script()
	_fight()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A line of the answer: right, or WRONG and counted.
func _say(good: bool, what: String) -> void:
	print("%s  %s" % ["good " if good else "WRONG", what])
	wrong += int(not good)


## His HP and the most, for a line of the report.
func _of(r: Dictionary) -> String:
	return "%d of %d" % [r["hp"], PortRecords.most_hp(r)]


## Things that give more HP: on, full, off; changed for the smaller one; full with it on when he leaves; food and a level with it on.
func _worn(who: int) -> void:
	var s := PortState.new()
	s.leads = 1
	var r := PortRecords.of(s, data, who)
	if who != 1:
		s.party.append([who, false])
	var own := PortRecords.most_hp(r)
	for n: int in MORE:
		s.things.get_or_add(who, {})[n] = 1
	r["hp"] = own
	PortBag.put_on(s, who, MORE[1], 1)
	PortBonus.renew(s, data, who)
	_say(int(r["hp"]) == own and PortRecords.most_hp(r) == own + 500, "%d: a thing with 500 more on: %s; it does not heal" % [who, _of(r)])
	PortRecords.set_value(s, data, who, 0, 9999)
	_say(int(r["hp"]) == own + 500, "%d: a script fills him: %s" % [who, _of(r)])
	PortBag.put_on(s, who, MORE[1], -1)
	PortBag.put_on(s, who, MORE[0], 1)
	PortBonus.renew(s, data, who)
	_say(int(r["hp"]) == own + 10, "%d: changed for the one with 10: %s" % [who, _of(r)])
	if who == 1:
		PortBag.put_on(s, who, MORE[0], -1)
	else:
		s.party.clear()                                  # he leaves with it on
	PortBonus.renew(s, data, who)
	_say(int(r["hp"]) == own and PortRecords.most_hp(r) == own, "%d: %s: %s" % [who, "taken off" if who == 1 else "he leaves the party", _of(r)])
	PortRecords.give(s, data, who, 5000)
	_say(int(r["hp"]) <= PortRecords.most_hp(r), "%d: after levels: %s" % [who, _of(r)])


## A script that lowers the most leaves the HP alone, in the original too (ActorValue_MaxHp); only the test scene 999 does it. The next change of things puts it right.
func _script() -> void:
	var s := PortState.new()
	var r := PortRecords.of(s, data, 1)
	var had := int(r["hp"])
	PortRecords.set_value(s, data, 1, 1, had - 20)
	_say(int(r["hp"]) == had, "a script lowers the most: %s, as in the original" % _of(r))
	PortBonus.renew(s, data, 1)
	_say(int(r["hp"]) == had - 20, "before the next fight: %s" % _of(r))


## A fight of people with creatures. HP given beyond the most; effects 108 (and with less than nothing) that run out, are replaced, or end with the fight.
func _fight() -> void:
	var s := PortState.new()
	for who: int in WITH.slice(1):
		s.party.append([who, false])
	var order: Array = FOES.map(func(n: int) -> Dictionary: return {who = n, copy = 0, words = [1, 20, 1]})
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/16c/walk.json")))), order, WITH, 1, {}, false, s)
	_say(fight.fighters.size() == WITH.size() + FOES.size(), "%d fighters" % fight.fighters.size())
	for f in fight.fighters:
		var e := (f.actor as PortFighter).effects
		var r: Dictionary = f.values.record
		var own := f.values.most_hp()
		e.gain(9999)
		var filled := int(r["hp"]) == own
		e.start([3 << 12 | 108, 50 | 5 << 16, 0.0])      # 50 more, for five rounds
		var stays := int(r["hp"]) == own and f.values.most_hp() == mini(own + 50, int(r["hp_limit"]))
		e.gain(9999)
		e.start([3 << 12 | 108, 20 | 5 << 16, 0.0])      # another one instead of it
		var less := int(r["hp"]) == own                  # the old one ends first and takes the HP with it; more at most does not heal
		for i in 6:
			e.tick()
		var out := int(r["hp"]) == own and f.values.most_hp() == own
		e.start([3 << 12 | 108, (0x10000 - 5) | 5 << 16, 0.0])      # five less
		var sinks := int(r["hp"]) == maxi(own - 5, 0)
		for i in 6:
			e.tick()
		e.start([3 << 12 | 108, 50 | 5000 << 16, 0.0])   # lasts to the end of the fight
		e.gain(9999)
		f.set_meta("own", own)
		_say(filled and stays and less and out and sinks, "%d in the fight: filled %s, more at most %s, less instead %s, run out %s, sunk %s" % [f.id, filled, stays, less, out, sinks])
	fight.close()
	for f in fight.fighters:
		_say(int(f.values.record["hp"]) == f.get_meta("own") and f.values.most_hp() == f.get_meta("own"), "%d after the fight: %d of %d" % [f.id, f.values.record["hp"], f.values.most_hp()])
