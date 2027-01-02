extends SceneTree
## Each of the ten links once, in a recorded fight with four of the party: links_check.gd -- RECORDING (as h2.json)
## Told and tested: the leap to the places (0.04 rounds for each unit of way), the 75 rounds of the sign, who stands where and looks where, that they come along when the leader
## walks, what the link adds to the values, what a hit costs of the gauge, the answers to the leader's guard and attack, that one thrown down gets up, and that an ailment breaks it up and throws all back.

const MIDDLE := Vector2(-200, 0)    # of the room of the recording
const NEAR := 6.0                  # units from his place
const NAMES := ["the lock", "Wave", "Box", "Line", "Guard", "Circle", "Wide", "Arrow", "Kamikaze", "Square", "Attack"]  # of the links by number

const OWN_WAY := [PortLinks.BOX, PortLinks.KAMIKAZE, PortLinks.SQUARE, PortLinks.ATTACK]      # their members do not simply strike along: they need a target, jump or circle (link_deeds_check.gd)

var _ran_links := false
var _wrong := 0  # how many tests failed
var _blocked := {}                 # members whose place cannot be reached


## Runs every link 1 to 10 in the recorded fight given as the first argument and ends the program.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not FileAccess.file_exists(args[0]):
		print("links_check requires a fight recording after --")
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not parsed is Dictionary or not parsed.get("who") is Dictionary or not parsed.get("combo") is Array or not parsed.get("room") is String:
		print("links_check requires a recording with who, combo and room")
		return
	var r: Dictionary = parsed
	for n in range(1, 11):
		_one(data, r, n)
	_row(data, r)
	_line(data, r)
	_wide(data, r)
	var deeds := PortLinkDeedsCheck.new()
	deeds.bad = _bad
	deeds.party = _party.bind(data, r)
	deeds.all()
	_ran_links = true


## After the links: the lock of the page, which needs a whole game and pictures to wait for.
func _initialize() -> void:
	if not _ran_links:
		print("links_check: 1 WRONG, recorded fight checks did not complete")
		quit(1)
		return
	await _lock(ProjectSettings.globalize_path("res://").path_join("../data"))
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## A game as new_game leaves it, in a field of its own without figures, moved round by round by this check.
func _new_field(data: String) -> PortField:
	var field := PortField.new()
	field.fights = true
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(data, Mods.new("", false), "a3", 1)
	field.people.message.sound = null
	field.hand_out()
	return field


## Whether the page of links would open as far as the lock goes (BattleMenu_MayOpenLinks), told with the two flags and the links known.
func _open_in(field: PortField) -> bool:
	return PortLinkChoice.open(field)._unlocked()


