class_name PortFilmPane
extends Control
## Draws the picture of a film over the whole screen, as MoviePictures_BuildList lays it: in forty strips, on a wide picture narrower, higher and stretched towards the edges.
## The table of the films says 0.9 of the width, but the picture of a film has 640 points and the drawn screen only 576, so that is the whole width; its 448 lines stand on 416, so a little is lost above and below.

const WIDE := 0.9 * 640 / 576      # of the width of the picture
const HIGH := 448 / 416.0          # of its height
const WIDE_SHAPE := Vector2(0.89091, 1.1462)               # factors of both on a wide picture
const LOWER := 8 / 416.0           # so much further down there
const PIECE := 16 / 576.0           # a strip of the picture before it is stretched, of the width of the screen
const STRIPS := [1.36, 1.315, 1.27, 1.23, 1.2, 1.17, 1.14, 1.12, 1.1, 1.08, 1.06, 1.04, 1.03, 1.02, 1.01, 1.01, 1.0, 1.0, 1.0, 1.0]  # the twenty strips from the edge to the middle: what is over 1 comes to the width, as so much of an unstretched strip

const STOOD := 0.5                 # seconds: a picture longer than this, and the computer has slept or stood still
const LATE := 8                    # rounds of the usual speed that may be made up for in one picture while a film runs

var player: VideoStreamPlayer      # the film
var _begun := false                # a picture of it has been seen


## Fills its parent and stops no clicks.
static func of(film: VideoStreamPlayer) -> PortFilmPane:
	var p := PortFilmPane.new()
	p.player = film
	p.process_priority = -1                              # before the film itself goes on
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## Where the film lies on a screen of this size: all strips together.
static func place(room: Vector2) -> Rect2:
	var wide := room.x / room.y > 1.5
	var screen := room.y * (16 / 9.0 if wide else 4 / 3.0)
	var size := Vector2(screen * WIDE, room.y * HIGH)
	if wide:
		size = Vector2(screen * range(40).reduce(func(all: float, i: int) -> float: return all + strip(i), 0.0), size.y * WIDE_SHAPE.y)
	return Rect2((room - size) / 2 + Vector2(0, room.y * LOWER if wide else 0.0), size)


## Width of strip i of forty on a wide picture, of the width of the screen: narrower with the whole film, and then the stretch is added. All together are a little more
## than the screen, so nothing of the scene is seen beside the film.
static func strip(i: int) -> float:
	return PIECE * (0.9 * WIDE_SHAPE.x + STRIPS[mini(i, 39 - i)] - 1)


## Each picture anew. Behind a computer that has slept the film would run through all that time at once and be over, while the scene around it still waits: it rests in that picture.
func _process(delta: float) -> void:
	if is_instance_valid(player) and player.paused != (delta > STOOD):
		player.paused = delta > STOOD
	Engine.max_physics_steps_per_frame = LATE * maxi(Engine.physics_ticks_per_second / 60, 1)
	queue_redraw()


## Between two pictures Godot counts no more time than it makes rounds for, also for a film, whose sound goes on meanwhile: with fewer than 20 pictures a second the film fell behind its sound, and
## was still to be seen when that was long over. So it gets more rounds while a film runs; behind it as many as before.
func _exit_tree() -> void:
	Engine.max_physics_steps_per_frame = PortTurbo.most(maxi(Engine.physics_ticks_per_second / 60, 1))


## Is there something to be seen of it? Over, the film is at 0 again; its last picture stays until whoever shows it takes it away, else the scene behind it would flash up.
func shows() -> bool:
	_begun = _begun or is_instance_valid(player) and player.stream_position > 0
	return _begun


## Strip by strip.
func _draw() -> void:
	var from := player.get_video_texture() if is_instance_valid(player) else null
	if not from or not shows():
		return
	var all := place(size)
	var wide := size.x / size.y > 1.5
	var piece := Vector2(from.get_width() / 40.0, from.get_height())
	var x := all.position.x
	for i in 40:
		var w: float = size.y * 16 / 9 * strip(i) if wide else all.size.x / 40
		draw_texture_rect_region(from, Rect2(x, all.position.y, w, all.size.y), Rect2(piece.x * i, 0, piece.x, piece.y))
		x += w
