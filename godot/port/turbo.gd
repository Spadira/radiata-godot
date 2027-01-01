class_name PortTurbo
## The game runs faster while the player wants it: more rounds in a second, each of them as always. Music, voices and noises keep their speed (sound.gd asks here), only the game asks for them sooner.
## R3 or F6 turns it on and off; how fast is a line of the settings. What the computer cannot keep up with is left out by itself.

const ROUND := 1000000 / 60  # microseconds of a round

static var on := false  # it runs faster now
static var _heard := 0             # when the sound last went on


## On or off. The number of rounds in a second grows, each stays as it is.
static func turn(to: bool) -> void:
	on = to
	var fast: int = PortSettings.now.get("turbo", 3) if on else 1
	Engine.physics_ticks_per_second = 60 * fast
	Engine.max_physics_steps_per_frame = most(fast)
	_heard = Time.get_ticks_usec()


## So many rounds at most between two pictures. Without turbo what the project says. With it one more than the screen needs, so that a hitch is made up for: where the rounds of a big fight
## take longer than the picture lasts, more of them would only make the next picture later still, until there are fifteen in a second, and the game would be no faster for it.
static func most(fast: int) -> int:
	var usual: int = ProjectSettings.get_setting("physics/common/max_physics_steps_per_frame", 3)
	if fast == 1:
		return usual
	var pictures := DisplayServer.screen_get_refresh_rate()
	return maxi(usual, ceili(60 * fast / (pictures if pictures >= 24 and pictures < 60 else 60.0)) + 1)


## Has a 60th of a real second passed for the sound?
static func sound_waits() -> bool:
	if not on or PortSkip.now:
		return false
	var now := Time.get_ticks_usec()
	if now - _heard < ROUND:
		return true
	_heard = maxi(_heard + ROUND, now - 3 * ROUND)
	return false
