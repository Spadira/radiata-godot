extends SceneTree
## The sign over a head (head_notes.gd): which effect shows which, when it blinks, and that there is one place for all of them. Then what holds the time of a fight, and that the page of the result ends the remark:
##   -s port/head_notes_check.gd [-- FOLDER]      with FOLDER, and not headless, a picture of each sign

const NAMES := {26: "atk", 31: "def", 57: "faster", 61: "no_ailment"}      # effect -> name of its picture

var field: PortField               # the game
var wrong := 0                     # what failed
var _folder := ""                  # for pictures


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## Tells what came out.
func tell(what: String, got: Variant, want: Variant) -> void:
	var right: bool = str(got) == str(want)
	wrong += int(not right)
	print("%s  %s: %s%s" % ["right" if right else "WRONG", what, got, "" if right else ", should be %s" % [want]])


## Rounds of the whole game.
func rounds(n: int) -> void:
	for i in n:
		await physics_frame


## Number of the picture over his head, -1 = none; 100 more while it blinks.
func over(a: PortFighter) -> int:
	var h := field.fight_show.heads
	if not h.shown.has(a):
		return -1
	var t: PortFlat.Thing = h.shown[a]
	return h._picture[a][0] + (100 if t.runs.has(1) else 0)


## All of it.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	_folder = args[0] if args else ""
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new("", true), "12", 1)
	field.state.clock = 12 * 216000
	field.hand_out()
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x12, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	field.people.days.against(1022, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 900:
		await physics_frame
		if field.fight and i > 200:
			break
	for f in field.fight.fighters:
		(f.actor as PortFighter).brain = null
	await rounds(5)
	var jack := field.fight.led.actor as PortFighter
	jack.effects.cure()
	await _signs(jack)
	await _time()
	await _remark()
	print("head_notes_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Starts an effect on him, as a command does it.
func _order(a: PortFighter, effect: int, by: int, time: int, from := PortEffects.COMMAND) -> void:
	a.effects.start([from << 12 | effect, time << 16 | by, 0])


## Each effect, one behind the other, and two at once.
func _signs(jack: PortFighter) -> void:
	var want := {26: 0, 27: 0, 31: 1, 88: 1, 57: 2, 61: 4, 32: -1}
	for effect: int in want:
		_order(jack, effect, 10, 400)
		await rounds(2)
		var there := over(jack)
		if _folder and NAMES.has(effect):
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(_folder.path_join("head_%s.png" % NAMES[effect]))
		jack.effects.end_from(PortEffects.COMMAND)
		await rounds(2)
		tell("effect %d by a command: its picture, and after its end" % effect, [there, over(jack)], [want[effect], -1])
	_order(jack, 26, 10, 400, PortEffects.FROM_HIT)
	await rounds(2)
	tell("the same from a hit shows nothing", over(jack), -1)
	jack.effects.end()
	_order(jack, 26, 10, 200)
	await rounds(20)
	var early := over(jack)
	await rounds(15)
	var late := over(jack)
	var seen := {}
	for i in 12:
		await rounds(1)
		seen[field.fight_show.heads.shown[jack].part(2).bits & PortFlat.HIDDEN != 0] = true
	tell("200 rounds: 20 later, 35 later (it blinks), was it there and away", [early, late, seen.size()], [0, 100, 2])
	_order(jack, 31, 10, 400)
	await rounds(2)
	tell("another begins: that one is up and does not blink", over(jack), 1)
	jack.effects._drop(26)
	await rounds(2)
	tell("the first ends: the sign goes, though the second still works", over(jack), -1)
	jack.effects.end()
	await rounds(2)


## The page of the Analysis Ball and the sign of a link hold the time.
func _time() -> void:
	var fight := field.fight
	var was := fight.end.time
	await rounds(10)
	var free := fight.end.time - was
	was = fight.end.time
	fight.links.held = 40
	await rounds(20)
	var by_link := fight.end.time - was
	await rounds(30)
	was = fight.end.time
	fight.card = PortEnemyCard.new(fight, fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor)
	await rounds(20)
	var by_card := fight.end.time - was
	tell("time that goes by: in 10 rounds, in 20 with the sign of a link, in 20 with the page about an enemy", [free, by_link, by_card], [10.0, 0.0, 0.0])
	fight.card = null


## The winner's remark ends when the page comes, however early the button was pressed.
func _remark() -> void:
	field._talk = true                                   # it counts as won
	for i in 400:
		await physics_frame
		if field.showing and field.calls.heard >= 0:
			break
	var said := field.calls.heard >= 0
	while field.showing.stage == PortResultShow.CHEER:
		field._talk = true
		await physics_frame
	tell("the remark was heard, and is over with the page", [said, field.calls.heard >= 0], [true, false])
