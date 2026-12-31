class_name PortBlast
extends RefCounted
## A volty attack: everybody else stands still while the movement for it is made, its blows meet the target at the moments its script says, then the fight goes on.
## Fight_AskForBlast, Fight_CanBlast, Fight_BeginVolty and Fight_WaitVolty of the game; docs/fight-course.md of radiata-decomp.
## A game shows it as a film of its own (film.gd), whose scripts say when a blow comes. Without one, as in checks of the rules, movement and times are here.

const KIND := 4                    # sets of movements: 1 = the volty attack, the others belong to the victory
const PLACE := 3  # which of a fighter's sets of movements holds them, so that nothing else is pushed out
const MOVE := PLACE * PortMoves.SET + 1  # the number that movement gets there
const LONGEST := 1800.0  # rounds; whatever happens, it is over then

var by: PortFighter  # who strikes
var on: PortFighter  # his target
var time := 0.0  # rounds since it began
var film: PortFilm  # shows it, null = nobody does
var _orders: Array = []  # when each blow comes, from the script of the movement
var _length := 0.0  # rounds of the movement, 0 = there is none


## Does he have a volty attack at all with what he holds?
static func has(f: PortFighter) -> bool:
	return f.blows != null and f.blows.attacks.has(str(PortVolty.BLAST))


## Fight_CanBlast. What he is doing does not matter, only that he is not defeated.
static func possible(f: PortFighter) -> bool:
	return not f.defeated and f.hurt != PortFighter.ENDS and f.volty.now() >= PortVolty.FULL and f.effects.lets(PortEffects.LETS_ATTACK) and f.can_break_off() and not (f.link and f.link.taken_in) and f.target != null and f.target.shown and not f.target.defeated


## Makes it ready. set_of: number of the movement within kind 4, by the attack he has learned. Loads movement and blows; what the fighter is doing is left as it is.
static func open(folder: String, who: PortFighter, set_of: int) -> PortBlast:
	var b := PortBlast.new()
	b.by = who
	b.on = who.target
	var file := "%d_%d_%d" % [PortPeople.file_of(who.id), KIND, set_of]
	if who.moves.add(folder, PLACE, file) and who.moves.has(MOVE):
		b._length = who.moves.moves[MOVE].length
	var own := PortBlows.open(folder, file, {}, [], {})
	b._orders = own.orders.get(1, []).filter(func(o: Array) -> bool: return o[1] == PortBlows.BLOW and o[2] == 0 and o[3] != 255)
	if who.notes:
		who.notes.blast = true
	if b.on.notes:
		b.on.notes.was_blasted = true
	elif b.on.head:                                      # the story asks for the leader of the party, and enemies aim at that one; the notes are with whom the player leads
		for f: PortFighter in b.on.around:
			if f.notes:
				f.notes.was_blasted = true
	who.had_critical = false
	return b


## A film shows it, null = nobody does. In a film a double strikes, and he himself is hidden and held still: no script gives him an order, so that afterwards he goes on with what he was doing, be it a
## combo, a dodge or lying (Fight_BeginVolty, Fight_IsHeld). Without one he makes the movement himself and drops everything for it.
func show_by(f: PortFilm) -> void:
	film = f
	if not film:
		by.leave_all()
		if _length:
			by.moves.begin(MOVE)


## One round. true = it is over.
func step() -> bool:
	if film:
		return film.go_on()
	var was := time
	time += 1
	if _length:
		by.moves.speed = 1
		by.moves.step()
	for o: Array in _orders:
		if o[0] <= time and o[0] > was:
			strike(int(o[3]))
	if time < minf(_length, LONGEST):
		return false
	if not _orders:                                      # when it strikes is not known: at the end
		for h: Dictionary in by.blows.attacks[str(PortVolty.BLAST)].get("hits", []):
			strike(int(h["index"]))
	pay()
	by.moves.begin(PortActor.STAND)
	return true


## The attack has been shown: it costs the whole gauge, less what he saves (Fight_WaitVolty).
func pay() -> void:
	by.volty.add(-by.effects.price(PortVolty.FULL))


## Blow k meets the target, if the attack has one with that number. Returns what it took, 0 for a miss, -1 = there is no such blow. Whoever is beaten already is thrown again and
## loses nothing more, but the number is worked out all the same (Fighter_TakeHit).
func strike(k: int) -> int:
	var hit := by.blows.hit_of(str(PortVolty.BLAST), k)
	if not hit:
		return -1
	var attack: Dictionary = by.blows.attacks[str(PortVolty.BLAST)]
	var before := on.news.size()
	on.take(by, hit, attack, true)
	return maxi(int(on.news[before].damage), 0)