## The lock of the page of links, flags 1bb and 1bc (hex). In the original only scripts write them: script 2 of scene 800 sets both when a
## game begins, the scene beside the lesson's fight (513.8) and 140 other places of the story clear them. Tested: shut in a new game even
## with a link known; open when the lesson about links is over; and in every saved game of the original given as the second argument
## (a folder of card files) that knows a link the page is open.
func _lock(data: String) -> void:
	await process_frame
	var field := _new_field(data)
	var flags: Variant = field.state.flags
	field.state.flags[PortLinks.KNOWN + PortLinks.BOX] = 1
	if not (flags[PortLinkChoice.LOCK] and flags[PortLinkChoice.LOCK + 1]) or _open_in(field):
		_bad(0, "a new game: flags %d %d, the page opens: %s; it has to be shut" % [flags[PortLinkChoice.LOCK], flags[PortLinkChoice.LOCK + 1], _open_in(field)])
	field.state.flags[PortLinks.KNOWN + PortLinks.BOX] = 0
	# the lesson about links: only the commands of scene 513, script 8, that order its fight; then a player who asks for nothing and leaves
	var p := field.people
	p.command(6, 0, PackedInt64Array([513]), PortScripts.open([0, 0, 0], 1, 0, 1))
	var r := PortScripts.open(p.words_of(1, 8, 1), 1, 8, 1)
	var i := 3
	while i < r.words.size():
		var w := int(r.words[i])
		var n := w >> 8 & 255 if w & 255 < 0xf0 else 0
		if w & 255 in [0x16, 0x17, 0x18, 0x0a]:
			p.command(w & 255, w >> 16 & 255, r.words.slice(i + 1, i + 1 + n), r)
		i += 1 + n
	for k in 60:
		if field.fight_scene:
			break
		field._physics_process(1.0 / 60)
	var robot := PortLessonRobot.new()
	var rounds := 0
	while field.fight and rounds < 20000:
		robot.step(field, rounds)
		field._physics_process(1.0 / 60)
		rounds += 1
	var known := range(1, 11).filter(func(k: int) -> bool: return flags[PortLinks.KNOWN + k])
	print("the lesson about links: over after %d rounds, flags %d %d, links known %s" % [rounds, flags[PortLinkChoice.LOCK], flags[PortLinkChoice.LOCK + 1], known])
	if field.fight or flags[PortLinkChoice.LOCK] or flags[PortLinkChoice.LOCK + 1]:
		_bad(0, "after the lesson the lock is still shut (the fight is over: %s)" % (field.fight == null))
	if known and not _open_in(field):
		_bad(0, "after the lesson the page does not open")
	field.free()
	# saved games of the original
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		return
	for path in PortSaveOriginal.files(args[1]):
		var d := PortSaveOriginal.read(path, data)
		var old := PortSave.go_on(root, d, data, Mods.new("", false)) if d else null
		if not old:
			print("%s: not read" % path.get_file())
			continue
		old.set_physics_process(false)
		old.set_process(false)
		var f: Variant = old.state.flags
		var has := range(1, 11).filter(func(k: int) -> bool: return f[PortLinks.KNOWN + k])
		print("%s: flags %d %d, links known %s, the page opens: %s" % [path.get_file(), f[PortLinkChoice.LOCK], f[PortLinkChoice.LOCK + 1], has, _open_in(old)])
		if has and not _open_in(old):
			_bad(0, "%s knows links and the page is shut" % path.get_file())
		old.free()


## Counts and prints one thing that is wrong, with the link's name.
func _bad(n: int, what: String) -> void:
	_wrong += 1
	print("   WRONG %s: %s" % [NAMES[n], what])


