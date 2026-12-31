extends SceneTree
## Which noises and voices a fight orders:  godot --headless -s port/sound_fight.gd -- ROOM:1020,1023 ROUNDS [2,3 = who fights beside Jack] [idle = Jack only stands] [brains = where the scripts of the party stand]
## One line for each: how often in a second, set and number. To lay beside the orders of the original (docs/_sound.md).


## Begins the fight that is asked for and lets it run; everybody keeps his HP so that it lasts. Then a list of what sounded.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	await process_frame
	var field := PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	if args.size() > 2:
		for who: String in args[2].split(","):
			field.state.party.append([int(who), 0])
	field.people.days.back = field.people.room
	field.people.days.fight = {room = args[0].get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 29, surprise = false, order = []}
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
	var sound := field.people.sound
	sound.noting = true
	var rounds := 0
	var full := {}                                       # fighter -> his HP at the start
	var gone := {}                                       # fighter -> how far he has walked, and blows he has begun
	var before := 0
	var list := PackedStringArray()
	while rounds < int(args[1]) and field.fight and not field.showing:
		for f in field.fight.fighters:                      # it shall last
			full[f] = full.get(f, f.values.record["hp"])      # never more than at the start: with more than all of them a script knows no state for him
			f.values.record["hp"] = full[f]
		field.fight.strike = rounds % 40 == 0 and not args.has("idle")
		field._physics_process(1 / 60.0)
		rounds += 1
		for f in field.fight.fighters:
			var g: Array = gone.get_or_add(f, [0.0, 0, f.actor.at, 0])
			g[0] += g[2].distance_to(f.actor.at)
			g[2] = f.actor.at
			var n: int = f.actor.moves.now
			g[1] += int(n != g[3] and n % 1000 >= 30)
			g[3] = n
		if args.has("brains") and rounds % 60 == 1:         # where everybody's script stands
			var line := PackedStringArray()
			for f in field.fight.fighters:
				var b: PortBrain = f.actor.brain
				if b and not f.side:
					line.append("%d: %d.%d.%d timer %.0f order %s target %s movement %d hp %s" % [f.id, b.mode, b.state, b.step, b.timer[0], f.actor.orders.at_hand() if f.actor.orders else [], b.key(f.actor.target) if f.actor.target else "-", f.actor.moves.now, f.values.record["hp"]])
			print(rounds, " | ", " | ".join(line))
		for n: Array in sound.notes.slice(before):
			if n[0] != "r%x" % field.people.room and list.size() < 60:
				list.append("%d %s:%d%s" % [rounds, n[0], n[1], "" if not n[3] else " (%s)" % n[3]])
		before = sound.notes.size()
	var many := {}
	for n: Array in sound.notes:
		var k := "%s:%d loud %d %s" % [n[0], n[1], n[2], n[3]]
		many[k] = many.get(k, 0) + 1
	var keys := many.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return many[a] > many[b])
	for f: PortFight.Fighter in gone:
		print("%d#%d side %d model %d: walked %d, blows %d, last at %s, movement %d, brain %d, kind of plan %s, HP %d" % [f.id, f.copy, f.side, f.model, gone[f][0], gone[f][1], gone[f][2], gone[f][3], f.brain, f.actor.get("plan") != null, int(f.values.record["hp"])])
	print(rounds, " rounds; a second:")
	for k: String in keys:
		print("  %5.2f  %s" % [many[k] * 60.0 / rounds, k])
	print(" | ".join(list))
	print("echo row %d, at once at most %d, refused %d, no place %d, missed %s, music %d" % [sound.echo, sound.most, sound.refused, sound.crowded, sound.missed, sound.piece])
	OS.kill(OS.get_process_id())
