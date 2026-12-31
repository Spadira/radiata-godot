class_name PortAway
extends Node
## Pauses the game by itself while the player is away: the window lies behind another one, the controller in use is gone, or the computer has slept. It is the pause of start, and start goes on.
## Where the game allows no pause (a film, a way through a door, a night, a page of the menus) it comes a second after it is allowed again, if the player is still away then.
## The setting "Auto pause" leaves it out. The original has nothing like it; as in the translated version (player_away.cpp).

const GRACE := 0.1                 # seconds one may be away for nothing: a window that changes to full screen loses the focus for a moment
const SLEPT := 10.0                # seconds: no picture takes that long unless the computer has slept
const REST := 1.0                  # seconds the picture is seen again before a pause that had to wait

static var tried := false          # a check wants it; else it only counts in a game that is played, for checks run without a window in front

var _field: PortField              # the game it pauses
var _for := 0.0                    # seconds the player has been away
var _hold := 0.0                   # seconds the game still goes on although a pause is allowed
var _done := false                 # it has paused for this time away


## of: the game that is to stand still.
static func over(of: PortField) -> PortAway:
	var a := PortAway.new()
	a._field = of
	return a


## Does anybody play, with the setting on?
static func counts() -> bool:
	return PortSettings.now.away and (tried or (Engine.get_main_loop() as SceneTree).get_script() == null)


## Whoever wakes the computer is not at once in the game: it counts as away until he touches something.
func _process(delta: float) -> void:
	if delta > SLEPT:
		PortPad.lost = true


## Asks once a round whether the player is away, and pauses as soon as that is allowed.
func _physics_process(delta: float) -> void:
	if not PortPad.is_away() or not counts():
		_for = 0
		_hold = 0
		_done = false
		return
	if _done:
		return
	_for += delta
	if _field.page or not _field.may_pause():
		_hold = REST
		return
	_hold -= delta
	if _for < GRACE or _hold > 0:
		return
	_done = true
	_field.pause()
	PortPad.lost = false                                 # told once; start of any other thing goes on
