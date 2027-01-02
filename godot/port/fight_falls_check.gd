extends "res://port/fight_rules_check.gd"
## Falls and throws without a blow, and who loses whom from sight:  -s port/fight_falls_check.gd
## A link that is broken up, the jump before the earthquake, poison on the ground and in the air, a flyer who is frozen, the leader of a link before he guards, creatures that
## cannot be aimed at, and what is refused while a thing is used.

const FLYER := 1019
const PARTY := [1, 2, 3, 8]  # persons, the leader first
const FAR := 5000.0  # cm, nobody looks so far


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	var flight := PortThrow.new()
	flight.of_class(-1)
	flight.prepare(10, 1, 0)
	tell("unknown weight cannot be thrown", flight.is_set(), false)
	flight.of_class(5)
	flight.lay(Vector3(0, 0.4, 0), 0)
	flight.begin([1, 2, 6, 7])
	flight.step(0)
	tell("bounce timing uses airborne prediction", [flight.springs(), flight.hurry(0)], [true, 4.0])
	flight.step(0)
	tell("actual first bounce step still has ground friction", flight.state, PortThrow.BOUNCES)
	_broken_link()
	_quake()
	_poisoned()
	_thrown_down()
	_poisoned_above()
	_frozen_above()
	_leader_looks()
	_out_of_sight()
	_small_ones()
	print("fight_falls_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Whatever a member does, he is thrown when the link breaks: also who falls, lies, gets up or has just been defeated; not who is held still (Link_End, Fighter_Fly).
func _broken_link() -> void:
	var got := {}
	for how: String in ["stands", "falls", "lies", "gets up", "defeated", "own defeat", "petrified"]:
		var x := _linked(PortLinks.LINE)
		var m: PortFighter = x[1].members[1]
		match how:
			"falls": m.hurt = PortFighter.FALLS
			"lies": m.hurt = PortFighter.LIES
			"gets up": m.hurt = PortFighter.RISES
			"defeated":
				m.hurt = PortFighter.FALLS
				m.defeated = true
			"own defeat":
				m.hurt = PortFighter.ENDS
				m.defeated = true
			"petrified":
				m.effects.ailment = PortEffects.PETRIFIED
				m.effects.lasted = 999
		x[1].broken = true
		x[0].links.end(x[1], false)
		got[how] = m.hurt == PortFighter.FALLS and m.push._next.is_finite() and m.push._next.length() > 10
		x[0].free()
	tell("the link breaks: thrown back", got, {"stands": true, "falls": true, "lies": true, "gets up": true, "defeated": true, "own defeat": false, "petrified": false})


## Only who lies stays down in the jump before an earthquake (Earthquake_Update).
func _quake() -> void:
	var x := _linked(0)
	x[3].hurt = PortFighter.RISES
	x[4].hurt = PortFighter.LIES
	var q := PortHelpers.Quake.new()
	q.by = x[2]
	q.tick(x.slice(2), null, {})
	tell("the jump: the leader, one who gets up, one who lies, one who stands", x.slice(2, 6).map(func(a: PortFighter) -> bool: return a.push._next.is_finite()), [true, true, false, true])
	x[0].free()


## How many rounds he falls, and the greatest distance to where he was.
func _falls_for(f: PortFight, a: PortFighter) -> Array:
	var from := a.at
	var n := 0
	var far := 0.0
	while a.hurt == PortFighter.FALLS and n < 300:
		f.step()
		n += 1
		far = maxf(far, Vector2(a.at.x - from.x, a.at.z - from.z).length())
	return [n, far]


## Poison on the ground: no flight, so the movement has its own pace.
func _poisoned() -> void:
	var f := _fight()
	var a := _one(f, 2)
	for i in 5:
		f.step()
	a.die()
	var got := _falls_for(f, a)
	var own: int = roundi(a.moves.moves[PortFighter.FALL].length)
	tell("poison: his fall of %d rounds takes" % own, "%d, long enough: %s" % [got[0], got[0] >= own], "%d, long enough: true" % got[0])
	f.free()


## The same for a script that lets him fall; one who lies falls again.
func _thrown_down() -> void:
	var f := _fight()
	var a := _one(f, 2)
	for i in 5:
		f.step()
	a.throw_down(false)
	var got := _falls_for(f, a)
	tell("falls by a script: as long as the movement", got[0] >= roundi(a.moves.moves[PortFighter.FALL].length), true)
	tell("he lies", a.state(), 10)
	a.throw_down(false)
	tell("and falls again", a.state(), 9)
	f.free()


## Who hovers is thrown 5 back, and comes down.
func _poisoned_above() -> void:
	var f := _fight([FLYER])
	var bird := _one(f, FLYER)
	for i in 5:
		f.step()
	bird.brain = null
	bird.die()
	var laid := bird.push._next
	tell("poison in the air: laid ready, times his weight", [snappedf(laid.length() * bird.push.weight, 0.01), laid.y < 0, Vector2(laid.x, laid.z).dot(Vector2(sin(bird.heading), cos(bird.heading))) < 0], [5.0, true, true])
	f.free()


## Who hovers and is frozen falls by his weight and does not stand on the floor at once (Ailment_HoldStill).
func _frozen_above() -> void:
	var f := _fight([FLYER])
	var bird := _one(f, FLYER)
	for i in 30:
		f.step()
	bird.effects._take(PortEffects.PETRIFIED, 300)
	var held := -1
	var down := -1
	for i in 200:
		f.step()
		if held < 0 and bird.effects.holds():
			held = i
		if held >= 0 and down < 0 and bird._high() < 0.1:
			down = i
	tell("a flyer turns to stone %d up: rounds until he is down, bounces" % roundi(bird.flight.height), [down - held > 15 and down - held < 45, bird.push.flies()], [true, false])
	f.free()


## The leader of a link has walked with cross held: when he begins to guard he looks for his target; who has only stood does not.
func _leader_looks() -> void:
	var got := []
	for walked: bool in [true, false]:
		var x := _linked(PortLinks.LINE)
		var lead: PortFighter = x[2]
		lead.target = x[6]
		x[6].at = lead.at + PortLinks._turned(0, 600, lead.heading + 2.0)
		x[0].links.cross_held = true
		lead.moves.begin(PortFighter.LEFT if walked else PortFighter.STAND)
		lead.slide([])
		lead.moves.begin(PortFighter.STAND)
		lead.slide([])
		lead.moves.begin(PortFighter.GUARD)
		lead.slide([])
		got.append(absf(wrapf(lead.wish_heading - lead.heading, -PI, PI)) > 1.9)
		x[0].free()
	tell("before he guards he turns to his target: after walking, after standing", got, [true, false])


## Effect 93 and the Guard Link: people lose him, creatures from 2000 on do not.
func _out_of_sight() -> void:
	var x := _linked(0)
	var got := []
	for by: String in ["effect", "link"]:
		x[2].target = x[6]
		x[3].target = x[6]
		var was: int = x[3].id
		x[3].id = 2030
		if by == "effect":
			x[6].effects.start_own(PortEffects.NO_AIM, 0)
		else:
			x[6].hide_away(true)
		got.append([x[2].target == null, x[3].target == x[6]])
		x[3].id = was
	tell("nobody can aim at him: a person loses him, one with a number from 2000 on keeps him", got, [[true, true], [true, true]])
	x[0].free()


## What is refused, and what a script hears.
func _small_ones() -> void:
	var f := _fight()
	for i in 5:
		f.step()
	var a := _one(f, 2)
	a.uses_thing = true
	tell("he uses a thing", a.state(), 18)
	var could := a.moves.has(PortFighter.LURE)
	tell("throws his guard open meanwhile", a.opens_guard(), false)
	a.uses_thing = false
	a._dodge = 0
	tell("or when he turns for a dodge", a.opens_guard(), false)
	a._dodge = PortFighter.NONE
	tell("else, when he has the movement", a.opens_guard(), could)
	a._be_well(0)
	_when_guard_opens(a)
	a.hurt = PortFighter.RISES
	a.fly_and_drop(4, 4, 4)
	tell("getting up he can be knocked", a.hurt == PortFighter.FLINCHES, true)
	a._be_well(0)
	var foe := _one(f, GOBLIN)
	a.face_to(foe, 0.0)
	foe.grab = PortGrab.new()
	a._follow_script(false, [])
	tell("who holds another is looked at no longer", a._faces.is_empty(), true)
	foe.grab = null
	a.face_to(foe, 0.0)
	foe.shown = false
	a._follow_script(false, [])
	tell("nor who has left the fight", a._faces.is_empty(), true)
	foe.shown = true
	f.free()


## A fight of four of ours against two enemies who stand far away, with this link of theirs begun and in place; 0 = none. [fight, link, ours.., enemies..]
func _linked(number: int, rounds := 400) -> Array:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	var order := []
	for i in 4:
		order.append({who = PARTY[i], copy = 0, words = [PortFight.JACKS_PLACES + i, 20, 0]})
	order[0]["worn"] = [81, 584, 586, 339]                 # a weapon first
	for i in 2:
		order.append({who = GOBLIN, copy = i, words = [1 + i | PortFight.NO_SCRIPT << 16, 0, 1]})
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, PARTY, 1, {}, false)
	var all: Array = f.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	for a: PortFighter in all.slice(4):
		a.brain = null
		a.at += Vector3(FAR, 0, 0)
	all[0].leads = true
	all[0].gauge = 100
	if number:
		f.links.begin(all[0], number, all)
	for i in rounds if number else 0:
		if all[0].link and all[0].link.step == 3:
			break
		f.step()
	return [f, all[0].link] + all


