class_name PortMissiles
extends Node3D
## What attacks send off in a fight: arrows, thrown things, magic balls and the bursts they leave. Each is a figure of its own that the movement of an attack calls at a set time;
## it flies by its own small script and whoever its shapes touch takes the hit by the same rule as a blow, in the name of the one who shot.
## Cmdd0_FighterAct, MissileBody_SetUp, Missile_GetHit, MissileTouch_Update and MissileTouch_HitAll of the game; the scripts are read as patterns by tools/export_missiles.py (battle/missiles.json).

const FLIES := 0  # states of a missile
const ENDS := 1  # its last movement plays
const STRIKES := 12                # bits of a shape: its two kinds of striking shapes
const ON_SELF := 9953              # the row names variable 0 of its script: the sender himself
const ON_FRIEND := 9955            # the row names variable 2 of its script: the one the help is for, and the light is put where he stands
const PEOPLE_END := 2000           # numbers of people and creatures are below
const FADES := 15.0  # rounds a dismissed helper takes to fade
const AT_LEAVE := 99999            # time of a window: when the movement is left
const ONE_IS_ENOUGH := [4060, 4061]      # figures that go as soon as their movement is over, whatever still flies about
const LONGEST := 1200              # pictures; nothing on the disc flies so long

## One figure that somebody has sent off: a shot, a ball, a blast or a helper figure that strikes.
class Missile:
	var figure := 0  # number, 2000 and more
	var info: Dictionary           # of the figure
	var way: Dictionary            # its script as a pattern
	var script_ := 0               # number of that script, 0 = none
	var acts: Array = []           # the steps of it until it waits for a hit or the ground, [] = only one: [movement, pictures, its shapes strike, what it leaves] (shape_sizes.json)
	var flies_at := 0              # from which of them on it flies
	var act := 0                   # the one it is in
	var acted := 0                 # pictures in it
	var over := 0                  # movement laid over the running one: the great blast of 4015 has its three sizes there; 0 = none
	var look := {}                 # how its sender or its own script wants it to look (looks.json), for checks
	var owner: PortFighter         # the one who shot; hits count as his
	var target: PortFighter  # whom it flies at
	var attack: Dictionary         # of the owner, the one he played when he sent it
	var blow := 0                  # which hit of that attack
	var at := Vector3.ZERO         # as the game counts: y down
	var heading := 0.0  # radians
	var lean := Vector3.ZERO       # turned round x (above 0 = it looks upwards) and round z, radians; y is not used
	var speed := Vector3.ZERO      # along its own axes for a push; in the world for a throw
	var thrown := false  # flies in an arc
	var solid := false             # its shapes strike, unless its movement says when
	var state := FLIES  # FLIES or ENDS
	var gone := 0.0                # way so far
	var age := 0  # pictures
	var place := 0                 # the lowest number no other has: the original keeps them in a table and fills gaps first (Actors_FreePlace)
	var landed := 0                # hits, guarded ones too, but none that missed
	var over_floor := PackedInt32Array([-1, -1])      # piece and triangle of the floor it was over last (PortGround.below)
	var at_all := false            # it may hit everybody: its sender was confused when he sent it (MissileBody_SetUp)
	var stays_part := ""           # ... at this part of his (a hand, a weapon), "" = at his feet
	var stays_off := Vector3.ZERO  # ... and so far from it in his own axes: x to his right, y down, z ahead (units)
	var stays_with: PortFighter    # the movement that sent it told it to stay with this one (the light of a healing); null = it stays where it was put
	var lasts := false             # only who made it ends it (dismiss), not its script and not the time
	var moves_on := false          # its push or its throw still goes on
	var flown := 0                 # pictures it has flown
	var homed := 0                 # pictures it has turned to the one it is for
	var pushed := Vector3.ZERO     # displacement along the axes of this push
	var end := {}                  # how it ends, as its script has it (missile_flight.gd); {} = not yet, or from outside
	var ended := 0                 # pictures since then
	var faces_with := false        # it looks as the one it stays with does
	var turns: Array = []          # [part of its sender or "", three angles, 1, time] while it takes over his turn in every round (_turn_of), until that time of his movement if there is one
	var met_before := 0            # those of its way there, when it flies back (missile_back.gd)
	var met_at := Vector3.INF      # where it met somebody last
	var last_damage := -1          # HP its last hit took, -1 = none since somebody asked
	var struck := {}               # whom -> rounds until it can hit him again
	var plays := 1                 # its movement when it has no script, or one that begins none
	var ordered := false           # its sender has named that movement
	var left := false              # what it leaves behind is made
	var waits := 0                 # pictures until it begins: its row comes so many pauses behind the moment of the movement
	var now := 0:                  # its movement, 0 = none
		set(n):
			if now and n != now:
				played.append([now, int(time)])
			now = n
	var played: Array = []         # its movements before that one, each with the picture at which it was left: what they did to its parts stays (PortMissileShapes.at)
	var time := 0.0  # of its movement, pictures
	var pace := 1.0                # how fast that runs
	var fades := 0  # rounds until one that fades is gone
	var fades_from := int(FADES)   # how many it had
	var row := -1                  # by which row of its sender's movement it was sent, and which of his movements that was (missile_leaves.gd)
	var of_movement := -1
	var goes := -1                 # rounds until the sender's movement has made it fade away, -1 = it does not; meanwhile it flies and strikes as before
	var goes_from := 1             # how many it had
	var large := Vector3.ONE       # how large it is, its shapes too
	var level := 0                 # of the big spell it belongs to, 0 = of none
	var back: PortMissileBack      # what it does behind its hit, null = nothing or not yet
	var lengths := {}              # movement -> pictures
	var mark: PortMark  # what is seen of it; null = nothing, or without pictures

