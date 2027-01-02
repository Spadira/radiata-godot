class_name PortFighter
extends PortActor
## Somebody in a fight who goes where a stick or his battle script (brain.gd) says: one round of 1/60 s at a time.
## Fighter_WalkBy, Motion_UpdateFight, Motion_BlendTime, Body_StepFight, Fight_SlideStep and Fight_PushCircles of the game.

const SLOWEST := 0.7               # however little the stick is pushed
const LEADER := 1.2                # the one who is led is a fifth faster when no effect makes him so
const FASTER := 57                 # effect: percent more speed in walking
const MOST_FASTER := 50.0          # all of it together
const GAP := 1.0                   # so far beside a wall or another
const ASIDE := PI / 4 + 0.001  # radians; if it is more than this he turns on the spot first
const LOOK_AHEAD := 500.0          # so far off others are walked around
const FLYER_LOOKS := 350.0         # and one who flies looks no farther than this
const ROUND_OTHERS := 1            # bits of a way of walking: he goes round others; without it straight at them
const ROUND_WALLS := 2             # he goes round walls
const ONLY_ENEMIES := 8            # of the others he goes only round enemies (Movement_SteerOthers)
const NONE := -1  # no attack, no movement, no wish
const SET_OUT := 2                 # movements: begins to walk, comes to a halt out of the second and the first half of the step; not everybody has them
const HALT := 5  # comes to a halt, and HALT + 1
const GUARD := 8  # movement
const DODGE := 10  # movement
const STANDS_ONLY := 32             # bit of a blow: it meets only who stands on the ground
const BACK_SEEN := 50              # rounds until the HP of who comes back to life are shown
const TWICE := 18                  # rounds: cross pressed again within these = dodge

const FLINCH := 24                 # movements of one who was hit; struck from behind they are 50 higher
const LURE := 23                   # he throws his guard open himself, to lure an enemy
const BROKEN := 9  # his guard was broken
const FALL := 16  # thrown down
const LIE := 17  # lies
const RISE := 18  # gets up
const DEFEAT := 19  # movement with which 20 sets, mostly of creatures that cannot fall, take their leave
const HURTS := 21                  # from fire
const BEHIND := 50  # added when it came from behind
const ELEMENTS_LESS := [0, 41, 39, 38, 40]      # effects that lessen the damage of earth, water, fire, wind
const IN_ROW := 75.0               # rounds after which hits no longer count as one after the other
const FREED := 8.0                 # rounds the glide into standing takes out of ice, stone or bonds, whatever he was doing before (Motion_BlendTime)
const LIES_TO_STANDS := 15.0       # rounds the glide from lying to standing takes (Motion_BlendTime)
const LIES_FOR := 10.0             # the defeated, before they fade
const FADES := 30.0  # rounds

const GUARDED_FOR := 45.0           # rounds of the just guard
const JUST_FOR := 60.0  # rounds in which its first hit counts as one
const THROUGH_FOR := 30.0  # rounds in which hits pass through him then
const UP_AGAIN := 20.0              # rounds in which nothing hits the one who is led when he has got up
const BREAKS_OFF := 40 / 90.0       # the stick pushed so much further within a picture drops an attack he is still walking up for
const SHORTEST_HALT := 0.01         # rounds: a blow with less than that does not make the world stand still
const NEAR := PI / 36                # he strikes when he looks at the target this exactly

enum {NO_PLAN, APPROACH, TURN, ORDERED}
enum {WELL, FLINCHES, FALLS, LIES, RISES, STAGGERS, SMARTS, ENDS, LURES}

static var quick := true           # quick turning, a wish of ours and not the original's; tests switch it off
static var clock := 0.0            # rounds this fight has lasted

var copy := 0  # which of several of the same person
var model := 0                     # which of the figures of this number he has
var side := 0                      # 0 the party, 15 nobody's
var leads := false  # he is the leader of his side
var stands_at := 0                 # his place in the order of the fight
var look_now := PortLasting.FIRST_LOOK      # number of the lasting movement his figure has now (lasting.gd)
var lets_through := false          # others walk through him: his own movement has switched the bumping off
var unhurt := false                # loses no HP at all, whatever the numbers say (bit 23 of the order)
var sure := false                  # his blows never miss by chance (bit 25)
var last_stolen := 0               # Fighter_TakeFirstItem leaves slot zero intact after the last call.
var stolen: Array[int] = []         # things he has stolen, or that were stolen from him, until he has spoken of them (theft.gd)
var robbed := false                # his thing was stolen
var has_along := -1                # that thing, -1 = not chosen yet, 0 = none
var notes: PortFightNotes          # only of the one who is led
var forbidden := 0                 # what the player may not do now, bits of PadBrain_Update: 1 attack, 2 volty blow, 4 volty attack, 8 walk, 10h guard, 20h dodge, 40h another target, 80h hold it, 200h the menu for commands and things
var pressed := 0                   # buttons of this round, by the bits of what is forbidden (refusals.gd); set back by the fight
var counted := [0, 0]              # hits he took, hits he guarded; scripts read them and set them back
var counts_only := 0               # which of the taken ones count: 2 those right after a just guard, 3 volty blows, else all
var by_hand := false               # the player leads him
var head := false                  # he leads the party, also while the player leads somebody else of it
var alone := false                 # the player follows him, but the computer leads (played.gd)
var lent := {}                     # movement -> [set of movements, number there]: spells of others that he has learned
var instead := Callable()          # is asked before his script begins an attack: 0, 1 = done instead of it, below 0 = go on
var brain: PortBrain               # else his script, null = he only gets up again
var breaks_off := Callable()       # a hit breaks off the movement he is in: what that still does (fight.gd, _last_picture)
var told_command := Callable()     # he was given a command and takes it: the mark in his bar
var calls: PortCalls               # what is called out in this fight, null = nothing (tests)
var silence := 0                   # 1 he says nothing, 2 only commands and answers
var thrown_down := false           # he lies because a script wanted it
var orders: PortOrders             # the commands he gives and the orders he has
var links: PortLinks               # the links of this fight
var flight: PortFlight             # he flies: movement 502
var link: PortLinks.Link           # the one he stands in
var _walks_for := 0                # the movement whose reach the walk up is for, when it is no attack: the big spell
var _taken := 1.0                  # speed of the blow or dodge at hand
var _taken_for := -1               # which movement that is, as `moves` counts them
var quick_blows := 1.0              # times the speed of his attack and spell motions (2 in the Wide Link, mind method 75)
var walks_up := 0                  # for an attack: 0 he walks up to the target, 1 he only turns to it, 2 he strikes where he stands (links)
var hidden := false                 # he leads a Guard Link: nobody can aim at him (Fighter_SetHidden)
var in_place := false               # his motions play in place, their way does not move him (Motion_SetWay with 0): a link member at his place
var no_guard := false              # a link forbids it
var no_combo := false              # a link lets him make one blow at a time
var walls_hold := true             # false: neither walls nor closed ground stop him (bit 4 of his body)
var stops_at_walls := false        # he stays where he was instead of sliding along (Fight_TryStep)
var was_linked := false            # he was in a link during this fight; with enough such fights the leader learns his ability (Fighter_NoteLinked, rewards.gd)
var volty := PortVolty.new()  # gauge and square button
var gauge: float:                  # volty, 0 to 100
	get:
		return volty.now()
	## whole numbers only
	set(v):
		volty.put(int(v))
var effects := PortEffects.new()  # ailments, and what he wears does
var around: Array[PortFighter] = []      # everybody in the fight
var by_square := PortVolty.NONE  # what the square button asked for in this round
var signs_due: Array[String] = []  # what is to be seen at him once: "guarded", "back" (signs.gd)
var could_blast := false            # it was possible when he asked: then the wish stays even if it cannot begin in this round
var waits_for_blast := false       # and it has not begun yet
var asks_blast := false            # he wants a volty attack: fight.gd begins it if it is possible
var near := 50.0                   # so close to somebody he walks to counts as there
var may_rise := false              # the script has said so
var _recovers_in := -1             # `begun` of the standing movement that follows a flinch, of all but the player's own fighter
var lies_since := 0.0  # rounds
var beaten_at := -1.0               # and when: round of the fight
var beaten_by: PortFighter          # whose blow took his last HP; null = he lives, or something else than a blow did it, such as poison
var taken := {by = null, damage = -1, kind = 0, time = -1.0, count = 0}      # the last hit; kind: 1 guarded, 2 guard broken, 3 plain, 4 thrown down, 5 defeated
var given := {by = null, damage = -1, kind = 0, time = -1.0, count = 0}      # what his last attack did; by = whom it met
var _goes := {}                    # where the script lets him go
var _faces := {}                   # whom or where he turns to meanwhile
var _snaps := false  # the stick turns him at once in this round
var _detour := 0                   # rounds in which he had to go around somebody
var _round_about := false  # in this round he goes around somebody
var wide := 0.0                    # radius in fights
var pace := LEADER  # times the speed of his walk while no effect changes it: LEADER for the one who is led, 1 for all others
var turns_by := deg_to_rad(7.5)    # in each round
var touches := false  # he stands against somebody
var walls_met := false  # he has met a wall
var blows: PortBlows  # his attacks, null = none
var target: PortFighter:           # whom he aims at
	set(whom):
		if whom != target and whom and calls:
			calls.aimed_at(whom)
		target = whom
var sought := false                # he has picked another target himself since it was heard last (fight_show.gd)
var holds := false                 # and does not let go of by himself
var plan := NO_PLAN  # what he is about to do
var planned := 0                   # which attack
var aimed: PortFighter             # whom that attack is meant for
var striking := false  # an attack runs
var made := 0                      # attacks of this combo so far
var blow := NONE                   # the one that can hit now
var begun := NONE                  # the last blow that has begun since his last attack began; stays when that blow is over and through a big spell (body methods 77 and 78)
var _follows := false                 # the next one is asked for
var _volty_next := false           # and it is the volty blow
var _veer := 0.0                   # confused: so far beside the stick he goes, a new angle every one and a half seconds
var _veers := 0  # rounds since the last new angle
var _may_ask := false  # now the next blow can be asked for
var _arrived := false  # he is near enough
var _kept := 0                     # rounds in which the target is not changed again
var _wait := 0  # rounds until he strikes after turning
var dodging := false               # hits pass through
var _cross := false  # cross was held in the round before
var _again := 0                    # rounds left for the second press of cross, and until the guard begins
var _delay := 0  # rounds cross has to be held yet
var met_open := false               # one of his blows has met somebody who did not guard; fight_camera.gd asks for it and sets it back
var _guard_noted := 0              # rounds in which the wish to guard still counts as guarding, though the movement has not begun
var _guard_met := false            # a blow was guarded by the wish alone: the movement begins at once
var _lengths := [0.0, 0.0]         # how far the stick was pushed in the last two rounds, 0 to 1
var _guard_in := 0                 # rounds until one led by a script begins to guard; 1 = it counts as guarding already
var _dodge := NONE                 # NONE, 0 = turns to the target first, 1, 2 = begins
var values: PortFightValues  # HP, strength and so on
var push := PortThrow.new()        # pushed or thrown
var hurt := WELL                   # what he goes through; then neither stick nor brain counts
var walks_round: Variant = null    # whom he walks round on his way: [place, radius, who] each; null = those he bumps into (tests without a fight)
var grab: PortGrab                 # he holds somebody, null = nobody
var untouchable := false           # hits pass through while he leaps to his place in a link or comes back from defeat
var passes := NONE                 # hits pass through him while this movement of his runs: its script has said so
var spell := PortSpell.new()       # the big spell or miracle he prepares
var defeated := false  # he has no HP left
var fades := false                 # defeated, he has begun to fade away since this was looked at last
var only_falls := false            # so heavy that only his defeat brings him down
var hits: Array = [[0, 0.0], [0, 0.0], [0, 0.0]]      # taken, guarded, taken in the air: how many, how long they still count
var _guarded := 0.0                # rounds left after a hit he guarded: an attack begun meanwhile is a just guard
var _just := 0.0                   # and so long its first hit counts as one
var _through := 0.0                # and hits pass through him
var landed := 0
var guarded_landed := 0
var _met := false                  # this attack has hit somebody, or was guarded
var had_critical := false          # one in each attack
var _comes: Array = []             # the movement that begins with the next round: [number, glide]
var _hold := 0.0  # rounds he still flinches
var _out := 0.0  # rounds of the glide out of it
var _falls_to := 0.0  # which way he turns while he falls, radians
var _faint := 0.0  # rounds until a defeated one fades; below 0 he is fading
var _stopped_dead := false         # killed at once: his movement stands still, and no blow gives him another
var _guards := false               # his movement was the guard in the last round
var _walked_with_cross := false       # the leader of a link has walked while the player held cross
var _rests := false                # defeated, he has lain down once: his last words and the time until he fades have begun, and a further blow does not begin them anew
var entrance: Array[int] = []      # movements of his entrance that are still to come
var entering := 0                  # the one he plays now, 0 = none
var flash := PortGuardFlash.new()    # his flashing after a guarded hit
var returning := false             # brought back, and not quite there yet
var departures := {}               # shared by all fighters, retained across revival
var gone := false                   # defeated, and that is over: the end of a fight asks for it
var _stopped := false              # his blow was guarded: no other follows
var _struck := {}                  # whom this blow has met -> rounds until it can again
var _later: Array = [NONE, 1.0]  # wish and speed for the next round
var _turning := 0.0                # rounds in which he still turns to the one he aims at
var _asked := NONE                 # what the stick wished for in this round, and what is already on its way
var _coming := NONE  # movement that begins with the next round
var _stands_as := STAND                # the movement in which he last stood, usual or ill: he comes back to it after his last step
var uses_thing := false            # he is at using a thing; fight.gd says so before each round
var _meant := NONE                 # the wish before it is asked whether it can be taken now
var _push := Vector2.ZERO  # the stick as it was, to see it change sides
var _good := Vector3.INF  # last place where he could stand
var news: Array = []               # what hits did to him, for the display
var _drops := false                 # he stood firm against this hit (effect 77): its push does not come at all
var done_at := -1.0                # the round in which he has had his turn already; fight.gd notes it


