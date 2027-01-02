class_name PortEffects
extends RefCounted
## What is at work on somebody in a fight: his ailment, what he wears and can (percents of all kinds), and what hits, things and commands give him for a time.
## Effect_Start and the EffectOf classes, Ailment_Works, the ailments with their tables, Fighter_LoseHp of the game; the list is docs/effects.md of radiata-decomp.
## What things and abilities add to ATK, DEF, EVA, LUK and HP is not here: that belongs to the record, also outside of fights.

enum {WELL, PARALYZED, CONFUSED, FROZEN, BLAZING, PETRIFIED, POISONED, BOUND, BLIND, CURSED, DEFEATED}
enum {FROM_HIT, FROM_STRIKER, WORN, WEAPON = 5, THING = 9, COMMAND = 11, ABILITY = 12, HIMSELF = 14}      # where an effect comes from: the upper bits of its number

const FOREVER := INF  # no end
const LENGTH := [0.0, 900.0, 1200.0, 1800.0, 900.0, 1800.0, INF, 1200.0, 1800.0, 900.0, INF]  # rounds each ailment lasts, in the order of the first list above
## Rounds the first movement of the sign takes. The ailment is at work from the second round after it (step 2 of Paralyze_Update, Confuse_Update, Freeze_Update and so on).
const OPENS := {PARALYZED: 29.0, CONFUSED: 25.0, FROZEN: 13.0, PETRIFIED: 17.0, POISONED: 38.0, BOUND: 24.0, CURSED: 40.0}
const OPENED := 2.0                # rounds of these two steps alone, for who has brought his ailment along: his sign has no opening
const SHAKE_OFF := {FROZEN: 90.0, BOUND: 60.0}      # so much working of stick and buttons frees him
const HOLDS := [FROZEN, PETRIFIED, BOUND]  # he cannot move at all in these
const LETS_ATTACK := [1, 1, 1, 0, 1, 0, 1, 0, 1, 0, 0]  # 1 = may do so with this ailment
const LETS_GUARD := [1, 1, 1, 0, 0, 0, 1, 0, 1, 1, 0]  # the same for guarding
const LETS_COMMAND := [1, 1, 0, 0, 1, 0, 1, 1, 1, 1, 0]  # for giving commands
const LETS_SPEAK := [1, 1, 0, 0, 1, 0, 1, 1, 1, 1, 1]
const LETS_USE := [1, 1, 0, 0, 1, 0, 1, 0, 1, 1, 0]  # for using things
const ENDS_WHEN_HIT := [0, 0, 1, 1, 1, 1, 0, 1, 1, 0, 0]  # a hit can end it
const ENDS_WITH_FIGHT := [0, 0, 1, 1, 1, 1, 0, 1, 0, 0, 0]  # does not go with him out of the fight
const WORST_FIRST := [0, 3, 8, 9, 6, 10, 5, 4, 2, 7, 1]  # rank: a new one only replaces one of lower rank
const SHAKES := 180.0              # so long it has to last before a hit that does not throw him down may end it
const NEEDED := 91                 # of the roll
const SURELY := -1.0               # strengths: takes hold in any case; and has no end
const SURELY_FOREVER := -2.0  # both
const NOTHING_LEFT := 9990         # is taken off a number so that it counts as nothing
const POISON_EVERY := 180.0  # rounds from one loss of HP to the next
const BLAZE_EVERY := 60.0  # the same for fire
const SMARTS_EVERY := 180.0  # rounds until he shows that it hurts
const FOR_A_TIME := [25, 26, 27, 28, 29, 31, 32, 57, 88, 89, 108, 113]  # effects that end by themselves
const RAISES := {25: "atk", 26: "atk", 27: "atk", 28: "eva", 29: "eva", 31: "def", 32: "luk", 88: "def", 113: "luk", 108: "hp"}  # effect -> the number it changes
const BERSERK := 25                # more ATK, but his blows meet his own side as well
const SHARES := [27, 29, 88]       # of these the value is percent of his own number
const NO_AILMENT := 61  # effect: nothing takes hold of him
const NOT_IN_LINK := [26, 27, 28, 29, 31, 32, 57, 61, 88, 89]      # effects of hits and commands that do nothing to a member of a link
const LOST_IN_LINK := [26, 27, 28, 29, 31, 32, 88, 108]  # raises that end when he joins one (table 3f3770)
const HOLDS_FAST := 84             # effect: whom he has hit moves at half speed for so long; it runs on the one who struck
const HEALS := 55                  # effect: HP every second
const BY_HIMSELF := -1             # in _heal_clocks: what he has started on himself
const BY_ABILITY := -2             # and his ability or that of his link
const CURES_AFTER := 54            # effect: rounds until an ailment goes by itself
const LAST_ONE_COUNTS := 94        # barrier: is not added up
const HEALS_AFTER := 118           # effect: an ailment he brings out of the fight goes behind it
const NO_AIM := 93                 # effect: nobody can aim at him

