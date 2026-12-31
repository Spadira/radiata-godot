extends SceneTree
## Pictures of the movements of a mark, each at several moments, on a ground of one colour: godot -s port/mark_look.gd -- FILE OUT.png [MOVEMENT..]
## One row per movement; the moments are rounds 2, 5, 9 and 14 of it.

const MOMENTS := [2, 5, 9, 14]  # rounds of the movement
const SIDE := 240  # points of a picture

var _mark: PortMark  # what is looked at
var _eye := Camera3D.new()  # from the front, a little above
var _todo := []  # [movement, round] each
var _sheet: Image  # all pictures
var _wait := 0  # pictures until the next step
var _row := 0  # pictures done
var _out := ""  # file to write


## Puts figure and camera up and lists what is to be drawn.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	_out = args[1]
	var sky := WorldEnvironment.new()
	sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color(0.35, 0.45, 0.2)
	root.add_child(sky)
	_mark = PortMark.open(data, Mods.new("", true), args[0])
	root.add_child(_mark)
	root.add_child(_eye)
	_eye.look_at_from_position(Vector3(0, 2.2, 3.2), Vector3(0, 0.3, 0))
	_eye.current = true
	var moves: Array = _mark._parts.keys()
	if args.size() > 2:
		moves = []
		for i in range(2, args.size()):
			moves.append(int(args[i]))
	for m: int in moves:
		for t: int in MOMENTS:
			_todo.append([m, t])
	_sheet = Image.create(SIDE * MOMENTS.size(), SIDE * moves.size(), false, Image.FORMAT_RGB8)
	process_frame.connect(_next)


## Every picture: takes the one that is ready, then plays the next moment; at the end it saves the sheet and quits.
func _next() -> void:
	_wait -= 1
	if _wait > 0:
		return
	if _wait == 0:
		var shot := root.get_texture().get_image()
		shot = shot.get_region(Rect2i((shot.get_width() - shot.get_height()) / 2, 0, shot.get_height(), shot.get_height()))
		shot.resize(SIDE, SIDE)
		shot.convert(Image.FORMAT_RGB8)
		_sheet.blit_rect(shot, Rect2i(0, 0, SIDE, SIDE), Vector2i(_row % MOMENTS.size(), _row / MOMENTS.size()) * SIDE)
		_row += 1
	if _todo.is_empty():
		_sheet.save_png(_out)
		OS.kill(OS.get_process_id())
		return
	var one: Array = _todo.pop_front()
	_mark.at = Vector3.ZERO
	_mark.play(one[0])
	for i: int in one[1]:
		_mark.step()
	_mark.show_between(1.0, _eye.global_basis)
	_wait = 3
