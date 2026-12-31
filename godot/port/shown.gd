class_name PortShown
extends Node3D
## What an attack only shows: the glow in the hands while a spell is made, circles on the ground, clouds, falling stones. Each is a figure of its own that the script beside the
## movement makes at a set time. It hits nobody (those that do are missiles.gd) and is not the way of a blade (fight_show.gd).
## Read as rows out of the scripts by tools/export_shown.py (battle/shown.json): Cmd20_Actor, Cmd30_Place, Cmd2a_Walk way 4, Cmd23, Cmd32_ActorColour, Cmd35_LeaveWhen of the game.

const FADES := 12.0                # rounds in which one goes when the movement is left: the number all these scripts have
const NO_NEED := 720.0              # rounds a ball grows when nothing says how long the spell takes; from the scripts of movement 13
const LONGEST := 3600              # rounds; none is there so long. A movement that hangs must not fill the room
enum {MAKER, TARGET, FRIEND, WEAPON, OTHERS = 10}      # at whom one is put; from OTHERS on another figure of the same list

## One such figure.
class One:
	var row: Dictionary            # what the script says of it
	var by: PortFighter            # who made it
	var movement := 0              # of the maker, that made it
	var place := 0                 # its place in the list of that movement
	var at: Vector3:               # where it is, for its noises
		get: return mark.at if mark else Vector3.ZERO
	var waits := 0                 # rounds until it begins: its commands come so many pauses behind the moment
	var mark: PortMark             # what is seen; null in checks without pictures
	var again := false             # its movement begins again and again
	var then: Array = []           # [[time of the maker's movement, movement of its own, again]] still to come
	var over := false              # it goes by itself when its movement is over and its particles are gone
	var fades := -1.0              # rounds left while it goes, -1 = it stays
	var lasts := FADES             # rounds that takes from its beginning
	var held := false              # it goes with the place it was put at
	var turn: Array = []           # how it is turned: [part of its maker, three angles, 1 = in every round] (PortMissiles._turn_of)
	var turns := false             # it is turned anew in every round
	var turns_until := INF         # time of the movement from which on it keeps the turn it has
	var age := 0                   # rounds
	var grows := 0.0               # rounds its ball takes to grow to its full size, 0 = it has none

var all: Array[One] = []           # those that are there
var made := {}                     # figure -> how many so far, for checks
var _sets := {}                    # set of movements -> movement -> rows
var _takes := {}                   # the same -> what a movement says of the figure the one before has made
var _seen := {}                    # fighter -> [movement, time, set] of the round before
var _missiles: PortMissiles        # knows where the parts of a fighter and his weapon are
var _folder := ""                  # data
var _mods: Mods                    # may replace pictures
var _show := false                 # false: nothing is drawn, for checks


## missiles: those of the same fight. show_figures: false in checks.
static func open(folder: String, mods: Mods, missiles: PortMissiles, show_figures: bool) -> PortShown:
	var s := PortShown.new()
	s._folder = folder
	s._mods = mods
	s._missiles = missiles
	s._show = show_figures
	var path := PortKnown.tried(folder.path_join("battle/shown.json"))
	if FileAccess.file_exists(path):
		var d: Dictionary = PortKnown.json(path)
		s._sets = d["sets"]
		s._takes = d["takes"]
	return s


## Adds the files of what movement n of a set shows: file -> how many (missiles.gd, _call_ahead).
func files_of(set_name: String, n: int, files: Dictionary) -> void:
	for r: Dictionary in _sets.get(set_name, {}).get(str(n), []):
		var file := str(int(r["file"]))
		files[file] = files.get(file, 0) + 1


