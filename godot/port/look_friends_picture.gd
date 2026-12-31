class_name PortLookFriendsPicture
extends PortLook
## Three upright sheets beside one another fill the picture (FriendPicture_WaitLoad), under a dark sheet that comes and goes.

const SHEETS := [1000, 1001, 1002]  # from the left

var _behind: ColorRect             # hides the book, also beside the picture
var _dark := ColorRect.new()       # over everything


## The sheets, and the dark ones below and above them.
func _build() -> void:
	var t := put(0x2d6, -1)
	for i in 3:
		var p := t.part(1 + i)
		p.picture = _open(data.path_join("flat/friend_%d.png" % SHEETS[i]))
		p.show(p.picture != null)
	_curtains()


## The dark sheets below and above it.
func _curtains() -> void:
	_behind = black_behind()
	_dark.color = Color.BLACK
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_dark)
	_shade()


## Follows the page in every picture.
func _process(delta: float) -> void:
	super(delta)
	_shade()


## Which of the two is seen, the book or the picture, and how dark.
func _shade() -> void:
	var p := page as PortFriendsPicture
	var seen := p.stage in [1, 2, 3]
	_behind.visible = seen
	for t in things:
		if t != hand and t != bar:                       # there is nothing to choose here
			t.pieces_shown = seen
	_dark.color.a = p.dark
