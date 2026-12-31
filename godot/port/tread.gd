class_name PortTread
extends Node3D
## What feet leave behind to be seen: dust, leaves, sand and splashes where a foot comes down, prints, ripples and rings in water, and the cloud and the thud when somebody lands.
## Steps_Update and Steps_Dust of the game. Which foot comes down when is steps.gd's part. The dust is figure 4014's (particles/f_2010.json), the rest are its other bodies
## (battle/mark_2010_1.json and _2.json of tools/export_treads.py). Without these files only the thud is heard.

enum {DUST = 1, PRINT = 2, WET_PRINT = 4, WATER = 8, RING = 16, WAKE = 32, RIPPLE = 64, FRAGMENTS = 256}
## Kind of ground, 0 to 15 (table 372380): [what a foot raises, fewest, most, what a landing raises, how much, bits from above].
const KINDS := [["", 0, 0, "", 12, 0],
		["", 2, 8, "P_smoke01", 12, 4], ["", 2, 8, "P_smoke01", 12, 4], ["", 2, 8, "P_smoke01", 12, 4], ["", 2, 8, "P_smoke01", 12, 4], ["", 2, 8, "P_smoke01", 12, 4], ["", 2, 8, "P_smoke01", 12, 4],
		["P_leaf01", 2, 4, "P_leaf01", 9, 0x85], ["P_spore01", 2, 8, "P_spore01", 12, 0x87], ["P_sand01", 2, 8, "P_sand01", 12, 0x87],
		["P_gravel01", 2, 8, "P_gravel01", 12, 0x85], ["P_slime01", 2, 8, "P_slime01", 12, 0x85],
		["", 0, 0, "", 0, 0x100], ["", 2, 8, "P_smoke01", 12, 4], ["P_splash01", 2, 8, "P_splash01", 12, 0xd9], ["P_splash01", 0, 5, "P_splash01", 12, 0x39]]
const DUSTS := "f_2010"            # the sources; gravel and slime are not among them, there the game shows nothing either
const MARKS := "2010_1"            # its movements:
enum {RING_STAYS = 1, SPREADS, SPLASHES, FOOT_PRINT}
const PIECES := "2010_2"           # fragments, its movement 1
const KICK := "2009"               # where a kick meets somebody or a wall, its movement 1
const WET := 180.0                 # rounds in which feet are wet after water
const WAY := 50.0                  # cm (and rounds) from one ring to the next for who walks through water
const DEEP := 30.0                 # water in which one can plunge
const MOST := 48                   # prints and ripples at once; the oldest goes first (the game has room for 196 figures in all)
const THUD := 0x48                 # noise of a landing, set 0, one more for each metre of height, up to 3 more
const PLUNGE := 300                # noise of falling into water or leaping out, set 8
const LOUD := 32.0
enum {KICKED = 1, HURRIES = 2}     # what can be asked for once (bits 1 and 2 of +f0 of the footsteps in the original)
const THROWN := 0x80               # bit of a kind of ground: a kick throws up what lies there
const KICK_FAST := 240.0           # speed forwards that a kick gives the pieces (cm a second; the size 0.5 of the source halves it, there as here)
const HASTE := 120                 # percent of his speed above which he leaves smoke
const HASTE_TIME := 24.0           # rounds from one puff to the next, less the way of a round in cm (18 and 20 from 160 percent on, which nobody reaches: 150 is the most)

## What is remembered of somebody who walks: wet feet, the ring about him in water, the dust he has raised.
class Wet:
	var left := 0.0                # rounds until his feet are dry
	var way := 0.0                 # cm until he makes the next ring
	var out := false               # he was out of the surface's way, so the next plunge splashes
	var ring: PortMark             # stays with him while he stands in water
	var was := Vector3.INF
	var heading := 0.0
	var flew := false              # was in the air a round ago
	var asks := 0                  # KICKED, HURRIES: is shown in his next round
	var hurried := 0.0             # rounds he has run faster than usual since the last puff
	var sprang := false            # the bounce that is told now has been seen already: a fight that stands still tells it again

var sound: PortSound
var made := {}                     # what -> how often, for checks
var _data := ""
var _mods: Mods
var _dust: PortParticles
var _marks: Array[PortMark] = []   # that run
var _free := {}                    # file -> those that are over and can be used again
var _wet := {}                     # actor -> Wet
var _none := {}                    # files that are not there


