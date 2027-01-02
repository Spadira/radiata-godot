class_name PortPlaceSign
extends PortFlat
## The name of a place, at the upper right when one comes in: a brush stroke opens from the left, the letters follow, both stand two seconds and fade (window 5: PlaceName_ComeIn, TextWindow_MakeBar, _PlaceAll, _BeginIn, _Update, _BeginOut).

const EDGE := Vector2(300, -208)  # upper corner at the right, from the middle of the picture
const FURTHER := 107.0             # so much further out at most in a broad picture
const LETTERS := Vector2(0.7, 1.4)  # their scale
const WORDS := Vector2(-20, -6)    # from the edge
const TONE := 0x80216353  # their colour
const SHADE := 0.4  # how dark their shadow is
const BAR := Vector2(256, 30)  # size of the brush stroke
const ENDS := 60.0                 # a long name has a longer bar: this much besides the letters
const LEFT := 24.0                 # opacity of the two ends, of 128
const RIGHT := 120.0  # and of the other end
const OPENS := 12.0  # rounds until the bar is open
const COMES := 24.0  # rounds the letters take
const LATER := 8.0                 # the letters begin after the bar
const STAYS := 120.0  # rounds everything stands
const WAITS := 4.0  # rounds more before it fades
const GOES := 60.0  # rounds it takes to fade

var held := false                  # it stands still until it is let go
var _all: Thing  # holds both
var _bar: Piece  # the stroke
var _name: Piece  # the letters
var _age := 0.0  # rounds since it came
var _right := true  # at the right, else at the left


## Its pictures are in the pack "common"; without them it never shows.
static func over(layer: Node, data: String, mods: Mods) -> PortPlaceSign:
	var s := PortPlaceSign.new()
	s.visible = false                                    # until a script says a name: many rooms never do
	s.read(data, "common", mods)
	s.visible = false                                    # nothing is made of it before say()
	layer.add_child(s)
	return s


## Shows the name of a place at the right or left edge. "" = none. PlaceName_ComeIn.
func say(text: String, right := true) -> void:
	things.clear()
	held = false
	_right = right
	_age = 0
	# TextWindow_TextMade requires a terminator within 32 slots. Custom text may be longer.
	visible = there() and text != "" and (text.length() < 32 or not Mods.content.layers.is_empty() or not Mods.content.dialogues.is_empty())
	if not visible:
		return
	_all = make(-1)
	_all.side = FURTHER if right else -FURTHER
	_name = Piece.new()
	_name.text = text
	_name.size = Vector2(32, 32)
	_name.scale = LETTERS
	_name.shadow = Vector2(2, 2)
	_name.colour(Thing.tone(TONE))
	var long := wide(text, LETTERS.x)
	_name.at = EDGE + WORDS - Vector2(long, 0) if right else Vector2(-EDGE.x - WORDS.x, EDGE.y + WORDS.y)
	_bar = stroke(Vector2(EDGE.x if right else -EDGE.x, EDGE.y), long, right)
	_bar.order = 1
	_all.pieces.assign([_bar, _name])
	_show()


## One round: it comes, stays and goes by itself unless it is held.
func round_done() -> void:
	if not visible or held:
		return
	_age += 1
	if _age > LATER + COMES + STAYS + WAITS + GOES:
		visible = false
		return
	_show()


## 0 it is not there, 1 it comes, 2 it stands, 3 it goes.
func state() -> int:
	return 0 if not visible else 1 if _age < LATER + COMES else 2 if _age < LATER + COMES + STAYS else 3


## Fades from now on.
func go() -> void:
	_age = maxf(_age, LATER + COMES + STAYS)


## The brush stroke behind a name, for the names of places and of who speaks (speech.gd): 256 columns, or as long as the name and 60 more where that is longer
## (TextWindow_MakeBar, TextWindow_TextMade 002f58c0). edge: its upper corner at the edge of the picture; long: columns of the name; right: it hangs on the right edge.
## It stands from the start where it ends up (TextWindow_PlaceAll 002f5570), and shows nothing before open_stroke.
static func stroke(edge: Vector2, long: float, right: bool) -> Piece:
	var bar := Piece.new()
	bar.bits = 0
	bar.cut = Vector2(0, 0xc1)
	bar.kind = 0x24
	bar.palette = 1
	bar.size = Vector2(0, BAR.y)
	bar.scale.x = maxf(int(long) + ENDS, BAR.x) / BAR.x
	bar.at = edge - Vector2(BAR.x * bar.scale.x if right else 0.0, 0)
	return bar


## The stroke `age` rounds after it came: more and more of it is painted from its left end on, at both sides of the picture, while it gets solid; the end at the middle
## of the picture is thin in the end (TextWindow_Update 002f4a70). there: how much of it is left while it fades, 1 = all.
static func open_stroke(bar: Piece, age: float, there: float, right: bool) -> void:
	var open := clampf(age / OPENS, 0, 1)
	bar.size.x = int(BAR.x * open)
	var by := (RIGHT - LEFT) * open
	var first := Color(1, 1, 1, (LEFT if right else RIGHT) / 128 * open * there)
	var second := Color(1, 1, 1, (LEFT + by if right else RIGHT - by) / 128 * open * there)
	bar.colours.assign([first, second, first, second])


## Bar and letters as they are at this age.
func _show() -> void:
	var stood := LATER + COMES + STAYS + WAITS
	var gone := clampf((_age - stood) / GOES, 0, 1)
	open_stroke(_bar, _age, 1 - gone, _right)
	var letters := clampf((_age - LATER) / COMES, 0, 1) * (1 - gone)
	_name.colour(Color(Thing.tone(TONE), letters))
	queue_redraw()