## In which states he can throw his guard open: row "flinch" of Motion_MayBegin, asked by Motion_GuardBroken. Only standing, walking and while he prepares a miracle.
func _when_guard_opens(a: PortFighter) -> void:
	var got := {}
	for what: String in ["stands", "walks", "guards", "attacks", "prepares a spell", "lets it go", "prepares a miracle", "lets that go"]:
		a._be_well(0)
		a._comes = []
		a.striking = false
		a.spell.state = PortSpell.NONE
		a.moves.begin(PortFighter.STAND)
		match what:
			"walks": a.moves.begin(PortFighter.LEFT)
			"guards": a.moves.begin(PortFighter.GUARD)
			"attacks": a.striking = true
			"prepares a spell", "prepares a miracle": a.spell.state = PortSpell.COUNTS
			"lets it go", "lets that go": a.spell.state = PortSpell.GONE
		a.spell.miracle = what in ["prepares a miracle", "lets that go"]
		got[what] = a.opens_guard()
	a.striking = false
	a.spell.state = PortSpell.NONE
	a.spell.miracle = false
	a._comes = []
	a._be_well(0)
	tell("throws his guard open when he", got, {"stands": true, "walks": true, "guards": false, "attacks": false, "prepares a spell": false, "lets it go": false, "prepares a miracle": true, "lets that go": false})
