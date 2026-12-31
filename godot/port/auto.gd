class_name PortAuto
## The autosave: after every change of room, and after a night, a fight or a scene, the game is saved by itself, into a place of its own beside the 36 (PortSave.AUTO). The original has nothing like it.
## It waits for the first round in which the menu could open, so it never holds the middle of a scene, a talk or a fight. What the game knows is copied between two rounds; writing it down is
## done by another thread, so that doors stay as quick as they are.

const AGAIN := 600                 # rounds until it is tried again after a failure: 10 seconds

static var on := false             # only in a game begun from the title: neither the checks nor a room opened by PLAY.cmd ROOM may write over what the player has
static var _writes := -1           # the task that writes at this moment, -1 = none
static var _wrong := ""            # what went wrong in it
static var _worked := false        # one has worked since the last round, whoever waited for it

var room := -1                     # the room of the last autosave, or the one a loaded game stands in: that needs none; -1 = the next free round writes
var _played := false                # a scene has gone by since
var _pause := 0                    # rounds left until then
var _told := false                 # the player knows of the failure; it is not said again until one has worked
var copied := 0                    # microseconds the last copy took, for the check


## After each round of walking.
func step(field: PortField) -> void:
	if _writes >= 0:
		if not WorkerThreadPool.is_task_completed(_writes):
			return                                         # one after the other
		finish()
	_told = _told and not _worked
	_worked = false
	if _wrong:                                           # also if somebody else has waited for it
		if not _told:
			field.tell("Autosave failed: " + _wrong)
		_told = true
		_wrong = ""
		room = -1                                          # as if he had just come in
		_pause = AGAIN
	_pause = maxi(_pause - 1, 0)
	if field.people.scripts.running(1, -1):              # nights and fights: field.gd `_between`
		_played = true
	elif _played:
		_played = false
		room = -1
	if _pause or not on or field.people.room == room or not field.may_open_menu():
		return
	room = field.people.room
	var began := Time.get_ticks_usec()
	var d := PortSave.take(field)
	copied = Time.get_ticks_usec() - began
	_writes = WorkerThreadPool.add_task(func() -> void: _wrong = PortSave.write(PortSave.AUTO, d))


## Waits until the file is whole. Whoever reads the autosave or leaves the game asks for it first.
static func finish() -> void:
	if _writes >= 0:
		PortStock.wait(_writes)
		_writes = -1
		_worked = _wrong == ""
