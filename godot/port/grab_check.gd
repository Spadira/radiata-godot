extends SceneTree
## Who takes hold of whom (grab.gd): grab_check.gd -- RECORDING (as h2.json; its enemies are replaced by GRABBERS)
## Each strikes Jack until he hangs on him: he has to stay beside him, turn with him, strike on, not be hit, be shaken off by the stick and only by it, and be thrown off.
## Then a companion, who is let go after 120 rounds. What a link gives of its members' abilities, half speed by effect 84, and members and leaders of all links who are held.

const GRABBERS := [1008, 1019, 1037, 1038, 1040, 1162]
const FAST := 243                  # his attack 29 holds fast without hanging on (effect 84)
const TRIES := 40                  # attacks until one of them has to take hold

var _wrong := 0  # how many tests failed
var _data := ""  # folder of the game's data


## Everybody of GRABBERS against Jack, one against a companion, then the abilities.
func _init() -> void:
	_data = ProjectSettings.globalize_path("res://").path_join("../data")
	var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	for who: int in GRABBERS:
		_hangs(r, who, 1)
	_hangs(r, 1037, 2)
	_shares(r)
	_slows(r)
	for n in range(1, 11):
		_in_a_link(r, n)
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## Prints and counts something wrong.
func _bad(what: String) -> void:
	_wrong += 1
	print("   WRONG: " + what)


## The recorded fight with `who` as the first enemy, nobody's script on (think: only the companions'), and all others out of the way. 1008 has movements for fights only as figure 3.
func _fight(r: Dictionary, who: int, think := false) -> PortFight:
	var order := []
	for k: String in r["who"]:
		var o: Dictionary = r["who"][k]
		var id := int(k.get_slice("#", 0))
		if id < 1000:
			order.append({who = id, copy = 0, words = [int(o["place"]), 20, int(o["bits"])]})
		elif order[-1].who < 1000:
			order.append({who = who, copy = 0, words = [int(o["place"]), 20 | (3 << 16 if who == 1008 else 0), int(o["bits"])]})
	var fight := PortFight.new(_data)
	fight.begin(_data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(_data.path_join("rooms/%s/walk.json" % r["room"])))), order, [1], 1, {}, false)
	for f in fight.fighters:
		if f.side or not think:
			(f.actor as PortFighter).brain = null
	return fight


## The fighter with this number, null = he is not there.
func _of(fight: PortFight, id: int) -> PortFighter:
	for f in fight.fighters:
		if f.id == id:
			return f.actor
	return null


