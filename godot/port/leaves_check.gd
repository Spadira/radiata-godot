extends SceneTree
## What goes with somebody who is taken away, and what stays: his own message, and who hangs on him:  godot --headless -s port/leaves_check.gd

const REMOVE := 0x21
const WITH_ALL := 0x80             # bit of command 21: what hangs on him goes, too

var wrong := 0
var people: PortPeople
var run_ := PortScripts.Run.new()


## The tree has to stand first.
func _init() -> void:
	_run.call_deferred()


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## A room with people in it.
func _run() -> void:
	await process_frame
	PortField.silent = true
	var f := PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.set_process(false)
	f.state = PortState.new()
	f.state.clock = 12 * 216000
	f.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", true), "123", 1)
	for i in 40:
		f._physics_process(1 / 60.0)
	people = f.people
	run_.vars.resize(10)
	_hangs(true)
	_hangs(false)
	_words()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Somebody a script brings, standing at a place.
func _brings(who: int) -> PortPeople.One:
	people.command(0x20, 1, PackedInt64Array([who, 1, 255]), run_)
	return people.ones.get(who)


## One hangs on another, and a third on him; then the first is taken away (Cmd21_ActorRemove).
func _hangs(all: bool) -> void:
	var three := [2, 3, 8].map(_brings)
	if three.any(func(o: PortPeople.One) -> bool: return not o or not o.actor):
		tell("three people are there", false, true)
		return
	three[1].actor.hang(2, "")
	three[2].actor.hang(3, "")
	people.command(REMOVE, 1 | (WITH_ALL if all else 0), PackedInt64Array([2, 1]), run_)
	if all:
		tell("with all that hangs on him: who of the three is left", [2, 3, 8].filter(func(n: int) -> bool: return people.ones.has(n) and people.ones[n].actor != null), [])
	else:
		tell("alone: who is left", [2, 3, 8].filter(func(n: int) -> bool: return people.ones.has(n) and people.ones[n].actor != null), [3, 8])
		tell("the second hangs on nobody, the third still on the second", [three[1].actor.hung_on, three[2].actor.hung_on], [0, 3])


## His own message is closed when he goes; that of somebody else stays (Actor_Release).
func _words() -> void:
	for x: Array in [[1, "taken away"], [4, "only his scripts are ended"]]:
		_brings(2)
		_brings(3)
		var page := [[0], [{who = 2, text = "Well.", wait = -1, key = true}]]
		people.message.start(1, page, func(_n: int) -> String: return "", 2)
		people.message.set("of_person", 2)
		people.command(REMOVE, 1, PackedInt64Array([3, x[0]]), run_)
		var still := people.message.up
		people.command(REMOVE, 1, PackedInt64Array([2, x[0]]), run_)
		tell("%s: up after another one went, up after he did" % x[1], [still, people.message.up], [true, false])
