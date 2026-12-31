extends SceneTree
## Volty, ailments and effects: volty_check.gd -- FILE..
## Each FILE is a recording with the gauges in it (what every hit of the original gave both sides, what a volty blow cost); the rest is done with fighters of our own.

const SECOND := 60  # rounds

var _wrong := 0  # how many tests failed
var _asked := 0  # how many there were
var _data := ""  # folder of the converted data


## The recordings, then everything else.
func _init() -> void:
	_data = ProjectSettings.globalize_path("res://").path_join("../data")
	PortFighter.quick = false
	for path in OS.get_cmdline_user_args():
		_gauges(path)
	_buttons()
	_ailments()
	_things_and_commands()
	_blast()
	print("volty_check: %d checks, %d WRONG" % [_asked, _wrong])
	OS.kill(OS.get_process_id())


## One test; says something only when it failed.
func _is(what: String, got: Variant, want: Variant) -> void:
	_asked += 1                                          # an error of the script would leave some out
	if got != want:
		_wrong += 1
		print("WRONG: ", what, ": ", got, " in place of ", want)


## A new fight. party: persons of the player's side, the first leads.
func _fight(order: Array, party: Array, ground: PortGround, clothes := {}) -> PortFight:
	var fight := PortFight.new(_data)
	fight.begin(_data, null, ground, order, party, party[0], clothes, false)
	return fight


## The floor of a room.
func _ground(room: String) -> PortGround:
	return PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(_data.path_join("rooms/%s/walk.json" % room))))


## Two creatures against the first three of the party: [fight, Jack, a creature, person 2]. more: bits for the creatures' order.
func _small(more := 0) -> Array:
	var fight := _fight([{who = 1023, copy = 0, words = [0, 20, 1 | more]}, {who = 1023, copy = 1, words = [0, 20, 1 | more]}], [1, 2, 3], _ground("48"))
	return [fight, fight.led.actor, fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor, fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == 2)[0].actor]


## Every hit of a recording: both gauges have to stand where the original's did.
func _gauges(path: String) -> void:
	var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var order := []
	var clothes := {}
	for k: String in r["who"]:
		var w: Dictionary = r["who"][k]
		var one := {who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(w["place"]), 20, int(w["bits"])]}
		if w["worn"] is Array:
			one["worn"] = w["worn"].map(func(n: float) -> int: return int(n))
		clothes[one.who] = int(w["clothes"])
		order.append(one)
	var fight := _fight(order, [1], _ground(r["room"]), clothes)
	var by := {}
	for f in fight.fighters:
		by["%d#%d" % [f.id, f.copy]] = f.actor
		f.values.record.merge(r["records"]["%d#%d" % [f.id, f.copy]], true)
		f.values.reckon()
	var jack := fight.led.actor as PortFighter
	var foe: PortFighter = by.values().filter(func(f: PortFighter) -> bool: return f.side == 1)[0]
	jack.gauge = r["gauge"][0][0]
	foe.gauge = r["gauge"][0][1]
	var hits := 0
	var good := 0
	for n in range(1, r["rounds"].size()):
		var before: Array = r["rounds"][n - 1]["jack"]
		var now: Array = r["rounds"][n]["jack"]
		if int(now[4]) == 75 and int(before[4]) != 75:
			jack.volty.add(-jack.effects.price(PortVolty.PRICE))
		var some := 0
		for e: Dictionary in r["events"]:
			if int(e["n"]) == n:
				var striker: PortFighter = by[e["by"]]
				PortVolty.earn(striker, by[e["on"]], int(e["loss"]), striker.values.attack, e["by"] == "1#0" and int(now[4]) == 75)
				some += 1
		var want: Array = r["gauge"][n]
		if some:
			hits += some
			good += some if jack.gauge == want[0] and foe.gauge == want[1] else 0
		if jack.gauge != want[0] or foe.gauge != want[1]:
			_wrong += 1
			print("round %d: gauges %d and %d, in the original %d and %d (%d hits)" % [n, jack.gauge, foe.gauge, want[0], want[1], some])
			jack.gauge = want[0]
			foe.gauge = want[1]
	print("%s: %d of %d hits fill the gauges as in the original" % [path.get_file(), good, hits])


## Square alone, held, let go, and with cross before or behind it.
func _buttons() -> void:
	var v := PortVolty.new()
	var came := []
	for n in 12:
		if v.read(true, false) == PortVolty.ASKS_BLOW:
			came.append(n)
	_is("square held", came, [5])
	v.read(false, false)
	_is("square pressed", v.read(true, false), PortVolty.NONE)
	_is("and let go", v.read(false, false), PortVolty.ASKS_BLOW)
	v.read(true, false)
	v.read(true, false)
	_is("square, then cross", v.read(true, true), PortVolty.ASKS_BLAST)
	for n in 20:
		v.read(false, false)
	v.read(false, true)
	_is("cross, then square", v.read(true, true), PortVolty.ASKS_BLAST)


