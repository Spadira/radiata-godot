class_name PortClock
extends PortFlat
## The dial of twelve hours while L1 is held outside (FieldClock_Build, FieldClock_Step): the hand turns with the time of day, the picture changes at 6 and at 18 o'clock.

const BUILD := 0xa  # numbers in the pack "common": the dial
const COMES := 0xc  # its movements: slides in
const GOES := 0xe  # slides out
const DAY := 0x10  # changes to the picture for the day
const NIGHT := 0x12  # and for the night
const TURN := 720.0                # minutes for once round

var sound: PortSound  # makes its noise
var _dial: Thing  # null = not shown
var _night := false  # the night's picture is up
var _rest := 0.0  # rounds that have not been stepped yet


## Puts the clock over the field; null when its pieces were not exported.
static func over(parent: Node, data: String, mods: Mods, with: PortSound) -> PortClock:
	var c := PortClock.new()
	c.read(data, "common", mods)
	if not c._moves.has(str(BUILD)):
		c.free()
		return null
	c.sound = with
	parent.add_child(c)
	return c


## Every picture: on = L1 is held, clock: time of the game in rounds. The hand is turned to the time, coming and going run in steps of 1/60 s.
func show_it(on: bool, clock: int) -> void:
	var minutes := clock % PortState.DAY / (PortState.HOUR / 60)
	var night := clock % PortState.DAY <= 6 * PortState.HOUR or clock % PortState.DAY > 18 * PortState.HOUR
	if on and not _dial:
		_dial = Thing.new(self, BUILD)
		things.append(_dial)
		_dial.begin(COMES, 0, 0)
		_night = night
		_dial.part(5 if night else 6).colour(Color(1, 1, 1, 0))
		_noise()
	elif not on and _dial:
		leave(_dial, GOES)
		_dial = null
		_noise()
	if _dial:
		_dial.part(4).turn = TAU - fmod(minutes, TURN) * TAU / TURN
		if night != _night:
			_night = night
			_dial.begin(NIGHT if night else DAY)
	_rest = minf(_rest + get_process_delta_time() * 60, 6)
	while _rest >= 1:
		_rest -= 1
		step()
	if things:
		queue_redraw()


## The same noise for coming and going.
func _noise() -> void:
	if sound:
		sound.noise(0, 0xf, PortPage.LOUD, 0)