static var unknown := {}           # effects met that do nothing here yet -> how often
static var _abilities := {}  # number -> name and effects
static var _ability_source: Variant  # retain local overrides until the source data changes

const SAVED_SEEN := 55             # rounds until the HP kept by luck is shown
const BETTER := 1                  # what helped him: he is well again or has more HP
const STRONGER := 2                # his values are up
const STOLEN := 4                  # something was stolen

var felt := 0
var me: PortFighter  # whose effects these are
var ailment := 0  # one of the first list, 0 = well
var lasted := 0.0  # rounds it has lasted
var left := 0.0  # rounds until it ends
var _opening := 0.0                # rounds until the ailment is at work: its sign has to appear first
var immune := false  # the order of the fight lets no ailment take hold
var pain := -1                     # HP the last blow of his took: what Black Magic Song gives
var deadly := {}                   # whom this combo may kill at once -> attack
var _shaken := 0.0  # how much he has worked to get free
var _own := {}                     # effect -> sum of what is worn and of the ability
var _himself := {}                 # effect -> value: what he has started on himself (source 14, lasting.gd); it stays until his own script ends it
var _slow_heal_in := 0             # EffectOf_SlowHeal_Tick schedules from the first dose.
var _for_a_time: Array = []        # [effect, value, rounds left, what it has added to the numbers]
var _shared := {}                  # effect -> what the abilities of the others in a link add to _own
var _shared_raise := {}            # name of a number -> what they add to it
var _shared_by := {}               # the same, effect -> name -> number
var _bare := false                 # see begin()
var _barrier := -1  # kind of attack that does not touch him, -1 = none
var _next := [0.0, 0.0]            # until it hurts again, and until he shows it
var _began_with := 0               # the ability whose effect is in _own
var _cures_in := -1.0  # rounds until something he wears cures him, -1 = nothing does
var _heal_clocks := {}             # what gives HP each second -> rounds until its next dose; each has a second of its own


## Selects the active folder. PortKnown caches the table by path.
static func read(folder: String) -> void:
	PortGrab.folder = folder
	var trade: Variant = PortKnown.json(folder.path_join("scripts/trade.json"))
	if not is_same(_ability_source, trade) or not _abilities:
		_ability_source = trade
		_abilities = trade.get("abilities", {}) if trade is Dictionary else {}


## What he wears, and his ability, which his copies share as long as he is there himself (Effect_AddAbility, Fighter_HasEffect); ail: what the order of the fight says, 15 = none takes hold. kept: the ailment he brings along. bare: a copy that has neither (PortFight.is_bare).
func begin(who: PortFighter, ail := 0, kept := 0, bare := false) -> void:
	me = who
	_began_with = int(who.values.record.get("ability", 0))
	immune = ail == 15
	_bare = bare
	for n: int in me.values.worn if not bare else []:
		var t := me.values.data.thing(n)
		if t and int(t["effect"]) >> 12 == WORN:
			_have(int(t["effect"]) & 0xfff, t["whole"], t["value"])
	var of: Array = _abilities.get(str(int(me.values.record.get("ability", 0))), [])
	var level := clampi(int(me.values.record.get("ability_level", 0)), 0, 5)
	if of and level and not bare:                     # people have one entry of effects for all their copies (Fighter_HasEffect): beside the person himself a copy has his ability too, alone it is bare
		_have(int(of[0]), _of_level(of, level), _of_level(of, level))
	me.values.sharp = int(much(111))
	if ail > 0 and ail < DEFEATED and possible(ail):
		kept = ail
	if kept > 0 and kept < DEFEATED:
		_take(kept, LENGTH[kept])
		_opening = minf(_opening, OPENED)


## Does an ability bring this effect, his own or one a link shares with him? (Fighter_HasEffectFrom, source 12)
func by_ability(effect: int) -> bool:
	var of: Array = _abilities.get(str(int(me.values.record.get("ability", 0))), [])
	return _shared.has(effect) or not _bare and not of.is_empty() and int(of[0]) == effect and int(me.values.record.get("ability_level", 0)) > 0