## Each ailment: how long it lasts and what it costs, what keeps it off, shaking it off, blindness, and that it stays after the fight.
func _ailments() -> void:
	PortHarm.luck = func() -> float: return 0.999
	for k in range(1, 10):
		var x := _small()
		var a: PortFighter = x[3]
		var most := int(a.values.record["hp"])
		_is("ailment %d taken" % k, a.effects.fall_ill(k, 1.0), true)
		var rounds := 0
		while a.effects.ailment and rounds < 40 * SECOND and not a.defeated:
			a.effects.tick()
			rounds += 1
		_is("ailment %d lasts" % k, rounds, 40 * SECOND if k == 6 else int(PortEffects.LENGTH[k]))
		var lost := most - int(a.values.record["hp"])
		_is("HP it costs", lost, 13 * int(a.values.record["level"] / 5.0 + 2.99) if k == 6 else 15 * int(a.values.most_hp() * 0.01 + 0.99) if k == 4 else 0)
	PortHarm.luck = func() -> float: return 0.0
	var y := _small()
	_is("bad dice", (y[3] as PortFighter).effects.fall_ill(1, 1.0), false)
	_is("in any case", (y[3] as PortFighter).effects.fall_ill(3, -1.0), true)
	_is("the frozen cannot attack", (y[3] as PortFighter).can_attack(), false)
	var jack: PortFighter = y[1]
	var eva := jack.values.with_bonus("eva")
	jack.effects.fall_ill(8, -1.0)
	_is("blind", jack.values.with_bonus("eva"), 0)
	jack.effects.cure()
	_is("sees again", jack.values.with_bonus("eva"), eva)
	jack.effects.fall_ill(7, -1.0)
	for n in 60:
		jack.effects.shake(1.0)
	_is("shaken off", jack.effects.ailment, 0)
	jack.values.record["ailment"] = 0
	jack.effects.fall_ill(1, -1.0)
	y[0].close()
	_is("paralysis outlasts the fight", jack.values.record["ailment"], 1)
	_is("immune", (_small(15 << 8)[2] as PortFighter).effects.fall_ill(1, 5.0), false)
	PortHarm.luck = func() -> float: return randf()


## Power Injection, Heaven's Gate and a herb, by what they change.
func _things_and_commands() -> void:
	var x := _small()
	var jack: PortFighter = x[1]
	var ridley: PortFighter = x[3]
	var atk := ridley.values.attack
	jack.gauge = 100
	_is("Power Injection given", jack.orders.to_all(PortOrders.POWER_INJECTION, jack.around), true)
	_is("its price", jack.gauge, 80.0)
	for n in 400:
		jack.orders.tick(jack.around)
		PortFighter.clock += 1                        # a figure strikes once in a picture, that is in every second round
		(x[0] as PortFight).missiles.step(1)          # the helper figure brings it
	_is("ATK", ridley.values.attack, atk + 40)
	for n in 1200:
		ridley.effects.tick()
	_is("ATK afterwards", ridley.values.attack, atk)
	ridley.effects.fall_ill(6, -1.0)
	jack.gauge = 100
	jack.orders.to_all(PortOrders.HEAVENS_GATE, jack.around)
	for n in 400:
		jack.orders.tick(jack.around)
		PortFighter.clock += 1                        # a figure strikes once in a picture, that is in every second round
		(x[0] as PortFight).missiles.step(1)          # the helper figure brings it
	_is("Heaven's Gate cures", ridley.effects.ailment, 0)
	_is("and nothing takes hold", ridley.effects.works(null, 1, 100.0), false)
	ridley.values.record["hp"] = 10
	ridley.effects.start([9 << 12 | 22, 90, 0.0])
	_is("a herb", ridley.values.record["hp"], 100)
	_is("effects that do nothing", PortEffects.unknown, {})


## A volty attack for each kind of weapon Jack can wear, and one of a companion by the command.
func _blast() -> void:
	for thing: int in [86, 113, 125, 148]:
		var fight := _fight([{who = 1, copy = 0, words = [0, 20, 0], worn = [thing]}, {who = 1023, copy = 0, words = [0, 20, 1]}], [1], _ground("48"))
		var jack := fight.led.actor as PortFighter
		var foe: PortFighter = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor
		foe.brain = null
		foe.values.record["hp_most"] = 9000
		foe.values.record["hp"] = 9000
		jack.target = foe
		PortFighter.clock = 1000
		jack.volty.points = 100
		var rounds := 0
		var hits := []
		for n in 1200:
			fight.square = n in range(5, 12)
			fight.cross = n in range(5, 12)
			fight.step()
			for d: Dictionary in foe.news:
				hits.append([rounds, d.damage])
			foe.news.clear()
			if fight.blast:
				rounds += 1
			elif rounds:
				break
		print("volty attack with %s: %d rounds, hits at %s, %d HP, gauge %d" % [jack.values.weapon.get("name", "?"), rounds, hits.map(func(h: Array) -> int: return h[0]), 9000 - int(foe.values.record["hp"]), jack.gauge])
		_is("it came", rounds > 0 and hits.size() > 0, true)
		_is("gauge after it", jack.gauge, 0.0)
