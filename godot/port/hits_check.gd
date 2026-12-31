extends SceneTree
## Who hears of a hit, and what comes of it (Fighter_TakeHit and what it calls):  -s port/hits_check.gd
## The leader's doubt about each order, missiles, barriers, volty blasts, a broken guard, the weapon of a won lesson. Fights in a real room without figures, everybody stands still.

const GOBLIN := 1020               # an enemy who can do all that people can
const BARRIER := 1                 # kind of attack that still works behind the barrier of these tests: shots
const ROOM := "1ea"                # for the fight in a field
const SWORD := 1                   # kinds of weapon
const OTHER := 2

var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var wrong := 0  # how many tests failed


## Begins; the rest has to wait for the tree.
func _initialize() -> void:
	_go()


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_cure()
	_attack()
	_backup()
	_waiting()
	_missile()
	_barrier()
	_blast()
	_stagger()
	_last_hit()
	_lesson()
	await _lesson_in_a_field()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## [fight, the one the player leads, his friend, first enemy, second enemy]. led_by_other: the friend is the leader of the side, so that he can give orders.
func _made(led_by_other := false) -> Array:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var order := [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0], worn = [81, 584, 586, 339]}, {who = 2, copy = 0, words = [PortFight.JACKS_PLACES + 1, 20, 0]}]      # a weapon first
	for i in 2:
		order.append({who = GOBLIN, copy = i, words = [1 + i | PortFight.NO_SCRIPT << 16, 0, 1]})
	var s := PortState.new()
	s.party = [[1, false], [2, false]]
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, [1, 2], 1, {}, false, s)
	var all := [f]
	for o in f.fighters:
		var a := o.actor as PortFighter
		a.brain = null
		for k: String in ["hp", "hp_most", "hp_limit"]:
			a.values.record[k] = 9999
		all.append(a)
	if led_by_other:
		all[1].leads = false
		all[2].leads = true
	for i in 5:
		f.step()
	return all


## [hit, attack]: a plain blow of his that hurts, cannot miss and has no effects, with these bits beside.
func _blow_of(me: PortFighter, bits := 0) -> Array:
	for a: Dictionary in me.blows.attacks.values():
		for h: Dictionary in a.get("hits", []):
			if int(h["damage"]) > 0 and int(a["kind"]) == 0:
				var hit := h.duplicate(true)
				hit["bits"] = PortHarm.SURE | bits
				hit["effects"] = []
				return [hit, a]
	return []


## So many rounds of the leader's doubt alone; how often he has complained since the fight began.
func _doubt(x: Array, rounds: int) -> int:
	var me: PortFighter = x[1]
	for i in rounds:
		me.orders.doubt.tick(me, me.orders.lasting, x.slice(1))
	return me.orders.doubt.said


## Orders_Add, CureOrder_Doubt: the friend is looked at after 1800 rounds and then every 1200; behind a complaint that time only begins when the 1200 silent rounds are over.
func _cure() -> void:
	var x := _made(true)
	x[2].values.record["hp"] = 1
	x[1].orders._give(PortOrders.CURE_FRIEND, x[2])
	tell("Cure Friend: complaints after 1799, 1800, 4199 and 4200 rounds", [_doubt(x, 1799), _doubt(x, 1), _doubt(x, 2399), _doubt(x, 1)], [0, 1, 1, 2])
	x[1].orders._give(PortOrders.CURE_FRIEND, x[2])
	tell("given again, the time begins again", [_doubt(x, 1799), _doubt(x, 1)], [2, 3])
	x[0].free()


## Fighter_TakeHit, TargetOrder_Doubt: only a hit with damage on his own target counts, and none of the silent time.
func _attack() -> void:
	var x := _made(true)
	var me: PortFighter = x[1]
	var named: PortFighter = x[3]
	var other: PortFighter = x[4]
	var blow := _blow_of(me)
	me.orders._give(PortOrders.ATTACK_ENEMY, named)
	me.target = other
	other.take(me, blow[0], blow[1])
	tell("Attack Enemy: a stray hit before five seconds is forgotten", _doubt(x, 310), 0)
	me.target = named
	other.take(me, blow[0], blow[1])
	tell("struck in passing", _doubt(x, 5), 0)
	me.target = other
	var weak: Dictionary = blow[0].duplicate()
	weak["damage"] = 0
	other.take(me, weak, blow[1])
	tell("without a kind of damage", _doubt(x, 5), 0)
	other.take(me, blow[0], blow[1])
	tell("his own target, but not the one named", _doubt(x, 5), 1)
	other.take(me, blow[0], blow[1])
	tell("a hit of the 20 silent seconds is forgotten", _doubt(x, 1300), 1)
	other.take(me, blow[0], blow[1], false, me.at)
	tell("a missile of his counts", _doubt(x, 5), 2)
	x[0].free()


## BackupOrder_CountAnew: after a complaint the next look only notes the count.
func _backup() -> void:
	var x := _made(true)
	x[1].orders._give(PortOrders.BACKUP, x[2])
	_doubt(x, 1)
	x[2].taken["count"] += 5
	tell("Backup: five hits", _doubt(x, 1), 1)
	x[2].taken["count"] += 9
	tell("nine more in the silent time", _doubt(x, 1300), 1)
	x[2].taken["count"] += 4
	tell("four behind it", _doubt(x, 1), 1)
	x[2].taken["count"] += 1
	tell("and a fifth", _doubt(x, 1), 2)
	x[0].free()


