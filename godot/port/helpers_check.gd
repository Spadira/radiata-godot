extends SceneTree
## The helper figures of commands: helpers_check.gd -- RECORDING (a fight with companions and enemies, as h2.json)
## The leader of the party gives Power Injection (13) to all: for each one who took it a helper has to come, and its touch gives the effect when its ball begins to
## strike (picture 55 of its movement). Then Black Magic Song (23): each one's helper takes HP from him and brings as many to the leader. And Earthquake (29): the side is thrown up, and when the leader has landed its helper has to hurt the enemies.

const EFFECT := 26                 # what Power Injection gives

var _wrong := 0  # how many tests failed


## Sets up the fight without scripts, then both commands.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var order := []
	var clothes := {}
	for k: String in r["who"]:
		var o: Dictionary = r["who"][k]
		order.append({who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(o["place"]), 20, int(o["bits"])]})
		clothes[int(k.get_slice("#", 0))] = int(o["clothes"])
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))), order, [1], 1, clothes, false)
	var all: Array = []
	var leader: PortFighter
	for f in fight.fighters:
		var a := f.actor as PortFighter
		a.brain = null
		all.append(a)
		if f.side == 0 and a.leads:
			leader = a
	if not leader:
		print("nobody of the party leads")
		_wrong += 1
	else:
		_power(fight, leader, all)
		_quake(fight, leader, all)
		_song(fight, leader, all)
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## Power Injection: a helper for each, and when its effect comes.
func _power(fight: PortFight, leader: PortFighter, all: Array) -> void:
	leader.gauge = 100
	var sent := fight.missiles.sent
	if not leader.orders.start(PortOrders.POWER_INJECTION, null, null, all):
		print("   WRONG: the command cannot be given")
		_wrong += 1
		return
	var party := all.filter(func(a: PortFighter) -> bool: return a.side == leader.side)
	var works := -1
	var got := {}
	for i in 400:
		fight.step()
		if works < 0 and leader.orders.giving == -1:
			works = i
		for a: PortFighter in party:
			if not got.has(a) and a.effects.has(EFFECT):
				got[a] = i
	var helpers := fight.missiles.sent - sent
	var told := party.map(func(a: PortFighter) -> String: return "%d after %d" % [a.id, got.get(a, -1) - works])
	print("Power Injection: takes hold in round %d, %d helpers; effect %d: %s" % [works, helpers, EFFECT, ", ".join(told)])
	if helpers != party.size() or got.size() != party.size():
		print("   WRONG: %d helpers and %d effects for %d people" % [helpers, got.size(), party.size()])
		_wrong += 1
	for a: PortFighter in got:
		var after: int = got[a] - works
		if after < 54 or after > 58:                     # picture 55 of the helper's movement; the original: 57 (two recordings, 178 sixtieths from the gauge to the HP)
			print("   WRONG: %d gets it %d rounds after the command took hold" % [a.id, after])
			_wrong += 1


## Earthquake: who is thrown up, when the helper comes, who loses HP.
func _quake(fight: PortFight, leader: PortFighter, all: Array) -> void:
	leader.gauge = 100
	var before := {}
	for a: PortFighter in all:
		before[a] = int(a.values.record["hp"])
	var sent := fight.missiles.sent
	if not leader.orders.start(PortOrders.EARTHQUAKE, null, null, all):
		print("   WRONG: the earthquake cannot be given")
		_wrong += 1
		return
	var works := -1
	var up := {}
	var helper := -1
	var over := -1
	var touched := -1                                    # when the leader first touches the ground
	for i in 900:
		fight.step()
		if touched < 0 and leader.push.state == PortThrow.BOUNCES:
			touched = i
		if works < 0 and leader.orders.giving == -1:
			works = i
		for a: PortFighter in all:
			if a.side == leader.side and a.push.flies():
				up[a] = true
		if helper < 0 and fight.missiles.sent > sent:
			helper = i
		if works >= 0 and over < 0 and not leader.orders.quakes:
			over = i
	var hurt := all.filter(func(a: PortFighter) -> bool: return a.side != leader.side and int(a.values.record["hp"]) < before[a])
	var own := all.filter(func(a: PortFighter) -> bool: return a.side == leader.side and int(a.values.record["hp"]) < before[a])
	print("Earthquake: takes hold in round %d, %d of the side in the air, the helper comes %d rounds later, over after %d; enemies hurt: %s; own side hurt: %d" % [
			works, up.size(), helper - works, over - works, hurt.map(func(a: PortFighter) -> String: return "%d#%d -%d" % [a.id, a.copy, before[a] - int(a.values.record["hp"])]), own.size()])
	if up.size() < 2 or helper < 0 or over < 0:
		print("   WRONG: the side has to jump and the helper has to come")
		_wrong += 1
	if touched < 0 or helper > touched + 1:
		print("   WRONG: the helper comes in round %d, the leader touches the ground in %d" % [helper - works, touched - works])
		_wrong += 1
	if hurt.is_empty() or own.size():
		print("   WRONG: the helper has to hurt the enemies and nobody else")
		_wrong += 1


