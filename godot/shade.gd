extends Node
## Shadows of figures. The game stretches a simple body away from the light down to the ground and darkens what of the room lies inside. Here the same bodies are
## drawn from above into a map, moved along the light to one height; room.gdshader looks every point of the room up in it. One map per light, four at most.

const WIDE := 30.0                    # metres a map shows; twice that when people stand further apart, with as many points for a metre
const POINTS := 2048  # across a map
const MOST := 4                      # lights in one picture
const FAR := 50.0                    # further away nobody has a share in the maps of those near by
const FARTHEST := 250.0              # and behind that no shadow is drawn
const WIDEST := 240.0                # metres a map for those far away shows at most, with twice as many points as WIDE has
const RESTS := 3600                 # pictures, about a minute, after which a map beyond those kept for the room gives its memory back: 34 MB on the graphics card, 135 MB of a large one
const LARGE_RESTS := RESTS * 5       # the same for the large ones: a fight in a small place often takes longer than a minute, and the wide room behind it wants them back while it gets bright
const ASLEEP := Vector2i(16, 16)     # its size then
const FIRST_LAYER := 20               # behind the 20 an eye sees by itself

const USUAL := Vector4(19 / 255.0, 51 / 255.0, 43 / 255.0, 0)      # colour of a shadow; w: 1 = the light of the room falls on it

var shown := 0                       # bodies in the last picture
var _maps: Array[SubViewport] = []  # one for each light
var _large: Array[SubViewport] = []  # the same with twice as many points across, for when it shows more than WIDE: making a map larger and smaller again costs 14 to 29 ms each time
var _seen: Array[SubViewport] = []   # which of both the room looks shadows up in
var _idle: Array[int] = []           # for how many pictures each map has not been needed
var _large_idle: Array[int] = []     # and each large one
var _kept := 1                       # so many maps keep their usual size as long as one is in this room
var _large_kept := 0                 # and so many large ones
var _lights: Array[Vector4] = []  # of this picture; w: 1 = a place, 0 = a direction
var _wide := WIDE  # metres a map shows now
var _places: Array[Vector3] = []     # who throws a shadow in this picture stands here
var _use := []                       # [body, light, plane, strength, its own opacity counts, where it stands, colour, near, darkest shadow of this body] of this picture
var _bodies := {}                    # body -> its copy for each map
var _on := []  # copies drawn in this picture


## One body, packet RDS1 in tools/bridge.py. tone: the colour of its shadow.
func take(body: MeshInstance3D, b: PackedByteArray, at := Vector3.INF, tone := USUAL) -> void:
	if at.is_finite():
		_places.append(at)
	for i in b.decode_u32(16):
		var o := 20 + i * 36
		var f := b.slice(o, o + 36).to_float32_array()
		var point := fmod(f[3], 2.0)                    # 2 more: the body's own opacity counts
		var size := 0.01 if point > 0.5 else 1.0
		var light := Vector4(f[0] * size, -f[1] * size, -f[2] * size, point)
		_use.append([body, light, Vector4(f[4], -f[5], -f[6], f[7] * 0.01), f[8], f[3] > 1.5, at, tone, true, i == 0])


## Another room, with so many lamps that throw shadows. Laying a map out anew takes 3 to 13 ms, so what this room can need is laid out now, in the dark between two rooms, and does not rest; the others give
## their memory back at once, large ones after LARGE_RESTS, since the next room may well want them. wide: people can stand so far apart here that the maps have to be large. Only a map for those far away or for
## shadows of another colour may still have to be laid out while one plays.
func keep(lamps: int, wide := false) -> void:
	_kept = clampi(lamps, 1, MOST)
	_large_kept = _kept if wide else 0
	for i in _large_kept:
		_large_map(i)
	for i in maxi(_kept, _maps.size()):
		var size := Vector2i.ONE * POINTS if i < _kept else ASLEEP
		if _map(i).size != size:
			_maps[i].size = size
		_idle[i] = 0


