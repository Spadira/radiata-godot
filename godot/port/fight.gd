class_name PortFight
extends Node3D
## A fight: who takes part, where they stand, and its camera (docs/battle-plan.md).
## Fighter_Init, Fight_MakeFighters, Figure_ChooseFiles, Figure_PlaceAt and BattleCamera_Update of the game.

const NO_SCRIPT := 0xfffe  # order: he does nothing by himself
const JACKS_PLACES := 150          # the party stands at the places from here on
const MOST := 25  # fighters at once
const AWAY := 1307.67  # cm from the eye to the target
const ABOVE := 600.0               # over the room's zero, not over the target
const VIEW := 36.2                 # degrees across, 4:3
const AT_HEAD_OF := {PortFightScene.STAR: 200.0}      # but in these scenes
const AT_HEAD := 100.0             # the target is this far above the feet of the one who is led
const EDGE := 10                   # number of the piece of floor whose border stops the eye
const BY_HAND := [0.00872664619, 0.0349065848, 0.00174532924]      # push, limit, loss in each 60th

const STICK_TURNS := 0.0349        # radians in a round
const STICK_TILTS := 0.02  # radians in a round
const LOWEST := 0.12  # radians, how flat one can look with the stick
const HIGHEST := 1.15  # and how steeply

## Who leaves a flag behind by having been in a fight: script 1 of the file with his own effects runs when he is loaded (FigureEffects_Load 203a5230, FigureEffects_Update 203a5140) and
## sets it. The Tsuchinoko is the only one of all people and creatures; Yack asks for it before he comes along.
const MET := {1005: 0x1f1}

## One who takes part in a fight: who he is, on which side, with which values, and the actor that moves him.
class Fighter:
	var id := 0  # person, or creature from 1000 on
	var copy := 0  # which of several of the same
	var bare := false  # a copy without effects of his own (is_bare)
	var side := 0                  # 0 the party, 15 nobody's
	var leads := false  # he leads his side
	var joined := false            # a scene script has brought him in the middle of the fight: he leaves no things, and what he wears does not make the reward larger
	var variant := 0  # which of his records
	var bits := 0                  # of the order
	var place := 0  # number in the room
	var brain := 0                 # number of the battle script
	var model := 1  # which figure
	var moves := 0                 # number of the set of movements, 0 = has none for fights
	var values: PortFightValues  # HP, strength and so on
	var actor: PortActor  # a PortFighter
	var arms: PortWeapons  # what he holds, null = nothing

static var running: PortFight        # the one begun last, so that pages can show what works in it for a time; may be freed already

var data: PortFightData  # records of the disc
var sway := PortSway.new()  # the led one works to get free
const NO_SHAKING := 0x1000        # forbidden: to work himself free of ice, ropes and whoever holds him
var held_by: PortShot              # a scene script has the camera (command 51 kind 0); null = it is the fight's own
var _stick_was := Vector2.ZERO      # stick and cross in the last round, to see how hard they are worked
var _cross_was := false  # was it held?
var fighters: Array[Fighter] = []  # all, also those who are gone
var led: Fighter  # whom the player leads
var stick := Vector2.ZERO          # x to the right, y up
var strike := false                # circle was pressed
var cross := false                 # is held
var square := false                # is held
var blast: PortBlast               # a volty attack: all others stand still
var film_for := Callable()         # makes the film of a PortBlast (the field sets it); without it only the movement is played
var thing: PortFightThing         # one the player's fighter is using
var things_used: Array[PortThingShow] = []      # what things that were used are still doing
const ONLY_LOADED := 21             # bit of the third word of command 17: his files come, he does not stand in the fight
var card: PortEnemyCard           # what the Analysis Ball tells: the fight stands while it is up
var missiles: PortMissiles         # what attacks have sent off
var kept: PortKept                 # figures somebody has beside him until he sends them: the swords of Nyx
var shown: PortShown               # and what they only show
var links := PortLinks.new()  # that run
var lasting: PortLasting           # what fighters start on themselves
var _by_link := {}                 # PortFighter -> did a link lead him in the last round
var joins: PortJoins               # who is called, or gets off his mount, in the middle of the fight
var signs: PortSigns               # ailments, healing, full gauge, and what is seen of links
var lines: PortLinkLines           # between those in a link, on the ground
var hold := false                  # R1 was pressed
var still := 0.0                   # rounds in which the world stands still, because a blow has landed
var rails: PortRails               # the camera runs on these as while walking; null = it stands behind the one who is led
var at_head := AT_HEAD             # some fights look higher
var angle := 0.0  # of the camera around the target, radians
var eye := Vector3.ZERO  # cm, heights downwards
var target := Vector3.ZERO  # the same
var lower := 0.0                   # how much a nearer eye comes down as well, 1 = as much as it comes nearer
var turning := 0                   # the player turns the camera: -1, 1
var tilt := 0.0                    # the player looks more from above or below, radians; 0 = as the original
var _speed := 0.0  # radians a round
var _goal := INF  # angle it turns to by itself, INF = none
var _aims := false                 # it is still pushed towards the goal; false = it only brakes
var _between := false              # L2 and R2 push in every second round only, once in a picture of the original
var _by: Array = BY_HAND  # push, limit, loss for that
var camera := PortFightCamera.new()  # turns towards the target by itself
var played: PortPlayed             # what the playtest adds, null = a fight as the original has it
var end := PortFightEnd.new()      # when it is over
const SPARE := [150, 169]          # places for those who come back
const BACK_WITH := 0.2             # of the most HP
const NO_SURPRISE := 115           # effect: percent that a surprise attack is none
const LIKES := 10                  # so much better he likes the leader for it

var hears_last := Callable()       # plays the noises a movement still makes when a hit breaks it off; none = nothing is heard (fight_show.gd)
var decided := Callable()          # says at the end of a round whether the fight is over; none = nobody asks
var wants_blast: Fighter            # who has asked for a volty attack that has not begun yet
var _departures := {}  # Fighters_Remove counts removals per side for battle scripts.
var everybody: Array[PortFighter] = []      # what the brains look through
var scripted := {}                 # fighter -> true: the scene script beside the fight moves him (fight_scene.gd)
var surprise := false              # they were caught from behind; set before begin(), and false behind it when somebody's ability calls it off
var refused := false               # a closed button was pressed in this round, and that is heard
var forbidden := 0                 # what the player may not do now, bits as in fighter.gd
static var recorded_rate := false  # true = the pace of our recordings of the original, which ran 60 pictures a second; checks against them set it
var _ground: PortGround  # of the room
var _sets := {}  # person -> sets of movements and whom they are for
var _bodies := {}                  # creature -> the shape of its body in rooms (feet.json), here only for what the camera runs into
var _shapes := {}                  # person -> figure -> balls and boxes that strike and are struck
var _build := {}                   # person -> figure -> [class of weight, how far he turns in a round]
var _radius := {}                  # person -> figure -> how wide in fights
var _scripts := {}                 # person -> number -> name of the battle script
var _percents := {}                # person -> what the scripts roll against
var _folder := ""  # of the converted data
var _mods: Mods                    # may replace figures and pictures
var puts_off := false              # set before begin(): the old picture still covers all (fight_zoom.gd), so bodies are put in one piece a round, put_in()
var later: Array = []              # those pieces: [figure it needs or "", what to do]
var _state: PortState  # of the game, null in checks