## One link from beginning to end: the leap, the sign, the cost of hits, guarding and striking with the leader, what it gives, the places.
func _one(data: String, r: Dictionary, n: int) -> void:
	var order := []
	var clothes := {}
	for k: String in r["who"]:
		var o: Dictionary = r["who"][k]
		order.append({who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(o["place"]), 20, int(o["bits"])]})
		if o.get("worn") is Array:  # Jack needs his weapon motions, as in _party.
			order[-1]["worn"] = o["worn"].map(func(x: float) -> int: return int(x))
		clothes[int(k.get_slice("#", 0))] = int(o["clothes"])
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))), order, [1], 1, clothes, false)
	var jack := fight.led.actor as PortFighter
	var party: Array[PortFighter] = []
	var everybody: Array = []
	for f in fight.fighters:
		var a := f.actor as PortFighter
		everybody.append(a)
		if f.side == 0:
			party.append(a)
			if a != jack and a.brain:
				a.brain.fault = true
		else:                                            # the enemies are not in the way
			a.brain = null
			a.shown = false
	for a in party:                                      # in the recording another one leads
		a.leads = a == jack
	jack.blows.combo = r["combo"]
	jack.at = Vector3(MIDDLE.x, jack.at.y, MIDDLE.y)       # room on all sides: a place behind a wall is another matter
	jack._find_ground()
	jack.gauge = 100
	jack.target = null
	var links := fight.links
	var before := {}
	for a in party:
		before[a] = [int(a.values.bonus.get("atk", 0)), int(a.values.bonus.get("def", 0)), a.walk_pace()]
	for i in 5:
		fight.step()
	if not links.begin(jack, n, everybody):
		_bad(n, "it does not begin (%d of the party): leads %s, state %d, gauge %s, ailment %d; others %s" % [party.size(), jack.leads, jack.state(), jack.gauge, jack.effects.ailment,
				party.map(func(a: PortFighter) -> Array: return [a.id, a.side, a.shown, a.defeated, a.effects.ailment, a.stands_at])])
		return
	var l: PortLinks.Link = jack.link
	var longest := 0.0
	for a: PortFighter in l.leaps:
		longest = maxf(longest, l.leaps[a][3])
	var leapt := 0
	while l.leaps and leapt < 400:
		fight.step()
		leapt += 1
	if absf(leapt - (floorf(longest) + 3)) > 1:                     # a round for the curve, the way, and the round that finds it over
		_bad(n, "the leaps took %d rounds, by the way %.1f" % [leapt, longest])
	var waited := 0
	var clock := PortFighter.clock
	for i in 3:                                          # the round in which the sign begins
		if links.held > 0:
			break
		fight.step()
	while links.held > 0 and waited < 200:
		fight.step()
		waited += 1
	if waited < PortLinks.SIGN - 1 or waited > PortLinks.SIGN or PortFighter.clock - clock > 3:
		_bad(n, "the sign held the fight for %d rounds, the clock went on by %d" % [waited, PortFighter.clock - clock])
	for i in 240:
		fight.step()
	var told := _places(l, n, "standing")
	var gave := []
	for a: PortFighter in l.all():
		gave.append("%s atk %+d def %+d pace %.2f" % [a.id, int(a.values.bonus.get("atk", 0)) - before[a][0], int(a.values.bonus.get("def", 0)) - before[a][1], a.walk_pace() / before[a][2]])
	var wants: Array = PortLinks.GIVES.get(n, [])
	for a: PortFighter in l.all():
		var spared := a == jack and n in PortLinks.NOT_THE_LEADER
		for g: Array in wants:
			if g[0] == 27 and int(a.values.bonus.get("atk", 0)) - before[a][0] != (0 if spared else int(g[1]) * int(a.values.record.get("atk", 0)) / 100):
				_bad(n, "ATK of %d" % a.id)
			if g[0] == 88 and int(a.values.bonus.get("def", 0)) - before[a][1] != int(g[1]) * int(a.values.record.get("def", 0)) / 100:
				_bad(n, "DEF of %d" % a.id)
			if g[0] == 57 and absf(a.walk_pace() - 1.5) > 0.001:
				_bad(n, "pace of %d" % a.id)
	if (n == PortLinks.ATTACK) != (not l.members[1].may_guard()) and l.members[1].moves.has(PortFighter.GUARD):
		_bad(n, "whether a member may guard")
	# the leader walks, then stands
	fight.stick = Vector2(0, 1)
	for i in 90:
		fight.step()
	fight.stick = Vector2.ZERO
	for i in 300:
		fight.step()
	told += "; " + _places(l, n, "after a walk")
	# what a hit costs
	var m: PortFighter = l.members[1]
	jack.gauge = 50
	m.taken = {by = null, damage = 5, kind = 3, time = PortFighter.clock, count = m.taken["count"] + 1}
	fight.step()
	var plain := 50 - int(jack.gauge)
	m.taken = {by = null, damage = 5, kind = 1, time = PortFighter.clock, count = m.taken["count"] + 1}
	fight.step()
	var guarded := 50 - plain - int(jack.gauge)
	if plain != 2 or guarded != (-4 if n == PortLinks.GUARD else 1):
		_bad(n, "a hit cost %d, a guarded one %d" % [plain, guarded])
	# the leader guards, the leader strikes
	fight.cross = true
	var guards := 0
	for i in 40:
		fight.step()
		guards = maxi(guards, l.all().slice(1).filter(func(a: PortFighter) -> bool: return a.state() == 5).size())
	fight.cross = false
	for i in 40:
		fight.step()
	var all_able := l.all().slice(1).filter(func(a: PortFighter) -> bool: return a.may_guard() and a.brain != null)
	var able := all_able.filter(func(a: PortFighter) -> bool: return not _blocked.has(a)).size()
	if guards < able or guards > all_able.size():        # one whose place is blocked follows the leader: he guards with him while he stands, not while he walks
		_bad(n, "%d of %d to %d members guard with the leader" % [guards, able, all_able.size()])
	fight.strike = true
	var strikes := 0
	for i in 60:
		fight.step()
		strikes = maxi(strikes, l.all().slice(1).filter(func(a: PortFighter) -> bool: return a.state() in [3, 13]).size())
	for i in 200:
		fight.step()
	while l.deed and not l.deed.may_end() and jack.link:       # the charge without a target ends at a wall
		fight.step()
	for i in 200 if l.deed else 0:
		fight.step()
	var should := 0 if n in PortLinks.NO_ATTACK_ANSWER or n in OWN_WAY else l.all().size() - 1
	if (strikes > 0) != (should > 0):
		_bad(n, "%d members strike with the leader, expected %s" % [strikes, "some" if should else "none"])
	if not jack.link:
		_bad(n, "it ended by itself, gauge %d" % int(jack.gauge))
		return
	told += "; " + _places(l, n, "after the blows")
	# one who is thrown down gets up in the link: his own script, which else says so, does not run there
	var faulty := m.brain != null and m.brain.fault
	if m.brain:
		m.brain.fault = false
	m.throw_down(true)
	var down := 0
	while m.hurt and down < 600:
		fight.step()
		down += 1
	if down in [0, 600]:
		_bad(n, "%d is still down %d rounds after he was thrown" % [m.id, down])
	if m.brain:
		m.brain.fault = faulty
	for i in 300:
		fight.step()
	if not jack.link:
		_bad(n, "it ended when one was thrown down")
		return
	# an ailment breaks it up
	var members := l.all()
	m.effects._take(PortEffects.POISONED, PortEffects.FOREVER)
	fight.step()
	fight.step()
	var thrown := members.filter(func(a: PortFighter) -> bool: return a.state() == 9).size()
	if jack.link or thrown != members.size():
		_bad(n, "after an ailment: link %s, %d of %d thrown" % [jack.link != null, thrown, members.size()])
	for a: PortFighter in members:
		if int(a.values.bonus.get("atk", 0)) != before[a][0] or int(a.values.bonus.get("def", 0)) != before[a][1] or absf(a.walk_pace() - before[a][2]) > 0.001 or a.walks_up or a.no_guard:
			_bad(n, "%d does not get back what he had" % a.id)
	if _blocked:
		told += "; %d could not reach the place" % _blocked.size()
		_blocked.clear()
	print("%s: leaps %d rounds (way %.1f), sign %d; hit %d, guarded %d; %d guard, %d strike with the leader; %s; %s" % [NAMES[n], leapt, longest, waited, plain, guarded, guards, strikes, ", ".join(gave), told])


