class_name PortScreen
extends RefCounted
## How the picture lies in the window. A window broader than 4:3 shows more at both sides. One that is narrower than that, such as a screen of 5:4 or a tall window, gets the whole picture
## of 4:3 with black above and below: every page of the original needs its 640 columns.

const BROAD := Vector2i(1280, 720)      # points the pages are laid out in
const NARROW := Vector2i(1280, 960)     # the same for the picture of 4:3
const LEAST := Vector2i(640, 480)       # points of the smallest window: the picture of the original, below it letters cannot be read

static var _on := false            # it listens to the window


## Listens to the window from now on; once.
static func begin() -> void:
	if _on:
		return
	_on = true
	var root := (Engine.get_main_loop() as SceneTree).root
	root.size_changed.connect(_fit.bind(root))
	_fit(root)
	if (Engine.get_main_loop() as SceneTree).get_script() == null and DisplayServer.get_name() != "headless":      # played, not run by a check
		root.min_size = LEAST
		_onto_the_screen(root)


## On a small screen the window begins smaller, so that its lower edge and its title are not outside.
static func _onto_the_screen(root: Window) -> void:
	if root.mode != Window.MODE_WINDOWED:
		return
	var free := DisplayServer.screen_get_usable_rect(root.current_screen)
	var frame := root.get_size_with_decorations() - root.size
	var to := within(root.size, free.size - frame)
	if to != root.size:
		root.size = to
		root.position = free.position + (free.size - to - frame) / 2 + (root.position - root.get_position_with_decorations())


## The size of a window in the same shape that fits into this room.
static func within(size: Vector2i, room: Vector2i) -> Vector2i:
	var by := minf(1, minf(float(room.x) / size.x, float(room.y) / size.y))
	return size if by == 1 or by <= 0 else Vector2i(Vector2(size) * by)


## Chooses one of the two ways for the size the window has now.
static func _fit(root: Window) -> void:
	var narrow := root.size.x * 3 < root.size.y * 4
	var how := Window.CONTENT_SCALE_ASPECT_KEEP if narrow else Window.CONTENT_SCALE_ASPECT_EXPAND
	if root.content_scale_aspect == how:
		return
	root.content_scale_aspect = how
	root.content_scale_size = NARROW if narrow else BROAD
