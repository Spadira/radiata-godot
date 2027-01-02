extends "res://port/fight_rules_check.gd"
## When companions use their volty attack by themselves: never while Jack leads the group; with somebody else marked as its leader, as Ganz in scenes 501 and 502, from 30 seconds on with a full gauge:  -s port/blast_holds_check.gd

const GANZ := 2
const RIDLEY := 3
const LARGE := 1015
const WAITS := 1800                # rounds the scripts of both let pass (fight_time)
const ROUNDS := 5400               # of each fight: 90 seconds


## A fight of Jack, Ganz and Ridley, all led as in play, with this one marked as leader of the group.
func _party(marked: int, auto: bool, number: int) -> PortFight:
	seed(number)
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var order := []
	for i in 3:
		order.append({who = [1, GANZ, RIDLEY][i], copy = 0, words = [PortFight.JACKS_PLACES + i, 20, 0]})
	for i in 2:
		order.append({who = LARGE, copy = i, words = [1 + i, 0, 1]})
	var s := PortState.new()
	s.party = [[1, false], [GANZ, true], [RIDLEY, true]]
	s.marked = marked
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, [1, GANZ, RIDLEY], 1, {}, false, s)
	PortExtras.lead_others = true
	f.played = PortPlayed.open(f, s, data)
	f.played.set_auto(auto, true)
	return f


## Plays it with a full gauge: [who, round, mode of his script] of all volty attacks; a wish that waits at the end and never began is [who, -1].
func _blasts(f: PortFight, lead: bool) -> Array:
	var out := []
	var last: PortBlast = null
	for i in ROUNDS:
		for o in f.fighters:
			if o.side == 1:
				o.values.record["hp_most"] = 9000
				o.values.record["hp_limit"] = 9000
			o.values.record["hp"] = o.values.most_hp()
		if not f.blast:
			(f.fighters[0].actor as PortFighter).volty.put(PortVolty.FULL)
		if lead and i % 900 == 450:                          # the player leads another one, and Jack again
			f.played.hand(f.fighters[1] if f.led.id == 1 else f.fighters[0], true)
		f.step()
		if f.blast and f.blast != last:
			last = f.blast
			out.append([last.by.id, int(PortFighter.clock), last.by.brain.mode if last.by.brain else -1])
	for o in f.fighters:
		if o.actor.waits_for_blast and not f.blast:
			out.append([o.id, -1])
	return out


## One kind of fight, several times: [attacks of companions, attacks of Jack], each [who, round].
func _several(marked: int, auto: bool, lead: bool, learned: bool, many: int) -> Array:
	var out := [[], []]
	for n in many:
		var f := _party(marked, auto, 100 + n)
		for k in range(1, 5):
			f._state.flags[PortVolty.LEARNED + k] = int(learned)
		for b: Array in _blasts(f, lead):
			out[int(b[0] == 1)].append(b)
		f.free()
	print("  %d marked, auto %s, the lead changes %s, Jack has learned his %s: companions %s, Jack %s" % [marked, auto, lead, learned, out[0], out[1]])
	return out


## Jack leads the group: nobody uses it.
func _jack_leads() -> void:
	for how: Array in [[false, false], [true, false], [false, true]]:
		var got := _several(1, how[0], how[1], true, 1)
		tell("Jack leads the group: volty attacks by themselves", got[0].size() + got[1].size(), 0)


## Ganz leads it: the companions do, and Jack only if he has learned his.
func _ganz_leads() -> void:
	for how: Array in [[false, false, false], [true, false, false], [false, true, false], [true, false, true]]:
		var got := _several(GANZ, how[0], how[1], how[2], 3)
		tell("Ganz leads the group: companions use it, none before 30 seconds", [got[0].size() > 0, (got[0] + got[1]).any(func(b: Array) -> bool: return b[1] < WAITS)], [true, false])      # also a wish that never began
		if not how[2]:
			tell("Jack has not learned his: his volty attacks", got[1].size(), 0)


## Jack in auto battle with each kind of weapon, changed in the middle of the fight: [his script may wish for it, so may the buttons], first with only this attack learned, then with only the three others.
func _each_weapon() -> void:
	var all := PortFightData.new(data)
	var f := _party(1, true, 1)
	var jack: PortFight.Fighter = f.fighters[0]
	var a := jack.actor as PortFighter
	for kind in range(1, 5):
		while a.striking:
			f.step()
		jack.values.dress([range(1, 700).filter(func(n: int) -> bool: return int(all.thing(n).get("weapon", {}).get("sort", 0)) == kind)[0]])
		f.refit(jack, data, Mods.new(data.path_join("../mods"), false), 0)
		f.played.other_weapon(jack)
		var got := []
		for learned: bool in [true, false]:
			for k in range(1, 5):
				f._state.flags[PortVolty.LEARNED + k] = int((k == kind) == learned)
			a.volty.put(PortVolty.FULL)
			a.target = f.fighters[3].actor
			a.brain._attack(106)
			got.append([a.asks_blast, f._may_blast(jack)])
			a.asks_blast = false
			a.could_blast = false
		tell("weapon of kind %d: learned, and only the others learned" % kind, got, [[true, true], [false, false]])
	f.free()


## Everything or, with "jack" or "ganz" behind --, one part; then the verdict.
func _go() -> void:
	await process_frame
	var which := OS.get_cmdline_user_args()
	_each_weapon()
	if not which or "jack" in which:
		_jack_leads()
	if not which or "ganz" in which:
		_ganz_leads()
	print("blast_holds_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
