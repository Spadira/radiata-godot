class_name PortHeadNotes
## The one sign over the head of a fighter (window 16 of the original): "!" while a Box Link has its target inside, or what a command or a link gives him: more ATK, more DEF, faster, no ailment.
## There is one place for each fighter, so the last that began is seen, and the end of any of them takes the sign away, also when another still works (BattleNotes_Order, Effect_ShowOnGauge, LinkBox_ShowSign).

const BUILT := [0xa2, 0xf0]        # how it is built: Jack's side, the others
const STANDS := 0xa4               # its movement: it bobs over the head
const BLINKS := 0xa8               # the other one beside it, when the end is near
const FIRST_PART := 2              # part of picture 0
const CALLS := 3                   # picture: the "!"
const PICTURES := {26: 0, 27: 0, 31: 1, 88: 1, 57: 2, 61: 4}      # effect -> picture; all other effects have none
const SOON := 175.0                # rounds before the end at which it begins to blink

var shown := {}                    # fighter -> PortFlat.Thing
var _fight: PortFight              # whose fighters they are
var _flat: PortFlat                # where they are drawn
var _had := {}                     # fighter -> what he had in the round before: [what it is, its picture, does it blink] each
var _picture := {}                 # fighter -> [picture that is up, does it blink]


## For one fight.
func _init(fight: PortFight, flat: PortFlat) -> void:
	_fight = fight
	_flat = flat


## One round. closed: the fight is decided, all of them go.
func step(closed: bool) -> void:
	if not _flat.there():
		return
	var calling := [] if closed else _fight.signs.calling()
	for f in _fight.fighters:
		var a := f.actor as PortFighter
		var now := [] if closed else _given(a)
		if a in calling:
			now.append(["box", CALLS, false])
		_compare(a, _had.get(a, []), now)
		_had[a] = now
		if a in shown and _picture[a][1]:                # the picture blinks with the ground it stands on (BattleNote_Update)
			shown[a].part(FIRST_PART + _picture[a][0]).bits = shown[a].part(1).bits


## All signs go at once; one that begins afterwards is seen again (BattleNotes_GoOut).
func clear() -> void:
	for a: PortFighter in shown.keys():
		_take_away(a)


## What commands and links give him now that has a picture.
func _given(a: PortFighter) -> Array:
	var out := []
	for e: Array in a.effects._for_a_time:
		if e.size() > 5 and e[5] == PortEffects.COMMAND and PICTURES.has(e[0]):
			out.append([e, PICTURES[e[0]], e[2] <= SOON])
	var l := a.link
	if l and l.raised.has(a) and not (a == l.leader() and l.number in PortLinks.NOT_THE_LEADER):
		for g: Array in PortLinks.GIVES.get(l.number, []):
			if PICTURES.has(g[0]):
				out.append([l.raised[a], PICTURES[g[0]], false])
	return out


## Tells the sign what has ended, begun or will end soon since the round before.
func _compare(a: PortFighter, before: Array, now: Array) -> void:
	for b: Array in before:
		if not now.any(func(n: Array) -> bool: return _same(n, b)):
			_take_away(a)
	for n: Array in now:
		var old := before.filter(func(b: Array) -> bool: return _same(n, b))
		if not old:
			_put(a, n[1])
		if n[2] and not (old and old[0][2]):
			_blink(a, n[1])


## Is it still the same effect, not one of its kind that has begun anew?
func _same(a: Array, b: Array) -> bool:
	return a[1] == b[1] and is_same(a[0], b[0])


## Order 1: another picture, and no blinking.
func _put(a: PortFighter, picture: int) -> void:
	if not a in shown:
		if shown.size() >= 14:  # BattleNotes_Order has fourteen slots
			return
		shown[a] = _flat.make(BUILT[0] if a.side == 0 else BUILT[1])
		shown[a].begin(STANDS, 0, -1)
	var t: PortFlat.Thing = shown[a]
	t.stop(1)
	t.part(1).show()
	for i in range(FIRST_PART, t.pieces.size() + 1):
		t.part(i).show(i == FIRST_PART + picture)
	_picture[a] = [picture, false]


## Order 2: whatever is up blinks; without a sign one is made.
func _blink(a: PortFighter, picture: int) -> void:
	if not a in shown:
		_put(a, picture)
		if not a in shown:
			return
	shown[a].begin(BLINKS, 1, -1)
	_picture[a][1] = true


## Order 0.
func _take_away(a: PortFighter) -> void:
	if a in shown:
		_flat.things.erase(shown[a])
		shown.erase(a)
		_picture.erase(a)
		_flat.queue_redraw()