var all: Array[Missile] = []  # those in the air and those that end
var still := 0.0                   # rounds the world stands still because one of them has hit in this round; fight.gd reads it
var harmless := false              # the fight is decided: they fly on but meet nobody
var sent := 0                      # how many so far
var hits: Array = []               # [round, owner, whom, damage] of each hit, for checks
var _sent := {}  # person -> movement -> what it sends off
var _names := false                 # the rows tell whom and where by name; false = an older missiles.json, which has only numbers of variables
var _figures := {}  # figure -> its script, shapes and file
var _sizes := {}                    # as _sent: set -> movement -> place in its list -> how large the figure is, only where that is not 1 (missile_sizes.json)
var looks := {}                     # battle/looks.json of tools/export_looks.py: colours and laid-over movements of what is sent, left behind and shown; {} without the file
var _begins := {}                   # as _sizes: with which movement its sender lets it begin (missile_begins.json)
var _fight: PortFight  # the fight
var _folder := ""  # data
var _mods: Mods  # may replace its pictures
var _seen := {}                    # fighter -> [movement, time, the how manieth that was] of the round before
var _show := false  # false in checks: nothing is drawn
var _points := {}                  # thing -> [part of the body it hangs on, x, y, z of its MagicPoint]; battle/magic_points.json of tools/export_magic_points.py
var noises: PortFigureNoises       # what is heard of them, and how they shake the picture
var store: PortMarkStore           # their bodies, built ahead and kept
var _calling := {}                 # fighter -> true: what his spell will send off is ordered
var _trails := {}                  # figure -> "s" and a script of its own or "m" and a movement -> bands it begins to draw behind it (trails.json)
var leaves: PortMissileLeaves     # what the movement that has sent one still says about it
var miracles: PortMiracle         # what priests have let go


static var _joined := {}            # all figures together, read once; a fight that adds to them takes its own copy
static var _joined_from := []         # the tables they are from

## What everything that is sent off in fights is made of: that of attacks, of the links (tools/export_link_figures.py), of things that are used (tools/export_used_things.py) and of miracles, which know more:
## what stays with its target, and when it leaves something. Putting them together takes some milliseconds, so ahead.gd asks for it in the dark, long before the first fight.
static func figures_of(folder: String) -> Dictionary:
	var from := []
	for name_of: String in ["missiles", "link_figures", "used_things", "miracles"]:
		var path := PortKnown.tried(folder.path_join("battle/%s.json" % name_of)) if name_of != "miracles" else folder.path_join("battle/miracles.json")
		from.append(PortKnown.json(path) if FileAccess.file_exists(path) else {})
	if _joined_from.size() == from.size() and range(from.size()).all(func(i: int) -> bool: return is_same(from[i], _joined_from[i])):
		return _joined
	_joined_from = from
	_joined = (from[0].get("figures", {}) as Dictionary).duplicate()
	_joined.merge(from[1])
	_joined.merge(from[2].get("figures", {}))
	_joined.merge(from[3].get("figures", {}), true)
	return _joined


## Reads what attacks send off (battle/missiles.json) for one fight. `show_figures` false = no bodies are made, for checks without a window.
static func open(folder: String, mods: Mods, fight: PortFight, show_figures: bool) -> PortMissiles:
	var m := PortMissiles.new()
	m._folder = folder
	m._mods = mods
	m._fight = fight
	m._show = show_figures
	m.store = PortMarkStore.open(folder, mods)
	m.add_child(m.store)
	var path := PortKnown.tried(folder.path_join("battle/missiles.json"))
	if FileAccess.file_exists(path):
		var d: Dictionary = PortKnown.json(path)
		m._sent = d["sent"]
		m._names = d.has("names")
		m._figures = figures_of(folder)
	PortMissileShapes.read(folder)
	if FileAccess.file_exists(folder.path_join("battle/missile_sizes.json")):
		m._sizes = PortKnown.json(folder.path_join("battle/missile_sizes.json"))
	if FileAccess.file_exists(folder.path_join("battle/missile_begins.json")):
		m._begins = PortKnown.json(folder.path_join("battle/missile_begins.json"))
	var how := PortKnown.tried(folder.path_join("battle/looks.json"))
	if FileAccess.file_exists(how):
		m.looks = PortKnown.json(how)
	var more := PortKnown.tried(folder.path_join("battle/trails.json"))                 # bands behind blades and tails, tools/export_trails.py
	if FileAccess.file_exists(more):
		m._trails = PortKnown.json(more)["of"]
	m.leaves = PortMissileLeaves.open(folder)
	m.noises = PortFigureNoises.open(folder)
	m.miracles = PortMiracle.open(folder, m, fight)
	if FileAccess.file_exists(folder.path_join("battle/magic_points.json")):
		m._points = PortKnown.json(folder.path_join("battle/magic_points.json"))
	return m


