extends SceneTree
## Who has a battle script is beaten in the middle of something, and the fight has to come to its end:  -s port/beaten_check.gd [-- NUMBER ..] (people and creatures; none = the bosses of the story)
## Four moments: he has just asked for his volty attack; ours takes his last HP; a Line Link of ours runs; he is in an attack or has something in the air.

const LINE := PortLinks.LINE
const PARTY := [1, 2, 3, 8]
const BOSSES := [10, 12, 13, 20, 83, 85, 93, 96, 159, 162, 179, 202, 210, 211, 247, 253, 254, 262, 266, 1001, 1061, 1062, 1064, 1079, 1080, 1127, 1131, 1152]
const WAITS := 1500                # rounds until it has to be over; the longest leave has 500
const HIT := {index = 0, bits = PortHarm.ALWAYS, up = 0, radius = 0, arc = 360, again = 60, me = 4, damage = 1, back = 0.0, power = 30.0, m1a = 0, effects = []}
const MOMENTS := ["asks for a volty attack", "ours hits him", "a link of ours runs", "he attacks"]

var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
var ground: Dictionary
var fight: PortFight
var foe: PortFighter
var foe_id := 0
var jack: PortFighter
var wrong := 0
var _cases := 0                    # and how many were tried
var done := [0, 0, 0, 0]           # how often each moment came about


## The tree has to stand first.
func _initialize() -> void:
	_run.call_deferred()


## Each fighter, each moment.
func _run() -> void:
	ground = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var args := OS.get_cmdline_user_args()
	var ids: Array = Array(args).map(func(x: String) -> int: return int(x)) if args else BOSSES
	for id: int in ids:
		if ids.find(id) % 10 == 0:
			printerr("%d of %d, %d s" % [ids.find(id), ids.size(), Time.get_ticks_msec() / 1000])
		for moment in 4:
			_one(id, moment)
	print("%d fighters; came about: %s" % [ids.size(), done])
	print(preload("res://port/verdict.gd").line("beaten_check", _cases, wrong, "fights"))
	OS.kill(OS.get_process_id())


## Jack and three companions against him alone.
func _begin(id: int) -> bool:
	seed(id)
	fight = PortFight.new(data)
	root.add_child(fight)
	fight.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var s := PortState.new()
	for i in 8:                                          # Jack has learned his volty attacks
		s.flags[PortVolty.LEARNED + i] = 1
	s.things[1] = {81: 1, 584: 1, 586: 1, 339: 1}         # with bare hands he has no volty attack
	s.worn[1] = s.things[1].duplicate()
	s.party = PARTY.map(func(n: int) -> Array: return [n, false])
	fight.begin(data, null, PortGround.open(ground), [{who = id, copy = 0, words = [1 | 1 << 16, 0, 1]}], PARTY, 1, {}, false, s)
	foe = null
	for f in fight.fighters:
		var a := f.actor as PortFighter
		if f.side == 0:
			a.values.record["hp"] = 9999
			a.values.record["hp_most"] = 9999
			if f.id == 1:
				jack = a
		else:
			foe = a
	return foe != null


## One round, as the field makes it. The result of the fight, 0 = it goes on.
func _step() -> int:
	fight.step()
	return fight.end.step(fight) if not fight.blast else 0


## His last HP go, by a blow of Jack's; if nothing can hurt him now, in the first round in which it can. False = never.
func _beat() -> bool:
	for n in WAITS:
		for i in 60:
			if not foe.defeated:
				foe.values.record["hp"] = 1
				foe.take(jack, HIT, {element = 0, kind = 0, target = 3})
		if foe.defeated:
			if n:
				print("       %d could be beaten only after %d rounds" % [foe_id, n])
			return true
		if not n:
			print("       %d is not to be hurt: movement %d, barrier %s, passes through %s, news %s" % [foe_id, foe.moves.now, foe.effects.stops(0), foe.passed_through(), foe.news.back()])
		_step()
	return false


## One fight.
func _one(id: int, moment: int) -> void:
	foe_id = id
	if not _begin(id):
		_leave()
		return
	for i in 90 + id % 60:                               # he comes in, turns round, thinks
		_step()
	var there := false
	jack.target = foe
	match moment:
		0:
			if PortBlast.has(foe):
				foe.volty.add(PortVolty.FULL)
				foe.target = jack
				foe.asks_blast = true
				there = PortBlast.possible(foe)
				fight.wants_blast = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor == foe)[0]
				_beat()
		1:
			foe.values.record["hp"] = 1
			for i in 900:
				if not there:
					jack.volty.put(PortVolty.FULL)
					jack.target = foe
					jack.asks_blast = true
				_step()
				there = there or fight.blast != null
				if there and not fight.blast:
					break
			if not foe.defeated:                         # it has missed
				_beat()
		2:
			jack.volty.add(PortVolty.FULL)
			var everybody := fight.fighters.map(func(f: PortFight.Fighter) -> PortFighter: return f.actor)
			there = fight.links.begin(jack, LINE, everybody)
			for i in 120:
				_step()
			_beat()
		3:
			for i in 1200:
				_step()
				if foe.striking or foe.spell.state or fight.missiles.all.any(func(m: PortMissiles.Missile) -> bool: return m.owner == foe):
					there = true
					break
			for i in 20:
				_step()
			_beat()
	done[moment] += int(there)
	if not there:
		_leave()
		return
	_cases += 1  # Count only moments that reached the verdict below.
	var begun := false
	var result := 0
	var rounds := 0
	while not result and rounds < WAITS:
		for f in fight.fighters:                         # whom he has called for help is beaten as well, else the fight goes on by right
			if f.joined and f.side == 1 and f.actor.shown and not (f.actor as PortFighter).defeated and not (f.actor as PortFighter).returning:
				f.values.record["hp"] = 0
				(f.actor as PortFighter).die()
		result = _step()
		rounds += 1
		begun = begun or fight.blast != null and fight.blast.by == foe
	if result != 0x10c or begun or not foe.defeated:
		wrong += 1
		print("WRONG  %d, %s: result %x after %d rounds, beaten %s, shown %s, movement %d (%s), HP %s, his volty attack came %s" % [id, MOMENTS[moment], result, rounds, foe.defeated, foe.shown, foe.moves.now,
				"ended" if foe.moves.ended else "runs", foe.values.record["hp"], begun])
	_leave()


## The next one begins with nothing left.
func _leave() -> void:
	fight.close()
	fight.free()
	fight = null