## data, mods: where the pictures come from; by: what noises are played with.
func open(data: String, mods: Mods, by: PortSound) -> void:
	_data = data
	_mods = mods
	sound = by


## Another room: nothing stays.
func clear() -> void:
	for w: Wet in _wet.values():
		if w.ring:
			_marks.append(w.ring)
	_wet.clear()
	for m in _marks:
		_rest(m)
	_marks.clear()
	if _dust:
		_dust.queue_free()
		_dust = null


## Height (cm, down) of what one stands on that under() of the ground has found: in water its surface, else the ground (Steps_SurfaceHeight 00294190).
static func height(ground: PortGround) -> float:
	var high := ground.surface() if ground.word >= 0 and int(KINDS[ground.word & 15][5]) & WATER else INF
	return high if high < INF else ground.y


## A foot has come down. at: where, just above the ground; size: of the box under it (cm); fast: his way in 1/60 s (cm).
func foot(w: PortJack, at: Vector3, size: Vector3, fast: float, ground: PortGround) -> void:
	var kind: Array = KINDS[ground.word & 15 if ground.word >= 0 else 0]
	var bits: int = kind[5]
	fast = minf(fast, 15)
	if bits & WATER:                                     # under water the marks belong on its surface
		var high := ground.surface()
		if high < INF and w.at.y > high:
			at.y = high - 1
	var wide := Vector2(size.x, size.z)
	if bits & DUST:
		var s := 0.5 + fast / 16                         # half at rest, all of it at speed 8
		var large := Vector3(0.02 * wide.x, 0.01 * (wide.x + wide.y), 0.02 * wide.y)      # 1 = a foot 50 wide
		var many := int(kind[1]) + int((kind[2] - kind[1]) * large.y * s)
		if many == 1:
			many = 2
		_throw(kind[0], many, at, w.heading, Vector3(large.x * s, large.y * minf(s, 2), large.z * s))
		if bits & RIPPLE:
			var r := maxf(wide.x / 15, wide.y / 35)
			_show(MARKS, SPREADS, at, Vector3(0, randf() * TAU, 0), Vector3(r, 1, r))
	if bits & PRINT or bits & WET_PRINT and _of(w).left > 0:
		_show(MARKS, FOOT_PRINT, at, PortGround.lying(ground.slope(), w.heading), Vector3(wide.x / 15, 1, wide.y / 35))      # 1 = a foot 15 wide and 35 long
	if bits & FRAGMENTS:
		_show(PIECES, 1, at, Vector3(0, randf() * TAU, 0), Vector3.ONE)


## Asks for something that shows once, in his next round: KICKED or HURRIES (Jack_Update 00387e90 and Jack_CountRun do it so).
func ask(w: PortJack, what: int) -> void:
	_of(w).asks |= what


## Counts how long he runs faster than usual, and asks for a puff of smoke when it is time (Jack_CountRun 00385cb0).
## percent: of his speed, 100 = as the movement was made; way: along the ground in this round (cm). Whoever stands keeps what was counted, whoever is slower begins anew.
func hurry(w: PortJack, percent: int, way: float) -> void:
	var one := _of(w)
	if percent <= HASTE:
		one.hurried = 0
	elif way > 0:
		if one.hurried < HASTE_TIME - way:
			one.hurried += 1
		else:
			one.hurried = 0
			ask(w, HURRIES)


## Shows what was asked for (the end of Steps_Update 00294500). kind: the row of KINDS he stands on.
func _asked(w: PortJack, one: Wet, kind: Array) -> void:
	var ahead := Vector3(sin(w.heading), 0, cos(w.heading))
	if one.asks & KICKED and kind[0] and int(kind[5]) & THROWN:
		var toes := w.moves.numbered("FootBox_R1")       # the second foot, which kicks
		if toes >= 0 and toes < w._is.size():
			var o: Vector3 = w._is[toes].origin * 100
			_throw(kind[3], kind[4], Vector3(o.x, -o.y, -o.z) + ahead * w.moves.size[toes].z / 2, 0, Vector3(0.5, 1, 0.5), {"speed": ahead * KICK_FAST})
	if one.asks & HURRIES:
		_throw("P_smoke01", 1, w.at + Vector3(0, -20, 0) - ahead * 40, 0, Vector3.ONE * 0.1)
	one.asks = 0