## Reads the tables all fights share.
func _init(folder: String) -> void:
	data = PortFightData.new(folder)
	_sets = data._read("sets.json")
	_radius = data._read("radius.json")
	_shapes = data._read("shapes.json")
	_bodies = data._read("feet.json")
	_build = data._read("build.json")
	_scripts = data._read("scripts.json")
	_percents = data._read("percents.json")
	_folder = folder


## order: [{who, copy, words}] of the commands 17, worn = what they wear if not the usual; party: who comes along, the one who leads first; clothes: person -> outfit.
func begin(folder: String, mods: Mods, ground: PortGround, order: Array, party: Array, leads: int, clothes: Dictionary, show_figures := true, state: PortState = null) -> void:
	_ground = ground
	_mods = mods
	missiles = PortMissiles.open(folder, mods, self, show_figures)
	links.flying = func(side: int) -> int: return missiles.all.filter(func(m: PortMissiles.Missile) -> bool: return m.owner.side == side and m.state == PortMissiles.FLIES).size()
	links.outside = _takes_no_part
	add_child(missiles)
	kept = PortKept.open(folder, missiles)
	missiles.add_child(kept)
	shown = PortShown.open(folder, mods, missiles, show_figures)
	add_child(shown)
	lines = PortLinkLines.open(folder, mods, links, show_figures)
	add_child(lines)
	signs = PortSigns.open(folder, mods, self, show_figures)
	add_child(signs)
	_state = state
	running = self
	PortEffects.read(folder)
	lasting = PortLasting.new(folder, self)
	joins = PortJoins.new(self, folder, mods, show_figures)
	var named := order.map(func(o: Dictionary) -> int: return o.who)
	var all: Array = []
	for i in party.size():
		if not party[i] in named:
			all.append({who = party[i], copy = 0, words = [JACKS_PLACES + i, 20, 0]})
	all.append_array(order)
	for o: Dictionary in all.slice(0, MOST):
		if int(o.words[2]) >> ONLY_LOADED & 1:           # he is ordered for his files alone (Fight_SetUpEnemies)
			continue
		var f := Fighter.new()
		var w: Array = o.words
		var bits := int(w[2])
		f.id = o.who
		f.copy = o.copy
		f.place = int(w[0]) & 0xffff
		f.brain = int(w[0]) >> 16 & 0xffff
		f.side = bits & 15
		f.leads = bits >> 4 & 15 != 0 or f.side == 15
		f.variant = bits >> 16 & 31
		f.bits = bits
		var record := data.record(f.id, f.variant)
		var worn: Array = record.get("worn", []).map(func(x: Array) -> int: return int(x[0])).filter(func(n: int) -> bool: return n > 0)
		if o.has("worn"):
			worn = o.worn
		elif state and not f.variant and state.worn.has(f.id):
			worn = state.worn_by(f.id)
		var own := PortRecords.of(state, folder, f.id) if state else {}
		if own:
			if f.side not in [0, 15] and f.copy == 0:    # also one of the party in a lesson; not when only a copy of him stands there (Gob, 202.2.2.300)
				PortCompanion.gives_back(state, folder, f.id)
			PortBonus.renew(state, folder, f.id, not is_bare(f.id, f.copy, all, state))
		if bits >> 26 & 1:                               # without consequences
			own = own.duplicate()
		f.values = PortFightValues.of(data, f.id, f.variant, worn, own)
		f.values.forge(PortForge.adds(state, f.id) if f.side == 0 and f.copy == 0 else 0)
		if bits >> 26 & 3:
			f.values.record["hp"] = f.values.most_hp()
		f.values.record["hp"] = maxi(int(f.values.record["hp"]), 1)
		f.bare = is_bare(f.id, f.copy, all, state)
		f.model = model_of(folder, f.id, int(w[1]) >> 16 & 255, clothes.get(f.id, 0))
		f.moves = set_of(f.id, f.model, _sort(f.values.weapon), bits >> 12 & 15, bits >> 22 & 1)
		if _make(f, folder, mods, show_figures):
			fighters.append(f)
			_met(f)
			if puts_off:
				later.append(["", _arm.bind(f, folder, mods, worn)])
			else:
				_arm(f, folder, mods, worn)
	for side in 4:                                       # a side without a leader gets its first
		var there := fighters.filter(func(f: Fighter) -> bool: return f.side == side)
		if there and not there.any(func(f: Fighter) -> bool: return f.leads):
			var first: Array = there.filter(func(f: Fighter) -> bool: return side == 0 and f.id == (state.marked if state else 0))      # of Jack's side the one with the mark
			(first[0] if first else there[0]).leads = true
	for f in fighters:
		if f.id == leads and f.copy == 0:
			led = f
	if not led and fighters:
		led = fighters[0]
	missiles.calls_ready()
	PortFighter.clock = 0
	PortBrain.begin_fight()
	for f in fighters:
		everybody.append(f.actor)
	PortOrders.read(_folder)
	links.state = state
	links.data = _folder
	for f in fighters:
		(f.actor as PortFighter).links = links
		(f.actor as PortFighter).leads = f.leads
		(f.actor as PortFighter).by_hand = f == led
		(f.actor as PortFighter).head = f == led
		(f.actor as PortFighter).around = everybody
	PortVolty.share(everybody)
	for f in fighters:
		var a := f.actor as PortFighter
		a.orders = PortOrders.new()
		a.orders.missiles = missiles
		a.orders.me = a
		a.orders.is_of(f.id)
		if _state and f.side == 0:                       # what Jack has learned his companions know as well
			a.orders.learned = func(n: int) -> bool: return _state.flags[PortFightMenu.LEARNED + n] != 0
		if f == led:
			_begin_effects(f)
			continue
		a.pace = 1.0
		var name: String = _scripts.get(str(f.id), {}).get(str(maxi(f.brain, 1)), "")
		if name and f.brain != NO_SCRIPT:
			a.brain = PortBrain.open(_folder.path_join("battle/scripts/%s.bin" % name), a, everybody, ground, _percents.get(str(f.id), []))
		_begin_effects(f)
	for f in fighters:
		if (f.actor as PortFighter).brain:
			(f.actor as PortFighter).brain.prepare()
	if surprise:
		_surprise()
	if led:
		angle = fposmod(led.actor.heading + PI, TAU)
	look()


