extends SceneTree
## The figures a fighter keeps beside him and sends off later: the four swords of Nyx (kept.gd, tools/export_kept_figures.py).
## And what one who is hit sends off: the cloud of a Deathclover, and what was due in the picture of the hit.
## godot --headless -s port/kept_check.gd      PORT_KEPT_FIGURES=file, PORT_MARK_2030=file try others; with a window and PIC=folder it saves pictures

const NYX := 71
const SWORD := 4034                # figure
const ENEMY := 1                   # her side
const THROWS := 25                 # her movements
const SWINGS := 26
const FALLS := 16
const TIMES := [70, 100, 133, 165]      # when movement 25 sends each of the four
const FAR := 700.0                 # units between her and Jack
const NONE := {}
const CLOVER := 1012               # sends a cloud with its second set, also when it flinches
const WOLF := 1003                 # stands by

var data := ProjectSettings.globalize_path("res://").path_join("../data")
var wrong := 0                     # faults found
var fight: PortFight
var one: PortFight.Fighter         # Nyx
var nyx: PortFighter
var jack: PortFighter
var pictures := OS.get_environment("PIC")
var eye: Camera3D


## The tree has to stand first.
func _initialize() -> void:
	_run.call_deferred()


## All of it.
func _run() -> void:
	await _stands()
	await _throws(true)
	await _throws(false)
	await _swings()
	await _hit()
	await _falls()
	_by_hand()
	_cloud()
	await _last_picture()
	print("%d WRONG" % wrong)
	quit(wrong)


## Says what came out and what should have.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = str(got) == str(should)
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## Nyx against Jack, without a will; led: she is the one the player leads.
func _begin(led := false) -> void:
	seed(5)
	if fight:
		fight.free()
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/2bc/walk.json")))
	fight = PortFight.new(data)
	root.add_child(fight)
	fight.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var s := PortState.new()
	s.party = [[NYX if led else 1, false]]
	var order := [{who = 1 if led else NYX, copy = 0, words = [ENEMY | PortFight.NO_SCRIPT << 16, 0, 1]}]
	fight.begin(data, Mods.new("", false), PortGround.open(info), order, [NYX if led else 1], NYX if led else 1, {}, pictures != "", s)
	for f in fight.fighters:
		var a := f.actor as PortFighter
		a.values.record["hp"] = 5000
		if f.id == NYX:
			one = f
			nyx = a
		else:
			jack = a
	jack.at = nyx.at + Vector3(0, 0, FAR)
	nyx.heading = 0
	jack.heading = PI
	nyx.target = jack
	if pictures and not eye:
		eye = Camera3D.new()
		root.add_child(eye)
		var sun := DirectionalLight3D.new()
		sun.rotation = Vector3(-0.6, 0.6, 0)
		sun.light_energy = 3
		root.add_child(sun)
	await _go(1)


## So many rounds of the fight.
func _go(rounds: int) -> void:
	for i in rounds:
		fight.step()


## Saves a picture of her from before and beside her; back: how far away the camera stands, ahead: how far before her it looks, metres.
func _snap(name: String, back := 4.0, from := 0.7, ahead := 0.0) -> void:
	if not pictures:
		return
	var at := Vector3(nyx.at.x, -nyx.at.y, -nyx.at.z) * 0.01 + Vector3(0, 1.1, -ahead)
	eye.look_at_from_position(at + Vector3(sin(from), 0.25, -cos(from)) * back, at)
	eye.make_current()
	fight.show_between(1)
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(pictures.path_join("kept_%s.png" % name))


## How far each of hers is from its part, whole units.
func _off() -> Array:
	var out := []
	var hers := fight.kept.of(nyx)
	for k: int in hers:
		out.append(roundi(hers[k].body.at.distance_to(fight.missiles._node_of(nyx, hers[k].part))))
	return out


## They come one after the other, hang at their four parts and are no missiles.
func _stands() -> void:
	await _begin()
	var came := [fight.kept.made]
	for i in 11:
		await _go(1)
		came.append(fight.kept.made)
	tell("four swords, one in each picture of the original", came, [1, 1, 2, 2, 3, 3, 4, 4, 4, 4, 4, 4])
	await _go(200)
	var hers := fight.kept.of(nyx)
	tell("each at a part of its own", hers.values().map(func(o: PortKept.One) -> String: return o.part), ["float01", "float02", "float03", "float04"])
	tell("which float round her: none at her feet", hers.values().all(func(o: PortKept.One) -> bool: return nyx.at.y - o.body.at.y > 20), true)
	tell("they are there to stay and keep up with her", [fight.kept.made, _off().max() < 25], [4, true])
	tell("no missile is under way and none has hit", [fight.missiles.all.size(), fight.missiles.sent, fight.missiles.hits.size()], [0, 0, 0])
	await _snap("stands")
	await _snap("stands_back", 4.0, PI - 0.6)
	nyx.at += Vector3(150, 0, 0)
	await _go(2)
	var lag: int = _off().max()
	await _go(120)
	tell("she leaps aside: they come after her", [lag > 100, _off().max() < 25], [true, true])


