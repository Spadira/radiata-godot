extends SceneTree
## Who of the companions can cure what, whether to others, and what scripts do with it; the guard thrown open to lure an enemy; what a script hears of the one it has noted and of the members of its link.
## godot --headless -s port/helps_check.gd

const FLORA := 59                  # one miracle cures all, another gives HP, both to others
const GENIUS := 8                  # gives HP to himself only
const CLARENCE := 24               # a skill that cures all, no HP
const WOLF := 1003                 # an enemy

var data := ProjectSettings.globalize_path("res://").path_join("../data")
var wrong := 0                     # faults found


## The tree has to stand first; then _run().
func _initialize() -> void:
	_run.call_deferred()


## All of it.
func _run() -> void:
	_helps()
	_lures()
	_leaves()
	_link()
	print("helps_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line; false counts as a fault.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = got == should
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## Jack and these companions against one enemy, nobody thinks: [fight, person -> PortFighter].
func _fight(with: Array) -> Array:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var s := PortState.new()
	s.party = [[1, false]]
	for who: int in with:
		s.party.append([who, false])
	var order := [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0], worn = [81]}]      # Jack has a sword: with bare hands he has no volty attack
	for i in with.size():
		order.append({who = with[i], copy = 0, words = [PortFight.JACKS_PLACES + 1 + i, 20, 0]})
	order.append({who = WOLF, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]})
	f.begin(data, Mods.new("", false), PortGround.open(info), order, [1] + with, 1, {}, false, s)
	var all := {}
	for o in f.fighters:
		var a := o.actor as PortFighter
		all[o.id] = a
		a.unhurt = true
	return [f, all]


## What each can mend, and which move a script gets for it.
func _helps() -> void:
	var made := _fight([FLORA, GENIUS, CLARENCE])
	var f: PortFight = made[0]
	var flora: PortFighter = made[1][FLORA]
	var jack: PortFighter = made[1][1]
	var ask := func(who: int) -> Array: return range(12, 16).map(func(n: int) -> int: return int(PortBrain.new()._answer(n, made[1][who])[0]))
	tell("Flora: gives HP, cures, both to others", ask.call(FLORA), [1, 0x1ff, 1, 0x1ff])
	tell("Genius: gives HP, but to nobody else", ask.call(GENIUS), [1, 0, 0, 0])
	tell("Clarence: cures, but gives no HP", ask.call(CLARENCE), [0, 0x1ff, 0, 0x1ff])
	var mind := flora.brain
	mind.remembered = jack
	mind._which_attack(200)
	tell("the friend is well: a cure is sort", [PortBrain.r[0], PortBrain.r[1]], [0, 0])
	mind._which_attack(201)
	tell("he lacks HP: what helps is sort", [PortBrain.r[0], PortBrain.r[1]], [105, 1])
	mind._attack(201)
	tell("Flora begins the miracle that gives HP", int(flora.spell.counted), _number(flora, 1))
	_drop(flora)
	jack.effects.ailment = PortEffects.POISONED
	mind._which_attack(200)
	tell("he is poisoned: a cure is sort", [PortBrain.r[0], PortBrain.r[1]], [105, 1])
	mind._attack(105)
	tell("Flora begins the miracle that cures", int(flora.spell.counted), _number(flora, 2))
	jack.effects.ailment = 0
	var seen := made[1][CLARENCE] as PortFighter
	seen.brain.all.assign(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 0).map(func(o: PortFight.Fighter) -> PortFighter: return o.actor))
	PortBrain._list.assign(seen.brain.all)
	seen.brain._search(20 | 1 << 16, 0, 0)
	tell("who can give a friend HP: Flora and the one the player leads", PortBrain._list.map(func(a: PortFighter) -> int: return a.id), [1, FLORA])
	# search 16, whom the fewest aim at: a missile that aims at Flora does not count (Fighters_KeepPeople)
	for a: PortFighter in seen.brain.all:
		a.target = null
	var missile := PortFighter.new()
	missile.id = 2000
	missile.target = flora
	jack.target = seen
	seen.brain.all.append(missile)
	PortBrain._list.assign([flora, seen])
	seen.brain._search(16 | 1 << 16, 0, 0)
	tell("the fewest aim at Flora, a missile does not count", PortBrain._list.map(func(a: PortFighter) -> int: return a.id), [FLORA])
	seen.brain.all.erase(missile)
	# jump_if reads a whole number: a half is 0 (Brain_ReadNumber)
	var at := PackedByteArray()
	at.resize(8)
	at.encode_u32(0, 64)
	var before := seen.brain._data
	for v: Array in [[0.5, 8], [1.5, 64]]:
		at.encode_float(4, v[0])
		seen.brain._data = at
		tell("jump_if with %s goes on at" % v[0], seen.brain._do(0x1009, 3, 0, 8), v[1])
	seen.brain._data = before
	f.free()