## One round of somebody, whether a foot comes down or not: wet feet, water, landing. shape: his body and feet (PortBodies.treading; some have feet but no body); silent: he makes no noise.
func body(w: PortJack, ground: PortGround, shape: Dictionary, silent: bool) -> void:
	var one := _of(w)
	var springs := w.springs()
	var landed := one.flew and not w.in_air() or springs and not one.sprang      # when he bounces and when he comes to rest (bit 0 of +85, Throw_Update)
	one.flew = w.in_air()
	one.sprang = springs
	var from := one.was if one.was.is_finite() and one.was.distance_to(w.at) < 100 else w.at
	var turned := absf(wrapf(w.heading - one.heading, -PI, PI)) > 0.001
	one.was = w.at
	one.heading = w.heading
	ground.under(w.at)
	var kind: Array = KINDS[ground.word & 15 if ground.word >= 0 else 0]
	var bits: int = kind[5]
	if one.asks:
		_asked(w, one, kind)
	one.left = WET if bits & WATER else maxf(one.left - 1, 0)
	if not bits & WATER and not landed:                  # most rounds of most people end here
		one.way = 0
		one.out = true
		_no_ring(one)
		return
	var gone := w.at - from
	var fast := minf(gone.length(), 15)
	var high := ground.surface() if bits & WATER else INF
	var size := Vector3.ONE                              # 1 = a body 25 in radius
	if shape.has("kind"):
		size = Vector3.ONE * 0.04 * shape["radius"] if shape["kind"] == 1 else Vector3(0.04 * shape["wide"], 0.02 * (shape["wide"] + shape["deep"]), 0.04 * shape["deep"])
	var middle := w.at + (Vector3(shape["x"], 0, shape["z"]).rotated(Vector3.UP, w.heading) if shape.has("kind") else Vector3.ZERO)
	if landed:
		var at := Vector3(middle.x, high - 1 if w.at.y > high else middle.y, middle.z)
		_throw(kind[3], int(kind[4] * size.y), at, w.heading, Vector3.ONE * 0.7 + size * 0.3)
		if bits & FRAGMENTS:
			_show(PIECES, 1, at, Vector3(0, randf() * TAU, 0), Vector3.ONE)
		if shape.has("kind") and not silent and not bits & WATER:
			_heard(0, THUD + mini(int(shape["high"] / 100), 3), at)
	if high == INF:
		one.out = true
		return
	var before := from.y
	if gone.y >= 2 and before < high and w.at.y >= high and ground.y - before > DEEP or gone.y <= -2 and before >= high and w.at.y < high or landed and w.at.y >= high:
		if one.out:
			one.out = false
			_show(MARKS, SPLASHES, Vector3(middle.x, high - 1, middle.z), Vector3(0, w.heading, 0), Vector3(0.5 + 0.5 * size.x, 0.9 + 0.1 * size.y, 0.5 + 0.5 * size.z))
			if not silent:
				_heard(8, PLUNGE, middle)
	else:
		one.out = true
	var stands := w.at.y > high                          # his feet are below the surface
	if bits & RING and stands:
		if not one.ring:
			one.ring = _new(MARKS, RING_STAYS)
		if one.ring:
			one.ring.at = Vector3(middle.x, high - 1, middle.z)
			one.ring.heading = w.heading
			one.ring.large = Vector3(size.x, 1, size.z)
	else:
		_no_ring(one)
	if bits & WAKE:
		if one.way > 0:
			one.way -= (1 + fast + (2.0 if turned else 0.0))
		if stands and fast >= 1 and one.way <= 0:
			one.way = WAY
			var s := 2 * fast + (2.0 if turned else 0.0)
			var at := Vector3(middle.x, high - 1, middle.z)
			_show(MARKS, SPREADS, at, Vector3(0, w.heading, 0), Vector3(size.x + 0.05 * s, 1, size.z + 0.05 * s), 1 + 0.05 * (1 + s) * randf())
			var large := Vector3.ONE * 0.7 + size * 0.3
			large.y *= 0.5
			_throw(kind[0], int(kind[1]) + int((kind[2] - kind[1]) * 0.125 * fast), at, w.heading, large)