## What an ability gives at a level (1 to 5): a number, only the time of effect 54 stands there as the bits of a fraction.
static func _of_level(of: Array, level: int) -> float:
	return PackedInt32Array([int(of[level])]).to_byte_array().decode_float(0) if int(of[0]) == CURES_AFTER else float(of[level])


## Link_Update, step 2: as long as a link lasts he has the abilities of all its members, each once and at the highest level (all: [number, level] of each).
## What his own one gives already is not given twice. Those that raise a number raise it as commands do; his HP stay as they are. With Berserker all of them strike their own side, too.
func share_abilities(all: Array) -> void:
	keep_to_himself()
	var best := {int(me.values.record.get("ability", 0)): clampi(int(me.values.record.get("ability_level", 0)), 0, 5)}
	var own := best.duplicate()
	for a: Array in all:
		best[int(a[0])] = maxi(best.get(int(a[0]), 0), clampi(int(a[1]), 0, 5))
	for n: int in best:
		var of: Array = _abilities.get(str(n), [])
		if not of or best[n] <= own.get(n, 0):
			continue
		var by := _of_level(of, best[n]) - (_of_level(of, own[n]) if own.get(n, 0) else 0.0)
		var effect := int(of[0])
		var raises: Array = [RAISES[effect]] if RAISES.has(effect) else _raises_all(effect)
		for name: String in raises:
			_shared_raise[name] = _shared_raise.get(name, 0) + int(by)
			var adds: Dictionary = _shared_by.get_or_add(effect, {})
			adds[name] = adds.get(name, 0) + int(by)          # two abilities may have the same effect (4 and 32)
		if not raises or effect == BERSERK:
			_shared[effect] = _shared.get(effect, 0.0) + by
			_own[effect] = _own.get(effect, 0.0) + by
	_abilities_anew()
	_count(_shared_raise, 1)
	me.values.sharp = int(much(111))


## The numbers an effect for all of them raises now: King of Day and King of Night only at their hours (EffectOf_DayNight_Start), Tri-emblem always and the HP as well.
func _raises_all(effect: int) -> Array:
	if effect == PortBonus.ALL:
		return PortBonus.FOUR + ["hp"]
	if not effect in [PortBonus.DAY, PortBonus.DAY + 1] or not me.links or not me.links.state:
		return []
	var one := PortBonus.sums({}, [[effect, 1]], me.links.state.clock)
	return PortBonus.FOUR if one.atk else []


## Link_LeaveMember: only his own ability is left.
func keep_to_himself() -> void:
	_count(_shared_raise, -1)
	_shared_raise = {}
	_shared_by = {}
	for effect: int in _shared:
		_own[effect] = _own.get(effect, 0.0) - _shared[effect]
		if is_zero_approx(_own[effect]):
			_own.erase(effect)
	_shared = {}
	_abilities_anew()
	me.values.sharp = int(much(111))


## He wears something else, or has chosen another ability; what works for a time goes on.
## A newly chosen ability ends the same effect from a hit, a thing used, a command or a link (Effect_Start); what is worn does not.
func renew() -> void:
	var ill := [ailment, lasted, left]
	var ability := int(me.values.record.get("ability", 0))
	var link: Dictionary = me.link.raised[me][1] if me.link and me.link.raised.has(me) else {}      # what the link itself gives him
	if ability != _began_with and _abilities.get(str(ability), []):
		var same := int(_abilities[str(ability)][0])
		_abilities_anew()
		_drop(same)
		_shared.erase(same)
		link.erase(same)
		_count(_shared_by.get(same, {}), -1)
		for name: String in _shared_by.get(same, {}):
			_shared_raise[name] -= _shared_by[same][name]
		_shared_by.erase(same)
	_own.clear()
	_barrier = -1
	begin(me, 15 if immune else 0, 0, _bare)
	for more: Dictionary in [_shared, link]:             # a link goes on; at its end both are taken off again (links.gd _let_go, keep_to_himself)
		for effect: int in more:
			_own[effect] = _own.get(effect, 0.0) + more[effect]
	me.values.sharp = int(much(111))
	ailment = ill[0]
	lasted = ill[1]
	left = ill[2]
	_count({}, 1)


## Adds one effect of what he wears or can. whole and share are its two numbers; effect 63 uses the fraction, all others the whole number. A barrier is not added up, the last one counts.
func _have(effect: int, whole: float, share: float) -> void:
	var value := share if effect == 63 else whole
	_own[effect] = value if effect == LAST_ONE_COUNTS else _own.get(effect, 0.0) + value
	if effect == LAST_ONE_COUNTS:
		_barrier = int(value)


