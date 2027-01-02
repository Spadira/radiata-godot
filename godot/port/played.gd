class_name PortPlayed
extends RefCounted
## What the playtest adds to fights: the lead goes to another of the party with L2 and R2, the computer leads in the player's place while he wants it to, companions use the attacks and spells chosen for them,
## a spell grows while the button is held, L3 heals and supports, and square is a volty blow for everybody. The numbers are those of player_battle.cpp, player_charge.cpp and player_spells.cpp of its engine.
## Made by the field for its fights; a fight without it is the original's. step() is called once a round before anybody moves.

const HELD := 48.0                 # rounds SELECT is held until the computer takes over, so that nobody does it by chance
const FULL := 120.0                # rounds until a spell has grown to the most
const MOST := 1.5  # times as strong when grown fully
const BLOW := 2.0                  # what a volty blow is worth to those who have none of their own
const WISH := 90.0                 # rounds the wish for it waits
const PRESS := 180.0               # and a press that came while a spell was on its way
const TAPS := 180.0                # without a tap the places for support begin anew
const LIGHT := 250.0               # after a prayer went off, until whoever it was meant for gets what it gives if its light has not come
const ABOVE := 205.0               # the arrow, over the feet
const ROUND := 90.0                # the ring
const LENT := 40                   # places in the set of movements for those of others
const TEACHERS := [0x0c, 0x02, 0x03, 0xb3]      # whose script Jack follows, by his kind of weapon: one hand, two hands, axe, spear
const STYLES := [[25, 30], [80, 10], [50, 10], [35, 60]]      # % that he ends his combo with a volty blow, points for it

## The light of a prayer on its way to whom it is for.
class Light:                       # of a prayer
	var by: PortFighter  # who prayed
	var on: PortFight.Fighter  # under the arrow
	var percent := 0  # of his most HP it gives back
	var last := 0  # his HP in the round before, to see whether the light came
	var power := 1.0  # from charging
	var since := 0.0  # rounds since he began
	var gone := 0.0  # rounds since it went off
	var came := false  # he has got it

## A spell or a prayer that grows while the button is held.
class Charge:
	var me: PortFighter  # who casts
	var n := -1  # number of the attack, -1 = nothing is charged
	var aims := false  # the arrow is shown
	var help := false  # healing or support
	var begun := false  # he prepares it; before that the button is only held
	var ready := false  # let go before it began: now it may
	var away := false  # it has gone off
	var done := false  # does not grow any more
	var power := 0.0  # rounds of growing, up to FULL
	var since := 0.0  # rounds since it began
	var whom: PortFight.Fighter  # under the arrow

var by_hand_only := false          # a lesson: the player leads his own fighter, neither the computer nor a companion takes over
var auto := false                  # the computer leads everybody
var told := ""                     # a note for the player; the field shows it
var handed := false                # another one is led now; the field makes the bars anew
var shoulder := 0                  # what the field has read: -1 L2 and 1 R2 were pressed, SELECT and circle are held, how often L3 was pressed
var select := false  # SELECT is held
var circle := false  # circle is held
var asks_help := 0  # presses of L3
var side_way := 0                  # -1, 1: another one for the healing
var log: Array = []                # what was done, for checks
var _fight: PortFight  # the fight
var _state: PortState  # flags, records, what was chosen
var _data := ""  # folder
var _home: PortFight.Fighter       # who led when the fight began
var _brains := {}  # fighter -> his battle script while the player leads him
var _turn := {}                    # who -> place in his combo of spells
var _held := 0.0  # rounds SELECT has been held
var _used := false  # SELECT was held for something else
var _asked := 0  # healings still wished for
var _place := 0  # of the support that comes next
var _since := 0.0  # rounds since the last tap
var _tries := 0.0  # rounds a healing has been refused
var _pressed := 0.0  # rounds a press for a spell still counts
var _wishes := 0.0  # rounds a wish for a volty blow still counts
var _c := Charge.new()  # what is being charged
var _lights: Array[Light] = []  # prayers under way
var _scaled: Array = []            # [who, attack, as it was]
var _scaled_for := 0.0  # rounds since then
var _aim: Array = []               # [who, his enemy, the friend, rounds]
var _waits_for_him := false        # the pad does nothing in this round