## One of them hangs on Jack (1) or a companion (2).
func _hangs(r: Dictionary, who: int, on: int) -> void:
	var fight := _fight(r, who)
	var foe := _of(fight, who)
	var held := _of(fight, on)
	if not foe or not held:
		_bad("%d or %d is not in the fight" % [who, on])
		return
	var n := -1
	for k: String in foe.blows.attacks:
		for h: Dictionary in foe.blows.attacks[k]["hits"]:
			if h["effects"].any(func(e: Array) -> bool: return int(e[0]) & 0xfff == 83):
				n = int(k) - 25
	held.values.record["hp"] = 9999
	held.values.record["hp_most"] = 9999
	held.values.record["hp_limit"] = 9999
	var tries := 0
	while not foe.grab and tries < TRIES:
		tries += 1
		foe.at = held.at + Vector3(sin(held.heading), 0, cos(held.heading)) * (foe.wide + held.wide + 10 * (tries % 8))
		foe.heading = held.heading + PI
		foe.wish_heading = foe.heading
		foe.target = held
		foe.striking = false
		foe.made = 0
		foe._strike(n, 0)
		for i in 200:
			fight.step()
			if foe.grab or not foe.striking:
				break
	if not foe.grab:
		_bad("%d never takes hold in %d attacks" % [who, tries])
		fight.free()
		return
	var hp := int(held.values.record["hp"])
	var rounds := 0
	var far := 0.0
	var number := foe.moves.now
	var by_hand := held.by_hand and not held.alone
	for i in 400:
		fight.stick = Vector2.ZERO
		fight.step()
		if not foe.grab:
			break
		rounds += 1
		if i > 60:
			far = maxf(far, absf(Vector2(foe.at.x - held.at.x, foe.at.z - held.at.z).length() - foe.wide - held.wide))
	var still_there := foe.grab != null
	var shaken := 0
	while foe.grab and shaken < 200:
		shaken += 1
		fight.stick = Vector2(0, 1 if shaken & 1 else -1)
		fight.step()
	fight.stick = Vector2.ZERO
	var states := []
	for i in 400:
		fight.step()
		if states.is_empty() or states[-1] != foe.state():
			states.append(foe.state())
	print("%d on %d: takes hold at attack %d, movement %d; %d rounds without shaking, still there %s, at most %.0f off his side, took %d HP; %d rounds of shaking; then states %s, weight %.2f" % [who, on, tries, number, rounds, still_there, far, hp - int(held.values.record["hp"]), shaken, states, foe.push.weight])
	if by_hand != still_there:
		_bad("%d holds %d for %d rounds" % [who, on, rounds])
	if by_hand and (shaken < 10 or shaken > 40) or foe.grab:
		_bad("%d is shaken off after %d rounds" % [who, shaken])
	if not by_hand and (rounds < 60 or rounds > 125):
		_bad("%d lets go after %d rounds" % [who, rounds])
	if far > 5:
		_bad("%d hangs %.0f away" % [who, far])
	if foe.striking or foe.state() != 1:
		_bad("%d does not stand afterwards: state %d" % [who, foe.state()])
	fight.free()


## A link gives everybody the abilities of all: the same number once and at its highest level, a raised number is added, and all is as before when the link is over.
func _shares(r: Dictionary) -> void:
	var fight := _fight(r, 1037)
	var party := [_of(fight, 1), _of(fight, 2), _of(fight, 3)]
	var has := [[1, 3], [22, 2], [22, 4]]            # +10 attack; 2 HP and 8 HP each second
	var before := []
	for i in 3:
		var f: PortFighter = party[i]
		f.values.record["ability"] = has[i][0]
		f.values.record["ability_level"] = has[i][1]
		f.effects.renew()
		f.values.reckon()
		before.append([f.values.attack, f.effects.much(55), int(f.values.record["hp"])])
	for f: PortFighter in party:
		f.effects.share_abilities(has)
	var inside := party.map(func(f: PortFighter) -> Array: return [f.values.attack, f.effects.much(55), int(f.values.record["hp"])])
	for f: PortFighter in party:
		f.effects.keep_to_himself()
	var after := party.map(func(f: PortFighter) -> Array: return [f.values.attack, f.effects.much(55), int(f.values.record["hp"])])
	print("abilities (attack, HP each second, HP): alone %s, in the link %s, after it %s" % [before, inside, after])
	var gives := absi(inside[1][0] - before[1][0])
	if inside.any(func(a: Array) -> bool: return a[1] != 8.0) or gives != 10 or inside[2][0] - before[2][0] != 10 or after != before:
		_bad("the abilities of a link")
	fight.free()


## Effect 84: whom the blow has met moves at half speed for 60 rounds, only he, and not when the one who struck has fallen.
func _slows(r: Dictionary) -> void:
	var fight := _fight(r, FAST)
	var foe := _of(fight, FAST)
	var jack := _of(fight, 1)
	jack.effects.start([1 << 12 | PortEffects.HOLDS_FAST, 60, 0.0], foe)
	var slow := [jack.effects.slow(), _of(fight, 2).effects.slow(), foe.effects.slow()]
	var far := []
	for part in 2:                                       # 60 rounds with it, 60 without
		var from := jack.at
		for i in 60:
			fight.stick = Vector2(0, 1)
			fight.step()
		far.append(from.distance_to(jack.at))
	jack.effects.start([1 << 12 | PortEffects.HOLDS_FAST, 60, 0.0], foe)
	foe.defeated = true
	print("held fast by %d: slow (he, a companion, the striker) %s, walks %.0f in 60 rounds with it and %.0f after it" % [FAST, slow, far[0], far[1]])
	if slow != [true, false, false] or far[0] < far[1] * 0.35 or far[0] > far[1] * 0.65 or jack.effects.slow():
		_bad("effect 84")
	fight.free()


