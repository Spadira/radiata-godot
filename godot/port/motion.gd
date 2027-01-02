class_name PortMotion
extends RefCounted
## What moves in a room: its own motion (wheels, grass, water), parts that a script plays (doors, things that get kicked), and what follows the hour (sky).
## Room_Update, Room_PlayPart, Room_PlayPartOne, Room_StartTrack of the game. Numbers stay the game's: 60 = a second, heights grow downwards.

const DAY_STEP := 43563.0          # of the clock for one step of what follows the hour; the day is 119 long
const MOST := 63                   # parts that move by order at the same time

## One moving part of a room: where the file puts it and what its tracks and the scripts have made of it.
class Part:
	var up := -1                   # the node it hangs on
	var fixed := Transform3D.IDENTITY      # where that one is, if it stands still
	var turn := Quaternion.IDENTITY  # under its parent, as the file has it
	var place := Vector3.ZERO  # centimetres, y downwards
	var size := Vector3.ONE  # scale
	var by_order := false  # only moves when a script says so
	var tracks: Array = []         # [what, axis, PortTrack]
	var colour := Vector4.ONE  # red, green, blue and how solid; 1 = as it is
	var shown := 1.0               # below one half it is not to be seen, else it is, whole (Model_SetOpacity 001ce870, MeshBase_Update 00219100)
	var tint := Vector4.ONE  # a second one the file may have; multiplied
	var drift := Vector2.ZERO  # how fast its picture slides
	var stream := Vector2.ZERO
	var slide := Vector2.ZERO  # how far it has slid
	var shifted := 0  # Which offsets were nonzero at the previous paint.
	var spin := 0.0                # degrees a round
	var spun := 0.0  # degrees so far
	var angles := Vector3.ZERO  # when the file turns it axis by axis
	var world := Transform3D.IDENTITY  # where it is in the room
	var was := Transform3D.IDENTITY  # and where it was in the round before
	var fresh := false             # its place has changed in this round
	var seen := Transform3D.IDENTITY       # where the last picture had it
	var painted := false           # its colour has
	var rate := NAN                # of a source of particles: how many a second, if that changes
	var lamp := NAN                # of a lamp: how strong it is now, if that changes
	var lamp_colour := Vector3.INF      # and its colour, if a movement gives it one (kinds 51 to 53 of Motion_SetValues)

## A script lets a part play a stretch of its movement, once or again and again.
class Order:
	var node := 0  # which part
	var begin := 0.0  # first moment of the stretch it plays
	var end := 0.0  # and the last
	var time := 0.0  # where it is in it
	var speed := 1.0  # rounds of the movement in one round
	var rounds := 0                # that are left, 0xffff = for ever
	var driver := 0                # an actor whose movement gives the speed

var parts := {}                    # node -> Part, those above first
var orders := {}                   # node -> Order
var time := 0.0  # of the room's own motion
var speed := 1.0                   # of the room's own motion
var shift := 0.0                   # of the hour (command 4c)
var length := 0.0  # rounds the motion is long: orders end there; the clock of the room's own motion runs on past it
var driver_speed := Callable()     # actor -> speed of his movement
var free := {}                     # name -> tracks that belong to no part: AmbientColor, FogColor, FogNear, FogFar
var pictures: PortPictures         # pictures that slide or are films, null = the room has none; the field sets it
var values: PortRoomValues         # particles, wind and pictures that go over, null = the room has none; the field sets it
var _names := []                   # of all nodes
var _below := {}                   # node -> nodes that hang on it
var _always: Array[int] = []       # nodes of the room's own motion with more than one key
var _by_hour: Array[int] = []  # nodes that follow the hour, named WLD_
var _jumped := true  # the hour has leapt: everything is set anew, without a way between
var _tinted := {}                  # node -> the tint its mesh has before any movement; only these can be tinted
var _begun := false                # have those been painted?
var _shown := {}                   # node that does not move -> the same as Part.shown


