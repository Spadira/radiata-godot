extends SceneTree
## Height along a route is asked of the body, not of the route (Mover_WalkRoute 00299620): whom the ground does not hold goes up and down with the way, whom it holds
## reaches a point that lies over or under it. Two ways made here, then the plans of the day in which it shows, and Gil's evening in room f0.
## Points 769 to 773 of docs/differences.md. Run: --headless -s port/route_height_check.gd

const FLYING := [137, 185, 191, 199, 201, 235]      # people who are not held by the ground on ways with heights
const GIL := 179
const ROUNDS := 1500                                 # how long each is followed, a sixtieth of a second each
const ENOUGH := 150                                  # rounds on ways with heights, then the next one's turn
const OFF := 50.0                                    # cm somebody may be beside his way: a point counts as reached from 32 away, then he turns in a bend

var wrong := 0
var f: PortField


## Begins once the tree stands.
func _init() -> void:
	_go.call_deferred()


## First the ways made here, without a room; then a field, for the plans of the day and for Gil. Ends by force, so that no thread that still reads ahead keeps the program alive.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://route_height_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_by_hand(data)
	f = PortField.new()
	root.add_child(f)
	f.start(data, Mods.new(data.path_join("../mods"), false), "a9", 1)
	f.set_physics_process(false)
	f.set_process(false)
	f.people.show_figures = false
	await _plans()
	await _gil()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line of the result; counts the wrong ones.
func _say(good: bool, text: String) -> void:
	wrong += int(not good)
	print("%s  %s" % ["right" if good else "WRONG", text])


## A figure without a room. held: does the ground hold him? file: whose movements he has.
func _walker(data: String, held: bool, file := "1096") -> PortActor:
	var a := PortActor.new()
	a.moves = PortMoves.open(data, file)
	a.shown = true
	a.ground = PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/10b/walk.json"))))
	a.ground_bits(int(held), false)                      # nothing under him counts, so the ways may lie anywhere
	a.at = Vector3(0, 10, 0)
	return a


## The three rules on ways of 1000 cm made here, and who cannot be held or put onto a second way.
func _by_hand(data: String) -> void:
	var a := _walker(data, false)
	a.go([[Vector3(0, 10, 0), 1.0, 32, 3, 0, 0.0], [Vector3(0, -290, 1000), 1.0, 32, 3, 0, 0.0]], true, 2)
	a.set_out(0, false)
	var most := 0.0
	for i in 2000:
		a.live()
		most = maxf(most, absf(a.at.y - lerpf(10, -290, clampf(a.at.z / 1000, 0, 1))))
		if not a.on_way():
			break
	_say(most < 5 and a.at.distance_to(Vector3(0, -290, 1000)) < 2.1, "not held, route without height: rises with the way, %.1f cm off at most, ends at %s" % [most, a.at])
	_walls(data)
	_routes(data)
	a = _walker(data, true)
	a.go([[Vector3(0, 10, 0), 1.0, 32, 3, 0, 0.0], [Vector3(0, -190, 500), 1.0, 32, 3, 0, 0.0], [Vector3(0, 10, 1000), 1.0, 32, 3, 0, 0.0]], false)
	a.set_out(0, false)
	var n := 0
	while a.on_way() and n < 2000:
		a.live()
		n += 1
	_say(n < 2000 and absf(a.at.y - 10) < 0.01, "held, a point 200 above him: he goes past under it, over after %d rounds at %s" % [n, a.at])
	a.hold(1)
	_say(not a.held, "who is not moved cannot be held")
	a.drift_to(Vector3(100, 10, 1000), 50)
	n = 0
	while a.on_way() and n < 300:
		a.live()
		n += 1
	_say(n == 51, "a glide of 50 rounds is over in the round after it has arrived: %d" % n)
	a.drift_to(Vector3(0, 10, 0), 50)
	n = 0
	while a.on_way() and n < 300:
		a.live()
		a.at = Vector3(100, 10, 1000)                    # somebody stands in his way
		n += 1
	_say(n == 170, "kept from its end it is given up 120 rounds later: %d" % n)
	a.drift_to(Vector3(0, 10, 0), 50)
	a.go([[Vector3(100, 10, 1000), 1.0, 32, 3, 0, 0.0], [Vector3(100, 10, 1500), 1.0, 32, 3, 0, 0.0]], true, 2)
	_say(not a._drift, "a new route ends a glide")
	a.set_out(0, false)
	a.drift_to(Vector3(0, 10, 0), 50)
	_say(not a._drift, "no glide begins on a route")
	a.go([], true)
	a.drift_to(a.at + Vector3(0, 0, 300), 50)
	var had := a.on_way()
	a.hold(2)
	_say(had and not a.on_way(), "an order to end ends a glide too")