## Once a picture, when all bodies are taken: aims the maps and draws the bodies into them. The original throws shadows at any distance (Shadow_Draw 0022f790): who stands outside the maps of those near by
## comes into maps of his own, and near shadows keep all their points. It chooses the lamps for each figure by itself, and the strongest always throws one; so whoever finds all maps taken has at least the shadow of
## his strongest lamp, in a map that is there already (_spare, _borrow).
func draw(eye: Vector3, target: Vector3) -> void:
	for o in _on:                                 # some may be gone: people leave, mods change
		if is_instance_valid(o):
			o.layers = 0
	_on.clear()
	var middle := _middle(eye, target - eye)
	_places.clear()
	var here := Vector4(middle.x, middle.y, middle.z, _wide)
	var all := AABB()                                    # of those outside
	var ahead := (target - eye).normalized()
	var none := true
	for u: Array in _use:
		var at: Vector3 = u[5]
		var near := not at.is_finite() or maxf(absf(at.x - middle.x), absf(at.z - middle.z)) < _wide / 2 - 1
		if not near and at.distance_to(eye) < FARTHEST and (at - eye).dot(ahead) > 0:
			all = AABB(at, Vector3.ZERO) if none else all.expand(at)
			none = false
		u[7] = near
	var there := Vector4.ZERO if none else _far_middle(all)
	var aims: Array[Vector4] = []                        # middle and width of each map
	var maps := []                                       # map of each use, -1 = none
	maps.resize(_use.size())
	maps.fill(-1)
	for turn in 2:                                       # first those near by
		for k in _use.size():
			var u: Array = _use[k]
			if u[7] != (turn == 0) or turn and not _inside(u[5], there):
				continue
			var aim := there if turn else here
			for i in _lights.size():
				if _lights[i] == u[1] and aims[i] == aim:
					maps[k] = i
			if maps[k] < 0 and _lights.size() < MOST:
				maps[k] = _lights.size()
				_lights.append(u[1])
				aims.append(aim)
	_spare(maps, aims, there)
	for k in _use.size():
		if maps[k] < 0 and _use[k][8]:
			maps[k] = _borrow(k, maps, aims, here if _use[k][7] else there)
	shown = maps.size() - maps.count(-1)
	var tones := _tones(maps, aims)
	for i in MOST:
		RenderingServer.global_shader_parameter_set("shade_light_" + "abcd"[i], _lights[i] if i < _lights.size() else Vector4(0, 0, 0, -1))
		if i < _lights.size():
			RenderingServer.global_shader_parameter_set("shade_middle_" + "abcd"[i], aims[i])
			RenderingServer.global_shader_parameter_set("shade_tone_" + "abcd"[i], tones[i])
			var v := _large_map(i) if aims[i].w > WIDE else _map(i)
			if v.size.x < POINTS:                            # it was asleep
				v.size = Vector2i.ONE * POINTS
			if _seen[i] != v:
				_seen[i] = v
				RenderingServer.global_shader_parameter_set("shade_" + "abcd"[i], v.get_texture())
			v.get_child(0).size = aims[i].w
			v.get_child(0).position = Vector3(aims[i].x, aims[i].y + 40, aims[i].z)
	for i in _maps.size():
		var usual := i < _lights.size() and _seen[i] == _maps[i]
		_maps[i].render_target_update_mode = SubViewport.UPDATE_ALWAYS if usual else SubViewport.UPDATE_DISABLED
		_idle[i] = 0 if usual else _idle[i] + 1
		if _idle[i] == RESTS and i >= _kept:          # whoever needs it again gives it its size above, in the same picture
			_maps[i].size = ASLEEP
		if _large[i]:
			var large := i < _lights.size() and not usual
			_large[i].render_target_update_mode = SubViewport.UPDATE_ALWAYS if large else SubViewport.UPDATE_DISABLED
			_large_idle[i] = 0 if large else _large_idle[i] + 1
			if _large_idle[i] >= LARGE_RESTS and i >= _large_kept and _large[i].size != ASLEEP:
				_large[i].size = ASLEEP
	for k in _bodies.keys():
		if not is_instance_valid(k):
			_bodies.erase(k)
	for k in _use.size():
		var u: Array = _use[k]
		if maps[k] < 0 or not is_instance_valid(u[0]):
			continue
		var o := _copy(u[0], maps[k])
		o.layers = 1 << (FIRST_LAYER + maps[k])
		var m := o.material_override as ShaderMaterial
		var light := _lights[maps[k]]
		m.set_shader_parameter("lamp", light)
		m.set_shader_parameter("own_lamp", u[1] if light != u[1] else Vector4(0, 0, 0, -1))
		m.set_shader_parameter("middle", aims[maps[k]])
		m.set_shader_parameter("plane", u[2])
		m.set_shader_parameter("strength", clampf(u[3], 0.0, 1.0))
		m.set_shader_parameter("own", u[4])
		_on.append(o)
	_use.clear()
	_lights.clear()


