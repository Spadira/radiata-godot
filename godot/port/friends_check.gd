extends SceneTree
## Everybody who can be a friend, three at a time, in a real fight beside Jack: they come through the list of friends (party_choice.gd), each has his volty attack with its film,
## the party has links, then the fight is won, the game saved, loaded, and nobody may be missing.
## Watched: errors, a film or a link that does not end, somebody who lies, is gone, or stands nowhere; no figure; no weapon in the record.
##   --headless --fixed-fps 60 -s port/friends_check.gd -- [FROM TO] [say] [pictures=FOLDER]      numbers of the groups, 0 to 58
##   pictures: with a window instead of --headless; one of every SHOT rounds of the films and links goes into the folder

const ROOM := 0x16c
const AGAINST := [1020, 0x47e]     # who is fought
const SHOT := 50                   # rounds between two pictures
const FILM := 3000                 # rounds in which a film has to end
const LINK := 1500                 # and a link
const LEVEL := 40                  # of the friends
const STRONG := 30000              # HP of the enemies, so that they stand to the end

var data := ""                     # folder of the exported data
var mods: Mods
var ear := PortHuntWatch.Ear.new() # hears every error
var wrong := 0
var says := false
var folder := ""                   # for pictures, "" = none
var shot := 0                      # rounds of films and links up to now
var called := ""                   # the group, for the names of the pictures
var films := {}                    # sort of the weapon -> films
var links := {}                    # number -> how often
var refused := {}                  # why a link did not begin -> how often
var none := []                     # friends without a volty attack


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Everybody who can be a friend in groups of three, all or from group FROM to TO; errors of the engine count too.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://friends_settings.json"
	Engine.max_physics_steps_per_frame = 1
	OS.add_logger(ear)
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	var args := Array(OS.get_cmdline_user_args())
	says = "say" in args
	args.erase("say")
	for a: String in args.duplicate():
		if a.begins_with("pictures="):
			folder = a.trim_prefix("pictures=")
			DirAccess.make_dir_recursive_absolute(folder)
			args.erase(a)
	var all := []
	for k: String in PortKnown.json(data.path_join("scripts/friends_order.json")):
		if int(k) > 1:
			all.append(int(k))
	all.sort()
	var from := int(args[0]) if args.size() > 1 else 0
	var to := int(args[1]) if args.size() > 1 else 999
	for i in range(from, mini(to, ceili(all.size() / 3.0))):
		await _group(i, all.slice(i * 3, i * 3 + 3))
	print("films by sort of weapon %s; links %s; not begun %s; without a volty attack: %s" % [films, links, refused, none])
	if not films and from < 4 or not links:              # Jack's own film is only played in the first four groups, and in many others nobody has a volty attack
		_wrong("there was no film or no link")
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## n rounds of the game.
func _rounds(n: int) -> void:
	for i in n:
		await physics_frame


## One group: a new game, the three come along through the list of friends, are made strong enough, and fight: volty attack, links and commands of each. n: its number; who: the three.
func _group(n: int, who: Array) -> void:
	seed(n)
	called = "%02d" % n
	for c in root.get_children():
		if c is PortField or c is PortTitle:
			c.queue_free()
	await _rounds(3)
	PortTitle.open(root, data, mods)._new_game()
	var f: PortField
	for c in root.get_children():
		if c is PortField and not c.is_queued_for_deletion():
			f = c
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.state.clock = 12 * PortState.HOUR
	f.enter("2e4", 1)
	await _rounds(30)
	f.people.days.party(1, 1, false)
	for one: int in who:
		PortRecords.set_value(f.state, data, one, PortPartyChoice.FRIEND, 1)
	var c := PortPartyChoice.of(f.state, data)
	for old: int in c.draft.map(func(p: Array) -> int: return p[0]).slice(1):
		if c.can_leave(old):
			c.replace(PortPartyChoice.NOBODY, old)
	for one: int in who:
		c.replace(one, PortPartyChoice.NOBODY)
	c.apply(f.people.days)
	for one: int in [1] + who:                           # strong enough that no single blow beats them
		while int(PortRecords.of(f.state, data, one)["level"]) < LEVEL and PortRecords.give(f.state, data, one, 5000):
			pass
	var party := f.state.party.map(func(p: Array) -> int: return p[0])
	for one: int in who:
		if not one in party:
			_wrong("group %d: %d does not come along: %s" % [n, one, party])
	await _rounds(5)
	var days := f.people.days
	days.back = f.people.room
	days.fight = {room = ROOM, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = PortFightEnd.USUAL}
	for i in AGAINST.size():
		days.against(AGAINST[i], i, PackedInt64Array([160 + i, 20, 1]))
	days.fighting = true
	for i in 300:
		if f.fight:
			break
		await physics_frame
	if not f.fight:
		_wrong("group %d %s: no fight" % [n, who])
		return
	if f.people.show.sign_state():
		_wrong("group %d: the name of the room before stands over the fight" % n)
	for i in 60:
		await _round(f)
	await _fight(n, f, party)
	_errors("group %d %s" % [n, party])
	if not is_instance_valid(f) or not f.fight:
		_wrong("group %d %s: the fight ended by itself" % [n, party])
		return
	for o in f.fight.fighters:
		if o.side:
			o.values.record["hp"] = 1
	for i in 6000:
		if not f.fight:
			break
		if i % 12 == 0:
			f.press_talk()
		await physics_frame
	await _rounds(60)
	if f.fight or not f.may_open_menu():
		_wrong("group %d %s: the player does not get him back after the fight" % [n, party])
		return
	var next := PortSave.go_on(root, JSON.parse_string(JSON.stringify(PortSave.take(f))), data, mods, f)
	if not next:
		_wrong("group %d %s: cannot be loaded" % [n, party])
		return
	await _rounds(30)
	var now := next.state.party.map(func(p: Array) -> int: return p[0])
	if now != party:
		_wrong("group %d: after loading %s, was %s" % [n, now, party])
	_errors("group %d %s, afterwards" % [n, party])


