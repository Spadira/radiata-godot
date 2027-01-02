class_name PortSpell
extends RefCounted
## The big spell of a staff and the miracles of priests: prepared with movement 13, let go with movement 14.
## Fighter_BigSpell, Fighter_Miracle, Spell_Time, Motion_PrepareSpell, Motion_BigSpell and the part of Fighter_MindUpdate for them.
## What the spell then does is done by what movement 14 sends off (missiles.gd) and by its own blows.

const NONE := 0  # he does nothing of the kind
const WALKS := 1                   # steps as the game counts them: he walks up to the target first
const BEGINS := 2  # movement 13 begins
const WAITS := 3                   # movement 13 runs, until its script says that the time counts
const COUNTS := 4  # the time runs
const GONE := 5                    # movement 14
const PREPARE := 13  # movement
const LET_GO := 14  # movement
const BY_LUCK := [0, 71, 161]      # LUK from which level 1, 2, 3 can be done
const TIMES := [0.0, 0.0, 60.0, 120.0]     # pictures a level is prepared
const MIRACLE := 120.0  # pictures it is prepared
const PAUSE := 210.0               # rounds from letting go a miracle until the next one may begin
const AT_LAST := 600.0             # so long after the time he lets go without facing the target

## NONE to GONE
var state := NONE:
	set(v):
		state = v
		if v == NONE:
			goes = LET_GO
			hold = false
var goes := LET_GO                 # the movement it is let go with; a learned spell has another (played.gd)
var hold := false                  # the player holds it back
var miracle := false  # else the big spell
var level := 0  # 1 to 3 of the big spell
var time := 0.0                    # prepared so far
var need := 0.0  # pictures it has to be prepared
var pause := 0.0                   # until the next miracle
var on: PortFighter  # whom it is for
var counted := ""                  # a miracle: the attack that counts while movement 14 plays
var cast := 0                      # how many were let go, for checks
var count_from := 1.0              # time of movement 13 from which the preparing counts (its order 0d)
var loops: Array = [[60.0, 1.0]]   # where movement 13 goes round: [at, back to]; battle/spells.json of tools/export_spells.py


## Fighter_BigSpell, Fighter_Miracle: with an ailment that forbids attacks, the attack of this movement cannot begin
## when it is of one of these kinds (0 and 1 strike, 10 and 6 harm otherwise); healing goes on.
func _forbidden(me: PortFighter, movement: int, kinds: Array) -> bool:
	return not me.effects.lets(PortEffects.LETS_ATTACK) and int(me.blows.attacks.get(str(movement), {}).get("kind", -1)) in kinds


## Fighter_BigSpell. level 0 = any he can.
func big(me: PortFighter, wanted: int, whom: PortFighter) -> bool:
	if me.links and me.links.notes_wish(me):
		return false
	if state or not me.can_attack() or not me.moves.has(PREPARE) or not me.moves.has(goes):
		return false
	if _forbidden(me, goes, [0, 1, 10]):
		return false
	var most := 1
	for j in 3:
		if BY_LUCK[j] > me.values.with_bonus("luk"):
			break
		most = j + 1
	level = PortHarm.dice(most) + 1 if wanted == 0 else mini(wanted, most)
	miracle = false
	need = maxf(TIMES[level] - me.effects.much(59), 0)
	counted = ""
	_begin(null if me.walks_up == 2 else whom)       # a link that strikes where it stands needs no target
	if on and on != me and me.walks_up == 0 and int(me.blows.attacks.get(str(goes), {}).get("target", 0)) != 1:      # a learned spell has a reach of its own
		state = WALKS
		me.approach(on, goes)
	me._just_guard()
	return true


## Fighter_Miracle: the attack of this movement is put in the place of the big spell.
func pray(me: PortFighter, movement: int) -> bool:
	if state or pause > 0 or not me.can_attack() or not me.moves.has(PREPARE) or not me.moves.has(LET_GO):
		return false
	if _forbidden(me, movement, [0, 1, 10, 6]):
		return false
	miracle = true
	level = 0
	need = maxf(MIRACLE - me.effects.much(60), 0)
	counted = str(movement)
	_begin(null)
	me._just_guard()
	return true


