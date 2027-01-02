extends SceneTree
## Shakes a holder off with the real keys, in a real field: grab_keys_check.gd -- [FOLDER [way]]. The ways: "stick" A and D by turns, "buttons" space and E by turns, "turbo" keys at
## twice the pace of the game, "link" the leader of a link. Each has to be free after some seconds, and only by that. With FOLDER a picture every 6 rounds goes there.

const WHO := 1037                  # one that takes hold
const ROOM := "1ea"
const PULL := 5                    # rounds between two presses, 12 a second: somebody in a hurry
const LONGEST := 420               # rounds until he has to be free

var _wrong := 0  # ways that failed
var _count := 0  # pictures


## Begins; the rest is _go().
func _initialize() -> void:
	_go()


## All ways one after the other.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	for way: String in ([args[1]] if args.size() > 1 else ["stick", "buttons", "turbo", "link"]):
		await _one(way, args[0] if args else "")
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## A key goes down or up, as the keyboard sends it.
func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


## A field with a fight in it: Jack and two others against one that takes hold. null = none came about.
func _field() -> PortField:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	var field := PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new("", true), ROOM, 1)
	field.state.clock = int(12.0 * 216000)
	field.hand_out()
	for who in [2, 3]:
		field.state.party.append([who, 0])
	field.people.days.back = field.people.room
	field.people.days.fight = {room = ROOM.hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	field.people.days.against(WHO, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 1500:
		await physics_frame
		if field.fight and i > 60:
			return field
	field.queue_free()
	return null


## One way to get free, from the fight's beginning.
func _one(way: String, folder: String) -> void:
	var field := await _field()
	if not field:
		_bad(way + ": no fight")
		return
	var fight := field.fight
	var jack := fight.led.actor as PortFighter
	var foe: PortFighter
	for o in fight.fighters:
		var a := o.actor as PortFighter
		for k: String in ["hp", "hp_most", "hp_limit"]:
			a.values.record[k] = 9999
		if o.side:
			foe = a
		elif a != jack:
			a.brain = null
	foe.brain = null
	if way == "link":
		for i in 600:
			jack.gauge = 100
			foe.at = jack.at + Vector3(0, 0, 900)
			if fight.links.begin(jack, 1, fight.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)):
				break
			await physics_frame
		for i in 300:
			await physics_frame
		if not jack.link:
			_bad("link: it did not begin")
	await _take_hold(foe, jack)
	if not foe.grab:
		_bad(way + ": he never takes hold")
	PortTurbo.turn(way == "turbo")
	for i in 90:
		await physics_frame
		await _picture(folder, way)
	var held := foe.grab != null
	var hp := int(jack.values.record["hp"])
	var keys: Array = [KEY_SPACE, KEY_E] if way == "buttons" else [KEY_A, KEY_D]
	var rounds := 0
	var presses := 0
	var swayed := 0.0
	while foe.grab and rounds < LONGEST:
		if rounds % (PULL * (3 if way == "turbo" else 1)) == 0:
			_key(keys[(presses + 1) % 2], false)
			_key(keys[presses % 2], true)
			presses += 1
		await physics_frame
		rounds += 1
		swayed = maxf(swayed, absf(fight.sway._side))
		await _picture(folder, way)
	for k: Key in keys:
		_key(k, false)
	print("%s: held before %s, free after %d rounds and %d presses, HP lost meanwhile %d, he swayed %.1f cm" % [way, held, rounds, presses, hp - int(jack.values.record["hp"]), swayed])
	if not held or foe.grab or presses < 8 or swayed:                 # the original shows nothing for a hold; only the frozen and bound jerk
		_bad(way)
	for i in 90:
		await physics_frame
		await _picture(folder, way)
	PortTurbo.turn(false)
	field.queue_free()
	await process_frame


## The foe strikes with the blow that takes hold until it does.
func _take_hold(foe: PortFighter, jack: PortFighter) -> void:
	var n := -1
	for k: String in foe.blows.attacks:
		for h: Dictionary in foe.blows.attacks[k]["hits"]:
			if h["effects"].any(func(e: Array) -> bool: return int(e[0]) & 0xfff == 83):
				n = int(k) - 25
	for t in 40:
		foe.at = jack.at + Vector3(sin(jack.heading), 0, cos(jack.heading)) * (foe.wide + jack.wide + 10 * (t % 8))
		foe.heading = jack.heading + PI
		foe.wish_heading = foe.heading
		foe.target = jack
		foe.striking = false
		foe.made = 0
		foe._strike(n, 0)
		for i in 200:
			await physics_frame
			if foe.grab or not foe.striking:
				break
		if foe.grab:
			return


## Every sixth round, when a folder is given.
func _picture(folder: String, way: String) -> void:
	_count += 1
	if folder and _count % 6 == 0:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/grab_%s_%04d.png" % [folder, way, _count])


## A line that counts as wrong.
func _bad(what: String) -> void:
	_wrong += 1
	print("   WRONG ", what)
