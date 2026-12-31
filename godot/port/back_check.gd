extends SceneTree
## The room Jack comes back to after a fight: always the one the fight began in, whatever a script had noted before (command 1c; Fight_Enter 002c3700, step 2), even in a saved game;
## only what is ordered while the fight runs counts. Point 423 of docs/differences.md.
## Run: --headless -s port/back_check.gd

const HERE := "a3"                 # where the fight begins
const OLD := 0xa9                  # a room noted long before
const DURING := 0xa4               # one noted while the fight runs

var wrong := 0                     # faults


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## A new game without sound; then the rooms noted for the way back in all orders: before the fight, not at all, during it, and twice in a row.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://back_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortTitle.open(root, data, Mods.new(data.path_join("../mods"), false))._new_game()
	var f: PortField
	for c in root.get_children():
		if c is PortField:
			f = c
	f.people.show_figures = false
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.state.clock = 12 * PortState.HOUR
	await _case(f, "noted before", OLD, -1, HERE)
	await _case(f, "nothing noted", -1, -1, HERE)
	await _case(f, "noted during the fight", -1, DURING, "%x" % DURING)
	await _case(f, "the one after that", f.people.days.back, -1, HERE)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One fight, won at once, with `before` noted at its order and `during` while it runs (-1 = nothing).
func _case(f: PortField, name: String, before: int, during: int, should: String) -> void:
	f.enter(HERE, 1)
	for i in 600:                                        # a scene at the door comes first
		if i > 30 and not f.state.flags[0] and not f.people.message.up:
			break
		if i % 6 == 0:
			f.press_talk()
		await physics_frame
	var days := f.people.days
	days.back = before
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	for i in 300:
		if f.fight:
			break
		await physics_frame
	var began := f.fight != null
	if began and during >= 0:
		days.back = during
	for i in 3000:
		if began and not f.fight and not f.page and not f._busy and f.people.dark <= 0:
			break
		if i % 6 == 0:
			f.press_talk()
		await physics_frame
	var good := began and f.fight == null and f.room.id == should
	wrong += int(not good)
	print("%s  %s: began %s, back in %s, should be %s" % ["right" if good else "WRONG", name, began, f.room.id, should])
