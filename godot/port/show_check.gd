extends SceneTree
## What is shown and heard of a fight that goes by itself:  -s port/show_check.gd -- ROOM:1020,1023 ROUNDS
## Counts numbers, sparks and noises, checks the bars against the HP, holds and lets go of the target, and looks for what stays behind.

## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## The leader strikes every 20 rounds and holds the target every 300.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	await process_frame
	var field := PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		OS.kill(OS.get_process_id())
	field.hand_out()
	for who in [2, 47]:
		field.state.party.append([who, 0])
	field.people.days.back = field.people.room
	field.people.days.fight = {room = args[0].get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var place := 160
	for who: String in args[0].get_slice(":", 1).split(","):
		field.people.days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
		place += 1
	field.people.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
		field._physics_process(1 / 60.0)
	if not field.fight:
		print("no fight")
		OS.kill(OS.get_process_id())
	print("holds: ", field.fight.fighters.map(func(f: PortFight.Fighter) -> String: return "%d: %d" % [f.id, f.arms._arms.size() if f.arms else 0]))
	var numbers := {}
	var sparks := {}
	var ordered := {}
	var wrong := 0
	var held := 0
	var changed := 0
	var most := 0
	var last: PortFighter
	var ms := 0.0
	var measured := 0
	var slowest := 0.0
	var hp := {}
	for i in int(args[1]):
		if not field.fight:
			print("over in round %d" % i)
			break
		var led := field.fight.led.actor as PortFighter
		field.hand = Vector2.ZERO
		field.fight.strike = i % 20 == 0
		field.fight.hold = i % 300 == 200
		var before := Time.get_ticks_usec()
		field._physics_process(1 / 60.0)
		if not field.fight:
			continue
		var show := field.fight_show                       # another one when it was lost
		show.show_between(0.5, field.camera)
		var took := (Time.get_ticks_usec() - before) / 1000.0
		ms += took
		measured += 1
		slowest = maxf(slowest, took)
		for n in show._numbers:
			numbers[n] = true
		for m in show._sparks:
			sparks["%s/%d %d" % [m.file, m._moves.now, m.get_instance_id()]] = true
		most = maxi(most, show._sparks.size())
		if led.holds:
			held += 1
			if last and led.target != last and last.shown and not last.defeated:
				changed += 1
		last = led.target if led.holds else null
		for b in show._bars if not field.showing else []:   # on the page of the result they rest
			wrong += int(b.hp != int(b.who.values.record["hp"]))
		await process_frame
	print("numbers %d, kinds of sparks %d, at once at most %d; bars wrong %d; rounds with a held target %d, let go of a living one %d" % [numbers.size(), sparks.size(), most, wrong, held, changed])
	print("noises played %s, not found %s; %.2f ms a round, the slowest %.1f" % [field.people.sound.played, field.people.sound.missed, ms / maxi(measured, 1), slowest])
	OS.kill(OS.get_process_id())
