class_name PortMissileNames
## Whom and where a row of battle/missiles.json means. Its words come from tools/missile_rows.py, which reads what the variables of the original's script hold:
## "me" the sender, "target" the one he aims at, "kept" the friend his battle script remembers, "item" one of his side.
## Script_ReadPoint, Cmd30_Place, Cmdd2_FighterList, RememberedFighter of the game.

const PERSON_ENDS := 2000          # numbers of people and creatures are below; missiles and helpers have higher ones


## The one a word means, null = nobody, and then nothing is sent. item: whom this one of several figures is for.
static func who(word: String, by: PortFighter, item: PortFighter, fight: PortFight) -> PortFighter:
	match word:
		"me": return by
		"target": return by.target
		"kept": return friend_of(by, fight)
		"item": return item
	return null


## Whom his help is for. The script of a fighter keeps its enemy as target and only remembers the friend. The player's help goes to the one under the arrow, who is his target for that moment (played.gd).
static func friend_of(by: PortFighter, fight: PortFight) -> PortFighter:
	if fight.played and fight.played.helps(by):
		return fight.played.helps(by)
	var f := by.brain.remembered if by.brain else by.target if by.target and by.target.side == by.side else null
	return f if f and f.shown and not f.defeated else null


## For whom a row sends a figure each: everybody of the sender's side with himself, or one of them by chance. [null] = one figure, for nobody in particular.
static func items(by: PortFighter, r: Dictionary, fight: PortFight) -> Array:
	var each: Variant = r.get("each")
	if each == null:
		return [null]
	var all := []
	for f in fight.fighters:
		var a := f.actor as PortFighter
		if a.shown and not a.defeated and a.id < PERSON_ENDS and (a.side == by.side if by.side != 15 else a == by):
			all.append(a)
	if each == "one":
		return [all[PortHarm.dice(all.size())]] if all else []
	all.reverse()                                        # the script counts down
	return all


## Is the row sent at this level of the big spell, and does nothing forbid it? Some leave out a place of the room the sender stands near to (Cond_Near): `unless` is the place, cm, and
## 1 when the height between them counts. Exactly so far away is still near; a place the room does not have is near to nobody.
static func holds(by: PortFighter, r: Dictionary, fight: PortFight) -> bool:
	if r.has("levels") and not float(maxi(by.spell.level, 1)) in r["levels"]:
		return false
	if r.has("unless"):
		var u: Array = r["unless"]
		if not fight.has_spot(int(u[0])):
			return true
		var off: Vector3 = by.at - fight.spot_of(int(u[0]))[0]
		if u.size() < 3 or not u[2]:
			off.y = 0
		return off.length_squared() > float(u[1]) * float(u[1])
	return true


## Pictures the figure comes later than its moment: `waits` of the row, for each level or for all; else `other`.
static func waits(r: Dictionary, level: int, other: int) -> int:
	var w: Variant = r.get("waits", other)
	return int((w as Dictionary).get(str(maxi(level, 1)), other)) if w is Dictionary else int(w)


## An offset turned with a heading: x to his right, y down, z ahead.
static func turned(off: Vector3, heading: float) -> Vector3:
	return Vector3(off.z * sin(heading) + off.x * cos(heading), off.y, off.z * cos(heading) - off.x * sin(heading))


## The offset a row tells, zero when there is none.
static func off_of(spot: Dictionary) -> Vector3:
	var o: Array = spot.get("off", [0, 0, 0])
	return Vector3(o[0], o[1], o[2])


## The same for something that flies, which asks again and again. spot: the floor it was over last; as long as it still is, nothing is searched.
static func floor_under(by: PortFighter, at: Vector3, spot: PackedInt32Array) -> float:
	var g := by.ground
	if not g:
		return at.y
	var piece := spot[0]
	var face := spot[1]
	var y := g.below(at, spot)
	if y == INF or g._moving or piece != spot[0] or face != spot[1]:      # it was searched for: what lies under him has to be known again
		g.under(by.at)
	return at.y if y == INF else y


## The height of the floor there, or the height given when there is none (Floor_Height). Ground nobody may walk on counts like any other.
static func floor_at(by: PortFighter, at: Vector3) -> float:
	by.ground.under(at)
	var y := by.ground.y if by.ground.piece >= 0 else at.y
	by.ground.under(by.at)
	return y