## Is he pushed or thrown through the air? His feet make no steps then, and the cloud and the thud come when it is over (PortTread).
func in_air() -> bool:
	return push.flies()


## Has he come down in this round and bounces? That makes a cloud and a thud as well.
func springs() -> bool:
	return push.springs()


## stick: x to the right, y up, length up to 1; view: direction the camera looks in; others: [place, radius, who] each; strike: the button was pressed; cross, square: are held.
func lead(stick: Vector2, view: float, others: Array, strike := false, cross := false, square := false) -> void:
	_snaps = quick
	by_square = volty.read(square, cross)
	var both := by_square == PortVolty.ASKS_BLAST          # that was his one action in this round, whether it is allowed or not
	pressed |= PortRefusals.BLOW if by_square == PortVolty.ASKS_BLOW else PortRefusals.BLAST if by_square == PortVolty.ASKS_BLAST else 0
	if by_square == PortVolty.ASKS_BLOW and forbidden & 2 or by_square == PortVolty.ASKS_BLAST and forbidden & 4:
		by_square = PortVolty.NONE
	if by_square == PortVolty.ASKS_BLAST:
		_ask_for_blast()
	_veers += 1
	if _veers >= 90:
		_veers = 0
		_veer = PortHarm.luck.call() * TAU
	if effects.holds():
		_press_of_cross(cross, both)
		return
	var confused := effects.at_work() == PortEffects.CONFUSED
	if confused:
		view += _veer
	_coming = _asked
	_carry_out()
	var guard := _read_cross(cross, both)
	var walks_on := stick != Vector2.ZERO and not forbidden & 8      # the pad notes the walk before it asks for the guard, and what has been noted gives way to no guard (PadBrain_Walk, Motion_MayBegin)
	if forbidden & 8 and (confused or not guard):        # he may not walk: on guard the stick turns him all the same, but no confused one
		stick = Vector2.ZERO
	guard = _note_guard(walks_on) or guard
	if _breaks_off(stick.length()) and plan in [APPROACH, TURN] and not cross and not forbidden & 8:
		plan = NO_PLAN
		aimed = null
		_turning = 0
		strike = false                                   # that was his one action in this round
	if guard and plan in [APPROACH, TURN]:               # ends the walk up to somebody
		plan = NO_PLAN
		aimed = null
	if (strike or by_square == PortVolty.ASKS_BLOW) and not cross and _dodge == NONE:
		_wish_to_strike(by_square == PortVolty.ASKS_BLOW)
	_round(guard and not walks_on, others, stick, view)
	_take_wish()


## The buttons while he is hurt or busy, for a round in which lead() does not run: a volty attack is heard only from who could begin an attack now.
## All clocks run on, and a square whose time runs out meanwhile is used up without a volty blow (PadBrain_Update).
func lead_hurt(square: bool, cross: bool) -> void:
	var both := volty.read(square, cross) == PortVolty.ASKS_BLAST
	_press_of_cross(cross, both)
	if both and not forbidden & 4:
		_ask_for_blast()


## Notes the wish for a volty attack, and whether it was possible at that moment (Fight_AskForBlast). The pad passes it on only for who could begin an attack now:
## not in a combo, on the way to somebody, on guard, in a dodge, hurt or with a thing in his hand. Who is confused gets anybody as his target for it (PadBrain_Update).
func _ask_for_blast() -> void:
	if volty.now() < PortVolty.FULL or not can_attack():
		return
	if effects.at_work() == PortEffects.CONFUSED:
		target = effects.anybody(true)
	asks_blast = true
	could_blast = PortBlast.possible(self)


## One round after what the script has decided in it.
func act(others: Array) -> void:
	_snaps = false
	_guard_noted = 0
	if effects.holds():
		return
	spell.tick(self)
	var guard := brain != null and brain.guards and not recovers() and may_guard() and not striking and not dodging and _dodge == NONE
	if not guard or moves.now == GUARD:
		_guard_in = 0
	elif _guard_met:                                     # a blow has met the mere wish: now the movement has to stand
		_guard_met = false
		_guard_in = 0
		moves.begin(GUARD, 0, 0, true)
	elif not _guard_in:                                  # only one who stands may begin; the wish to stand takes two rounds to get through
		_guard_in = (2 if stance() == STAND else 4) * (1 if PortFight.recorded_rate else 2)      # Fighter_MindUpdate counts pictures here, not time
	if guard:
		plan = NO_PLAN
	_coming = _asked
	_carry_out()
	_go_on_dodging()
	_round(guard, others, Vector2.ZERO, INF)
	_take_wish()
	if _guard_in:                                        # the movement begins behind the round after the one in which it was allowed
		_guard_in -= 1
		if not _guard_in:
			moves.begin(GUARD, 5)


## The movement that runs, but standing and walking by their usual numbers 1 to 6 also when an ailment gives him others (51, 103, 153 ..).
func stance() -> int:
	return PortIllWalk.bare(moves.now)


## The wish of the round before becomes a movement: sets out, comes to a halt or guards. An ailment at work may have its own way of standing and walking (ill_walk.gd).
func _take_wish() -> void:
	if _coming == NONE or moves.time < 0 or striking or dodging:         # a wish takes one round to get through, and is lost when a glide has begun
		return
	var n := stance()
	var group := PortIllWalk.group(moves.now) * PortIllWalk.GROUP
	if _coming == WALK and not moves.has(LEFT):          # he has no movement to walk with: the wish finds nothing
		return
	if _coming == WALK and (not n in [SET_OUT, LEFT, LEFT + 1, HALT, HALT + 1] or n == SET_OUT and group != PortIllWalk.walks(self) * PortIllWalk.GROUP):
		PortIllWalk.set_out(self)
	elif _coming == STAND and not n in [HALT, HALT + 1] and not _halt_after(moves.now):
		var to := PortIllWalk.stands(self) * PortIllWalk.GROUP + STAND
		if n in [LEFT, LEFT + 1] and moves.has(group + HALT):      # he halts in the group he walks in (MotionRules_LeaveStop)
			to = group + HALT
		if moves.now != to:
			if n == STAND:
				moves.begin(to, PortIllWalk.STANDS_IN)
			else:
				moves.begin(to, 5 if n == GUARD else 10, 0, true)
	elif _coming == GUARD and n == STAND:                # not out of walking
		moves.begin(GUARD, 5, 0, true)


## The movement with which he comes to a halt when this half of the step is over, 0 = he does not wait for its end. A set with only one of the two uses it for both halves;
## if that is the first, it begins at once, and with neither he stands at once. It is always in the group he walks in, whatever ails him by now (MotionRules_LeaveStop); only the standing after it is that of his ailment.
func _halt_after(n: int) -> int:
	var half := PortIllWalk.bare(n)
	var group := n - half
	if not half in [LEFT, LEFT + 1] or not moves.has(group + HALT + 1):
		return 0
	return group + (HALT if half == LEFT + 1 and moves.has(group + HALT) else HALT + 1)


## Movement and way of this round: the movement goes on, then stick, script or plan say where, then he makes his step.
func _round(guard: bool, others: Array, stick: Vector2, view: float) -> void:
	if moves.begun != _taken_for:                        # a blow and a dodge keep the speed they began with, whatever comes or ends meanwhile (Motion_Begin)
		_taken_for = moves.begun
		_taken = (quick_blows if striking else 1.0) * _speed_for(moves.now)
	moves.speed = _taken if striking or dodging else _pace * _speed_for(moves.now)
	var was := moves.time
	var gone := moves.step()
	var busy := striking or dodging                      # the stick counts again one round after the end
	if stance() == STAND:
		_stands_as = moves.now
	if striking:
		_blow_goes_on(was)
	elif dodging:
		if moves.ended:
			dodging = false
			moves.begin(STAND)
	elif moves.ended:
		if stance() in [STAND, GUARD]:
			moves.time = fmod(moves.time, maxf(moves.moves[moves.now].length, 1))
			moves.ended = false
		elif _coming == STAND and not stance() in [HALT, HALT + 1, SET_OUT] and not _halt_after(moves.now):
			moves.time = moves.moves[moves.now].length
		else:
			var next: int
			if stance() in [HALT, HALT + 1]:                 # he stands as he last did; who walks on sets out from there
				next = _stands_as
				if _coming == WALK:
					var to := PortIllWalk.walks(self) * PortIllWalk.GROUP
					if not moves.has(PortIllWalk.group(_stands_as) * PortIllWalk.GROUP + SET_OUT):
						next = to + LEFT
					elif moves.has(to + SET_OUT):
						next = to + SET_OUT
			elif _coming == STAND and _halt_after(moves.now):
				next = _halt_after(moves.now)
			elif stance() == SET_OUT:
				next = moves.now + LEFT - SET_OUT
			else:
				next = PortIllWalk.other_half(self, _coming == WALK)
			if not moves.has(next):
				next = moves.now
			moves.begin(next, PortIllWalk.CHANGES if stance() in [LEFT, LEFT + 1] and PortIllWalk.group(next) != PortIllWalk.group(moves.now) else 0.0, moves.over())
			gone += moves.carried()
			moves.note_way(gone)
	var by_stick := _snaps and not striking and not dodging
	var facing := wish_heading if by_stick else heading
	if not busy and not striking:
		if plan == APPROACH and not _goes.get("instead", false):
			_go_to_target(others)
			var now := [_meant, _pace]                       # this way comes behind the rest of the round: its wish counts one round later
			_asked = _later[0] if moves.time >= 0 else NONE      # and is not taken while he glides into a movement
			_pace = _later[1]
			_later = now
		elif _dodge != NONE:                                 # he goes on as he went, and turns to the target
			_asked = NONE
		elif is_inf(view):
			_follow_script(guard, others)
		else:
			_read_stick(stick, view)
			if guard and moves.time >= 0 and stance() in [STAND, GUARD]:       # nobody pushes the stick, or he may not walk: then it only turns him
				_asked = GUARD
				gone = Vector3.ZERO
		if not by_stick and absf(wrapf(wish_heading - heading, -PI, PI)) > ASIDE:       # first he has to turn, on the spot
			gone = Vector3.ZERO
	if in_place:
		gone = Vector3.ZERO
	var from := at
	at = _step(from, from + Vector3(gone.z * sin(facing) + gone.x * cos(facing), 0, gone.z * cos(facing) - gone.x * sin(facing)), others)
	if flight:                                           # his attacks dive and climb: that is a way, too; flight.gd brings him back to his height
		at.y = minf(at.y + gone.y, at.y + _high())
	_take_turn()                                         # a blow that spins turns him and not only his picture