## Number the port gives the move of his that mends this bit first.
func _number(a: PortFighter, bit: int) -> int:
	for m: Array in PortBrain.moves_of(a.blows):
		if m[3] & bit:
			return m[2]
	return -1


## He forgets what he was about to do.
func _drop(a: PortFighter) -> void:
	a.stop()
	a.spell.state = 0


## Attack 107: movement 23, he counts as flinching meanwhile and then stands again.
func _lures() -> void:
	var made := _fight([FLORA])
	var f: PortFight = made[0]
	var flora: PortFighter = made[1][FLORA]
	for i in 30:
		f.step()
	var waits := 0
	while flora.state() != 1 and waits < 600:            # not in the middle of a blow: then nobody can (opens_guard)
		f.step()
		waits += 1
	flora.brain._attack(107)
	tell("Flora opens her guard", [PortBrain.r[0], flora.state()], [1, 19])
	flora.brain._attack(107)
	tell("not twice at once", PortBrain.r[0], 0)
	f.step()
	f.step()
	tell("her movement", flora.moves.now, PortFighter.LURE)
	var n := 0
	while flora.state() == 19 and n < 600:
		f.step()
		n += 1
	tell("then she stands", [flora.state(), n < 600], [1, true])
	f.free()


## The one a script has noted leaves: another of his side takes his place.
func _leaves() -> void:
	var made := _fight([FLORA, GENIUS])
	var f: PortFight = made[0]
	var mind: PortBrain = made[1][FLORA].brain
	mind.remembered = made[1][GENIUS]
	made[1][GENIUS].shown = false
	made[1][GENIUS].defeated = true
	mind.think()
	tell("noted after the noted one is gone", mind.remembered in [made[1][1], made[1][FLORA]], true)
	mind.remembered = made[1][WOLF]
	made[1][WOLF].shown = false
	mind.think()
	tell("and when nobody of that side is left", mind.remembered, null)
	f.free()


## The leader of a link hears of hits of the members; his gauge is told as 0.
func _link() -> void:
	var made := _fight([FLORA, GENIUS, CLARENCE])
	var f: PortFight = made[0]
	var jack: PortFighter = made[1][1]
	var genius: PortFighter = made[1][GENIUS]
	jack.gauge = 50
	for i in 120:
		f.step()
	var mind := PortBrain.new()
	mind.me = jack
	tell("the leader's gauge before the link", mind._answer(3, jack)[0] > 0, true)
	tell("a link begins", f.links.begin(jack, PortLinks.LINE, f.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)), true)
	tell("his gauge while the others are on their way", mind._answer(3, jack)[0] > 0, true)
	for i in 600:
		if not jack.link or jack.link.taken_in:
			break
		f.step()
	tell("his gauge in the link", mind._answer(3, jack)[0], 0)
	tell("nobody was hit", mind._link_was_hit(), {})
	PortFighter.clock += 1
	genius.taken = {by = made[1][WOLF], damage = 5, kind = 4, time = PortFighter.clock, count = 1}
	tell("a member was hit: how and by whom", [mind._link_was_hit().get("kind"), genius.taken["by"].id], [4, WOLF])
	tell("told once", mind._link_was_hit(), {})
	f.free()
