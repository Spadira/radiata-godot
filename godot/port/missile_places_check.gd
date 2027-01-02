extends SceneTree
## Whom the figures an attack sends off are for, where they begin, and which of them a big spell sends at its level (tools/missile_rows.py, missile_names.gd, missile_back.gd).
## godot --headless -s port/missile_places_check.gd       PORT_MISSILES=file tries another missiles.json

const ENEMY := 1                   # sides
const WOLF := 1003                 # somebody without any figures
const FELIX := 36                  # big spell: four balls, eight, eight
const DEREK := 39                  # one, four, five
const CURTIS := 33                 # barrel that leaves one blast
const JILL := 37                   # one, three, five blasts
const MORGAN := 35                 # the ball that drains
const HEALER := 180                # gives HP to the one his script remembers
const ZANE := 177                  # to everybody of his side
const VITAS := 62                  # more ATK to one of his side
const APHELION := 162              # rain at the target and on places of the room
const QUASAR := 161                # five at and around the target
const QUEEN := 241                 # ten places of the room
const SPIKES := 4240               # figure: spikes of ice that rise out of the ground
const RING := 4046                 # figure: a blast that spreads, five movements
const BLAST := 4015                # its sizes stand in a movement laid over the first
const SEED := 4244                 # of the Gobpakken
const WHIRL := 4088                # three movements, one after the other
const BLADES := 239                # sends them up under his target
const BALL := 4061                 # figure with one ball 117 wide
const SHOT := 4020                 # flies straight on until it meets somebody or the floor
const HIT := {index = 0, bits = 0, up = 0, radius = 0, arc = 360, again = 60, me = 4, damage = 1, back = 0.0, power = 1.0, m1a = 0, effects = []}
const LAST := 200.0                # pictures a movement is followed

var data := ProjectSettings.globalize_path("res://").path_join("../data")
var wrong := 0                     # faults found
var fight: PortFight               # the one of this part
var one: PortFight.Fighter         # who sends
var by: PortFighter                # the same
var jack: PortFighter              # his target


## The tree has to stand first; then _run().
func _initialize() -> void:
	_run.call_deferred()


func _push_distance() -> void:
	var m := PortMissiles.Missile.new()
	m.way = {push = {bits = 1, change = [-2, 0, 0], far = 2}}
	m.speed = Vector3(3, 0, 0)
	PortMissileFlight.begin(m, null)
	var xs := []
	for i in 4:
		PortMissileFlight.fly(m, null)
		xs.append(m.at.x)
	tell("push distance cancels on reversal, total travel still counts", [xs, m.gone], [[1.0, 0.0, -3.0, -3.0], 5.0])
	m.way = {push = {bits = 0, far = 5}}
	m.speed = Vector3(3, 0, 0)
	PortMissileFlight.begin(m, null)
	for i in 3:
		PortMissileFlight.fly(m, null)
	tell("a new push may overshoot once", [m.at.x, m.gone], [3.0, 11.0])


func _spin_names() -> void:
	var mark := PortMark.new()
	mark._names = ["root", "RandomRotate04", "RandomRotate", "RandomRotate05", "RandomRotate01", "RandomRotate01"]
	mark.spin()
	tell("only the first matching numbered nodes spin", mark._spin.keys(), [4, 1])
	mark.free()