## Cross: held = guard, after four rounds; twice = dodge (PadBrain_Update). True = he wants to guard now, and he may: an ailment and the Attack Link
## forbid it, and then the stick walks him as if cross were not held (Fighter_CanGuard, Fighter_Guard).
func _read_cross(held: bool, both := false) -> bool:
	var press := _press_of_cross(held, both)
	var dodge: bool = press[0]
	var guard: bool = press[1]
	if _dodge == NONE and dodge and not forbidden & 0x20 and not plan and not striking and not dodging and moves.has(DODGE):
		_dodge = 0
		aimed = target
		_go_on_dodging(true)
	else:
		_go_on_dodging()
	return guard and not forbidden & 0x10 and _dodge == NONE and not dodging and not striking and may_guard()


## [pressed twice, held long enough for a guard]: cross and its clocks for one round, whatever he does meanwhile (PadBrain_Update). both: square with cross asks for a
## volty attack in this round. The wish for the next blow is taken back only by a cross that means a guard, and where a guard is allowed.
func _press_of_cross(held: bool, both := false) -> Array:
	var fresh := held and not _cross
	_cross = held
	var twice := false
	if fresh:
		twice = _again > 0
		pressed |= PortRefusals.GUARD | (PortRefusals.DODGE if twice else 0)
		_again = 0 if twice else TWICE
		_delay = 4
		if not twice and not both and not forbidden & 0x10:
			_follows = false
	var long := held and not twice and not both and not _delay
	_again = maxi(_again - 1, 0)
	_delay = maxi(_delay - 1, 0)
	return [twice, long]


## The buttons in a round in which neither lead() nor lead_hurt() runs: they do nothing, but their clocks run on.
func lead_aside(square: bool, cross: bool) -> void:
	_press_of_cross(cross, volty.read(square, cross) == PortVolty.ASKS_BLAST)


## While cross is held and he stands, the wish to guard counts as guarding from the first round on, before the movement has begun, and for two
## pictures after it was asked for last (Fighter_Guard, Fighter_MindUpdate). Has a blow met this wish, the movement begins now, without a glide,
## and goes on as long as cross is held. true = that is so: the four rounds of waiting are over. walks_on: the stick is pushed, which goes before any guard.
func _note_guard(walks_on := false) -> bool:
	_guard_noted = maxi(_guard_noted - 1, 0)
	if not _cross or walks_on or forbidden & 0x10 or plan or _dodge != NONE or striking or dodging or spell.state or not stance() in [STAND, GUARD] or not may_guard():
		_guard_met = false
		return false
	_guard_noted = 2 if PortFight.recorded_rate else 4
	if _guard_met and stance() == STAND:
		moves.begin(GUARD, 0, 0, true)
		_coming = NONE
	return _guard_met


## Was the stick pushed more than 40 of 90 further than it was a picture ago? (PadBrain_Update). How far it is now, 0 to 1, is noted.
func _breaks_off(now: float) -> bool:
	var before: float = _lengths[1 if PortFight.recorded_rate else 0]
	note_stick(now)
	return now - before > BREAKS_OFF


## How far the stick is pushed in this round, 0 to 1; also while the world stands still.
func note_stick(now: float) -> void:
	_lengths = [_lengths[1], now]


## Turns to the target, then leaps. begins: it was asked for in this round.
func _go_on_dodging(begins := false) -> void:
	if begins:
		pass
	elif _dodge == 1:
		_dodge = 2
	elif _dodge == 2:
		_dodge = NONE
		aimed = null
		dodging = true
		_asked = NONE
		_coming = NONE
		moves.begin(DODGE, 3)
	if _dodge == 0:
		if not aimed or _off_target() < NEAR:
			_dodge = 1
		else:
			_turn_to_target()


## Towards the one he aims at, twice as fast as usual.
func _turn_to_target() -> void:
	var way := atan2(aimed.at.x - at.x, aimed.at.z - at.z)
	heading = wrapf(heading + clampf(wrapf(way - heading, -PI, PI), -2 * turns_by, 2 * turns_by), -PI, PI)
	wish_heading = heading


## Touch_HitAll: whom his blow meets in this round, and what it does. Everybody once, or again after the time the blow says; who has no HP left and still lies there is met as well. How long the world stands still for it.
## The original looks once a picture, two rounds, and only at the shapes as they stand then (Touch_Update): a blow that opens and closes between
## two pictures meets nobody. At the usual speed that takes a blow shorter than 2/60 s, in the Wide Link one shorter than 4/60 s.
func strike_all(foes: Array) -> float:
	if not striking or blow == NONE or not blows:
		return 0.0
	var hit := blows.hit(moves.now, blow)
	if not hit:
		return 0.0
	for who: PortFighter in _struck.keys():
		_struck[who] -= 1
		if _struck[who] <= 0:
			_struck.erase(who)
	if not PortFight.picture():
		return 0.0
	var still := 0.0
	for f: PortFighter in foes:
		if f in _struck or f.grab or f.passed_through() and not int(hit["bits"]) & PortHarm.ALWAYS:
			continue
		if int(hit["bits"]) & STANDS_ONLY and not f.held_down():
			continue
		if not _aims_at(f, int(blows.attacks[str(moves.now)].get("target", 3))):
			continue
		var pair := blows.meets(self, int(hit["me"]), f)
		if pair and _before(pair[0], pair[1], deg_to_rad(hit["arc"])):
			_struck[f] = int(hit["again"])
			var before := f.news.size()
			if values and f.values:
				f.take(self, hit, blows.attacks[str(moves.now)])
			if (by_hand or f.by_hand) and float(hit["m1a"]) >= SHORTEST_HALT and not (f.news.size() > before and f.news[before].missed):
				still = hit["m1a"]                       # the world stands still only for the one the player leads, and not for a miss
	return still


## Fighters_KeepTouchedBySwingFilter: whether the part that was touched lies within the angle of the blow before the part that strikes, seen from above. Counts from where that part looks,
## not from the striker: a tail strikes backwards. Only the first pair that touches is asked, though another might lie better.
static func _before(own: Transform3D, his: Transform3D, angle: float) -> bool:
	var ahead := Vector2(-own.basis.z.x, -own.basis.z.z).normalized()
	var way := Vector2(his.origin.x - own.origin.x, his.origin.z - own.origin.z).normalized()
	return way.dot(ahead) >= cos(angle / 2)


## Whom an attack is for: 0 its target, 1 himself, 2 all but himself, 3 the other sides, 4 his own side. The confused strike everybody.
func _aims_at(f: PortFighter, whom: int) -> bool:
	if whom in [2, 3, 4] and effects.strikes_all():
		whom = 2
	match whom:
		0: return f == target
		1: return f == self
		2: return f != self
		4: return f.side == side if side != 15 else f == self
	return f.side != side if side != 15 else f != self


## Somebody of the others is defeated by him.
func has_beaten() -> void:
	calls_out(PortCalls.BEATEN)
	if calls and side == 0:
		calls.last = self


## He wants to call out words of that number (calls.gd). false = he does not get his turn, or nobody hears calls here.
func calls_out(number: int) -> bool:
	return calls != null and calls.start(self, number)


## Fighter_TakeHit: guard, damage, flinching, falling, defeat, and the push. Told in `news`. Who is defeated already is struck like anybody, with number, spark and throw, but loses nothing and is not
## defeated again. blast: by a volty attack; then no guard, no effects, no gauge and no spark, and it is neither noted nor counted.
## shot: the place of the missile of `by` that hits, INF = he strikes himself; with a missile he, his brain and his notes hear nothing of it, only the lessons and the one who is hit do.
func take(by: PortFighter, hit: Dictionary, attack: Dictionary, blast := false, shot := Vector3.INF) -> void:
	var sent := shot != Vector3.INF
	var before := news.size()
	var had_any := not defeated
	_take(by, hit, attack, blast, shot)
	var d: Dictionary = news[before]
	if blast:
		d.quiet = true
	else:
		d.by = by
		d.hit = hit
	if d.missed:
		return
	if not blast and not sent:
		if d.how == PortHarm.GUARDED:
			by.guarded_landed += 1
		else:
			by.landed += 1
	if not int(hit["damage"]):                           # help, or an ailment alone: it has met him, and lessons count it
		if not blast:
			by._met = by._met or not sent
			_count_taken(by, attack, int(d.how), false)
		return
	if by.orders:
		by.orders.doubt.note_hit(by, self, by.orders.at_hand())
	if d.how != PortHarm.GUARDED and not sent:
		by.met_open = true
		if by.brain:
			by.brain.blow_met()
	if blast:
		return
	PortVolty.earn(by, self, d.damage, d.base, PortVolty.is_blow(by, attack))
	var kind: int = 4 if d.begun in [PortHarm.FALLS, PortHarm.FLINCHES] else 5 if defeated and had_any else 1 if d.how == PortHarm.GUARDED else 2 if d.how == PortHarm.BROKEN else 3
	if not d.stopped:
		taken = {by = by, damage = d.damage, kind = kind, time = clock, count = taken["count"] + 1}
	if not sent:
		given_by(by, kind, d.damage)
		by._met = true
	_count(by, attack, d)


## What lessons ask for: hits taken and guarded, and what the one who is led has done. d: what is told of the hit in `news`.
func _count(by: PortFighter, attack: Dictionary, d: Dictionary) -> void:
	var how := int(d.how)
	if how == PortHarm.GUARDED:
		_guarded = GUARDED_FOR
		_count_taken(by, attack, how, false)
		return
	var just := by._just > 0
	by._just = 0
	just = just and int(attack["kind"]) == 0
	if by.notes:
		by.notes.hit(by.made)
		by.notes.after_guard += int(just)
		by.notes.broke += int(d.begun == PortHarm.GUARD_BROKEN)
	_count_taken(by, attack, how, just)


## Hits he has guarded and hits he has taken; of these only the kind the lesson asks for. attack: the one of `by` that has hit. just: struck right after a just guard.
func _count_taken(by: PortFighter, attack: Dictionary, how: int, just: bool) -> void:
	if how == PortHarm.GUARDED:
		counted[1] += 1
	elif not (counts_only == 2 and not just or counts_only == 3 and not PortVolty.is_blow(by, attack)):
		counted[0] += 1


## Fighter_JustGuard: an attack that is begun just after a guarded hit; for half a second nothing hits him.
func _just_guard() -> void:
	if _guarded > 0:
		_guarded = 0
		_through = THROUGH_FOR
		_just = JUST_FOR
		signs_due.append("guarded")
		flash.begin()


## Told to the notes of the lessons; a just guard is over.
func _attack_ends(combo_over: bool) -> void:
	if notes:
		notes.ends(planned, _met, combo_over)
	_just = 0
	_met = false
	landed = 0
	guarded_landed = 0
	if combo_over:
		_stopped = false                                 # not when the next one begins: a missile of his may be guarded when its attack is long over, and then his next combo has one blow (Fighter_MotionChanged)


## Notes with the striker what his blow did.
func given_by(by: PortFighter, kind: int, damage: int) -> void:
	by.given["by"] = self
	by.given["kind"] = kind
	by.given["damage"] = damage


