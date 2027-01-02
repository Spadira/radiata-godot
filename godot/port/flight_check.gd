extends SceneTree
## Those who fly, and the walk up before a big spell: flight_check.gd -- RECORDING [FLYER..] (a fight with companions and three enemies, as h2.json; the enemies are replaced)
## 1. a flyer alone: its height above the ground at the start, while it walks, after fly_height, and thrown down: it has to land, get up and climb back by 10 each round.
## Between them Cepheid, who rises out of the valley of scene 651.
## 2. a whole fight of the party against three of them, minds on, played to its end.
## 3. a mage (person 34 in the place of a companion) far from his target: he has to walk up until the big spell reaches, then prepare and let go; near the target he begins at once.

const MAGE := 34                   # a companion with a big spell, put in the place of person 8
const LONGEST := 60 * 60 * 5       # rounds for the whole fight

const OWN := {1135: 150.0}          # the height in the once-block of its battle script (1012_1)
var _wrong := 0  # how many tests failed


## All three parts for every flyer named, 1135 if none is.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var flyers := args.slice(1) if args.size() > 1 else PackedStringArray(["1135"])
	for who: String in flyers:
		_alone(data, r, int(who))
		_whole(data, r, int(who))
	_out_of_the_depth(data)
	_walk_up(data, r, 1500.0)
	_walk_up(data, r, 0.0)
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## Prints and counts something wrong.
func _bad(what: String) -> void:
	_wrong += 1
	print("   WRONG: " + what)


## The recorded fight anew. flyer: creature in the place of the enemies, 0 = as recorded; mage: person in the place of person 8, 0 = nobody.
func _fight(data: String, r: Dictionary, flyer: int, mage := 0) -> PortFight:
	var order := []
	var clothes := {}
	var copy := 0
	for k: String in r["who"]:
		var o: Dictionary = r["who"][k]
		var who := int(k.get_slice("#", 0))
		if who == 8 and mage:
			order.append({who = mage, copy = 0, words = [int(o["place"]), 20, int(o["bits"])]})
		elif who > 1000 and flyer:
			order.append({who = flyer, copy = copy, words = [int(o["place"]), 20, int(o["bits"])]})
			copy += 1
		else:
			order.append({who = who, copy = int(k.get_slice("#", 1)), words = [int(o["place"]), 20, int(o["bits"])]})
			clothes[who] = int(o["clothes"])
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))), order, [1], 1, clothes, false)
	return fight


## Centimetres above the ground.
func _high(a: PortFighter) -> float:
	a.ground.under(a.at)
	return a.ground.y - a.at.y


## Part 1.
func _alone(data: String, r: Dictionary, who: int) -> void:
	var fight := _fight(data, r, who)
	var bird: PortFighter
	for f in fight.fighters:
		(f.actor as PortFighter).brain = null
		if f.id == who and not bird:
			bird = f.actor
	if not bird:
		_bad("%d is not in the fight" % who)
		return
	if not bird.flight:
		_bad("%d does not fly" % who)
		return
	var at_start := _high(bird)
	var own := bird.flight.height                        # its script has ordered it at loading, before the first round (fly_height; 1135: 150)
	if OWN.has(who) and own != OWN[who]:
		_bad("%d wants to fly at %.0f, its script says %.0f" % [who, own, OWN[who]])
	for i in 30:
		fight.step()
	var standing := _high(bird)
	var from := bird.at
	bird.walk_to(null, 1.0, 0.0, bird.at + Vector3(600, 0, 300), PortFighter.ROUND_OTHERS)
	var off := 0.0
	for i in 150:
		fight.step()
		off = maxf(off, absf(_high(bird) - bird.flight.height))
	var went := Vector2(bird.at.x - from.x, bird.at.z - from.z).length()
	bird.halt()
	bird.flight.set_height(80.0, PortFlight.CLIMB)
	var down_in := -1
	for i in 40:
		fight.step()
		if down_in < 0 and absf(_high(bird) - 80.0) < 0.5:
			down_in = i + 1
	bird.flight.set_height(own, PortFlight.CLIMB)
	for i in 40:
		fight.step()
	var again := _high(bird)
	bird.throw_with(PortLinks.THROWN, PI / 4, bird.heading + PI)
	var landed := -1
	var up := -1
	var back := -1
	var states := []
	for i in 900:
		fight.step()
		if states.is_empty() or states[-1] != bird.state():
			states.append(bird.state())
		if landed < 0 and _high(bird) < 1.0:
			landed = i + 1
		elif landed >= 0 and up < 0 and bird.state() in [1, 2]:
			up = i + 1
		if up >= 0 and back < 0 and absf(_high(bird) - own) < 0.5:
			back = i + 1
			break
	print("%d alone: height at the start %.1f, standing %.1f, walked %.0f with at most %.1f off, down to 80 in %d rounds, back at %.1f; thrown: states %s, on the ground after %d, up after %d, at its height after %d (weight %.2f)" % [
			who, at_start, standing, went, off, down_in, again, states, landed, up, back, bird.push.weight])
	if absf(standing - own) > 1 or absf(again - own) > 1:
		_bad("%d is not held at %.0f" % [who, own])
	if went < 100 or off > PortFlight.CLIMB + 1:
		_bad("%d walking: way %.0f, off its height by %.1f" % [who, went, off])
	var sinks := ceili((own - 80) / PortFlight.CLIMB)
	if down_in != sinks:
		_bad("%d sinks %.0f in %d rounds, not in %d" % [who, own - 80, down_in, sinks])
	var rises: PortMoves.Move = bird.moves.moves.get(PortFighter.RISE)      # getting up may lift him by itself, then less is left to climb (Flight_Update: only an ailment gives him to the floor)
	var by_it := maxf(rises.way_at(0).y - rises.way_at(rises.length).y, 0) if rises else 0.0
	var climbs := int((own - by_it) / PortFlight.CLIMB)
	if bird.push.weight > 0 and (landed < 0 or up < 0 or back < 0 or absi(back - up - climbs) > 2):
		_bad("%d thrown: lands %d, up %d, at height %d" % [who, landed, up, back])
	fight.free()


