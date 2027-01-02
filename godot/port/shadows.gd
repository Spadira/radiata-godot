class_name PortShadows
extends Node3D
## The shadows people throw on the ground: which lamps of the room count for somebody, how dark each makes their shadow and on which plane it lies.
## Lights_ForObject, Lights_ForObjectPerCorner, Light_ConeFactor, Shadow_Draw, Shadow_ForLamp, FloorShadow_Prepare, FloorShadow_Draw of the game. shade.gd draws them.
## Most lamps are there only for this: they are far too weak to light anything (docs/light.md of radiata-decomp, tools/export_lamps.py).

const Shade := preload("res://shade.gd")  # draws shadows out of a list of lamps and planes
const PLACES := 4                  # lamps for one figure
const SPOTS := 2                    # of the lamps that light every corner by itself: so many spots for one figure
const POINTS := 3                   # and so many others
const USUAL_MOST := 3              # shadows of a body, if its file does not say
const BELOW := 10.0                # a stretched body reaches so much below the ground
const FLAT_LIGHT := 0.2            # light that comes in lower than this throws no shadow on the ground

var shown := 0  # bodies with a shadow in this picture, for checks
var _shade := Shade.new()  # that drawing
var _rooms := {}  # room -> its lamps
var _first := {}                   # room -> nodes of the lamps that count before all others, however weak
var _always := []                  # those of this room
var _colours := {}                 # room -> node of a lamp -> red, green, blue (particle_lamps.json)
var _here := {}                    # those of this room
var _carried_colours := {}         # the same for lamps people carry
var _bodies := {}                  # figure -> node -> how its shadow is made
var _balls := {}                   # figure -> node -> [radius, middle] of the ball round the mesh it is the shadow of
var _rises := {}                   # figure -> node -> radius in the head of the simple body itself: so far above the mesh the line of the light begins (shadow_rises.json)
var _lamps: Array = []  # of this room, and behind them those that people carry (carried_lamps.gd)
var _of_room: Array = []           # only the first
var _always_of_room := []
var _motion: PortMotion  # moves lamps and changes how strong they are
var _ground := PortGround.new()    # its own, over the same pieces: asking changes what it holds


## Reads lamps and bodies; without them nobody throws a shadow.
func open(data: String) -> void:
	for pair: Array in [["lamps", _rooms], ["shadow_bodies", _bodies], ["lamps_first", _first], ["shadow_balls", _balls], ["shadow_rises", _rises]]:
		var path := data.path_join(pair[0] + ".json")
		if FileAccess.file_exists(path):
			(pair[1] as Dictionary).merge(PortKnown.take(path))
	_colours = PortParticles.lamp_colours(data)
	RenderingServer.global_shader_parameter_set("fog_on_shadows", 1.0 if PortFog.over_all(data) else 0.0)
	add_child(_shade)


## Another room: its lamps, floor and moving parts.
func enter(id: String, ground: PortGround, motion: PortMotion) -> void:
	_of_room = _rooms.get(id, [])
	_always_of_room = _first.get(id, [])
	_lamps = _of_room
	_always = _always_of_room
	_ground.pieces = ground.pieces
	_motion = motion
	_here = _colours.get(id, {})
	carry([], [], {})
	var bits := 0
	for l: Dictionary in _lamps:
		if not int(l["corner"]) and _here.has(str(int(l["node"]))):
			bits |= int(l["who"])
	PortParticles.lamps_reach(bits, light_at)
	_shade.keep(_of_room.filter(func(l: Dictionary) -> bool: return int(l["shadow"]) and int(l["who"]) & 1).size(), _is_wide(ground))


## Is this room's floor longer or wider than one usual map shows?
static func _is_wide(ground: PortGround) -> bool:
	var least := Vector2.INF
	var most := -Vector2.INF
	for p: Dictionary in ground.pieces:
		if p.layer == 0:
			least = least.min(Vector2(p.box[0], p.box[2]))
			most = most.max(Vector2(p.box[3], p.box[5]))
	return most.x - least.x > Shade.WIDE * 100 or most.y - least.y > Shade.WIDE * 100


## Puts the lamps people carry behind those of the room, as the original's list has them (Scene_Build 0023a480). colours: number of a lamp as text -> its colour, which goes on changing.
func carry(rows: Array, always: Array, colours: Dictionary) -> void:
	_lamps = _of_room + rows if rows else _of_room
	_always = _always_of_room + always if always else _always_of_room
	_carried_colours = colours