## A surprise attack: everybody on Jack's side begins confused, in place of any other ailment, and all but the leader look anywhere (Fighter_BodyStart, Figure_FirstPicture). Whom confusion cannot
## take is spared both. Effect 115 calls it off with its percents, added up over the whole side (Fight_SetUpParty).
func _surprise() -> void:
	var ours := fighters.filter(func(f: Fighter) -> bool: return f.side == 0)
	var off := 0.0
	for f: Fighter in ours:
		off += (f.actor as PortFighter).effects.much(NO_SURPRISE)
	if PortHarm.dice(100) < int(off):
		surprise = false
		return
	for f: Fighter in ours:
		var a := f.actor as PortFighter
		if not a.effects.possible(PortEffects.CONFUSED):
			continue
		if f != led:
			a.heading = TAU * PortHarm.luck.call()
			a.wish_heading = a.heading
			a.note(true)
		a.effects.cure()
		a.effects._take(PortEffects.CONFUSED, PortEffects.LENGTH[PortEffects.CONFUSED])


## Has this one neither the effects of what he wears nor his ability? They are given out to the person himself, number 0 or a member of the party; copies of him share
## them, but a copy that comes without him has none (Fighter_Setup, Fighter_HasEffect). order: all who come, {who, copy} each.
static func is_bare(who: int, copy: int, order: Array, state: PortState) -> bool:
	return who < PortRecords.PEOPLE and copy != 0 and not order.any(func(o: Dictionary) -> bool: return o.who == who and o.copy == 0) and not (state and (who == state.leads or state.party.any(func(p: Array) -> bool: return p[0] == who)))


## Whoever stands for this person of this game while its fight runs: him himself, no copy (Fighters_FindPerson). null = no fight, or he is not in it.
static func stands_for(state: PortState, who: int) -> Fighter:
	if not is_instance_valid(running) or running.is_queued_for_deletion() or running._state != state:
		return null
	for f in running.fighters:
		if f.id == who and f.copy == 0:
			return f
	return null


## Who cannot be hurt, whose blows never miss; without consequences nobody brings an ailment along; else only Jack's side does.
func _begin_effects(f: Fighter) -> void:
	var a := f.actor as PortFighter
	a.unhurt = f.bits >> 23 & 1 == 1
	a.sure = f.bits >> 25 & 1 == 1
	a.notes = PortFightNotes.new() if f == led else null
	a.volty.begin(f.values.record, f.bits >> 26 & 1 == 1, not f.values.creature)
	a.effects.begin(a, f.bits >> 8 & 15, int(f.values.record.get("ailment", 0)) if f.side == 0 and not f.bits >> 26 & 1 else 0, f.bare)
	lasting.begin(f)


## Sort of a weapon, 0 = none.
func _sort(weapon: Dictionary) -> int:
	return int(weapon["weapon"]["sort"]) if weapon else 0


## Folder of his figure, "" = there is none.
static func file_of(folder: String, who: int, model: int) -> String:
	return PortPeople.figure_of(folder, who, model)


## The order says which, or the outfit does: in fights everybody has one more than outside. Without such a figure the one before.
static func model_of(folder: String, who: int, wanted: int, clothes: int) -> int:
	if wanted:
		return wanted
	var m := maxi(clothes, 1) + 1
	return m if file_of(folder, who, m) else m - 1


## Two figures share one set. Jack's sets are numbered by the kind of weapon; those of all others say for whom they are.
func set_of(who: int, model: int, weapon: int, more := 0, second := 0) -> int:
	return set_in(_sets, who, model, weapon, more, second)


## Which set of movements somebody has for his figure and the sort of his weapon; 0 = none of its own. more, second: from the words of the fight, for other sets of the same person.
static func set_in(sets: Dictionary, who: int, model: int, weapon: int, more := 0, second := 0) -> int:
	var pair := model if model & 1 else model - 1
	var all: Dictionary = sets.get(str(who), {})
	if who == 1:
		return 5 if pair == 3 else weapon if all.has(str(weapon)) else 0
	var found := [0, 0, 0]
	for j in 3:
		for n: String in all:
			var key: Array = all[n]
			if int(key[0]) == j + more * 10 and int(key[1]) in [model, pair]:
				if int(key[2]) == weapon:
					found[j] = int(n)
					break
				if int(key[2]) == 0:
					found[j] = int(n)
	if not found[1]:
		found[1] = found[2]
	if not found[0] or second and found[1]:
		return found[1]
	return found[0]


## Makes the fighter at his place, with figure and movements. false = he has no figure.
func _make(f: Fighter, folder: String, mods: Mods, show_figures: bool) -> bool:
	var file := _own_file(f, folder)
	if not file:
		return false
	var a := PortFighter.new()
	a.departures = _departures
	a.by_table = false
	_fit(f, a, folder, file)
	a.values = f.values
	var build: Array = _build.get(str(f.id), {}).get(str(f.model), [5, 0.1309])
	a.push.of_class(int(build[0]))
	a.only_falls = int(build[0]) == 0
	a.walls_hold = f.id != PortBrain.CEPHEID             # his own script for fights takes that bit of his body away; the only one that does
	a.turns_by = build[1]
	a.wide = radius(f.id, f.model)
	a.id = f.id
	a.copy = f.copy
	a.side = f.side
	if _state:
		# Stats_Init chooses once, before any inventory changes during battle.
		PortTheft.thing_of(a, _state, folder)
	a.model = f.model
	a.stands_at = f.place
	var spot := spot_of(f.place)
	a.enter(_ground, spot[0], spot[1])
	if spot[0].y > a.at.y + PortGround.START:            # one that waits below the floor stays there
		a.on_ground = false
		a.at = spot[0]
	elif PortFlight.flies(_sets, f.id, f.model, _sort(f.values.weapon), f.bits >> 12 & 15, f.bits >> 22 & 1):
		a.flight = PortFlight.new()
		a.flight.start(a)
	_show(a, folder, file, mods, show_figures)
	f.actor = a
	a.breaks_off = _last_picture
	return true


## A hit breaks off the movement he is in. In the original movements go on before anybody strikes, so the new one is taken up in the next picture only, and before that the old one goes on once more:
## what its script orders up to there is still done, an arrow that was due flies (Player_Advance: an order that does not wait, change = 2). Not taken over: figures that are only shown, since they would begin to fade at once.
func _last_picture(a: PortFighter) -> void:
	for f in fighters:
		if f.actor != a or not a.shown or not a.moves.now or not a.moves.has(a.moves.now):
			continue
		var time := a.moves.time
		a.moves.time = maxf(time, minf(time + a.moves.speed * (1.0 if recorded_rate else 2.0), a.moves.end()))
		if missiles:
			missiles.watch(f, true)
		if hears_last.is_valid():
			hears_last.call(f, true)
		a.moves.time = time