## A hit has met him: guard, critical, damage, and whether he flinches or falls. blast: it comes from a Volty blast, not from a blow.
## shot: where the missile is that hits him, Vector3.INF = it is a blow. He guards against the missile and is pushed away from it, not from the one who shot; and a missile never makes a critical hit. Fighter_TakeHit.
func _take(by: PortFighter, hit: Dictionary, attack: Dictionary, blast: bool, shot := Vector3.INF) -> void:
	var bits := int(hit["bits"])
	var struck_from := by.at if shot == Vector3.INF else shot
	var way := atan2(at.x - struck_from.x, at.z - struck_from.z) if not blast else heading + PI
	var stopped := effects.stops(int(attack["kind"]))      # a barrier
	var firm := effects.lucky(77)
	var off := absf(wrapf(way - heading, -PI, PI))       # 0 = struck from right behind
	var in_air := push.flies()
	var act := PortHarm.NOTHING if stopped or bits & PortHarm.NO_FLINCH else PortHarm.FALLS if bits & PortHarm.DOWN and not only_falls and not firm else PortHarm.FLINCHES
	var how := PortHarm.OPEN
	if not blast and (moves.now == GUARD or state() == 5 or effects.has(97)) and not bits & PortHarm.NO_GUARD and (off >= PI / 3 or effects.has(76)):
		if bits & PortHarm.BREAKS and not effects.lucky(76):
			how = PortHarm.BROKEN
			act = PortHarm.GUARD_BROKEN
		else:
			how = PortHarm.GUARDED
			act = PortHarm.NOTHING
			by._follows = false
			by._stopped = true
			_guard_met = moves.now != GUARD and state() == 5
	var aims := hit
	if by.sure and not bits & PortHarm.SURE:
		aims = hit.duplicate()
		aims["bits"] = bits | PortHarm.SURE
	var d := PortHarm.damage(by.values, values, attack, aims, how, hits[0][0], hits[1][0], by.effects.much(110) if blast else 0.0) if not stopped else {damage = 0, missed = false, critical = false, base = 0, element = 0}
	if d.critical:
		if by.had_critical or shot != Vector3.INF:
			d.critical = false
		else:
			by.had_critical = true
			d.damage = int(d.damage * PortHarm.CRITICAL)
	d.how = how
	d.stopped = stopped                                  # by a barrier
	d.begun = PortHarm.NOTHING                           # what he really begins to do for it
	news.append(d)
	if stopped:
		d.act = PortHarm.NOTHING
		if int(hit["damage"]) and not blast:             # the barrier lets nothing through, but the blow counts as one in a row
			_one_more_in_a_row(how, in_air)
		return
	if d.missed:
		return
	thrown_down = false                                  # from now on he lies because of this hit
	if how != PortHarm.GUARDED and int(attack["kind"]) == 0 and not effects.ailment in [PortEffects.WELL, PortEffects.DEFEATED] and effects.lucky(74):
		by.effects.fall_ill(effects.ailment, 3.0)
	if how == PortHarm.GUARDED and effects.lucky(78):
		d.damage = 0
	if d.element and effects.much(ELEMENTS_LESS[d.element]):
		d.damage = int(PortHarm.cut(d.damage * PortHarm.cut((100 - effects.much(ELEMENTS_LESS[d.element])) / 100.0)))
	if d.damage < PortHarm.HURTS_LITTLE * values.most_hp() and act == PortHarm.FLINCHES and not by.effects.has(128):
		act = PortHarm.NOTHING
	if int(hit["damage"]):
		effects.shaken_by(act == PortHarm.FALLS, blast)
	if not blast and how != PortHarm.GUARDED:
		if _feel(by, hit, d) and effects.ailment == PortEffects.BLAZING and not in_air and act in [PortHarm.NOTHING, PortHarm.FLINCHES]:
			act = PortHarm.BURNT                         # this blow has set him on fire: he shows that instead of flinching
	var falls_now := false                               # these were his last HP
	if int(hit["damage"]):
		if not blast:
			by.effects.pain = d.damage
		var lay := defeated
		if effects.lose(d.damage):
			falls_now = true
			_faints()
			beaten_by = by
			beaten_at = clock
			act = PortHarm.FALLS
			if by != self and by.side != side:
				by.has_beaten()
		elif not lay and not blast and how != PortHarm.GUARDED and by != self:
			_weak(by, d.damage, d.base)
	elif not hit["back"] and not act:                    # help, or an ailment alone
		d.act = act
		return
	if effects.holds() and act == PortHarm.FLINCHES:                # he cannot move
		act = PortHarm.NOTHING
	d.act = act
	var strength := minf(hit["back"], 10) * 20
	if strength > 0.02:
		strength += 20 * by.effects.much(63)
	if in_air:
		var n: int = hits[2][0]
		strength *= PortHarm.IN_AIR[n] if n < 5 else 0.0
		if n >= 5 and act == PortHarm.FALLS:
			act = PortHarm.FLINCHES
		strength = maxf(strength, 0.01)
	push.prepare(strength, deg_to_rad(hit["up"]), way)
	if act and hurt != FALLS and (in_air or not flight and not held_down()):      # thrown, or in a leap of his own; those who hover only flinch
		act = PortHarm.NOTHING if only_falls else PortHarm.FALLS
	if hurt == LIES and act:
		act = PortHarm.FALLS
	if falls_now:
		act = PortHarm.FALLS if not _takes_leave() else PortHarm.NOTHING
	elif hurt == ENDS:
		act = PortHarm.NOTHING
	var side := int(off <= PI / 2) if not in_air else clampi(moves.now / BEHIND, 0, 1)
	_drops = firm                                        # Fighter_TakeHit hands it to Fighter_BrakeFlight as "only drop"
	if _be_hurt(act, side, way, in_air, blast):
		d.begun = act
	_drops = false
	if int(hit["damage"]) and not blast:
		_one_more_in_a_row(how, in_air)


## Counts a blow among those in a row: taken or guarded, and those taken in the air; these are forgotten only when he is no longer in the air.
func _one_more_in_a_row(how: int, in_air: bool) -> void:
	for i in 3:
		if i == int(how == PortHarm.GUARDED) or i == 2 and in_air and how != PortHarm.GUARDED:
			hits[i] = [hits[i][0] + 1, INF if i == 2 else IN_ROW]


## Who hits or is hit so little may say so.
func _weak(by: PortFighter, damage: int, base: int) -> void:
	if not calls:
		return
	if damage < base / 8 and randi() % 100 < 10:
		by.calls_out(PortCalls.WEAK_BLOW)
	if PortCalls._share(self) >= 0.5 and damage < values.most_hp() / 20 and randi() % 100 < 10:
		calls_out(PortCalls.WEAK_HIT)


## The effects of a blow: its own, HP for the striker, and those of his weapon. d: what is told of it. true = one ailment has taken hold; the others of this
## blow are not tried any more (Effect_Start).
func _feel(by: PortFighter, hit: Dictionary, d: Dictionary) -> bool:
	var all: Array = hit["effects"].duplicate()
	if by != self and by.effects.much(24) > 0:
		all.append([PortEffects.FROM_STRIKER << 12 | 24, by.effects.much(24), 0])
	if not int(hit["bits"]) & PortHarm.NOT_BY_WEAPON and by.values.weapon and int(by.values.weapon["effect"]) >> 12 == PortEffects.WEAPON:
		all.append([by.values.weapon["effect"], by.values.weapon["whole"], by.values.weapon["value"]])
	effects.felt = 0
	var ill := false
	for e: Array in all:
		var effect := int(e[0]) & 0xfff
		if ill and effect >= PortEffects.PARALYZED and effect <= PortEffects.CURSED:
			continue
		ill = effects.start(e, by, d.damage, d.base) or ill
	d.stolen = effects.felt & PortEffects.STOLEN != 0
	effects.say_felt(by)
	return ill


## He has no HP left, whether he already falls or not (Fighter_IsAlive).
func without_hp() -> bool:
	return defeated or int(values.record["hp"]) <= 0


## His HP are gone.
func _faints() -> void:
	defeated = true
	effects.fall()


## All HP are gone without a blow, as by poison: he falls where he stands, at the pace of the movement; who hovers or is in a leap is thrown back a little (Fighter_LoseHpAndFall).
func die() -> void:
	_faints()
	if _takes_leave():
		return
	if not push.flies():                                 # a flight that is on is not disturbed
		push.prepare(0.0 if held_down() else 5.0, 0.0 if held_down() else 0.9599311, heading + PI)
	_be_hurt(PortHarm.FALLS, 0, heading + PI, false)


## Killed at once (Fighter_Kill): he stops where he stands, neither falls nor calls, and begins to fade; the one who is led stays.
func goes_at_once() -> void:
	_faints()
	_drop_all()
	_comes = []
	hurt = LIES
	moves.speed = 0
	_stopped_dead = true
	_rests = true
	_faint = 1


## Defeated, and alive again: he stands there, fades in, and until then nobody can meet him.
func come_back(points: int) -> void:
	stolen.clear()
	last_stolen = 0
	_forget_departed()  # Revival reuses this object even if the fade was skipped.
	defeated = false
	beaten_by = null
	gone = false
	_rests = false
	_stopped_dead = false
	shown = true
	returning = true
	signs_due.append("back")
	hurt = WELL
	_faint = 0
	_begins_anew()
	effects.ailment = 0
	effects._note()
	if orders:
		orders.forget()
	values.record["hp"] = 0
	effects.gain(maxi(points, 1), BACK_SEEN)
	_drop_all()
	untouchable = true
	moves.begin(STAND, 0, 0, true)
	clear = 0.0
	if not paint:
		paint = PortPaint.of_moves(moves)
	brighten(1, 0)                                       # he had gone black, and only grows solid again
	paint.set_out(PortPaint.OPACITY, PortPaint.OURS, [], Vector3.ZERO, Vector3.ONE, FADES, false, false)
	note(true)


## What he has met with in this fight is forgotten, as he is a new fighter: hits he took and gave, whom he aimed at. What stands in his record stays: level, things worn, points of friendship.
func _begins_anew() -> void:
	var weight := push.weight
	var drag := push.drag
	push = PortThrow.new()
	push.weight = weight
	push.drag = drag
	target = null
	holds = false
	aimed = null
	counted = [0, 0]
	taken = {by = null, damage = -1, kind = 0, time = -1.0, count = 0}
	given = {by = null, damage = -1, kind = 0, time = -1.0, count = 0}
	hits = [[0, 0.0], [0, 0.0], [0, 0.0]]
	_guarded = 0
	_just = 0
	_through = 0
	beaten_at = -1.0
	lies_since = 0
	thrown_down = false
	may_rise = false


## Has a blow of this attack met somebody, a guarded one too?
func has_met() -> bool:
	return _met


## He is taken out of the fight with the HP he has: not defeated, nothing is got for him (Actor_away, script 3 of set 20 of his own file).
func leaves() -> void:
	if not gone and side != 15:
		departures[side] = departures.get(side, 0) + 1
	gone = true
	shown = false
	target = null
	_forget_departed()


## Fighter_BodyForget (203afee0). Only references disappear, not the orders or hit data.
func _forget_departed() -> void:
	for other in around:
		if other.target == self:
			other.target = null
		if other.taken.by == self:
			other.taken.by = null
		if other.given.by == self:
			other.given.by = null
		if other.orders:
			for order: Array in other.orders.lasting + other.orders.timed:
				if order[1] == self:
					order[1] = null


## Somebody who is called joins the fight: he fades in over so many rounds, plays these movements one after the other and only then thinks. untouched: nothing hits him before that.
func join_in(first: Array[int], rounds: float, untouched: bool) -> void:
	entrance.assign(first.filter(func(n: int) -> bool: return moves.has(n)))
	returning = true
	untouchable = untouched
	if rounds > 0:
		clear = 0.0
		if not paint:
			paint = PortPaint.of_moves(moves)
		paint.set_out(PortPaint.OPACITY, PortPaint.OURS, [], Vector3.ZERO, Vector3.ONE, rounds, false, false)
	entering = 0
	if entrance:
		entering = entrance.pop_front()
		moves.begin(entering)


## One round of the movements of his entrance. false = they are over, or he has none.
func enters() -> bool:
	if not entering or moves.now != entering:            # a blow has broken it off
		entering = 0
		return false
	moves.step()
	if moves.ended:
		entering = entrance.pop_front() if entrance else 0
		moves.begin(entering if entering else STAND)
	return true


## Defeated, and he is fading by now. Until then he loses the colour of ice, stone or ropes like everybody else: Defeat only cures him first (Fighter_SetAilment), and a cure lets it go in 30 rounds.
func vanishes() -> bool:
	return _faint < 0


## One round of coming back after Celestial Nectar: he fades in, and nothing hits him until he is whole. One who joins plays his entrance to its end, too.
func return_on() -> void:
	if entering and clear >= 1:
		return
	step_fades()
	if clear >= 1 and not entering:
		returning = false
		untouchable = false