## After a fighter's round: what his movement shows between the time before and now, and what goes because the movement was left.
func watch(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	if not a.blows:
		return
	var from_set: Array = a.lent.get(a.moves.now, ["%d_3_%d" % [PortPeople.file_of(f.id), f.moves], a.moves.now])      # a miracle lent to him has rows of its own
	var was: Array = _seen.get(a, [0, 0.0])
	_seen[a] = [a.moves.now, a.moves.time]
	var number := str(int(from_set[1]))
	var round_again: bool = was[0] == a.moves.now and (a.moves.now == PortSpell.PREPARE or a.moves.wound()) and was[1] > a.moves.time      # it winds back while he prepares, it does not begin anew
	var begun: bool = not round_again and (was[0] != a.moves.now or was[1] > a.moves.time)
	var takes: Dictionary = _takes.get(from_set[0], {}).get(number, {})
	if begun:
		_leave(a, takes)
	if a.defeated or a.hurt:
		return
	var from: float = -INF if begun else minf(was[1], a.moves.time)
	var rows: Array = _sets.get(from_set[0], {}).get(number, [])
	var looks: Dictionary = _missiles.looks.get("shown", {}).get(from_set[0], {}).get(number, {}) if _missiles else {}
	for i in rows.size():
		var t := float(rows[i]["t"])
		if t <= a.moves.time and t > from:
			_make(a, rows[i], i, looks.get(str(i), {}))


## Behind the end of a fight nobody watches his movements any more, but who cheers has left the one before: the light a mage was gathering must not burn beside him until the pages are
## read. In the original the script of the movement that is left lets its figures fade, whoever starts the next one (Fight_AfterScene begins motion 5 for everybody).
func let_go(a: PortFighter) -> void:
	if _seen.has(a) and _seen[a][0] != a.moves.now:
		_seen[a] = [a.moves.now, a.moves.time]
		_leave(a, {})


## The movement is another one: what the last one has shown fades, but the ball of a spell is taken over by the movement that lets it go.
func _leave(a: PortFighter, takes: Dictionary) -> void:
	for o in all:
		if o.by != a or o.movement == a.moves.now and o.age == 0:
			continue
		if takes and o.place == 0 and o.fades < 0:
			o.movement = a.moves.now
			o.then = takes["then"].duplicate()
			o.over = false
			o.turns_until = takes.get("turns_until", takes["left"] if takes["left"] != null else INF)
			o.row = o.row.merged({until = takes["until"], gone = takes["gone"], left = takes["left"], over = takes["over"]}, true)
			takes = {}
		elif (not o.over or o.mark and o.mark._moves.speed == 0) and o.fades < 0:      # one that stands still would never be over
			o.fades = FADES


## One figure of the list. look: the colour its script gives it.
func _make(by: PortFighter, r: Dictionary, place: int, look := {}) -> void:
	made[int(r["figure"])] = made.get(int(r["figure"]), 0) + 1
	var o := One.new()
	o.row = r
	o.by = by
	o.place = place
	o.movement = by.moves.now
	o.waits = int(r["late"])
	o.again = r["again"] != 0
	o.then = r["then"].duplicate()
	o.over = r["over"] != 0 and not o.again and not o.then
	o.held = r["stays"] != 0
	o.turn = r.get("turn", ["", [0, r["angle"], 0], r["stays"]] + ([r["left"]] if r.get("left") != null else []))      # an older file has only the angle
	o.turns = o.turn[2] != 0
	o.turns_until = float(o.turn[3]) if o.turn.size() > 3 else INF
	if _show:
		o.mark = _missiles.store.take(str(int(r["file"])), self)
		if o.mark:
			o.mark.visible = false
			o.mark.large = Vector3(r["size"][0], r["size"][1], r["size"][2])
			if r.has("fits"):
				o.mark.large = Vector3.ONE * PortLightSize.of(by, _folder)
			if r["grows"]:
				o.grows = maxf(_charging(by), 1)
			o.mark.play(int(r["movement"]))
			o.mark._moves.speed = r["speed"]
			o.mark.look_so(look, {})                         # no figure that is only shown has a movement laid over it
			_missiles.noises.begin(o, int(r["figure"]), str(int(r["file"])), 0, place)      # it has no script of its own, only those beside its movements
			_put(o)
			_turn(o)
	all.append(o)


## Rounds until the spell he makes is ready: so long its ball grows.
func _charging(by: PortFighter) -> float:
	return by.spell.need if by.spell.need > 0 else NO_NEED


## Turns it as its script says: as its maker is turned, as a part of his or as the weapon in his hand, and further by angles of its own.
func _turn(o: One) -> void:
	var so := _missiles._turn_of(o.by, o.turn)
	o.mark.heading = so[0]
	o.mark.lean = so[1]


## Puts it where its script says, in the axes of that one or of the part of his that is named.
func _put(o: One) -> void:
	if o.row.has("spot"):                               # a numbered place of the room
		var there: Array = o.by.ground.spots.get(str(int(o.row["spot"])), []) if o.by.ground else []
		if there:
			o.mark.at = Vector3(there[0], there[1], there[2])
			return
	var whom := int(o.row["whom"])
	var off := Vector3(o.row["off"][0], o.row["off"][1], o.row["off"][2])
	if whom >= OTHERS:
		for other in all:
			if other.by == o.by and other.movement == o.movement and other.place == whom - OTHERS and other.mark:
				o.mark.at = other.mark.at + off.rotated(Vector3.UP, other.mark.heading)
		return
	var w: PortFighter = o.by if whom == MAKER or whom == WEAPON else o.by.target
	if not w:
		w = o.by
	o.mark.at = _missiles._beside(w, o.row["node"], off, true)


## One round of all of them.
func step() -> void:
	for o in all.duplicate() as Array[One]:
		if o.waits > 0:
			o.waits -= 1
			continue
		o.age += 1
		var here := is_instance_valid(o.by) and o.by.shown
		var time: float = o.by.moves.time if here and o.by.moves.now == o.movement else INF
		if here and o.by.moves.now == o.movement:
			if o.row["until"] != null and time >= float(o.row["until"]) and o.fades < 0:
				o.lasts = float(o.row.get("fades", FADES))
				o.fades = 0.0 if o.row["gone"] else o.lasts
			if o.row.get("left") != null and time >= float(o.row["left"]):
				o.held = false
			if time >= o.turns_until:
				o.turns = false
			while o.then and time >= float(o.then[0][0]):
				var next: Array = o.then.pop_front()
				o.again = next[2] != 0
				if o.mark:
					o.mark.play(int(next[1]))
					o.mark._moves.speed = next[3] if next.size() > 3 else 1.0      # 0: it stands still in its first pose
			o.over = o.row["over"] != 0 and not o.again and not o.then
		if o.fades > 0:
			o.fades -= 1
		if not here or o.fades == 0 or o.age > LONGEST or not o.mark and (o.over or o.fades >= 0):
			_remove(o)
			continue
		if not o.mark:
			continue
		if o.held:
			_put(o)
		if o.turns:
			_turn(o)
		o.mark.clear = o.fades / o.lasts if o.fades > 0 else 1.0
		o.mark.step(o.again)
		_missiles.noises.moved(o, o.mark._moves.now, o.mark._moves.time)
		if o.over and o.mark.over:
			_remove(o)


## So far (0 to 1) between the last two rounds. eye: how the camera is turned.
func show_between(u: float, eye: Basis) -> void:
	for o in all:
		if o.mark and o.waits <= 0:
			o.mark.visible = true
			if o.grows > 0:
				o.mark.swells = [o.row["grows"][0], clampf((o.age + u) / o.grows, 0, 1) * _full(o)]
			o.mark.show_between(u, eye)


## How large the ball gets: the script has a size for each of the three strengths of a spell.
func _full(o: One) -> float:
	var sizes: Array = o.row["grows"][1]
	return sizes[clampi(o.by.spell.level - 1, 0, sizes.size() - 1)]


## It is gone.
func _remove(o: One) -> void:
	all.erase(o)
	_missiles.noises.gone(o)
	if o.mark:
		_missiles.store.give(o.mark)
		o.mark = null                                    # it may be another's soon