## Radius of the body of a person or creature in this model, in cm; 0 = he has none.
func radius(who: int, model: int) -> float:
	return _radius.get(str(who), {}).get(str(model), 0.0)


## His figure, or that in his first clothes if there is none for these; "" = he has none.
static func _own_file(f: Fighter, folder: String) -> String:
	var file := file_of(folder, f.id, f.model)
	return file if file else file_of(folder, f.id, 1)


## Blows and movements, by figure and weapon.
func _fit(f: Fighter, a: PortFighter, folder: String, file: String) -> void:
	a.blows = PortBlows.open(folder, "%d_3_%d" % [PortPeople.file_of(f.id), f.moves], data.attacks(f.id, f.model, f.values.weapon), _shapes.get(str(f.id), {}).get(str(f.model), []), f.values.weapon)
	a.blows.tree = PortShapeTree.of_person(folder, f.id, f.model, a.blows.shapes)
	PortSpell.set_up(a.spell, data, "%d_3_%d" % [PortPeople.file_of(f.id), f.moves])
	a.moves = PortMoves.open(folder, file)
	if f.moves:
		a.moves.add(folder, 0, "%d_3_%d" % [PortPeople.file_of(f.id), f.moves])


## Gives a fighter body, parts and face, and lets him stand.
func _show(a: PortFighter, folder: String, file: String, mods: Mods, show_figures: bool) -> void:
	if show_figures and puts_off:
		later.append([file, _embody.bind(a, folder, file, mods)])
		later.append(["", _dress.bind(a, folder, file, mods)])
	else:
		if show_figures:
			_embody(a, folder, file, mods)
		_dress(a, folder, file, mods)
	a.shown = true
	a.usual(1)
	a.note(true)


## His body.
func _embody(a: PortFighter, folder: String, file: String, mods: Mods) -> void:
	a.figure = Person.open(folder, file, mods)
	if a.figure:
		add_child(a.figure)


## What belongs to that body: pictures that run by themselves, particles, parts, the face.
func _dress(a: PortFighter, folder: String, file: String, mods: Mods) -> void:
	a.own = PortOwn.open(folder, file, a.figure)
	a.sparkle(folder, file, mods)
	a.parts = PortParts.open(folder, file, a.figure)
	a.face = PortFace.open(folder, file, a.moves, a.figure)
	if a.face:
		a.face.fights = true
	for f in fighters:
		if f.actor == a and a.look_now != PortLasting.FIRST_LOOK:
			lasting.look_again(f)


## What he holds, once he has a body.
func _arm(f: Fighter, folder: String, mods: Mods, worn: Array) -> void:
	if f.actor.figure:
		f.arms = PortWeapons.open(folder, mods, worn, f.actor.moves)
		add_child(f.arms)


## Puts in the next piece of what was put off, or all there still is. One whose figure is still being read is waited for only with `all`.
func put_in(all := false) -> void:
	while later and (all or not later[0][0] or not PortStock.reading(later[0][0], _mods)):
		(later.pop_front()[1] as Callable).call()
		if not all:
			return
	if puts_off and not later:
		missiles.store.step()
	if all:
		puts_off = false


## Somebody has other things on now: what he holds, and if weapon or clothes ask for it his figure and his movements too.
func refit(f: Fighter, folder: String, mods: Mods, clothes: int) -> void:
	var a := f.actor as PortFighter
	var shows := a.figure != null
	var model := model_of(folder, f.id, 0, clothes)
	var moves := set_of(f.id, model, _sort(f.values.weapon), f.bits >> 12 & 15, f.bits >> 22 & 1)
	if model != f.model or moves != f.moves:
		if a.defeated:
			a.stop()
		else:
			a.leave_all()                                # also a fall, when somebody else leads: the new figure begins standing
		f.model = model
		a.model = model
		f.moves = moves
		if a.figure:
			a.figure.queue_free()
			a.figure = null
		_fit(f, a, folder, _own_file(f, folder))
		_show(a, folder, _own_file(f, folder), mods, shows)
	else:
		a.blows = PortBlows.open(folder, "%d_3_%d" % [PortPeople.file_of(f.id), f.moves], data.attacks(f.id, f.model, f.values.weapon), _shapes.get(str(f.id), {}).get(str(f.model), []), f.values.weapon)
		a.blows.tree = PortShapeTree.of_person(folder, f.id, f.model, a.blows.shapes)
	if f.arms:
		f.arms.queue_free()
		f.arms = null
	if shows:
		f.arms = PortWeapons.open(folder, mods, f.values.worn, a.moves)
		add_child(f.arms)


## One who was defeated and is gone comes back; not the one who is led. He is a new fighter made from his entry in the order of the fight (Effect_Start 124): he stands at the place he began at
## (Figure_FirstPicture), or, when somebody is in the way there, at the nearest free one of the places kept for it, reckoned from there (Fighter_MindUpdate, Fighter_FindFreePlace).
func bring_back(f: Fighter) -> void:
	var a := f.actor as PortFighter
	if a.shown or not a.defeated or f == led or f.joined:      # who came in the middle is not in the order the fight began with, by which he would be made anew
		return
	a.was_linked = false                                 # a new fighter: what he did in a link before does not count (byte c8)
	var from := spot_of(f.place)
	a.enter(_ground, from[0], from[1])
	if not _free_at(f, a.at):
		var free := range(SPARE[0], SPARE[1] + 1).map(func(n: int) -> Array: return _ground.entry(n)).filter(func(s: Array) -> bool: return s and _free_at(f, s[0]))
		free.sort_custom(func(x: Array, y: Array) -> bool: return x[0].distance_squared_to(a.at) < y[0].distance_squared_to(a.at))
		if free:
			a.enter(_ground, free[0][0], free[0][1])
	a.come_back(int(f.values.most_hp() * BACK_WITH))
	if a.brain:                                          # his script begins anew
		a.brain = brain_for(f, f.brain)
		if played:
			played.begins_anew(f)
	if _state and not a.head and PortRewards.has_place(_state, f.id):
		PortRecords.like(_state, _folder, f.id, LIKES)


## Is there room for him at that place, so that he touches nobody? He himself still counts as defeated, but it is his new body that is tried (Target_HasRoomAt).
func _free_at(f: Fighter, at: Vector3) -> bool:
	return fighters.all(func(o: Fighter) -> bool: return o == f or not o.actor.shown or not bumps(o.actor) or Vector2(o.actor.at.x - at.x, o.actor.at.z - at.z).length() >= (o.actor as PortFighter).wide + (f.actor as PortFighter).wide)