## His script has thought while an ailment holds him: what it wants him to do is refused.
func refuses() -> void:
	_goes = {}
	_faces = {}
	_asked = NONE


## An ailment holds him still from now on, in the pose he has just then: in the middle of a step, a blow or a fall (Fighter_Freeze, Motion_Freeze). What he was doing and
## what was to follow is dropped. A flight that is on goes on without him.
## Only a big spell he is letting go waits, and goes on afterwards (Fighter_DropAction).
func be_held() -> void:
	if spell.state == PortSpell.GONE:
		return
	stop()
	_comes = []


## It holds him no longer: from that pose he goes over into standing (Motion_Unfreeze, Motion_UpdateFight), also when he lay.
func be_freed() -> void:
	if not defeated and spell.state != PortSpell.GONE:
		_be_well(FREED)


## Drops all he was doing.
func stop() -> void:
	halt()
	_drop_all()


## Burning hurts: only when he stands, walks, is about to attack or walks up to use a big spell or miracle, which is broken off by it (Blaze_Update). Not while he uses a thing, which goes on (Fighter_HurtByBlaze). true = he shows it.
func smart() -> bool:
	if uses_thing or not state() in [1, 2, 3, 4] or not moves.has(HURTS):
		return false
	_comes = [HURTS, 5.0]
	stop()
	hurt = SMARTS
	_cry(true)
	return true


## May a volty attack begin as far as he himself is concerned? He has one, and does not wait since his gauge became full. What he is doing is not asked: it may begin in a combo, a dodge, a flinch or
## while he lies. The original asks for movement 11 in his set, which is there exactly when he has the attack (Fighter_CanBreakOff, MotionTable_FillKind3).
func can_break_off() -> bool:
	return PortBlast.has(self) and volty.waits <= 0


## Is the sign of a full gauge due over him? Only for those who do not belong to Jack, and not while he is cursed, falls, lies, stands up or is defeated (the end of Fighter_MindUpdate).
func shows_full() -> bool:
	return side != 0 and shown and not defeated and gauge >= PortVolty.FULL and PortBlast.has(self) and effects.ailment != PortEffects.CURSED and not state() in [0, 9, 10, 11, 12]


## Leaves whatever he is in, also a flinch, a flight or lying, for a volty attack that no film shows: he stands on the floor, and nothing of it goes on afterwards.
func leave_all() -> void:
	stop()
	_comes = []
	_hold = 0
	if push.flies():
		if not flight:
			at.y += _high()
			on_ground = true
		push.stop()
	if hurt:
		_be_well(0)


## It hurts while something has been called out for a second or longer: that is over with a cry. anybody: whoever is talking (Fighter_HurtByBlaze), else only he himself (Fighter_TakeHit).
func _cry(anybody := false) -> void:
	if calls and calls.heard >= 60 and (anybody or calls.row[0].who == self):
		calls_out(PortCalls.CRY)


## Can he guard now? His movements have a guard, no ailment and no link forbids it.
func may_guard() -> bool:
	return moves.has(GUARD) and effects.lets(PortEffects.LETS_GUARD) and not no_guard


## Is this attack allowed now? Some ailments forbid blows, not everything else.
func may_attack(n: int) -> bool:
	return effects.lets(PortEffects.LETS_ATTACK) or not int(blows.attacks.get(str(PortBlows.motion(n)), {}).get("kind", 0)) in [0, 1, 10]


## Motion_Defeated: his set has a movement of its own for the defeat, which nothing breaks off. Then there is no fall, no last word and no fading, but for five whose movement does it itself at its end (lasting.gd): he is gone when it is over; the one who is led stays
## as he is then. false = it has none.
func _takes_leave() -> bool:
	if not moves.has(DEFEAT):
		return false
	_ends_it()
	_comes = [DEFEAT, _out if hurt == FLINCHES else 5.0]
	_drop_all()
	hurt = ENDS
	return true


## Does he prepare a big spell? Pain from fire does not break that off, only a flinch or a fall; a miracle it does.
func _prepares_big() -> bool:
	return spell.state in [PortSpell.BEGINS, PortSpell.WAITS, PortSpell.COUNTS] and not spell.miracle


## Begins to flinch, to fall or to stagger. What runs may be broken off by what the table of the original allows (Motion_MayBegin): by a fall everything but the leave of the defeated, also getting up;
## by a flinch all but falling and lying; by pain from fire also a stagger and getting up, but no flinch, no other pain and no big spell in preparation. act: of PortHarm, side: 1 = from behind, way: radians he is pushed to, blast: by a volty attack,
## whose push also takes one who stands firm. true = the movement for it begins, false = it may not or he has none; then only the flight is braked.
func _be_hurt(act: int, side: int, way: float, in_air: bool, blast := false) -> bool:
	var begins := false
	if _stopped_dead:
		push.brake(_drops and not blast, in_air)
		return false
	if act in [PortHarm.FLINCHES, PortHarm.GUARD_BROKEN, PortHarm.BURNT]:
		_cry()
	var stays := hurt in [FALLS, LIES, ENDS]
	if act == PortHarm.FLINCHES:
		var n := _of_side(FLINCH, side)
		if hits[0][0] < PortHarm.FLINCH.size() and n and not stays:
			var times: Array = PortHarm.FLINCH[hits[0][0]]
			if hurt != FLINCHES or _comes or moves.now != n:
				_ends_it()
				_comes = [n, times[0]]
			_hold = times[0] + times[1]
			_out = times[2]
			_drop_all()
			hurt = FLINCHES
			begins = true
		push.brake(_drops, in_air)
	elif act == PortHarm.FALLS:
		var n := _of_side(FALL, side)
		if n:
			_ends_it()
			_comes = [n, 4.0]
			_drop_all()
			hurt = FALLS
			begins = true
			_falls_to = way + (0.0 if side else PI)
			if done_at != clock:                             # the first turn is that of his own round; a missile, or a striker who comes after him, hits when it is over
				_turn_to_fall()
		else:
			push.brake(_drops, in_air)
			if defeated and _faint >= 0 and not gone:    # nothing to fall with: he goes at once
				_drop_all()
				hurt = LIES
				_faint = 1
				_rests = true
	elif act == PortHarm.BURNT:
		if moves.has(HURTS) and not hurt in [FLINCHES, FALLS, LIES, SMARTS, ENDS] and not _prepares_big():
			_ends_it()
			_comes = [HURTS, 5.0]
			_drop_all()
			hurt = SMARTS
			begins = true
		push.brake(false, false)
	elif act == PortHarm.GUARD_BROKEN:
		if moves.has(BROKEN) and _may_stagger():
			_ends_it()
			_comes = [BROKEN, 6.0]
			_drop_all()
			hurt = STAGGERS
			begins = true
		push.brake(false, false)
	else:
		push.brake(_drops and not blast, in_air)
	return begins


## The movement he is in is broken off by a hit; before he drops what he was doing, so that it still counts as his attack. Once, however many hits come in one picture.
func _ends_it() -> void:
	if not _comes and breaks_off.is_valid():
		breaks_off.call(self)


## Motion_BreakGuard, the row "guard broken" of Motion_MayBegin: he only staggers when his movement is standing or guarding. Who guards by an effect alone
## (97) while he walks, strikes, dodges or is hurt goes on with that, and so does one whom an ailment holds still.
func _may_stagger() -> bool:
	return stance() in [STAND, GUARD] and not hurt and not spell.state and not striking and not dodging and not effects.holds()


## The movement for this side, else that for the other, 0 = he has neither.
func _of_side(number: int, side: int) -> int:
	for n: int in [number + BEHIND * side, number + BEHIND * (1 - side)]:
		if moves.has(n):
			return n
	return 0


## Attack, spell, dodge, guard and walk are over.
func _drop_all() -> void:
	if grab:
		grab.end(false)
	spell.drop()
	if effects.deadly:
		effects.kill()
	plan = NO_PLAN
	aimed = null
	if striking:
		_attack_ends(true)
	striking = false
	dodging = false
	made = 0
	blow = NONE
	_turning = 0
	_follows = false
	_dodge = NONE
	_guard_in = 0
	_guard_noted = 0
	_guard_met = false
	_asked = NONE
	_coming = NONE
	_later = [NONE, 1.0]
	_goes = {}
	_faces = {}


## Nine degrees a round towards the way he falls.
func _turn_to_fall() -> void:
	heading = rotate_toward(heading, _falls_to, PI / 20)
	wish_heading = heading


## Speed of a movement that begins now: the paralyzed do everything at half of it, only not falling down (Motion_SpeedOf). An ailment that comes or ends meanwhile changes nothing until the next begins.
func _speed_for(n: int) -> float:
	return 0.5 if effects.slow() and n % BEHIND != FALL else 1.0


## One round of flinching, falling, lying or getting up.
func suffer() -> void:
	lies_since = lies_since + 1 if hurt == LIES else 0.0
	if effects.holds():                                  # stiff in the middle of it
		return
	if hurt == FALLS:
		_turn_to_fall()
	if hurt == FLINCHES:
		_hold -= 1
	if _comes:
		if hurt == FALLS and not held_down():
			at.y -= moves.lands()                            # he falls from where he has leapt to
		moves.speed = _speed_for(_comes[0])
		moves.begin(_comes[0], _comes[1], 0, true)
		_comes = []
		if hurt == FALLS:
			_orders_at(-INF)
		return
	if defeated and _faint > 0:                          # also when a blow throws him about meanwhile (Defeat_Update)
		_faint = maxf(_faint - 1, 0.5) if calls and calls.find(self, PortCalls.LIES) else _faint - 1      # what he says is heard to its end
		if _faint <= 0 and by_hand:                      # the one who is led stays where he lies
			_faint = 0
			gone = true
		elif _faint <= 0:
			vanish(FADES)
			fades = true
			_faint = -1
	elif _faint < 0:
		step_fades()
		if clear <= 0 and not gone:
			leaves()
	var was := moves.time
	var way := moves.step()
	if flight and not held_down():                       # getting up some of them rise to their height again
		at.y = minf(at.y + way.y, at.y + _high())
	_take_turn()
	_orders_at(was)
	match hurt:
		FLINCHES:
			moves.time = minf(moves.time, 0)
			if _hold < 0:
				_be_well(_out)
				if not _is_players():
					_recovers_in = moves.begun
		STAGGERS, SMARTS, LURES:
			if moves.ended:
				_be_well(0)
		FALLS:
			if moves.ended and not push.flies():
				hurt = LIES
				may_rise = false
				if defeated and not by_hand and not _rests:
					calls_out(PortCalls.LIES)
				elif not defeated and by_hand and calls:
					var friend := calls.companion()
					if friend:
						friend.calls_out(PortCalls.HELP_HIM)
				if not defeated:
					_faint = 0.0
				elif not _rests:
					_faint = LIES_FOR
					_rests = true
				_hold = 1
				var lies := LIE + moves.now / BEHIND * BEHIND
				if moves.has(lies):
					untouchable = false
					moves.speed = _speed_for(lies)
					moves.begin(lies)
					_orders_at(-INF)
			elif moves.ended:
				moves.time = moves.moves[moves.now].length
		LIES:
			var rise := RISE + moves.now / BEHIND * BEHIND
			if moves.ended and (defeated or moves.now % BEHIND == FALL):      # who has no movement for lying stays at the end of his fall
				moves.time = moves.moves[moves.now].length
			if defeated:
				pass
			elif _hold > 0:
				_hold -= 1
			elif not may_rise and brain and not brain.fault:      # he waits for the word of his script (Fighter_StandUp)
				pass
			elif not moves.has(rise):                        # and glides into standing when he has no movement for it (Motion_StandUp)
				_be_well(LIES_TO_STANDS)
			else:
				hurt = RISES
				moves.speed = _speed_for(rise)
				moves.begin(rise)
				_orders_at(-INF)
		RISES:
			if moves.ended:
				_be_well(0)
				if by_hand:
					_through = UP_AGAIN
		ENDS:
			if moves.ended:
				moves.time = moves.moves[moves.now].length
				if by_hand:
					gone = true
					shown = true
				elif not gone:
					leaves()