## He has begun to call a spell or a miracle: what it will show is built from now on, one figure a round, not when it strikes.
func _call_ahead(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	var calls := a.spell != null and a.spell.state != PortSpell.NONE and a.spell.state != PortSpell.GONE
	if calls == _calling.has(a):
		return
	if not calls:
		_calling.erase(a)
		return
	_calling[a] = true
	var n: int = a.spell.goes
	var own: Array = a.lent.get(n, ["%d_3_%d" % [PortPeople.file_of(f.id), f.moves], n])
	var files := {}
	for r: Dictionary in _sent.get(own[0], {}).get(str(int(own[1])), []):
		_files_of(int(r["figure"]), int(r.get("script", 0)), 1, files)
	_fight.shown.files_of(own[0], int(own[1]), files)
	miracles.files_ahead(f, files)
	store.order(files)


## The fight begins: what those show who begin to call, once for each of them. Later only what the store lacks is built.
func calls_ready() -> void:
	var files := {}
	for f in _fight.fighters:
		_fight.shown.files_of("%d_3_%d" % [PortPeople.file_of(f.id), f.moves], PortSpell.PREPARE, files)
	if _show:
		store.order(files)


## Adds the files of a figure and of what it leaves behind: file -> how many. deep: how often one has left another.
func _files_of(figure: int, script_: int, many: int, files: Dictionary, deep := 0) -> void:
	var info: Dictionary = _figures.get(str(figure), {})
	if not info or deep > 3:
		return
	var file: String = info["file"] if info["file"] is String else str(int(info["file"]))
	files[file] = files.get(file, 0) + many
	for b: Dictionary in info["scripts"].get(str(script_), {}).get("burst", []):
		_files_of(int(b["figure"]), int(b.get("script", 0)), many, files, deep + 1)


## Whether the movement he is in may send something off. The script beside a movement runs with it, whatever it is for: the leave of a Crystal Ball sends figure 4136, and
## flinch and fall of a Deathclover (1398, movements 24, 16 and 66) its cloud, which poisons and confuses. Not the one that ends in this round because he was hit, nor that of a defeated one who only lies there.
func _sends(a: PortFighter) -> bool:
	if not a.hurt:
		return not a.defeated
	return not a._comes and a.hurt != PortFighter.LIES


## After a fighter's round: what his movement sends off between the time before and now. A row with a time below 0 goes when the movement begins, before he has glided into it. last: a hit breaks the movement off, and this is what
## it still does (fight.gd, _last_picture).
func watch(f: PortFight.Fighter, last := false) -> void:
	var a := f.actor as PortFighter
	var was: Array = _seen.get(a, [0, 0.0, -1])
	_seen[a] = [a.moves.now, a.moves.time, a.moves.begun]
	miracles.watch(f)
	if _show:
		_call_ahead(f)
	var own: Array = a.lent.get(a.moves.now, ["%d_3_%d" % [PortPeople.file_of(f.id), f.moves], a.moves.now])
	leaves.watch(a, own, self)
	if not a.blows or not last and not _sends(a):
		return
	var rows: Array = _sent.get(own[0], {}).get(str(own[1]), [])
	var from: float = was[1] if was[0] == a.moves.now and was[2] == a.moves.begun and (was[1] <= a.moves.time or a.moves.wound()) else -INF
	var same := 0                                        # rows of one moment follow each other a picture apart: a pause stands between them
	var before := -INF
	var sizes: Dictionary = _sizes.get(own[0], {}).get(str(own[1]), {})
	var begins: Dictionary = _begins.get(own[0], {}).get(str(own[1]), {})
	var laid: Dictionary = PortMissileShapes.part("second", own[0]).get(str(own[1]), {})
	var seen: Dictionary = looks.get("sent", {}).get(own[0], {}).get(str(own[1]), {})
	for i in rows.size():
		var r: Dictionary = rows[i]
		var t := float(r["t"])
		same = same + 1 if t == before else 0
		before = t
		if t <= a.moves.time and (t > from or from < 0 and t <= 0 and was[0] != a.moves.now) and PortMissileNames.holds(a, r, _fight):
			var later := PortMissileNames.waits(r, a.spell.level, int(r.get("late", same)))
			for item: PortFighter in PortMissileNames.items(a, r, _fight):
				var m := send(a, r, item, int(begins.get(str(i), 0)))
				if m and sizes.has(str(i)):                # Cmd32 behind Cmd20
					var s: Array = sizes[str(i)]
					m.large = Vector3(s[0], s[1], s[2])
					if m.mark:
						m.mark.large = m.large
				if m:
					leaves.note(m, a, i)
					m.over = int(laid.get(str(i), 0))
					_look(m, seen.get(str(i), {}))
					m.waits = later
				later += 1


## Cmd20, Cmd30, Cmd2d and Cmdd0 of the row: the figure is put at a node of the sender, at somebody or at a place of the room, looks his way, and becomes a missile of his.
## item: whom it is for when the row sends one for each of several. movement: the one Cmd23_Motion behind the row gives the figure, 0 = none.
## null = the figure is not known, or there is nobody it could be for.
func send(by: PortFighter, r: Dictionary, item: PortFighter = null, movement := 0) -> Missile:
	var aims: Variant = r.get("aims", "")
	var put: Dictionary = r.get("put", {})
	for word: Variant in [aims, put.get("who", ""), r.get("holds", {}).get("who", "") if _names else ""]:
		if word is String and word and not PortMissileNames.who(word, by, item, _fight):
			return null
	var m := _new(int(r["figure"]), int(r.get("script", 0)), by)
	if not m:
		return null
	m.level = by.spell.level
	if movement:
		m.plays = movement
		m.ordered = true
	m.at = _put_at(by, put, item) if put else by.target.at if not _names and int(r.get("target", 0)) == ON_FRIEND and by.target else _node_of(by, r.get("node", ""))
	m.heading = by.heading + float(r["angles"][1])
	m.lean = Vector3(r["angles"][0], 0, r["angles"][2])
	if r.has("turn"):
		_face(m, _turn_of(by, r["turn"]))
		m.turns = r["turn"] if r["turn"][2] and not m.way.get("turns") else []      # its own script turns it otherwise
	m.target = by if r.get("aim", "") == "who" else PortMissileNames.who(aims, by, item, _fight) if aims is String and aims else _named(int(r.get("target", 0)), by.target)
	m.blow = int(r["blow"]) + (by.blow if int(r["add"]) and by.blow != PortFighter.NONE else 0)
	m.solid = int(r["solid"]) != 0
	m.attack = by.blows.attacks.get(by.spell.counted if by.spell.counted and by.moves.now == PortSpell.LET_GO else str(by.moves.now), {})      # Fighter_ExchangeAttack: a miracle counts as its own attack
	if _names:
		_hold(m, by, r.get("holds", {}), item)
		_begin(m)
		if r.has("turned"):                              # said a pause later: a throw has its direction by then, so this is only how the thing lies in the air
			_face(m, _turn_of(by, ["", r["turned"]]))
		var fits := PortMissileNames.who(r["fits"], by, item, _fight) if r.get("fits") else null
		if fits:                                         # the blast at somebody's feet is as wide as he is
			PortLightSize.fit(m, fits, self)
		m.pace = r.get("speed", 1.0)
		if m.mark:
			m.mark._moves.speed = m.pace
		if r.has("until") and m.now:                     # its sender ends that movement sooner
			m.lengths = m.lengths.duplicate()
			m.lengths[m.now] = minf(m.lengths[m.now], float(r["until"]))
		return m
	# Cmd2a_Walk, way 4, in the row: the figure stays with the one it is aimed at, the sender himself or the friend
	# the help is for. Figures that stay with somebody they are not aimed at (auras, things in a hand) are left where
	# they were put. Data exported before this was read has no "follows": there every figure aimed at one of the two
	# stays with him, which holds for all rows of the game but one (1259, movement 28).
	var aim := int(r.get("target", 0))
	var with := aim if int(r.get("follows", aim)) == aim else 0
	m.stays_with = by if with == ON_SELF else by.target if with == ON_FRIEND else null
	# The same command with a part or an offset: a light in a hand, at a weapon, or so far before the sender. Such a
	# figure is put there and stays there; one that its own script pushes or throws only begins there.
	var stays: Array = r.get("stays", [])
	if stays and (stays[1] != "" or Vector3(stays[2][0], stays[2][1], stays[2][2]) != Vector3.ZERO or not m.stays_with):
		var whom: PortFighter = by if int(stays[0]) == ON_SELF else by.target if int(stays[0]) == ON_FRIEND else null
		if whom:
			m.stays_with = whom
			m.stays_part = stays[1]
			m.stays_off = Vector3(stays[2][0], stays[2][1], stays[2][2])
			m.at = _stay_place(m)
			if m.way.has("push") or m.way.has("throw"):
				m.stays_with = null
	_begin(m)
	return m


## Cmd30_Place and Script_ReadPoint: where the row puts the figure. item: whom it is for when there is one for each.
func _put_at(by: PortFighter, put: Dictionary, item: PortFighter) -> Vector3:
	var at := by.at
	var off := PortMissileNames.off_of(put)
	if put.has("place"):
		var s := _fight.spot_of(int(put["place"]))
		at = s[0] + (PortMissileNames.turned(off, s[1]) if put.get("turned", 0) else off)
	elif put.has("point"):
		at = Vector3(put["point"][0], put["point"][1], put["point"][2]) + off
	else:
		at = _beside(PortMissileNames.who(put["who"], by, item, _fight), put.get("part", ""), off, int(put.get("turned", 0)) != 0)
	if put.has("floor"):
		at.y = PortMissileNames.floor_at(by, at)
	return at


## Cmd2a_Walk, way 4: from now on it stays with somebody, at a part of his or so far from him. One that its own script pushes or throws only begins there.
func _hold(m: Missile, by: PortFighter, holds: Dictionary, item: PortFighter) -> void:
	if not holds:
		return
	m.stays_with = PortMissileNames.who(holds["who"], by, item, _fight)
	m.stays_part = holds.get("part", "")
	m.stays_off = PortMissileNames.off_of(holds)
	m.at = _stay_place(m)
	if m.way.has("push") or m.way.has("throw"):
		m.stays_with = null


## A place so far from somebody's feet or from a part of his. turned: the offset lies in his own axes, or in those of the part as it is held now and grows with the size of that part
## (Script_ReadPoint takes it times the part's whole matrix); else in those of the room.
func _beside(who: PortFighter, part: String, off: Vector3, turned: bool) -> Vector3:
	var base := _node_of(who, part) if part else who.at
	if not turned or off == Vector3.ZERO:
		return base + off
	var n := who.moves.numbered(part) if part else -1
	if n < 0 or n >= who._is.size():
		return base + PortMissileNames.turned(off, who.heading)
	var o: Vector3 = who._is[n].basis * Vector3(off.x, -off.y, -off.z)
	return base + Vector3(o.x, -o.y, -o.z)


## Whom a row names by his number: only the Crystal Balls do, they aim at the Archdemon. `other` when it names nobody so.
func _named(who: int, other: PortFighter) -> PortFighter:
	if who <= 0 or who >= PEOPLE_END:
		return other
	for f in _fight.fighters:
		if f.id == who:
			return f.actor as PortFighter
	return null


## A figure put on somebody as a missile of another: what a priest's script does for each one his miracle is for. Without an attack it is only seen.
func put(by: PortFighter, figure: int, script_: int, on: PortFighter, above: Vector3, movement: int, blow: int, attack: Dictionary) -> Missile:
	var m := _new(figure, script_, by)
	if not m:
		return null
	m.at = on.at + above
	m.heading = on.heading
	m.target = on
	m.blow = blow
	m.attack = attack
	m.plays = movement
	_begin(m)
	return m


## A missile of this figure with the pattern of its own script (`script_` of the figure's file); null when the figure is not known.
func _new(figure: int, script_: int, by: PortFighter) -> Missile:
	var info: Dictionary = _figures.get(str(figure), {})
	if not info:
		return null
	var m := Missile.new()
	m.figure = figure
	m.info = info
	m.way = info["scripts"].get(str(script_), {})
	m.script_ = script_
	var steps: Array = PortMissileShapes.part("acts", figure).get(str(script_), [])
	if steps:
		m.flies_at = int(steps[0])
		m.acts = steps[1]
	m.owner = by
	m.at_all = by.effects.shoots_all()
	sent += 1
	return m


## More figures than those of its own file.
func knows(figures: Dictionary) -> void:
	_figures = _figures.duplicate()
	_figures.merge(figures)


## The body of a figure that somebody keeps beside him (kept.gd). It is not in the list and strikes nobody until it is sent.
func kept(figure: int, by: PortFighter) -> Missile:
	var m := _new(figure, 0, by)
	if m:
		sent -= 1
		_dress(m)
	return m


## A figure that was kept flies from where it is, by this script of its own. Its shapes strike when that script says so.
func send_kept(m: Missile, script_: int) -> void:
	var by := m.owner
	m.script_ = script_
	m.way = m.info["scripts"].get(str(script_), {})
	m.solid = m.way.get("hit", 0) != 0
	m.target = by.target
	m.attack = by.blows.attacks.get(str(by.moves.now), {})
	m.at_all = by.effects.strikes_all()
	sent += 1
	_begin(m)


## Its lengths, and what is seen of it if figures are shown.
func _dress(m: Missile) -> void:
	var file: String = m.info["file"] if m.info["file"] is String else str(int(m.info["file"]))       # as text: with the number of a dress
	m.lengths = _lengths_of(file)
	if _show and not m.mark:
		m.mark = store.take(file, self)


## Starts its first movement; it is in the list from now on.
func _begin(m: Missile) -> void:
	_dress(m)
	PortMissileFlight.begin(m, _fight)
	if m.way.has("push"):
		var s: Array = m.way["push"]["speed"]
		m.speed = Vector3(s[0], s[1], s[2])
	elif m.way.has("throw"):                             # Cmd2a way 3: speed and gravity count by the second, the angle is upwards
		var t: Array = m.way["throw"]
		m.thrown = true
		m.speed = Vector3(sin(m.heading) * cos(t[1]), -sin(t[1]), cos(m.heading) * cos(t[1])) * (float(t[0]) / 60)
	while all.any(func(o: Missile) -> bool: return o.place == m.place):
		m.place += 1
	all.append(m)
	PortLightSize.begins(m, self)
	_look(m, looks.get("own", {}).get(str(m.figure), {}).get(str(m.script_), {}))
	noises.begin(m, m.figure, str(m.info["file"]).get_slice(".", 0), m.script_, m.place, int(m.way.get("hit", 1)) != 0)
	_trail(m, "s%d" % m.script_)
	if m.acts:
		_act(m, 0)
	else:
		var own := int(m.way.get("begins", -1)) if m.way else -1      # its own script comes behind its sender's and has the last word
		_play(m, own if own >= 0 or m.way and not m.ordered else m.plays)


## Begins step n of its script: a movement or none, its shapes on or off, and what it leaves now.
func _act(m: Missile, n: int) -> void:
	m.act = n
	m.acted = 0
	var a: Array = m.acts[n]
	if a[0]:
		m.solid = _strikes(m)                             # the bits stay as the movement before has left them (Cmd2f_BodyBits)
		var last: Array = m.info["windows"].get(str(m.now), [])
		if last and last[-1][0] >= AT_LEAVE:
			m.solid = last[-1][1] != 0
		_play(m, int(a[0]))
	if a[2] != null:
		m.solid = a[2] != 0
	for i: float in a[3]:
		m.left = true
		_leave_one(m, int(i), 0)


## One picture of its script: whether this step is over and the next begins.
func _next_act(m: Missile) -> void:
	m.acted += 1
	if m.act < m.acts.size() - 1 and _act_over(m):
		_act(m, m.act + 1)


## Whether the step it is in has lasted as long as its script says.
func _act_over(m: Missile) -> bool:
	var long: float = m.acts[m.act][1]
	return long >= 0 and m.acted >= long or long == -1 and _played(m)


## How long the movements of a figure are: those of its own file and, over them, its set 5.1. Many of these figures are only lights and have no body to pose.
static var _lengths := {}

## How long each movement of a figure's file lasts, in pictures (1/60 s); read once for each file.
func _lengths_of(file: String) -> Dictionary:
	var key := _folder.path_join("moves/" + file)
	if not _lengths.has(key):
		var all := {}
		for name: String in [file, file + "_5_1"]:
			var path := _folder.path_join("moves/%s.json" % name)
			var words := ""
			if not FileAccess.file_exists(path) and FileAccess.file_exists(path + ".gz"):
				words = FileAccess.get_file_as_bytes(path + ".gz").decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
			if not words and not Mods.content.exists(path):
				continue
			var d: Variant = Mods.content.read(path, words)
			if d is Dictionary:
				for k: String in d:
					all[int(k)] = float(d[k]["length"])
		_lengths[key] = all
	return _lengths[key]


## Its movement is over, or it has none.
func _played(m: Missile) -> bool:
	return m.now == 0 or m.time >= m.lengths[m.now]


## Begins movement n of the figure at time 0, on its body as well.
func _play(m: Missile, n: int) -> void:
	if n < 0:
		return
	if m.lengths.has(n):
		m.now = n
		m.time = 0
	if m.mark:
		m.mark.play(n)
	_trail(m, "m%d" % n)


## Cmd32_ActorColour and Cmd23_Motion with bits 6-7 behind the command that makes a figure: its colour, and a movement of its own laid over it. {} = nothing is said.
func _look(m: Missile, look: Dictionary) -> void:
	if look:
		m.look = m.look.merged(look, true)
		if m.mark:
			m.mark.look_so(look, looks.get("laid", {}).get(m.mark.file, {}))


## Another movement of its own is laid over it from now on: the helper of Black Magic Song has a colour for each way.
func lay_over(m: Missile, n: int) -> void:
	_look(m, {over = n})


## Cmd37_Effect: the bands this script of its own, or the one beside this movement, begins between two of its parts.
func _trail(m: Missile, from: String) -> void:
	var all_: Dictionary = _trails.get(str(m.figure), {})
	if not m.mark or not all_:
		return
	if from[0] == "m":
		m.mark.drop_waiting()
		if float(from.substr(1)) in all_.get("off%d" % m.script_, []):      # its script takes them away when this movement begins
			m.mark.end_trails()
	for t: Array in all_.get(from, []):
		m.mark.trail(_folder, _mods, int(t[0]), t[1], t[2], PackedInt64Array(t[3]), t[4], t[5])


## One round of all of them: two pictures, as everything in a fight.
func step(pictures := 2) -> void:
	var fighters: Array = _fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor.shown).map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	still = 0
	miracles.step(pictures)
	for m in all.duplicate() as Array[Missile]:
		for who: PortFighter in m.struck.keys():
			m.struck[who] -= 1
			if m.struck[who] <= 0:
				m.struck.erase(who)
		for half in pictures:
			if m.waits > 0:
				m.waits -= 1
				continue
			if m.state == FLIES:
				if m.stays_with and m.stays_with.shown:          # Cmd2a way 4 in the sender's movement
					m.at = _stay_place(m)
					if m.faces_with:
						m.heading = m.stays_with.heading
				elif m.way.get("follows", 0) and m.target and m.target.shown:      # the same in the figure's own script
					m.at = m.target.at
				if m.way.has("wait") and not m.left and not m.way.has("push") and not m.way.has("throw") and m.age + half >= float(m.way["wait"]) and not m.acts:
					_leave(m)
				if m.act >= m.flies_at and (not m.back or m.back.flies()):
					PortMissileFlight.fly(m, self)
				_turn_with(m)
				_touch(m, fighters)
				if m.back:
					if not m.back.step(m, self):
						_end(m)
				elif (PortFight.picture() or half) and _is_over(m):      # its script runs once in a picture of the original
					m.back = PortMissileBack.open(m, self)
					if not m.back:
						_end(m)
			elif m.end:                                      # Fighters are struck as long as its shapes are on, whatever its script does
				PortMissileFlight.go_on(m, self)
				_turn_with(m)
				_touch(m, fighters)
			else:
				_turn_with(m)
			if m.now:
				m.time += m.pace
			noises.step(m, m.landed + m.met_before, m.state == ENDS)
			noises.moved(m, m.now, m.time)
			if m.acts and m.state == FLIES and not m.back:
				_next_act(m)
		m.age += pictures
		if m.mark:
			m.mark.at = m.at
			m.mark.heading = m.heading
			m.mark.lean = m.lean
			m.mark.step(m.state == FLIES and not _once(m))
		if m.fades > 0:
			m.fades -= 1
			if m.mark:
				m.mark.clear = float(m.fades) / m.fades_from
		if m.goes >= 0:
			m.goes -= 1
			if m.mark:
				m.mark.clear = float(maxi(m.goes, 0)) / m.goes_from
			if m.goes < 0:
				_remove(m)
				continue
		if m.state == ENDS and PortMissileFlight.over(m, self) and (m.end or m.fades <= 0) and not _lingers(m) or m.age > LONGEST and not m.lasts:
			_remove(m)