## Does the room have place n? What asks how far away a place is must know (Script_ResolvePlace); who is put somewhere takes the middle instead (spot_of).
func has_spot(n: int) -> bool:
	return n == 0xffff or not _ground.entry(n).is_empty()


## Place ffff is the first there is; one the room does not have is its middle.
func spot_of(n: int) -> Array:
	var spot := []
	if n == 0xffff:
		for i: int in range(0x96, 0xf9) + range(1, 0x95):
			spot = _ground.entry(i)
			if spot:
				break
	elif n:
		spot = _ground.entry(n)
	return spot if spot else [Vector3.ZERO, 0.0]


## The buttons of the additions (another one to lead, healing, whom to heal) are not kept for later while the fight stands still.
## The pad is read all the same: how far the stick was and whether cross was down is told by the last round, not by the one before the halt (Pad_Read).
func _lose_presses() -> void:
	if played:
		played.lose()
	_stick_was = stick
	_cross_was = cross
	if led:
		(led.actor as PortFighter).note_stick(stick.length())


## Rounds the world stands still for a hit that says `rounds`, with the round of the blow itself. The original takes its two rounds of a picture off before it asks, so
## of an even number the last picture is no halt any more: 2 is none at all, 6 are four rounds (Module_Update, IsPaused).
static func halt_of(rounds: float) -> float:
	return rounds if recorded_rate else ceilf(rounds / 2) * 2 - 1


## Does the page of the Analysis Ball or the sign of a beginning link hold the fight? Then its time stands and nothing is decided (Fight_IsHeld, asked by Fight_Run). A volty attack does it too, field.gd asks for that.
func is_held() -> bool:
	return card != null or links.held > 0


## One round of 1/60 s.
func step() -> void:
	if puts_off:
		put_in(true)
	if blast:
		_lose_presses()
		_blast_goes_on()
		return
	if card:
		_lose_presses()                                  # also L2 or R2 that has just closed it
		if card.step():
			for f in fighters:
				f.actor._was = f.actor._is
			return
		card = null
	if still > 1:                                        # the first of them is the round of the blow
		still -= 1
		PortPad.stand(true)
		_lose_presses()                                  # what is pressed now is lost, as in the original
		strike = false
		hold = false
		for f in fighters:                               # the pictures in between stand too
			f.actor._was = f.actor._is
		signs.wait(false)
		return
	still = 0
	PortPad.stand(false)
	links.cross_held = cross
	links.tick(thing != null or wants_blast != null)
	if links.held > 0:                                   # the sign of a link: everything waits
		_lose_presses()
		strike = false
		hold = false
		for f in fighters:
			f.actor._was = f.actor._is
		signs.wait(true)
		return
	PortFighter.clock += 1
	if picture():
		sway.picture(1.0 if recorded_rate else 2.0)
	var worked := 0.0 if forbidden & NO_SHAKING else (stick - _stick_was).length() + int(cross and not _cross_was) + int(strike)      # PadBrain_ShakeAmount
	_stick_was = stick
	_cross_was = cross
	strike = strike and not (led and links.notes_wish(led.actor))      # in the Wide Link a press is a wish, the link makes the attacks
	var no := forbidden | (links.forbids(led.actor) if led else 0)      # the Wave Link holds him from his attack to the end of his leap
	var wanted := (PortRefusals.ATTACK if strike else 0) | (PortRefusals.HOLD if hold else 0)
	strike = strike and not no & 1
	if led:
		(led.actor as PortFighter).pressed = wanted
		(led.actor as PortFighter).forbidden = no
	if no & 8 and not cross:                             # with cross held it may still turn him (fighter.gd lead)
		stick = Vector2.ZERO
	if played:
		played.step()
	joins.step()
	var led_now := false                                 # the buttons have been read in this round
	for f in fighters.duplicate():                       # one is done completely before the next, as in the original; a movement may bring somebody more
		var a := f.actor as PortFighter
		a.spell.rest()
		if not a.shown:
			continue
		if scripted.has(f) and not a.hurt:
			_watch_gauge(a)
			a.live()
			_stands(f)
			continue
		var foes := fighters.filter(func(o: Fighter) -> bool: return o.side != f.side and o.actor.shown and not (o.actor as PortFighter).defeated and not (o.actor as PortFighter).grab and (o.actor as PortFighter).aimable()).map(func(o: Fighter) -> PortFighter: return o.actor)
		a.uses_thing = thing != null and thing.by == a and not thing.finished
		a.effects.tick()
		if f == led and a.effects.shake(worked):
			sway.work(worked)
		if links.carries(a, _others(f)):                             # he leaps to his place in a link
			if f == led:
				_lead_busy(a, foes)
				led_now = true
				hold = false
			_watch_gauge(a)
			_stands(f)
			continue
		if a.returning:
			a.return_on()
		elif a.brain and not a.defeated and not a.grab:      # who holds somebody is not led by his script meanwhile
			var by_link := links.leads_him(a)
			if by_link != _by_link.get(a, false):        # a link has let him go, or holds its leader: his script begins anew (ScriptBrain_BeginLead, ScriptBrain_OrderChanged)
				_by_link[a] = by_link
				if not by_link or a.link.leader() == a:
					a.brain.interrupt()
			if a.effects.holds():                        # the script of who is frozen, petrified or bound goes on; he only cannot do what it wants
				if not by_link and picture():
					a.brain.think(1.0 if recorded_rate else 2.0)
					a.refuses()
			elif not links.drive(a) and picture():
				a.brain.think(1.0 if recorded_rate else 2.0)
		elif a.brain and a.grab:                             # and begins it anew when he has let go (BattleScript_Update)
			a.brain.interrupt(true)
		if a.orders:
			a.orders.tick(fighters.map(func(o: Fighter) -> PortFighter: return o.actor))
		_watch_gauge(a)                                  # after his script, which may still ask in the picture in which the sign comes
		if thing and thing.by == a and a.hurt:           # hit meanwhile: it is lost
			thing = null
		a.walks_round = _to_walk_round(f)
		if a.hurt:
			a.suffer()
			if f == led:
				a.lead_hurt(square, cross)
				led_now = true
				strike = false
				a.pick(foes, hold)
				hold = false
		elif thing and thing.by == a and not thing.finished:
			thing.step(self)
			if f == led:
				_lead_busy(a, foes)
				led_now = true
			strike = false
			hold = false
		elif f == led and not end.runs(f) and not links.runs(a) and a.moves.has(PortActor.LEFT) and not (played and played.holds(a)):
			a.lead(stick, angle + PI, _others(f), strike, cross, square)
			led_now = true
			strike = false
			a.pick(foes, hold)
			hold = false
		elif a.enters():
			pass
		elif a.moves.has(PortFighter.STAND):                 # who cannot walk, as the arms of the octopus, turns and strikes all the same
			a.act(_others(f))
		else:
			a.live()
		_stands(f)
		a.done_at = PortFighter.clock
		lasting.watch(f)
		missiles.watch(f)
		kept.watch(f)
		shown.watch(f)
		if a.striking:
			var halt: float = a.strike_all(fighters.filter(func(o: Fighter) -> bool: return o.actor.shown).map(func(o: Fighter) -> PortFighter: return o.actor))
			if halt:                                     # the last hit of a round decides, not the longest halt (Fighter_TakeHit)
				still = halt_of(halt)
	if led and not led_now:
		(led.actor as PortFighter).lead_aside(square, cross)
	if led:
		var me := led.actor as PortFighter
		refused = refused or PortRefusals.of_round(me.pressed, cross, me.target != null, no)
	for f in fighters:
		if (f.actor as PortFighter).grab:
			continue
		if f.actor.shown:
			(f.actor as PortFighter).slide(_others(f))
			if (f.actor as PortFighter).flight:
				(f.actor as PortFighter).flight.hold(f.actor)
	for u: PortThingShow in things_used.duplicate():
		if u.step(self):
			things_used.erase(u)
		if u.card_for:
			card = PortEnemyCard.new(self, u.card_for)
			u.card_for = null
	for f in fighters:
		if (f.actor as PortFighter).grab:
			(f.actor as PortFighter).grab.step(worked)
	links.after_round()
	kept.step()
	missiles.step(1)                                     # a round is 1/60 s: one picture
	if missiles.still:
		still = halt_of(missiles.still)
	shown.step()
	missiles.store.step()
	lines.step()
	signs.step()
	if thing and thing.finished:
		thing = null
	_turn()
	look()
	for f in fighters:
		var a := f.actor as PortFighter
		if a.asks_blast:
			a.asks_blast = false
			if not wants_blast and (a.could_blast or _may_blast(f)):      # whoever asks behind another one, also the player, is not heard (Fight_AskForBlast)
				wants_blast = f
				a.waits_for_blast = true
			a.could_blast = false
	if not decided.is_valid() or not decided.call():      # the end is asked for first: in the round of the decision no volty attack begins any more (Fight_Run)
		_begin_blast()


