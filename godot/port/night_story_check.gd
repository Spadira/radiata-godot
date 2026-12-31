extends "res://port/honest_check.gd"
## Goes the story on after a night? -s port/night_story_check.gd [-- CASE ..]
## Scene 502.11 sets flag 11e1; the story director then begins 502.13, and 502.14 follows: after a night in bed, or from 12:00 on. Each case begins where 502.10 has ended, plays 502.11 and then has a night, or none, as
## a player has it. The bed says "he has slept" a second before it wakes anybody (800.5), and in that second the director stops it and begins the scene.
## bed, late: in his own bed, right away and at 9:00. kept, kept4: saved and loaded first, on day 3 and on day 4. midnight: he stays up, so nothing begins at night, but at noon. noon: no night at all.

const CASES := ["bed", "late", "kept", "kept4", "midnight", "noon"]
const WAITS := 0x11e1              # flag: 502.13 may begin
const CAME := 0x1185               # flag: 502.11 begins in room 110 (502.10 has set it)
const DIRECTOR := 265
const HIS_ROOM := 0x12e

var wrong := 0
var _cases := 0                    # and how many were tried
var _begun: Array[int] = []        # scripts of scene 502 that have begun, in their order


## The cases named, or all.
func _go() -> void:
	await process_frame
	time = 1 << 40
	var asked := OS.get_cmdline_user_args()
	for name: String in CASES:
		if asked.is_empty() or name in asked:
			await _case(name)
	print(preload("res://port/verdict.gd").line("night_story_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## One game: day 3, the scene, then the night of this case.
func _case(name: String) -> void:
	if is_instance_valid(field):
		field.free()
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(ProjectSettings.globalize_path("res://").path_join("../data"), Mods.new("", false), "a3", 1)
	field.people.message.sound = null
	field.new_game()
	field.hand_out()
	field.state.vars[BED] = HIS_ROOM
	field.state.clock = 3 * PortState.DAY + 6 * PortState.HOUR
	field.state.flags[CAME] = 1
	field.enter("110", 1)
	await _on(20000, func() -> bool: return field.state.flags[WAITS] and not field.people.scripts.running(1, -1) and not field.state.flags[0])
	field.state.clock = 3 * PortState.DAY + 6 * PortState.HOUR
	var day := 3
	_tell_it("%s: after 502.11 the director has his plan, and 502.13 may begin" % name, [field.people.ones[DIRECTOR].number, field.state.flags[WAITS]], [2, 1])
	_begun.clear()
	if name == "kept4":
		field.state.clock = (day + 1) * PortState.DAY - 600
		await _on(1200)
	if name in ["kept", "kept4"]:
		_load_real({real = PortSave.take(field), done = []})
	if name == "late":
		field.state.clock = day * PortState.DAY + 9 * PortState.HOUR
	if name == "midnight":
		field.state.clock = (day + 1) * PortState.DAY - 600
		await _on(1200)
		_tell_it("midnight: nothing begins at night", [_begun, field.state.flags[WAITS], field.state.clock / PortState.DAY - day], [[], 1, 1])
		field.state.clock = (day + 1) * PortState.DAY + 12 * PortState.HOUR - 600
	elif name == "noon":
		field.state.clock = day * PortState.DAY + 12 * PortState.HOUR - 600
	else:
		field.enter("%x" % HIS_ROOM, 1)
		await _on(120)
		legs.field = field
		legs.tick = _round
		await _sleep()
	await _on(20000, func() -> bool: return 14 in _begun)
	_tell_it("%s: 502.13 begins, and 502.14 after it" % name, [_begun.slice(0, 2), field.state.flags[WAITS]], [[13, 14], 0])


## Rounds, until something is so.
func _on(n: int, until := Callable()) -> void:
	for i in n:
		await _round()
		if until.is_valid() and until.call():
			return


## One round, with the button pressed through talk. true = a script of the story has begun.
func _round() -> bool:
	rounds += 1
	if rounds % 5 == 0 and field.people.scripts.running(1, -1):
		field._talk = true
		_choose()
	if rounds % 6 == 0 and field.people.plate and field.people.plate.up and not field.people.message.up:      # who has joined or left
		field._kick = true
	field._physics_process(1.0 / 60)
	if rounds % 60 == 0:
		await process_frame
	var r := field.people.scripts.running(1, -1)
	if r and field.people.scene == 502 and not r.number in _begun:
		_begun.append(r.number)
	return not _begun.is_empty()


## One line of the check.
func _tell_it(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	_cases += 1
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])