## Command 2d, kind 9 (Turner_FacePerson, Follow_WorkOut): the turn of somebody, or of the part of his that turn[0] names, and turned further by the three angles turn[1] in its own axes.
## A part he has not = his own turn; the weapon in his hand lies as the part it hangs on. Gives [heading, lean].
func _turn_of(by: PortFighter, turn: Array) -> Array:
	var more := Vector3(turn[1][0], turn[1][1], turn[1][2])
	var n := _part_of(by, turn[0]) if turn[0] else -1
	if n < 0 or n >= by._is.size():
		return [by.heading + more.y, Vector3(more.x, 0, more.z)]
	var a := (by._is[n].basis.orthonormalized() * Basis.from_euler(Vector3(more.x, -more.y, more.z))).get_euler()
	return [-a.y, Vector3(a.x, 0, a.z)]


## The number of a part of his; for the node of a staff, of the part that holds the staff. Below 0 = he has none.
func _part_of(by: PortFighter, part: String) -> int:
	if part == "MagicPoint":
		for thing: int in (by.values.worn if by.values else []):
			if _points.has(str(thing)):
				return by.moves.numbered(_points[str(thing)][0])
		part = "HandBox_R"
	return by.moves.numbered(part)


## One round of a figure that goes on turning with its sender. Its striking shapes hang on its parts, so they turn with it: the turn comes behind the way and before the touch. In the
## original the parts of an actor go in the order fight (800 hex, MissileTouch_Update), way (5000, Mover_Update), turn (6000, Turner_Update): the touch opens the next round and finds both as they stand,
## since matrices are made anew when they are asked for (Shapes_HitShapes).
func _turn_with(m: Missile) -> void:
	if not m.turns or m.back or not m.owner.shown:
		return
	if m.turns.size() > 3 and m.owner.moves.begun == m.of_movement and m.owner.moves.time >= float(m.turns[3]):
		m.turns = []
	else:
		_face(m, _turn_of(m.owner, m.turns))