## Those far away need one map at least. When the near ones have taken all, the map goes to them that costs least: it is nobody's strongest lamp, or that of the fewest, and among those the palest.
func _spare(maps: Array, aims: Array[Vector4], there: Vector4) -> void:
	var who := -1
	for k in _use.size():
		if maps[k] >= 0 and not _use[k][7]:
			return
		if who < 0 and not _use[k][7] and _use[k][8] and _inside(_use[k][5], there):
			who = k
	if who < 0 or _lights.size() < MOST:
		return
	var worth: Array[float] = [0.0, 0.0, 0.0, 0.0]
	for k in _use.size():
		if maps[k] >= 0:
			worth[maps[k]] += _use[k][3] + (1000.0 if _use[k][8] else 0.0)
	var gone := worth.rfind(worth.min())
	for k in _use.size():
		if maps[k] == gone:
			maps[k] = -1
	_lights[gone] = _use[who][1]
	aims[gone] = there
	for k in _use.size():
		if not _use[k][7] and _use[k][1] == _lights[gone] and _inside(_use[k][5], there):
			maps[k] = gone


## A map of another lamp for use k, -1 = none fits: the body is pressed onto the ground by its own lamp and moved from there by that of the map (shade.gdshader), so on level ground the shadow lies where it should.
## On steps and walls it goes the way of the other lamp, therefore the map whose light comes in most alike is taken.
func _borrow(k: int, maps: Array, aims: Array[Vector4], aim: Vector4) -> int:
	var at: Vector3 = _use[k][5]
	if not at.is_finite():
		return -1
	var best := -1
	var least := INF
	var own := _slant(_use[k][1], at)
	for i in _lights.size():
		if aims[i] != aim:
			continue
		var slant := _slant(_lights[i], at)
		var to := at + Vector3(slant.x, 0, slant.y) * (at.y - aim.y)
		if not slant.is_finite() or not _inside(to, aim - Vector4(0, 0, 0, 4)) or slant.distance_to(own) >= least:
			continue
		var taken := false                                   # a body is once in a map
		for n in maps.size():
			taken = taken or maps[n] == i and _use[n][0] == _use[k][0]
		if not taken:
			best = i
			least = slant.distance_to(own)
	return best


## How far a light goes to the side for each metre down, at this place; INF = it comes in too flat for a shadow on the ground.
static func _slant(light: Vector4, at: Vector3) -> Vector2:
	var way := Vector3(light.x, light.y, light.z)
	if light.w > 0.5:
		way = at - way
	return Vector2(way.x, way.z) / -way.y if way.y < -0.1 * way.length() else Vector2.INF


## The colour of each map. A body whose shadow has another colour than the usual one (32 figures with a flat shadow, FloorShadow_Draw 00216390) gets a map of its own, but only from those no lamp needs;
## when none is left its shadow has the colour of the map it is in.
func _tones(maps: Array, aims: Array[Vector4]) -> Array[Vector4]:
	var tones: Array[Vector4] = []
	var first := _lights.size()
	for i in first:                                      # the usual colour, unless nobody in the map has it
		var tone := Vector4.INF
		for k in maps.size():
			if maps[k] == i and (tone == Vector4.INF or _use[k][6] == USUAL):
				tone = _use[k][6]
		tones.append(tone if tone != Vector4.INF else USUAL)
	for k in maps.size():
		var tone: Vector4 = _use[k][6]
		if maps[k] < 0 or tone == tones[maps[k]]:
			continue
		var to := -1
		for i in range(first, _lights.size()):
			if _lights[i] == _lights[maps[k]] and aims[i] == aims[maps[k]] and tones[i] == tone:
				to = i
		if to < 0 and _lights.size() < MOST:
			to = _lights.size()
			_lights.append(_lights[maps[k]])
			aims.append(aims[maps[k]])
			tones.append(tone)
		if to >= 0:
			maps[k] = to
	return tones


