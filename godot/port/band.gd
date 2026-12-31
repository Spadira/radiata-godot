class_name PortBand
extends MeshInstance3D
## The trail between two parts of a figure, as behind a blade: a band through the places both have been at, the newest strongest. Scripts begin it (command 37, Cmd37_Effect); ActorTrail_Update,
## Trail_AddPoint and Trail_Create of the game. Its picture is named by two numbers and lies in the file of the figure (data/battle/films.json "pictures", tools/export_volty_films.py).

const NEWEST := 160.0              # opacity of the newest piece, 128 = whole; from there it falls evenly to the end
const LAST := 4                    # order of what glows, as in particles.gd
const EVERY := 2                   # rounds from one place to the next: the game adds one with each of its 30 pictures a second

var a := 0  # node of one edge
var b := 0  # and of the other
var number := 0                    # by which scripts find it again
var waits := 0.0                   # it begins at this time of the running movement
var _pieces := 0  # how many are kept
var _steps := 1  # parts of a piece, so that it bends
var _colour := Color.WHITE  # of both edges
var _ends: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]      # places of both edges in the room, the newest first
var _seen: Array[bool] = []        # for each piece, the newest first: is it seen?
var _clear := 0.0                  # opacity of the whole
var _rounds := 0  # since it began
var _size := Vector2i.ONE          # of its picture, dots
var _shape := ArrayMesh.new()
var _paint := ShaderMaterial.new()


## Begins one from the words of the command behind the two names: look (pieces, steps in each, way of blending, marks), colour, the two numbers of the picture. null = its picture is not there.
static func open(data: String, mods: Mods, words: PackedInt64Array) -> PortBand:
	var look := int(words[0])
	if look >> 16 & 255 != 1:                            # kind 1 adds its light; no script asks for another
		return null
	var pictures: Dictionary = PortKnown.json(data.path_join("battle/films.json")).get("pictures", {})
	var name := "%08x_%08x" % [int(words[2]), int(words[3])]
	var more := PortKnown.tried(data.path_join("battle/trails.json"))      # those only missiles need, tools/export_trails.py
	if not pictures.has(name) and FileAccess.file_exists(more):
		pictures = PortKnown.json(more)["pictures"]
	var picture := PortParticles._picture(data, pictures.get(name, ""), mods)
	if not picture:
		return null
	var t := PortBand.new()
	t._pieces = look & 255
	t._steps = maxi(look >> 8 & 255, 1)
	var c := int(words[1])
	t._colour = Color((c & 255) / 255.0, (c >> 8 & 255) / 255.0, (c >> 16 & 255) / 255.0)
	t._size = Vector2i(picture.get_size())
	t.mesh = t._shape
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	t._paint.shader = Room.over(Room.shader(Room.LIGHT, true))
	t._paint.set_shader_parameter("corner", 255 / 128.0)
	t._paint.set_shader_parameter("picture", picture)
	t._paint.set_shader_parameter("lit", false)
	t._paint.set_shader_parameter("foggy", false)
	t.material_override = t._paint
	if look >> 30 & 3 == 1:                              # it glows, and is drawn after other clear things (mark 1000, layer 7)
		t._paint.render_priority = LAST
		if is_instance_valid(PortGlow.here):
			PortGlow.here.add(t)
	return t


## One round. places: of all parts of the figure in the room; clear: opacity of the first part, 0 = nothing new is seen.
func step(places: Array[Transform3D], clear: float) -> void:
	_clear = clear
	_rounds += 1
	if _rounds % EVERY != 1:
		return
	_ends[0].insert(0, places[a].origin)
	_ends[1].insert(0, places[b].origin)
	_seen.insert(0, clear > 0 and _ends[0].size() > 1)
	if _seen.size() > _pieces + 2:                       # one more than is drawn, for the bend of the last
		_seen.resize(_pieces + 2)
		_ends[0].resize(_pieces + 2)
		_ends[1].resize(_pieces + 2)
	_draw()


## A place between pair i and the next older one of an edge, u = 0 to 1. The slopes are those of parabolas through three pairs; the newest counts a little beside its place there
## (CurveVectorCurve_MakeSlopes 0021d590 puts 0.00001 for the square of its time 0).
static func _bent(e: PackedVector3Array, i: int, u: float) -> Vector3:
	var last := e.size() - 1
	var p := e[i]
	var q := e[i + 1]
	var after := e[mini(i + 2, last)]
	var out: Vector3
	var into := (after - p) / 2
	if i == 0:
		var c := p - (p - 2 * q + after) / 21
		out = (4 * q - 3 * c - after) / 2
		into = (after - c) / 2
	else:
		out = (q - e[i - 1] + (e[i - 1] - 2 * p + q) / 21) / 2
	var v := u * u
	var w := v * u
	return p * (2 * w - 3 * v + 1) + out * (w - 2 * v + u) + q * (3 * v - 2 * w) + into * (w - v)


## Makes the band anew: every piece bent through its neighbours, from the newest to the oldest.
func _draw() -> void:
	_shape.clear_surfaces()
	_paint.set_shader_parameter("tint", Vector4(1, 1, 1, _clear))
	var count := _ends[0].size()
	if not true in _seen or count < 2 or _clear <= 0:
		return
	var middle := _ends[0][0]
	position = middle                                    # the order of clear things goes by this
	var at := PackedVector3Array()
	var uv := PackedVector2Array()
	var colour := PackedColorArray()
	var whole := _pieces * _steps
	var all := float(whole)
	for i in mini(count - 1, _pieces):
		if not _seen[i]:
			continue
		for s in _steps:
			if s == _steps - 1 and (not _seen[i + 1] or i == _pieces - 1):      # both ends must be seen (Trail_WritePoints 00313a40), and there is one strip less than points
				continue
			var row := []                                # near edge a and b, far edge a and b
			for k in 2:
				var u := float(s + k) / _steps
				for e in _ends:
					row.append(_bent(e, i, u) - middle)
			for corner: int in [0, 1, 2, 2, 1, 3]:
				var n := i * _steps + s + corner / 2     # steps behind the newest
				at.append(row[corner])
				uv.append(Vector2(_size.x - (whole - n) * _size.x / whole + 0.5, (corner & 1) * _size.y + 0.5) / Vector2(_size))      # half a dot inside, as Trail_Create has it
				colour.append(Color(_colour, floorf((1 - n / all) * NEWEST) / 255))
	if not at:                                           # only the last part of a piece, which is not drawn
		return
	var made := []
	made.resize(Mesh.ARRAY_MAX)
	made[Mesh.ARRAY_VERTEX] = at
	made[Mesh.ARRAY_TEX_UV] = uv
	made[Mesh.ARRAY_COLOR] = colour
	_shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made)