## Turns it so: what _turn_of() gives.
func _face(m: Missile, so: Array) -> void:
	m.heading = so[0]
	m.lean = so[1]


## How it is turned, as Godot has it (Quat_FromAngles).
static func turned(m: Missile) -> Basis:
	return Basis.from_euler(Vector3(m.lean.x, -m.heading, m.lean.z))


## Its movement still runs or the last of its particles is still seen: all scripts of such figures wait for both before it goes (command 35), but for those that let it
## fade and the two that need only one of them. Without a window there is nothing to be seen and nothing to wait for.
func _lingers(m: Missile) -> bool:
	if not m.mark or m.mark.clear <= 0 or m.figure in ONE_IS_ENOUGH or m.end.has("gone") and not m.end.has("play"):      # command 21 takes it away at once
		return false
	return m.mark.sparkles() or m.mark.runs()


## Whether its shapes strike now: the script of the running movement switches them on and off at fixed times (command 2f).
func _strikes(m: Missile) -> bool:
	var on := m.solid
	for w: Array in m.info["windows"].get(str(m.now), []):
		if w[0] <= m.time:
			on = w[1] != 0
	return on


## Whether a missile's attack is meant for f. whom: 0 the target, 1 the sender, 2 all but him, 4 his side, else the
## other side (side 15 has no friends). Whether it strikes everybody was noted when it was sent, not asked now.
func _aimed(m: Missile, f: PortFighter, whom: int) -> bool:
	var by := m.owner
	if whom in [2, 3, 4] and m.at_all:
		whom = 2
	match whom:
		0: return f == by.target
		1: return f == by
		2: return f != by
		4: return f.side == by.side if by.side != 15 else f == by
	return f.side != by.side if by.side != 15 else f != by