## The fight he was in goes: he lets go of everybody else and of what holds him.
func lets_all_go() -> void:
	around.clear()
	walks_round = null                                     # it names the other fighters, and theirs name him: a ring that would never be freed
	target = null
	aimed = null
	link = null
	links = null
	calls = null
	told_command = Callable()
	breaks_off = Callable()
	instead = Callable()
	taken.by = null
	given.by = null
	_struck = {}
	_goes = {}
	_faces = {}
	beaten_by = null
	spell.on = null
	effects.me = null
	if brain:
		brain.me = null
		brain.remembered = null
		brain._target_before = null
		brain = null
	if orders:
		orders.me = null
		orders.on = null
		orders.about = null
		orders = null


## He stands again and can do everything. glide: rounds the movement takes to go over into standing.
func _be_well(glide: float) -> void:
	thrown_down = false
	hurt = WELL
	untouchable = false
	passes = NONE
	moves.speed = _speed_for(STAND)
	moves.begin(STAND, glide, 0, true)


## Do ordinary hits pass through him now? (Fighter_IgnoresHit)
func passed_through() -> bool:
	return dodging or untouchable or _through > 0 or passes == moves.now


## Order 0c of a movement: from now on hits pass through him or do so no longer (Fighter_SetUntouchable). It ends with the movement in any case. Whom a script has thrown down can be struck while he falls and lies.
func _let_through(on: bool) -> void:
	if on and thrown_down and moves.now % BEHIND in [FALL, LIE]:
		return
	passes = moves.now if on else NONE


## What the script of the movement orders since the time `was`: hits pass through him, or the throw begins.
func _orders_at(was: float) -> void:
	if was == -INF:
		passes = NONE
	for o: Array in blows.orders.get(moves.now, []):
		if o[0] > maxf(moves.time, 0) or o[0] <= maxf(was, 0) and was > -INF:       # -INF = the movement begins: what stands at 0 is done then
			continue
		if o[1] == PortBlows.THROUGH:
			_let_through(o[2] == 1)
		elif o[1] == PortBlows.THROWN and hurt == FALLS:
			push.begin(o[4].slice(1), moves.time)
			if push.flies():                             # a throw without speed is none: he falls over where he is
				on_ground = false
			moves.speed = push.hurry(_high())


## His figure for this round. The part that carries the way of a movement lifts it only in a leap: while the floor holds him, and while he is thrown, the original keeps that height out (a fall has up to 80 cm of it),
## and with those who hover it is part of their way.
func note(jumped := false) -> void:
	moves.lifts = flight != null or held_down()
	moves.leaps_from = blows.leaps_from(moves.now, moves.time) if blows and not moves.lifts else -1.0
	super(jumped)


## Does the floor hold him (bit 2 of a body)? It does not while he leaps or hovers. Who is thrown counts as held (Flight_Update; a throw leaves the bit alone).
func held_down() -> bool:
	if flight:
		return push.flies() or effects.holds()
	return blows == null or blows.on_floor(moves.now, moves.time)


## Cm above the floor, 0 where there is none.
func _high() -> float:
	ground.under(at)
	return ground.y - at.y if ground._open() else 0.0


## The push of this round, after everybody has moved, and the counts of hits.
func slide(others: Array) -> void:
	_guarded = maxf(_guarded - 1, 0)
	_just = maxf(_just - 1, 0)
	_through = maxf(_through - 1, 0)
	for h: Array in hits:
		h[1] -= 1
		if h[1] <= 0:
			h[0] = 0
	if _guards and moves.now != GUARD:                   # Fighter_MotionChanged: out of the guard, and its hits in a row are forgotten
		hits[1] = [0, 0.0]
	_look_before_guard()
	_guards = moves.now == GUARD
	if not push.flies():
		hits[2] = [0, 0.0]
	if not push.moves():
		return
	var flew := push.flies()
	var before := push.state
	var way := push.step(_high() if flew else 0.0)
	at = _step(at, at + way, others)
	if flew:
		at.y += minf(_high(), 0)
	if push.state != before:
		on_ground = not push.flies()
		moves.speed = push.hurry(_high())


## The leader of a link who has walked with cross held turns to his target when he begins to guard (Fighter_MindUpdate, Fighter_MotionChanged: +2c4).
func _look_before_guard() -> void:
	if not link or link.leader() != self or not by_hand or alone or not links or not links.cross_held:
		_walked_with_cross = false
	elif state() == 2:
		_walked_with_cross = true
	if _walked_with_cross and moves.now == GUARD and not _guards:
		if target:
			wish_heading = atan2(target.at.x - at.x, target.at.z - at.z)
		_walked_with_cross = false


## Can one aim at him? Not while his own script forbids it or a Guard Link hides him (Fighter_CanBeTarget). Blows and shots that meet him by the way still do.
func aimable() -> bool:
	return not hidden and not effects.has(PortEffects.NO_AIM)


## Nobody can aim at him from now on, and all who did lose him as their target; or one can again (Fighter_SetHidden).
func hide_away(on: bool) -> void:
	if on and not hidden:
		lose_from_sight()
	hidden = on


## All people who aim at him lose their target; what has a number from 2000 on keeps it (Fighters_KeepAimingAt, Fighters_KeepPeople).
func lose_from_sight() -> void:
	for f in around:
		if f.target == self and f.id < 2000:
			f.target = null


## PadBrain_PickTarget: the nearest enemy he looks at, the farther away the straighter; without a target the nearest of all.
## busy: he does something that state() does not tell, so a target that lives stays.
func pick(foes: Array, press := false, busy := false) -> void:
	var before := target
	if not forbidden & 0x40:
		_pick(foes, busy)
	if not target or target != before:                   # PadBrain_Update: R1 holds him or lets him go
		holds = false
	elif press and not forbidden & 0x80:
		holds = not holds


## Keeps the target he has while he may, else looks for a new one, every ten rounds at most.
func _pick(foes: Array, busy := false) -> void:
	if target and not target in foes and not _may_stay(target, foes):
		target = null
	if target:
		if holds:
			return
		if _kept > 0:
			_kept -= 1
			return
		if busy or not state() in [1, 2, 5]:             # only while he stands, walks or guards
			return
		if not foes:                                     # a friend, and nobody else is there
			target = null
	var first: PortFighter = null
	var near := INF
	var found: PortFighter = null
	var found_at := INF
	for f: PortFighter in foes:
		var far := at.distance_to(f.at)
		if far < near:
			near = far
			first = f
		var within := 0.0087266462 + 1.038471 - sqrt(1.0784219 * far / 1500)
		if _flat(at, f.at) <= 1500 and far < found_at and absf(wrapf(atan2(f.at.x - at.x, f.at.z - at.z) - heading, -PI, PI)) < within:
			found_at = far
			found = f
	if not found and not target:
		found = first
	if found and found != target:
		target = found
		sought = true
		_kept = 10


## One who is no foe to aim at stays the target all the same until another one is found: who can no longer be aimed at, unless there is nobody else, and a friend whom he has picked in his confusion
## (PadBrain_PickTarget only asks whether the old target is alive).
func _may_stay(who: PortFighter, foes: Array) -> bool:
	return who.shown and not who.defeated and (who.side == side and not who.grab or not foes.is_empty() and not who.aimable())


# --- what a battle script can order and ask

## What the original's scripts call what he is doing (Fighter_State).
func state() -> int:
	if recovers():
		return 8
	match hurt:
		FLINCHES:
			return 8
		FALLS:
			return 9
		LIES:
			return 10
		ENDS:
			return 12
		RISES:
			return 11
		STAGGERS:
			return 7
		SMARTS:
			return 21
		LURES:
			return 19
	if spell.state:
		return spell.says()
	if striking or plan == ORDERED:
		return 13
	if plan:
		return 3
	if uses_thing:
		return 18
	if dodging or _dodge != NONE:
		return 6
	if moves.now == GUARD or _guard_in == 1 or _guard_noted:
		return 5
	return 1 if stance() == STAND else 2


## The player leads him himself, not the computer for him.
func _is_players() -> bool:
	return by_hand and not alone


## After a flinch the state of before still counts until he has glided into standing: he can neither attack nor guard nor dodge (Fighter_MotionChanged, Fighter_MindUpdate). Not for the player's own fighter.
func recovers() -> bool:
	return _recovers_in == moves.begun and moves.time < 0 and not hurt


## Is he free to begin an attack?
func can_attack() -> bool:
	return not hurt and not uses_thing and not recovers() and not spell.state and not striking and not plan and not dodging and _dodge == NONE and moves.now != GUARD and not effects.ailment in PortEffects.HOLDS      # no attack and no spell from the first round of such an ailment on (Ailment_LetsAttack)


## Whether he has a volty blow at all.
func can_volty() -> bool:
	return blows != null and blows.attacks.has(str(PortBlows.motion(PortVolty.BLOW))) and moves.has(PortBlows.motion(PortVolty.BLOW))


## Can the next blow of his combo be asked for now?
func can_go_on() -> bool:
	return striking and _may_ask and not no_combo and not _follows and not _stopped and blows.at(made) >= 0 and effects.lets(PortEffects.LETS_ATTACK)


## The next blow is not wanted any more.
func goes_on_no_more() -> void:
	_follows = false


## Is another blow asked for?
func goes_on() -> bool:
	return _follows


## Is he on his way somewhere?
func walks() -> bool:
	return plan == APPROACH or not _goes.is_empty()


## He stays where he is; an attack that was only planned is dropped.
func halt() -> void:
	_goes = {}
	_faces = {}
	if plan == APPROACH:                                 # the walk was the plan
		plan = NO_PLAN
		aimed = null


## Towards somebody or a place, turned by an angle: PI = away from it.
func walk_to(whom: PortFighter, speed: float, angle := 0.0, place := Vector3.ZERO, bits := 0) -> void:
	_faces = {}
	_goes = {whom = whom, place = place, speed = speed, angle = angle, bits = bits}


## In a direction of the room, without an end.
func walk_ahead(speed: float, angle: float, bits := 0) -> void:
	_faces = {}
	_goes = {speed = speed, angle = angle, bits = bits}


## The way just begun takes the place of the walk up to an attack, if he was on one: the attack stays planned and comes when he arrives there
## (each Movement_To.. empties the one before; Fighter_MindUpdate only asks how the way ended).
func goes_instead() -> void:
	_goes["instead"] = plan == APPROACH


## The way of a script is over. there: he has arrived; else whom he went to is gone or holds somebody, and with it an attack planned behind the way is dropped.
func _way_over(there: bool) -> void:
	if _goes.get("instead", false) and plan == APPROACH:
		if there:
			_arrived = true
		else:
			plan = NO_PLAN
			aimed = null
	_goes = {}


## Turns to somebody, with this angle added.
func face_to(whom: PortFighter, angle: float) -> void:
	_goes = {}
	_faces = {whom = whom, angle = angle}


## Dodges, if he is free to.
func dodge() -> void:
	halt()
	if not plan and not striking and not hurt and not recovers() and not dodging and _dodge == NONE and moves.has(DODGE) and (_is_players() or not effects.holds()):
		_dodge = 0
		aimed = target


## Throws him to the ground without damage, on his face or on his back, when a link breaks. He gives no cry then.
func throw_down(forward: bool) -> void:
	thrown_down = true
	halt()
	if hurt in [FALLS, ENDS] or effects.holds():
		return
	if not push.is_set():                                # one that is on or laid ready stays
		push.prepare(0.0, 0.0, 0.0)
	_be_hurt(PortHarm.FALLS, int(forward), heading + (0.0 if forward else PI), false)


## Fighter_Fly, for what throws him without a hit: a link that breaks up, the jump of the Kamikaze Link. side 1 = on his face, ahead. Also who falls, lies or gets up is thrown, and who was just
## defeated; not who is held still, nor whose own movement of defeat plays (Motion_FallDown, row "fall" of Motion_MayBegin). Without a weight he only falls. true = he falls.
func throw_with(speed: float, up: float, way: float, side := 0) -> bool:
	halt()
	if hurt == ENDS or effects.holds():
		return false
	thrown_down = false
	push.prepare(speed, up, way)                         # Throw_Set: his weight lessens it, as it does a blow's
	return _be_hurt(PortHarm.FALLS, side, way, false)


