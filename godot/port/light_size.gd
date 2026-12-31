class_name PortLightSize
extends RefCounted
## Lights that heal or help are as large as the one they stand on, their striking balls too, and who is reached by a flying one gets a light of his own around him.
## Command d1 in the scripts of these figures (Cmdd1_PartScale) and command 20 in those of the two that fly.

const HEALS := 4043                # figures: the light round one who is healed
const FLIES := 4099                # the light that flies to somebody
const STAY := [HEALS, 4058, 4063]  # stand on somebody from their beginning, all their scripts size them at once
const WIDE := 30.0                 # cm: half the width of a body for which a figure is made
const ROUND_HIM := {1: 1, 2: 2, 3: 4, 4: 5}      # script of FLIES -> movement of HEALS it puts round him; its scripts 5 and 6 put none


static var _bodies: PortBodies     # how wide everybody is


## How large something is that fits him (Cmdd1_PartScale): the size of his part made for that, else half the width of his body against 30; that is the body he walks with, not the wider
## one of fights (PortFighter.wide). Without a body 1.
static func of(who: PortFighter, data: String) -> float:
	var i := who.moves.numbered("AutoScaleAdjust")
	if i >= 0:
		return who.moves.size[i].x
	if not _bodies:
		_bodies = PortBodies.open(data)
	var body: Dictionary = _bodies.of(who.id)
	if not body.has("wide"):
		body = _bodies.creatures.get(who.id, {})
	return float(body.get("wide", WIDE)) / WIDE


## A figure begins with a script of its own: those that stay with somebody take his size.
static func begins(m: PortMissiles.Missile, all: PortMissiles) -> void:
	if m.figure in STAY and m.script_ and m.target:
		fit(m, m.target, all)


## The script of a figure has come to its end: the flying light flashes in his size and leaves one round him, if it has reached him.
static func arrives(m: PortMissiles.Missile, all: PortMissiles) -> void:
	if m.figure != FLIES or m.landed <= 0 or not m.target or not m.target.shown or m.target.defeated:
		return
	fit(m, m.target, all)
	if ROUND_HIM.has(m.script_):
		heals(m, m.target, ROUND_HIM[m.script_], all)


## As large as he is.
static func fit(m: PortMissiles.Missile, on: PortFighter, all: PortMissiles) -> void:
	m.large = Vector3.ONE * of(on, all._folder)
	if m.mark:
		m.mark.large = m.large


## The light round him, which only shows and strikes nobody.
static func heals(m: PortMissiles.Missile, on: PortFighter, movement: int, all: PortMissiles) -> void:
	var h := all.put(m.owner, HEALS, 0, on, Vector3.ZERO, movement, PortFighter.NONE, {})
	if h:
		h.stays_with = on
		h.faces_with = true
		fit(h, on, all)