## Orders_UpdateList, Order_Update: an order that waits behind a newer one keeps its times; it grows older, but the friend's time stands still.
func _waiting() -> void:
	var x := _made(true)
	x[2].values.record["hp"] = 1
	x[1].orders._give(PortOrders.CURE_FRIEND, x[2])
	_doubt(x, 1000)
	x[1].orders._give(PortOrders.BE_BAIT, null)
	_doubt(x, 3000)
	x[1].orders.done(PortOrders.BE_BAIT)
	tell("an order at work again goes on where it was", [_doubt(x, 799), _doubt(x, 1)], [0, 1])
	x[0].free()


## A missile is an attacker of its own: neither the pad brain nor the last hit given of the one who shot hear of it (PadBrain_NoteBlowMet, MissileBody without LastHitGiven).
func _missile() -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var blow := _blow_of(me)
	var before := str([me.met_open, me.given, me._met])
	x[3].take(me, blow[0], blow[1], false, me.at)
	tell("a missile: nothing noted with the one who shot", str([me.met_open, me.given, me._met]) == before, true)
	tell("but the one hit knows whose it was", [x[3].taken["by"] == me, x[3].taken["count"]], [true, 1])
	x[3].take(me, blow[0], blow[1])
	tell("a blow of his own", [me.met_open, me.given["by"] == x[3], me._met], [true, true, true])
	x[0].free()


## A barrier: the striker notes the hit, the one hit does not; it counts among those in a row and for lessons.
func _barrier() -> void:
	var x := _made()
	var foe: PortFighter = x[3]
	var blow := _blow_of(x[1])
	foe.effects._barrier = BARRIER
	foe.take(x[1], blow[0], blow[1])
	tell("a barrier holds: noted by the one hit, by the striker, in a row, counted", [foe.taken["count"], x[1].given["by"] == foe, foe.hits[0][0], foe.counted[0]], [0, true, 1, 1])
	foe.effects._barrier = -1
	foe.take(x[1], blow[0], blow[1])
	tell("without it", [foe.taken["count"], foe.hits[0][0], foe.counted[0]], [1, 2, 2])
	x[0].free()


## A volty blast takes HP and throws, but is not noted, not counted and is none of a row.
func _blast() -> void:
	var x := _made()
	var foe: PortFighter = x[3]
	var blow := _blow_of(x[1])
	foe.take(x[1], blow[0], blow[1], true)
	tell("a blast: HP gone, noted, in a row, counted, closer camera", [int(foe.values.record["hp"]) < 9999, foe.taken["count"], foe.hits[0][0], foe.counted[0], x[1].met_open], [true, 0, 0, 0, true])
	x[0].free()


## Motion_BreakGuard: out of standing and guarding only.
func _stagger() -> void:
	var x := _made()
	var foe: PortFighter = x[3]
	var told := []
	for how in 6:
		foe.hurt = PortFighter.WELL
		foe._drop_all()
		foe.moves.begin(PortActor.STAND, 0, 0, true)
		match how:
			1: foe.moves.begin(PortFighter.GUARD, 0, 0, true)
			2: foe.moves.begin(3, 0, 0, true)
			3: foe.striking = true
			4: foe.dodging = true
			5: foe.effects.ailment = PortEffects.FROZEN
		told.append(foe._be_hurt(PortHarm.GUARD_BROKEN, 0, 0, false))
	tell("a broken guard while he stands, guards, walks, strikes, dodges, is frozen", told, [true, true, false, false, false, false])
	x[0].free()


## Kind of the last hit: 4 when a flinch or a fall began, also for the last HP; 3 when he goes on with what he does.
func _last_hit() -> void:
	var x := _made()
	var foe: PortFighter = x[3]
	var blow := _blow_of(x[1], PortHarm.DOWN)
	foe.values.record["hp"] = 1
	foe.take(x[1], blow[0], blow[1])
	tell("the last HP, and he falls", [foe.defeated, foe.hurt, foe.taken["kind"]], [true, PortFighter.FALLS, 4])
	blow = _blow_of(x[1], PortHarm.NO_FLINCH)
	x[4].take(x[1], blow[0], blow[1])
	tell("a blow without flinching", x[4].taken["kind"], 3)
	x[0].free()


## Number of the first weapon of this kind.
func _of_kind(kind: int, of: PortFightData) -> int:
	for n in range(1, 1000):
		var t: Dictionary = of.thing(n)
		if t and t.has("weapon") and t["weapon"] and int(t["weapon"].get("sort", 0)) == kind:
			return n
	return 0


## Reward_Start, Fight_CountUp: a won lesson makes him master of the weapon he held when it began.
func _lesson() -> void:
	var x := _made()
	var f: PortFight = x[0]
	x[1].values.weapon = f.data.thing(_of_kind(SWORD, f.data))
	var r := PortRewards.new(f._state, data)
	r.start(f)
	x[1].values.weapon = f.data.thing(_of_kind(OTHER, f.data))
	var out := {attacks = [], mastered = []}
	r._practise(false, out)
	tell("no lesson", out.mastered, [])
	r._practise(true, out)
	tell("master of the weapon at the beginning", out.mastered, [SWORD])
	f.free()


## The same from a real field: its fight tells the rewards when it begins.
func _lesson_in_a_field() -> void:
	PortField.silent = true
	var field := PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new("", true), ROOM, 1)
	field.state.clock = int(12.0 * 216000)
	field.hand_out()
	field.people.days.back = field.people.room
	field.people.days.fight = {room = ROOM.hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	field.people.days.against(GOBLIN, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 1500:
		await physics_frame
		if field.fight and i > 60:
			break
	var holds := int(field.fight.led.values.weapon["weapon"]["sort"]) if field.fight and field.fight.led.values.weapon else 0
	tell("a field's fight notes the weapon when it begins", [holds > 0, field.rewards != null and field.rewards._held == holds], [true, true])
