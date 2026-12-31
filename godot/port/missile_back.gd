class_name PortMissileBack
extends RefCounted
## The ball that drains: when it has hit, it takes hold of him, comes out above him, flies back to the one who sent it, strikes him, stays with him and strikes once more. That last blow gives him
## as many HP as the first has taken. Script 1 of figure 4134 and Cmdd0_FighterAct (one blow further each time); the numbers stand in `back` of its pattern (export_missiles.py).

const COLOUR_BACK := 3              # the movement of its own that is laid over it for the way back; its script begins with another
enum {CLOSES, HOLDS, FLIES, CLOSES_AGAIN, GIVES}          # what it does, in this order

var _step := CLOSES
var _since := 0                    # pictures since that began
var _way: Dictionary               # of the row
var _from: PortFighter             # who was hit
var _took := 0                     # HP that cost him


## Begins when it has hit. null = this figure does nothing of the kind.
static func open(m: PortMissiles.Missile, all: PortMissiles) -> PortMissileBack:
	if not m.way.has("back") or m.landed <= 0:
		return null
	var b := PortMissileBack.new()
	b._way = m.way["back"]
	b._from = m.target
	b._took = m.last_damage
	m.solid = false
	m.blow += 1
	b._plays(m, all, CLOSES)
	return b


## The next thing it does, with its movement.
func _plays(m: PortMissiles.Missile, all: PortMissiles, what: int) -> void:
	_step = what
	_since = 0
	all._play(m, int(_way["moves"][what]))


## One picture. false = it is over.
func step(m: PortMissiles.Missile, all: PortMissiles) -> bool:
	_since += 1
	match _step:
		CLOSES:
			if all._played(m):
				m.at = _from.at
				m.heading = _from.heading
				m.lean = Vector3.ZERO
				m.met_before = m.landed                  # its hits are counted on, its noises go by them
				m.landed = 0
				m.target = m.owner
				m.solid = true                           # with its second blow already, should the sender stand so near
				_plays(m, all, HOLDS)
		HOLDS:
			m.at = _from.at
			if all._played(m):
				m.at.y -= float(_way["up"])
				m.gone = 0
				m.flown = 0
				m.homed = 0
				m.moves_on = true
				m.speed = Vector3(0, 0, _way["speed"])
				m.heading = _from.heading
				m.lean = Vector3(PI / 2, 0, 0)           # it comes out upwards; then it turns as it did on its way there
				m.way = m.way.duplicate()
				m.way["push"] = {bits = 0, far = 0.0}
				_plays(m, all, FLIES)
				all.lay_over(m, COLOUR_BACK)
		FLIES:
			if not m.owner.shown:
				return false
			if m.landed > 0:
				m.solid = false
				m.blow += 1
				_plays(m, all, CLOSES_AGAIN)
			elif all._is_over(m):
				return false
		CLOSES_AGAIN:
			if not m.owner.shown:
				return false
			if all._played(m):
				m.at = m.owner.at
				_plays(m, all, GIVES)
		GIVES:
			m.at = m.owner.at
			if _since == int(_way["holds"]):
				m.struck.clear()
				m.owner.effects.pain = _took             # what the last blow gives; another blow of his may have come between
				m.solid = true
				PortLightSize.heals(m, m.owner, 1, all)
			return m.owner.shown and (_since <= int(_way["holds"]) or not all._played(m))
	return true


## Does it fly in this moment?
func flies() -> bool:
	return _step == FLIES