## Cepheid (159) in the valley of scene 651 (room 11f, place 160): the only floor under him lies 5000 cm deep. He begins 200 over it, his script orders 5000
## (instruction 2024) when the fight begins, and he rises by at most 10 cm a round, only while he stands or walks: level with Jack's floor after 480 rounds, later if he strikes on the way.
func _out_of_the_depth(data: String) -> void:
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/11f/walk.json")))), [{who = 1, copy = 0, words = [150, 20, 0]}, {who = 159, copy = 0, words = [160, 0x30014, 1]}], [1], 1, {}, false)
	var dragon: PortFighter
	for f in fight.fighters:
		if f.id == 159:
			dragon = f.actor
	for f in fight.fighters:
		(f.actor as PortFighter).unhurt = f.id == 1
	if dragon and dragon.brain:
		dragon.brain.dice.seed = 1
	if not dragon or not dragon.flight:
		_bad("159 does not fly")
		fight.free()
		return
	var begins := dragon.at.y
	var level := -1                                      # the round in which he is up
	var fastest := 0.0                                   # cm he rose in one round at most
	for i in 3000:
		var was := dragon.at.y
		fight.step()
		fastest = maxf(fastest, was - dragon.at.y)
		if dragon.at.y < 0.5:
			level = i + 1
			break
	print("159 out of the depth: begins at %.0f, level with the field after %d rounds, by at most %.1f in one" % [begins, level, fastest])
	if absf(begins - 4800) > 1 or level < 479 or fastest > PortFlight.CLIMB + 0.1:
		_bad("159 begins at %.0f, is up after %d rounds" % [begins, level])
	_circles(fight, dragon)
	fight.free()


## Cepheid goes round the valley through the 14 places there (round_way.gd): in 6000 rounds of the fight he has to pass many of them and never be far from the
## curve while he walks it. Prints how much of the time he walked, how far off he was, and the points he passed.
## His script orders the way only when it finds an enemy (state 0, step 0): with Jack beaten he stands for ever, in the original too. So nothing takes HP from Jack here,
## and the dice of the script are always the same.
func _circles(fight: PortFight, dragon: PortFighter) -> void:
	var way := dragon.brain.way
	if not way or way.size() != 14:
		_bad("159 has no way round the room")
		return
	var passed := []
	var walked := 0
	var off := 0.0
	var from := dragon.at
	var wide := 0.0
	for i in 6000:
		fight.step()
		if way.runs:
			walked += 1
			if passed.is_empty() or passed[-1] != way.at:
				passed.append(way.at)
			if passed.size() > 2:
				off = maxf(off, _to_line(way, dragon.at))
		wide = maxf(wide, Vector2(dragon.at.x - from.x, dragon.at.z - from.z).length())
	print("159 round the valley: way %.0f long, walked in %d of 6000 rounds, at most %.0f beside it, %.0f away from where he began; points %s" % [way.length(), walked, off, wide, passed])
	if passed.size() < 6 or wide < 800:
		_bad("159 does not go round: %d points" % passed.size())


## How far a place is from the curve, along the ground, cm.
func _to_line(way: PortRoundWay, place: Vector3) -> float:
	var best := INF
	var t := 0.0
	while t < way.length():
		best = minf(best, PortRoundWay._flat(way.place(t), place))
		t += 40
	return best