## Middle and width of the maps for those who stand further away: all of them, or as many as fit. Low light carries a shadow far, the more so where the ground goes up and down.
static func _far_middle(all: AABB) -> Vector4:
	var wide := clampf(snappedf(maxf(all.size.x, all.size.z) + 24 + 5 * all.size.y, WIDE), WIDE, WIDEST)
	var step := wide / (POINTS * 2)
	var m := all.get_center()
	return Vector4(snappedf(m.x, step), snappedf(all.position.y, 0.01), snappedf(m.z, step), wide)


## Does this place lie in such a map?
static func _inside(at: Vector3, map: Vector4) -> bool:
	return maxf(absf(at.x - map.x), absf(at.z - map.z)) < map.w / 2


## The middle of the maps: between all who stand near enough to be seen, so that nobody is cut off; and how much they show.
func _middle(eye: Vector3, ahead: Vector3) -> Vector3:
	var way := ahead.normalized()
	var all := AABB()
	var none := true
	for p in _places:
		if p.distance_to(eye) > FAR or (p - eye).dot(way) < -5:
			continue
		all = AABB(p, Vector3.ZERO) if none else all.expand(p)
		none = false
	var middle := all.get_center()
	var needs := maxf(all.size.x, all.size.z) + 8                        # a shadow may be some metres long
	if none:
		middle = eye + way * clampf(ahead.length(), 3.0, 14.0)
		needs = 0
	elif needs > WIDE * 2:                                             # not all: those before the eye
		middle = eye + Vector3(way.x, 0, way.z).normalized() * WIDE * 0.8
		middle.y = all.position.y
	else:
		middle.y = all.position.y
	if needs > WIDE:
		_wide = WIDE * 2
	elif needs < WIDE - 4:                                             # not to and fro at the border
		_wide = WIDE
	return Vector3(snappedf(middle.x, WIDE / POINTS), snappedf(middle.y, 0.01), snappedf(middle.z, WIDE / POINTS))


## The copy of a body for this map; it has the same bones. Those for the maps before it are made with it.
func _copy(body: MeshInstance3D, map: int) -> MeshInstance3D:
	var all: Array = _bodies.get_or_add(body, [])
	while all.size() <= map:
		var o := MeshInstance3D.new()
		o.layers = 0                                 # seen by nobody until draw() gives it the layer of its map: it may be made for a lamp that does not count for this body
		o.mesh = body.mesh
		o.skin = body.skin
		body.add_sibling(o)
		o.transform = body.transform
		if not body.skeleton.is_empty() and body.get_node_or_null(body.skeleton):
			o.skeleton = o.get_path_to(body.get_node(body.skeleton))
		else:
			o.reparent(body, false)
			o.transform = Transform3D.IDENTITY
		o.extra_cull_margin = 100
		o.material_override = ShaderMaterial.new()
		o.material_override.shader = preload("res://shade.gdshader")
		all.append(o)
	return all[map]


## The map for light i, looking straight down.
func _map(i: int) -> SubViewport:
	while _maps.size() <= i:
		var v := _new_map(_maps.size(), POINTS)
		RenderingServer.global_shader_parameter_set("shade_" + "abcd"[_maps.size()], v.get_texture())
		_maps.append(v)
		_large.append(null)
		_seen.append(v)
		_idle.append(0)
		_large_idle.append(0)
	return _maps[i]


## The large map for light i, awake.
func _large_map(i: int) -> SubViewport:
	_map(i)
	if not _large[i]:
		_large[i] = _new_map(i, POINTS * 2)
	if _large[i].size.x < POINTS:
		_large[i].size = Vector2i.ONE * POINTS * 2
	return _large[i]


## A map with so many points across, for the bodies of light i. It is drawn only while draw() needs it.
func _new_map(i: int, points: int) -> SubViewport:
	var v := SubViewport.new()
	v.size = Vector2i(points, points)
	v.msaa_3d = Viewport.MSAA_DISABLED
	v.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var c := Camera3D.new()
	c.projection = Camera3D.PROJECTION_ORTHOGONAL
	c.size = WIDE
	c.near = 0.1
	c.far = 80
	c.rotation.x = -PI / 2
	c.cull_mask = 1 << (FIRST_LAYER + i)
	c.environment = Environment.new()
	c.environment.background_mode = Environment.BG_COLOR
	c.environment.background_color = Color.BLACK
	v.add_child(c)
	add_child(v)
	c.current = true
	return v