## The Wave Link against one enemy who does not fall: the leader strikes once and the blow has to run through the row
## (LinkWave_Update, WaveLink_Update). Tested: every member strikes after the one before him, the leader is held from
## his blow until he has landed and turned, his leap is 400 to 550 long, every member leaps once behind the one
## before him, and in the end everybody is free again.
## The recorded party in the recorded room, with their weapons, the leader in the middle and one enemy with very
## many HP 300 before him; the other enemies are not there. [fight, leader, everybody, the enemy].
func _party(data: String, r: Dictionary) -> Array:
	var order := []
	var clothes := {}
	for k: String in r["who"]:
		var o: Dictionary = r["who"][k]
		order.append({who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(o["place"]), 20, int(o["bits"])]})
		if o.get("worn") is Array:                           # with their weapons: here they strike
			order[-1]["worn"] = o["worn"].map(func(x: float) -> int: return int(x))
		clothes[int(k.get_slice("#", 0))] = int(o["clothes"])
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))), order, [1], 1, clothes, false)
	var jack := fight.led.actor as PortFighter
	var everybody: Array = []
	var foe: PortFighter
	for f in fight.fighters:
		var a := f.actor as PortFighter
		everybody.append(a)
		a.leads = a == jack
		if f.side != 0:
			a.brain = null
			if foe:
				a.shown = false
			else:
				foe = a
	jack.blows.combo = r["combo"]
	jack.at = Vector3(MIDDLE.x, jack.at.y, MIDDLE.y)
	jack._find_ground()
	foe.at = jack.at + Vector3(sin(jack.heading), 0, cos(jack.heading)) * 300.0
	foe._find_ground()
	foe.values.record["hp"] = 30000
	jack.gauge = 100
	jack.target = foe
	return [fight, jack, everybody, foe]