## So many pieces of dust fly up here, at once (Figure_Emit). what: name of the source; at: cm, y down; large: 1 = as made; given: what the pieces get besides, as for PortParticles.emit.
func _throw(what: String, many: int, at: Vector3, heading: float, large: Vector3, given := {}) -> void:
	if many <= 0 or not what:
		return
	made[what] = made.get(what, 0) + many
	if not _dust and not _none.has(DUSTS):
		_dust = PortParticles.open(_data, DUSTS, _mods)
		if _dust:
			add_child(_dust)
		else:
			_none[DUSTS] = true
	if not _dust:
		return
	for s: PortParticles.Source in _dust.sources.values():
		if s.row["name"] == what:
			s.at = Transform3D(Basis(Vector3.UP, heading).scaled_local(large), at)
			_dust._calls = 0
			_dust.emit(s, many, given)
			return


## A kick has met something: a yellow flash at the foot, turned as he stands (Kick_ShowFigure).
func kick(at: Vector3, heading: float) -> void:
	_show(KICK, 1, at, Vector3(0, heading, 0), Vector3.ONE)


## One puff of smoke at a place, without a foot (Steps_Dust, asked by the links). large: 1 = as made.
func puff(at: Vector3, heading: float, large: float) -> void:
	_throw("P_smoke01", 1, at, heading, Vector3.ONE * large)


## A figure that goes away when its movement is over (Figure_Create). lean: round x, y and z.
func _show(file: String, movement: int, at: Vector3, lean: Vector3, large: Vector3, fast := 1.0) -> void:
	made[file + " %d" % movement] = made.get(file + " %d" % movement, 0) + 1
	if _marks.size() >= MOST:
		_rest(_marks.pop_front())
	var m := _new(file, movement)
	if not m:
		return
	m.at = at
	m.heading = lean.y
	m.lean = Vector3(lean.x, 0, lean.z)
	m.large = large
	m._moves.speed = fast
	_marks.append(m)


## One of these figures with a movement begun; those that are over are used again. null = there is none, as without a screen.
func _new(file: String, movement: int) -> PortMark:
	if _none.has(file):
		return null
	var these: Array = _free.get_or_add(file, [])
	var m: PortMark = these.pop_back() if these else PortMark.open(_data, _mods, file) if DisplayServer.get_name() != "headless" else null
	if not m:
		_none[file] = true
		return null
	if not m.get_parent():
		add_child(m)
	m.begin_new()
	m.play(movement)
	return m


## Puts a figure away until one of its kind is wanted.
func _rest(m: PortMark) -> void:
	m.visible = false
	_free[m.file].append(m)


## The ring goes: he has left the water.
func _no_ring(one: Wet) -> void:
	if one.ring:
		_rest(one.ring)
		one.ring = null


## What is noted about his feet, made anew for whom nothing is known.
func _of(w: PortJack) -> Wet:
	var one: Wet = _wet.get(w)
	if not one:
		one = Wet.new()
		_wet[w] = one
	return one


## A noise at a place, number n of a set.
func _heard(set_of: int, n: int, at: Vector3) -> void:
	made["noise %d" % n] = made.get("noise %d" % n, 0) + 1
	if sound:
		sound.noise(set_of, n, LOUD, 0x40000000, func() -> Vector3: return at)


## One round (1/60 s) for all that is there.
func step(eye: Camera3D) -> void:
	if _dust:
		_dust.step(eye)
	for w: Wet in _wet.values():
		if w.ring:
			w.ring.step(true)
	var left: Array[PortMark] = []
	for m in _marks:
		m.step()
		if m.over:
			_rest(m)
		else:
			left.append(m)
	_marks = left


## So far (0 to 1) between the last two rounds.
func show_between(u: float, eye: Basis) -> void:
	if _dust:
		_dust.show_between(u)
	for m in _marks:
		m.show_between(u, eye)
		m.visible = true
	for w: Wet in _wet.values():
		if w.ring:
			w.ring.show_between(u, eye)
			w.ring.visible = true
