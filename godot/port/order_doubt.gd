class_name PortOrderDoubt
extends RefCounted
## The leader of a side complains when the fighter the player leads, who is not the leader himself, does not do what he was told: call c9 (hex), at most
## every 20 seconds. Order_Update, TargetOrder_Doubt, CureOrder_Doubt, BackupOrder_Doubt, BackAwayOrder_Doubt. orders.gd asks once a round.

const CALL := 201                  # what he says
const EVERY := 1200.0              # rounds from one complaint to the next, and from one look at the friend to the next
const PATIENCE := 300.0            # rounds before an order to attack or to back away is looked at
const LITTLE := 0.4                # of his HP: with less, or an ailment, a friend needs help
const HITS := 5                    # so many on the one he was to back up are too many
const NEAR := 300.0                # units: an enemy so near means he has not backed away
const FIRST_LOOK := 1800.0         # rounds before a friend is looked at for the first time


## What is kept for one order as long as he has it, also while a newer one is at work (the fields of an order without an end; Orders_Add fills them).
class Watch:
	var order: Array = []          # [number, about whom], the very entry of orders.gd
	var age := 0.0                 # rounds since it was given
	var left := 0.0                # rounds until he may complain again
	var look := FIRST_LOOK         # rounds until the friend is looked at again; only runs while he may complain
	var hits := 0                  # hits on the one to back up since counting began
	var count := -1                # hits he had taken at the last look, -1 = the next look only notes them
	var turn := 0                  # which enemy is looked at now; one in each picture
	var watches := false           # Attack Enemy: blows at others count from now on


var said := 0                      # how often he has complained, for checks
var _all: Array[Watch] = []        # one for each order he has
var over: Array = []               # the order whose friend has left the fight, found in this round: orders.gd takes it out
var _strays := false               # he has hit his own target while his order names somebody else


## The player's fighter `me` has hit this one, with a blow or a missile that did not miss and has a kind of damage. It only counts when that is his
## own target while the order at hand names another: who is struck in passing does not (Fighter_TakeHit).
func note_hit(me: PortFighter, whom: PortFighter, order: Array) -> void:
	if order and order[0] == PortOrders.ATTACK_ENEMY and order[1] != whom and me.target == whom:
		_strays = true


## One round. orders: those without an end he has now, the first is at work. All of them grow older, only the first is asked about.
func tick(me: PortFighter, orders: Array, all: Array) -> void:
	over = []
	_keep(orders)
	for w in _all:
		w.age += 1
	if not _all or not me.by_hand or me.leads:
		return
	var w := _all[0]
	if w.left > 0:
		w.left -= 1
		return
	if not _doubts(w, me, all):
		return
	for f: PortFighter in all:
		if f.side == me.side and f.leads and f.shown and not f.defeated:
			f.calls_out(CALL)
			said += 1
			break
	w.left = EVERY
	_count_anew(w)


## One watch for each of these orders, in their order; an order given again is a new one. What he has hit is forgotten with Attack Enemy (TargetOrder_End).
func _keep(orders: Array) -> void:
	var now: Array[Watch] = []
	for o: Array in orders:
		var known := _all.filter(func(w: Watch) -> bool: return is_same(w.order, o))
		var w: Watch = known[0] if known else Watch.new()
		w.order = o
		now.append(w)
	if not now or not _all or now[0] != _all[0]:
		_strays = false
	_all = now


## BackupOrder_CountAnew, TargetOrder_CountAnew: after a complaint what was noted is forgotten, and what happens in the silent time does not count.
func _count_anew(w: Watch) -> void:
	w.hits = 0
	w.count = -1
	w.watches = false


## Whether he does not do what the order of this watch says. The other orders have no such question. To cure or to back up somebody who has left the fight is doubted once, and the order is over.
func _doubts(w: Watch, me: PortFighter, all: Array) -> bool:
	var whom: PortFighter = w.order[1]
	match int(w.order[0]):
		PortOrders.ATTACK_ENEMY:
			if w.age < PATIENCE:
				return false
			if not w.watches:                            # the first look only forgets what was before
				w.watches = true
				_strays = false
			return _strays
		PortOrders.CURE_FRIEND:
			if not whom:
				over = w.order
				return true
			w.look -= 1
			if w.look > 0:
				return false
			w.look += EVERY
			return float(whom.values.record["hp"]) / whom.values.most_hp() <= LITTLE or whom.effects.ailment != 0
		PortOrders.BACKUP:
			if not whom:
				over = w.order
				return true
			var now := int(whom.taken["count"])
			if w.count >= 0:
				w.hits += now - w.count
			w.count = now
			return w.hits >= HITS
		PortOrders.BACK_AWAY:
			if w.age < PATIENCE:
				return false
			var foes := all.filter(func(f: PortFighter) -> bool: return f.side != me.side and f.shown and f.id < 2000)      # who has fallen counts until he has faded
			if not foes:
				return false
			if w.turn >= foes.size():
				w.turn = 0
			var foe := foes[w.turn] as PortFighter       # the nearest part of his body counts, not where he stands: who is big is near from further off
			var place: Vector3 = foe.blows.nearest(foe, PortBlows.IS_HIT, me.at)[0] if foe.blows else foe.at
			var near: bool = me.at.distance_to(place) <= NEAR
			w.turn += 1
			return near
	return false