## All of it.
func _run() -> void:
	_push_distance()
	_spin_names()
	_begin(HEALER)
	tell("battle/missiles.json is new enough", fight.missiles.get("_names") == true, true)
	_helps()
	_levels()
	_places()
	_offsets()
	_drains()
	_for_each()
	_shapes()
	_sizes()
	_steps()
	_leans()
	_gone_bodies()
	_floors()
	_misses()
	_ends()
	_strikes_on()
	_turns()
	_own_places()
	_begins()
	print("missile_places_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line; false counts as a fault.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = str(got) == str(should)
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## Jack against this one and two wolves of his side, all standing apart and without a will.
func _begin(who: int) -> void:
	if fight:
		fight.free()
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/2bc/walk.json")))
	fight = PortFight.new(data)
	root.add_child(fight)
	fight.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var s := PortState.new()
	s.party = [[1, false]]
	var order := []
	for o: Array in [[who, 0], [WOLF, 0], [WOLF, 1]]:
		order.append({who = o[0], copy = o[1], words = [ENEMY | PortFight.NO_SCRIPT << 16, 0, 1]})
	fight.begin(data, null, PortGround.open(info), order, [1], 1, {}, false, s)
	for f in fight.fighters:
		var a := f.actor as PortFighter
		a.push.weight = 0
		if f.id == who:
			one = f
			by = a
		elif f.id == 1:
			jack = a
	for i in fight.fighters.size():
		var a := fight.fighters[i].actor as PortFighter
		a.at = jack.at + Vector3(0, 0, 400 * i)
		a.values.record["hp"] = 5000
	by.at = jack.at + Vector3(0, 0, -400)
	by.heading = 0
	by.target = jack
	fight.step()


## Everybody of the sender's side but him.
func _friends() -> Array:
	return fight.fighters.map(func(f: PortFight.Fighter) -> PortFighter: return f.actor).filter(func(a: PortFighter) -> bool: return a.side == by.side and a != by)


## What this movement sends off, without anything of it moving on. Told anew each time.
func _sends(movement: int) -> Array:
	fight.missiles.all.clear()
	by.moves.begin(movement, 0, 0, true)
	by.moves.time = -1
	fight.missiles.watch(one)
	for t in int(LAST):
		by.moves.time = t
		fight.missiles.watch(one)
	return fight.missiles.all.duplicate()


## Lets everything fly for so many rounds.
func _go(rounds: int) -> void:
	for i in rounds:
		fight.missiles.step()


## 177: help goes to the remembered friend, not to the enemy he aims at.
func _helps() -> void:
	var friend: PortFighter = _friends()[0]
	by.brain = PortBrain.new()
	by.brain.remembered = friend
	var all := _sends(25)
	tell("the healer's light is for the friend, and stands on him", all.map(func(m: PortMissiles.Missile) -> Array: return [m.target == friend, m.at == friend.at]), [[true, true]])
	friend.values.record["hp"] = 1
	var before := int(jack.values.record["hp"])
	_go(120)
	tell("the friend has more HP than before, the enemy not", [int(friend.values.record["hp"]) > 1, int(jack.values.record["hp"]) - before], [true, 0])
	by.brain.remembered = null
	tell("nobody remembered: nothing is sent", _sends(25).size(), 0)


## 178, 179: a big spell sends only what its level says, and so does what its barrel leaves.
func _levels() -> void:
	var made := {}
	for who: int in [FELIX, DEREK]:
		_begin(who)
		made[who] = [1, 2, 3].map(func(level: int) -> int:
			by.spell.level = level
			return _sends(PortSpell.LET_GO).size())
	tell("balls of Felix and Derek at level 1, 2, 3", [made[FELIX], made[DEREK]], [[4, 8, 8], [1, 4, 5]])
	for who: int in [CURTIS, JILL]:
		_begin(who)
		made[who] = [1, 2, 3].map(func(level: int) -> Array:
			by.spell.level = level
			var barrel: PortMissiles.Missile = _sends(PortSpell.LET_GO)[0]
			barrel.landed = 1
			fight.missiles._leave(barrel)
			var left := fight.missiles.all.filter(func(m: PortMissiles.Missile) -> bool: return m != barrel)
			return [left.size(), left[-1].blow])
	tell("blasts of the barrel of Curtis and the blow they are", made[CURTIS], [[1, 1], [1, 2], [1, 3]])
	tell("those of Jill", made[JILL].map(func(o: Array) -> int: return o[0]), [1, 3, 5])


## 180, 181: at the target, and at places of the room.
func _places() -> void:
	_begin(QUASAR)
	jack.heading = PI / 2                                # his right is then -z of the room
	var all := _sends(28)
	tell("Quasar: at the target and 80 to each side of him", all.map(func(m: PortMissiles.Missile) -> Vector3: return _flat(m.at - jack.at)), [Vector3.ZERO, Vector3(0, 0, -80), Vector3(0, 0, 80), Vector3(80, 0, 0), Vector3(-80, 0, 0)])
	_begin(APHELION)
	all = _sends(28)
	var spots := [0x96, 0xa0, 0xa1, 0xa2, 0xa5].filter(func(n: int) -> bool: return _flat(fight.spot_of(n)[0] - by.at).length() >= 300)
	tell("Aphelion: at the target, then on the places of the room", all.map(func(m: PortMissiles.Missile) -> Vector3: return _flat(m.at)), [_flat(jack.at)] + spots.map(func(n: int) -> Vector3: return _flat(fight.spot_of(n)[0])))
	by.at = fight.spot_of(0xa1)[0] + Vector3(200, 0, 0)
	tell("he stands near one of them: it is left out", _sends(28).any(func(m: PortMissiles.Missile) -> bool: return _flat(m.at - fight.spot_of(0xa1)[0]).length() < 1), false)
	_begin(QUEEN)
	all = _sends(29)
	tell("the Ethereal Queen: ten places", all.slice(0, 10).map(func(m: PortMissiles.Missile) -> Vector3: return _flat(m.at)), range(0xa0, 0xaa).map(func(n: int) -> Vector3: return _flat(fight.spot_of(n)[0])))


## 182: so far before and above him, turned with him.
func _offsets() -> void:
	_begin(APHELION)
	by.heading = PI / 2                                  # ahead is then +x of the room, his right -z
	tell("Aphelion's ball: 210 above and 160 ahead", (_sends(27)[0].at - by.at).round(), Vector3(160, -210, 0))
	tell("his strike: 150 to the left, 200 ahead", (_sends(26)[0].at - by.at).round(), Vector3(200, 0, 150))


## 185: the draining ball strikes the enemy, comes back and gives its sender the HP.
func _drains() -> void:
	_begin(MORGAN)
	by.values.record["hp"] = 100
	by.spell.level = 1
	var ball: PortMissiles.Missile = _sends(PortSpell.LET_GO)[0]
	var had := int(jack.values.record["hp"])
	var way := []                                        # whom it strikes
	for i in 400:
		fight.missiles.step()
		if not way or way[-1] != [ball.target == by, ball.blow]:
			way.append([ball.target == by, ball.blow])
	var lost := had - int(jack.values.record["hp"])
	tell("the ball: its target is the sender, its blow", way, [[false, 0], [false, 1], [true, 1], [true, 2]])
	tell("the enemy loses HP, the sender gets as many, and the ball is gone", [lost > 0, int(by.values.record["hp"]) - 100 - lost, ball in fight.missiles.all], [true, 0, false])


## 186, 187: one for each of his side, or for one of them by chance.
func _for_each() -> void:
	_begin(ZANE)
	var all := _sends(28)
	var whom := all.map(func(m: PortMissiles.Missile) -> PortFighter: return m.target)
	tell("Zane: a light for each of his side, a picture apart", [whom.size(), by in whom, _friends().all(func(a: PortFighter) -> bool: return a in whom), all.map(func(m: PortMissiles.Missile) -> int: return m.waits)], [3, true, true, [0, 1, 2]])
	for a: PortFighter in whom:
		a.values.record["hp"] = 1
	_go(120)
	tell("each of them has more HP", whom.all(func(a: PortFighter) -> bool: return int(a.values.record["hp"]) > 1), true)
	_begin(VITAS)
	var met := {}
	for i in 60:
		for m: PortMissiles.Missile in _sends(27):
			met[m.target] = true
	tell("Vitas: one of his side by chance, never the enemy", [met.size(), jack in met], [3, false])


## Without the height, whole numbers.
func _flat(at: Vector3) -> Vector3:
	return Vector3(roundf(at.x), 0, roundf(at.z)) + Vector3.ZERO


## The sender names the movement a figure begins with (Cmd23_Motion behind Cmd20_Actor). The blades of person 239 have no movement 1, and without theirs nobody saw or felt them;
## a ball whose own script names one keeps to that.
func _begins() -> void:
	_begin(BLADES)
	by.target = jack
	var file := "%d_3_%d" % [PortPeople.file_of(BLADES), one.moves]
	var row: Dictionary = fight.missiles._sent[file]["25"][0]
	var m := fight.missiles.send(by, row, null, 2)
	tell("the blades begin with the movement that is ordered", [m.figure, m.now], [4265, 2])
	fight.missiles.all.clear()
	tell("a figure without an order begins with 1", fight.missiles.send(by, {figure = 4046, t = 0, angles = [0, 0, 0], blow = 0, add = 0, solid = 0}).now, 1)
	fight.missiles.all.clear()
	if FileAccess.file_exists(data.path_join("battle/missile_begins.json")):
		tell("and the data names it", int(fight.missiles._begins[file]["25"]["0"]), 2)
	else:
		print("not asked: battle/missile_begins.json is not there (tools/export_missiles.py --sizes)")
		return
	_begin(QUASAR)                                       # five bolts, movement 28 of set 1243
	jack.values.record["hp"] = 1000000
	var bolts := []
	for bolt: PortMissiles.Missile in _sends(28):
		fight.missiles.all.assign([bolt])
		fight.missiles.hits.clear()
		var begins := bolt.now
		var on: int = _until_gone(bolt)[1]
		bolts.append([begins, bolt.blow, on > 0, fight.missiles.hits.size()])
	tell("Quasar's bolts: [movement, blow, strikes, how often it met Jack]: the first by its movement, the fourth because its sender says so, the others are only seen", bolts,
		[[1, 0, true, 1], [2, 1, false, 0], [2, 0, false, 0], [2, 1, true, 1], [2, 0, false, 0]])
	var still := []                                      # figures with a movement that is ordered and neither they nor their sender ever switch their shapes on
	for set_: String in fight.missiles._begins:
		for movement: String in fight.missiles._begins[set_]:
			for i: String in fight.missiles._begins[set_][movement]:
				var r: Dictionary = fight.missiles._sent[set_][movement][int(i)]
				var times: Array = fight.missiles._figures[str(int(r["figure"]))]["windows"].get(str(int(fight.missiles._begins[set_][movement][i])), [])
				if int(r["figure"]) in [RING, 4087, 4265] and not int(r["solid"]) and not times.any(func(w: Array) -> bool: return w[1] != 0):
					still.append([set_, movement, i])
	tell("4046, 4087 and 4265 strike in every movement they are given", still, [])


## A striking shape hangs on its part of the figure and moves with it, also in a figure that has only the movements of a missile; and it is as large as the figure is made (Object_UpdateMatrix, Shapes_HitShapes).
func _shapes() -> void:
	_begin(HEALER)
	var spikes: Dictionary = fight.missiles._figures[str(SPIKES)]
	var part: String = spikes["balls"][0][0]
	var heights := []
	for time: float in [0.0, 60.0]:
		heights.append(PortMissileShapes.at(data, int(spikes["file"]), spikes["balls"], 1, time)[part].origin.y)
	tell("spikes come out of the ground with their shapes", heights[1] - heights[0] > 1.0, true)
	var m := fight.missiles._new(BALL, 1, by)
	m.heading = 0
	m.now = 0
	jack.at = Vector3(0, 0, 0)
	jack.note(true)
	var far := []
	for large: float in [1.0, 1.5]:
		m.large = Vector3.ONE * large
		var x := 0.0
		m.at = jack.at
		while fight.missiles._meets(m, jack):
			x += 2
			m.at = jack.at + Vector3(x, 0, 0)
		far.append(x)
	tell("a figure half as large again reaches farther: %s" % [far], far[1] > far[0] + 30, true)


## How far from Jack a missile still touches him, in units.
func _reach(m: PortMissiles.Missile) -> float:
	var x := 0.0
	m.at = jack.at
	while x < 3000 and fight.missiles._meets(m, jack):
		x += 2
		m.at = jack.at + Vector3(x, 0, 0)
	return x


## Shapes are as large as the movement says at every time (tracks 324 to 331), grow with their part, and never strike beyond the ball round them.
func _sizes() -> void:
	var sizes: Dictionary = PortMissileShapes._known.get("sizes", {})
	var figures: Dictionary = fight.missiles._figures
	tell("figures whose shapes change their size", sizes.size(), 28)
	var bad := []
	var asked := 0
	for who: String in figures:
		var file := int(figures[who]["file"])
		for movement: String in sizes.get(str(file), {}):
			for t: Array in sizes[str(file)][movement]:
				var keys: Array = t[2][3]
				for k: Array in [keys[0], keys[keys.size() / 2], keys[-1]]:
					var half := PortMissileShapes.half_sides(file, int(t[0]), figures[who]["balls"][int(t[0])], 0, int(movement), k[0])
					asked += 1
					if absf(half[int(t[1]) % 3] - k[1]) > 0.01:
						bad.append([who, movement, t[0], k[0], half, k[1]])
	tell("sizes at the first, a middle and the last key (%d)" % asked, bad, [])
	var ring := fight.missiles._new(RING, 0, by)
	ring.now = 1
	var far := []
	for time: float in [0.0, 21.0, 56.0]:
		ring.time = time
		far.append(_reach(ring))
	tell("the ring is a point at his feet, then reaches %s: at 56 pictures 46 farther than at 21, and never 550" % [far], [far[0] < 5, absf(far[2] - far[1] - 45.7) < 5, far[2] < 330], [true, true, true])
	var blast := fight.missiles._new(BLAST, 0, by)
	blast.now = 1
	blast.time = 45
	far = []
	for over: int in [2, 3, 4]:
		blast.over = over
		far.append(PortMissileShapes.half_sides(int(blast.info["file"]), 0, blast.info["balls"][0], over, 1, 45).x)
	tell("the great blast at 45 pictures at its three strengths", far.map(func(x: float) -> int: return roundi(x)), [155, 229, 315])
	var made := {}
	for row: Dictionary in fight.missiles._figures[str(4057)]["scripts"]["1"]["burst"]:
		made[int(row["levels"][0])] = 0
	var barrel := fight.missiles._new(4057, 1, by)
	for level: int in made:
		barrel.level = level
		fight.missiles.all.clear()
		fight.missiles._leave(barrel)
		made[level] = fight.missiles.all[0].over
	tell("the barrel lays the one of its level over it", made, {1: 2, 2: 3, 3: 4})
	var ball := ring                                      # its middle lies on its part, so only the radius grows
	var plain := _reach(ball)
	ball.large = Vector3(1, 1, 2)
	var long := _reach(ball)
	ball.large = Vector3(2, 2, 2)
	tell("a ball takes the largest axis and stays round: %s, %s" % [plain, long], absf(long - _reach(ball)) < 6 and long > plain + 60, true)
	ball.large = Vector3.ONE
	var was := jack._is.duplicate()
	for i in jack._is.size():
		jack._is[i] = jack._is[i].scaled_local(Vector3.ONE * 1.5)
	tell("his body grows with its parts too", _reach(ball) > plain + 15, true)
	jack._is = was
	var small: Array = PortShapeTree.of_figure(data, int(figures["4276"]["file"]), figures["4276"]["balls"])[0].around
	var held := fight.missiles._new(4276, 0, by)
	held.now = 1
	held.time = 35
	var half := PortMissileShapes.half_sides(int(held.info["file"]), 0, held.info["balls"][0], 0, 1, 35).x
	var body: Array = jack.blows._parts()[0].around
	tell("one that grows to %d in a ball of %d strikes only who touches that ball" % [half, small[0]], half > 390 and _reach(held) <= small[0] + body[0] + 20, true)


## A missile's own script has steps: it grows before it flies, or plays three movements one after the other and strikes all the while.
func _steps() -> void:
	fight.missiles.all.clear()
	jack.at = Vector3(0, 0, 5000)
	jack.note(true)
	var seed := fight.missiles._new(SEED, 1, by)
	seed.at = by.at + Vector3(0, -100, 0)                # on the floor it would end at once
	fight.missiles._begin(seed)
	var way := []
	for i in 3:
		fight.missiles.step()
		way.append([seed.now, seed.gone > 0])
	tell("the seed opens for two pictures (one round) and only then flies", way, [[2, false], [2, true], [2, true]])
	fight.missiles.all.clear()
	var whirl := fight.missiles._new(WHIRL, 1, by)
	fight.missiles._begin(whirl)
	var seen := {}
	var strikes := {}
	var rounds := 0
	while whirl in fight.missiles.all and rounds < 200:
		fight.missiles.step()
		rounds += 1
		seen[whirl.now] = seen.get(whirl.now, 0) + 1
		if fight.missiles._strikes(whirl):
			strikes[whirl.now] = strikes.get(whirl.now, 0) + 1
	tell("the whirl plays 4, 5 and 6", seen.keys().filter(func(n: int) -> bool: return n > 0), [4, 5, 6])
	tell("and strikes from its fifth picture on into the last: %s" % [strikes], [strikes.has(4), strikes.get(5) == 30, strikes.has(6) and strikes[6] < 20], [true, true, true])


## A row may turn its figure round all three axes: the sprays of 1118 fly up and down, the seeds of the Gobpakken lie on their side.
func _leans() -> void:
	_begin(HEALER)
	fight.missiles.all.clear()
	var seed := fight.missiles._new(SEED, 1, by)
	jack.at = Vector3(0, 0, 0)
	jack.note(true)
	var far := []
	for lean: float in [0.0, PI / 2, -PI / 2]:
		seed.lean = Vector3(0, 0, lean)
		var x := 0.0
		seed.at = jack.at
		while fight.missiles._meets(seed, jack):
			x += 2
			seed.at = jack.at + Vector3(x, 0, 0)
		far.append(x)
	tell("a seed is 225 high, 16 wide and stands on its foot; lying on its side it reaches farther to that side only: %s" % [far], absf(far[1] - far[2]) > 60, true)
	seed.at = Vector3.ZERO
	seed.speed = Vector3(0, 0, 20)
	seed.lean = Vector3(PI / 6, 0, 0)
	seed.heading = 0
	seed.moves_on = true
	PortMissileFlight.fly(seed, fight.missiles)
	tell("turned upwards by 30 degrees it climbs", seed.at.snappedf(0.01), Vector3(0, -10, 17.32))


## Quasar cannot be struck between 120 and 330 pictures of movement 27, nor Aphelion from 20 on in movement 30 (command 2f).
func _gone_bodies() -> void:
	for x: Array in [[QUASAR, 27, [119, 120, 329, 330]], [APHELION, 30, [19, 20, 500]]]:
		_begin(x[0])
		by.note(true)
		var m := fight.missiles._new(RING, 0, jack)
		m.now = 4
		m.time = 80
		m.at = by.at
		var meets := []
		for t: int in x[2]:
			by.moves.now = x[1]
			by.moves.time = t
			meets.append(fight.missiles._meets(m, by))
		tell("a blast at the feet of %d reaches his body at %s" % [x[0], x[2]], meets, [true, false, false, true] if x[0] == QUASAR else [true, false, false])


## Condition 12 of the scripts: a whole number over the floor under the figure itself, and where there is no floor it is 0.
func _floors() -> void:
	_begin(HEALER)
	tell("a barrel ends 10 above the floor", int(fight.missiles._figures["4057"]["scripts"]["1"]["asks"][2][1]), 10)
	var links: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PortKnown.tried(data.path_join("battle/link_figures.json"))))
	tell("4237 of the links ends nearer", int(links["4237"]["scripts"]["1"]["asks"][0][1]), 5)
	by.ground.under(by.at)
	var floor_y := by.ground.y
	var m := fight.missiles._new(SHOT, 1, by)
	fight.missiles._begin(m)
	var ends := []
	for up: float in [10.9, 11.1]:
		m.at = Vector3(by.at.x, floor_y - up, by.at.z)
		ends.append(fight.missiles._is_over(m))
	tell("10.9 above the floor it ends, 11.1 above it flies", ends, [true, false])
	var y := by.ground.y
	m.at = Vector3(1e6, floor_y - 500, 1e6)
	tell("where there is no floor it ends at once", fight.missiles._is_over(m), true)
	tell("and the floor under its sender is still known", by.ground.y, y)
	var hill := _fake_step(m)
	tell("over a step it counts from the step, not from the floor of its sender", hill, [true, false])