## The motion of a room: folder = data/rooms/ID, info = its walk.json, clock = rounds since the first day. Empty if nothing in the room moves.
static func open(folder: String, info: Dictionary, clock: int) -> PortMotion:
	var m := PortMotion.new()
	m._names = info.get("tree", []).map(func(n: Array) -> String: return n[0])
	var hidden: Dictionary = PortKnown.json(folder.get_base_dir().get_base_dir().path_join("switched.json")).get(folder.get_file(), {})
	for n: String in hidden:                                 # tools/export_switched.py
		m._shown[int(n)] = float(hidden[n])
	var file := folder.path_join("motion.json")
	if not FileAccess.file_exists(file):
		return m
	m._tinted = PortOwn.of_room(folder)
	var from: Dictionary = PortKnown.take(file)
	m.length = from["length"]
	for n: String in from["free"]:
		m.free[n] = PortTrack.open(from["free"][n][0].slice(2))
	var nodes := {}                                          # by number: those above come first
	for n: Array in from["nodes"] + _named(folder):
		nodes[int(n[0])] = n
	var row := nodes.keys()
	row.sort()
	for k: int in row:
		var n: Array = nodes[k]
		var p := Part.new()
		var i := int(n[0])
		p.up = int(n[1])
		if n[2]:
			var f: Array = n[2]
			p.fixed = Transform3D(Vector3(f[0], f[4], f[8]), Vector3(f[1], f[5], f[9]), Vector3(f[2], f[6], f[10]), Vector3(f[3], f[7], f[11]))
		p.turn = Quaternion(n[3][0], n[3][1], n[3][2], n[3][3])
		p.place = Vector3(n[4][0], n[4][1], n[4][2])
		p.size = Vector3(n[5][0], n[5][1], n[5][2])
		if i == 0:                                           # the root has nothing of its own
			p.turn = Quaternion.IDENTITY
			p.place = Vector3.ZERO
			p.size = Vector3.ONE
		p.by_order = n[6] == 1
		if m._shown.has(i):
			p.shown = m._shown[i]
			p.painted = true
			m._shown.erase(i)
		if m._tinted.has(i):
			p.tint = m._tinted[i]
		var changes := false
		for t: Array in n[7]:
			if t[0].begins_with("tint") and not m._tinted.has(i) and PortOwn.knows_rooms():
				continue
			var track := PortTrack.open(t.slice(2))
			p.tracks.append([t[0], int(t[1]), track])
			changes = changes or track.times.size() > 1
		m.parts[i] = p
		m._below.get_or_add(p.up, []).append(i)
		var name_: String = m._names[i]
		if name_.begins_with("WLD_"):
			m._by_hour.append(i)
			for t: Array in p.tracks:
				if t[0] == "mark" and not p.tracks.any(func(x: Array) -> bool: return x[0] == "turn"):      # with a turn of its own that one wins
					p.spin = t[2].number(0)
		elif not p.by_order and p.tracks:
			m._set_values(p, 0)
			if changes:
				m._always.append(i)
		else:                                                # what waits for an order rests as it stands, but its tint is that of the first key from the beginning
			for x: Array in p.tracks:
				if x[0] == "tint a":
					p.tint.w = x[2].number(0)
					p.painted = true
				elif x[0] == "tint" and x[1] < 0:
					var c: Vector3 = x[2].place(0)
					p.tint = Vector4(c.x, c.y, c.z, p.tint.w)
					p.painted = true
	m.step(clock)
	for p: Part in m.parts.values():
		p.was = p.world
	return m


## What an older motion.json lacks: things with Japanese names, rates of particles (tools/export_motion_more.py).
static func _named(folder: String) -> Array:
	var file := folder.get_base_dir().get_base_dir().path_join("motion_more.json")
	return PortKnown.json(file).get(folder.get_file(), [])


## One round. unseen: a scene is skipped and no floor moves here. Then only what scripts have ordered goes on, for they wait for it; catch_up() does the rest when somebody asks.
func step(clock: int, unseen := false) -> void:
	var hour := clock % PortState.DAY / DAY_STEP + shift
	if unseen:
		_owed = [time, hour]
		time += speed
		_step_orders()
		_spin()
		return
	_owed = []
	for p: Part in parts.values():
		p.fresh = _jumped
	_step_own(time)
	time += speed
	_step_orders()
	_step_hours(hour)
	_spin()
	_step_places()
	_jumped = false


var _owed := []                    # time and hour of the last round of which only the orders were done


## All parts where they are after that round, without a way between.
func catch_up() -> void:
	if not _owed:
		return
	var last := _owed
	_owed = []
	for p: Part in parts.values():
		p.fresh = true
	_step_own(last[0])
	for i: int in orders:                                # an order comes after the room's own motion
		if parts.has(i):
			_set_values(parts[i], orders[i].time)
	_step_hours(last[1])
	_step_places()
	for p: Part in parts.values():
		p.was = p.world
	_jumped = false


## The room's own motion at this time.
func _step_own(t: float) -> void:
	for i in _always:
		_set_values(parts[i], t)
	if pictures:
		pictures.own(t)
	if values:
		values.own(t)


## A round of what scripts have ordered.
func _step_orders() -> void:
	for i: int in orders.keys():
		var o: Order = orders[i]
		o.time += driver_speed.call(o.driver) if o.driver and driver_speed else o.speed
		var over := false
		if o.time >= o.end:
			if o.rounds == 0:
				o.time = o.end
				over = true
			else:
				o.time = o.begin + fmod(o.time - o.end, maxf(o.end - o.begin, 0.001))
				if o.rounds != 0xffff:
					o.rounds -= 1
		if parts.has(i):
			_set_values(parts[i], o.time)
		if pictures:
			pictures.at(i, o.time)
		if values:
			values.at(i, o.time)
		if over:
			orders.erase(i)