## Link n with somebody hanging on a member before it begins, and then on the leader while it runs: the holder stays beside him all the time, both get free, and the member is at his place in the end.
func _in_a_link(r: Dictionary, n: int) -> void:
	var fight := _fight(r, 1037, true)
	var foe := _of(fight, 1037)
	var jack := _of(fight, 1)
	var all: Array = fight.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	for f: PortFighter in all:
		for k: String in ["hp", "hp_most", "hp_limit"]:
			f.values.record[k] = 9999
	for f: PortFighter in all:                           # in the recording another one leads
		f.leads = f == jack
	jack.gauge = 100
	var told := []
	for whom: PortFighter in [_of(fight, 2), jack]:
		if whom == jack:
			for i in 400:
				fight.step()
		_seize(fight, foe, whom)
		if not foe.grab:
			if whom == jack and n == PortLinks.GUARD:    # its leader keeps enemies 220 off, farther than this blow reaches; he may be held, but nobody gets there
				told.append("nobody reaches the leader")
			else:
				_bad("link %d: %d is not held" % [n, whom.id])
			continue
		if whom != jack and not fight.links.begin(jack, n, all):
			_bad("link %d does not begin while %d is held" % [n, whom.id])
		var rounds := 0
		var far := 0.0
		var hit := int(whom.values.record["hp"])
		while foe.grab and rounds < 400:
			if whom == jack and rounds > 100:
				fight.stick = Vector2(0, 1 if rounds & 1 else -1)
			if whom == jack and rounds == 60:
				jack.gauge = 100
				fight.strike = true
			fight.step()
			rounds += 1
			if foe.grab and rounds > 60:
				far = maxf(far, absf(Vector2(foe.at.x - whom.at.x, foe.at.z - whom.at.z).length() - foe.wide - whom.wide))
		fight.stick = Vector2.ZERO
		told.append("%d held %d rounds, holder %.0f off, %d HP" % [whom.id, rounds, far, hit - int(whom.values.record["hp"])])
		if foe.grab or far > 5:
			_bad("link %d: %d stays held or the holder is lost" % [n, whom.id])
	for i in 600:
		fight.step()
	var l := jack.link
	var off := -1.0
	if l:
		off = l.members[1].at.distance_to(fight.links.place(l, 1)[0])
	print("link %d: %s; link %s, member %.0f from his place" % [n, "; ".join(told), "runs" if l else "is over", off])
	if l and off > 60:
		_bad("link %d: the member does not come back" % n)
	fight.free()


## The foe strikes until he hangs on him.
func _seize(fight: PortFight, foe: PortFighter, whom: PortFighter) -> void:
	for t in TRIES:
		foe.at = whom.at + Vector3(sin(whom.heading), 0, cos(whom.heading)) * (foe.wide + whom.wide + 10 * (t % 8))
		foe.heading = whom.heading + PI
		foe.wish_heading = foe.heading
		foe.halt()
		foe.target = whom
		foe.striking = false
		foe.made = 0
		foe._strike(_holding_blow(foe), 0)
		for i in 200:
			fight.step()
			if foe.grab or not foe.striking:
				break
		if foe.grab:
			return


## The attack of his that takes hold.
func _holding_blow(foe: PortFighter) -> int:
	for k: String in foe.blows.attacks:
		for h: Dictionary in foe.blows.attacks[k]["hits"]:
			if h["effects"].any(func(e: Array) -> bool: return int(e[0]) & 0xfff == 83):
				return int(k) - 25
	return -1
