extends SceneTree
## Every volty attack with its film, from the button to the end, in a real fight:  -s port/film_check.gd -- [WHO_SET,.. or all] [FOLDER for pictures] [rounds between them]
## With FILM_TRACE set to a number: a line for every so many rounds of the film, with camera and movements, to lay beside a recording of the original.
## FILM_ROOM=145,22.4,1064: in that room, at that hour, against that enemy, else in 142 at noon.
## FILM_SWAP=4182,4190,1083_4_1: figure 4190 in place of 4182 in the scripts of that set, to look at one figure in the same place as in a changed state of the original.
## WHO_SET: person and number of his set of movements (1_2), WHO alone = with every set he has: they differ by weapon or clothes. Each time: the blows land, the gauge is empty, everybody is back, seen and where he was, and nothing of the film is left.

const LONGEST := 2400  # rounds; the longest film takes 1600
const STRONG := 30000  # HP of the target, so that it stands to the end
const FOES := [262, 264, 301]  # these three are only met as enemies

var wrong := 0  # how many tests failed
var field: PortField  # the game that runs
var folder := ""  # for pictures, "" = none
var every := 30  # rounds from one to the next
var trace := int(OS.get_environment("FILM_TRACE"))  # rounds between two lines, 0 = none
var _data := ""  # folder of the converted data


## Puts another figure into the scripts beside the movements of a set, only in memory.
func _swap(from: Variant, old: int, new: int) -> void:
	if from is Dictionary:
		for k: Variant in from:
			_swap(from[k], old, new)
	elif from is Array:
		for i in from.size():
			if from[i] is float and int(from[i]) == old:
				from[i] = float(new)
			else:
				_swap(from[i], old, new)


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## [person, number of his set, clothes, a weapon of the kind the set wants or 0] for all sets with an attack 12, as far as asked for (battle/sets.json: which row, clothes, kind of weapon).
func _all(asked: PackedStringArray) -> Array:
	var things: Dictionary = PortKnown.json(_data.path_join("battle/things.json"))
	var sets: Dictionary = PortKnown.json(_data.path_join("battle/sets.json"))
	var films: Array = PortKnown.json(_data.path_join("battle/films.json"))["films"].keys().map(func(k: String) -> int: return int(k.get_slice("_", 0)))
	var out := []
	for who: String in sets:
		if not int(who) in films:
			continue
		for n: String in sets[who]:
			var key: Array = sets[who][n]
			if int(key[0]) != 0 or asked and not "all" in asked and not who in asked and not "%s_%s" % [who, n] in asked:
				continue
			var thing := 0
			if int(key[2]):
				for x: String in things:
					if int(things[x]["weapon"]["sort"]) == int(key[2]) and int(things[x]["weapon"]["strength"]) > 0:
						thing = int(x)
						break
			out.append([int(who), int(n), int(key[1]), thing])
	return out


## All films that are asked for, one after the other.
func _go() -> void:
	PortPeople.ignored = {}
	var args := OS.get_cmdline_user_args()
	folder = args[1] if args.size() > 1 else ""
	every = int(args[2]) if args.size() > 2 else 30
	PortField.silent = true
	Engine.max_physics_steps_per_frame = 1               # else a busy computer plays several rounds between two looks, and who was struck last has flown on
	await process_frame
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(PortFlat.COLUMNS, PortFlat.LINES)
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var swap := OS.get_environment("FILM_SWAP").split(",", false)
	if swap.size() == 3:
		_swap(PortKnown.json(_data.path_join("battle/moves/%s.json" % swap[2])), int(swap[0]), int(swap[1]))
	PortPage.look(_data, Mods.new("", false))
	var seen := {}                                       # number of the set -> done
	var asked := args[0].split(",") if args else PackedStringArray()
	var played := {}                                     # person, and person with number -> his film was played
	for a: Array in _all(asked):
		if seen.has(await _one(a[0], a[1], a[2], a[3], seen)):
			played["%d" % a[0]] = true
			played["%d_%d" % [a[0], a[1]]] = true
	for one: String in asked:
		if one != "all" and not played.has(one):
			tell("%s was asked for: it has a film" % one, false, true)
	for n: String in PortPeople.ignored:
		print("does nothing in a film: %s (%d times)" % [n, PortPeople.ignored[n]])
	print(preload("res://port/verdict.gd").line("film_check", seen.size(), wrong, "films"))
	OS.kill(OS.get_process_id())