## Sum of an effect: for good and for a time.
func much(effect: int) -> float:
	var sum: float = _own.get(effect, 0.0) + _himself.get(effect, 0.0)
	for e: Array in _for_a_time:
		if e[0] == effect:
			sum += e[1]
	return sum


## Is this effect at work at all?
func has(effect: int) -> bool:
	return _own.has(effect) or _himself.has(effect) or _for_a_time.any(func(e: Array) -> bool: return e[0] == effect)


## A chance in percent; without one no dice are thrown.
func lucky(effect: int) -> bool:
	var share := much(effect)
	return share > 0 and PortHarm.dice(100) < share


## Percent of a price in the gauge that is saved.
func price(of: int) -> int:
	return int(0.99 + of * (100 - minf(much(112), 100)) / 100.0) if much(112) else of


## A barrier against this kind of attack: only attacks of the kind it names still work (0 blow, 1 shot ... 9 a Crystal Ball that breaks).
func stops(kind: int) -> bool:
	var only: int = _himself.get(LAST_ONE_COUNTS, _barrier)
	return only >= 0 and kind != only


## He starts an effect on himself, as his own script orders (Effect_Start with source 14). The same one from a hit, a thing or a command ends.
func start_own(effect: int, value: int) -> void:
	_drop(effect)
	_himself[effect] = float(value)
	if effect == NO_AIM:                                 # whoever aims at him has to look for somebody else
		me.lose_from_sight()


## A scene script orders an effect in the fight (Cmdd5_Effect): number with its source, and its last word, a whole number for some effects and a fraction for others.
## Nobody is told what came of it, so he does not call out that he feels better.
func ordered(number: int, word: int, by: PortFighter) -> void:
	var was := felt
	start([number, PortScripts.signed(word), PortScripts.real(word)], by)
	felt = was


## His own script ends what it has started; the same effect from elsewhere goes on (Effect_End with that source).
func end_own(effect: int) -> void:
	_himself.erase(effect)


## He is frozen, petrified or bound, and stiff by now: not while the ice, the stone or the ropes still appear (Ailment_HoldStill).
func holds() -> bool:
	return at_work() in HOLDS


## His ailment once it is at work, 0 while its sign still appears (Fighter_ActiveAilment). How he stands and walks, half speed, the target by chance, the turned stick and the
## loss of HP by poison ask for it; what he may do and how long it lasts go by the ailment itself from the first round on. Fire works at once.
func at_work() -> int:
	return ailment if lasted >= _opening else WELL


## Asks one of the LETS tables for his ailment.
func lets(table: Array) -> bool:
	return table[ailment] == 1


## Do his blows meet everybody? Confused only once that is at work (Touch_HitAll).
func strikes_all() -> bool:
	return at_work() == CONFUSED or has(BERSERK)


## The same for a missile he sends: it goes by the ailment itself, also in its opening, and keeps that for its whole flight (Missile_Start 203ad600).
func shoots_all() -> bool:
	return ailment == CONFUSED or has(BERSERK)


# --- ailments

## Can this ailment take hold of him at all? Not when he is immune, nor when what he wears or his own resistance reaches 100 percent.
func possible(which: int) -> bool:
	if which != DEFEATED and (immune or has(NO_AILMENT) or much(97 + which) + much(107) >= 100):
		return false
	return me.values.resist.is_empty() or me.values.resist[which - 1] < 100


## Ailment_Works. Rolls whether this ailment of `by` takes hold, strength 1.0 = up to 99 of the 91 needed. DEFEATED = death at once: only what he wears helps against it.
## In a link that has begun its work half of what got this far still fails.
func works(by: PortFighter, which: int, strength: float) -> bool:
	if which != DEFEATED:
		if immune or has(NO_AILMENT):
			return false
		var share := much(97 + which) + much(107)
		if share > 0 and PortHarm.dice(100) < share:
			return false
		if int(strength * PortHarm.dice(100)) + (by.values.ailing if by else 0) - me.values.resistance < NEEDED:
			return false
	var worn: int = me.values.resist[which - 1] if me.values.resist else 0
	if worn > 0 and PortHarm.dice(100) < worn:
		return false
	return not (me.link and me.link.taken_in and PortHarm.dice(2) == 0)


