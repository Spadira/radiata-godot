extends SceneTree
## Fights of the story that a volty attack of the enemy is meant to end, each from its scene to the end of that scene:  -s port/gauge_story_check.gd [-- SCENE:SCRIPT[:hand],..]
## The scene fills the enemy's gauge beforehand. Jack has many HP and only stands there, so without that gauge the fight goes on for much longer. hand: the lead goes to a companion first.
## Right is a fight that such an attack ends: Jack's side loses HP for the last time while it is on, and the enemy has some left.
## Said for each: whose gauge the fight began with how much, how and after how many rounds it ended, and whether the story went on.

const USUAL := "500:2,506:5,652:2,753:2,755:3,755:3:hand"
const ROOMS := {753: "129", 755: "de"}      # where the story has brought him by then; the others go there by themselves
const MOST := 60000                # rounds for one, a quarter of an hour

var data := ProjectSettings.globalize_path("res://").path_join("../data")  # folder of the converted data
var wrong := 0  # how many tests failed
var title := false                 # the title was asked for: game over


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## All that were asked for.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	for one: String in (args[0] if args else USUAL).split(","):
		var p := one.split(":")
		await _play(int(p[0]), int(p[1]), p.size() > 2)
	print("gauge_story_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## HP that a side of the fight has left.
func _left(men: Array, side: int) -> int:
	var sum := 0
	for f: PortFight.Fighter in men:
		if f.side == side:
			sum += maxi(int(f.values.record["hp"]), 0)
	return sum


## Plays one scene in a new game.
func _play(scene: int, script_: int, hand: bool) -> void:
	seed(scene)
	title = false
	var field := PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.fights = true
	field.set_physics_process(false)
	field.set_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.ended.connect(func() -> void: title = true)
	field.state.flags.fill(0)
	field.state.party = [[1, false], [2, false], [3, false]] if scene == 755 else [[1, false]]
	for who: Array in field.state.party:
		var r := PortRecords.of(field.state, data, who[0])
		r["hp_limit"] = 9999
		r["hp_most"] = 9999
		r["hp"] = 9999
		r["def"] = 400
	if scene in ROOMS:                                   # as in the story, not as the developers began it, which brings other companions
		field.state.set_flag(0x305, 1, 2)                # the nonhuman side
		field.enter(ROOMS[scene], 1)
	field.people.play_scene(scene, script_, not scene in ROOMS)
	var fights: Array = []                               # [who had how much at the beginning, rounds, result, the first attack of the enemy, was it what ended the fight]
	var began := -1                      # round in which the fight began, -1 = none is on
	var blast := ""
	var hp := 0                                          # of Jack's side, in the round before
	var i := 0
	var quiet := 0                                       # rounds nothing has gone on
	while i < MOST and not title and quiet < 300:
		i += 1
		quiet = 0 if field.fight or field.people.days.fighting or field.people.scripts.running(1, -1) else quiet + 1
		if field.fight and not field.showing:
			if began < 0:
				began = i
				blast = ""
				hp = 0
				fights.append([field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1).map(func(f: PortFight.Fighter) -> Array: return [f.id, (f.actor as PortFighter).volty.points]), 0, 0, "", false])
				print("    fighting: %s" % [field.fight.fighters.map(func(f: PortFight.Fighter) -> Array: return [f.side, f.id])])
				if hand:
					var to := field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == 2)
					if to:
						field.fight.played.hand(to[0])
					else:
						print("the companion is not in this fight")
						wrong += 1
			var b := field.fight.blast
			if b and b.by.side == 1 and not blast:
				blast = "%d on %d after %d rounds, %d leads" % [b.by.id, b.on.id, i - began, field.fight.led.id]
			fights[-1][1] = i - began
			fights[-1][3] = blast
			field.hand = Vector2.ZERO
			if field.people.message.up and i % 12 == 0:
				field._on = true
		else:
			if began >= 0:
				began = -1
			field.hand = Vector2.INF
			if i % 12 == 0:
				field._talk = true
				field._talk_way = randi() % 3 - 1
		var men: Array = field.fight.fighters.duplicate() if field.fight and not field.showing else []
		var on: PortBlast = field.fight.blast if men else null
		field._physics_process(1.0 / 60)
		if men:                                          # looked at afterwards, for the blow that ends the fight may take the fight away in the same round
			var now := _left(men, 0)
			if now < hp:
				fights[-1][4] = on != null and on.by.side == 1 and _left(men, 1) > 0
			hp = now
		if fights and not field.fight and not fights[-1][2]:
			fights[-1][2] = field.people.days.last_fight
		if field._busy or i % 60 == 0:                   # sounds that are over are cleared away only between frames
			await process_frame
	var ended := not title and i < MOST
	var by_blast: bool = fights.size() > 0 and fights[0][3] != "" and fights[0][4]
	wrong += int(not ended or not by_blast)
	print("%s  %d:%d%s: %s; %s" % ["right" if ended and by_blast else "WRONG", scene, script_, " led by a companion" if hand else "", ", ".join(fights.map(func(f: Array) -> String: return "[who, gauge] %s, over after %d rounds with %x, volty attack %s%s" % [f[0], f[1], f[2], f[3] if f[3] else "none", ", which did not end it" if f[3] and not f[4] else ""])), "GAME OVER" if title else "the scene ends after %d rounds" % i if ended else "it does not end"])
	field.free()