## Attack 25: each flies at its time, strikes once and is gone; then there are four new ones. near: Jack stands in the way, else behind her, and she has no target.
func _throws(near: bool) -> void:
	await _begin()
	await _go(200)
	var before: int = jack.values.record["hp"]
	if not near:
		jack.at = nyx.at - Vector3(0, 0, FAR)
	nyx._strike(THROWS - PortBlows.motion(0), 0)
	var sent := []
	var long := 0                                        # rounds in which one flies on after its hit
	for i in 420:
		if not near:
			nyx.target = null
		await _go(1)
		if fight.missiles.sent > sent.size():
			sent.append(roundi(nyx.moves.time) if nyx.moves.now == THROWS else -1)
			if near:
				await _snap("sends_%d" % sent.size(), 7.0, 1.5, 3.0)
		elif near and i % 3 == 0 and fight.missiles.all:
			await _snap("flies_%03d" % i, 7.0, 1.5, 3.0)
		long += int(fight.missiles.all.any(func(m: PortMissiles.Missile) -> bool: return m.landed > 0))
	tell("attack 25 sends one at each of its times", sent.size() == 4 and range(4).all(func(k: int) -> bool: return absi(sent[k] - TIMES[k]) <= 1), true)
	var hits := fight.missiles.hits.filter(func(h: Array) -> bool: return h[1] == nyx and h[2] == jack and h[4] == SWORD)
	if near:
		tell("every sword meets Jack, none twice", hits.size(), 4)
		tell("a hit ends it at once", long <= 8, true)
		tell("they take HP", jack.values.record["hp"] < before, true)
	else:
		tell("without a target they fly straight on, meet nobody and end by themselves", hits.size(), 0)
	tell("all are gone and four new ones float", [fight.missiles.all.size(), fight.kept.of(nyx).size(), fight.kept.made], [0, 4, 8])


## Attack 26 strikes itself; they are swung round with her, close at their parts.
func _swings() -> void:
	await _begin()
	await _go(200)
	nyx._strike(SWINGS - PortBlows.motion(0), 0)
	var way := 0.0
	var worst := 0
	var hers := fight.kept.of(nyx)
	var was: Vector3 = hers[0].body.at if hers else Vector3.ZERO
	for i in 150:
		await _go(1)
		if hers:
			way += was.distance_to(hers[0].body.at)
			was = hers[0].body.at
		if i > 60:
			worst = maxi(worst, _off().max() if hers else 999)
		if i % 25 == 24:
			await _snap("swings_%03d" % i, 6.0)
	tell("attack 26: they stay at their parts exactly and go a long way", [worst, way > 300], [0, true])
	await _go(300)
	tell("and lag behind again afterwards, none was sent", [hers[0].pull if hers else 0.0, fight.missiles.sent, fight.kept.made], [0.065, 0, 4])


## Hit in the middle of attack 25: what is sent flies on, what is not stays with her, and only the sent ones are replaced.
func _hit() -> void:
	await _begin()
	await _go(200)
	nyx._strike(THROWS - PortBlows.motion(0), 0)
	for i in 400:
		await _go(1)
		if nyx.moves.time >= 110:
			break
	tell("after two of them two are left", [fight.missiles.sent, fight.kept.of(nyx).size()], [2, 2])
	nyx.moves.begin(1, 0, 0, true)
	nyx.striking = false
	await _go(20)
	tell("the movement was left: the other two stay, two new ones come", [fight.missiles.sent, fight.kept.of(nyx).size(), fight.kept.made], [2, 4, 6])


## Beaten: they fly to other parts, fade one after the other, and no new ones come.
func _falls() -> void:
	await _begin()
	await _go(200)
	nyx.values.record["hp"] = 1
	var hit := {index = 0, bits = PortHarm.ALWAYS, up = 0, radius = 0, arc = 360, again = 60, me = 4, damage = 1, back = 0.0, power = 9.0, m1a = 0, effects = []}
	for i in 20:                                         # one or the other misses
		if not nyx.defeated:
			nyx.take(jack, hit, {element = 0, kind = 0}, false, jack.at)
	var left := []
	var fell := false
	for i in 400:
		await _go(1)
		fell = fell or nyx.moves.now % 50 == FALLS
		var n := fight.kept.of(nyx).size()
		if not left or left[-1] != n:
			left.append(n)
		if i % 20 == 19 and i < 120:
			await _snap("falls_%03d" % i, 6.0)
	tell("beaten: she falls, and they go one by one", [nyx.defeated, fell, left], [true, true, [4, 3, 2, 1, 0]])
	tell("nothing is left and nothing new comes", [fight.kept.all.size(), fight.kept.made], [0, 4])


## This creature and a wolf of its side against Jack, all without a will. Gives the creature.
func _against(who: int) -> PortFighter:
	if fight:
		fight.free()
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/2bc/walk.json")))
	fight = PortFight.new(data)
	root.add_child(fight)
	fight.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var s := PortState.new()
	s.party = [[1, false]]
	var order := []
	for o: int in [who, WOLF]:
		order.append({who = o, copy = 0, words = [ENEMY | PortFight.NO_SCRIPT << 16, 0, 1]})
	fight.begin(data, Mods.new("", false), PortGround.open(info), order, [1], 1, {}, false, s)
	var by: PortFighter
	for f in fight.fighters:
		f.actor.values.record["hp"] = 5000
		if f.id == who:
			by = f.actor
		elif f.id == 1:
			jack = f.actor
	by.target = jack
	return by