## Effects 1 to 9. true = it has taken hold just now; what he has already does not begin anew.
func fall_ill(which: int, strength: float, by: PortFighter = null) -> bool:
	if which == ailment or ailment in [PETRIFIED, DEFEATED] or me.defeated:
		return false
	if strength >= 0 and not works(by, which, strength):
		return false
	cure()
	_take(which, FOREVER if strength == SURELY_FOREVER else LENGTH[which])
	if LETS_SPEAK[which]:
		me.calls_out(PortCalls.ILL_FROM + which)
	return true


## A leader who turns to stone or is defeated: all of his side, he too, drop all orders (Leader_StopFollowers, called by Petrify_Update and Defeated_Begin).
## Only people, no creatures; somebody of no side has nobody but himself (Fighters_OfSide, Fighters_KeepPeople).
func _stop_followers() -> void:
	if not me.leads:
		return
	for f: PortFighter in me.around:
		if f.side == me.side and (f == me or me.side != 15) and f.id < 2000 and f.orders:
			f.orders.done(-1)


## He has it from now on, for `time` rounds. Blind: his evasion and luck count as nothing. Stone: whoever follows him drops his orders.
func _take(which: int, time: float) -> void:
	ailment = which
	lasted = 0
	left = time
	_shaken = 0
	_opening = OPENS[which] + OPENED if OPENS.has(which) else 0.0
	_next = [POISON_EVERY if which == POISONED else BLAZE_EVERY, SMARTS_EVERY]
	_cures_in = -1.0                                      # another ailment begins the time again
	_note()
	match which:
		BLIND:
			me.values.bonus["eva"] = me.values.bonus.get("eva", 0) - NOTHING_LEFT
			me.values.bonus["luk"] = me.values.bonus.get("luk", 0) - NOTHING_LEFT
			me.values.reckon()
		PETRIFIED:
			_stop_followers()


## Into his record, so that it can go with him out of the fight.
func _note() -> void:
	if me.values.record.has("ailment"):
		me.values.record["ailment"] = ailment


## Takes the ailment away and gives back what it took from his numbers. Defeat is not cured here.
func cure() -> void:
	if ailment == BLIND:
		me.values.bonus["eva"] += NOTHING_LEFT
		me.values.bonus["luk"] += NOTHING_LEFT
		me.values.reckon()
	if ailment == CONFUSED:
		_sees_clearly()
	me.rests = false
	me.numb = false
	if ailment != DEFEATED:
		var held := holds()
		ailment = WELL
		_note()
		if held:
			me.be_freed()


## Confuse_End: whoever still aims at one of his own side lets go of him; led by a script he gets the nearest enemy.
func _sees_clearly() -> void:
	if not me.target or me.side == 15 or me.target.side != me.side:
		return
	me.target = null
	if not me.brain or me.by_hand or me.link:
		return
	var near := INF
	for f in me.around:
		if f.side != me.side and f.shown and not f.defeated and f.state() != 10 and not f.grab and not f.returning and f.aimable() and f.at.distance_to(me.at) < near:
			near = f.at.distance_to(me.at)
			me.target = f


## Whoever is confused aims at somebody by chance, friends too. lying: also at who lies, as the one whom the player leads does (Fighters_ForConfused).
func anybody(lying := false) -> PortFighter:
	var all := me.around.filter(func(f: PortFighter) -> bool: return f != me and f.shown and not f.defeated and (lying or f.state() != 10) and not f.grab and f.aimable())
	return all[PortHarm.dice(all.size())] if all else null


## A blow ends some of them: always when it throws him down, else in one of four cases once it has lasted three seconds.
func shaken_by(falls: bool, blast: bool) -> void:
	if ENDS_WHEN_HIT[ailment] and (falls or not blast and lasted >= SHAKES and PortHarm.dice(100) < 25):
		cure()


## Stick and buttons worked in this round. true = it helps against what he has, and he is not free yet (EffectOf_Ailment_IsOver).
func shake(by: float) -> bool:
	if not SHAKE_OFF.has(ailment):
		return false
	_shaken += by
	if _shaken >= SHAKE_OFF[ailment]:
		cure()
		return false
	return true


# --- what happens once, and what lasts for a time

## Effect_Start. order: number with its source, value as whole number, value as fraction. dealt: HP the blow has taken. true = an ailment has taken hold.
func start(order: Array, by: PortFighter = null, dealt := 0, attack := 0) -> bool:
	var had := [int(me.values.record["hp"]), ailment]
	var ill := _start(order, by, dealt, attack)
	if int(order[0]) & 0xfff in FOR_A_TIME:
		pass                                             # said where it begins
	elif int(me.values.record["hp"]) > had[0] or had[1] and not ailment:
		felt |= BETTER
	return ill


