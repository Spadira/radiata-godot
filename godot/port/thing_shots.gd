extends SceneTree
## Pictures of things used in a fight, to lay beside the original's:  -s port/thing_shots.gd -- FOLDER THING[:self|friend|foe],.. ROUND,ROUND,..
## Jack with two friends against two creatures in room 142, who only stand there. Saves FOLDER/THING_ROUND.png; rounds count from the moment the thing is chosen.

var field: PortField  # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Starts the fight anew for each thing, uses it and takes the pictures.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	await process_frame
	PortPage.look(data, Mods.new("", false))
	var rounds := Array(args[2].split(",")).map(func(x: String) -> int: return int(x))
	for x in args[1].split(","):
		var n := int(x.get_slice(":", 0))
		var whom := x.get_slice(":", 1) if x.contains(":") else "self"
		field = PortField.new()
		field.fights = true
		field.state.clock = 12 * PortState.HOUR
		root.add_child(field)
		field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
		field.hand_out()
		field.state.party = [[2, 0], [47, 0]]
		var days := field.people.days
		days.back = field.people.room
		days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
		for i in 2:
			days.against(1155 if OS.get_environment("FOE") == "" else int(OS.get_environment("FOE")), i, PackedInt64Array([160 + i, 20, 1]))
		days.fighting = true
		while not field.fight:
			await process_frame
		var fight := field.fight
		for f in fight.fighters:
			(f.actor as PortFighter).brain = null
			f.values.record["hp"] = maxi(int(f.values.record["hp"]) / 2, 1)
		for i in 90:
			await physics_frame
		var jack := fight.led.actor as PortFighter
		jack.target = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor
		var on: PortFighter = jack if whom == "self" else jack.target if whom == "foe" else fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 0 and f != fight.led)[0].actor
		fight.thing = PortFightThing.open(fight, n, jack, on)
		for i in int(rounds.max()) + 1:
			await physics_frame
			if i in rounds:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(args[0].path_join("%d_%d.png" % [n, i]))
				if is_instance_valid(fight) and fight.card:
					print(fight.card.texts)
		field.queue_free()
		for i in 3:
			await process_frame
	print("done")
	OS.kill(OS.get_process_id())
