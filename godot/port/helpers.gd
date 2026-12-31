class_name PortHelpers
extends RefCounted
## The helper figures of commands. A command with an effect on each one makes a figure of its own for everybody it is meant for; the figure stays with him and its
## touch gives the effect, as a blow would (Fighter_CommandWorks, Fighter_CreateHelper). The earthquake throws the side up and makes its helper when the leader lands
## (Earthquake_Update). The figures and their small scripts are those of battle/missiles.json; the person and the script stand in the record of the command.

const WITH_HELPER := [13, 15, 16, 18, 20, 21, 22, 24, 25, 26, 27]      # 23, Black Magic Song, has a class of its own: Song
const QUAKE := [0x1028, 2]         # person and script of the earthquake's helper
const JUMP := 5.0                  # speed with which the side is thrown straight up


## Person and script of the helper in the record of a command; [0, 0] = it has none.
static func of(data: Dictionary) -> Array:
	var head := String(data.get("head", "")).hex_decode()
	if head.size() < 9 or not (head[7] | head[8] << 8):
		return [0, 0]
	return [head[5] | head[6] << 8, head[7] | head[8] << 8]


## The command as the attack its helper makes: the effects of its hits count as those of a command.
static func attack_of(data: Dictionary) -> Dictionary:
	var head := String(data.get("head", "")).hex_decode()
	var hits := []
	for h: Dictionary in data["hits"]:
		var one := h.duplicate()
		one["effects"] = (h["effects"] as Array).map(func(e: Array) -> Array: return PortOrders._of_command(e))
		hits.append(one)
	return {element = head[0] if head.size() > 4 else 0, kind = head[3] if head.size() > 4 else 4, target = head[4] if head.size() > 4 else 0, hits = hits}


## The helper of this command for one of those who took it. false = the figure is not there.
static func send(missiles: PortMissiles, by: PortFighter, command: int, data: Dictionary, whom: PortFighter) -> bool:
	var helper := of(data)
	if not missiles or not helper[0] or not command in WITH_HELPER:
		return false
	var m := missiles.put(by, helper[0], helper[1], whom, Vector3.ZERO, 1, 0, attack_of(data))
	return m != null