## Gives everybody on the player's side the movements of the spells they have learned, and puts itself between companions and their battle scripts. Begins with the computer leading if the setting says so.
static func open(fight: PortFight, state: PortState, data: String) -> PortPlayed:
	var p := PortPlayed.new()
	p._fight = fight
	p._state = state
	p._data = data
	p._home = fight.led
	for f in p.friends():
		p._lend(f)
		if f != fight.led and _is_companion(state, f):
			var a := f.actor as PortFighter
			a.instead = p._by_script.bind(f)
	p.auto = PortExtras.lead_others and PortSettings.now.get("battle", 0) == 1
	if p.auto and fight.led:
		p._to_script(fight.led)
	return p


## One of the party who is neither the leader nor a second copy.
static func _is_companion(state: PortState, f: PortFight.Fighter) -> bool:
	return f.id != state.leads and PortCompanion.is_one(state, f.id) and f.copy == 0


## Fighters whose lead can be taken over: the first leader and the companions.
func friends() -> Array:
	return _fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 0 and f.copy == 0 and (f == _home or _is_companion(_state, f)))


## Is still in the fight.
static func stands(f: PortFight.Fighter) -> bool:
	return f != null and f.actor.shown and not (f.actor as PortFighter).defeated


## The one who leads, while the fight goes on, is not always Jack.
func away() -> bool:
	return _fight.led != _home


# ---- movements and attacks of others

## Learned spells, as the movements 225 and on: the donor's movement, orders and hits, with the strength of the mage.
func _lend(f: PortFight.Fighter) -> void:
	if not _is_companion(_state, f):
		return
	var a := f.actor as PortFighter
	a.blows.attacks = a.blows.attacks.duplicate()        # the others keep theirs
	var place := LENT
	for s: Dictionary in PortCompanion.spells(_state, _data, f.id):
		var set_of := _set_with(s.donor, s.movement)
		var attack := _attack_of(s.donor, s.movement)
		if not set_of or not attack:
			push_warning("no movement %d of %d" % [s.movement, s.donor])
			continue
		attack = attack.duplicate(true)
		for h: Dictionary in attack["hits"]:
			if not s.heals and float(h["power"]) > 0:
				h["power"] = s.power / 100.0
			for e: Array in h["effects"]:
				if s.heals and int(e[0]) & 0xfff == PortCompanion.HEALS:
					e[1] = s.power
		_put(a, PortBlows.motion(PortCompanion.SPELL + s.k), set_of, s.movement, attack, place)
		place += 1
	if PortCompanion.borrows(PortCompanion.record(_state, _data, f.id)) and _home and _home.id == 1:
		var jack := _home.actor as PortFighter
		for n in range(1, 4):                            # one more than with Jack: 0 is a barrier
			_put(a, PortBlows.motion(n), "%d_3_%d" % [PortPeople.file_of(1), _home.moves], PortBlows.motion(n - 1), jack.blows.attacks.get(str(PortBlows.motion(n - 1)), {}).duplicate(true), place)


## Lends a movement of somebody else to this fighter under a number of its own, fitted to his body: set_of, from: the donor's set and movement; attack: what it does; place: where the set goes.
func _put(a: PortFighter, movement: int, set_of: String, from: int, attack: Dictionary, place: int) -> void:
	if not attack or not a.moves.add(_data, place, set_of) or not a.moves.has(place * PortMoves.SET + from):
		return
	var own: PortMoves.Move = a.moves.moves.get(PortFighter.STAND)
	var donor: PortMoves.Move = a.moves.moves[place * PortMoves.SET + from]
	a.moves.moves[movement] = PortLentMove.fit(donor, own, a.moves.moves.get(place * PortMoves.SET + PortFighter.STAND, donor), a.moves.node_names()) if own else donor
	a.blows.attacks[str(movement)] = attack
	var orders: Array = _orders_file(_data, set_of).get(str(from), [])
	if orders:
		a.blows.orders[movement] = PortBlows._orders(PackedInt64Array(orders))
	a.lent[movement] = [set_of, from]


## Directly borrowed attacks skip donor discovery. Resolve their scripts by data path too.
static func _orders_file(data: String, set_of: String) -> Dictionary:
	var table: Variant = PortKnown.json(data.path_join("battle/moves/%s.json" % set_of))
	return table if table is Dictionary else {}


