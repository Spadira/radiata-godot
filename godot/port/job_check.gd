extends SceneTree
## The page of the guild's jobs: order, marks, sheet, both questions, and Thanos' own script around it.   -s port/job_check.gd -- [FOLDER for pictures]

const ROOM := "1f8"                # where it stands
const FLAGS := 0x1d4c              # two for each job

var wrong := 0                     # answers that are not as they should be
var field: PortField
var _to := ""                      # folder for pictures, "" = none


## The room, eighteen jobs in all states, and then one thing after the other.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_to = args[0] if args else ""
	_go()


## Prints one result.
func _is(what: String, here: Variant, there: Variant) -> void:
	if here != there:
		wrong += 1
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## A picture after so many rounds of the page.
func _shot(name: String, rounds := 40) -> void:
	for i in rounds:
		await process_frame
	if _to and DisplayServer.get_name() != "headless":
		root.get_texture().get_image().save_png(_to.path_join("job_%s.png" % name))


## State of job n.
func _state(n: int, how: int) -> void:
	field.state.set_flag(FLAGS + 2 * (n - 1), 1, how)


## Everything.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), ROOM, 203)
	field.set_physics_process(false)
	field.set_meta("pages", true)
	for n in range(1, 19):
		_state(n, 1)
	_state(1, 2)
	_state(4, 3)
	_state(7, 0)
	field.state.vars[PortJobPage.TAKEN] = 0
	_is("order", PortJobPage.known(field.state), [2, 3, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 1, 4])
	var got := []
	var p := PortJobPage.open(field)
	field._show_page(p, func(a: Variant) -> void: got.append(a))
	await _shot("list")
	for i in 9:
		p.act("down")
	await _shot("ninth", 20)
	p.act("down")
	await _shot("rolls", 4)
	await _shot("rolled", 20)
	p.act("up")
	for i in 9:
		p.act("up")
	p.act("up")
	await _shot("last", 20)
	_is("up from the first leads to the last", p.jobs[p.list.at], 4)
	p.act("yes")
	_is("a job that is over opens nothing", p.above == null, true)
	p.act("down")
	p.act("yes")
	_is("an open one asks", p.above != null and p.sheet == 2, true)
	await _shot("sheet")
	p.act("no")
	_is("circle: not taken", [p.above == null, p.sheet, got], [true, 0, []])
	p.act("no")
	await _shot("leave")
	p.act("down")
	p.act("yes")
	_is("Cancel? No: the list stays", [p.above == null, got], [true, []])
	p.act("yes")
	p.act("yes")
	_is("taken", [got, field.state.vars[PortJobPage.TAKEN]], [[1], 2])
	await process_frame
	got.clear()
	p = PortJobPage.open(field)
	field._show_page(p, func(a: Variant) -> void: got.append(a))
	p.act("yes")
	_is("the single sheet stays a second", got, [])
	p.act("no")
	await _shot("single", 90)
	p._left_of = -1.0
	p.act("yes")
	_is("then cross closes it", got, [0])
	await process_frame
	await _script()
	print("job_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## What a script at the counter does with window 1: begin (11), ask (5) until it answers. First the list, with a job taken; then the single sheet.
func _script() -> void:
	var s := field.state
	s.vars[PortJobPage.TAKEN] = 0
	_tell(11)
	_is("the list is opened, the window waits", [field.page is PortJobPage, _tell(5)], [true, 0])
	var p := field.page as PortJobPage
	if not p:
		return
	p.act("yes")
	p.act("yes")
	for i in 200:
		await process_frame
		if not field.page:
			break
	_is("taken: the window answers 1 and the job is noted", [field.page == null, _tell(5), s.vars[PortJobPage.TAKEN] > 0], [true, 1, true])
	_tell(11)
	p = field.page as PortJobPage
	_is("now only the sheet of that job", p != null and p.single == s.vars[PortJobPage.TAKEN], true)
	if p:
		p._left_of = -1.0
		p.act("yes")
		_is("read: while the sheet slides out the window keeps its answer", [field.page == null, _tell(5)], [true, 0])
		for i in 60:
			await process_frame
			if _tell(5) == -1:
				break
		_is("   then nothing is left of it (Window_Update 003175f0)", _tell(5), -1)


## An order to window 1; returns what variable 18 says then.
func _tell(order: int) -> int:
	field.people.command(0x1b, 0, PackedInt64Array([order << 16 | 1]), PortScripts.open([0, 0, 0], 3, 0, 1))
	return field.state.vars[18]
