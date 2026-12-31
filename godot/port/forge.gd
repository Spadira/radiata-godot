class_name PortForge
## Two smiths strengthen the weapons of companions: Warc in the shop at the arena and Vladimir of the dwarves. Not the original's; rules, prices and sounds are the playtest's (player_forge.cpp, player_sound.cpp).
## With somebody in the party whose weapon can be raised, their question has one more answer before the last. The steps lie in variables of the game nobody uses, four bits for each person, so saved games have them.

const SMITHS := [112, 165]  # Warc, Vladimir
const WORTH := 12                  # strength of a step
const PRICES := [3000, 6000, 12000, 20000, 32000, 48000, 70000, 100000, 140000, 200000]  # dagols for step 1, 2, ..
const STEPS := 200                 # variable of the first eight people
const GOAL := 301.0                # strength a weapon can be brought to at level 70
const FAR := 70  # the level a weapon is measured at

const RATE := 48000  # of the sound, in a second
const TONES := [[1180, 0.30, 0.42], [1893, 0.45, 0.50], [2740, 0.80, 0.55], [3418, 1.0, 0.48], [4226, 0.70, 0.36], [5190, 0.50, 0.27], [6380, 0.35, 0.18], [7740, 0.22, 0.12], [9250, 0.12, 0.08]]      # Hz, how loud, seconds it rings
const BLOWS := [[0.02, 0.50], [0.30, 0.58], [0.66, 1.0]]  # of the hammer: [second, how hard]
const LAST_BLOWS := [[1.02, 0.34], [1.18, 0.26]]      # when the weapon is finished
const ROOM := [[0.029, 0.20], [0.047, 0.14], [0.083, 0.09]]  # echoes: [seconds later, how loud]

static var _most := {}  # person -> steps, worked out once


## How far this weapon has been raised, 0 to 15.
static func step(state: PortState, who: int) -> int:
	return state.vars[STEPS + who / 8] >> who % 8 * 4 & 15 if who > 1 and who < PortCompanion.LAST else 0


## One step more. Whether there may be one is asked in work.
static func raise(state: PortState, who: int) -> void:
	state.vars[STEPS + who / 8] += 1 << who % 8 * 4


## The weaker somebody is at level 70 as the game has it, the more steps there are.
static func most(data: String, who: int) -> int:
	if not _most.has(who):
		var record := PortMenu.things_of(data).record(who)
		var strength := float(record.get("atk", 0))
		var growth: Array = PortRecords.more(data).get("growth", {}).get(str(who), [])
		for level in range(int(record.get("level", 1)) + 1, FAR + 1):
			var k := (level - 1) * 5 + 1
			strength += float(growth[k]) if k < growth.size() else 0.0
		_most[who] = clampi(_nearest((GOAL - strength) / WORTH), 2, 10)
	return _most[who]


## The nearest whole number, a half goes to the even one: 2.5 is 2. The playtest counted the steps like this, and five people would have one more otherwise.
static func _nearest(x: float) -> int:
	var low := floori(x)
	return low + low % 2 if x - low == 0.5 else roundi(x)


## What it adds to his weapon in a fight, and on the pages that show it. Only while he is one of the party.
static func adds(state: PortState, who: int) -> int:
	return WORTH * step(state, who) if PortExtras.forge and state and PortCompanion.is_one(state, who) else 0


## The weapon he holds, 0 = none.
static func weapon_of(state: PortState, data: String, who: int) -> int:
	for n: int in state.worn_by(who):
		if int(PortBag.thing(data, n).get("kind", 0)) == 1:
			return n
	return 0


## Who can be brought here.
static func company(state: PortState, data: String) -> Array:
	return state.party.map(func(p: Array) -> int: return p[0]).filter(func(who: int) -> bool: return PortCompanion.is_one(state, who) and weapon_of(state, data, who) > 0)


## Dagols for the next step, 0 = there is none.
static func price(state: PortState, data: String, who: int) -> int:
	var n := step(state, who)
	return PRICES[n] if n < most(data, who) else 0