## The height is asked where the figure is: with the sender put 300 lower than the floor, and 300 higher.
func _fake_step(m: PortMissiles.Missile) -> Array:
	var was := by.at
	by.ground.under(was)
	var y := by.ground.y
	m.at = Vector3(was.x, y - 5, was.z)
	by.at.y = y + 300
	var near: bool = fight.missiles._is_over(m)
	m.at.y = y - 100
	by.at.y = y - 300
	var far: bool = fight.missiles._is_over(m)
	by.at = was
	return [near, far]


## Condition 13: what misses does not count, the missile flies on.
func _misses() -> void:
	_begin(HEALER)
	var told := []
	for evasion: int in [0, 1000000]:                    # nobody evades always: with the second, one in four hits misses
		jack.values.record["eva"] = evasion
		jack.values.reckon()
		var m: PortMissiles.Missile
		for i in 200:
			fight.missiles.all.clear()
			m = fight.missiles._new(SHOT, 1, by)
			m.attack = {kind = 0, target = 3, element = 0, hits = [HIT.duplicate()]}
			m.target = jack
			m.solid = true
			fight.missiles._begin(m)
			m.at = jack.at + Vector3(0, -80, 0)
			jack.values.record["hp"] = 100000
			jack.note(true)
			jack.news.clear()
			while not PortFight.picture():
				PortFighter.clock += 1
			fight.missiles._touch(m, [jack])
			if not jack.news or jack.news[0].missed == (evasion > 0):
				break
		told.append([jack.news.size(), jack.news[0].missed if jack.news else null, m.landed, fight.missiles._is_over(m)])
	tell("a hit ends the missile, a miss does not: [struck, missed, counted, over]", told, [[1, false, 1, true], [1, true, 0, false]])