## The lamps that count for an object at this place, at most four (Lights_ForObject): [[place or direction, stands there, strength x darkness of its shadow, what it is chosen by, throws a shadow here,
## always counts, node, strength], ..]. bits: which lamps count for it.
func _chosen(at: Vector3, bits: int, own_y := INF) -> Array:
	var on := []
	var many := _lamps.filter(func(l: Dictionary) -> bool: return not int(l["corner"]) and absf(_strength(l)) >= 0.0001).size() > PLACES      # that shine in the room, whoever they count for (Lights_Prepare 001e63e0)
	for l: Dictionary in _lamps:
		if not int(l["who"]) & bits or int(l["corner"]) or absf(_strength(l)) < 0.0001:
			continue
		var from := _place(int(l["node"]), l["place"])
		var axis := Vector3(l["axis"][0], l["axis"][1], l["axis"][2]).normalized()
		if l["target"]:
			axis = (_place(int(l["looks_at"]), l["target"]) - from).normalized()
		var strength := _strength(l)
		var always: bool = _always.has(l["node"])            # asks for no least share of its cone, and has no end where its light does not fade
		var cone := 1.0
		if int(l["kind"]) == 2:
			cone = _cone(l, from, axis, at)
			if cone <= 0 if always else cone < l["least"]:
				continue
		var far := at.distance_to(from) if int(l["kind"]) else (at - from).dot(axis)
		var fades := _fading(l, far)
		if int(l["ends"]) and fades <= _least(l) and (not always or int(l["fades"])):
			continue
		if many and not always and absf(strength * cone * fades) < l["least"]:      # they are chosen by strength then, and one so weak is not looked at; with fewer lamps it counts
			continue
		var power := strength * cone * (fades if int(l["fades"]) and int(l["fade"]) else 1.0)
		on.append([from if int(l["kind"]) else axis, int(l["kind"]) > 0, power * float(l["dark"]), absf(strength * cone * fades), int(l["shadow"]) and (not int(l["below"]) or from.y <= own_y), int(always), int(l["node"]), power])
	if on.size() > PLACES:
		on.sort_custom(func(a: Array, b: Array) -> bool: return a[5] > b[5] or a[5] == b[5] and (a[3] > b[3] if a[3] != b[3] and not a[5] else a[6] < b[6]))      # first those that always count, in the order of the file (Lights_ForObject)
		on.resize(PLACES)
	return on


## What the lamps add to the light of the room for something without a front, as smoke is: all of them count in full (vector program for particles, row 13). 1 = as bright as painted.
func light_at(at: Vector3, bits: int) -> Vector3:
	var sum := Vector3.ZERO
	for l: Array in _chosen(at, bits):
		sum += _colour(l[6]) * l[7]
	return sum


## The lamps that light every corner by itself (corner = 1, four rooms), as _chosen gives the others; they come behind those (Lights_ForObjectPerCorner): the strongest two spots and three others.
## Asked from the near edge of the ball round the mesh. A spot counts everywhere before it, inside its cone or not. One that always counts has no strength here, for the game works out none: it throws no shadow.
func _corner_lamps(middle: Vector3, radius: float, bits: int, own_y: float) -> Array:
	var reserved := [[], []]
	var kinds := [[], []]                                    # spots, others
	for l: Dictionary in _lamps:
		var mask := int(l["who"])
		if not int(l["corner"]) or not mask & bits or absf(_strength(l)) < 0.0001:
			continue
		var high := mask & ~0xff
		if high and not high & bits:  # Lights_ForObjectPerCorner also requires an upper-bit match
			continue
		var from := _place(int(l["node"]), l["place"])
		var axis := Vector3(l["axis"][0], l["axis"][1], l["axis"][2]).normalized()
		if l["target"]:
			axis = (_place(int(l["looks_at"]), l["target"]) - from).normalized()
		var spot := int(l["kind"]) == 2
		if _always.has(l["node"]):
			# Add consumes an output slot even when this lamp casts no shadow.
			if spot or int(l["kind"]) == 1:
				reserved[0 if spot else 1].append([from, true, 0.0, 0.0, false, 1, int(l["node"]), 0.0])
			continue
		if spot and (middle - from).dot(axis) + radius < 0:
			continue
		var share := float(l["half"]) / maxf(middle.distance_to(from) - radius, 0.01)
		var power := _strength(l) * share
		if int(l["ends"]) and share <= _least(l) or absf(power) < l["least"] or not power:
			continue
		kinds[0 if spot else 1].append([from, true, power * float(l["dark"]), absf(power), int(l["shadow"]) and (not int(l["below"]) or from.y <= own_y), 0, int(l["node"]), power])
	for k: Array in kinds:
		k.sort_custom(func(a: Array, b: Array) -> bool: return a[3] > b[3])
	return (reserved[1] + kinds[1]).slice(0, POINTS) + (reserved[0] + kinds[0]).slice(0, SPOTS)