## The wave of the Line Link (LinkLine_TryWave): when the leader strikes while all others strike too, one wave of
## figure 108d goes out for that attack, as wide as the row and 300 more but not above 600, and 6 of the gauge go.
## The members strike where they stand: their blows do not carry them from their places (Link_HoldPlace).
func _line(data: String, r: Dictionary) -> void:
	var made := _party(data, r)
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	var foe: PortFighter = made[3]
	if not fight.links.begin(jack, PortLinks.LINE, made[2]):
		_bad(PortLinks.LINE, "the wave: the link does not begin")
		return
	var l: PortLinks.Link = jack.link
	for i in 600:
		if l.step == 3 and l.leaps.is_empty():
			break
		fight.step()
	foe.at = jack.at + Vector3(sin(jack.heading), 0, cos(jack.heading)) * 230.0      # the wave goes 200 and its box reaches 38 farther
	foe._find_ground()
	var members := l.all()
	var before := {}
	for a: PortFighter in members:
		before[a] = a.at
	var sent := fight.missiles.sent
	var gauge := jack.gauge
	var waves := []                                      # [round, width of its box, way from the leader]
	var struck := 0                                      # blows of the wave on the enemy
	var moved := 0.0                                     # the farthest a member was carried while he struck
	var rose := 0.0                                      # what the blows gave the gauge meanwhile
	var last := gauge
	var attacks := 0                                     # attacks of the leader
	var was := 1
	fight.strike = true
	for i in 400:
		fight.step()
		rose += maxf(jack.gauge - last, 0.0)
		last = jack.gauge
		attacks += int(jack.state() == 13 and was != 13)
		was = jack.state()
		fight.strike = attacks < 1
		for m: PortMissiles.Missile in fight.missiles.all:
			if m.figure == PortLinks.WAVE_FIGURE and not waves.any(func(w: Array) -> bool: return w[3] == m):
				waves.append([i, 2.0 * float(m.info["balls"][0][3]), Vector2(m.at.x - jack.at.x, m.at.z - jack.at.z).length(), m])
		for a: PortFighter in members:
			if a.state() in [13, 15]:
				moved = maxf(moved, Vector2(a.at.x - before[a].x, a.at.z - before[a].z).length())
		if attacks and jack.state() == 1 and fight.missiles.all.is_empty() and i > 60:
			break
	for h: Array in fight.missiles.hits:
		struck += int(h[4] == PortLinks.WAVE_FIGURE and h[2] == foe)
	var row: float = Vector2(members[1].at.x - members[-1].at.x, members[1].at.z - members[-1].at.z).length()
	print("Line, the wave: %d attacks of the leader, %d waves%s, row %.0f wide, gauge %.1f -> %.1f, %d blows on the enemy, members carried %.1f at most" % [
		attacks, waves.size(), " at round %d, %.0f wide" % [waves[0][0], waves[0][1]] if waves else "", row, gauge, jack.gauge, struck, moved])
	if attacks != 1 or waves.size() != 1:
		_bad(PortLinks.LINE, "the wave: %d waves for %d attacks of the leader" % [waves.size(), attacks])
		return
	if absf(waves[0][1] - minf(row + 300.0, 600.0)) > 1.0:
		_bad(PortLinks.LINE, "the wave is %.0f wide, the row %.0f" % [waves[0][1], row])
	if fight.missiles.sent - sent != 1:
		_bad(PortLinks.LINE, "%d figures were sent, not the one wave" % (fight.missiles.sent - sent))
	if struck < 1:
		_bad(PortLinks.LINE, "the wave did not strike the enemy before the row")
	if moved > 1.0:
		_bad(PortLinks.LINE, "a member was carried %.1f by his own blow" % moved)
	if absf(gauge + rose - jack.gauge - 6.0) > 1.0:
		_bad(PortLinks.LINE, "the gauge went from %.1f to %.1f, the wave costs 6" % [gauge, jack.gauge])