## MissileTouch_HitAll: those the attack may hit, of them those a striking shape touches; they take the hit from the one who shot.
func _touch(m: Missile, fighters: Array) -> void:
	if harmless or not PortFight.picture():              # MissileTouch_Update: once in a picture, as for blows
		return
	var hit := _hit_of(m)
	if not hit or not _strikes(m) or not m.owner.values:
		return
	var whom := int(m.attack.get("target", 3))
	for f: PortFighter in fighters:
		if int(hit["bits"]) & PortFighter.STANDS_ONLY and not f.held_down():
			continue
		if f in m.struck or f.grab or f.passed_through() and not int(hit["bits"]) & PortHarm.ALWAYS:
			continue
		if whom == 1:
			if f != m.owner:
				continue
		elif whom == 0:
			if f != m.target:
				continue
		elif not _aimed(m, f, whom):
			continue
		if not _meets(m, f) or not f.values:
			continue
		m.struck[f] = int(hit["again"])
		var before := f.news.size()
		var met := f.blows.nearest(f, PortBlows.IS_HIT, m.at)[0] if f.blows else f.at as Vector3
		f.take(m.owner, hit, m.attack, false, m.at)
		var d: Dictionary = f.news[before] if f.news.size() > before else {}
		if not d.get("missed", false):                   # Fighter_TakeHit: a miss is no hit for the one who struck, the missile flies on
			m.landed += 1
			m.met_at = met
			m.last_damage = int(d.get("damage", 0))
		if (m.owner.by_hand or f.by_hand) and float(hit.get("m1a", 0)) >= PortFighter.SHORTEST_HALT and not d.get("missed", false):      # Fighter_TakeHit: as for a blow
			still = float(hit["m1a"])
		if d:
			d.from = m.at                                  # MissileTouch_HitAll: the spark goes where his body is nearest to the missile, not to the one who shot
		hits.append([PortFighter.clock, m.owner, f, d.get("damage", 0), m.figure])


