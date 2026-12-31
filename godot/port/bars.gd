class_name PortBars
extends Control
## The black bars above and below in scenes (window 25; BlackBars_Update): dark grey outside, black inside, with a soft edge. The heights were read from the picture of the original.

const HIGH := 224.0                # lines of that picture
const SHADES := [21, 20, 18, 17, 16, 15, 13, 11, 10, 9, 7, 6, 5, 4, 4, 4, 4]  # how grey each line of the bar is, 0 to 255, from the edge of the picture inwards
const SOLID := [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.9, 0.7, 0.42, 0.0]  # how much each of these lines covers

var out := 0.0                     # 0 away, 1 there
var _strip: ImageTexture  # those lines as a picture one point wide


## Paints the strip once; it is stretched over the width later.
func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var picture := Image.create(1, SHADES.size(), false, Image.FORMAT_RGBA8)
	for y in SHADES.size():
		picture.set_pixel(0, y, Color(SHADES[y] / 255.0, SHADES[y] / 255.0, SHADES[y] / 255.0, SOLID[y]))
	_strip = ImageTexture.create_from_image(picture)


## share: 0 = away, 1 = all the way in; the picture is only drawn again when it changes.
func show_at(share: float) -> void:
	if share != out:
		out = share
		queue_redraw()


## The upper bar, and the same one upside down below.
func _draw() -> void:
	if out <= 0:
		return
	var tall := size.y * SHADES.size() / HIGH
	var hidden := tall * (1 - out)
	draw_texture_rect(_strip, Rect2(0, -hidden, size.x, tall), false)
	draw_set_transform(Vector2(0, size.y), 0, Vector2(1, -1))
	draw_texture_rect(_strip, Rect2(0, -hidden, size.x, tall), false)