## The Wide Link (LinkWide_Update): one press of the leader, and everybody attacks three times where he stands,
## straight on and 120 degrees to each side, and looks ahead again; every attack with a blow sends one wave for half a point.
## The shot of a staff has no blow; whether its wave comes depends on a count of missiles that is wrong in the original too.
func _wide(data: String, r: Dictionary) -> void:
	var made := _party(data, r)
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	if not fight.links.begin(jack, PortLinks.WIDE, made[2]):
		_bad(PortLinks.WIDE, "the three attacks: the link does not begin")
		return
	var l: PortLinks.Link = jack.link
	for i in 600:
		if l.step == 3 and l.leaps.is_empty():
			break
		fight.step()
	for i in 90:                                         # until all have turned where their places look
		fight.step()
	var members := l.all()
	var count := {}                                      # member -> his attacks
	var was := {}                                        # member -> his state in the round before
	var turned := {}                                     # member -> the directions he attacked in, degrees from where he began
	var began := {}
	var before := {}
	var seen := {}                                       # waves met so far
	var gauge := jack.gauge
	var blowless := 0                                    # attacks without a blow of their own
	var held := 0
	var moved := 0.0
	var rose := 0.0                                      # what the gauge got meanwhile
	var last := jack.gauge
	for a: PortFighter in members:
		count[a] = 0
		was[a] = 1
		turned[a] = []
		began[a] = a.heading
		before[a] = a.at
	fight.strike = true
	for i in 1500:
		var owed := l.owed
		fight.step()
		held += int(jack.forbidden == PortLinks.HELD)
		rose += maxf(jack.gauge - last + ceilf(maxf(l.owed - owed, 0.0)), 0.0)      # whole points are paid, and one may be paid in the round in which a blow fills the gauge
		last = jack.gauge
		for m: PortMissiles.Missile in fight.missiles.all:
			if m.figure == PortLinks.WAVE_FIGURE:
				seen[m] = true
		for a: PortFighter in members:
			if a.state() == 13 and was[a] != 13:
				count[a] += 1
				turned[a].append(roundi(rad_to_deg(wrapf(a.heading - began[a], -PI, PI))))
			if was[a] == 13 and a.state() != 13 and a.begun == PortFighter.NONE:
				blowless += 1
			was[a] = a.state()
			moved = maxf(moved, Vector2(a.at.x - before[a].x, a.at.z - before[a].z).length())
		if i > 100 and members.all(func(a: PortFighter) -> bool: return a.state() == 1 and int(l.wide.get(a, [0])[0]) == 0) and fight.missiles.all.is_empty():
			break
	var told := []
	var all_attacks := 0
	for a: PortFighter in members:
		told.append("%d %s, %d waves" % [a.id, turned[a], seen.keys().filter(func(m: PortMissiles.Missile) -> bool: return m.owner == a).size()])
		all_attacks += count[a]
		if count[a] != 3:
			_bad(PortLinks.WIDE, "member %d attacked %d times, not three" % [a.id, count[a]])
		else:
			var sides: Array = [wrapi(turned[a][1] - turned[a][0], -180, 180), wrapi(turned[a][2] - turned[a][0], -180, 180)]
			var wanted: Array = PortLinks.WIDE_SIDES[members.find(a)].map(func(x: float) -> int: return roundi(rad_to_deg(x)))
			if absi(sides[0] - wanted[0]) > 6 or absi(sides[1] - wanted[1]) > 6:
				_bad(PortLinks.WIDE, "member %d attacked %s to the sides, not %s" % [a.id, sides, wanted])
		if count[a] and absf(wrapf(a.heading - began[a] - deg_to_rad(turned[a][0]), -PI, PI)) > 0.12:
			_bad(PortLinks.WIDE, "member %d does not look ahead again" % a.id)
	print("Wide, the three attacks: %s; %d waves, %d attacks without a blow, gauge %.1f -> %.1f, the gauge got %.1f meanwhile, the leader held %d rounds, carried %.1f at most" % ["; ".join(told), seen.size(), blowless, gauge, jack.gauge, rose, held, moved])
	if seen.size() > all_attacks or seen.size() < all_attacks - blowless:
		_bad(PortLinks.WIDE, "%d waves for %d attacks, %d of them without a blow" % [seen.size(), all_attacks, blowless])
	if absf(gauge + rose - jack.gauge - 0.5 * seen.size()) > 1.0:
		_bad(PortLinks.WIDE, "the gauge went from %.1f to %.1f for %d waves" % [gauge, jack.gauge, seen.size()])
	if moved > 1.0:
		_bad(PortLinks.WIDE, "a member was carried %.1f by his own blow" % moved)