## The buttons of the led one while he uses a thing or leaps to his place in a link: what they do whatever he is about. Square and cross ask for his volty attack if he could strike now, R1 holds
## his target or lets it go; a blow, a volty blow, a guard and a dodge are refused (PadBrain_Update, Fighter_Act, Fighter_Guard, Fighter_BeginDodge).
func _lead_busy(a: PortFighter, foes: Array) -> void:
	a.lead_hurt(square, cross)
	a.pick(foes, hold, true)


## All parts of one of them are where they belong in this round. Who is led and works to get free jerks right then, before he and those behind him in the list strike
## (PadBrain_UpdateShake, called by the brain, which comes before the body of the same fighter and all of the next).
func _stands(f: Fighter) -> void:
	f.actor.note()
	if f == led:
		sway.move(f.actor)


## Fight_Run: the volty attack somebody has asked for begins as soon as it is possible, in this round or a later one. Nobody else is heard until then,
## and no link is announced. As in the original the wish is never taken back, not even when he is defeated before.
func _begin_blast() -> void:
	if blast or not wants_blast:
		return
	var f := _who_wished()
	if not _may_blast(f):
		return
	wants_blast.actor.waits_for_blast = false
	wants_blast = null
	blast = PortBlast.open(_folder, f.actor, f.moves)
	blast.show_by(film_for.call(blast) if film_for.is_valid() else null)
	if thing and thing.by == f.actor and not blast.film:  # he has left the movement for it; behind a film he goes on with it
		thing = null


## The wish is kept by person and copy (Fighters_FindPerson): who has been called back or brought in anew is heard for the one he was.
func _who_wished() -> Fighter:
	for f in fighters:
		if f.id == wants_blast.id and f.copy == wants_blast.copy and not (f.actor as PortFighter).gone:
			return f
	return wants_blast


## Once a picture: the sign of a full gauge, and how long he has to wait since it came.
func _watch_gauge(a: PortFighter) -> void:
	if picture():
		a.volty.watch(a.shows_full(), 1.0 if recorded_rate else 2.0)


## The original shows a fight in 30 pictures a second, two rounds each. What it does once a picture and not by the time, the scripts of the
## computer's fighters above all, is done in the first of the two; the one who is led by hand is read every round.
static func picture() -> bool:
	return recorded_rate or int(PortFighter.clock) & 1 == 1


## Fight_CanBlast. Jack has to have learned the one for his kind of weapon. Who only leaps to his place in a link that has not begun its work may still.
func _may_blast(f: Fighter) -> bool:
	return PortBlast.possible(f.actor) and (f.id != 1 or not _state or _state.flags[PortVolty.LEARNED + _sort(f.values.weapon)] == 1)


## The film of a volty attack while it has the picture, else null.
func film() -> PortFilm:
	return blast.film if blast and blast.film and not blast.film.back else null


## A round of a volty attack: all others stand still.
func _blast_goes_on() -> void:
	strike = false
	hold = false
	still = 2
	if blast.film:                                       # the real ones stand still and are away
		if blast.step():
			blast = null
			still = 0
		for f in fighters:
			f.actor._was = f.actor._is
		return
	if blast.step():
		blast = null
		still = 0
	for f in fighters:
		if f.actor.shown:
			f.actor.note()


## The fight is decided and its end is seen: what is under way goes on, but harms nobody any more. Behind the last picture of a fight that was won missiles and helpers are taken away
## (Fight_Over, Fight_AfterScene).
func end_goes_on(was_won: bool) -> void:
	if was_won:
		missiles.clear()
	else:
		missiles.step(1)
	kept.step()
	for f in fighters:
		shown.let_go(f.actor as PortFighter)
	shown.step()
	lines.step()


## The fight is decided and one of them goes on with what he was doing: he falls to the ground and stays there, ends his blow, or stands (Fight_Over takes only brains and touch away).
func lives_on(f: Fighter) -> void:
	var a := f.actor as PortFighter
	if a.returning:
		a.return_on()
		a.live()
	elif a.hurt and not a.order:                         # no script has given him a movement since, as that of a game that is over does
		a.suffer()
	elif a.striking or a.dodging or end.fled.has(f):
		a.act(_others(f))
	else:
		a.live()
	a.slide(_others(f))                                  # a throw carries him on
	if a.flight:
		a.flight.hold(a)
	a.note()


## Does somebody still fly from the volty attack that has decided the fight?
func thrown_by_blast() -> bool:
	return fighters.any(func(f: Fighter) -> bool:
		var a := f.actor as PortFighter
		return a.shown and a.hurt == PortFighter.FALLS and a.notes != null and a.notes.was_blasted)