## Part 2: the party against three of `who`, all by their own scripts, to the end or to LONGEST rounds. Prints how high the flyers were (cm) and everybody's HP.
func _whole(data: String, r: Dictionary, who: int) -> void:
	var fight := _fight(data, r, who)
	var result := 0
	var rounds := 0
	var lowest := INF
	var highest := -INF
	var hurt := 0
	var before := {}
	for f in fight.fighters:
		before[f] = int(f.values.record["hp"])
	while not result and rounds < LONGEST:
		fight.step()
		result = fight.end.step(fight)
		rounds += 1
		for f in fight.fighters:
			if not before.has(f):  # Helpers can arrive during the fight.
				before[f] = int(f.values.record["hp"])
			var a := f.actor as PortFighter
			if a.flight and a.shown and not a.defeated and a.state() in [1, 2]:
				lowest = minf(lowest, _high(a))
				highest = maxf(highest, _high(a))
	var told := []
	var faults := []
	for f in fight.fighters:
		var a := f.actor as PortFighter
		told.append("%d#%d %d of %d%s" % [f.id, f.copy, int(f.values.record["hp"]), before[f], " (defeated)" if a.defeated else ""])
		if a.brain and a.brain.fault:
			faults.append("%d#%d" % [f.id, f.copy])
		if f.side and int(f.values.record["hp"]) < before[f]:
			hurt += 1
	print("%d, the whole fight: result %x after %d rounds (%.0f s); standing or walking they were %.0f to %.0f high; HP %s" % [who, result, rounds, rounds / 60.0, lowest, highest, ", ".join(told)])
	if not result:
		_bad("the fight against %d does not end in %d rounds" % [who, LONGEST])
	if faults:
		_bad("scripts gave up: %s" % ", ".join(faults))
	if not hurt:
		_bad("no flyer %d was ever hit" % who)
	fight.free()


## Part 3. far: centimetres to the target; 0 = close to it, 300.
func _walk_up(data: String, r: Dictionary, far: float) -> void:
	var fight := _fight(data, r, 0, MAGE)
	var mage: PortFighter
	var jack: PortFighter                                # the one the spell is for: an enemy
	for f in fight.fighters:
		var a := f.actor as PortFighter
		if f.id == MAGE:
			mage = a
		elif f.side and not jack:
			jack = a
		a.brain = null
		a.values.record["hp"] = a.values.most_hp()
	if mage and not mage.moves.has(PortSpell.PREPARE):
		mage = null
	if not mage:
		_bad("no mage in the recording")
		return
	for i in 5:
		fight.step()
	var reach := float(mage.blows.attacks.get(str(PortSpell.LET_GO), {}).get("reach", 0))
	if far > 0:
		for f in fight.fighters:                         # everybody else out of the way
			if f.actor != mage and f.actor != jack:
				f.actor.at += Vector3(0, 0, 3000)
		var way := (jack.at - mage.at).normalized()
		jack.at = mage.at + Vector3(way.x, 0, way.z).normalized() * far
		jack._find_ground()
	else:
		var way := (jack.at - mage.at).normalized()
		jack.at = mage.at + Vector3(way.x, 0, way.z).normalized() * 300.0
		jack._find_ground()
	mage.target = jack
	var gap := Vector2(jack.at.x - mage.at.x, jack.at.z - mage.at.z).length()
	if not mage.spell.big(mage, 1, jack):
		_bad("the mage cannot begin the big spell")
		return
	var first := mage.spell.state
	var said := mage.state()
	var walked := 0
	while mage.spell.state == PortSpell.WALKS and walked < 1200:
		fight.step()
		walked += 1
	var at_end := Vector2(jack.at.x - mage.at.x, jack.at.z - mage.at.z).length()
	var then := mage.spell.state
	var more := 0
	while mage.spell.cast == 0 and mage.spell.state and more < 900:
		fight.step()
		more += 1
	print("walk up from %.0f (reach of the spell %.0f): first step %d (state %d), walked %d rounds to %.0f, then step %d, let go %d rounds later (cast %d)" % [gap, reach, first, said, walked, at_end, then, more, mage.spell.cast])
	if far > reach + 100:
		if first != PortSpell.WALKS or said != 4 or walked < 10 or then != PortSpell.WAITS and then != PortSpell.BEGINS or at_end > reach + jack.wide + 60 or at_end < reach * 0.5:
			_bad("far from the target he has to walk up to its reach")
	elif walked > 4:
		_bad("within reach he walks %d rounds" % walked)
	if mage.spell.cast != 1:
		_bad("the spell was not let go")
	fight.free()