## One missile of this figure, sent by the first one with a blow that strikes everybody of the other side. up: units above his feet.
func _one(figure: int, script_: int, up := 100.0) -> PortMissiles.Missile:
	fight.missiles.all.clear()
	var m := fight.missiles._new(figure, script_, by)
	m.at = by.at + Vector3(0, -up, 0)
	m.heading = by.heading
	m.target = jack
	m.solid = true
	m.attack = {kind = 0, target = 3, element = 0, hits = [HIT.duplicate()]}
	fight.missiles._begin(m)
	return m


## Lets it fly until its end begins or so many pictures are over; how many it took.
func _until_end(m: PortMissiles.Missile, most := 2000) -> int:
	var n := 0
	while m.state == PortMissiles.FLIES and n < most:
		fight.missiles.step(1)
		PortFighter.clock += 1
		n += 1
	return n


## Until it is gone; [pictures, pictures in which its shapes were on].
func _until_gone(m: PortMissiles.Missile, most := 2000) -> Array:
	var n := 0
	var on := 0
	while m in fight.missiles.all and n < most:
		fight.missiles.step(1)
		PortFighter.clock += 1
		n += 1
		on += int(fight.missiles._strikes(m))
	return [n, on]


## Jack stands so far before the sender, or out of the way.
func _stand(far: float, aside := 0.0) -> void:
	jack.at = by.at + Vector3(aside, 0, far)
	jack.note(true)