## How far a place is from a way through these points.
func _off(way: Array, at: Vector3) -> float:
	var least := INF
	for i in range(1, way.size()):
		least = minf(least, at.distance_to(Geometry3D.get_closest_point_to_segment(at, way[i - 1], way[i])))
	return least


## Every route with heights in the plans of the six, one after the other, walked by a figure the ground does not hold: he keeps to it and does not jump at its end.
func _routes(data: String) -> void:
	for who: int in FLYING:
		var all := []
		_ways_in(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/people/%d.json" % who))), all)
		var most := 0.0
		var leap := 0.0
		var over := 0
		for way: Array in all:
			var a := _walker(data, false, str(1000 + who))
			a.go(way.map(func(p: Array) -> Array: return p.duplicate()), true, 2 | 8)      # by the speed of the points: some of them only get on by flying movements a bare figure lacks
			a.at = way[0][0]
			a.set_out(0, true)
			var points := way.map(func(p: Array) -> Vector3: return p[0])
			for i in 20000:
				var from := a.at
				a.live()
				most = maxf(most, _off(points, a.at))
				leap = maxf(leap, absf(a.at.y - from.y))
				if not a.on_way():
					break
			over += int(not a.on_way() and a.at.distance_to(way[-1][0]) < 2.1)
		_say(all.size() > 0 and over == all.size() and leap < 15, "person %d: %d of %d ways with heights walked to the end, %.0f off at most, never more than %.1f up or down in a round" % [who, over, all.size(), most, leap])


## The lower 16 bits as a number with a sign.
func _short(v: int) -> float:
	return (v & 0xffff) - (0x10000 if v & 0x8000 else 0)


## Collects the points of all commands 28 (hex) without the bit for places by number, whose heights differ by more than 20.
func _ways_in(v: Variant, out: Array) -> void:
	if v is Dictionary:
		for k: String in v:
			_ways_in(v[k], out)
	elif v is Array and v.size() > 3 and v[0] is float:
		var i := 3
		while i < v.size():
			var c := int(v[i])
			var n := c >> 8 & 255 if c & 255 < 0xf0 else 0
			if c & 255 == 0x28 and not c >> 16 & 1:
				var way := []
				for j in range(i + 1, i + n - 1, 3):
					var mark := int(v[j + 2])
					way.append([Vector3(_short(int(v[j])), _short(int(v[j]) >> 16), _short(int(v[j + 1]))),
							(mark & 0xffff) / 1000.0, mark >> 16 & 255, mark >> 24 & 63, mark >> 30 & 3, 0.0])
				var ys := way.map(func(p: Array) -> float: return p[0].y)
				if way.size() > 1 and ys.max() - ys.min() > 20:
					out.append(way)
			i += 1 + n


## Room 10b, the way of person 199 at noon, which leads over closed ground: walls hold him although the ground does not, and his height stays his own.
func _walls(data: String) -> void:
	var a := _walker(data, false)
	a.ground_bits(0, true)
	var way := [Vector3(907, -100, 1812), Vector3(913, -100, 1986), Vector3(938, -100, 2170), Vector3(970, -100, 2270), Vector3(1021, -100, 2368), Vector3(1129, -100, 2415)]
	for on: bool in [true, false]:
		a.walls = on
		var shut := 0
		a.at = way[0]
		for k in range(1, way.size()):
			for i in 200:
				var from := a.at
				var left := Vector2(way[k].x - from.x, way[k].z - from.z)
				if left.length() < 2:
					break
				var by := left.normalized() * 2
				a.at = from + Vector3(by.x, 0, by.y)
				a.hold_by_walls(from, func(_there: Vector3) -> bool: return true)
				a.ground.under(a.at)
				shut += int(a.ground.word & 0x80 != 0)
		_say((shut == 0) == on and a.at.y == -100, "not held by the ground, walls %s: %d rounds over closed ground, height %.0f" % ["on" if on else "off", shut, a.at.y])


## All people anew as the clock stands, Jack in this room.
func _at(id: String, clock: int) -> void:
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.state.clock = clock
	f.people.begin_day()
	f.enter(id, 1)


## Each of the six on a way of his plan that has heights: in every round he is on the line between the two points.
func _plans() -> void:
	for who: int in FLYING:
		var seen := 0
		var most := 0.0
		var span := 0.0
		var where := ""
		for hour in range(5, 24):
			f.state.clock = hour * PortState.HOUR
			f.people.scripts.runs.clear()
			f.people.scene_over()
			f.people.begin_day()
			var one: PortPeople.One = f.people.ones.get(who)
			if not one or one.room < 0:
				continue
			var id := "%x" % one.room
			if not FileAccess.file_exists(f.data.path_join("rooms/%s/room.gltf" % id)):
				continue
			_at(id, hour * PortState.HOUR)
			one = f.people.ones.get(who)
			for i in ROUNDS:
				f._physics_process(1.0 / 60)
				if f.room.id != id:
					break
				var a: PortActor = one.actor if one else null
				if not a or a._ground_bit or a.to < 1 or a.to >= a.route.size() or a.hung_on:
					continue
				var p: Vector3 = a.route[a.to - 1][0]
				var q: Vector3 = a.route[a.to][0]
				if absf(p.y - q.y) < 20:
					continue
				seen += 1
				var off := _off(a.route.map(func(x: Array) -> Vector3: return x[0]), a.at)
				if off > most:
					most = off
					where = "room %s at %d:00, point %d, %s between %s and %s" % [id, hour, a.to, a.at, p, q]
				span = maxf(span, absf(p.y - q.y))
			await process_frame
			if seen > ENOUGH:
				break
		if not seen:
			print("       person %d: no way with heights in his plan of today" % who)
			continue
		_say(most <= OFF, "person %d: %d rounds on ways that rise or sink by up to %.0f, %.1f off at most (%s)" % [who, seen, span, most, where])


## Gil in room f0 in the evening: while a way of his plan runs he passes point after point and never stays more than 20 seconds at one. Until about 20:15 he may stand.
func _gil() -> void:
	for clock: float in [17.7, 19.0, 20.5, 21.3]:
		_at("f0", int(clock * PortState.HOUR))
		var one: PortPeople.One = f.people.ones.get(GIL)
		var passed := 0
		var same := 0
		var most := 0
		var to := -9
		for i in 5000:
			f._physics_process(1.0 / 60)
			var a: PortActor = one.actor if one else null
			if not a or f.room.id != "f0" or one.room != 0xf0:
				continue
			same = same + 1 if a.to == to and to >= 0 else 0
			passed += int(a.to != to)
			to = a.to
			most = maxi(most, same)
			if i % 500 == 0:
				await process_frame
		_say(most < 1200 and (passed > 1 or clock < 20), "Gil from %.1f on: %d points passed, at most %d rounds towards one" % [clock, passed, most])
