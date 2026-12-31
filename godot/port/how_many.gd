class_name PortHowMany
extends PortPage
## How many? Left goes to the tens and right back to the ones, up and down change by that step. At the end it stops first; from exactly there a fresh press
## goes on at the other end.
## The answer is the number, 0 = left (HowMany_Button, HowMany_Enter).

var now := 1  # the number so far
var by := 1  # what up and down change it by: 1 or 10
var sure := Callable()             # makes the question that comes before the answer, 0 in it = yes; "no" there leads back to the number
var style := "menu"  # which of the two labels: "menu" or "screens" (the shop's)
var turned := ""                    # what was done last: "up", "down", "one" or "ten" (the step chosen); the label moves with it, then empties this
var beside := 0.0                  # height of the line it belongs to
var _most := 1  # the highest number
var _number: Label  # shows it
var _sum: Label  # what the caller says about it, such as the price
var _tell: Callable                # number -> what stands below it


## text: what is asked, most: highest number, tell(number) -> text below it, style: "menu" or "screens", beside: height of the line of the list it belongs to.
static func ask(text: String, most: int, tell := Callable(), style := "menu", beside := 0.0) -> PortHowMany:
	var p := PortHowMany.new()
	p.style = style
	p.beside = beside
	p.small = true
	p._most = maxi(most, 1)
	p._tell = tell
	p._number = words("", 34, GOLD)
	p._sum = words("", 20)
	for l: Label in [p._number, p._sum]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p._number.custom_minimum_size.x = 260
	p.ground(box(column([words(text, 22), p._number, p._sum, words("Left: tens   Right: ones   Up, down: more, less", 16, GREY)], 12), 0.97), 0.45)
	p._write()
	return p


## Up and down change the number, left and right choose the step.
func act(what: String) -> void:
	if above:
		above.act(what)
		return
	match what:
		"up", "down":
			var end := _most if what == "up" else 1
			if now == end and again:
				return
			noise(MOVE)
			turned = what
			now = _most + 1 - end if now == end else clampi(now + (by if what == "up" else -by), 1, _most)
			_write()
		"left", "right":
			var to := 10 if what == "left" else 1
			if to != by:
				noise(MOVE)
				turned = "one" if to == 1 else "ten"
				by = to
				_write()
		"yes":
			noise(CHOOSE)
			if sure.is_valid():
				over(sure.call(), func(answer: int) -> void:
					if answer == 0:
						close(now))
			else:
				close(now)
		"no":
			noise(BACK)
			close(0)


## The middle button of the mouse, which has no left and right, changes the step.
func _input(e: InputEvent) -> void:
	if not above and not _over and e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_MIDDLE:
		get_viewport().set_input_as_handled()
		act("left" if by == 1 else "right")
	else:
		super(e)


## Shows the number, and lets the shop below show its sum anew.
func _write() -> void:
	if picture:
		picture.touched = true
	var below := get_parent() as PortPage
	if below and below.picture:                          # the shop shows the sum
		below.picture.touched = true
	_number.text = "%d / %d" % [now, _most]
	_sum.text = _tell.call(now) if _tell.is_valid() else ""


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookMany.new()