## What a script does at its end stands in three pieces: for a hit, for the floor and for the end of the way.
func _ends() -> void:
	_begin(HEALER)
	for f in fight.fighters:
		f.actor.values.record["hp"] = 1000000
		if f.actor != jack and f.actor != by:
			f.actor.at = by.at + Vector3(-3000, 0, 0)
			f.actor.note(true)
	_stand(200, 3000)
	var ends := []
	for figure: int in [4032, 4038]:
		var m := _one(figure, 1)
		_until_end(m)
		ends.append(m.gone >= 1000 and m.gone < 1060)
	tell("4032 and 4038 have walked 1000 when they end", ends, [true, true])
	var ball := _one(4012, 1)
	_until_end(ball)
	var first := ball.gone
	var rest: Array = _until_gone(ball)
	tell("4012 ends after 600 and flies on, 20 a picture as long as its last movement lasts", [roundi(first), ball.gone - first > 200, roundi(ball.gone - first) <= rest[0] * 20], [600, true, true])
	_stand(200)
	ball = _one(4012, 1)
	_until_end(ball)
	first = ball.gone
	_until_gone(ball)
	tell("it does not stop at the first it strikes", [ball.landed, ball.gone > first + 200], [1, true])
	var plain := _one(SHOT, 1)
	_until_end(plain)
	first = plain.gone
	_until_gone(plain)
	tell("%d does" % SHOT, [plain.landed, plain.gone == first], [1, true])
	var told := []
	for far: float in [200.0, 3000.0]:
		_stand(200, far - 200)
		var m := _one(4021, 1)
		_until_end(m)
		told.append([m.landed, m.now, _until_gone(m)[0]])
	tell("4021 bursts at somebody, at the end of its way it only fades: [struck, movement, pictures behind the one in which it ended]", [told[0][0], told[0][1], told[1]], [1, 3, [0, 2, 14]])
	_stand(100)
	var thrown := _one(4018, 1)
	_until_end(thrown)
	tell("4018 fades in 10 pictures when it has struck", [thrown.landed, _until_gone(thrown)[0] + 1], [1, 10])
	_stand(500)
	var through := _one(4110, 1)
	_until_end(through)
	tell("4110 goes through him to the end of its way", [through.landed, through.gone >= 1000], [1, true])
	_stand(200, 3000)
	by.ground.under(by.at)
	var floor_y := by.ground.y
	var waits := []
	for up: float in [104.4, 100.0]:                     # what it is above the floor when its script asks decides
		var bomb := _one(4029, 1, up + by.at.y - floor_y)
		var before := _until_end(bomb)
		waits.append([before > 20, bomb.now, _until_gone(bomb)[0], fight.missiles.all.map(func(m: PortMissiles.Missile) -> int: return m.figure)])
	tell("the bomb bursts at once when it is on the floor; seen 10 above it or less while it falls it lies there for 15 pictures: [fell, movement, pictures, what it leaves]", waits, [[true, 0, 0, [4015]], [true, 2, 15, [4015]]])


