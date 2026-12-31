extends SceneTree
## What movements order besides blows (fight_orders.gd, figure_noises.gd):  -s port/fight_orders_check.gd -- [ROUNDS of each fight] [ROOM:FOE,FOE ..]
## First the rules with scripts made up here, then whole fights that go by themselves: faces change, noises without an end stop with the movement that began them, and nothing is left when the fight is over.

const USUAL := ["142:1020,1019,1023", "142:1083,1127", "45:1049,1053", "142:33,34"]  # rooms and foes
const SHOWS := {1083: 27, 1049: 26}  # foe -> movement made at the beginning: one that shakes the picture, one that breathes without an end
const LEAST := 600                 # rounds

var _faces := {}                   # [expression, eyes shut, mouth] that was seen in any fight
var wrong := 0                     # how many tests failed
var field: PortField               # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result.
func _say(fine: bool, what: String) -> void:
	wrong += int(not fine)
	print("%s  %s" % ["right" if fine else "WRONG", what])


## A label of a movement's script: kind 3 with a time, 7 the end.
func _label(kind: int, time := 0) -> int:
	return 1 << 31 | kind << 28 | (time & 0xfffff) << 8 | 0xf0


## Command `op` with its byte of bits and its words.
func _command(op: int, bits: int, words: Array) -> Array:
	return [1 << 31 | bits << 16 | words.size() << 8 | op] + words


## The rules, without a fight.
func _rules() -> void:
	var body := [_label(3, -999)] + _command(0x34, 0, [0x160702, 0xffff]) + [_label(3, 10)] + _command(0x76, 0x31, [0x201001e]) + [_label(3, 30)] + _command(0x57, 3, [0x102, 2, 0, 0, 0, 0, 0, 0]) + [_label(7)] + _command(0x76, 0x10, [0x2000000]) + [0]
	var s := PortFightOrders.read([0, 0, 3 + body.size()] + body)
	_say(s.times == [-999.0, 10.0, 30.0] and s.last.size() == 1, "labels of a script: %s, %d for the end" % [s.times, s.last.size()])
	# what stands between the two marks of a label is done when its time is hit, what stands behind the second whenever that label counts
	var hush := _command(0x76, 0x31, [0x201001e])
	body = [_label(3, 0)] + hush + [_label(3, 0)] + _command(0x34, 0, [0x160702, 0xffff]) + [_label(3, 20)] + hush + [_label(3, 20) & 0x7fffffff, _label(3, 40), _label(3, 40), 0]
	var pairs := PortFightOrders.read([0, 0, 3 + body.size()] + body)
	var asks := PortFightOrders.open(PortSound.new())
	var seen := PortFightOrders.Seen.new()
	seen.orders = pairs
	var nobody := PortFight.Fighter.new()
	nobody.actor = PortFighter.new()
	var did := []
	for t: float in [0.0, 5.0, 20.0, 25.0]:
		seen.time = t
		asks.done.clear()
		asks._rewind(nobody, seen)
		did.append(asks.done.duplicate())
	_say(did == [{0x76: 1, 0x34: 1}, {0x34: 1}, {0x76: 1}, {}], "a movement that begins at 0, 5, 20 and 25 does %s" % [did])
	# a script sets the time of the movement: back, ahead, and to where it is already
	var goer := PortFight.Fighter.new()
	goer.actor = PortFighter.new()
	goer.actor.shown = true
	goer.actor.moves = PortMoves.new()
	var runs := goer.actor.moves
	runs.now = 25
	runs.begun = 1
	body = [_label(3, 0), _label(3, 0)] + _command(0x34, 0, [0x160702, 0xffff]) + [_label(3, 20), _label(3, 20)] + hush + [_label(3, 40), _label(3, 40)] + _command(0x34, 0, [0x160702, 0xffff]) + [0]
	asks._read[goer] = {25: PortFightOrders.read([0, 0, 3 + body.size()] + body)}
	asks._words[goer] = {}
	did = []
	for to: Array in [[0, 0], [1, 25], [2, 5], [2, 45], [2, 45], [1, 46]]:      # [1 runs there, 2 is set there; time]
		asks.done.clear()
		if to[0] == 2:
			runs.go_to(to[1])
		else:
			runs.time = to[1]
		asks.step(goer)
		did.append(asks.done.duplicate())
	_say(did == [{0x34: 1}, {0x76: 1}, {0x34: 1}, {0x34: 1}, {}, {}], "begun, run to 25, set to 5, to 45, to 45 again, run on: %s" % [did])
	var sound := PortSound.new()
	var other := PortSound.Voice.new()
	for owner: int in [5, 5 | 1 << 16, 6]:
		var v := PortSound.Voice.new()
		v.mark = PortNoiseOrders.mark_of(1 << 24 | 3 << 21, owner, PortNoiseOrders.BESIDE, 13)
		v.rounds = INF
		sound.voices.append(v)
	other.mark = PortNoiseOrders.mark_of(1 << 21, 5, PortNoiseOrders.BESIDE, 13)
	other.rounds = INF
	sound.voices.append(other)
	PortNoiseOrders.end(sound, 0x31, PackedInt64Array([0x201001e]), 5, PortNoiseOrders.BESIDE, 13)
	_say(sound.voices.map(func(v: PortSound.Voice) -> bool: return v.fade > 0) == [true, false, false, false], "a noise of an actor ends for him alone, not for his double")
	PortNoiseOrders.end(sound, 0x10, PackedInt64Array([0x200001e]), 6, PortNoiseOrders.BESIDE, 14)
	_say(other.fade == 0, "one of a script stays while another movement ends its own")
	PortNoiseOrders.end(sound, 0x10, PackedInt64Array([0x200001e]), 6, PortNoiseOrders.BESIDE, 13)
	_say(other.fade > 0, "and ends with the same movement, whoever makes it, as in the original")
	sound.voices.clear()
	sound.free()
	var o := PortFightOrders.open(null)
	o.shake(3, PackedInt64Array([0x102, 2, 0x3fc90fdb, 0, 0x42480000, 0, 0, 0]))
	var most := 0.0
	for i in 8:
		o.quake.swing(PortFightOrders.PICTURE)
		most = maxf(most, o.quake.shift[PortShot.EYE_SWINGS].length())
	_say(most < 0.01, "a swing of a quarter turn a round rests in every picture of a fight, as in the original: %.3f" % most)
	o = PortFightOrders.open(null)
	o.shake(3, PackedInt64Array([0x102, 2, 0x3f20d97c, 0, 0x41200000, 0, 0, 0]))
	most = 0.0
	for i in 8:
		o.quake.swing(PortFightOrders.PICTURE)
		most = maxf(most, o.quake.shift[PortShot.EYE_SWINGS].length())
	_say(most > 5, "a slower one is seen: %.1f" % most)
	for i in 60:
		o.quake.swing(PortFightOrders.PICTURE)
	_say(o.quake.shift[PortShot.EYE_SWINGS] == Vector3.ZERO, "and comes to rest")


