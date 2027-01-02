class_name PortAutoMind
extends RefCounted
## Auto battle: keeps Jack at it. The battle script he borrows waits and guards between two combos as a companion does; he does not wait so long, and never stands still while he could strike.
## Our own; the original has no auto battle. Companions and opponents are led by their scripts alone.

const SHORT := 20.0                # rounds he stands, guards or walks about before he goes for somebody
const GUARDED := 50.0              # the same while an opponent beside him strikes: then his guard stays a little
const AGAIN := 40.0                # and so many later once more, if nothing came of it
const MOST := 150.0                # then he strikes whatever his script is about: with the way of a wish to his arms he never stands for three seconds
const DAZED := 50.0                # the same while he is confused: his target changes then, and with each change his script begins anew
const BESIDE := 400.0              # an opponent so near can hit him soon
const STRIKES := 2                 # state "attack" in each mode of the four scripts he borrows
const BLOW_OR_SHOT := 108          # sort of attack it is told

var _of: PortBrain                 # his script
var _stands := 0.0                 # rounds without a walk up or a blow
var _next: float = Mods.content.auto_battle.get("delay", SHORT)                 # when he is sent next
var _past := false                 # he strikes past his script: it waits until that is over


## For the script of this fighter.
static func open(of: PortBrain) -> PortAutoMind:
	var m := PortAutoMind.new()
	m._of = of
	return m


## Before each picture of his script; by = the rounds it stands for. A script that has come to a fault begins anew. true = the script waits.
func step(by: float) -> bool:
	if _of.fault:
		_of.fault = false
		_of.interrupt()
	var foe := _whom()
	if _is_busy() or not foe:
		_stands = 0
		_next = Mods.content.auto_battle.get("delay", SHORT)
		return _past and (_of.me.striking or _of.me.plan != PortFighter.NO_PLAN)
	_past = false
	_stands += by
	if _stands >= (DAZED if _of.me.effects.ailment == PortEffects.CONFUSED else Mods.content.auto_battle.get("force", MOST)):
		_strike_now(foe)
	elif _stands >= (maxf(_next, Mods.content.auto_battle.get("guard", GUARDED)) if _is_threatened() else _next):
		_next = _stands + Mods.content.auto_battle.get("retry", AGAIN)
		_send(foe)
	return _past


## He walks up or strikes, or something keeps him from both: a hit, a dodge, an ailment, a link, a spell, a thing he uses.
func _is_busy() -> bool:
	var me := _of.me
	return me.striking or me.plan != PortFighter.NO_PLAN or me.hurt or me.dodging or me.recovers() or me.grab != null or me.link != null or me.uses_thing or me.spell.state \
		or me.returning or me.waits_for_blast or me.effects.holds() or not me.effects.lets(PortEffects.LETS_ATTACK)


## Whom he goes for: his target, else the nearest who can be fought. One of his own side only while he is confused. null = nobody.
func _whom() -> PortFighter:
	if _can_be_struck(_of.me.target) and (_of.me.target.side != _of.me.side or _of.me.effects.at_work() == PortEffects.CONFUSED):
		return _of.me.target
	var best: PortFighter = null
	for f in _of.all:
		if f.side != _of.me.side and _can_be_struck(f) and (not best or PortBrain.apart(_of.me, f) < PortBrain.apart(_of.me, best)):
			best = f
	return best


## May he be fought, and is there something left of him?
static func _can_be_struck(f: PortFighter) -> bool:
	return PortBrain._fair(f) and not f.without_hp()


## Does an opponent beside him strike just now?
func _is_threatened() -> bool:
	return _of.all.any(func(f: PortFighter) -> bool: return f.side != _of.me.side and f.shown and f.striking and PortBrain.apart(_of.me, f) < Mods.content.auto_battle.get("threat", BESIDE))


## His script goes to its state "attack", as if it had chosen that itself. Another target than before is no target lost: for that it would begin anew.
func _send(foe: PortFighter) -> void:
	_of._set_target(foe)
	_of._target_before = _of.me.target
	_of._again = false
	_of._go((_of._word(8) >> 16) - 1, STRIKES)
	_of.handed[0] = BLOW_OR_SHOT
	_of.handed[1] = 0                                    # and nothing behind it
	_of._drop_guard()


## The last means, past the script.
func _strike_now(foe: PortFighter) -> void:
	_of._drop_guard()
	if not _of.me.can_attack():
		return
	_of.interrupt()
	_of._set_target(foe)
	_of._attack(BLOW_OR_SHOT)
	_past = true