## Which set of the donor has this movement.
func _set_with(who: int, movement: int) -> String:
	var all: Dictionary = _fight._sets.get(str(who), {})
	for n: String in all:
		var name := "%d_3_%s" % [PortPeople.file_of(who), n]
		if _orders_file(_data, name).has(str(movement)):
			return name
	return ""


## The attack a person has for this movement, whatever weapon it belongs to; {} = none.
func _attack_of(who: int, movement: int) -> Dictionary:
	if not _fight.data._attacks.has(who):
		_fight.data._attacks[who] = _fight.data._read("attacks/%d.json" % who)
	var all: Variant = _fight.data._attacks[who]
	if all is Array:
		for r: Dictionary in all:
			if r["attacks"].has(str(movement)):
				return r["attacks"][str(movement)]
	return {}


## Is this spell prepared like the big ones? Only by those who have a big one themselves.
func _gathers(f: PortFight.Fighter, n: int) -> bool:
	if n == PortCompanion.BIG:
		return true
	if n < PortCompanion.SPELL or not (f.actor as PortFighter).moves.has(PortSpell.PREPARE):
		return false
	return (f.actor as PortFighter).lent.get(PortBlows.motion(n), ["", 0])[1] == PortSpell.LET_GO and PortCompanion.own_helps(PortCompanion.record(_state, _data, f.id)).any(func(h: Dictionary) -> bool: return h.n == PortCompanion.BIG)


# ---- who leads

