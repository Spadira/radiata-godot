class_name PortThingShow
extends RefCounted
## What a thing used in a fight does: the light that flies out of the hand to somebody and works when it touches him, the powder that is thrown, the Flee Ball, the Analysis Ball.
## The scripts 8 (used) and 9 (thrown) of person 1 in the game (plan 20 of data/scripts/people/1.json), and the small scripts of the figures they make.
## Attacks and figures: battle/used_things.json of tools/export_used_things.py; the figures fly among the missiles (missiles.gd) and strike by the same rule as a blow.
## Without that file nothing is seen and the effect comes after the time the helper of a command needs. Everything is counted in rounds of 1/60 s.

const LIGHT := 4099                # figures: the light that flies to somebody, and flashes when it is there
const GLARE := 14099               # the light of the Flee Ball that fills the picture: 4099 in its second dress, one large ring
const POWDER := 4020  # a cloud; thrown it is a bag before that
const BALL := 4014  # the Flee Ball in the hand

# number of a thing -> the movement of HEALS that shows it, 0 = no such light
const LIGHTS := {823: 1, 824: 1, 827: 1, 828: 1, 849: 1, 854: 1, 825: 2, 826: 2, 829: 2, 830: 2, 865: 2, 832: 4, 833: 4, 834: 4, 835: 4, 836: 4, 837: 4, 838: 4, 839: 4,
	840: 4, 841: 4, 842: 4, 852: 0, 853: 0, 867: 0}
# number of a powder -> its colour, red green blue, 1 = as the figure is painted
const POWDERS := {856: Vector3(0.4, 0.9, 0.45), 857: Vector3(0.9, 0.85, 0.5), 858: Vector3(0.05, 0.05, 0.1), 859: Vector3(1.1, 0.7, 0.3), 860: Vector3(0.6, 0.9, 1.2),
	861: Vector3(0.75, 0.2, 0.25), 862: Vector3(0.7, 0.15, 0.9), 863: Vector3(0.25, 0.1, 0.9), 864: Vector3(0.8, 0.8, 1.05)}
const FLEE_BALL := 866
const ANALYSIS := 867
const NECTAR := 868  # brings back somebody defeated

const HAND := "HandBox_L"          # part of the body things are used with
const GOAL := "MoveBox"            # and where a light goes to
const PAUSE := 2                   # rounds of a picture of the original: a pause in a script lasts one
const STEEP := 1.48353             # radians: a light leaves the hand almost straight up, turned the way the one looks it is for
const RISES := 10                  # rounds until it turns to him and can touch
const TURNS := 0.10472             # radians a round it turns at most, the short way round
const FAST := 15.0  # units a round when it sets out
const FASTER := 0.02               # and so much more each round
const FASTEST := 20.0
const FADES := 30                  # rounds in which a light goes whose goal is gone
const BEFORE := Vector3(-19.732, -117.563, 83.371)      # where a thrown thing begins, in his own axes: to the side, y down, ahead
const THROWN_SOUND := [175, 90]    # noise of the set for all, and how loud
const DAZZLES := Vector3(2, 2, 2)  # colour of the Flee Ball
const LOOKS := 8                   # rounds after the Flee Ball is out: only if they flee now, a light grows in his hand
const GROWS_AT := 14               # begins to grow
const GROWS := 40                  # rounds until it is so large and so near
const LARGE := 1.5
const NEARER := 2.5                # units a round it comes towards the camera
const NEAREST := 400.0             # units before the camera; there it stays

## The light that flies from a used thing to whom it is for.
class Light:
	var m: PortMissiles.Missile  # its figure
	var on: PortFighter  # whom it is for
	var age := 0  # rounds
	var way := Quaternion.IDENTITY  # how it is turned, as the game counts: y down, ahead is z
	var speed := FAST
	var met := false               # it has touched him
	var fades := -1                # rounds until it is gone, -1 = it does not fade

var by: PortFighter  # who uses it
var on: PortFighter  # whom it is for; null = nobody was asked for
var number := 0  # of the thing
var thing := {}                    # its entry in battle/things.json
var thrown := false
var lights: Array[Light] = []  # on their way
var worked := 0                    # on how many it has worked, for checks
var card_for: PortFighter          # the Analysis Ball is done: what is known about this one is to be shown
var _attack := {}  # what its figure strikes with
var _age := 0  # rounds since it was used
var _todo: Array = []              # [round, whom] a light is still to be made for
var _plain: Array = []             # [round, whom] the effect comes to without a figure
var _glare: PortMissiles.Missile   # the light of the Flee Ball
var _from := Vector3.ZERO          # where that began, as the game counts
static var _attacks := {}          # number of a thing -> attack; read once