## The lamps for a figure at this place: [[place or direction, stands there, how dark], ..], the darkest first. bits: which lamps count for it; own_y: height of the simple body, for lamps that only count from above;
## middle and radius: the ball round the mesh, INF = the place itself.
func lamps_for(at: Vector3, bits := 1, own_y := NAN, middle := Vector3.INF, radius := 0.0, raw := false) -> Array:
	if is_nan(own_y):
		own_y = at.y
	var on := _chosen(at, bits, own_y)
	for l: Array in _corner_lamps(at if middle == Vector3.INF else middle, radius, bits, own_y):
		if on.size() < PLACES:
			on.append(l)
	return _rank(on, raw)


## Shadow_Draw and FloorShadow_Prepare exchange pairs by unscaled weight.
## Diagnostics show capped opacity. Drawing applies its own percentage before capping.
static func _rank(on: Array, raw := false) -> Array:
	var less := 1.0
	for l: Array in on:
		if l[4] and l[2] < 0:                                # takes darkness away from all of them
			less = maxf(less + l[2], 0)
	var out := []
	for l: Array in on:
		if l[4] and l[2] > 0 and less > 0:
			out.append([l[0], l[1], l[2], out.size()])
	for i in out.size():
		for j in range(i + 1, out.size()):
			if out[i][2] < out[j][2]:
				var swap: Array = out[i]
				out[i] = out[j]
				out[j] = swap
		var weight: float = out[i][2] * less
		out[i][2] = weight if raw else minf(weight, 1.0)
	return out


## Once a picture, behind the figures. who: [figure as it is drawn, place in the game's numbers, PortActor that knows where its parts are, or null] each.
func show_between(who: Array, eye: Vector3, target: Vector3) -> void:
	var seen_by := get_viewport().get_camera_3d()
	if seen_by:                                              # the bodies are only for the maps
		seen_by.cull_mask &= ~(15 << Shade.FIRST_LAYER)
	shown = 0
	var from := Vector3(eye.x, -eye.y, -eye.z) * 100
	who.sort_custom(func(a: Array, b: Array) -> bool: return from.distance_squared_to(a[1]) < from.distance_squared_to(b[1]))      # more lamps than maps: those near the eye keep theirs
	for w: Array in who:
		var figure: Person = w[0]
		if not is_instance_valid(figure) or not figure.visible or not figure.seen():
			continue
		var how: Dictionary = _bodies.get(str(figure.info.get("file", "")), {})
		for i: int in figure.casters:
			if not figure.casters[i].get_meta("no_shadow", false):
				var a: PortActor = w[2] if w.size() > 2 else null
				var mesh := a.moves.parent_of(i) if a else -1
				var ball: Array = (_balls.get(str(figure.info.get("file", "")), {}) as Dictionary).get(str(i), [0, 0, 0, 0])
				ball = _ball(a, mesh, w[1], ball)
				_body(figure.casters[i], how.get(str(i), []), w[1], a.part_at(mesh, w[1]) if a else w[1], a.part_at(i, w[1]) if a else w[1], ball[0], ball[1], float((_rises.get(str(figure.info.get("file", "")), {}) as Dictionary).get(str(i), 0)))
	_shade.draw(eye, target)


