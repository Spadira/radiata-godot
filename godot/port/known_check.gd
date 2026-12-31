extends SceneTree
## Whether a companion obeys a command he has not learned: known_check.gd -- RECORDING (as h2.json)
## Fighter_Order answers -2 when another gives a command whose bit is not in the fighter's word (battle/known.json).
## Tested with the party of the recording: Genius (8) does not know Be Bait, Ganz (2) does; a command a fighter
## gives himself is never refused for that; and what the leader has learned every companion knows.

var _wrong := 0  # how many tests failed


## Builds the recorded fight without figures, asks the orders of two companions and ends the program.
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
	var by := {}                                         # number -> fighter
	var foe: PortFighter
	for f in fight.fighters:
		if f.side == 0:
			by[f.id] = f.actor
		elif not foe:
			foe = f.actor
	var jack: PortFighter = by[1]
	var genius: PortFighter = by[8]
	var ganz: PortFighter = by[2]
	_say(not PortOrders.known.is_empty(), "battle/known.json is read (%d fighters)" % PortOrders.known.size())
	_say(genius.orders.knows == 0x7ffff3aa and ganz.orders.knows == 0x7ffffffe, "the words of Genius and Ganz: %x %x" % [genius.orders.knows, ganz.orders.knows])
	_say(genius.orders.take(PortOrders.BE_BAIT, jack, foe) == -2, "Genius does not know Be Bait")
	_say(genius.orders.at_hand().is_empty(), "and has no order from it")
	_say(ganz.orders.take(PortOrders.BE_BAIT, jack, foe) == 0, "Ganz takes it")
	_say(genius.orders.take(PortOrders.ATTACK_ENEMY, jack, foe) == 0, "Genius takes Attack Enemy")
	_say(genius.orders.take(PortOrders.BE_BAIT, genius, foe) == 0, "what he orders himself is not asked")
	genius.orders.done(-1)
	genius.orders.learned = func(n: int) -> bool: return n == PortOrders.BE_BAIT
	_say(genius.orders.take(PortOrders.BE_BAIT, jack, foe) == 0, "once the leader has learned Be Bait, Genius takes it")
	_say(genius.orders.take(PortOrders.PLAY_DEAD, jack, foe) == -2, "but not Play Dead, which the leader has not")
	print("known_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## One line for each test; a failed one is counted.
func _say(good: bool, what: String) -> void:
	if not good:
		_wrong += 1
	print("%s %s" % ["ok   " if good else "WRONG", what])
