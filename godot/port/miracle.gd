class_name PortMiracle
extends RefCounted
## What a priest's miracle does once it is let go. The game starts a script of the priest then (number +c of the attack, kind 2, of the file loaded for him in a fight):
## it waits 60 pictures, ends if he no longer plays movement 14, shows the miracle's name across the picture, lists whom it is for (Cmdd2_FighterList) and puts a figure on each of them
## as a missile of his, one each picture. Whoever that figure or what it leaves touches takes blow 0 of the miracle's attack: HP, a cure or an ailment.
## The 26 scripts are of one make and read as a pattern by tools/export_miracles.py (battle/miracles.json).

const HIS_SIDE := 1                # kinds of list: his side with himself
const HIS_TARGET := 3              # the target of his blows
const IN_MIND := 4                 # the one his battle script has in mind
const NOT_PEOPLE := 2000           # from this number on: missiles and helpers, never listed

## One miracle that is under way, from its beginning until all have what it gives.
class Running:
	var by: PortFighter  # the priest
	var way: Dictionary  # what battle/miracles.json says of it
	var attack: Dictionary  # gives blow 0
	var left := 0.0                # pictures until it works
	var listed := false  # whom it is for is settled
	var whom: Array = []           # still to get theirs

var let_go := 0                    # how many began, for checks
var worked := 0                    # how many came as far as the list
var put := 0                       # figures put on somebody
var titled: Array[Vector2] = []    # the names that were shown, as places in the picture of all names
var _people := {}  # priest -> his miracles
var _names := {}  # priest -> number of the script -> how far the picture of all names is shifted to show this one
var _missiles: PortMissiles  # its figures are missiles of his
var _fight: PortFight  # the fight
var _cast := {}                    # priest -> how many he had let go when last looked at
var _running: Array[Running] = []  # those under way


## Reads the patterns of the priests' scripts (battle/miracles.json) and tells the missiles what their figures do.
static func open(folder: String, missiles: PortMissiles, fight: PortFight) -> PortMiracle:
	var m := PortMiracle.new()
	m._missiles = missiles
	m._fight = fight
	var path := folder.path_join("battle/miracles.json")
	if FileAccess.file_exists(path):
		var d: Dictionary = PortKnown.json(path)
		m._people = d["people"]
		m._names = PortKnown.json(PortKnown.tried(folder.path_join("battle/miracle_names.json")))      # tools/export_miracle_names.py
	return m


## After a fighter's round: has he just let a miracle go?
func watch(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	if not a.spell or a.spell.cast == _cast.get(a, 0):
		return
	_cast[a] = a.spell.cast
	if not a.spell.miracle or not a.blows:
		return
	var attack: Dictionary = a.blows.attacks.get(a.spell.counted, {})
	var way: Dictionary = _people.get(str(f.id), {}).get(str(int(attack.get("ma", 0))), {})
	if not way:
		return
	var r := Running.new()
	r.by = a
	r.way = way
	r.attack = attack
	r.left = float(way["wait"])
	_running.append(r)
	let_go += 1


## The files of what the miracle he calls will show, for each one it would be for now: file -> how many (missiles.gd, _call_ahead).
func files_ahead(f: PortFight.Fighter, files: Dictionary) -> void:
	var a := f.actor as PortFighter
	if not a.spell.miracle or not a.blows:
		return
	var way: Dictionary = _people.get(str(f.id), {}).get(str(int(a.blows.attacks.get(a.spell.counted, {}).get("ma", 0))), {})
	if way:
		_missiles._files_of(int(way["figure"]), int(way["script"]), _list(a, int(way["list"])).size(), files)


## One round: two pictures.
func step(pictures := 2) -> void:
	for r in _running.duplicate() as Array[Running]:
		for picture in pictures:
			if r.listed:
				if r.whom:
					_put(r, r.whom.pop_back())
				continue
			r.left -= 1
			if r.left > 0:
				continue
			if r.by.moves.now != PortSpell.LET_GO or r.by.defeated:
				r.whom = []
				r.listed = true
				continue
			r.listed = true
			r.whom = _list(r.by, int(r.way["list"]))
			worked += 1
			_tell(r)
		if r.listed and not r.whom:
			_running.erase(r)


## The title: the figure that shows the names of links too, across the picture and not in the room. Without a known name there is none.
func _tell(r: Running) -> void:
	var at: Array = _names.get(str(r.by.id), {}).get(str(int(r.attack.get("ma", 0))), [])
	if not at or int(r.way["glow"]) == 0:
		return
	titled.append(Vector2(at[0], at[1]))
	if _fight.signs:
		_fight.signs.title(int(r.way["glow_movement"]), titled[-1])


## Cmdd2_FighterList, making a list: only people and creatures who live.
func _list(by: PortFighter, kind: int) -> Array:
	var all: Array = []
	match kind:
		HIS_SIDE:
			for f in _fight.fighters:
				var a := f.actor as PortFighter
				if a.shown and (a.side == by.side if by.side != 15 else a == by):
					all.append(a)
		HIS_TARGET:
			all.append(by.target)
		IN_MIND:
			all.append(by.brain.remembered if by.brain else null)
	return all.filter(func(a: PortFighter) -> bool: return a != null and not a.defeated and a.id < NOT_PEOPLE)


## Puts the miracle's figure on one of those it is for, as a missile of the priest carrying the miracle's attack.
func _put(r: Running, on: PortFighter) -> void:
	if not on.shown:
		return
	var o: Array = r.way["offset"]
	if _missiles.put(r.by, int(r.way["figure"]), int(r.way["script"]), on, Vector3(o[0], o[1], o[2]), int(r.way["movement"]), int(r.way["blow"]), r.attack):
		put += 1