## What the hit or the thing has done for him, said once.
func say_felt(by: PortFighter) -> void:
	if felt & BETTER:
		if by != me:
			me.calls_out(PortCalls.THANKS)
	elif felt & STRONGER:
		me.calls_out(PortCalls.STRONGER)
	felt = 0


## Begins one effect. order: [number, with who gets it in its upper bits; how much; chance or time], dealt: HP the blow took. true = he has fallen ill by it.
func _start(order: Array, by: PortFighter, dealt: int, attack: int) -> bool:
	var effect := int(order[0]) & 0xfff
	var from := int(order[0]) >> 12
	var value := int(order[1])
	var most := me.values.most_hp()
	if me.link and effect in NOT_IN_LINK and from in ([THING, COMMAND] if effect == NO_AILMENT else [FROM_HIT, COMMAND]):
		return false
	if from == FROM_STRIKER and effect == 24:
		if by:
			by.effects.gain(int(dealt * value / 100.0))
		return false
	if effect >= PARALYZED and effect <= CURSED:
		return fall_ill(effect, order[2], by)
	if from == HIMSELF:
		start_own(effect, value)
		return false
	if effect in FOR_A_TIME:
		_begin(effect, value, from)
		if effect != 89:
			felt |= STRONGER
		return false
	match effect:
		10, 11, 12, 13, 14, 15, 16, 17, 18:
			if ailment == effect - 9:
				cure()
		19:
			cure()
		20:
			if by and works(by, DEFEATED, 0.0):
				by.effects.deadly[me] = maxi(by.effects.deadly.get(me, 0), attack)
		21:
			if from == FROM_STRIKER:
				if PortTheft.tries(by, me, order[2]):
					felt |= STOLEN
		22:
			gain(value)
		23:
			gain(most * value / 100)
		61:
			_drop(NO_AILMENT)
			_for_a_time.append([NO_AILMENT, 1.0, float(value >> 16 & 0xffff if from == COMMAND or from == FROM_HIT else value), {}, null, from])
		56:
			_drop(56)
			_slow_heal_in = 0
			_for_a_time.append([56, 1.0, float(value), {}])
		HOLDS_FAST:
			if by and from == FROM_STRIKER:
				by.effects._holds_fast(me, value)
		83:
			if by and from == FROM_STRIKER and PortHarm.dice(100) < value:
				PortGrab.begin(by, me)
		90:                                              # 0 counts and is shown; -1 = no blow yet
			if by and by.effects.pain >= 0:
				gain(by.effects.pain)
		91:                                              # one of this thing for his bag; only what is given to the leader is kept
			if me.links and me.links.state and me.side == 0 and me.id == me.links.state.leads:
				PortBag.add(me.links.state, me.links.data, me.id, int(order[1]), 1)
		92:
			gain(most * value / 100)
			me.volty.add(value)
		95:
			me.volty.add(value)
		_:
			unknown[effect] = unknown.get(effect, 0) + 1
	return false


## His blow holds somebody fast for so many rounds, 0 = for the whole fight (EffectOf_84_Start). One at a time.
func _holds_fast(whom: PortFighter, rounds: int) -> void:
	_drop(HOLDS_FAST)
	_for_a_time.append([HOLDS_FAST, 1.0, float(rounds) if rounds else FOREVER, {}, whom])


## That ends (Grab_End).
func frees() -> void:
	_drop(HOLDS_FAST)


## His movements run at half speed: he is paralyzed, or somebody holds him fast (Motion_SpeedOf).
func slow() -> bool:
	return at_work() == PARALYZED or me.around.any(func(f: PortFighter) -> bool:
		return not f.defeated and f.effects._for_a_time.any(func(e: Array) -> bool: return e[0] == HOLDS_FAST and e[4] == me))


## Link_Begin: the raises of his numbers that hits, spells, things and commands gave him end.
func lose_raises() -> void:
	for effect: int in LOST_IN_LINK:
		_drop(effect)


## The same effect from another thing, command or hit ends first.
func _begin(effect: int, value: int, from := FROM_HIT) -> void:
	_drop(effect)
	var by := value & 0xffff
	if by >= 0x8000:
		by -= 0x10000
	var time := float(value >> 16 & 0xffff)
	var added := {}
	if effect == 89:
		added["def"] = -NOTHING_LEFT
	elif RAISES.has(effect):
		var name: String = RAISES[effect]
		added[name] = by * int(me.values.record.get(name, 0)) / 100 if effect in SHARES else by
	_for_a_time.append([effect, float(by), time if time > 0 else FOREVER, added, null, from])
	_count(added, 1)


