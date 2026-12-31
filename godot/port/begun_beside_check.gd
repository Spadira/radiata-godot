extends SceneTree
## Things that begin while something else is under way: a fight ordered during a change of room or a night, a scene that begins in the room where he wakes, and whose script
## the scene beside a fight is: `--headless -s port/begun_beside_check.gd`

const ORDER := 0x0a                # the command that asks for a fight
const FIGHT := 2                   # its kind
const FOE := 1020                  # somebody to fight against
const SCENE := [502, 28]           # a scene that begins with a line of speech

## A game whose room begins a scene as soon as he wakes in it, as a script of the room would.
class Wakes extends PortField:
	## The room begins its scene as soon as he is up again.
	func _again(to: int) -> void:
		super(to)
		people.play_scene(SCENE[0], SCENE[1], false)

var wrong := 0                     # how many lines differ


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## All three parts.
func _run() -> void:
	_refused()
	_woken()
	await _beside()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One comparison; says it when the two differ.
func tell(what: String, is_: Variant, should: Variant) -> void:
	wrong += int(is_ != should)
	print("%s  %s%s" % ["ok   " if is_ == should else "WRONG", what, "" if is_ == should else ": %s, should be %s" % [is_, should]])


## Brings a new game into Jack's room and waits until he stands there.
func _open(f: PortField) -> PortField:
	root.add_child(f)
	f.set_physics_process(false)
	f.fights = true
	f.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", true), "a3", 1)
	f.hand_out()
	_rounds(f, 60)
	return f


## So many rounds of the game.
func _rounds(f: PortField, n: int) -> void:
	for i in n:
		f._physics_process(1 / 60.0)


## Notes a fight against FOE and asks for it, as the script of somebody one meets does. Gives [is it under way, flag 0, flag 63].
func _ask(f: PortField) -> Array:
	var days := f.people.days
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	days.against(FOE, 0, PackedInt64Array([0xa3, 20, 1]))
	f.state.flags[0] = 1
	f.state.flags[0x63] = 0
	f.people.command(ORDER, FIGHT, PackedInt64Array(), PortScripts.open([0, 0, 0], 2, 10, FOE))
	return [days.fighting, f.state.flags[0], f.state.flags[0x63]]


## Program_Begin: refused while the room changes, in the night, and when a fight is under way already. The script goes on; flag 0 tells it.
func _refused() -> void:
	var f := _open(PortField.new())
	f.people.leaving = true
	tell("a fight ordered while the room changes is refused", _ask(f), [false, 0, 0])
	f.people.leaving = false
	f._through("a2", 1)
	_rounds(f, 20)
	tell("while a door gets dark a script reads that the room changes", [f.people.dark > 0, f.people.dark < 1, f.people.scripts._side(3, 0x0d, null)], [true, true, 1])
	tell("and a fight ordered then is refused", _ask(f), [false, 0, 0])
	f.state.flags[0x63] = 1
	for i in 300:
		_rounds(f, 1)
		if f.room.id != "a3" and not f._busy:
			break
	_rounds(f, 60)
	tell("he comes into the other room without a fight, and nothing is under way any more", [f.room.id, f.fight == null, f.people.scripts._side(3, 0x0d, null)], ["a2", true, 0])
	f.people.days.night = 2
	tell("in the night too", _ask(f), [false, 0, 0])
	f.people.days.night = 0
	_rounds(f, 60)
	tell("no fight comes of it, and he may walk", [f.fight == null, f.state.flags[0], f.state.flags[0x63]], [true, 0, 0])
	tell("else it is accepted", _ask(f), [true, 1, 1])
	tell("a second one beside it is refused, the first stays", _ask(f), [true, 0, 0])
	f.people.days.fighting = false
	f.free()


## The scene of the room where he wakes takes the place of the picture of the night; it used to be ended by it.
func _woken() -> void:
	var f := _open(Wakes.new())
	f.people.days.wake(0x0700, 1)
	for i in 400:
		_rounds(f, 1)
		if f.people.scene == SCENE[0]:
			break
	_rounds(f, 30)
	tell("the scene goes on, and it is still its file", [f.people.scene, f.people.scripts.running(1, SCENE[1]) != null], [SCENE[0], true])
	_rounds(f, 60)
	tell("the night is over and the room is bright", [f.people.days.night, f.people.dark], [0, 0.0])
	f.free()


## The room's first script begins the scene of a fight, and that is nobody's: so is the scene.
func _beside() -> void:
	var f := _open(PortField.new())
	f.people.days.back = f.people.room
	_ask(f)
	for i in 200:
		await physics_frame
		if f.fight:
			break
		_rounds(f, 1)
	f._play_beside(PortFightScene.USUAL, PortFightScene.GAME_OVER)
	tell("the scene beside a fight is nobody's own", f.fight_scene.scripts.runs.map(func(r: PortScripts.Run) -> int: return r.who).slice(0, 1), [0])