## He throws his own guard open, to lure an enemy: movement 23, not the one of a broken guard, after a glide of 15 rounds; what he was about to do is dropped. false = not now
## (Fighter_FlinchGuarding, Motion_GuardBroken; the order Be Bait).
func opens_guard() -> bool:
	if hurt != WELL or defeated or striking or dodging or _dodge != NONE or uses_thing or moves.now == GUARD or effects.holds() or spell.state >= PortSpell.BEGINS and not spell.miracle or spell.state == PortSpell.GONE or not moves.has(LURE):
		return false
	_comes = [LURE, 15.0]
	_drop_all()
	hurt = LURES
	return true


## Fighter_FlyAndDrop: the movement of one who is hit, without a hit; what he was about to do is dropped. glides, stays, out: rounds of the glide
## into it, how long it stays there, and of the glide out of it.
func fly_and_drop(glides: float, stays: float, out: float) -> void:
	halt()
	var n := _of_side(FLINCH, 1)
	if not n or hurt in [FALLS, LIES] or defeated:
		return
	_comes = [n, glides]
	_hold = glides + stays
	_out = out
	_drop_all()
	hurt = FLINCHES


## One round of the walking movement at this speed, without a way of its own: something else moves him (the circle of the Square Link).
## An ailment changes the walk here too (Fighter_Walk with -1).
func walk_on_spot(speed: float) -> void:
	if not stance() in [LEFT, LEFT + 1]:
		moves.begin(PortIllWalk.walks(self) * PortIllWalk.GROUP + LEFT, 4, 0, true)
	moves.speed = speed
	moves.step()
	if moves.ended:                                      # the two halves of the step take turns
		var next := PortIllWalk.other_half(self, true)
		moves.begin(next, 0.0 if PortIllWalk.group(next) == PortIllWalk.group(moves.now) else PortIllWalk.CHANGES, moves.over())


## Fighter_Act: attack n on the target, -1 = the next of the combo. false = not now.
func attack(n: int) -> bool:
	if links and links.notes_wish(self):
		return false
	if n < 0:
		if can_go_on():
			_follows = true
			_just_guard()
			return true
		return false
	if not can_attack() or not moves.has(PortBlows.motion(n)) or not may_attack(n) or n == PortVolty.BLOW and gauge < PortVolty.PRICE:
		return false
	var how: Dictionary = blows.attacks.get(str(PortBlows.motion(n)), {})
	made = 0
	planned = n
	_walks_for = 0
	_goes = {}
	_faces = {}
	if target and walks_up != 2 and int(how.get("target", 0)) != 1 and int(how.get("kind", 0)) in [0, 1]:
		aimed = target
		plan = APPROACH
		_arrived = walks_up == 1
		_detour = 0
		_round_about = false
		blows.take_size(PortBlows.motion(n))
		_later = [NONE, 1.0]
	else:
		aimed = null
		wish_heading = heading                           # he keeps the way he looks now (Fighter_Act)
		_strike(n, 4)
	_just_guard()
	return true


## The way and the turning the script has asked for; both count one round later, like every wish of the movement.
func _follow_script(guard: bool, others: Array) -> void:
	_asked = GUARD if guard else STAND
	_pace = 1.0
	if _faces and _faces.whom and (_faces.whom.grab or not _faces.whom.shown):      # who holds another or has left the fight is looked at no longer (Fighter_MindUpdate, Fighter_MindForget)
		_faces = {}
	if _goes:
		var to := at + Vector3(sin(_goes.angle), 0, cos(_goes.angle)) * _looks_ahead()
		var turned := 0.0
		var whom: PortFighter = _goes.get("whom")
		if _goes.has("whom"):
			to = whom.at if whom else Vector3(_goes.place.x, at.y, _goes.place.z)      # a place has no height of its own (Movement_StepToPoint, Flight_StepToPoint)
			turned = _goes.angle
			if whom and (not whom.shown or whom.grab):       # nobody walks up to who is gone or holds another (Movement_StepToFighter)
				_way_over(false)
			elif _flat(at, to) < near:
				_way_over(true)
		if _goes and not guard:
			if int(_goes.get("bits", 0)) & ROUND_WALLS:
				to = _around_walls(to)
			if int(_goes.get("bits", 0)) & ROUND_OTHERS:
				to = _around(to, _enemies_in(_walk_round(others)) if int(_goes.bits) & ONLY_ENEMIES else _walk_round(others), whom)
			else:
				_round_about = false
			var way := atan2(to.x - at.x, to.z - at.z) + turned
			var far := at.distance_to(to)                # the way is as long as the speed with its height, and only its flat part is walked (Movement_Steer, Fighter_WalkBy)
			_read_stick(Vector2(0, _goes.speed * (_flat(at, to) / far if far else 1.0)), way)
	elif _faces and moves.time >= 0:
		var whom: PortFighter = _faces.whom
		var way: float = _faces.angle + (atan2(whom.at.x - at.x, whom.at.z - at.z) if whom else 0.0)
		heading = rotate_toward(heading, way, turns_by)
		wish_heading = heading
	var now := [_asked, _pace]
	_asked = _later[0]                                   # NONE = he was gliding into a movement: it goes on, that is no wish to stand
	_pace = _later[1]
	_later = now
	if guard:                                            # act() begins it
		_asked = GUARD if moves.now == GUARD else NONE


## Circle: walks up to the target and strikes; without one he strikes where he stands. In an attack it asks for the next. Refused while he dodges, also
## while he only turns for it (Fighter_Act).
func _wish_to_strike(volty_blow := false) -> void:
	if dodging or _dodge != NONE:
		return
	var n := PortVolty.BLOW if volty_blow else blows.at(made) if blows else -1
	if n < 0 or not may_attack(n) or volty_blow and not can_volty():
		return
	if effects.at_work() == PortEffects.CONFUSED and can_attack():
		target = effects.anybody(true)
	if striking:
		if _may_ask and not no_combo and not _stopped and not _follows:
			_follows = true
			_volty_next = volty_blow
			_just_guard()
		return
	if plan or not moves.has(PortBlows.motion(n)) or volty_blow and gauge < PortVolty.PRICE:      # in a combo the wish is noted all the same, and the gauge asked for when it begins
		return
	planned = n
	aimed = target if walks_up != 2 else null
	if aimed:
		plan = APPROACH
		_arrived = walks_up == 1
		blows.take_size(PortBlows.motion(n))
		_later = [NONE, 1.0]
	else:
		wish_heading = heading                           # he keeps the way he looks now (Fighter_Act)
		_strike(n, 4)
	_just_guard()


## The walk up to somebody for the big spell (Fighter_BigSpell, step 1): as for an attack, by the reach of this movement.
func approach(whom: PortFighter, movement: int) -> void:
	_goes = {}
	_faces = {}
	aimed = whom
	plan = APPROACH
	planned = 0
	_walks_for = movement
	_arrived = false
	_detour = 0
	_round_about = false
	_later = [NONE, 1.0]


## Has the walk up for a spell reached its end?
func arrived() -> bool:
	return plan == APPROACH and _arrived


## Fighter_MindUpdate: what was planned.
func _carry_out() -> void:
	if _walks_for and spell.state != PortSpell.WALKS:    # the spell was dropped, or it begins
		_walks_for = 0
		if plan == APPROACH:
			plan = NO_PLAN
			aimed = null
	if plan == APPROACH and (alone or not by_hand):
		_detour = _detour + 1 if _round_about else 0
		if _detour >= 180:                               # somebody has stood in his way for three seconds
			plan = NO_PLAN
			aimed = null
	if plan and not aimed or plan == APPROACH and (aimed != target or aimed.grab or aimed.without_hp() or planned == PortVolty.BLOW and gauge < PortVolty.PRICE):      # while he turns nothing of it is asked any more: he strikes at the old target
		plan = NO_PLAN
		aimed = null
	if plan == APPROACH and _arrived and not _walks_for:
		_arrived = false
		plan = TURN
		_turning = INF
	elif plan == TURN and (aimed.grab or _off_target() < NEAR):
		plan = ORDERED                                   # the movement begins two rounds later
		_turning = 2.0
		_wait = 1
	elif plan == ORDERED:
		_wait -= 1
		if _wait < 0:
			_strike(planned, 4)
	if aimed and _turning > 0:
		_turning -= 1
		_turn_to_target()


## Angle between where he looks and the one he aims at.
func _off_target() -> float:
	return absf(wrapf(atan2(aimed.at.x - at.x, aimed.at.z - at.z) - heading, -PI, PI))


## Movement_StepToAttackByBody, or ..ByPlace for all that is no blow.
func _go_to_target(others: Array) -> void:
	var how: Dictionary = blows.attacks.get(str(_walks_for if _walks_for else PortBlows.motion(planned)), {})
	var there: Vector3 = aimed.blows.nearest(aimed, PortBlows.IS_HIT, at)[0]
	var gap := _flat(at, there)
	if int(how.get("kind", 0)) == 0:
		var own := blows.nearest(self, PortBlows.STRIKES, there)
		gap = _flat(own[1], there) - _flat(own[1], own[0])
	if gap < float(how.get("reach", 0)) or _wall_before(aimed):       # a wall between them ends the walk too, so that nobody runs on the spot
		_arrived = true
		_asked = STAND
		_meant = STAND
		_pace = 1.0
		return
	there = _around_walls(there)
	there = _around(there, _enemies_in(_walk_round(others)) if link and link.leader() == self else _walk_round(others), aimed)      # who leads a link only goes round enemies (Fighter_Act, bits 3 and 8)
	var far := at.distance_to(there)
	_read_stick(Vector2(0, _flat(at, there) / far if far else 0.0), atan2(there.x - at.x, there.z - at.z))      # the way is as long as the speed with its height; on the very spot there is none (0 / 0 would never go away again)


## He has slid along a wall in his last step, it is the only one between him and the target, no farther than his own radius and 10 cm, and his way
## meets it nearly squarely, within 45 degrees and from the side it holds from: then he counts as having arrived, so that he does not run on the spot (Movement_WallBefore).
func _wall_before(whom: PortFighter) -> bool:
	if not walls_met:
		return false
	var here := Vector2(at.x, at.z)
	var found := _walls_between(here, Vector2(whom.at.x, whom.at.z))
	if found[0] != 1 or here.distance_to(found[1]) > wide + 10:
		return false
	var square := Vector2(found[2].y - found[3].y, found[3].x - found[2].x).normalized()
	return -square.dot((found[1] - here).normalized()) >= 0.7


## Whom he walks round: what the fight has set, else those he bumps into.
func _walk_round(others: Array) -> Array:
	return walks_round if walks_round is Array else others


## How far ahead he looks for others and for walls (Movement_Construct, Flight_Construct).
func _looks_ahead() -> float:
	return FLYER_LOOKS if flight else LOOK_AHEAD


## Movement_SteerOthers: where to walk so that he gets past those who stand between him and the goal. Heights do not count.
func _around(goal: Vector3, others: Array, spared: PortFighter) -> Vector3:
	_round_about = false
	var here := Vector2(at.x, at.z)
	var way := Vector2(goal.x, goal.z) - here
	var far := way.length()
	if far < 0.001:
		return goal
	var ahead := way / far
	var all := Vector2.ZERO
	var nearest := INF
	var hits := 0
	for o: Array in others:
		if spared and o[2] == spared or _flat(at, o[0]) > minf(far, _looks_ahead()):
			continue
		var d := Vector2(o[0].x, o[0].z) - here
		all += d.normalized()
		if d.dot(ahead) < 0 or absf(d.cross(ahead)) > wide + o[1]:
			continue
		hits += 1
		nearest = minf(nearest, d.length())
	if not hits:
		return goal
	_round_about = true
	var side := ahead.orthogonal()                       # to where fewer of them are
	side *= -signf(side.dot(all))
	var share := clampf((_looks_ahead() - nearest) / (_looks_ahead() / 2), 0, 1)
	var new := (side * share + ahead * (1 - share)).normalized()
	var a := here + new * 100
	for p: Dictionary in ground.pieces:                  # a wall there: straight on, and into them
		if p.layer == 0 and not p.off:
			for w: PackedFloat32Array in p.walls:
				if Geometry2D.segment_intersects_segment(here, a, Vector2(w[0], w[1]), Vector2(w[2], w[3])) != null:
					return goal
	if share >= 0.9 and hits > 1:
		# Movement_SteerOthers narrows the original candidate list a second time.
		var close := minf(far, 100.0)
		for o: Array in others:
			var d := Vector2(o[0].x, o[0].z) - here
			if not (spared and o[2] == spared) and _flat(at, o[0]) <= close and d.dot(new) >= 0 and absf(d.cross(new)) <= wide + o[1]:
				new = Vector2(sin(heading), cos(heading))
				break
	return Vector3(here.x + new.x * far, goal.y, here.y + new.y * far)