## The cloud a Deathclover sends off when it is hit, on Jack, who stands in it: it goes when the flinch begins, eight rounds before he has glided into it, takes no HP, and one of its two ailments takes hold, the poison first. What protects against
## one leaves the other; it strikes once, nobody of his own side, and with the worst luck of the dice nothing takes hold (Fighter_TakeHit, Ailment_Works, MissileTouch_HitAll).
func _cloud() -> void:
	var luck := PortHarm.luck
	var got := []
	var hp := []
	var sets: Array = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/attacks/%d.json" % CLOVER)))
	for x: Array in [["nothing", 0.99, []], ["against poison", 0.99, [6]], ["against both", 0.99, [6, 2]], ["bad luck", 0.7, []]]:
		var by := _against(CLOVER)
		var its := fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == by)[0] as PortFight.Fighter
		its.moves = 2
		by.blows.attacks = sets[1]["attacks"]
		by.sure = true                                       # the dice are only for the ailments here
		var wolf := fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == WOLF)[0].actor as PortFighter
		for a: PortFighter in [jack, wolf]:              # his parts lie where he stood
			var by_much := by.at + Vector3(0, 0, 40) - a.at
			a.at += by_much
			for n in a._is.size():
				a._is[n] = a._is[n].translated(Vector3(by_much.x, -by_much.y, -by_much.z) * 0.01)
			a.values.resistance = 0
			a.values.resist = PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
		for n: int in x[2]:
			jack.values.resist[n - 1] = 100
		by.values.ailing = 10
		PortHarm.luck = func() -> float: return x[1]
		by.hurt = PortFighter.FLINCHES
		by.moves.now = 24                                # of his second set, whose movements are not opened here
		by.moves.begun += 1
		by.moves.time = -8
		var before := fight.missiles.sent
		fight.missiles.watch(its)
		var sent := fight.missiles.sent - before
		var full := int(jack.values.record["hp"])
		var hits := fight.missiles.hits.size()
		for i in 20:
			PortFighter.clock += 1
			fight.missiles.step(1)
		got.append([x[0], sent, jack.effects.ailment, wolf.effects.ailment, fight.missiles.hits.size() - hits])
		hp.append(full - int(jack.values.record["hp"]))
	PortHarm.luck = luck
	tell("the cloud: protection, sent at once, ailment of Jack, of the wolf, hits", got, [["nothing", 1, 6, 0, 1], ["against poison", 1, 2, 0, 1], ["against both", 1, 0, 0, 1], ["bad luck", 1, 0, 0, 1]])
	tell("HP it took", hp, [0, 0, 0, 0])


## A hit breaks an attack off. What its script orders up to the next picture still goes, as a missile of that attack; what is due later does not, and a second hit in the same picture sends nothing more.
## Nyx stands for all: an order of the cloud is put into the script of her attack 25.
func _last_picture() -> void:
	await _begin()
	var row: Dictionary = (fight.missiles._sent["%d_3_2" % PortPeople.file_of(CLOVER)]["25"][0] as Dictionary).duplicate(true)
	row["t"] = 10
	fight.missiles._sent = fight.missiles._sent.duplicate()
	fight.missiles._sent["%d_3_%d" % [PortPeople.file_of(NYX), one.moves]] = {str(THROWS): [row]}
	var got := []
	for sooner: int in [1, 5]:
		nyx.hurt = PortFighter.WELL
		nyx._comes = []
		nyx.moves.begin(THROWS, 0, 0, true)
		nyx.moves.time = 10 - sooner
		fight.missiles.watch(one)
		var before := fight.missiles.sent
		nyx._be_hurt(PortHarm.FALLS, 0, 0.0, false)
		nyx._be_hurt(PortHarm.FALLS, 0, 0.0, false)
		var sent := fight.missiles.sent - before
		var its: bool = sent == 0 or fight.missiles.all[-1].attack == nyx.blows.attacks.get(str(THROWS))
		got.append([sent, its, nyx.moves.now, nyx.moves.time, nyx._comes])
	tell("struck one and five rounds before something is due: it goes once, as her attack, her time stands, she falls next", got, [[1, true, THROWS, 9.0, [FALLS, 4.0]], [0, true, THROWS, 5.0, [FALLS, 4.0]]])


## She is led by the player: the same swords, and he sends them.
func _by_hand() -> void:
	_begin(true)
	_go(200)
	tell("led by the player she has four", [fight.led.id, fight.kept.of(nyx).size()], [NYX, 4])
	nyx.target = jack
	nyx._strike(THROWS - PortBlows.motion(0), 0)
	_go(420)
	tell("and sends four", [fight.missiles.sent, fight.missiles.hits.size() > 0], [4, true])