## Pays and raises the weapon. false = it is finished or the money is not enough.
static func work(state: PortState, data: String, who: int) -> bool:
	var cost := price(state, data, who)
	var purse := PortGoods.money(state, data, state.leads)
	if not cost or purse < cost:
		return false
	PortRecords.set_value(state, data, state.leads, 0x06, purse - cost)
	raise(state, who)
	return true


# ---- in the talk with the smith

## The question of a shop with one more answer before the last. The same lines come back if it is none, or nobody is there for it.
static func asks(state: PortState, data: String, who: int, said: Array) -> Array:
	if not PortExtras.forge or not who in SMITHS or said.size() < 2 or not company(state, data):
		return said
	for i in said[1].size():
		if int(said[1][i].get("choices", 0)) == 3:
			var out := said.duplicate(true)
			var rows: PackedStringArray = str(out[1][i]["text"]).split("\n")
			rows.insert(rows.size() - 1, "Forge")
			out[1][i]["text"] = "\n".join(rows)
			out[1][i]["choices"] = 4
			out[1][i]["forge"] = true
			smith = who
			return out
	return said


## His script knows three answers: ours is "buy" with another page behind it, the last one is the third again.
static func answer(page: Dictionary, which: int) -> int:
	open_next = page.has("forge") and which == 3
	return {3: 1, 4: 3}.get(which, which) if page.has("forge") else which


static var open_next := false      # the shop that opens now is his anvil
static var smith := 0  # person whose anvil it is


# ---- the hammer

## The sound of the anvil, worked out here: three blows, two more at the last step (last). level: the step reached, it rings a little higher with each.
static func hammer(level: int, last: bool) -> AudioStreamWAV:
	var long := 3.0 if last else 2.4
	var all := PackedFloat32Array()
	all.resize(int(long * RATE))
	var pitch := 1 + 0.012 * (level - 1)
	var chance := RandomNumberGenerator.new()
	chance.seed = 11
	for b: Array in BLOWS + (LAST_BLOWS if last else []):
		var from := int(b[0] * RATE)
		for t: Array in TONES:                           # a hard blow rings brighter; two tones close together beat
			var loud: float = 0.16 * t[1] * b[1] * ((0.4 + 0.6 * b[1]) if t[0] > 4000 else 1.0) * (0.85 + 0.15 * chance.randf_range(-1, 1))
			_ring(all, from, t[0] * pitch, t[2], loud, 0.0)
			_ring(all, from, t[0] * pitch * 1.0017, t[2], loud * 0.6, chance.randf_range(-3, 3))
		var before := 0.0
		for i in mini(2400, all.size() - from):          # the click, and the thud of the block under it
			var s := float(i) / RATE
			var n := chance.randf_range(-1, 1)
			all[from + i] += b[1] * 0.55 * ((n - 0.5 * before) * exp(-s / 0.0022) + sin(TAU * (120 * s + 3 * (1 - exp(-s / 0.012)))) * exp(-s / 0.028))
			before = n
	for e: Array in ROOM:
		var off := int(e[0] * RATE)
		for i in range(all.size() - 1, off - 1, -1):
			all[i] += all[i - off] * e[1]
	var top := 0.0001
	for x in all:
		top = maxf(top, absf(x))
	var bytes := PackedByteArray()
	bytes.resize(all.size() * 2)
	for i in all.size():
		bytes.encode_s16(i * 2, int(all[i] / top * 0.78 * minf(1, (all.size() - i) / 4800.0) * 32767))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = bytes
	return s


## One tone that fades, from one value to the next without asking for a sine each time.
static func _ring(all: PackedFloat32Array, from: int, hertz: float, fades: float, loud: float, phase: float) -> void:
	var turn := TAU * hertz / RATE
	var less := exp(-1.0 / (fades * RATE))
	var a := 2 * cos(turn) * less
	var c := less * less
	var y1 := sin(phase - turn) / less * loud
	var y2 := sin(phase - 2 * turn) / c * loud
	for i in mini(int(fades * 7.6 * RATE), all.size() - from):
		var y := a * y1 - c * y2
		all[from + i] += y * minf(1, i / 24.0)
		y2 = y1
		y1 = y