## What goes by the hour.
func _step_hours(hour: float) -> void:
	for i in _by_hour:
		_set_values(parts[i], hour)
	if pictures:
		pictures.by_hour(hour)
	if values:
		values.by_hour(hour)


## What turns for ever.
func _spin() -> void:
	for i in _by_hour:
		var p: Part = parts[i]
		if p.spin:
			p.spun = fmod(p.spun + deg_to_rad(p.spin), TAU)
			p.fresh = true


## Where the parts are in the room now.
func _step_places() -> void:
	for i: int in parts:
		var p: Part = parts[i]
		p.was = p.world
		var above: Part = parts.get(p.up)
		if not (p.fresh or above and above.fresh):
			continue
		p.fresh = true                                       # so that those below follow
		if not p.turn.is_finite() or p.turn.length_squared() < 0.0001:
			p.turn = Quaternion.IDENTITY
		var q := p.turn.normalized().inverse()               # the file holds the turn the other way round
		if p.spin:
			q = Quaternion(Vector3.UP, p.spun) * q
		p.world = (above.world if above else p.fixed) * Transform3D(Basis(q).scaled_local(p.size), p.place)


## Puts the values of all tracks at time t (1/60 s) into the part. Its place in the room is worked out by step().
func _set_values(p: Part, t: float) -> void:
	for x: Array in p.tracks:
		var track: PortTrack = x[2]
		var axis: int = x[1]
		match x[0]:
			"place":
				if axis < 0:
					p.place = track.place(t)
				else:
					p.place[axis] = track.number(t)
				p.fresh = true
			"turn":
				if axis < 0:
					p.turn = track.turn(t)
				else:
					p.angles[axis] = track.number(t)
					if axis == 2:                                # the three come in this order
						p.turn = Quaternion(Vector3.DOWN, p.angles.y) * Quaternion(Vector3.FORWARD, p.angles.z) * Quaternion(Vector3.LEFT, p.angles.x)
				p.fresh = true
			"size":
				if axis < 0:
					p.size = track.place(t)
				else:
					p.size[axis] = track.number(t)
				p.fresh = true
			"rate":
				p.rate = track.number(t)
			"opacity":                                       # of the node, not of the colour: a switch
				p.painted = p.painted or (p.shown < 0.5) != (track.number(t) < 0.5)
				p.shown = track.number(t)
			"colour a", "tint a":
				var a := track.number(t)
				if x[0] == "tint a":
					p.tint.w = a
				else:
					p.colour.w = a
				p.painted = true
			"colour", "tint":
				var c := p.colour if x[0] == "colour" else p.tint
				if axis < 0:
					var v := track.place(t)
					c = Vector4(v.x, v.y, v.z, c.w)
				else:
					c[axis] = track.number(t)
				if x[0] == "colour":
					p.colour = c
				else:
					p.tint = c
				p.painted = true
			"drift": p.drift[axis] = track.number(t)
			"stream": p.stream[axis] = track.number(t)
			"lamp": p.lamp = track.number(t)
			"lamp colour": p.lamp_colour = track.place(t)
			"slide": p.slide[axis] = track.number(t)


# ---- orders of the scripts

## All parts whose name begins so. bits: 2 also those below, 4 with the same times, 8 again even if it moves, 16 the two numbers are marks.
func play(called: String, bits: int, begin: float, end: float, fast: float, rounds: int, driver := 0) -> void:
	for i in _names.size():
		if _names[i].begins_with(called) and called:
			_play_one(i, bits, begin, end, fast, rounds, driver)


## The marks of the node of this name, null = there are none.
func marks_of(called: String) -> PortTrack:
	var i := _names.find(called)
	if parts.has(i):
		for t: Array in parts[i].tracks:
			if t[0] == "mark":
				return t[2]
	return null