## The fight is over: what was only for it goes.
func close() -> void:
	missiles.harmless = true
	if played:
		played.close()
	links.close()
	for f in fighters:
		(f.actor as PortFighter).effects.end(not _state or f.id == _state.leads or _state.party.any(func(p: Array) -> bool: return p[0] == f.id))


## The fight goes, over or not (another game was begun or loaded): the fighters hold each other and their own brains and effects,
## and what holds each other in a ring is never freed.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		links.forget(true)
		for f in fighters:
			if f.actor:
				(f.actor as PortFighter).lets_all_go()
		PortBrain._list.clear()


## All of the other side are defeated, and gone.
func won() -> bool:
	var foes := fighters.filter(func(f: Fighter) -> bool: return not f.side in [0, 15])
	return foes.size() > 0 and foes.all(func(f: Fighter) -> bool: return (f.actor as PortFighter).defeated and not f.actor.shown)


## Who of the party fights here: its first four in its order, those of them who are on its side (StatusPage_Load). Somebody who only helps in a scene, or walks as the fifth, is not among them.
func of_party() -> Array:
	var ours := fighters.filter(func(f: Fighter) -> bool: return f.side == 0)
	if not _state:                                       # a test without a saved game
		return ours.slice(0, 4)
	var ids: Array = _state.party.map(func(p: Array) -> int: return p[0])
	if not 1 in ids:                                     # as field.gd puts him into the fight
		ids.push_front(1)
	var out: Array = []
	for id: int in ids.slice(0, 4):
		out.append_array(ours.filter(func(f: Fighter) -> bool: return f.id == id))
	return out


## The leader of the party, whomever the player leads: him the story and the enemies mean. null = he is not in this fight.
func head() -> Fighter:
	for f in fighters:
		if (f.actor as PortFighter).head:
			return f
	return null


## The one who is led is defeated, and gone.
func lost() -> bool:
	return led != null and (led.actor as PortFighter).gone


## Who stands in the way of one of them: [place, radius, who] each.
func _others(f: Fighter) -> Array:
	var all := []
	var me := f.actor as PortFighter
	if not bumps(me):                                   # nor who lets others through
		return all
	for o in fighters:
		var a := o.actor as PortFighter
		if o != f and a.shown and not (o.side == f.side and (a.link or me.link)) and bumps(a):      # BodyRule_MayBump: in a link the own side passes through
			all.append([a.at, a.wide, a])
	return all


## Whom one of them walks round on his way to somebody: [place, radius, who] each. Everybody that is still to be seen, also the fallen until they have faded, whoever lets others through,
## and partners in a link; not things (numbers from 2000 on) and not who holds somebody (Movement_SteerOthers). It is another list than that of the bodies he bumps into.
func _to_walk_round(f: Fighter) -> Array:
	return fighters.filter(func(o: Fighter) -> bool: return o != f and o.actor.shown and o.id & 0xffff < 2000 and not (o.actor as PortFighter).grab).map(
		func(o: Fighter) -> Array: return [o.actor.at, (o.actor as PortFighter).wide, o.actor])


## Bit 1 of a body: nobody bumps into the defeated any more, from the blow on (Defeated_Begin), nor into those who circle in the Square Link.
static func bumps(a: PortFighter) -> bool:
	return not a.defeated and not a.grab and not a.lets_through and not (a.link and a.link.deed is PortLinkDeeds.Square and a.link.deed.holds(a))


## Between the last two rounds, u from 0 to 1.
func show_between(u: float) -> void:
	if film():                                           # the field draws it when the camera of this picture stands
		return
	for f in fighters:
		f.actor.show_between(u)
		var a := f.actor as PortActor
		if a.figure:                                     # who has fallen fades away, who comes back fades in, whoever the camera runs into makes way
			a.dye(a.figure)
			if a.clear * a.seen < 0.01:
				a.figure.visible = false
		if f.arms:
			f.arms.show_with(f.actor, u)
	missiles.show_between(u)
	if is_inside_tree() and get_viewport().get_camera_3d():
		kept.show_between(u, get_viewport().get_camera_3d().global_basis)
		shown.show_between(u, get_viewport().get_camera_3d().global_basis)
		lines.show_between(u, get_viewport().get_camera_3d().global_basis)
		signs.show_between(u, get_viewport().get_camera_3d())


## Links leave out who did not come with the order of the fight, and who runs away (Fighters_KeepFromList, Fighters_KeepBrain).
func _takes_no_part(a: PortFighter) -> bool:
	return fighters.any(func(f: Fighter) -> bool: return f.actor == a and (f.joined or end and (end.runs(f) or end.fled.has(f))))


## Notes in the game that this one has been met in a fight, whoever wins it (MET).
func _met(f: Fighter) -> void:
	if _state and MET.has(f.id):
		_state.flags[MET[f.id]] = 1


## Somebody more, in the middle of the fight; the scene script says where he stands.
func enlist(folder: String, mods: Mods, o: Dictionary, show_figures: bool) -> Fighter:
	var f := Fighter.new()
	f.joined = true
	var bits := int(o.words[2])
	f.id = o.who
	f.copy = o.copy
	f.bits = bits
	f.side = bits & 15
	f.leads = bits >> 4 & 15 != 0
	f.variant = bits >> 16 & 31
	f.values = PortFightValues.of(data, f.id, f.variant, data.record(f.id, f.variant).get("worn", []).map(func(x: Array) -> int: return int(x[0])).filter(func(n: int) -> bool: return n > 0), {})
	f.values.record["hp"] = f.values.most_hp()
	f.model = o.get("model", 1)
	f.moves = set_of(f.id, f.model, _sort(f.values.weapon))
	if not _make(f, folder, mods, show_figures):
		return null
	fighters.append(f)
	_met(f)
	(f.actor as PortFighter).leads = f.leads
	(f.actor as PortFighter).pace = 1.0
	everybody.append(f.actor)
	var a := f.actor as PortFighter
	a.side = f.side
	a.around = everybody
	a.links = links
	a.orders = PortOrders.new()
	a.orders.missiles = missiles
	a.orders.me = a
	PortVolty.share(everybody)
	_begin_effects(f)
	return f


## His battle script of this number, null = none. Number 0 is the one that picks another, usually the first.
func brain_for(f: Fighter, number: int) -> PortBrain:
	var name: String = _scripts.get(str(f.id), {}).get(str(maxi(number, 1)), "") if number != 255 else ""
	if not name:
		return null
	return PortBrain.open(_folder.path_join("battle/scripts/%s.bin" % name), f.actor, everybody, _ground, _percents.get(str(f.id), []))