## The script begins: the thing is used up from now on, whatever happens to him.
static func open(fight: PortFight, who: PortFighter, whom: PortFighter, n: int, is_thrown: bool) -> PortThingShow:
	if not _attacks:
		var path := PortKnown.tried(fight.missiles._folder.path_join("battle/used_things.json"))
		_attacks = PortKnown.json(path)["attacks"] if FileAccess.file_exists(path) else {none = {}}
	var s := PortThingShow.new()
	s.by = who
	s.on = whom
	s.number = n
	s.thing = fight.data.thing(n)
	s.thrown = is_thrown
	s._attack = _attacks.get(str(n), {}).duplicate()
	if s._attack and whom == who and int(s._attack["target"]) != 1:                 # used on himself it strikes nobody else (MissileBody_SetItem)
		s._attack["target"] = 0
	s._begin(fight)
	return s


## Who gets it: 2 and 3 the one asked for, 4 all of his side, 5 all of the other; only those who still stand (Cmdd2_FighterList).
func meant(fight: PortFight) -> Array[PortFighter]:
	var out: Array[PortFighter] = []
	for f in fight.fighters:
		var a := f.actor as PortFighter
		if not a.shown or a.defeated:
			continue
		match PortFightThing.whom(thing):
			PortFightThing.FRIENDS:
				if a.side == by.side:
					out.append(a)
			PortFightThing.FOES:
				if a.side != by.side:
					out.append(a)
			_:
				if a == on:
					out.append(a)
	return out


## The part of the script for this thing. The two things without a name (831, 855) have none: they are used up and nothing happens.
func _begin(fight: PortFight) -> void:
	if number == NECTAR:                                 # no figure: the one brought back shows it himself
		for f in fight.fighters:
			if f.actor == on:
				fight.bring_back(f)
				worked += 1
	elif number == FLEE_BALL:
		_flee(fight)
	elif POWDERS.has(number):
		if not _powder(fight) and on:
			_plain.append([PortOrders.HELPER, on])
	elif LIGHTS.has(number):
		var all := meant(fight)
		for i in all.size():                             # one after the other, a picture apart
			_todo.append([i * PAUSE, all[i]])


## One round, before the figures move. true = nothing of it is left.
func step(fight: PortFight) -> bool:
	while _todo and _todo[0][0] <= _age:
		var who: PortFighter = _todo.pop_front()[1]
		if not _light(fight, who):
			_plain.append([_age + PortOrders.HELPER, who])
	for p: Array in _plain.duplicate():
		if p[0] <= _age:
			_plain.erase(p)
			_works_plainly(p[1])
	for l: Light in lights.duplicate():
		_go_on(fight, l)
	if number == FLEE_BALL:
		_dazzle(fight)
	_age += 1
	return not _todo and not _plain and not lights and not card_for and (number != FLEE_BALL or _age > GROWS_AT and not _glare)


## The effect without a figure, when the data has none.
func _works_plainly(who: PortFighter) -> void:
	if who.defeated or not who.shown:
		return
	worked += 1
	if number == ANALYSIS:
		card_for = who
	else:
		who.effects.start([PortEffects.THING << 12 | int(thing.effect) & 0xfff, int(thing.whole), float(thing.value)], by)
		who.effects.say_felt(by)


## A light in his hand, for this one. false = its figure is not in the data.
func _light(fight: PortFight, who: PortFighter) -> bool:
	if not _attack:
		return false
	var m := fight.missiles.put(by, LIGHT, 1, who, Vector3.ZERO, 1, 0, _attack)
	if not m:
		return false
	m.at = fight.missiles._node_of(by, HAND)
	m.way = {}                                           # it is led from here, not by the pattern of its script, which knows no up and down
	m.lasts = true
	var l := Light.new()
	l.m = m
	l.on = who
	l.way = _turned(who.heading, STEEP)
	lights.append(l)
	return true


## Turned to this heading and so far upwards, radians.
static func _turned(heading: float, up: float) -> Quaternion:
	return Quaternion(Vector3.UP, heading) * Quaternion(Vector3.RIGHT, up)


## A light rises, turns to its goal and touches him; there it flashes at his feet and goes with him. If he falls before, it fades where it is and does nothing.
func _go_on(fight: PortFight, l: Light) -> void:
	var m := l.m
	l.age += 1
	if l.met:
		m.at = l.on.at
		m.heading = l.on.heading
		if not m in fight.missiles.all:
			lights.erase(l)
			if number == ANALYSIS and not l.on.defeated and l.on.shown:
				card_for = l.on
		return
	if l.fades >= 0:
		l.fades -= 1
		if m.mark:
			m.mark.clear = maxf(float(l.fades) / FADES, 0)
		if l.fades <= 0:
			fight.missiles._remove(m)
			lights.erase(l)
		return
	if m.landed > 0:
		l.met = true
		worked += 1
		_flash(fight, l)
		return
	if l.age > RISES and (l.on.defeated or not l.on.shown):
		l.fades = FADES
		m.solid = false
		return
	if l.age > RISES:
		m.solid = true
		var to := fight.missiles._node_of(l.on, GOAL) - m.at
		var goal := _turned(atan2(to.x, to.z), atan2(-to.y, Vector2(to.x, to.z).length()))
		var off := l.way.angle_to(goal)
		l.way = l.way.slerp(goal, minf(TURNS / off, 1)) if off > 0.001 else goal
	var ahead := l.way * Vector3.BACK                    # BACK is z = 1
	m.at += ahead * l.speed
	m.heading = atan2(ahead.x, ahead.z)
	l.speed = minf(l.speed + FASTER, FASTEST)
	if m.mark:
		m.mark.lean.x = asin(clampf(-ahead.y, -1, 1))