## Black Magic Song: a helper for everybody but the leader, what each one loses and what the leader gets.
func _song(fight: PortFight, leader: PortFighter, all: Array) -> void:
	for i in 400:                                        # until all stand again after the earthquake
		fight.step()
	leader.gauge = 100
	var side := all.filter(func(a: PortFighter) -> bool: return a.side == leader.side and a != leader)
	leader.values.record["hp"] = 1
	var had := {}
	var gone := {}                                       # singer -> HP he lost; what heals him meanwhile does not count
	for a: PortFighter in side:
		had[a] = int(a.values.record["hp"])
		gone[a] = 0
	PortHelpers.Song.lost = 0
	var sent := fight.missiles.sent
	if not leader.orders.start(PortOrders.BLACK_MAGIC_SONG, null, null, all):
		print("   WRONG: the song cannot be sung")
		_wrong += 1
		return
	var got := []                                        # rounds in which the leader gets HP
	var last := 1
	var helpers := 0
	var first: PortHelpers.Song                          # the first helper that brings something, its movements, and when the last of them began
	var ways := {}                                       # song -> [movement, movement laid over it, round]
	for i in 900:
		fight.step()
		helpers = maxi(helpers, leader.orders.songs.size())
		for s: PortHelpers.Song in leader.orders.songs:
			var now_ := [s.helper.now, int(s.helper.look.get("over", 0))]
			var way: Array = ways.get_or_add(s, [])
			if not way or way[-1].slice(0, 2) != now_:
				way.append(now_ + [i])
			if s.step == PortHelpers.Song.GIVES and not first:
				first = s
		for a: PortFighter in side:
			gone[a] += maxi(had[a] - int(a.values.record["hp"]), 0)
			had[a] = int(a.values.record["hp"])
		var now := int(leader.values.record["hp"])
		if now != last:
			got.append([i, now - last])
		last = now
	var lost := gone.values()
	var taken := 0
	for n: int in lost:
		taken += n
	var given: int = mini(taken - PortHelpers.Song.lost, leader.values.most_hp() - 1)      # a helper that comes to the ground on its way back gives nothing
	print("Black Magic Song: %d helpers, %d figures; the singers lose %s, the leader gets %s, %d HP came to the ground" % [helpers, fight.missiles.sent - sent, lost, got, PortHelpers.Song.lost])
	if helpers != side.size() or lost.any(func(n: int) -> bool: return n <= 0) or last - 1 != given or leader.orders.songs:
		print("   WRONG: %d helpers for %d singers, %d taken, %d given, %d still on their way" % [helpers, side.size(), taken, last - 1, leader.orders.songs.size()])
		_wrong += 1
	if first:
		var way: Array = ways[first]
		var plays := way.map(func(x: Array) -> Array: return x.slice(0, 2))
		var gives: int = got[0][0] - way[-1][2] if got else -1
		print("   its movements and the one laid over: %s; it gives %d rounds after the last began" % [plays, gives])
		if plays != [[1, 2], [2, 2], [3, 2], [1, 3], [2, 3], [4, 3]] or absi(gives - PortHelpers.Song.STAYS) > 2:
			print("   WRONG: it flies, bursts, draws, flies back in another colour, bursts, and gives after %d rounds" % PortHelpers.Song.STAYS)
			_wrong += 1
	else:
		print("   WRONG: no helper gives anything")
		_wrong += 1
