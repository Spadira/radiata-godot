extends SceneTree
## Three small rules of fights:  -s port/gone_and_high_check.gd
## An order about a friend who has left the fight ends with one complaint; who walks by his script towards somebody higher or lower comes nearer more slowly over the ground; the smoke of
## a hit out of a Box Link goes a quarter by the size of who is hit. The smoke is only there with a window (--rendering-driver opengl3), without one that part is left out and says so.

const GOBLIN := 1020               # an enemy without a script here
const OCTOPUS := 1125              # somebody very large
const SILENT := 1200               # rounds between two complaints
const FIRST := 1800                # rounds before a friend is looked at
const SPEED := 1.0                 # the script asks for the usual walk
const SMOKE := [1.9, 0.2, -4.5, 0.5]      # size, its chance, growth, its chance: what movement 2 of figure 2010 says

var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var wrong := 0                     # how many tests failed


## Begins; the rest has to wait for the tree.
func _initialize() -> void:
	_go.call_deferred()


## All of them.
func _go() -> void:
	for order: int in [PortOrders.CURE_FRIEND, PortOrders.BACKUP]:
		_gone(order)
	_high()
	_smoke()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## [fight, the one the player leads, his friend who leads the side, the enemy]. Nobody thinks. show: with figures.
func _made(enemy := GOBLIN, show := false) -> Array:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var order := [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0]}, {who = 2, copy = 0, words = [PortFight.JACKS_PLACES + 1, 20, 0]}, {who = enemy, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}]
	var s := PortState.new()
	s.party = [[1, false], [2, false]]
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, [1, 2], 1, {}, show, s)
	var all := [f]
	for o in f.fighters:
		o.actor.brain = null
		all.append(o.actor)
	all[1].leads = false
	all[2].leads = true
	for i in 5:
		f.step()
	return all


## CureOrder_Doubt, BackupOrder_Doubt: the friend is gone, so there is one complaint, the order is over and the one before it is at hand again.
func _gone(command: int) -> void:
	var x := _made()
	var me: PortFighter = x[1]
	var friend: PortFighter = x[2]
	var orders := me.orders
	orders._give(PortOrders.BE_BAIT, null)
	orders._give(command, friend)
	for i in 10:
		orders.tick(x.slice(1))
	tell("order %d is at hand while the friend is there" % command, orders.at_hand()[0], command)
	orders.lasting[0][1] = null                          # what _forget_the_gone makes of it; the friend himself stays, so that somebody can complain
	for i in FIRST + 2 * SILENT + 10:
		orders.tick(x.slice(1))
	tell("order %d about somebody gone: complaints" % command, orders.doubt.said, 1)
	tell("order %d about somebody gone: at hand is" % command, orders.at_hand()[0] if orders.at_hand() else 0, PortOrders.BE_BAIT)
	x[0].free()


## Movement_Steer makes the way as long as the speed with its height, Fighter_WalkBy walks the flat part of it, at least 0.7.
func _high() -> void:
	var x := _made()
	var me: PortFighter = x[3]
	var whom: PortFighter = x[1]
	for one: Array in [[0.0, 1.0], [-75.0, 0.8], [75.0, 0.8], [-300.0, 0.7]]:      # height between them at 100 over the ground, the pace that has to come of it
		me.at = Vector3.ZERO
		whom.at = Vector3(0, one[0], 100)
		me.moves.time = 0
		me.walk_to(whom, SPEED)
		me._follow_script(false, [])
		me._follow_script(false, [])                     # a wish counts one round later
		tell("100 away and %d in height: pace" % int(one[0]), snappedf(me._pace / me.walk_pace(), 0.001), one[1])
	me.halt()
	x[0].free()


## Ailment_MakeFollower and AilmentFollower_Update: size and growth of the smoke times 1 + (his size - 1) / 4, once and not more in every round.
func _smoke() -> void:
	for enemy: int in [GOBLIN, OCTOPUS]:
		var x := _made(enemy, true)
		var f: PortFight = x[0]
		var foe: PortFighter = x[3]
		foe.signs_due.append("boxed")
		f.signs.step()
		var those := f.signs.all.filter(func(s: PortSigns.Sign) -> bool: return s.kind is String and s.kind == "boxed")
		var row: Dictionary = those[0].mark.source(PortSigns.SMOKE) if those and those[0].mark else {}
		if not row:
			print("left out  the smoke at %d: no window, so no particles" % enemy)
			x[0].free()
			continue
		var by: float = 1 + (f.signs.measure(foe)[0] - 1) / 4
		for i in 6:
			f.signs.step()
		tell("smoke at %d, larger %.3f times" % [enemy, by], (row["size"] + row["size_speed"]).map(func(v: float) -> float: return snappedf(v, 0.001)), SMOKE.map(func(v: float) -> float: return snappedf(v * by, 0.001)))
		x[0].free()