## He begins to cast on `whom`.
func _begin(whom: PortFighter) -> void:
	time = 0
	on = whom
	state = BEGINS


## What Fighter_State says meanwhile: 4 while he walks up, 14 and 15 for the big spell, 16 and 17 for a miracle.
func says() -> int:
	return 4 if state == WALKS else (16 if miracle else 14) + int(state == GONE)


## It is broken off.
func drop() -> void:
	state = NONE


## The pause after a miracle gets shorter in every round, whoever leads him and whatever he does (Fighter_MindUpdate 20398590).
func rest() -> void:
	pause = maxf(pause - 1, 0)


## Once a round, before the movement goes on. True = he is preparing: nothing else of his own will counts.
func tick(me: PortFighter) -> bool:
	if state == WALKS:
		if me.plan != PortFighter.APPROACH or me.aimed != on or on != me.target:       # another target by now, or somebody stood in the way for three seconds
			state = NONE
		elif me.arrived():                               # goes on into the next step in the same round
			me.halt()
			state = BEGINS
	match state:
		BEGINS:
			me.moves.begin(PREPARE, 4, 0, true)
			me.striking = true                           # the movement runs as an attack does; it is ended here
			me.blow = PortFighter.NONE
			state = WAITS
			if miracle:                                      # only now, behind the walk. A prayer is always called out, a spell every second time
				me.calls_out(PortCalls.PRAYS)
			elif me.calls and randi() % 100 < 50:
				me.calls_out(PortCalls.SPELL)
		WAITS:
			_go_round(me)
			_turn(me)
			if me.moves.now != PREPARE:
				state = NONE
			elif me.moves.time >= count_from:
				state = COUNTS
		COUNTS:
			if me.moves.now != PREPARE:
				state = NONE
				return false
			time += 1                                    # Fighter_MindUpdate counts by the time of the round, 1/60 s
			_go_round(me)
			var faces := _turn(me)
			if time > need and not hold and (faces or time >= need + AT_LAST):
				me.moves.begin(goes, 2, 0, true)             # Motion_BlendTime: out of the preparation
				me.striking = true
				me._struck.clear()
				me.had_critical = false                      # every change of movement wipes it (Fighter_MotionChanged)
				state = GONE
				cast += 1
				if miracle:                              # from the moment he lets go, and also when he is hit meanwhile (Fighter_MotionChanged)
					pause = PAUSE
		GONE:
			if me.moves.now != goes or not me.striking:
				state = NONE
	return state in [WAITS, COUNTS]


## Turns him towards the one it is for, as long as he prepares. true = he faces him, or there is nobody.
func _turn(me: PortFighter) -> bool:
	if not on or not on.shown or on.defeated:
		return true
	var way := atan2(on.at.x - me.at.x, on.at.z - me.at.z)
	me.heading = rotate_toward(me.heading, way, 2 * me.turns_by)
	me.wish_heading = me.heading
	return absf(wrapf(way - me.heading, -PI, PI)) < PortFighter.NEAR


## Command 24 in the script of movement 13: at these times it is put back, so that it lasts as long as the preparing.
func _go_round(me: PortFighter) -> void:
	for l: Array in loops:
		if me.moves.time >= l[0] and me.moves.time < l[0] + 2:
			me.moves.time = l[1]
			return
	if me.moves.time >= me.moves.moves[PREPARE].length - 2:
		me.moves.time = count_from


## Reads for one set of movements when the preparing counts and where its movement goes round.
static func set_up(spell_: PortSpell, data: PortFightData, set_: String) -> void:
	# PortFightData already caches the table by path, including the active data root.
	var table: Dictionary = data._read("spells.json")
	var p: Dictionary = table.get("prepare", {}).get(set_, {})
	if p:
		spell_.count_from = maxf(float(p["count"]), 1)
		spell_.loops = p["loops"]