## Missile_GetHit: blow n of the attack the owner played.
func _hit_of(m: Missile) -> Dictionary:
	for h: Dictionary in m.attack.get("hits", []):
		if int(h["index"]) == m.blow:
			return h
	return {}


## Fighters_KeepTouchedByMissile: a striking shape of the missile against the shapes of a body that can be hit. The missile's shapes hang on the parts of its figure as its movement
## holds them now and are as large as it says (PortMissileShapes), turned as it is (PortShapeTree).
func _meets(m: Missile, other: PortFighter) -> bool:
	if other.blows and not other.blows.body_on(other.moves.now, other.moves.time):
		return false
	var file := int(m.info["file"])
	var balls: Array = m.info["balls"]
	var whole := Transform3D(turned(m).scaled_local(m.large), Vector3(m.at.x, -m.at.y, -m.at.z) * 0.01)
	var where := PortMissileShapes.at(_folder, file, balls, m.now, m.time, m.played)
	var sizes := PortMissileShapes.sizes(file, balls, m.over, m.now, m.time)
	if not other.blows or not other._is:                 # somebody without a figure: from above, by how wide he is
		for i in balls.size():
			var s: Array = balls[i]
			var part: Transform3D = whole * where.get(s[0], Transform3D.IDENTITY)
			var on := part * (Vector3(s[6], -s[7], -s[8]) * 0.01)
			var half: Vector3 = sizes.get(i, Vector3(s[3], s[4], s[5]))
			if Vector2(other.at.x - on.x * 100, other.at.z + on.z * 100).length() < (half.x if s[2] else maxf(half.x, half.z)) * PortShapeTree.widest(part) + other.wide:
				return true
		return false
	var ours := PortShapeTree.Pose.new()
	ours.parts = PortShapeTree.of_figure(_folder, file, balls)
	ours.kinds = PortShapeTree.STRIKES
	ours.sizes = sizes
	for p: PortShapeTree.Part in ours.parts:
		ours.where.append(whole * where.get(p.name, Transform3D.IDENTITY))
		ours.there.append(true)
	return not PortShapeTree.touch(ours, other.blows.body(other)).is_empty()


## What its script waits for: a hit, the ground, the end of its way; one that does not fly lasts as long as its movement.
func _is_over(m: Missile) -> bool:
	if m.lasts or m.acts and m.act < m.acts.size() - 1 or noises.owes(m):
		return false
	if m.acts and m.acts[m.act][1] >= 0:                      # its script ends with a pause
		return _act_over(m)
	return PortMissileFlight.asked(m, self) >= 0 if m.way.has("push") or m.way.has("throw") else _played(m)