## What keeps the leader from this link now, in the order of PortLinks.can().
func _why_not(all: PortLinks, a: PortFighter, number: int, fighters: Array) -> String:
	if a.link:
		return "still in one"
	if a.effects.ailment:
		return "the leader has an ailment"
	if a.gauge < PortLinks.NEEDS:
		return "too little in the gauge"
	if not a.state() in [1, 2]:
		return "the leader is in state %d" % a.state()
	var own := fighters.filter(func(f: PortFighter) -> bool: return f != a and f.side == a.side)
	var down := own.filter(func(f: PortFighter) -> bool: return f.defeated or not f.shown).size()
	var ill := own.filter(func(f: PortFighter) -> bool: return not f.defeated and f.effects.ailment).size()
	if own.size() - down - ill < 2:
		return "%d down, %d with an ailment" % [down, ill]
	return "begin() says no" if all.can(a, number, fighters) else "too few have a place in it"


## A film of each, then links of all.
func _fight(n: int, f: PortField, party: Array) -> void:
	var g := f.fight
	var mine := g.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 0)
	if mine.size() != party.size():
		_wrong("group %d: %d of %d in the fight" % [n, mine.size(), party.size()])
	for sort in range(1, 5):
		f.state.flags[PortVolty.LEARNED + sort] = 1
	for o: PortFight.Fighter in mine:
		var a := o.actor as PortFighter
		var name := "group %d, %s (%d), set %d" % [n, o.values.record.get("name", "?"), o.id, o.moves]
		if o.id == 1 and n > 3:                          # his are the same each time
			continue
		if not a.figure:
			_wrong(name + ": no figure")
		if not PortBlast.has(a):
			none.append(o.id)
			continue
		var began := false
		for i in 900:
			if g.blast:
				began = g.blast.by == a
				if began:
					break
			else:
				a.volty.points = 100
				(a.volty.keeper if a.volty.keeper else a.volty).points = 100
				var foes := g.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.side != 0 and x.actor.shown)
				a.target = foes[0].actor
				a.asks_blast = true
			await _round(f)
		if not began:
			_wrong("%s: no volty attack in 900 rounds: has %s, now %d, state %s, ailment %d, link %s" % [name, PortBlast.has(a), a.volty.now(), a.state(), a.effects.ailment, a.link != null])
			continue
		for w in 2:
			await _round(f)
		if not g.blast or not g.blast.film:
			_wrong(name + ": no film")
		var i := 0
		while g.blast and i < FILM:
			i += 1
			await _round(f)
		if g.blast:
			_wrong(name + ": the film does not end")
			return
		var sort := g._sort(o.values.weapon)
		films[sort] = films.get(sort, 0) + 1
		if says:
			print("%s: weapon %d, %d rounds" % [name, sort, i])
		_errors(name)
		for w in 60:
			await _round(f)
	var everybody: Array = g.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	for k in 4:
		var number := (n * 4 + k) % 10 + 1
		var a := g.led.actor as PortFighter
		var began := false
		for i in 600:
			if not is_instance_valid(g):
				return
			if not a.link and g.links.can(a, number, everybody) and g.links.begin(a, number, everybody):
				began = true
				break
			await _round(f)
		if not began:
			var why := _why_not(g.links, a, number, everybody)    # not every link can be had with every four
			refused[why] = refused.get(why, 0) + 1
			if says:
				print("group %d, link %d does not begin: %s" % [n, number, why])
			continue
		links[number] = links.get(number, 0) + 1
		var i := 0
		while a.link and i < LINK:
			i += 1
			if i % 40 == 0:
				g.strike = true
			await _round(f)
		if a.link:                                       # some go on until he lets go
			g.links.end(a.link, true)
			for w in 120:
				await _round(f)
		_errors("group %d, link %d with %s" % [n, number, party])
	for w in 300:
		await _round(f)
	for o in g.fighters:
		var a := o.actor as PortFighter
		if not a.at.is_finite() or not a.shown or a.link or not a.defeated and a.lies_since >= 1800:
			_wrong("group %d, %s (%d): at %s, seen %s, in a link %s, lies for %d" % [n, o.values.record.get("name", "?"), o.id, a.at, a.shown, a.link != null, a.lies_since])


## One round in which nobody is beaten.
func _round(f: PortField) -> void:
	if folder and f.fight and (f.fight.blast or f.fight.fighters.any(func(o: PortFight.Fighter) -> bool: return o.actor is PortFighter and o.actor.link != null)):
		shot += 1
		if shot % SHOT == 0:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_jpg(folder.path_join("%s_%05d.jpg" % [called, shot]))
	PortHuntWatch.bound("a fight")
	if f.fight:
		_strong(f.fight)
	await physics_frame


## Nobody is beaten.
func _strong(g: PortFight) -> void:
	for o in g.fighters:
		if o.side:
			o.values.record["hp_most"] = STRONG
			o.values.record["hp"] = STRONG
		elif not (o.actor as PortFighter).defeated:
			o.values.record["hp"] = o.values.most_hp()


## What was heard since the last time.
func _errors(where: String) -> void:
	for e: Array in ear.take():
		if e[0] == "error" and not "is null" in e[2]:
			_wrong("%s: %s" % [where, str(e).left(300)])


## A line that counts as wrong.
func _wrong(what: String) -> void:
	wrong += 1
	print("WRONG  ", what)