## The ball round mesh n of somebody: [middle, radius] in the game's numbers; ball: as the file has it. It grows with him (Mesh_Sphere).
func _ball(a: PortActor, n: int, at: Vector3, ball: Array) -> Array:
	if not a or n < 0 or n >= a._is.size():
		return [at + Vector3(ball[1], ball[2], ball[3]), float(ball[0])]
	var p := a._is[n] * (Vector3(ball[1], -ball[2], -ball[3]) * 0.01)
	var large := a._is[n].basis.get_scale()
	return [Vector3(p.x, -p.y, -p.z) * 100, float(ball[0]) * maxf(large.x, maxf(large.y, large.z))]


## Hands the shadows of one body to shade.gd. how: [1 = pressed flat onto the ground, gets paler with a fixed percent, with height, .., number of lamps, percent, how fast]; at: feet, in the game's numbers;
## mesh: place of the mesh it is the shadow of, Jack's 147 cm above his feet: from there the lamps are asked (Lights_ForObject), so whoever stands at the edge of a cone has his head outside it, and there the points for
## a flat body are taken (FloorShadow_Draw) and the plane of a stretched one is asked (Shadow_ForLamp); own: place of the simple body itself; rise: its radius; middle and radius: the ball round the mesh.
## Light that comes in very flat should fall on a plane behind the figure; the maps look straight down and cannot show that, so it is left out here, as are shadows nearly invisible are left out.
func _body(body: MeshInstance3D, how: Array, at: Vector3, mesh: Vector3, own: Vector3, middle: Vector3, radius: float, rise := 0.0) -> void:
	var flat := not how.is_empty() and int(how[0]) == 1
	var lamps := lamps_for(mesh, 1, own.y, middle, radius, true)
	var pale: float = body.get_meta("pale", 1.0)            # as far as he has faded, his shadow has too (ObjectFade_AlphaByName 00270380 leaves out no part, ShadowBody_MixColours 0030fbc0)
	if pale <= 0:
		return
	var rows: Array[PackedFloat32Array] = []
	for l: Array in lamps.slice(0, clampi(int(how[4]) if how.size() > 4 else USUAL_MOST, 1, PLACES)):
		var way: Vector3 = (mesh - l[0]).normalized() if l[1] else l[0]
		if way.y < FLAT_LIGHT:
			continue
		var plane := _pressed(mesh, l, way, how) if flat else _under(mesh, way, at.y, rise, l[0] if l[1] else Vector3.INF)
		var dark: float = l[2]
		if flat:
			dark *= how[5] * 0.01 if int(how[1]) else 1.0
			if int(how[2]):
				var high := -(Vector3(plane.x, plane.y, plane.z).dot(own) + plane.w)
				if high < 0:                                   # stands below it
					continue
				dark /= maxf(high * 0.001 * how[6], 1)
		if dark <= 0.001:
			continue
		rows.append(PackedFloat32Array([l[0].x, l[0].y, l[0].z, (1.0 if l[1] else 0.0) + (2.0 if flat else 0.0), plane.x, plane.y, plane.z, plane.w, minf(dark, 1) * pale]))
	if not rows:
		return
	var b := PackedByteArray()
	b.resize(20)
	b.encode_u32(16, rows.size())
	for r in rows:
		b.append_array(r.to_byte_array())
	_shade.take(body, b, Vector3(at.x, -at.y, -at.z) * 0.01, _tone(body) if flat else Shade.USUAL)
	shown += 1


## The colour of a flat shadow: that of its own corners, and w = 1 when the light of the room falls on it as on any mesh (FloorShadow_Draw 00216390, Mesh_SetLight 0020c770: byte +3e of the mesh). The mask of
## all 33 that are lit is 0, so no lamp reaches them (Lights_ForObject 001e55b0). Kept with the body.
static func _tone(body: MeshInstance3D) -> Vector4:
	if not body.has_meta("tone"):
		var c := Shade.USUAL
		var m := body.get_active_material(0) as ShaderMaterial if body.mesh and body.mesh.get_surface_count() else null
		if m and m.get_shader_parameter("lit"):
			var corners: Variant = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
			if corners:
				var whole := func(x: float) -> float: return floorf(x * 255 * 255 / 128) / 255      # the file holds 128 as 1, rounded up
				c = Vector4(whole.call(corners[0].r), whole.call(corners[0].g), whole.call(corners[0].b), 1)
		body.set_meta("tone", c)
	return body.get_meta("tone")