## The computer leads him: his own battle script, or for Jack a lent one, and the combo of the disc.
func _to_script(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	if not _brains.has(f):
		_brains[f] = a.brain if a.brain else _jacks_brain(f) if f == _home and f.id == 1 else _fight.brain_for(f, maxi(f.brain, 1) if f.brain != PortFight.NO_SCRIPT else 1)
	a.brain = _brains[f]
	if a.brain and a.striking:                           # in the middle of a combo of the player's hand: whom that is meant for, not whom the last one of auto battle was
		a.brain.struck_at = a.target
	a.alone = true
	if f != _home:
		a.blows.combo = PortCompanion.record(_state, _data, f.id).get("combo", [])


## Somebody was brought back while another one leads: the script he had is forgotten. Jack has none of his own to begin anew, so he is lent one again; without it he would stand idle until the lead comes back to him.
func begins_anew(f: PortFight.Fighter) -> void:
	_brains.erase(f)
	if not (f.actor as PortFighter).brain and f != _fight.led:
		_to_script(f)
		(f.actor as PortFighter).alone = false


## Jack holds another weapon since the menu of a fight: whoever lends him a script, and how often he ends a combo with a volty blow, go by its kind. If the computer leads him it is so at once.
func other_weapon(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	if f.id != 1:
		return
	_brains.erase(f)
	if a.brain:
		a.brain = null
		a.brain = _jacks_brain(f)
		_brains[f] = a.brain


## Jack has no script of his own; somebody with the same kind of weapon lends him one. The attacks are his.
func _jacks_brain(f: PortFight.Fighter) -> PortBrain:
	var sort := clampi(_fight._sort(f.values.weapon), 1, 4) - 1
	var from: int = TEACHERS[sort]
	var name: String = _fight._scripts.get(str(from), {}).get("1", "")
	var b := PortBrain.open(_data.path_join("battle/scripts/%s.bin" % name), f.actor, _fight.everybody, _fight._ground, _fight._percents.get(str(from), [])) if name else null
	if b:
		b.style = STYLES[sort]
		b.eager = PortAutoMind.open(b)
	return b


## The player leads him: no script, and the combo chosen for him (spells of it are cast by _cast_next).
func _to_pad(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	if a.brain:
		_brains[f] = a.brain
	a.brain = null
	a.alone = false
	a._guard_in = 0                                      # a guard his script was about to begin: only the script counts these rounds, and he would guard for good
	a.halt()
	if f != _home:
		a.blows.combo = PortCompanion.combo(_state, _data, f.id).filter(func(n: int) -> bool: return n < PortCompanion.BIG)


## The lead goes to `to`. What the one before was charging or wished for ends. quiet: without telling the player.
func hand(to: PortFight.Fighter, quiet := false) -> void:
	var from := _fight.led
	if to == from:
		return
	_let_go()
	_c = Charge.new()
	_end_aim()
	_asked = 0
	_place = 0
	_pressed = 0
	_wishes = 0
	var old := from.actor as PortFighter
	old.by_hand = false
	_to_script(from)
	old.alone = false
	old.pace = 1.0
	_fight.led = to
	var now := to.actor as PortFighter
	now.by_hand = true
	now.notes = old.notes                                # the rules of the fight ask how the player fights, whoever he leads
	old.notes = null
	now.pace = PortFighter.LEADER
	_fight.signs.lead_goes(old, now)
	if auto:
		_to_script(to)
	else:
		_to_pad(to)
	handed = true
	log.append(["leads", to.id])
	if not quiet:
		told = PortMenu.name_of(_data, to.id)


## The next one of the party that stands; the one who falls gives the lead back to the first, if that one stands.
func _next(way: int, fell: bool) -> void:
	if fell and _home != _fight.led and stands(_home):
		hand(_home)
		return
	var all := friends()
	var at := all.find(_fight.led)
	for k in range(1, all.size()):
		var f: PortFight.Fighter = all[posmod(at + (k if way >= 0 else -k), all.size())]
		if stands(f) and not _fight.end.runs(f):
			hand(f)
			return


## For the lessons of the story: their steps wait for what the player does himself. Auto battle ends for this fight, without a word and without changing the setting, and the lead stays where it is.
func keep_by_hand() -> void:
	set_auto(false, true)
	by_hand_only = true


## The computer leads the player's fighter too, or no longer.
func set_auto(on: bool, quiet := false) -> void:
	if auto == on:
		return
	auto = on
	if on:
		_let_go()
		_c = Charge.new()
		_to_script(_fight.led)
	else:
		_to_pad(_fight.led)
	log.append(["auto", on])
	if not quiet:
		told = "Auto battle: %s" % ("On" if on else "Off")


## The fight is decided: the first one leads again, and what was changed is put back.
func close() -> void:
	_unscale()
	_lights.clear()
	_c = Charge.new()
	if away():
		auto = false
		hand(_home, true)
	for f in friends():
		(f.actor as PortFighter).instead = Callable()


# ---- once a round

## Before everybody's round: notes buttons, hands the lead on when L2 or R2 was pressed or the leader fell, and lets charging, volty blow, healing and spells go on, in this order.
func step() -> void:
	_waits_for_him = false
	var f := _fight.led
	if not f:
		return
	_hold_select()
	var next := shoulder if not by_hand_only else 0
	shoulder = 0
	var a := f.actor as PortFighter
	var fell := not stands(f)
	for l in _lights.duplicate() as Array[Light]:
		_light(l)
	if _scaled:
		_scaled_for += 1
		if _scaled_for > 480:
			_unscale()
	if PortExtras.lead_others and (next or fell and (away() or auto)):
		_next(next, fell)
		_after()
		return
	# A manual support target must still expire after switching to auto.
	if auto and _aim and a.target != _aim[2].actor:
		_aim = []  # The AI has already selected someone else.
	else:
		_keep_aim()
	if fell or auto:
		_after()
		return
	_read_buttons(f, a)
	if _grow(f, a):
		_waits_for_him = true
	elif _aim and _aim[0] == a:
		_waits_for_him = true
	elif _strike_wish(f, a) or _help_wish(f, a) or _spell_wish(f, a):
		_waits_for_him = _c.me == a and _c.begun or _aim.size() > 0
	if a.spell.state and not _fight.cross:
		_waits_for_him = true
	_after()


## The fight stands still for a film, a page, the sign of a link or a blow that met: what is pressed meanwhile is lost, like every other press then (fight.gd:step).
## Kept, it would hand the lead to somebody else as soon as the fight goes on.
func lose() -> void:
	shoulder = 0
	_after()


## Presses count for one round only.
func _after() -> void:
	circle = circle and not auto
	asks_help = 0
	side_way = 0


## Whether the one who is led goes on without the pad: he prepares a spell or helps somebody.
func holds(a: PortFighter) -> bool:
	return a.alone or _waits_for_him


## Counts how long SELECT is held; after HELD rounds the computer takes over or gives back, unless a shoulder button was pressed with it. The setting remembers it.
func _hold_select() -> void:
	if not PortExtras.lead_others or by_hand_only:
		return
	if not select:
		_held = 0
		_used = false
		return
	_used = _used or shoulder != 0
	_held += 1
	if _held == HELD and not _used:
		set_auto(not auto)
		PortSettings.change("battle", int(auto))


## Turns presses into wishes that wait until he can: square for a volty blow, L3 for healing, circle for the next spell.
func _read_buttons(f: PortFight.Fighter, a: PortFighter) -> void:
	if a.by_square == PortVolty.ASKS_BLOW and f != _home and not a.can_volty():
		_wishes = WISH
	a.by_square = PortVolty.NONE
	if asks_help and PortExtras.help:
		_asked = mini(_asked + asks_help, PortCompanion.HELPS)
		_since = 0
	if _fight.strike and _in_turn(f):                    # each press the next of his spells
		_fight.strike = false
		_pressed = PRESS


## His combo holds spells: then each press of circle is one of its places and not a combo.
func _in_turn(f: PortFight.Fighter) -> bool:
	return f != _home and _is_companion(_state, f) and PortCompanion.combo(_state, _data, f.id).any(func(n: int) -> bool: return n >= PortCompanion.BIG)


## He may begin an attack and is not casting or being thrown.
static func _can(a: PortFighter) -> bool:
	return a.can_attack() and a.spell.state == PortSpell.NONE and not a._comes


# ---- square

## Square: the next spell with all its power, or his strongest blow twice as strong. Costs a volty blow. true = it began.
func _strike_wish(f: PortFight.Fighter, a: PortFighter) -> bool:
	if _wishes <= 0:
		return false
	_wishes -= 1
	if not _can(a) or a.gauge < a.effects.price(PortVolty.PRICE):
		return false
	if _in_turn(f):
		if not _cast_next(f, a, true):
			return false
	elif not _blow(f, a):
		return false
	_wishes = 0
	a.volty.add(-a.effects.price(PortVolty.PRICE))
	return true


## All he has goes into his strongest attack: twice its strength, through any guard, and the foe falls.
func _blow(f: PortFight.Fighter, a: PortFighter) -> bool:
	var best := -1
	var most := -1
	for x: Array in PortCompanion.attacks(_state, _data, f.id):
		if x[0] < PortCompanion.BIG and x[2] > most:
			most = x[2]
			best = x[0]
	if best < 0 or not a.attack(best):
		return false
	_scale(a, str(PortBlows.motion(best)), BLOW, true)
	log.append(["blow", f.id, best])
	return true


# ---- spells

## Circle for somebody with spells in his combo. true = it began.
func _spell_wish(f: PortFight.Fighter, a: PortFighter) -> bool:
	if _pressed <= 0 or not _in_turn(f):
		return false
	_pressed -= 1
	if not _can(a):
		return false
	return _cast_next(f, a, false)


## The next of his places. sure: a volty blow, the spell has all its power at once.
func _cast_next(f: PortFight.Fighter, a: PortFighter, sure: bool) -> bool:
	var all := PortCompanion.combo(_state, _data, f.id)
	var at: int = _turn.get(f.id, 0)
	for k in all.size():
		var n: int = all[(at + k) % all.size()]
		if n >= PortCompanion.SPELL and not a.lent.has(PortBlows.motion(n)) or sure and n < PortCompanion.BIG:
			continue
		if not sure and n >= PortCompanion.SPELL and not _gathers(f, n) and PortExtras.charge and not (_c.me == a and _c.n == n and _c.ready):
			if _c.me != a or _c.ready:                   # begins at once: it is charged first
				_wait(a, n, false, false)
			return false
		if not _begin(f, a, n, a.target):
			return false
		if n >= PortCompanion.BIG:
			_begun(f, a, n, false, sure)
		_turn[f.id] = (at + k + 1) % all.size()
		_pressed = 0
		return true
	return false


## Begins attack or spell n: prepared like a big spell if he has one himself, else as an attack.
func _begin(f: PortFight.Fighter, a: PortFighter, n: int, whom: PortFighter) -> bool:
	var ok := false
	if _gathers(f, n):
		_unscale_of(a, str(PortSpell.LET_GO if n == PortCompanion.BIG else PortBlows.motion(n)))
		a.spell.goes = PortSpell.LET_GO if n == PortCompanion.BIG else PortBlows.motion(n)
		ok = a.spell.big(a, 0 if n == PortCompanion.BIG else _rank(f.id, n), whom)
		if not ok and not a.spell.state:
			a.spell.goes = PortSpell.LET_GO
	else:
		ok = a.attack(n)
	if ok:
		log.append(["casts" if n >= PortCompanion.BIG else "strikes", f.id, n])
	return ok


## Rank 1 to 3 of a learned spell, 1 for others.
func _rank(who: int, n: int) -> int:
	for s: Dictionary in PortCompanion.spells(_state, _data, who):
		if s.k == n - PortCompanion.SPELL:
			return mini(s.rank, 3)
	return 1


## A battle script gives him an attack: -1 = he does it. The mages of the computer cast what they have learned in turn where they would cast the spell of the disc, and heal with the best they know.
func _by_script(n: int, f: PortFight.Fighter) -> int:
	var a := f.actor as PortFighter
	if n < 0 and n != PortBrain.BIG_SPELL or not _can(a) or not PortCompanion.in_turn(_state, _data, f.id):
		return -1
	var heals := false
	if n >= 0:
		for h: Dictionary in PortCompanion.own_helps(PortCompanion.record(_state, _data, f.id)):
			if h.n == n:
				if h.kind != 3:
					return -1
				heals = true
	var can := []
	if heals:
		var best := 0
		for s: Dictionary in PortCompanion.spells(_state, _data, f.id):
			if s.heals and s.power >= best:
				best = s.power
				can = [PortCompanion.SPELL + s.k]
	else:
		can = PortCompanion.in_turn(_state, _data, f.id)
	can = can.filter(func(k: int) -> bool: return a.lent.has(PortBlows.motion(k)))
	if not can:
		return -1
	var at: int = _turn.get(-f.id, 0)
	_turn[-f.id] = at + 1
	return int(_begin(f, a, can[at % can.size()], PortMissileNames.friend_of(a, _fight) if heals else a.target))      # a healing spell is for the one his script remembers


# ---- charging

## The button is held for a spell that begins at once: it grows first, and begins when it is let go.
func _wait(a: PortFighter, n: int, help: bool, aims: bool) -> void:
	_c = Charge.new()
	_c.me = a
	_c.n = n
	_c.help = help
	_c.aims = aims
	if aims:
		_c.whom = worst()


## It has begun now; what grew before counts. sure: with all its power. What needs no preparing gets its strength here.
func _begun(f: PortFight.Fighter, a: PortFighter, n: int, aims: bool, sure := false) -> void:
	var before := _c
	_c = Charge.new()
	_c.me = a
	_c.n = n
	_c.aims = aims
	_c.begun = true
	if before.me == a and before.n == n and not before.begun:
		_c.power = before.power
		_c.whom = before.whom
		_c.done = true
	if aims and not _c.whom:
		_c.whom = worst()
	if sure:
		_c.power = FULL
		_c.done = true
		a.spell.need = 0
	if not a.spell.state:                                # begins at once: its power counts from now on
		if factor() > 1.001:
			_scale(a, str(PortBlows.motion(n)), factor(), false)
		_c.done = true
		_c.away = true
		if not aims:
			_c = Charge.new()
	elif not PortExtras.charge:
		_c.done = true


## How many times as strong it is with the charge so far, 1 to MOST.
func factor() -> float:
	return 1 + (MOST - 1) * clampf(_c.power / FULL, 0, 1)


## The preparing goes on as the original has it, with the power reached.
func _let_go() -> void:
	if not _c.me or not _c.begun or _c.away:
		return
	var a := _c.me
	a.spell.hold = false
	if factor() > 1.001 and a.spell.state:
		_scale(a, a.spell.counted if a.spell.counted else str(a.spell.goes), factor(), false)
	for l in _lights:
		if l.by == a and l.gone == 0:
			l.power = factor()
			if _c.whom:
				l.on = _c.whom
	_c.away = true
	log.append(["lets go", _c.n, factor()])


## True = he goes on without the pad.
func _grow(f: PortFight.Fighter, a: PortFighter) -> bool:
	if not _c.me:
		return false
	if _c.me != a:
		_let_go()
		_c = Charge.new()
		return false
	_c.since += 1
	var state := a.spell.state
	if _c.aims and side_way and not _c.away:
		var all := friends()
		var at := all.find(_c.whom)
		for k in range(1, all.size() + 1):
			var o: PortFight.Fighter = all[posmod(at + side_way * k, all.size())]
			if stands(o):
				_c.whom = o
				_c.since = minf(_c.since, 20)
				break
	if _c.aims and not stands(_c.whom):
		_c.whom = worst()
	var over := false
	if not _c.begun:                                     # waits for the button, before it begins
		if not a.state() in [1, 2, 3]:                   # hit, or on the ground: from the start again
			_c.power = 0
		elif circle:
			_c.power += 1
		_c.ready = not circle and _c.since > (30.0 if _c.help else 0.0)
		if _c.ready:
			_pressed = maxf(_pressed, 2) if not _c.help else _pressed
			over = _c.since > 900
	elif state == PortSpell.NONE:
		over = _c.since > 6 and (not _c.aims or not _c.away or _c.since > 100)
	elif state == PortSpell.GONE:
		_let_go()
	elif not _c.away:
		if _fight.cross:                                 # breaks it off
			a.stop()
			a.moves.begin(PortActor.STAND, 4, 0, true)
			_c = Charge.new()
			return false
		if circle and not _c.done:
			a.spell.hold = true
			if state >= PortSpell.WAITS:
				_c.power += 1
		elif state == PortSpell.COUNTS or a.spell.hold:
			_let_go()
	if over:
		_c = Charge.new()
		return false
	return state != PortSpell.NONE if _c.begun else _c.help and not _c.ready


## Every hit of an attack so many times as strong, and what it gives back too. blow: it also breaks a guard and throws down, as Jack's do.
func _scale(a: PortFighter, attack: String, by: float, blow: bool) -> void:
	_unscale()
	var was: Dictionary = a.blows.attacks.get(attack, {})
	if not was:
		return
	var now := was.duplicate(true)
	for h: Dictionary in now["hits"]:
		h["power"] = float(h["power"]) * by
		for e: Array in h["effects"]:
			if int(e[0]) & 0xfff == PortCompanion.HEALS:
				e[1] = int(clampf(float(e[1]) * by + 0.5, 0, 100))
		if blow:
			h["bits"] = int(h["bits"]) & ~PortHarm.NO_FLINCH | PortHarm.DOWN | PortHarm.BREAKS
	if a.blows.attacks.is_read_only():
		a.blows.attacks = a.blows.attacks.duplicate()
	a.blows.attacks[attack] = now
	_scaled = [a, attack, was]
	_scaled_for = 0


## The attack that was made stronger is as before.
func _unscale() -> void:
	if _scaled:
		_scaled[0].blows.attacks[_scaled[1]] = _scaled[2]
	_scaled = []


## Only if it is this one.
func _unscale_of(a: PortFighter, attack: String) -> void:
	if _scaled and _scaled[0] == a and _scaled[1] == attack:
		_unscale()


# ---- healing and support

## HP as a share of the most he can have.
static func share(f: PortFight.Fighter) -> float:
	return int(f.values.record["hp"]) / float(maxi(f.values.most_hp(), 1))


## Who is worst off; for a cure somebody who has something to be cured of.
func worst(cure := false) -> PortFight.Fighter:
	var best := _fight.led
	var least := INF
	for f: PortFight.Fighter in friends():
		if stands(f):
			var part := share(f) - (2.0 if cure and (f.actor as PortFighter).effects.ailment else 0.0)
			if part < least:
				least = part
				best = f
	return best


## L3: the next place of his support, once he can. Given up when it has been refused for a second. true = it began.
func _help_wish(f: PortFight.Fighter, a: PortFighter) -> bool:
	if _asked <= 0:
		_since += 1
		if _since > TAPS:
			_place = 0
		return false
	if a.hurt or a.spell.state:
		_since = 0
	else:
		_since += 1
	if _since > TAPS:
		_asked = 0
		_place = 0
		return false
	if not _can(a):
		return false
	var all := PortCompanion.support(_state, _data, f.id) if _is_companion(_state, f) else []
	if not all:
		_asked = 0
		told = "%s has no support skills" % PortMenu.name_of(_data, f.id)
		return false
	_since = 0
	if _help(f, a, all[_place % all.size()]):
		_asked -= 1
		_place += 1
		_tries = 0
		return true
	if _c.me == a and not _c.begun:
		_tries = 0
		return false
	_tries += 1
	if _tries > 60:                                      # refused for a second: given up
		_asked -= 1
		_place += 1
		_tries = 0
	return false


## Healing or support n: chooses whom, aims at him, begins, and notes a prayer's light. A learned healing grows first while the button is held.
func _help(f: PortFight.Fighter, a: PortFighter, n: int) -> bool:
	var h := {}
	for x: Dictionary in PortCompanion.helps(_state, _data, f.id):
		if x.n == n:
			h = x
	if not h:
		return false
	var to_friend: bool = h.effect == PortCompanion.HEALS and h.kind == 3 and h.whom != 1
	if PortExtras.charge and to_friend and n >= PortCompanion.SPELL and not _gathers(f, n) and not (_c.me == a and _c.n == n and _c.ready):
		if _c.me != a or _c.ready:
			_wait(a, n, true, true)
		return false
	var enemy := a.target
	var whom: PortFight.Fighter = null
	if h.whom == 1:
		whom = f
	elif h.whom != 3 and h.kind >= 2:
		whom = _c.whom if _c.me == a and _c.aims and stands(_c.whom) else worst(h.effect != PortCompanion.HEALS)
	if whom:
		a.target = whom.actor
	var ok := a.spell.pray(a, PortSpell.LET_GO if n == PortCompanion.BIG else PortBlows.motion(n)) if h.kind >= 6 else _begin(f, a, n, a.target)
	if not ok:
		a.target = enemy
		return false
	log.append(["helps", f.id, n, whom.id if whom else 0])
	var prayer: bool = h.effect == PortCompanion.HEALS and h.kind == 7
	if whom:
		_aim = [a, enemy, whom, 0.0]
	if prayer:
		var l := Light.new()
		l.by = a
		l.on = whom if whom else worst()
		l.percent = h.value
		_lights = _lights.filter(func(o: Light) -> bool: return o.by != a or o.gone > 0)
		_lights.append(l)
	_begun(f, a, n, prayer or h.kind == 3 and h.whom != 1)
	if prayer and _c.me == a:
		_c.whom = _lights[-1].on
	return true


## While he helps he aims at the friend, afterwards at his enemy again.
func _keep_aim() -> void:
	if not _aim:
		return
	var a: PortFighter = _aim[0]
	_aim[3] += 1
	if _c.me == a and _c.aims and stands(_c.whom):
		_aim[2] = _c.whom
	if _aim[3] > 20 and _can(a) or _aim[3] > 400 and not a.spell.state or a.defeated:
		_end_aim()
	else:
		a.target = _aim[2].actor


## Whom the healing or support of this one is for as the player has chosen it, null = he helps nobody by the player's order.
func helps(a: PortFighter) -> PortFighter:
	return _aim[2].actor if _aim and _aim[0] == a else null


## Aims at his enemy again, if that one still stands.
func _end_aim() -> void:
	if _aim:
		var enemy: PortFighter = _aim[1]
		_aim[0].target = enemy if enemy and enemy.shown and not enemy.defeated else null
	_aim = []


## The light of a prayer is a hit with a place in the room. Whoever is under the arrow gets what it gives even if it misses.
func _light(l: Light) -> void:
	var state := l.by.spell.state if not l.by.defeated else PortSpell.NONE
	l.since += 1
	if state == PortSpell.GONE or l.gone > 0:
		l.gone += 1
	if l.gone == 0:
		if state == PortSpell.NONE and l.since > 10 or l.since > 3000:
			_lights.erase(l)                             # broken off
		return
	if not stands(l.on):
		_lights.erase(l)
		return
	var hp := int(l.on.values.record["hp"])
	var most := l.on.values.most_hp()
	var gives := most * mini(100, int(l.percent * l.power + 0.5)) / 100
	if l.last > 0 and (hp - l.last > gives / 2 or hp >= most and l.last < most):
		l.came = true
	l.last = hp
	if l.gone < LIGHT and not l.came:
		return
	if not l.came and hp < most:
		(l.on.actor as PortFighter).effects.gain(gives)
	log.append(["light", l.on.id, "came" if l.came else "given", int(l.on.values.record["hp"]) - hp])
	_lights.erase(l)


# ---- for the picture

## Over whom the arrow stands, null = there is none.
func arrow() -> PortFighter:
	return _c.whom.actor as PortFighter if _c.me and _c.aims and _c.whom else null


## How full the ring is, below 0 = there is none.
func ring() -> float:
	return clampf(_c.power / FULL, 0, 1) if _c.me and _c.power > 0 and not _c.away else -1.0