## One film, and the name of its set. seen takes that name, so that no set is played twice; it is not in there when the set has no film.
func _one(who: int, _number: int, clothes: int, thing: int, seen: Dictionary) -> String:
	field = PortField.new()
	field.fights = true
	var place := OS.get_environment("FILM_ROOM").split(",")
	field.state.clock = int((float(place[1]) if place.size() > 1 else 12.0) * PortState.HOUR)
	root.add_child(field)
	field.start(_data, Mods.new(_data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	var days := field.people.days
	days.back = field.people.room
	var by := {who = who, copy = 0, words = [0, clothes << 16 | 20, 1 if who in FOES else 0]}
	if thing:
		by.worn = [thing]
	var order := [by]
	if who != 1:
		order.append({who = 1, copy = 0, words = [1, 20, 0]})
	if not who in FOES:
		order.append({who = int(place[2]) if place.size() > 2 else 1020, copy = 0, words = [160, 20, 1]})
	days.fight = {room = place[0].hex_to_int() if place[0] else 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = order}
	days.fighting = true
	while not field.fight:
		await process_frame
	var fight := field.fight
	for f in fight.fighters:
		(f.actor as PortFighter).brain = null
	for i in 90:
		await physics_frame
	var his: PortFight.Fighter = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == who)[0]
	var a := his.actor as PortFighter
	var on := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side != his.side)[0].actor as PortFighter
	var name := "%d_%d" % [who, his.moves]
	var told := "%s, set %d" % [his.values.record.get("name", "?"), his.moves]
	if seen.has(name) or not a.blows.attacks.has(str(PortVolty.BLAST)):
		field.free()
		return name
	seen[name] = true
	on.values.record["hp_most"] = STRONG
	on.values.record["hp"] = STRONG
	a.target = on
	(a.volty.keeper if a.volty.keeper else a.volty).points = 100      # his side shares one gauge
	for sort in range(1, 5):                             # Jack has learned the attack of every kind of weapon
		field.state.flags[PortVolty.LEARNED + sort] = 1
	var stood := [a.at, on.at]
	var stands := stood                                  # the same in the last round of the film that was seen: afterwards the last blow throws him, and on a busy computer rounds go by before this looks
	if not PortBlast.possible(a):
		print("%s cannot begin: %s" % [told, [PortBlast.has(a), a.volty.now(), a.effects.lets(PortEffects.LETS_ATTACK), a.state(), a.volty.waits, a.link, a.target, on.shown]])
	a.asks_blast = true
	var rounds := 0
	var hits := []
	var with := 0                                        # figures at once, at most
	var copies := 0                                      # and copies of a weapon
	var gone := false                                    # the weapon was away for a while
	var hp := STRONG
	var slowest := 0                                     # time one round took, 1/1000 s
	while rounds < LONGEST:
		var before := Time.get_ticks_usec()
		await physics_frame
		await process_frame
		if not fight.blast:
			if rounds:
				break
			if not a.asks_blast:
				break
			continue
		slowest = maxi(slowest, Time.get_ticks_usec() - before)
		rounds += 1
		stands = [a.at, on.at]
		if fight.blast.film:
			with = maxi(with, fight.blast.film._extras.size())
			copies = maxi(copies, fight.blast.film._extras.keys().filter(func(id: int) -> bool: return id & 0xffff >= PortFilm.THINGS and id & 0xffff < PortFilm.FIRST_FIGURE).size())
			for x: PortFilm.Extra in fight.blast.film._extras.values():
				gone = gone or x.arms and x.arms.weapon and x.arms.weapon.clear < 0.01
			if trace and fight.blast.film._rounds % trace == 0:
				_tell_round(fight.blast.film)
		var now := int(on.values.record["hp"])
		if now != hp:
			hits.append([rounds, hp - now])
			hp = now
		if folder and rounds % every == 0:
			await RenderingServer.frame_post_draw
			var i := root.get_texture().get_image()
			i.save_jpg(folder.path_join("%s_%04d.jpg" % [name, rounds]), 0.85)
	print("%s: %d rounds, %d on the stage at most, slowest round %d ms, blows %s" % [told, rounds, with, slowest / 1000, hits])
	tell(told + ": it had a film", with > 2, true)
	tell(told + ": copies of his weapon", copies, 3 if name == "1_2" else 0)      # who else has any, or lets it vanish: found by reading all scripts for the word 26de
	tell(told + ": his weapon was away for a while", gone, name.get_slice("_", 0) in ["3", "163", "238"])
	tell(told + ": it ended by itself", rounds < LONGEST and not fight.blast, true)
	tell(told + ": blows landed", hits.size() > 0, true)
	tell(told + ": gauge", a.volty.now(), PortVolty.FULL - int(a.effects.price(PortVolty.FULL)))
	tell(told + ": they stand where they stood", stands, stood)
	for i in 5:
		await physics_frame
	await process_frame
	for f in fight.fighters:
		tell("%s: %s is seen" % [told, f.values.record.get("name", "?")], f.actor.shown and f.actor.figure != null and f.actor.figure.visible, true)
		tell("%s: %s is not held" % [told, f.values.record.get("name", "?")], f.actor.frozen if "frozen" in f.actor else false, false)
	tell(told + ": nothing of the film is left", fight.get_children().filter(func(c: Node) -> bool: return c is PortFilm), [])
	tell(told + ": bright, the room and the bars there", [field.people.dark, field.people.whole, field.room.objects.visible, field.fight_show._behind_film], [0.0, true, true, false])
	for i in 20:                                         # until the bars have come in
		await physics_frame
	for b in field.fight_show._bars:
		var fresh := PortFlat.Thing.new(field.fight_show.flat, b.thing.built)      # one that comes in for the first time
		fresh.begin(PortFightShow.PLAYER[1] if b.thing.built == PortFightShow.PLAYER[0] else PortFightShow.PARTY[1])
		for i in 20:
			fresh.step()
		tell("%s: the bar of %s stands in its place" % [told, b.who.values.record.get("name", "?")], b.thing.pieces[0].at, fresh.pieces[0].at)
	field.free()
	await process_frame
	return name


## Camera and everybody on the stage in this round, in the game's own axes.
func _tell_round(f: PortFilm) -> void:
	var on := []
	for id: int in f._extras:
		var a: PortActor = f.ones[id].actor
		on.append("%d#%d:%d/%d%s" % [id & 0xffff, id >> 16, a.moves.now % PortMoves.SET, a.moves.time, "" if a.shown else "h"])
	print("%d eye %s to %s angle %.3f view %.3f dark %.2f  %s" % [f._rounds, f.shot.eye.round(), f.shot.target.round(), f.shot.ring.angle if f.shot.ring else 0.0, f.shot.numbers[PortShot.ANGLE], f.dark, " ".join(on)])
