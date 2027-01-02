class_name PortHarm
extends RefCounted
## What a blow does to somebody: miss, damage, critical hit, and how he takes it. The numbers only; fighter.gd moves him.
## Fight_WorkOutHit and Fighter_TakeHit of the game; docs/damage.md of radiata-decomp.

const DOWN := 1                    # bits of a blow: throws down, breaks a guard, no flinching, cannot be guarded, hits those whom others pass through, never misses
const BREAKS := 2  # a guard
const NO_FLINCH := 8  # he does not flinch
const NO_GUARD := 16  # cannot be guarded
const ALWAYS := 64  # hits those whom others pass through
const SURE := 128  # never misses
const NOT_BY_WEAPON := 128         # the same bit: what the weapon does besides does not count
const ELEMENTS := [[1.0, 1.0, 1.0, 1.0, 1.0], [1.0, 0.5, 1.0, 1.0, 1.4], [1.0, 1.0, 0.5, 1.4, 1.0], [1.0, 1.0, 1.4, 0.5, 1.0], [1.0, 1.4, 1.0, 1.0, 0.5]]  # row: element of the blow, column: of who is hit; 0 = none. 1.4 times against its opposite, half against its own
const FLINCH := [[8, 18, 28], [6, 14, 22], [5, 12, 19], [5, 12, 18], [5, 11, 16], [4, 9, 14], [3, 7, 11]]      # table 3f3200, by the hits just before: glide in, stay, glide out
const IN_AIR := [0.9, 0.7, 0.6, 0.5, 0.4]      # what is left of the push for one who flies, by the hits in the air before
const HURTS_LITTLE := 0.05         # of all his HP: below that nobody flinches

const CRITICAL := 1.399999976      # times the damage: 1.4 as a float of the console, so 10 become 13
enum {NOTHING, FLINCHES, FALLS, GUARD_BROKEN, BURNT}      # what a blow does to who takes it; burnt: it has set him on fire, he shows that
enum {OPEN, GUARDED, BROKEN}

static var luck := func() -> float: return randf()      # 0 to 1 inclusive; checks put their own in


## Random_Range(0, most) excludes the high endpoint. Godot randf() can return 1.
static func dice(most: int) -> int:
	var count := absi(most)
	return mini(int(luck.call() * count), count - 1) if count else 0


## A number as the console keeps it, a float of 24 bits with the rest cut off: 0.85 becomes a little less.
static func cut(x: float) -> float:
	if x <= 0:
		return x
	var fine := pow(2.0, 23 - floori(log(x) / log(2.0)))
	return floorf(x * fine) / fine


## The nearest float of the console: how a number written in its code or its files is kept.
static func single(x: float) -> float:
	return PackedFloat32Array([x])[0]


## in_row: hits just before, guarded: guarded hits just before; stronger: percent more, for volty attacks. {damage, missed, critical, base: the attack it was worked out from, element}
static func damage(by: PortFightValues, on: PortFightValues, attack: Dictionary, hit: Dictionary, how := OPEN, in_row := 0, guarded := 0, stronger := 0.0) -> Dictionary:
	var out := {damage = 0, missed = false, critical = false, base = 0, element = 0}
	var kind := int(hit["damage"])
	var element := int(attack["element"])
	if element == 5:
		element = by.element
	out.element = clampi(element, 0, 4)                  # whatever kind of damage it is, and also for a miss
	if kind == 3:
		out.damage = int(how != GUARDED and dice(256) < 153)
	elif kind == 4:
		out.damage = int(hit["power"])
	if not kind in [1, 5]:
		return out
	if kind == 1 and int(attack["kind"]) == 0 and not int(hit["bits"]) & SURE:
		var better := by.with_bonus("luk") + int(by.record["level"]) - on.with_bonus("eva") - int(on.record["level"])
		var chance := 100 if better > 0 else 95 if better >= -20 else 90 if better >= -50 else 85 if better >= -100 else 75
		if chance < dice(100):
			out.missed = true
			return out
	var f := maxf(by.attack * 2 - on.defence, 0) * 0.25 if kind == 1 else float(by.attack)
	# every step is a float of the console: six hits before and 50 make 52.999996, so 52 and not 53
	f = cut(f * cut(single(0.98) + cut(single(0.04) * luck.call())))
	f = cut(cut(f + by.extra) * cut(1 + cut(single(0.01) * mini(in_row, 99))))
	f = cut(f * single(hit["power"]))
	out.base = by.attack
	f = cut(f * single(ELEMENTS[out.element][clampi(on.element_worn, 0, 4)]))
	if f <= 2:
		f = dice(2) + 1
	if stronger:
		f = cut(f * cut((100 + stronger) / 100.0))
	var d := int(f)
	match how:
		OPEN:
			out.critical = by.with_bonus("luk") / maxi(int(by.record["level"]), 1) - on.with_bonus("luk") / maxi(int(on.record["level"]), 1) + dice(100) + by.sharp >= 95
		GUARDED:
			d = int(0.99 + [0.1, 0.05][guarded] * d) if guarded < 2 else 0
		BROKEN:
			d = int(0.99 + 0.4 * d)
	out.damage = d
	return out