## The Wave Link when the leader strikes again and again: they strike one after the other, each leaps 400 to 550 cm to the front, and meanwhile the leader can do nothing. r: the recording.
func _row(data: String, r: Dictionary) -> void:
	var made := _party(data, r)
	var fight: PortFight = made[0]
	var jack: PortFighter = made[1]
	var everybody: Array = made[2]
	if not fight.links.begin(jack, PortLinks.WAVE, everybody):
		_bad(PortLinks.WAVE, "the row: it does not begin")
		return
	var l: PortLinks.Link = jack.link
	for i in 600:
		if l.step == 3:
			break
		fight.step()
	var members := l.all()
	var struck := {}                                     # member -> round of his first blow
	var leapt := {}                                      # member -> length of his leap
	var held := 0                                        # rounds the leader could do nothing
	fight.strike = true
	# LinkWave_Update clamps the destination before the hit delay. The attack
	# can keep moving Jack during that delay, before Leap_Update takes off.
	var requested := -1.0
	for i in 900:
		var origin := jack.at
		fight.step()
		if requested < 0 and (l.waits.has(jack) or l.leaps.has(jack)):
			var goal: Vector3 = l.waits[jack][1] if l.waits.has(jack) else l.leaps[jack][7]
			requested = Vector2(goal.x - origin.x, goal.z - origin.z).length()
		fight.strike = fight.strike and not struck.has(jack)
		held += int(jack.forbidden == PortLinks.HELD)
		for a: PortFighter in members:
			if a.state() == 13 and not struck.has(a):
				struck[a] = i
			if l.leaps.has(a) and not leapt.has(a):
				leapt[a] = Vector2(l.leaps[a][1].x - l.leaps[a][0].x, l.leaps[a][1].z - l.leaps[a][0].z).length()
		if not jack.link:
			break
		if leapt.size() == members.size() and l.leaps.is_empty() and members.all(func(a: PortFighter) -> bool: return fight.links.forbids(a) == 0 and a.state() == 1):
			break
	var told := []
	for a: PortFighter in members:
		told.append("%d strikes at %s, leaps %s" % [a.id, struck.get(a, "never"), "%.0f" % leapt[a] if leapt.has(a) else "never"])
	print("Wave, the row: %s; the leader held %d rounds" % ["; ".join(told), held])
	if not jack.link:
		_bad(PortLinks.WAVE, "the row: it ended by itself, gauge %d" % int(jack.gauge))
		return
	for i in members.size():
		if not struck.has(members[i]) or not leapt.has(members[i]):
			_bad(PortLinks.WAVE, "the row: %d did not strike or did not leap" % members[i].id)
		elif i > 0 and struck[members[i]] <= struck[members[i - 1]]:
			_bad(PortLinks.WAVE, "the row: %d struck before the one before him" % members[i].id)
	if requested < 399 or requested > 551:
		_bad(PortLinks.WAVE, "the row: the leader requested %.0f" % requested)
	if held < 10 or fight.links.forbids(jack):
		_bad(PortLinks.WAVE, "the row: the leader was held %d rounds, still held %s" % [held, fight.links.forbids(jack) != 0])
	fight.links.close()


## How far the members are from their places, and which way they look; more than NEAR or 10 degrees is wrong. Who cannot reach his place is left out.
func _places(l: PortLinks.Link, n: int, when: String) -> String:
	var worst := 0.0
	var turn := 0.0
	var each := []
	for i in range(1, 4):
		var a: PortFighter = l.members[i]
		if not a:
			continue
		var there: Array = (a.links as PortLinks).place(l, i)
		if l.how[a].step == PortLinks.FOLLOW and when != "standing":      # a wall or the edge of the room is before his place: he stays near the leader
			_blocked[a] = true
			continue
		worst = maxf(worst, Vector2(there[0].x - a.at.x, there[0].z - a.at.z).length())
		turn = maxf(turn, absf(wrapf(there[1] - a.heading, -PI, PI)))
		each.append([a.id, l.how[a].step, a.state(), a.moves.now, snappedf(a.moves.time, 0.1), roundi(Vector2(there[0].x - a.at.x, there[0].z - a.at.z).length()), roundi(rad_to_deg(wrapf(there[1] - a.heading, -PI, PI)))])
	if worst > NEAR or turn > deg_to_rad(10):
		_bad(n, "%s: %.0f from the place, %.0f degrees off %s" % [when, worst, rad_to_deg(turn), each])
	return "%s %.1f off" % [when, worst]