## Of those who stand in the way the ones who are not of his side.
func _enemies_in(others: Array) -> Array:
	return others.filter(func(o: Array) -> bool: return not o[2] is PortFighter or (o[2] as PortFighter).side != side or side == 15)


## Movement_SteerWalls: with two or more walls between him and the goal, a place along the first of them, to the side he is facing.
func _around_walls(goal: Vector3) -> Vector3:
	var here := Vector2(at.x, at.z)
	var there := Vector2(goal.x, goal.z)
	var met := _walls_between(here, there)
	if met[0] < 2:
		return goal
	var far := here.distance_to(there)
	var e: Vector2 = met[2]
	var f: Vector2 = met[3]
	var off := Vector2(e.y - f.y, f.x - e.x).normalized()      # which side this is depends on the order of the wall's ends, as in the original
	var along := ((f - e) * (f - e).dot(Vector2(sin(heading), cos(heading)))).normalized()
	var out: Vector2 = off * 0.5 * _looks_ahead() + along * far + met[1]
	var share := clampf(2.0 - 2.0 * here.distance_to(met[1]) / _looks_ahead(), 0, 1)
	var way := (out * share + there * (1 - share) - here).normalized()
	if share >= 0.9 and _walls_between(here, here + way * 100)[0] > 0:       # a corner: straight on
		return goal
	var to := here + way * far
	return Vector3(to.x, goal.y, to.y)


## Room_CrossWall: [how many walls the straight way crosses, where it meets the first, that wall's two ends].
func _walls_between(a: Vector2, b: Vector2) -> Array:
	var count := 0
	var best := -INF
	var found: Array = [0, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	if a.distance_to(b) <= 0:
		return found
	for p: Dictionary in ground.pieces:
		if p.layer or p.off:
			continue
		for w: PackedFloat32Array in p.walls:
			var e := Vector2(w[0], w[1])
			var f := Vector2(w[2], w[3])
			if (b - a).cross(e - a) * (b - a).cross(f - a) > 0:
				continue
			var x := (f - e).cross(a - e)
			var y := (f - e).cross(b - e)
			if x * y > 0 or x == y:
				continue
			count += 1
			var left := y / (y - x)                          # share of the way behind the crossing: the largest is the first wall
			if left > best:
				best = left
				found[1] = (a * y - b * x) / (y - x)
				found[2] = e
				found[3] = f
	found[0] = count
	return found


## Cm between two places, without the height.
static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The movement of attack n begins; the volty blow is paid for now.
func _strike(n: int, glide: float) -> void:
	moves.begin(PortBlows.motion(n), glide, 0, true)
	striking = true
	plan = NO_PLAN
	planned = n
	made += 1
	passes = NONE
	if notes:
		notes.begins(n)
	if n == PortVolty.BLOW:
		volty.add(-effects.price(PortVolty.PRICE))
	given = {by = null, damage = -1, kind = 0, time = clock, count = given["count"] + 1}
	had_critical = false
	_follows = false
	_volty_next = false
	_may_ask = not _is_players()                         # the player's own fighter may ask for the next blow only when the movement says so, all others from the first moment (Fighter_MotionChanged)
	blow = NONE
	_struck.clear()                                      # the end of every attack does so, also when it is left
	begun = NONE                                         # Fighter_MotionChanged: only a new attack forgets the last blow
	_asked = NONE
	_coming = NONE


## The attack that comes next, -1 = none.
func _follower() -> int:
	return PortVolty.BLOW if _follows and _volty_next else blows.at(made)


## What the script of the movement says at this moment, and its end.
func _blow_goes_on(was: float) -> void:
	var after := -INF if moves.began_at >= 0 and was == moves.began_at else was      # without a glide the first round begins with what stands at 0
	for o: Array in blows.orders.get(moves.now, []):
		if o[0] > moves.time or o[0] <= after:
			continue
		if o[1] == PortBlows.BLOW:
			if o[5] and not spell.level in o[5]:
				continue
			blow = NONE if o[3] == 255 else o[3]
			if blow == NONE:                                 # only the end of a blow lets everybody forget it, not the beginning of the next
				_struck.clear()
			if blow != NONE:
				begun = blow
				blows.take_size(moves.now, blow)
				_may_ask = true
		elif o[1] == PortBlows.THROUGH:
			_let_through(o[2] == 1)
		elif o[1] == PortBlows.NEXT and brain and brain.style and not _follows and brain.ends_with_volty():
			_strike(PortVolty.BLOW, 4)
			_turning = 4
			aimed = target if aimed == target else null
			return
		elif o[1] == PortBlows.NEXT and o[3] in [255, _follower()]:       # 255 = whichever it is
			if brain and (alone or not by_hand) and can_go_on() and (link.deed != null and link.deed.goes_on(self) if link and link.leader() != self else brain.may_go_on()):
				_follows = true
			if _follows and _volty_next and gauge < PortVolty.PRICE:      # the gauge has sunk since he asked (Fighter_BeginAttack)
				_follows = false
			if not _follows:
				_may_ask = false
				effects.kill()                           # Fighter_NextInCombo: none was asked for, so the combo is over
				continue
			var n := _follower()
			var glide := blows.glide_at(made)            # also into a volty blow and out of one
			_attack_ends(false)
			_strike(n, glide)
			_turning = glide
			aimed = target if aimed == target else null
			return
	if moves.ended and grab:                             # as long as he holds somebody it begins again and again
		_begin_hold(0)
		return
	if moves.ended:
		striking = false
		_attack_ends(true)
		effects.kill()
		made = 0
		blow = NONE
		aimed = null
		_turning = 0
		moves.begin(STAND)


## He has taken hold of somebody: the movement behind the one at hand is his attack now (Motion_NextAttack).
func hang_on() -> void:
	planned += 1
	blow = NONE
	_struck.clear()
	_begin_hold(5)


## That movement from its beginning, with this glide. A blow that its end has begun strikes on in the next round of it.
func _begin_hold(glide: float) -> void:
	moves.begin(PortBlows.motion(planned), glide, 0, true)
	begun = NONE
	_follows = false


## He holds nobody any more.
func let_go() -> void:
	_drop_all()
	moves.begin(STAND)


## Times the speed of his walk now: 1 and the percent of effect 57 (shoes, Fast Speed, Wave Link), 50 at most, which count instead of the fifth the leader has without them (Motion_Walk).
## Asked anew in every round, so that what begins or ends in the fight counts at once.
func walk_pace() -> float:
	var more := minf(effects.much(FASTER), MOST_FASTER)
	return 1.0 + more / 100.0 if more else pace


## Direction, speed and wish of the stick. view: radians the camera looks; the wish counts one round later.
func _read_stick(stick: Vector2, view: float) -> void:
	var push := stick if plan or not by_hand else Vector2(roundi(stick.x * 90), roundi(stick.y * 90)) / 90.0       # the game counts in whole steps
	if not _snaps and not plan and by_hand:                                        # an axis that changes sides counts as 0 for one round
		var was := _push
		_push = push
		for i in 2:
			if was[i] * push[i] < 0:
				push[i] = 0
				_push[i] = 0
	_asked = STAND
	_pace = 1.0
	if push:
		wish_heading = wrapf(view + atan2(push.x, push.y), -PI, PI)
		_pace = maxf(push.length(), SLOWEST) * walk_pace()       # Fighter_WalkBy: as fast as the vector is long, at least 0.7
		_asked = WALK
	_meant = _asked
	if moves.time < 0:                                   # what glides in is not broken off
		_asked = NONE
	var left := wish_heading - heading
	if absf(left) > PI + 0.0001:                         # straight behind him: the way the numbers go
		left -= signf(left) * TAU
	heading = wrapf(heading + (left * SHARE if _snaps else clampf(left, -turns_by, turns_by)), -PI, PI)


## First the others, then the walls; back to the last good place if nothing fits.
func _step(from: Vector3, to: Vector3, others: Array) -> Vector3:
	var now := to
	touches = false
	var firm := only_falls and from.distance_squared_to(to) < 0.001      # BodyRule_StandsFirm: the heaviest, standing, are not pushed out; a touch is only noted
	if firm:
		for o: Array in others:
			if Vector2(now.x - o[0].x, now.z - o[0].z).length() < wide + o[1]:
				touches = true
	for i in 0 if firm else 3:
		var away := Vector2.ZERO
		var deepest := 0.0
		for o: Array in others:
			var d := Vector2(now.x - o[0].x, now.z - o[0].z)
			var reach: float = wide + o[1]
			if d.length_squared() < reach * reach:
				deepest = maxf(deepest, reach - d.length())
				away += d
		if not away:
			break
		touches = true
		away = away.normalized()
		var by := deepest + GAP
		if i:                                            # what is left of his way into them is taken off, and two more each time
			by = maxf(i * 2 - away.dot(Vector2(now.x - from.x, now.z - from.z)), 0.0)
		now += Vector3(away.x, 0, away.y) * by
	var end := _slide(from, now)
	if not end.is_finite():
		end = _good if _good.is_finite() else from
	else:
		_good = end
	return end


## The step along walls, at most three of them. INF = he can stand neither there nor where he was.
## Fight_SlideStep: one who is in the air takes the height of the step in any case, also when he stays where he was: else one thrown into a corner would hang in the air.
func _slide(from: Vector3, to: Vector3) -> Vector3:
	var now := Vector2(to.x, to.z)
	var a := Vector2(from.x, from.z)
	walls_met = false
	if not walls_hold:                                   # Fight_TryStep: without walls the step always succeeds, whatever the ground is like
		ground.under(to)
		return Vector3(to.x, ground.y if on_ground and ground.word >= 0 else to.y, to.z)
	if stops_at_walls and _beside_wall(a, now).is_finite():
		walls_met = true
		now = a
	var free := false
	for i in 3:
		var beside := _beside_wall(a, now)
		if not beside.is_finite():
			free = true
			break
		walls_met = true
		now = beside
	if free:
		ground.under(Vector3(now.x, to.y, now.y))
		if ground._open():
			return Vector3(now.x, ground.y if on_ground else to.y, now.y)
	ground.under(from)
	return Vector3(from.x, from.y if on_ground else to.y, from.z) if ground._open() else Vector3.INF


## The best place beside a wall his circle touches on this way, INF = it touches none.
func _beside_wall(a: Vector2, b: Vector2) -> Vector2:
	var stands := a.distance_squared_to(b) < 0.01
	var best := Vector2.INF
	var best_level := false
	var best_far := INF
	for p: Dictionary in ground.pieces:
		if p.layer or p.off:
			continue
		for w: PackedFloat32Array in p.walls:
			var e := Vector2(w[0], w[1])
			var f := Vector2(w[2], w[3])
			var n := Vector2(e.y - f.y, f.x - e.x).normalized()
			if n.dot(a - e) <= 0:
				continue
			var far := n.dot(b - e)
			var both: float
			if stands:                                   # is he level with it
				both = n.cross(e - b) * n.cross(f - b)
			else:
				both = (b - a).cross(e - a) * (b - a).cross(f - a)
			if not (far <= 0 and both <= 0 and not stands or far <= wide and (both < 0 or b.distance_squared_to(e) < wide * wide or b.distance_squared_to(f) < wide * wide)):
				continue
			var place := b + n * (wide + GAP - far)
			var level := n.cross(e - place) * n.cross(f - place) <= 0
			var d := a.distance_squared_to(place)
			if level and not best_level or level == best_level and d < best_far:
				best = place
				best_level = level
				best_far = d
	return best


## The set and number of a movement he has from others, [] = his own.
func _lent_now() -> Array:
	return lent.get(moves.now, [])