## Fighter_EndEffects for one source, as COMMAND: all that runs for a time and came from there ends.
func end_from(source: int) -> void:
	for e: Array in _for_a_time.duplicate():
		if e.size() > 5 and e[5] == source:
			_for_a_time.erase(e)
			_count(e[3], -1)


## Ends an effect that runs for a time, with what it had added.
func _drop(effect: int) -> void:
	for e: Array in _for_a_time.duplicate():
		if e[0] == effect:
			_for_a_time.erase(e)
			_count(e[3], -1)


## Adds (way 1) or takes away (-1) what an effect gives to his numbers, and works out attack and defence anew. When the most HP sink, the HP sink with them; when they
## rise, the HP stay (EffectOf_StatPlus_Start, _Undo). With more than his most a companion finds no state in his script and stands still.
func _count(added: Dictionary, way: int) -> void:
	for k: String in added:
		var by := way * int(added[k])
		me.values.bonus[k] = me.values.bonus.get(k, 0) + by
		if k == "hp" and by < 0:
			me.values.record["hp"] = clampi(int(me.values.record["hp"]), 0, me.values.most_hp())
	me.values.bare = _for_a_time.any(func(e: Array) -> bool: return e[0] == 89)
	if added:
		me.values.reckon()


## Gives HP, 9999 at a time and never beyond the most he can have, and shows the number, also a 0 and also when he had them all (Fighter_GainHp). Nothing for the defeated.
## wait: rounds until the number is seen.
func gain(points: int, wait := 0) -> void:
	if me.defeated or points < 0:
		return
	points = mini(points, 9999)
	me.values.record["hp"] = mini(int(me.values.record["hp"]) + points, me.values.most_hp())
	_tell_gain(points, wait)


## The number of HP gained, so many rounds from now.
func _tell_gain(points: int, wait: int) -> void:
	me.news.append({damage = points, missed = false, critical = false, how = 0, gain = true, wait = wait})


## Fighter_LoseHp. to_kill: at once, whatever he has. true = that was all; false also for who had none any more: nobody is defeated twice.
func lose(points: int, to_kill := false) -> bool:
	var had := int(me.values.record["hp"])
	if had <= 0:
		return false
	if me.unhurt:
		points = 0
	if points:
		var noted := PortFightNotes.about(me)
		if noted:
			noted.lost_hp = true
	var now := maxi(had - (points if to_kill else mini(points, 9999)), 0)
	if not now and has(96):
		now = had if to_kill else 1
	if not now and not to_kill and lucky(73):            # it is seen: the sign of healing, and the one point he keeps rises from him later (Fighter_BodyUpdate)
		now = 1
		me.signs_due.append("healed")
		_tell_gain(1, SAVED_SEEN)
	me.values.record["hp"] = now
	if not now and me.calls:
		me.calls.take_back(me, PortCalls.DANGER)
	elif now and not to_kill and float(now) / me.values.most_hp() <= PortCalls.LITTLE:
		me.calls_out(PortCalls.DANGER)
	return now == 0


## HP lost by an ailment, with the number. true = that has killed him.
func _hurts(points: int) -> bool:
	me.news.append({damage = points, missed = false, critical = false, how = 0})
	if lose(points):
		me.die()
		return true
	return false


## Fighter_DeathHits: the combo is over: whom one of its blows was to kill at once, now dies without a number, or does not (DeathHit_Works). It counts as struck down by him.
func kill() -> void:
	var noted := deadly
	deadly = {}
	for f: PortFighter in noted:
		if not f.defeated and f.shown and noted[f] / 200 + PortHarm.dice(100) + me.values.ailing - f.values.resistance > 100:
			var all := int(f.values.record["hp"])
			if f.effects.lose(all, true):
				f.beaten_by = me
				f.beaten_at = PortFighter.clock
				if f.side != me.side or f.side == 15:
					me.has_beaten()
				f.goes_at_once()


## HP each second by what gives or takes them: each thing he wears (its number), what he does himself, then the ability, his own or that of his link (EffectOf_AutoCure_Tick runs for each by itself).
func _doses() -> Dictionary:
	var all := {}
	var rest := int(much(HEALS) - _himself.get(HEALS, 0.0))
	for n: int in me.values.worn if not _bare else []:
		var t := me.values.data.thing(n)
		if t and int(t["effect"]) == WORN << 12 | HEALS:
			all[n] = int(t["whole"])
			rest -= all[n]
	if _himself.get(HEALS, 0.0):
		all[BY_HIMSELF] = int(_himself[HEALS])
	if rest:
		all[BY_ABILITY] = rest
	return all


