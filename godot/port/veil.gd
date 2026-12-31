class_name PortVeil
extends PortPage
## The dark in which one page of the big menu goes and the next one comes. The original draws nothing beside it that could be pressed: no button counts while the picture fades
## (PauseMenu_Frame 00411590, Settings_Update 00417a00, FriendsBook_Step 003f7190). So it lies over its page as a page of its own that hears everything and does nothing.

static var tried := false          # a check wants to see it; else everything happens at once where a script runs the program

var _from := 0.0                   # how dark it is at first
var _to := 1.0                     # and at the end
var _rounds := 1.0                 # rounds of 1/60 s in between
var _gone := 0.0                   # rounds since it began
var _then := Callable()            # called once at the end
var _sheet := ColorRect.new()      # the dark itself


## Whether pages fade at all: in the game that is played, and for the check of it.
static func wanted() -> bool:
	return tried or Engine.get_main_loop() != null and (Engine.get_main_loop() as Object).get_script() == null


## The page, with whatever lies over it, grows dark; then(): it is.
static func dark(page: PortPage, rounds: float, then: Callable) -> void:
	if wanted():
		_lay(page, 0, 1, rounds, then)
	else:
		then.call()


## A page, or the game itself, comes out of the dark. In the game buttons count at once (Program_ToMenu 002c3080, step 3).
static func bright(over_what: Node, rounds: float) -> void:
	if wanted() and is_instance_valid(over_what) and not over_what.is_queued_for_deletion():
		_lay(over_what, 1, 0, rounds, Callable())


## Lays the dark over the topmost page.
static func _lay(over_what: Node, from: float, to: float, rounds: float, then: Callable) -> void:
	var v := PortVeil.new()
	v._from = from
	v._to = to
	v._rounds = rounds
	v._then = then
	v.layer = 100
	v.process_mode = Node.PROCESS_MODE_ALWAYS            # the page below may stand still meanwhile
	var p := over_what as PortPage
	while p and p.above:
		p = p.above
	if p:
		p.above = v
		p.add_child(v)
	else:
		v.set_process_input(false)
		over_what.add_child(v)


## The sheet over the whole picture.
func _ready() -> void:
	_sheet.color = Color.BLACK
	_sheet.modulate.a = _from
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sheet)


## Nothing can be pressed here.
func act(_what: String) -> void:
	pass


## The first picture shows the beginning, the last one the end; then it takes itself away.
func _process(delta: float) -> void:
	if _gone >= _rounds:
		_ends()
		return
	_gone = minf(_gone + delta * 60, _rounds)
	_sheet.modulate.a = lerpf(_from, _to, _gone / _rounds)


## The page below hears buttons again, and what waited for the dark happens.
func _ends() -> void:
	var p := get_parent() as PortPage
	if p and p.above == self:
		p.above = null
	queue_free()
	if _then.is_valid():
		_then.call()
