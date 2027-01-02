class_name PortFilmAhead
## Has the computer take a film from the disc before it is played, by a thread of its own; what it reads is thrown away, but Windows keeps it in its memory for a while. A film is read as it
## runs, by the main thread, a whole second of it in one picture (VideoStreamPlaybackTheora::update: to the next page of sound). From a disc that is slow, or busy with other programs, that
## took 10 to 25 ms once a second, all through the opening of a new game.

const PIECE := 1 << 20             # bytes read in one go
const RESTS := 3                   # ms between two of them, for whoever else wants the disc
const KEEPS := 60000               # ms a film counts as read: after that somebody else may have needed the memory
const MOST := 3                    # so many wait at once

static var _turn := Mutex.new()    # for everything below: only who holds it may look at them
static var _wanted: Array[String] = []      # files still to be read; the first one is being read
static var _place := {}            # file -> how far it was read when one that plays at once went before it
static var _read_at := {}          # file -> when it was read whole, ms
static var _works := false         # the thread still takes files from the list
static var _leaving: Array[Thread] = []     # those before it that nobody has waited for yet
static var _thread: Thread = null  # the one that reads, or has read last


## Has this film read, unless that has just been done. One after the other. now: it begins to play, so it goes before those that only may come. The main thread never waits here for the disc.
static func order(file: String, now := false) -> void:
	if DisplayServer.get_name() == "headless" or PortStock.over:
		return
	_put(file, now)                                      # whether there is such a file the thread finds out: asking the disc takes long when it is busy


## Notes the file, and begins a thread if none is at work.
static func _put(file: String, now: bool) -> void:
	if file.is_empty():  # Empty is the reader's stop sentinel.
		return
	_turn.lock()
	if not (_read_at.has(file) and Time.get_ticks_msec() - _read_at[file] < KEEPS):
		if now:
			_wanted.erase(file)
			_wanted.push_front(file)
			if _wanted.size() > MOST:
				_place.erase(_wanted.pop_back())
		elif not _wanted.has(file) and _wanted.size() < MOST:
			_wanted.append(file)
	var begins := not _works and not _wanted.is_empty()
	_works = _works or begins
	_turn.unlock()
	if begins:
		if _thread:                                      # it has found the list empty and is on its way out; on a full computer that way can be long
			_leaving.append(_thread)
		for one: Thread in _leaving.duplicate():
			if not one.is_alive():
				one.wait_to_finish()
				_leaving.erase(one)
		_thread = Thread.new()
		_thread.start(_read)                             # not a low priority: it could be put aside while it holds _turn, and the main thread would wait with it


## This film is not needed any more: it is over, or was skipped. The disc belongs to what comes next.
static func drop(file: String) -> void:
	_turn.lock()
	_wanted.erase(file)
	_place.erase(file)
	_turn.unlock()


## Leaves off and waits for the thread, a piece at most. Also at the end of the program (PortStock.clear).
static func stop() -> void:
	_turn.lock()
	_wanted.clear()
	_place.clear()
	_turn.unlock()
	if _thread:
		_leaving.append(_thread)
		_thread = null
	for one in _leaving:
		one.wait_to_finish()
	_leaving.clear()


## The work of the thread: the first of the list, piece by piece, as long as it is the first.
static func _read() -> void:
	var file := ""
	var from: FileAccess = null
	var done: FileAccess = null                          # the one it has just left off
	while true:
		_turn.lock()
		if from and _wanted.has(file) and from.get_position() >= from.get_length():
			_wanted.erase(file)
			_place.erase(file)
			_read_at[file] = Time.get_ticks_msec()
		var first := _wanted[0] if _wanted else ""
		if first != file or not first:
			if from and _wanted.has(file):               # one that plays at once has gone before it
				_place[file] = from.get_position()
			file = first
			done = from
			from = null
		_works = file != ""
		var at: int = _place.get(file, 0)
		_turn.unlock()
		done = null                                      # closed here, not while the main thread may wait for _turn
		if not file:
			return
		if not from:
			from = FileAccess.open(file, FileAccess.READ)
			if not from:
				drop(file)
				continue
			from.seek(at)
		from.get_buffer(PIECE)
		OS.delay_msec(RESTS)