## Black Magic Song (figure 1026, script 1): one helper for each one of the side who obeys. It sets out above the leader, flies to its singer and strikes
## him with the first blow of the command, bursts where it is, stays with him while it draws, flies back in another colour, touches the leader with the second blow, which does nothing,
## and bursts again; 50 pictures later the third gives him as many HP as the first one took. A singer who is gone before he is struck, or whose helper comes near the ground on either way: it bursts and gives nothing.
## That happens on the way back when the singer stands about 2 metres from the leader: it flies up and cannot turn sharply enough to meet him.
class Song:
	enum {GOES, HAS_MET, DRAWS, COMES, IS_BACK, WAITS, GIVES}
	const FLOOR := 10                  # as near to the floor it ends
	const ABOVE := 100.0               # units above the leader's feet it begins
	const TURNS_AFTER := 4             # rounds it flies straight on before it turns to its goal
	const TURNS := 0.0872665           # radians a round it turns
	const PART := "MoveBox"            # of the singer and of the leader: where it goes and stays
	const BACK_ABOVE := 150.0          # above the singer it sets out for the way back
	const BACK := 20.0                 # units a round on the way back
	const STAYS := 50                  # rounds it is with the leader before it gives
	const FLASH := 0xfcb               # figure seen at the leader then
	enum {FLIES = 1, BURSTS = 2, DRAWING = 3, GIVING = 4}      # its movements
	var by: PortFighter  # the leader
	var singer: PortFighter
	var helper: PortMissiles.Missile
	var step := GOES
	var took := 0  # HP the first blow took
	static var lost := 0  # HP helpers have taken and never brought, for checks
	var _missiles: PortMissiles
	var _since := 0  # rounds in this step

	## The helper for one singer; null = its figure is not in the data.
	static func begin(missiles: PortMissiles, leader: PortFighter, whom: PortFighter, data: Dictionary) -> Song:
		var helper_of := PortHelpers.of(data)
		if not missiles or not helper_of[0]:
			return null
		var m := missiles.put(leader, helper_of[0], helper_of[1], leader, Vector3(0, -ABOVE, 0), FLIES, 0, PortHelpers.attack_of(data))
		if not m:
			return null
		var s := Song.new()
		s.by = leader
		s.singer = whom
		s.helper = m
		s._missiles = missiles
		m.target = whom
		m.lasts = true
		m.solid = true
		s._fly(float(m.way["push"]["speed"][2]) if m.way.has("push") else 15.0)
		return s

	## It sets out straight upwards at this speed, units a round, turned as its singer is; a little later it turns to its goal, up and down too.
	func _fly(speed: float) -> void:
		helper.stays_with = null
		helper.heading = singer.heading
		helper.lean = Vector3(PI / 2, 0, 0)
		helper.moves_on = true
		helper.flown = 0
		helper.homed = 0
		helper.speed = Vector3(0, 0, speed)
		helper.way = {push = {speed = [0, 0, speed], change = [0, 0, 0], least = [0, 0, 0], most = [0, 0, 0], far = 0.0, bits = 0}, turns = {homes = [TURNS, TURNS, 0.0, 0, PART, TURNS_AFTER, -1, 0]}}

	## The next step. Its hits are counted on from the first one, as its noises go by them.
	func _go(to: int, movement: int) -> void:
		step = to
		_since = 0
		_missiles._play(helper, movement)

	## It bursts where it is and strikes nobody meanwhile; from then on it carries blow n for the leader.
	func _burst(to: int, n: int) -> void:
		_go(to, BURSTS)
		helper.way = {}
		helper.moves_on = false
		helper.solid = false
		helper.target = by
		helper.blow = n
		helper.struck.clear()

	## Its script is over: what still plays of it goes on by itself. true, as tick() wants it.
	func _leave() -> bool:
		helper.way = {}
		helper.moves_on = false
		helper.lasts = false
		helper.left = true
		helper.state = PortMissiles.ENDS
		return true

	## It gives nothing: it bursts and goes.
	func _fails() -> bool:
		helper.solid = false
		_missiles._play(helper, BURSTS)
		return _leave()

	## With somebody from now on.
	func _stay(whom: PortFighter) -> void:
		helper.lean = Vector3.ZERO
		helper.heading = singer.heading
		helper.stays_with = whom
		helper.stays_part = PART

	## One round. true = it is over.
	func tick() -> bool:
		_since += 1
		if by.defeated or not by.shown or helper.age > PortMissiles.LONGEST:
			_missiles.dismiss(helper)
			return true
		match step:
			GOES:
				if helper.landed > 0:
					took = maxi(helper.last_damage, 0)
					_burst(HAS_MET, 1)
				elif singer.defeated or not singer.shown or _missiles.height_of(helper) <= FLOOR:
					return _fails()
			HAS_MET:
				if _missiles._played(helper):
					_go(DRAWS, DRAWING)
					_stay(singer)
					helper.solid = true
			DRAWS:
				if _missiles._played(helper):
					helper.at = singer.at + Vector3(0, -BACK_ABOVE, 0)
					_go(COMES, FLIES)
					_fly(BACK)
					_missiles.lay_over(helper, PortMissileBack.COLOUR_BACK)
			COMES:
				if helper.landed > 1:
					_burst(IS_BACK, 2)
				elif _missiles.height_of(helper) <= FLOOR:
					lost += took
					return _fails()
			IS_BACK:
				if _missiles._played(helper):
					_go(WAITS, GIVING)
					_stay(by)
			WAITS:
				if _since >= STAYS:
					step = GIVES
					by.effects.pain = took                   # what the third blow gives; those of other helpers come between
					helper.solid = true
					_missiles.put(by, FLASH, 1, by, Vector3.ZERO, 1, 0, {})
			GIVES:
				if _missiles._played(helper):
					return _leave()
		return false


## The command that throws the whole party into the air, so that an earthquake follows where they come down.
class Quake:
	var by: PortFighter  # who gave the command
	var step := 0  # 0 the side is thrown up, then they are in the air
	var _flew := false  # the leader has left the ground

	## One round. true = the command is over.
	func tick(all: Array, missiles: PortMissiles, data: Dictionary) -> bool:
		match step:
			0:
				var thrown := 0
				for f: PortFighter in all:
					if f != by and f.side == by.side and f.id < 2000 and f.shown and f.state() != 10 and f.throw_with(JUMP, PI / 2, f.heading + PI):
						thrown += 1
				if not thrown:                               # nobody could jump: over, without harm
					return true
				by.throw_with(JUMP, PI / 2, by.heading + PI)
				step = 1
			1:
				if by.push.has_not_landed():
					_flew = true
				elif _flew:                                  # he has touched the ground, and may bounce yet: the helper does the harm
					if missiles:
						var m := missiles.put(by, QUAKE[0], QUAKE[1], by, Vector3.ZERO, 1, 0, PortHelpers.attack_of(data))
						if m:
							m.solid = true
					return true
				if by.state() != 9:                          # no longer falling: over as well, even if he never landed
					return true
		return false