## R3: behind the one who is led.
func behind() -> void:
	if led:
		turn_to(led.actor.heading + PI, PortFightCamera.BY_BUTTON)
		camera.wait = PortFightCamera.AFTER_HAND


## L3: behind him, seen towards his enemy.
func towards() -> void:
	var to := PortFightCamera.towards(led.actor, target) if led else INF
	if is_finite(to):
		turn_to(to, PortFightCamera.BY_BUTTON)
		camera.wait = PortFightCamera.AFTER_HAND


## The camera turns to this angle by itself; by: push, limit, loss.
func turn_to(to: float, by: Array) -> void:
	if not rails and absf(angle_difference(angle, to)) > by[0]:
		_goal = to
		_by = by
		_aims = true


## The camera is at this angle.
func turn_at_once(to: float) -> void:
	if rails:
		return
	angle = fposmod(to, TAU)
	_goal = INF
	_speed = 0


## The angle it is on the way to, or the one it has.
func wanted() -> float:
	return _goal if is_finite(_goal) else angle


## Does the camera turn?
func turns() -> bool:
	return _speed != 0


## The turning gets quicker by so much. afresh: the other way it begins from 0, else it first runs down (BattleCamera_Push 002c15f0).
func _push(by: float, afresh := false) -> void:
	if afresh and _speed * by < 0:
		_speed = 0
	_speed = clampf(_speed + by, -_by[1], _by[1])


## The turn is over: it is at its goal.
func _arrive() -> void:
	angle = fposmod(_goal, TAU)
	_goal = INF
	_speed = 0


## One round of turning, by the player or towards the goal, braked in time (BattleCamera_Input 20388b10, BattleCamera_Update 002c0b20).
func _turn() -> void:
	if held_by:
		return
	if led:
		camera.step(self)
	if rails:
		return
	var pushed := false
	if turning:
		_goal = INF
		_by = BY_HAND
		pushed = not _between
		if pushed:
			_push(turning * BY_HAND[0], true)
	elif is_finite(_goal) and _aims:
		var off := angle_difference(angle, _goal)
		var rolls: float = _speed * _speed / _by[2] * 0.5      # how far it still turns when it brakes now
		if absf(off) <= rolls:                           # near enough: so fast that braking ends at the goal
			_speed = signf(off) * sqrt(2 * absf(off) * _by[2])
			_aims = false
		elif absf(off) < _by[0]:
			_arrive()
		else:
			_push(signf(off) * minf(absf(off) - rolls, _by[0]))
			pushed = true
	_between = turning != 0 and pushed
	if _speed:
		var before := angle_difference(angle, _goal) if is_finite(_goal) else INF
		angle = fposmod(angle + _speed, TAU)
		if is_finite(_goal):
			var after := angle_difference(angle, _goal)
			if absf(after) < PI / 2 and (not before or not after or (before > 0) != (after > 0)):      # there, or past it
				_arrive()
	if not pushed:
		_speed = move_toward(_speed, 0, _by[2])
		if not _speed and is_finite(_goal):
			_arrive()


## Turns and tilts with the right stick, at once and without swinging on (the playtest's camera).
func turn_by_stick(by: Vector2) -> void:
	if not by or rails or held_by:
		return
	turn_at_once(angle + by.x * STICK_TURNS)
	tilt = clampf(tilt + by.y * STICK_TILTS, LOWEST - atan2(ABOVE - at_head, AWAY), HIGHEST - atan2(ABOVE - at_head, AWAY))
	camera.wait = PortFightCamera.AFTER_HAND


## Whom the camera stands in fades away, and comes back after (CameraFade_Update; the original does not ask whether there is a fight). With the eye 600 up
## that can only be the largest creatures. from: where the camera is, cut: it has jumped, so at once.
func out_of_sight(bodies: PortBodies, from: Vector3, cut: bool) -> void:
	for f in fighters:
		var a := f.actor as PortActor
		if not a or not a.shown or a.hung_on:
			continue
		var s: Dictionary = bodies.of(f.id)
		if not s.has("kind"):
			s = _bodies.get(str(f.id), {})
		a.make_way(PortBodies.round_camera(s, a.at, a.heading, from), cut)


## Puts somebody back to the place of the room where he began, looking the way he did there (Figure_PlaceAt).
func put_back(f: Fighter) -> void:
	if not f.place:
		return
	var a := f.actor as PortFighter
	var spot := spot_of(f.place)
	a.push = PortThrow.new()
	a.at = spot[0]
	_ground.under(a.at)
	if not a.flight:
		a.at.y = _ground.y
	a.heading = spot[1]
	a.wish_heading = a.heading


## The scene beside this fight says how its camera stands (script 1 of file 187, command 55).
func camera_of(scene: int, of_room: PortRails) -> void:
	rails = of_room if scene == PortFightScene.RAILS and of_room.rails else null
	if rails:
		rails.begin()
	at_head = AT_HEAD_OF.get(scene, AT_HEAD)
	camera.let_go()
	look()


## The same on rails: nobody turns it, no wall brings it nearer. The stick goes by this picture too (PadBrain_Update asks the camera itself, whatever leads it).
func _look_along() -> void:
	if led:
		_ground.under(led.actor.at)
		rails.follow(led.actor.at, _ground.camera)
	if rails.changed():
		camera.as_it_is()
	eye = rails.eye
	target = rails.target
	angle = atan2(eye.x - target.x, eye.z - target.z)


## Eye and target of this round; a wall of the room brings the eye nearer.
func look() -> void:
	if held_by:
		eye = held_by.eye
		target = held_by.target
		return
	if rails:
		_look_along()
		return
	var away := AWAY
	var above := ABOVE
	if tilt:
		var far := Vector2(AWAY, ABOVE - at_head)
		away = far.length() * cos(far.angle() + tilt)
		above = at_head + far.length() * sin(far.angle() + tilt)
	var was := target
	target = (led.actor.at if led else Vector3.ZERO) - Vector3(0, at_head, 0)
	if led and camera.ahead:
		target += Vector3(sin(led.actor.heading), 0, cos(led.actor.heading)) * camera.ahead
	target = camera.target_of(target, was)
	eye = target + Vector3(sin(angle), 0, cos(angle)) * away
	var share := 1.0
	for p: Dictionary in _ground.pieces:
		if p.layer != 2 or p.number != EDGE:
			continue
		for w: PackedFloat32Array in p.walls:
			var hit: Variant = Geometry2D.segment_intersects_segment(Vector2(target.x, target.z), Vector2(eye.x, eye.z), Vector2(w[0], w[1]), Vector2(w[2], w[3]))
			if hit != null:
				share = minf(share, (hit as Vector2).distance_to(Vector2(target.x, target.z)) / away)
	eye = target + (eye - target) * share
	eye.y = -above * (1 - lower * (1 - share))