## An order for one part (Cmd45, room_motion); arguments as in play(). bits 16: begin and end are numbers of the part's marks, whose times count.
func _play_one(i: int, bits: int, begin: float, end: float, fast: float, rounds: int, driver: int) -> void:
	var from := begin
	var to := end
	var marks: PortTrack = null
	if parts.has(i):
		for t: Array in parts[i].tracks:
			if t[0] == "mark":
				marks = t[2]
	if bits & 16:
		if not marks:
			return
		from = 0
		to = length
		for k in marks.times.size():
			if marks.keys[k][0] == begin:
				from = marks.times[k]
			if marks.keys[k][0] == end:
				to = marks.times[k]
	elif end == 0:
		to = length
		if marks:
			for k in marks.times:
				if k > begin:
					to = k
					break
	if from <= to and (bits & 8 or not orders.has(i)) and (orders.has(i) or orders.size() < MOST):
		var o := Order.new()
		o.node = i
		o.begin = from
		o.end = to
		o.speed = fast
		o.driver = driver
		o.rounds = rounds
		o.time = from - (0.0 if driver else fast)            # the first round adds it
		orders[i] = o
	if bits & 2:
		if bits & 4:
			begin = from
			end = to
			bits &= ~16
		for c: int in _below.get(i, []):
			_play_one(c, bits, begin, end, fast, rounds, driver)


## bits: 1 it still runs to its end, 2 also those below. No name = the motion of the room itself.
func stop(called: String, bits: int) -> void:
	if not called:
		speed = 0
		return
	for i in _names.size():
		if _names[i].begins_with(called):
			_stop_one(i, bits)


## Ends the order of one part, see stop().
func _stop_one(i: int, bits: int) -> void:
	if orders.has(i):
		if bits & 1:
			orders[i].rounds = 0
		else:
			orders.erase(i)
	if bits & 2:
		for c: int in _below.get(i, []):
			_stop_one(c, bits)


## Another speed (1 = normal) for running orders of parts whose name begins so; no name = the room's own motion (Cmd4b, room_speed).
## bits: 2 = also for all parts that hang on it, at any depth (Room_SetPartSpeed): the sails of the windmills hang on the part that is named.
func hurry(called: String, bits: int, fast: float) -> void:
	if not called:
		speed = fast
		return
	for i in _names.size():
		if _names[i].begins_with(called):
			_hurry_one(i, bits, fast)


## The speed of the order of one part, see hurry(). Whoever gave it its speed until now does so no longer (Room_SetTrackSpeed 00278100).
func _hurry_one(i: int, bits: int, fast: float) -> void:
	if orders.has(i):
		orders[i].speed = fast
		orders[i].driver = 0
	if bits & 2:
		for c: int in _below.get(i, []):
			_hurry_one(c, bits, fast)


## Does an order still run for a part whose name begins so? below: or for one that hangs on it, at any depth.
func moving(called: String, below := false) -> bool:
	for i: int in orders:
		var n := i
		while n > 0:
			if _names[n].begins_with(called):
				return true
			if not below or not parts.has(n):
				break
			n = parts[n].up
	return _names and orders.has(0) and _names[0].begins_with(called)


# ---- pictures

## Between the last two rounds.
func show(room: Room, u: float) -> void:
	for i: int in parts:
		var p: Part = parts[i]
		if p.was == p.world and p.seen == p.world:
			continue
		p.seen = p.was.interpolate_with(p.world, u) if p.was != p.world and p.was.basis.determinant() and p.world.basis.determinant() else p.world
		room.put(i, p.seen)


## Colour and opacity of a part, 1 = as it is. The tint is the colour of a part of the mesh only, if the mesh has marked surfaces.
func colour(i: int) -> Vector4:
	var c: Vector4 = parts[i].colour if parts.has(i) else Vector4.ONE
	if (parts[i].shown if parts.has(i) else _shown.get(i, 1.0)) < 0.5:
		c.w = 0
	return c


## A script shows or hides a part: it writes the same number as the movement does, and the last one counts.
func show_node(i: int, opacity: float) -> void:
	if parts.has(i):
		parts[i].shown = opacity
	else:
		_shown[i] = opacity


## Colour and opacity of the marked surfaces of a part, 1 = as they are.
func tint(i: int) -> Vector4:
	return parts[i].tint if parts.has(i) else _tinted.get(i, Vector4.ONE)


## After a round: sliding pictures, and the parts whose colour has to be set anew.
func paint(room: Room) -> Array[int]:
	var out: Array[int] = []
	if not _begun:
		_begun = true
		out.assign(_tinted.keys())
		for i: int in _shown:
			if not i in out:
				out.append(i)
	for i: int in parts:
		var p: Part = parts[i]
		if p.painted:
			p.painted = false
			if not i in out:
				out.append(i)
		# Send the zero sample when a track wraps, leaving unanimated surfaces alone.
		var now := int(p.drift != Vector2.ZERO) | (int(p.stream != Vector2.ZERO) << 1) | (int(p.slide != Vector2.ZERO) << 2)
		var send := now | p.shifted
		p.shifted = now
		if send & 1:
			room.slides(i, p.drift, &"drift")
		if send & 2:
			room.slides(i, p.stream, &"stream")
		if send & 4:
			room.slides(i, p.slide)
	return out