## Its shapes stay on through the last movement, but for a few.
func _strikes_on() -> void:
	_begin(HEALER)
	for f in fight.fighters:
		f.actor.values.record["hp"] = 1000000
	_stand(200, 3000)
	var piece := _one(4272, 1)
	_until_end(piece)
	var lies: Array = _until_gone(piece)
	by.ground.under(piece.at)
	tell("a piece of the Queen's lies on the floor and strikes for 3 seconds", [lies[1] >= 178, absf(piece.at.y - by.ground.y) < 0.1], [true, true])
	var beam := _one(4106, 1)
	_until_end(beam)
	tell("4106 strikes nobody any more at its end", _until_gone(beam)[1], 0)
	_stand(300)
	var ball := _one(4049, 1, 210)
	ball.attack.hits[0].again = 5
	_until_end(ball)
	_stand(700, 200)
	_until_gone(ball)
	tell("Aphelion's ball hangs on the one it has struck and strikes again: near him, %d times" % ball.landed, [ball.at.distance_to(fight.missiles._node_of(jack, "MoveBox")) < 1, ball.landed > 3], [true, true])


## How they turn: with a speed that fades, or up and down too.
func _turns() -> void:
	_begin(HEALER)
	_stand(3000)
	var degrees := []
	for x: Array in [[4030, 1], [4033, 1], [4017, 1]]:
		var m := _one(x[0], x[1])
		m.heading = PI
		for i in 90:
			PortMissileFlight.fly(m, fight.missiles)
		var turned := rad_to_deg(absf(wrapf(m.heading - PI, -PI, PI)))
		var then := m.heading
		PortMissileFlight.fly(m, fight.missiles)
		degrees.append([roundi(turned), m.heading == then])
	tell("4030, 4033 and 4017 turn slower and slower, then they go straight on: [degrees, straight]", degrees, [[48, true], [93, true], [179, true]])
	var ice := fight.missiles._new(4030, 1, by)
	ice.lean = Vector3(0.26, 0, 0)
	fight.missiles._begin(ice)
	tell("Felix's ice is sent up and down, but its own script sets it level", ice.lean, Vector3.ZERO)
	_stand(400)
	var light := _one(4099, 3)
	light.attack.target = 0
	var way := []
	for i in 10:
		PortMissileFlight.fly(light, fight.missiles)
	way.append(by.at.y - light.at.y > 250)
	light.moves_on = true
	var near := INF
	for i in 80:
		light.act = 1
		PortMissileFlight.fly(light, fight.missiles)
		near = minf(near, light.at.distance_to(fight.missiles._node_of(jack, "MoveBox")))
	tell("a light for a friend rises steeply, then comes down on his body: %d from its middle" % near, [way[0], near < 40], [true, true])


## Two begin at a place of their own script: high above the one the player leads, and high behind the target.
func _own_places() -> void:
	_begin(HEALER)
	_stand(400)
	var stone := _one(4025, 1)
	tell("4025 begins 1000 above the one who is led", stone.at - (fight.led.actor.at as Vector3), Vector3(0, -1000, 0))
	var star := _one(4042, 1)
	var off := star.at - jack.at
	for i in 54:
		PortMissileFlight.fly(star, fight.missiles)
	tell("4042 begins 1000 above and 500 before Jack as its sender sees him, and flies at his feet", [off, star.at.distance_to(jack.at) < 60], [Vector3(0, -1000, -500), true])