## It is there: its second movement, and round him the light of a healing.
func _flash(fight: PortFight, l: Light) -> void:
	var m := l.m
	m.lasts = false
	m.state = PortMissiles.ENDS
	fight.missiles._play(m, 2)
	m.at = l.on.at
	m.heading = l.on.heading
	if m.mark:
		m.mark.lean = Vector3.ZERO
	PortLightSize.fit(m, l.on, fight.missiles)
	if LIGHTS[number]:
		PortLightSize.heals(m, l.on, LIGHTS[number], fight.missiles)


## Powder: thrown, a bag flies straight ahead until it meets somebody or the ground; on himself the cloud is at once in his hand. false = no figure.
func _powder(fight: PortFight) -> bool:
	if not _attack:
		return false
	var m := fight.missiles.put(by, POWDER, 1 if thrown else 0, by, Vector3.ZERO, 3, 0 if thrown else 1, _attack)
	if not m:
		return false
	m.target = on
	m.solid = true
	if thrown:
		m.stays_with = by
		m.stays_off = BEFORE
		m.at = fight.missiles._stay_place(m)
		m.stays_with = null
		fight.signs.heard.append([THROWN_SOUND[0], m.at, float(THROWN_SOUND[1])])
	else:
		m.at = fight.missiles._node_of(by, HAND)
		fight.missiles._face(m, fight.missiles._turn_of(by, [HAND, [0, 0, 0]]))      # and lies as the hand does, once (command 2d, kind 9)
	if m.mark:
		m.mark.tone = POWDERS[number]
	worked += 1
	return true


## The Flee Ball: whether they get away is thrown at once; a ball lights up in his hand.
func _flee(fight: PortFight) -> void:
	if PortHarm.dice(100) < PortFightThing.chance_to_flee(fight, by):
		if fight.end.flee(fight, by.side):
			worked += 1
	var m := fight.missiles.put(by, BALL, 0, by, Vector3.ZERO, 2, PortFighter.NONE, {})
	if m:
		m.stays_with = by
		m.stays_part = HAND
		m.turns = [HAND, [0, 0, 0], 1]                   # turned as the hand in every round
		fight.missiles._face(m, fight.missiles._turn_of(by, m.turns))
		if m.mark:
			m.mark.tone = DAZZLES


## If they flee, a light grows out of the ball and comes towards the camera without moving in the picture; then it stands before the camera until all is over.
func _dazzle(fight: PortFight) -> void:
	if _age < GROWS_AT or not worked:
		return
	var camera := fight.get_viewport().get_camera_3d() if fight.is_inside_tree() else null
	if _age == GROWS_AT:
		_glare = fight.missiles.put(by, GLARE, 0, by, Vector3.ZERO, 1, PortFighter.NONE, {})
		if _glare:
			_glare.lasts = true
			_glare.at = fight.missiles._node_of(by, HAND)
			_from = _glare.at
			if _glare.mark:                                  # the script begins no movement for it: its ring is as wide as it was built, and turned as the hand is
				_glare.mark.bare = true
				var hand := by.moves.numbered(HAND)
				if hand >= 0 and hand < by._is.size():
					_glare.mark.tilt = by._is[hand].basis.orthonormalized()
	if not _glare:
		return
	var since := _age - GROWS_AT
	var u := clampf(float(since) / GROWS, 0, 1)
	var wide := 1.0
	if camera:                                           # the original's picture is 4 to 3 and full of light in the end; ours may be wider
		var picture := camera.get_viewport().get_visible_rect().size
		wide = maxf(picture.x * 3 / maxf(picture.y * 4, 1), 1)
	if _glare.mark:
		_glare.mark.large = Vector3.ONE * maxf(LARGE * wide * smoothstep(0, 1, u), 0.001)
	if not camera:
		return
	var eye := Vector3(camera.global_position.x, -camera.global_position.y, -camera.global_position.z) * 100
	var ahead := -camera.global_basis.z
	ahead = Vector3(ahead.x, -ahead.y, -ahead.z)
	if since >= GROWS:
		_glare.at = eye + ahead * NEAREST
		return
	var ray := _from - eye                               # it keeps its place in the picture: only how deep it lies changes
	var deep := ray.dot(ahead)
	if deep > NEAREST:
		_glare.at = eye + ray * (maxf(deep - NEARER * since, NEAREST) / deep)