## Its script is one movement and ends with it: the picture stands at the end of it until the script is asked again, in every second round, and does not start over.
func _once(m: Missile) -> bool:
	return not (m.lasts or m.acts or m.back or m.way.has("push") or m.way.has("throw"))


## Cond_Height: how far it is above the floor under it, a whole number. Where there is no floor it is 0, so what leaves the room ends there.
func height_of(m: Missile) -> int:
	return int(PortMissileNames.floor_under(m.owner, m.at, m.over_floor) - m.at.y)


## A helper figure is not needed any more: it strikes nobody from now on and fades (Fighter_RemoveHelper; the second scripts of the links' figures).
func dismiss(m: Missile) -> void:
	if m.state != FLIES:
		return
	m.state = ENDS
	m.solid = false
	m.lasts = false
	m.now = 0
	m.fades = int(FADES)


## The end of its script: what it leaves behind is a missile of its own at the same place, then its last movement.
func _end(m: Missile) -> void:
	if OS.has_environment("TELL"):
		print("   round %d: missile %d ends at %.0f %.0f %.0f after %.0f, %d pictures, %d hits; target at %s" % [PortFighter.clock, m.figure, m.at.x, m.at.y, m.at.z, m.gone, m.age, m.landed, m.target.at if m.target else Vector3.ZERO])
	PortLightSize.arrives(m, self)
	var which := PortMissileFlight.asked(m, self) if not m.back or m.back.flies() else -1
	if which >= 0:
		PortMissileFlight.end(m, self, which)
		return
	m.state = ENDS
	if not m.left:
		_leave(m)
	var last := int(m.way.get("ends_with", -1)) if m.way and not m.back else -1
	if last >= 0 and m.lengths.has(last):
		_play(m, last)
	else:
		m.now = 0


## What it leaves behind: a missile of its own at the same place. One that stays where it is put may do so in the middle of its movement (a wait in its script).
func _leave(m: Missile) -> void:
	m.left = true
	if m.way.has("wait") and not (m.target and m.target.shown):
		return
	for i in (m.way.get("burst", []) as Array).size():
		_leave_one(m, i, int(m.way["burst"][i].get("waits", 0)))


## One of those; waits: pictures until it begins.
func _leave_one(m: Missile, i: int, waits: int) -> void:
	var b: Dictionary = m.way["burst"][i]
	if not b.has("levels") or float(maxi(m.level, 1)) in b["levels"]:
		var put: Dictionary = b.get("put", {})
		if put.get("who", "me") == "target" and not m.target:
			return
		var c := _new(int(b["figure"]), int(b.get("script", 0)), m.owner)
		if not c:
			return
		c.over = int(PortMissileShapes.part("second", m.figure).get(str(m.script_), {}).get(str(i), 0))
		if put.get("who", "me") == "target":
			c.at = m.target.at + PortMissileNames.turned(PortMissileNames.off_of(put), m.heading)
		else:                                            # it is turned wholly as this one is
			c.at = m.at + PortMissileFlight.along(m, PortMissileNames.off_of(put))
			c.lean = m.lean
		if put.has("floor"):
			c.at.y = PortMissileNames.floor_at(m.owner, c.at)
		c.level = m.level
		c.waits = waits
		c.heading = m.heading
		c.target = m.target
		c.attack = m.attack
		c.blow = int(b["blow"]) + (m.blow if int(b["add"]) else 0)
		_begin(c)
		_look(c, looks.get("bursts", {}).get(str(m.figure), {}).get(str(m.script_), {}).get(str(i), {}))


## All in the order of their places, as the original goes through them (Fighters_All).
func in_places() -> Array:
	var row := all.duplicate()
	row.sort_custom(func(a: Missile, b: Missile) -> bool: return a.place < b.place)
	return row


## All of them go at once.
func clear() -> void:
	for m in all.duplicate() as Array[Missile]:
		_remove(m)


## Takes it out of the list and hides its body.
func _remove(m: Missile) -> void:
	noises.gone(m)
	all.erase(m)
	_fight.links.missile_gone(m.owner)
	if m.mark:
		store.give(m.mark)
		m.mark = null                                    # it may be another's soon


## Where a figure that stays with somebody belongs in this round: his feet or the named part, and the offset in the axes of that one (Mover_Follow, Follow_WorkOut).
func _stay_place(m: Missile) -> Vector3:
	return _beside(m.stays_with, m.stays_part, m.stays_off, true)


## Where a node of the sender is, as the game counts; without a name or a figure his feet.
func _node_of(by: PortFighter, node: String) -> Vector3:
	if node == "MagicPoint":                             # a node of the weapon in his hand; the weapon lies on a part of his body as it is
		for thing: int in (by.values.worn if by.values else []):
			var p: Array = _points.get(str(thing), [])
			var k := by.moves.numbered(p[0]) if p else -1
			if k >= 0 and k < by._is.size():
				var w: Vector3 = by._is[k] * (Vector3(p[1], -p[2], -p[3]) * 0.01)
				return Vector3(w.x, -w.y, -w.z) * 100
		node = "HandBox_R"
	var n := by.moves.numbered(node) if node else -1
	if n < 0 or n >= by._is.size():
		return by.at + Vector3(0, -100 if node else 0, 0)
	var p: Vector3 = by._is[n].origin
	return Vector3(p.x, -p.y, -p.z) * 100


## Tells every body which share u (0 to 1) of the time between the last two rounds the picture shows.
func show_between(u: float) -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if not camera:
		return
	for m in all:
		if m.mark:
			m.mark.show_between(u, camera.global_basis)