## The level plane a stretched body ends on (Shadow_ForLamp 0022ec80): the ground under the mesh at, or where the light in direction way lands there, whichever is lower, and BELOW deeper. The line of the light begins rise above
## the mesh (the radius +18 of the body's head). Both times the ground is looked for from the height of the feet, and where there is none that height counts (Floor_Height 00273000 with an object).
func _under(at: Vector3, way: Vector3, feet: float, rise := 0.0, lamp := Vector3.INF) -> Vector4:
	var y := _height(Vector3(at.x, feet, at.z))
	var top := at - Vector3(0, rise, 0)
	var line := top - lamp if lamp.is_finite() else way       # from a lamp that stands somewhere: through that higher point
	var lands := top + line * ((y - top.y) / line.y) if absf(line.y) > 0.001 else top
	return Vector4(0, -1, 0, maxf(y, _height(Vector3(lands.x, feet, lands.z))) + BELOW)


## The plane through the ground at three points: where the shadow of the feet and of a point above them fall, and one beside.
func _pressed(at: Vector3, l: Array, way: Vector3, how: Array) -> Vector4:
	var y := _height(at)
	var a := at + way * ((y - at.y) / way.y)
	var above: Vector3 = at - Vector3(0, how[9], 0)
	var from: Vector3 = l[0]
	var way_b: Vector3 = (above - from).normalized() if l[1] else way
	var b: Vector3 = above + way_b * ((y - above.y) / maxf(way_b.y, 0.01))
	var c: Vector3 = a + (Vector3(how[8], 0, 0) if absf(way.x) < 0.000001 and absf(way.z) < 0.000001 else Vector3(way.z, 0, -way.x) * how[8])
	a.y = _height(a) - how[7]
	b.y = _height(b) - how[7]
	c.y = _height(c) - how[7]
	var n := (b - a).cross(c - a)
	if n.length() < 0.001:
		return Vector4(0, 1, 0, -a.y)
	n = n.normalized() * (-1.0 if n.y < 0 else 1.0)
	return Vector4(n.x, n.y, n.z, -n.dot(a))


## Height of the ground there; without ground that of the feet.
func _height(at: Vector3) -> float:
	_ground.under(at)
	return _ground.y if _ground.word >= 0 else at.y


## Where a lamp is now: with the part it hangs on, else where the file has it.
func _place(node: int, still: Array) -> Vector3:
	if _motion and _motion.parts.has(node):
		return _motion.parts[node].world.origin
	return Vector3(still[0], still[1], still[2])


## How strong it is now.
func _strength(l: Dictionary) -> float:
	var p: PortMotion.Part = _motion.parts.get(int(l["node"])) if _motion else null
	return p.lamp if p and not is_nan(p.lamp) else l["strength"]


## Its colour now.
func _colour(node: int) -> Vector3:
	var p: PortMotion.Part = _motion.parts.get(node) if _motion else null
	if p and p.lamp_colour != Vector3.INF:
		return p.lamp_colour
	var c: Array = _here.get(str(node), [0, 0, 0]) if node < PortCarriedLamps.FIRST else _carried_colours.get(str(node), [0, 0, 0])
	return Vector3(c[0], c[1], c[2])


## How much of a spot reaches this place: all inside the inner angle, none outside the outer one.
static func _cone(l: Dictionary, from: Vector3, axis: Vector3, at: Vector3) -> float:
	var c := (at - from).normalized().dot(axis)
	if c <= 0:
		return 0
	var full := cos(deg_to_rad(l["full"] / 2)) ** 2
	var edge := cos(deg_to_rad(l["edge"] / 2)) ** 2
	return clampf((c * c - edge) / maxf(full - edge, 0.00001), 0, 1)


## Share that has to be left where a lamp with an end still counts: half its strength's distance through its reach, squared for the second way of fading (Scene_Build 0023a480, +280 of the light).
static func _least(l: Dictionary) -> float:
	var s: float = l["half"] / maxf(l["reach"], 0.00001)
	return s * s if int(l["fade"]) == 2 else s


## Share of its strength that is left at this distance, by the two ways of fading a lamp can have; kind 0 is a point, others are spots.
static func _fading(l: Dictionary, far: float) -> float:
	var r: float = l["half"]
	if int(l["kind"]) == 0:
		return r * r / (r * r + far * far) if int(l["fade"]) == 2 else r / (far + r)
	return r * r / (r * r + far * far) if int(l["fade"]) == 2 else r / sqrt(r + far * far)
