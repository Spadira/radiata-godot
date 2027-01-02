class_name PortFightClock
extends Node3D
## The time left in a practice fight: window 15, a figure with a hand and two numbers that hangs before the camera (FightActor_Load 203f1640).
## Its one movement is as long as the longest time; where it stands says how much is left. battle/mark_2170.json of tools/export_fight_scenes.py.

const FIGURE := "2170"             # person 104e (hex)
const RUNS := 1                    # its movement
const WHOLE := 0x1734              # rounds: with so much left it stands at its beginning
const COMES := 15.0                # rounds until it is in its place
const BELOW := 100.0               # so far below it begins
const RIGHT := 254.5               # its figure lies so many points right of the middle (its part time_flame01)
const HALF := Vector2(320, 224)    # the picture of the original is twice that, in points, whatever its shape is
const NARROW := HALF.y / HALF.x * 4 / 3    # how wide a point is on a picture of 4:3, in heights of a point

var _mark: PortMark
var _view: SubViewport             # its own view while the result page is up, null = it hangs in the room
var _eye: Camera3D                 # of that view
var _age := 0.0                    # rounds since it came
var _stands_at := 0.0              # where in its movement it stands, rounds


## null = this fight has no limit, or the figure is not converted.
static func open(data: String, mods: Mods, fight: PortFight) -> PortFightClock:
	if not fight.end.has_limit():
		return null
	var mark := PortMark.open(data, mods, FIGURE)
	if not mark:
		return null
	var c := PortFightClock.new()
	c._mark = mark
	c.add_child(mark)
	mark.play(RUNS)
	c.step(fight.end.left())
	return c


## One round. left: rounds. Not called any more = it stands still, as when the fight is decided.
func step(left: int) -> void:
	_age += 1
	_rise()
	_stands_at = WHOLE - left  # FightActor_Load writes the raw time. Each track handles its own limits.
	_mark.stand_at(_stands_at)


## It is decided: number and hand stand still, but when it is still coming in it does come (order 8 stops only the movement of the figure). It stays until the fight is left.
func hold() -> void:
	_age += 1
	_rise()
	_mark.stand_at(_stands_at)


## The result page is up: what lies behind it is out of focus, the time left is not. So it gets a view of its own between the two.
func lift(page: PortResultPage) -> void:
	if _view:
		return
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_view)
	_eye = Camera3D.new()
	_view.add_child(_eye)
	_mark.reparent(_view, false)
	var pane := TextureRect.new()
	pane.texture = _view.get_texture()
	pane.set_anchors_preset(Control.PRESET_FULL_RECT)
	pane.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.put_under(pane)


## Its height in this round.
func _rise() -> void:
	_mark.at = Vector3(_mark.at.x, BELOW * maxf(1 - _age / COMES, 0), 0)


## Between two rounds: seen through the lens for flat things, close before the camera of the room.
## The original's flat view is always 640 points wide, so the clock keeps its share of the way to the edge on a wide picture. There the original also draws it a third too
## broad; here it stays as round as on 4:3.
func show_between(u: float, camera: Camera3D) -> void:
	var size := camera.get_viewport().get_visible_rect().size
	if _view:
		_view.size = Vector2i(camera.get_viewport().get_texture().get_size())
		_eye.fov = camera.fov
		_eye.keep_aspect = camera.keep_aspect
		camera = _eye
	_mark.large = Vector3(NARROW, 1, 1)
	_mark.at.x = RIGHT * (HALF.y * size.x / size.y / HALF.x - NARROW)
	_mark.show_between(u, camera.global_basis, PortMark.flat_room(camera))
