class_name PortLaidMoves
extends RefCounted
## Movements that belong to a figure itself, when a SCRIPT lays one of them over what he does: command 23 with place 7, as for the cogs in 424:5. Nothing runs here before that; the one that runs by itself from the beginning is own.gd.
## Both lie in the one place the game has for a second movement: what a script lays over ends the other for good (Player_StartSecond).
## scripts/laid_moves.json of tools/export_laid_moves.py.

const FOR_EVER := -1               # so many times

static var _all := {}              # figure -> number -> {length, nodes}; as in the file
static var _open := {}             # "figure number" -> node -> [[what, axis, PortTrack], ..]

var _of: Dictionary                # the movements of this figure
var _file := ""
var _tracks := {}                  # of the one that runs: node -> [[what, axis, PortTrack], ..]; empty = none runs
var number := 0                    # of the one that was begun last
var _shown := 0.0                  # sample before the clock advances
var _last := false                 # final sample is visible for one tick
var _time := 0.0                   # in 1/60 s
var _from := 0.0                   # it begins here
var _until := 0.0                  # and ends or begins again here
var _speed := 1.0
var _times := FOR_EVER             # how often it still runs after this time
var _slides := {}                  # node -> {drift, stream or slide: Vector2 in whole pictures}
var _tones := {}                   # node -> {opacity, colour a, tint a: number; colour, tint: Vector3}, 1 = as it is


## The movements of this figure; none of them runs yet. null = it has none, as most.
static func open(data: String, file: String) -> PortLaidMoves:
	if not _all:
		var path := data.path_join("scripts/laid_moves.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {"": {}}
	if not _all.has(file):
		return null
	var o := PortLaidMoves.new()
	o._of = _all[file]
	o._file = file
	return o


## Does one of them run now? Then it lies where the endless one of own.gd was.
func runs() -> bool:
	return showing() and not _last


func showing() -> bool:
	return not _tracks.is_empty()


## Has the figure a movement of its own with this number?
func has(number: int) -> bool:
	return _of.has(str(number))


## Begins one of them. from, until: in 1/60 s, until 0 = to its end; times: how often again, -1 = without end.
func play(which: int, from := 0.0, until := 0.0, times := FOR_EVER, speed := 1.0) -> void:
	if not has(which):
		return
	number = which
	var one: Dictionary = _of[str(number)]
	var key := "%s %d" % [_file, number]
	if not _open.has(key):
		var nodes := {}
		for n: String in one["nodes"]:
			nodes[int(n)] = one["nodes"][n].map(func(t: Array) -> Array: return [t[0], int(t[1]), PortTrack.open(t.slice(2))])
		_open[key] = nodes
	_tracks = _open[key]
	var length := maxf(one["length"], 1.0)             # a single pose counts as 1 long
	_from = from
	_until = minf(until, length) if until > 0 else length
	_time = from
	_shown = from
	_last = false
	_times = times
	_speed = speed


## Where it is, in 1/60 s.
func time() -> float:
	return _shown


## Nothing of it runs any more; what it has changed stays as it is now.
func end() -> void:
	_tracks = {}


## One round of so many 1/60 s.
func step(count: float) -> void:
	if not _tracks or not count:
		return
	if _last:
		end()
		return
	_shown = _time
	if _time == _until and not _times:
		_last = true
		return
	_time += count * _speed
	if _time < _until:
		return
	if _times:
		_times = maxi(_times - 1, FOR_EVER)
		_time = PortMoves.repeat_time(_time, _from, _until)
	else:
		_time = _until


## Puts turns, places and sizes over those of the movement that runs underneath, and notes the colours for show.
func pose(moves: PortMoves) -> void:
	for n: int in _tracks:
		if n >= moves.place.size():
			continue
		var angles := Vector3.ZERO
		for t: Array in _tracks[n]:
			var axis: int = t[1]
			var track: PortTrack = t[2]
			match t[0]:
				"place":
					if axis < 0:
						moves.place[n] = track.place(_shown)
					else:
						moves.place[n][axis] = track.number(_shown)
				"size":
					if axis < 0:
						moves.size[n] = track.place(_shown)
					else:
						moves.size[n][axis] = track.number(_shown)
				"turn":
					if axis < 0:
						moves.turn[n] = track.turn(_shown)
					else:
						angles[axis] = track.number(_shown)
						if axis == 2:                        # the three come in this order, as in PortMotion
							moves.turn[n] = Quaternion(Vector3.DOWN, angles.y) * Quaternion(Vector3.FORWARD, angles.z) * Quaternion(Vector3.LEFT, angles.x)
				"drift", "stream", "slide":
					var by: Vector2 = _slides.get_or_add(n, {}).get(t[0], Vector2.ZERO)
					by[axis] = track.number(_shown)
					_slides[n][t[0]] = by
				"opacity", "colour a", "tint a":
					_tones.get_or_add(n, {})[t[0]] = track.number(_shown)
				"colour", "tint":
					var c: Vector3 = _tones.get_or_add(n, {}).get(t[0], Vector3.ONE)
					if axis < 0:
						c = track.place(_shown)
					else:
						c[axis] = track.number(_shown)
					_tones[n][t[0]] = c


## Onto the figure that is seen, after its other colours. parts: what comes and goes on him, or null; paint: colours a script gave him, or null; clear: how much of the whole figure is there, 0 to 1.
func show(figure: Person, parts: PortParts, paint: PortPaint, clear: float) -> void:
	for n: int in _slides:
		if figure._meshes.has(n):
			for which: String in _slides[n]:
				Room.slide(figure._meshes[n], _slides[n][which], which)
	for n: int in _tones:
		if not figure._meshes.has(n) or figure.casters.has(n):
			continue
		var own: Dictionary = _tones[n]
		var under := parts.tone(n) if parts else [1.0, Vector3.ONE, 1.0]
		var c: Vector3 = own.get("colour", under[1])
		var t: Vector3 = own.get("tint", Vector3.ONE)
		var all := Vector4(c.x, c.y, c.z, own.get("opacity", under[0]) * own.get("colour a", under[2]))
		all *= paint.tone(n) if paint else Vector4(1, 1, 1, clear)
		var tinted := all * Vector4(t.x, t.y, t.z, own.get("tint a", 1.0))
		var o: Node3D = figure._meshes[n]
		var some := Room.has_own(o)                      # the tint is only for some pieces of the mesh: glowing veins on a body
		Room.tint(o, Person.bytes(all if some else tinted), 0)
		if some:
			Room.tint_own(o, Person.bytes(tinted).decode_u32(0))
		o.set_meta("faded", all.w * 64 < 0.5)            # hidden by its colour only: Person.dye may bring it back