## The abilities of a fighter begin anew, when a link begins and ends and when he has chosen another one: so do their clocks (EffectOf_AutoCure_Apply, EffectOf_StatusCure_Apply).
func _abilities_anew() -> void:
	_heal_clocks.erase(BY_ABILITY)
	_cures_in = -1


## One round of all that heals by the second. The first dose of each comes a second after it began. false = he has fallen by it.
func _heal_on() -> bool:
	var all := _doses() if has(HEALS) else {}
	for by: Variant in _heal_clocks.keys():
		if not all.has(by):
			_heal_clocks.erase(by)
	for by: Variant in all:
		_heal_clocks[by] = _heal_clocks.get(by, 60) - 1
		if _heal_clocks[by] > 0:
			continue
		_heal_clocks[by] = 60
		if all[by] >= 0:                                 # the number is seen also when he has all his HP
			gain(all[by])
		elif _hurts(-all[by]):
			return false
	return true


## One round of a fight that runs.
func tick() -> void:
	if me.defeated:
		return
	for e: Array in _for_a_time.duplicate():
		e[2] -= 1
		if e[2] <= 0:
			_for_a_time.erase(e)
			_count(e[3], -1)
		if e[0] == 56:
			if _slow_heal_in == 0:
				gain(PortHarm.dice(5) + 1)
				_slow_heal_in = 20
			_slow_heal_in -= 1
	if (_heal_clocks or has(HEALS)) and not _heal_on():
		return
	if not ailment:
		return
	lasted += 1
	me.rests = holds()
	me.numb = holds() and ailment != BOUND               # in bonds his face still moves
	left -= 1
	if ailment in HOLDS and lasted == ceilf(_opening):
		me.be_held()
	if at_work():                                        # poison counts only when its cloud is there (Poison_Update)
		_next[0] -= 1
		_next[1] -= 1
	if ailment == CONFUSED and lasted == ceilf(_opening) and me.brain:      # led by a script: once, when the sign is there, somebody by chance (Confuse_Update)
		me.target = anybody()
	if ailment == POISONED and _next[0] <= 0:
		_next[0] = POISON_EVERY
		if _hurts(int(int(me.values.record["level"]) / 5.0 + PortHarm.dice(3) + 0.99)):
			return
	elif ailment == BLAZING:
		if _next[1] <= 0 and me.smart():
			_next[1] = SMARTS_EVERY
		if _next[0] <= 0:
			_next[0] = BLAZE_EVERY
			if _hurts(int(PortHarm.cut(PortHarm.cut(PortHarm.single(0.01) * me.values.most_hp()) + PortHarm.single(0.99)))):      # Blaze_Update, in the floats of the console
				return
	if not has(54) or ailment == 0:                       # looked at in every round: Status Cure may be chosen, or a link may lend it, while he is ill (EffectOf_StatusCure_Tick)
		_cures_in = -1
	elif _cures_in <= 0:
		_cures_in = much(54)
	elif _cures_in > 0:
		_cures_in -= 1
		if _cures_in <= 0:
			cure()
	if left <= 0:
		cure()


## He is defeated: his ailment is cured first and all that ran for a time ends, so that he has his own values if he is brought back
## (Fighter_SetAilment 10, Defeated_Begin). What he wears and his abilities stay. If he leads, his side drops its orders.
func fall() -> void:
	cure()
	_end_lasting()
	ailment = DEFEATED
	me.rests = false
	me.numb = false
	_note()
	_stop_followers()


## Everything that runs for a time ends, with what it had added to his values (Effects_ClearFight).
func _end_lasting() -> void:
	var all := _for_a_time
	_for_a_time = []
	for e: Array in all:
		_count(e[3], -1)


## The fight is over: what was only for it goes, some ailments stay in the record; not with those outside the party (Effects_ClearFight).
func end(of_party := true) -> void:
	_end_lasting()
	if ENDS_WITH_FIGHT[ailment] or not of_party and ailment != DEFEATED:
		cure()


## Behind the count of a fight, for which he was still ill: what he wears heals him now, and it is seen (Fight_AfterScene).
func heal_after() -> void:
	if ailment and ailment != DEFEATED and has(HEALS_AFTER):
		cure()
		me.signs_due.append("cured")