## One fight for so many rounds. order: ROOM:FOE,FOE.
func _fight(order: String, rounds: int) -> void:
	var days := field.people.days
	days.back = field.people.room
	days.fight = {room = order.get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var place := 160
	for who: String in order.get_slice(":", 1).split(","):
		days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
		place += 1
	days.fighting = true
	for i in 200:
		field._physics_process(1 / 60.0)
		await process_frame
		if field.fight:
			break
	if not field.fight:
		_say(false, order + ": no fight")
		return
	var sound := field.people.sound
	var faces := {}                                      # expressions, lids and mouths that were ordered
	var endless := {}                                    # number of each endless noise -> rounds it was heard
	var alone := {}                                      # the same -> rounds it went on although nobody makes its movement and it does not fade
	var noises := field.fight.missiles.noises
	var shook := 0.0                                     # how far the picture was off its place at most
	for f in field.fight.fighters:
		if f.side == 0:
			f.values.record["hp"] = f.values.most_hp()
	var i := 0
	while i < rounds and field.fight and not field.showing:
		if i == 60:                                          # a blow of each kind the check is about, whoever would do it by himself or not
			for f in field.fight.fighters:
				if f.id in SHOWS:
					for n in 8:
						if PortBlows.motion(n) == SHOWS[f.id]:
							f.actor._strike(n, 0)
		field.hand = Vector2.ZERO
		field.fight.strike = i % 20 == 0
		field._physics_process(1 / 60.0)
		if i % 8 == 0:
			await process_frame
		i += 1
		if not field.fight:
			break
		shook = maxf(shook, field.fight_show.asks.quake.shift[PortShot.EYE_SWINGS].length())
		var makes := field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor.shown).map(func(f: PortFight.Fighter) -> int: return f.actor.moves.now % PortMoves.SET)
		makes.append_array(field.fight.missiles.all.map(func(m: PortMissiles.Missile) -> int: return m.now))
		makes.append_array(field.fight.shown.all.filter(func(o: PortShown.One) -> bool: return o.mark != null).map(func(o: PortShown.One) -> int: return o.mark._moves.now))
		for f in field.fight.fighters:
			if f.actor.face:
				faces[[f.actor.face._expression, f.actor.face._shut, f.actor.face._mouth]] = true
		for v in sound.voices:
			if v.rounds == INF and v.slot >= 0:
				endless[v.number] = endless.get(v.number, 0) + 1
				if v.mark >> 28 & 7 == PortNoiseOrders.SCRIPT and v.mark >> 24 & 15 == PortNoiseOrders.BESIDE and not v.fade and not (v.mark >> 8 & 0xffff) in makes:
					alone[v.number] = alone.get(v.number, 0) + 1
	print("   %s: %d rounds, endless noises %s, orders of figures %s and movements %s, faces %s, the picture shook by %.1f" % [order, i, endless, noises.done, field.fight_show.asks.done if field.fight else {}, faces.keys(), shook])
	_faces.merge(faces)
	_say(not alone, "%s: noises that outlive their movement: %s" % [order, alone])
	if field.fight:
		field._leave_fight()
	for k in 3:
		field._physics_process(1 / 60.0)
	var left := sound.voices.filter(func(v: PortSound.Voice) -> bool: return v.slot >= 0 and v.mark >> 28 & 7 != 5 and v.gone > 4).map(func(v: PortSound.Voice) -> int: return v.number)
	_say(not left, "%s: noises after the fight: %s" % [order, left])
	for k in 60:
		field._physics_process(1 / 60.0)


## Everything one after the other.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	PortField.silent = true
	await process_frame
	_rules()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	for who in [2, 47]:
		field.state.party.append([who, 0])
	for order: String in args.slice(1) if args.size() > 1 else PackedStringArray(USUAL):
		await _fight(order, maxi(int(args[0]) if args else 1800, LEAST))
	_say(_faces.size() > 4, "%d different faces" % _faces.size())
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
