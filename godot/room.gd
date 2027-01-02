class_name Room
extends Node3D
## One room out of data/rooms/<id>, with the mods on top.

const Glow := preload("res://glow.gd")  # for its layer
const Models := preload("res://models.gd")  # meshes of mods
const SOLID := preload("res://room.gdshader")  # how a surface is drawn: solid
const CLEAR := preload("res://room_clear.gdshader")  # see-through
const LIGHT := preload("res://room_light.gdshader")  # adds light
const DARK := preload("res://room_dark.gdshader")  # takes light away
const LIFT := preload("res://room_lift.gdshader")  # the third way of blending

var id := ""  # as in data/rooms
var info := {}  # room.json: floor, lamps, doors, what moves
var objects: Node3D  # all things of it
var modded_textures := 0  # how many a mod replaced
var changed_objects := 0  # how many a mod changed
var _tri: PackedVector3Array  # corners of the floor
var _boxes: Array[Rect2] = []  # around each triangle, seen from above
static var bare := false             # for checks without a picture: only the floor, nothing to see
static var _two_sided := {}          # shader -> the same for both sides
static var _over := {}               # see-through shader -> the same for opacity above 1 (over.gdshaderinc)
static var _glassy := {}             # from the front only? -> shader (glassy)
static var _plain := {}              # and back
static var _fading := {}             # solid shader -> the same for what is only partly there
static var _deep_shaders := {}        # see-through shader -> the same that writes its depth
static var _shallow_shaders := {}     # and back
var _live := {}                      # node of the disc's tree -> [object, its place under that node, last matrix]


## Reads a room and lays the mods over it; null = it is not converted.
static func open(data: String, room: String, mods: Mods) -> Room:
	var folder := data.path_join("rooms").path_join(room)
	if not FileAccess.file_exists(folder.path_join("room.gltf")):
		return null
	var r := Room.new()
	r.id = room
	r.info = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("room.json")))
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if not bare and doc.append_from_file(folder.path_join("room.gltf"), state) != OK:
		r.free()
		return null
	r.objects = doc.generate_scene(state) if not bare else Node3D.new()
	if not bare:
		PortRoomShapes.lay(r.objects, data, room)
		PortSurfaceMore.flatten(r.objects, data, "rooms", room)
	PortCoats.lay(r.objects, folder.path_join("layers.json"))
	r.objects.name = "Objects"
	r.add_child(r.objects)
	for path: String in mods.models("rooms".path_join(room)) if not bare else []:
		r.changed_objects += Models.into_room(r.objects, path)
	r.modded_textures = paint(r.objects, data, mods)
	var depths := folder.path_join("depths.json")            # only rooms that have such surfaces
	if FileAccess.file_exists(depths):
		var those: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(depths))
		for n: String in those:
			var o := r.objects.get_node_or_null(NodePath(n)) as MeshInstance3D
			if o:
				writes_depth(o, those[n])
	PortFog.on_room(r, data, room)
	catch_shadows(r.objects)
	r.changed_objects += mods.apply(room, r.objects, r.info)
	for n: String in r.info.get("hidden", []) if not bare else []:
		var o := r.objects.get_node_or_null(NodePath(n)) as Node3D
		if o:
			o.visible = false
		else:
			push_warning("%s: no object %s to hide" % [room, n])
	if not bare:
		PortRoomOrder.prepare(data, room, r)
		PortSurfaceMore.begin(r, data, "rooms", room, r.part)
	for p: Array in r.info["floor"]:
		r._tri.append(Vector3(p[0], p[1], p[2]))
	for i in range(0, r._tri.size(), 3):
		var box := Rect2(r._tri[i].x, r._tri[i].z, 0, 0)
		r._boxes.append(box.expand(_flat(r._tri[i + 1])).expand(_flat(r._tri[i + 2])))
	return r


## Seen from above.
static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


## Takes over places and hiding from the running game (packet as in Person.pose; tints: see Room.tint).
func follow(m: PackedFloat32Array, tints: PackedByteArray) -> void:
	_know()
	for i: int in _live:
		if i < tints.size() / 4:
			var part: Array = _live[i]
			tint(part[0], tints, i)
			var now := m.slice(i * 12, i * 12 + 12)
			if now != part[2]:
				part[0].transform = Person.matrix(now, 0) * part[1]
				part[2] = now


## Finds the things that can move, once.
func _know() -> void:
	if _live:
		return
	for k: String in info["live"]:
		var o := objects.get_node_or_null(NodePath(info["live"][k]["name"])) as Node3D
		if o:
			var at: Dictionary = info["live"][k]
			var own: Transform3D                             # squeezed to nothing at first (barriers): then the file says it
			if at.has("own"):
				own = Person.matrix(PackedFloat32Array(at["own"]), 0)
			else:
				own = Person.matrix(PackedFloat32Array(at["at"]), 0).affine_inverse() * o.transform
			_live[int(k)] = [o, own, PackedFloat32Array()]


## For the port: the matrix of a node in the game's numbers, heights growing downwards.
func put(node: int, m: Transform3D) -> void:
	_know()
	if _live.has(node):
		var b := m.basis
		_live[node][0].transform = Transform3D(Vector3(b.x.x, -b.x.y, -b.x.z), Vector3(-b.y.x, b.y.y, b.y.z), Vector3(-b.z.x, b.z.y, b.z.z), Vector3(m.origin.x, -m.origin.y, -m.origin.z) * 0.01) * _live[node][1]


## For the port: the same with a matrix as Godot counts.
func put_turned(node: int, m: Transform3D) -> void:
	_know()
	if _live.has(node):
		_live[node][0].transform = m * _live[node][1]


## The converter took it for hidden, but it depends on the camera (PortFacing).
func unhide(node: int) -> void:
	_know()
	var name_: String = info["live"].get(str(node), {}).get("name", "")
	if name_ in info.get("hidden", []):
		info["hidden"].erase(name_)
		if _live.has(node):
			_live[node][0].visible = true


## For the port: colour and opacity of a node's object, 1 = as it is. What the file hides stays hidden, unless always.
func paint_node(node: int, c: Vector4, always := false, tint_ := Vector4.ONE) -> void:
	_know()
	if _live.has(node) and has_own(_live[node][0]):
		tint_own(_live[node][0], word(c * tint_))
	else:
		c *= tint_
	if _live.has(node) and (always or not info["live"][str(node)]["name"] in info["hidden"]):
		var t := PackedByteArray()
		for i in 4:
			t.append(clampi(roundi(c[i] * 64), 0, 255))
		tint(_live[node][0], t, 0)


## Which things glow, one byte for each node.
func mark(marks: PackedByteArray) -> void:
	for i: int in _live:
		glows(_live[i][0], marks, i)


## The same shader, or the one that draws both sides.
static func shader(of: Shader, two: bool) -> Shader:
	if not two:
		return of
	if not _two_sided.has(of):
		_two_sided[of] = Shader.new()
		_two_sided[of].code = of.code.replace("cull_back", "cull_disabled")
	return _two_sided[of]


## The solid shader (for one side or both) for a mesh whose opacity is below 1: it is mixed with what is behind and still writes its depth, so its own far side does not show through
## (Mesh_Draw; all figures have the byte that says so, +4d of their FPS head).
static func fading(of: Shader) -> Shader:
	if not _fading.has(of):
		_fading[of] = Shader.new()
		_fading[of].code = "#define FADES\n" + of.code.replace("shadows_disabled;", "shadows_disabled, blend_mix, depth_draw_always;")
	return _fading[of]


## The see-through shader (for one side or both) for an opacity above 1, which the console knows up to 255 / 128 (over.gdshaderinc). Solid ones are drawn without mixing then and stay as they are.
static func over(of: Shader) -> Shader:
	if not _over.has(of):
		var way := CLEAR if of in [CLEAR, shader(CLEAR, true)] else LIGHT if of in [LIGHT, shader(LIGHT, true)] else DARK if of in [DARK, shader(DARK, true)] else null
		if not way:
			return of
		_over[of] = Shader.new()
		_over[of].code = "#define OVER\n" + ("#define OVER_MIX\n" if way == CLEAR else "") + of.code
		_plain[_over[of]] = of
	return _over[of]


## The mixed shader (for one side or both) for a mesh that shows the picture behind it (GLASS in surface.gdshaderinc). It stays the same at every opacity.
static func glassy(front: bool) -> Shader:
	if not _glassy.has(front):
		_glassy[front] = Shader.new()
		_glassy[front].code = "#define GLASS\n" + shader(CLEAR, not front).code
	return _glassy[front]


## Notes that opacity above 1 counts for everything under this node: figures, marks and missiles. Rooms do not have it: they stay as they are.
static func knows_over(root: Node) -> void:
	for m: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		m.set_meta("over", true)


## Colour and opacity the game multiplies an object's corners with: 4 bytes per node, 64 = 1. Opacity 0 = not there.
static func tint(o: Node3D, tints: PackedByteArray, i: int) -> void:
	var now := tints.decode_u32(i * 4)
	if o.get_meta("tint", -1) == now and o.visible == (now >> 24 != 0):
		return
	o.set_meta("tint", now)
	o.visible = now >> 24 != 0
	_colour(o, now, false)


## Has it surfaces with a colour of their own?
static func has_own(o: Node3D) -> bool:
	if not o.has_meta("has_own"):
		var found := false
		for m: MeshInstance3D in o.find_children("*", "MeshInstance3D", true, false) + ([o] if o is MeshInstance3D else []):
			for s in m.mesh.get_surface_count():
				var how := m.mesh.surface_get_material(s)
				found = found or how != null and how.resource_name.ends_with("_own")
		o.set_meta("has_own", found)
	return o.get_meta("has_own")


## A colour as the console writes it: 64 = as it is.
static func word(c: Vector4) -> int:
	var out := 0
	for k in 4:
		out |= clampi(roundi(c[k] * 64), 0, 255) << 8 * k
	return out


## Only the surfaces that have a colour of their own (packet RDC1; "own" in the name of their material).
static func tint_own(o: Node3D, now: int) -> void:
	if o.get_meta("tint_own", -1) != now:
		o.set_meta("tint_own", now)
		_colour(o, now, true)


## Multiplies the surfaces with a colour (4 bytes, 64 = 1). own: only those with a colour of their own, else only the others.
static func _colour(o: Node3D, now: int, own: bool) -> void:
	var c := Vector4(now & 255, now >> 8 & 255, now >> 16 & 255, now >> 24) / 64.0
	var all: Array = o.find_children("*", "MeshInstance3D", true, false)
	if o is MeshInstance3D:
		all.append(o)
	for m: MeshInstance3D in all:
		if not m.has_meta("own"):
			if c == Vector4.ONE:
				continue
			m.set_meta("own", true)                       # colours of its own, so materials of its own
			for s in m.mesh.get_surface_count():
				m.set_surface_override_material(s, m.get_surface_override_material(s).duplicate())
		for s in m.mesh.get_surface_count():
			if own == m.mesh.surface_get_material(s).resource_name.ends_with("_own"):
				var how: ShaderMaterial = m.get_surface_override_material(s)
				how.set_shader_parameter("tint", c)
				var writes := _shallow_shaders.has(how.shader)
				if writes:
					how.shader = _shallow_shaders[how.shader]
				var strong := c.w > 1 and m.has_meta("over") or how.get_shader_parameter("corner") != null
				if _plain.has(how.shader) and not strong:
					how.shader = _plain[how.shader]
				if m.has_meta("front_mixed") and s in m.get_meta("front_mixed"):
					_front_mixed(how, c.w < 0.99)
				else:
					_solid_or_fading(how, c.w < 0.99)
				if strong:
					how.shader = over(how.shader)
				if writes:
					how.shader = deep(how.shader)


## Gives a solid surface the shader for its opacity: below 1 it is mixed, at 1 it is solid again (drawing.md of radiata-decomp, "Which blending counts"). See-through ones stay as they are.
static func _solid_or_fading(how: ShaderMaterial, mixed: bool) -> void:
	for two: bool in [false, true]:
		var solid := shader(SOLID, two)
		if how.shader == solid or how.shader == fading(solid):
			if (how.shader == solid) == mixed:
				how.shader = fading(solid) if mixed else solid
			return


## The see-through shader that writes its depth as well: what is drawn later and lies behind it is hidden, though it can be seen through itself. Points with an opacity of 0 write nothing.
static func deep(of: Shader) -> Shader:
	if not _deep_shaders.has(of):
		_deep_shaders[of] = Shader.new()
		var code := of.code.replace("depth_draw_never", "depth_draw_always").strip_edges()
		_deep_shaders[of].code = code.left(-1) + "	if (ALPHA < 1.0 / 255.0) {\n		discard;\n	}\n}\n"
		_shallow_shaders[_deep_shaders[of]] = of
	return _deep_shaders[of]


## Gives the see-through surfaces of a mesh that write their depth the shader for it: the skin of a creature of mud, with its bones and scrap inside, covers the smoke behind it.
## names: their materials, from depths.json (tools/export_person.py, tools/export_room.py): no_depth_write of the material is 0, which Mesh_Draw leaves as it is. The mark for fog does not count.
static func writes_depth(m: MeshInstance3D, names: Array) -> void:
	var plain := names.map(func(n: String) -> String: return n.replace("_nofog", ""))
	for s in m.mesh.get_surface_count():
		var from := m.mesh.surface_get_material(s)
		var how := m.get_surface_override_material(s) as ShaderMaterial
		if from and how and not _shallow_shaders.has(how.shader) and plain.has(_dots.sub(from.resource_name, "").replace("_nofog", "")):
			how = how.duplicate()                           # another mesh may have the same picture without it
			how.shader = deep(how.shader)
			m.set_surface_override_material(s, how)


## Notes which surfaces of a mesh are seen from both sides while it is solid and only from their front while its opacity is below 1.
## names: their materials, from sides.json of a figure (tools/export_person.py); the mark for fog does not count, figures exported at other times differ in it. Without this a fading body shows its far side as dark patches.
static func front_mixed(m: MeshInstance3D, names: Array) -> void:
	var which := PackedInt32Array()
	var plain := names.map(func(n: String) -> String: return n.replace("_nofog", ""))
	for s in m.mesh.get_surface_count():
		var how := m.mesh.surface_get_material(s)
		if how and plain.has(_dots.sub(how.resource_name, "").replace("_nofog", "")):
			which.append(s)
	if which:
		m.set_meta("front_mixed", which)


## Gives such a surface its shader: mixed and from the front, or as its file says and from both sides.
static func _front_mixed(how: ShaderMaterial, mixed: bool) -> void:
	for one: Shader in [SOLID, CLEAR, LIGHT, DARK, LIFT]:
		var both := shader(one, true)
		var front := fading(SOLID) if one == SOLID else one
		if how.shader == both or how.shader == front:
			if how.shader != (front if mixed else both):
				how.shader = front if mixed else both
			return


## Mixes the pictures of an object with others. goals: [.., picture, the other one, ..]
static func go_over(o: Node3D, goals: Array, share: float, data := "") -> void:
	if o.get_meta("gone", 0.0) == share and (share == 0 or o.get_meta("blend_goals", []) == goals and o.get_meta("blend_data", "") == data):
		return
	o.set_meta("gone", share)
	o.set_meta("blend_goals", goals)
	o.set_meta("blend_data", data)
	var all: Array = o.find_children("*", "MeshInstance3D", true, false)
	if o is MeshInstance3D:
		all.append(o)
	for m: MeshInstance3D in all:
		for s in m.mesh.get_surface_count():
			if not m.has_meta("own"):
				m.set_surface_override_material(s, m.get_surface_override_material(s).duplicate())
			var on: ShaderMaterial = m.get_surface_override_material(s)
			var goal: Texture2D = null
			for g: Array in goals:
				if m.mesh.surface_get_material(s).resource_name.begins_with(str(g[1])):
					goal = PortStock.blend_picture(str(g[2]), data)
			if goal:
				on.set_shader_parameter("goal", goal)
			on.set_shader_parameter("gone", share if goal else 0.0)
		m.set_meta("own", true)


## How far the picture of an object has slid (water, light); only what is marked for it moves (surface.gdshaderinc).
## which = "drift", "stream": the first and second shift of the object, for what is marked for those.
static func slide(o: Node3D, by: Vector2, which := &"slide") -> void:
	if not is_finite(by.x + by.y) or o.get_meta(which, Vector2.ZERO) == by:
		return
	o.set_meta(which, by)
	var all: Array = o.find_children("*", "MeshInstance3D", true, false)
	if o is MeshInstance3D:
		all.append(o)
	for m: MeshInstance3D in all:
		for s in m.mesh.get_surface_count():
			if not m.has_meta("own"):
				m.set_surface_override_material(s, m.get_surface_override_material(s).duplicate())
			m.get_surface_override_material(s).set_shader_parameter(which, by)
		m.set_meta("own", true)


## Materials of an object that show a picture (its key as in data/textures); they are its own from now on, nobody else's.
static func own_materials(o: Node3D, key: String) -> Array:
	var out: Array = []
	for m: MeshInstance3D in (o.find_children("*", "MeshInstance3D", true, false) + ([o] if o is MeshInstance3D else [])) if o else []:
		for s in m.mesh.get_surface_count():
			if not m.has_meta("own"):
				m.set_surface_override_material(s, m.get_surface_override_material(s).duplicate())
			if m.mesh.surface_get_material(s).resource_name.begins_with(key):
				out.append(m.get_surface_override_material(s))
		m.set_meta("own", true)
	return out


## Where an object stands in the order of what is see-through: as far away as `far` says, not by its middle (Bridge._sort).
static func sort(o: Node3D, far: float, eye: Vector3, ahead: Vector3) -> void:
	if not o.has_meta("meshes"):
		var all: Array = o.find_children("*", "MeshInstance3D", true, false)
		if o is MeshInstance3D:
			all.append(o)
		for m: MeshInstance3D in all:
			m.sorting_use_aabb_center = false
		o.set_meta("meshes", all)
	for m: MeshInstance3D in o.get_meta("meshes"):
		m.sorting_offset = (m.global_position - eye).dot(ahead) - far
		for i in m.get_surface_override_material_count():             # the game draws the layers of such a mesh in its turn too, not before all that is see-through: wings
			var how := m.get_surface_override_material(i)
			if how and how.render_priority < 0:
				how.render_priority = 0


## The thing of this node, null = none.
func part(node: int) -> Node3D:
	_know()
	return _live[node][0] if _live.has(node) else null


## Opacity 0 to 1 for the object of a node of the disc's tree; what the file hides stays hidden, unless always. For the port, which has no running game to follow.
func fade(node: int, opacity: float, always := false) -> void:
	var at: Dictionary = info["live"].get(str(node), {})
	var o := objects.get_node_or_null(NodePath(at["name"])) as Node3D if at else null
	if o and (always or not at["name"] in info["hidden"]):
		var t := PackedByteArray([64, 64, 64, roundi(opacity * 64)])
		tint(o, t, 0)


## The colour of the surfaces that have one of their own.
func colour(node: int, now: int) -> void:
	_know()
	if _live.has(node):
		tint_own(_live[node][0], now)


## How far the picture of this thing has slid.
func slides(node: int, by: Vector2, which := &"slide") -> void:
	if _live.has(node):
		slide(_live[node][0], by, which)


## Puts an object on the layer of what the soft glow is for, or back.
static func glows(o: Node3D, marks: PackedByteArray, i: int) -> void:
	var on := i < marks.size() and marks[i] != 0
	if on == o.get_meta("glows", false):
		return
	o.set_meta("glows", on)
	var all: Array = o.find_children("*", "MeshInstance3D", true, false)
	if o is MeshInstance3D:
		all.append(o)
	for m: MeshInstance3D in all:
		if m.layers & (1 | Glow.LAYER) == (1 if on else Glow.LAYER):          # it may stand in a mirror besides (sub_pictures.gd)
			m.layers ^= 1 | Glow.LAYER


## Tells every surface that can that shadows fall on it.
static func catch_shadows(root: Node) -> void:
	for o: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in o.mesh.get_surface_count():
			var m := o.get_surface_override_material(s) as ShaderMaterial
			if m and m.shader.code.contains("catches"):
				m.set_shader_parameter("catches", true)


static var _ours := RegEx.create_from_string("^((new-)?[0-9a-f]{12}|(new-)?plain)(_|$)")
static var _dots := RegEx.create_from_string("\\.\\d+$")  # the copies' numbers of Blender


## Gives everything under a node the game's shader and its pictures, those of the mods first; returns how many came from mods.
static func paint(root: Node, data: String, mods: Mods) -> int:
	var made := {}
	var modded := 0
	for o: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in o.mesh.get_surface_count():
			var from := o.mesh.surface_get_material(s)
			var n := _dots.sub(from.resource_name, "")          # Blender counts copies: .001
			var ours := _ours.search(n) != null
			var own := from as BaseMaterial3D
			var kind := (n if ours else "%s %d" % [n, from.get_instance_id()]) + (" of " + String(o.name) if n.contains("_layer") else "")       # a layer has its mesh's turn (sort), so it is nobody else's
			if from.has_meta("numbers"):
				kind += str(from.get_instance_id())
			if not made.has(kind):
				var m := ShaderMaterial.new()
				var marks := n.split("_")                     # the picture, then how it is drawn (tools/roomfile.py, marks)
				var key := marks[0]
				if not ours:                                  # a material of the mod's own: what its file says about it
					marks = PackedStringArray([key])
					if own and own.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
						marks.append("clear")
					if own and own.cull_mode == BaseMaterial3D.CULL_BACK:
						marks.append("front")
				m.shader = shader(LIGHT if marks.has("light") else DARK if marks.has("dark") else LIFT if marks.has("lift") else CLEAR if marks.has("clear") else SOLID, not marks.has("front"))
				if marks.has("over"):                        # its corners have an opacity above 1; the file holds them as shares of the largest
					m.shader = over(m.shader)
					m.set_shader_parameter("corner", 255.0 / 128.0)
				m.render_priority = -1 if marks.has("layer") else 0
				m.set_shader_parameter("lit", not marks.has("unlit"))
				m.set_shader_parameter("foggy", not marks.has("nofog"))
				var original := data.path_join("textures").path_join(key + ".png")
				var path := mods.texture_path(key, original)
				var img: Image = null
				var there: ImageTexture = null
				if ours and key != "plain" and not key.begins_with("new-"):
					there = PortPaints.of(path)
				elif own and own.albedo_texture:
					img = own.albedo_texture.get_image()
					if img.is_compressed():
						img.decompress()
					path = original
				elif own and own.albedo_color != Color.WHITE:
					img = Image.create(4, 4, false, Image.FORMAT_RGBA8)
					img.fill(own.albedo_color)
					path = original
				if img:
					img.generate_mipmaps()
					there = ImageTexture.create_from_image(img)
					PortStock.breathe()
				if there:
					m.set_shader_parameter("picture", there)
					modded += int(path != original)
				if from.get_meta("numbers", {}).has("glass"):
					m.shader = glassy(marks.has("front"))
					m.render_priority = Material.RENDER_PRIORITY_MAX      # after all others, as what bends: the copy has them already (layer 8, Mesh_ChooseLayer)
				for number: String in from.get_meta("numbers", {}):      # fur, shine, edges (PortCoats)
					m.set_shader_parameter(number, from.get_meta("numbers")[number])
				made[kind] = m
			o.set_surface_override_material(s, made[kind])
	return modded


## The floor under (or a step above) a point: [height, door number], or [] if there is none.
## Pieces may lie over each other (a doorstep over a door's floor): the highest carries, the door still counts.
func ground(at: Vector3, up := 0.45, down := 0.6) -> Array:
	var best := []
	var door := 0
	var p := _flat(at)
	for i in _boxes.size():
		if int(info["floor_flags"][i]) & 0x80 or not _boxes[i].grow(0.001).has_point(p):
			continue
		var a := _tri[i * 3]
		var b := _tri[i * 3 + 1]
		var c := _tri[i * 3 + 2]
		if not Geometry2D.point_is_inside_triangle(p, _flat(a), _flat(b), _flat(c)):
			continue
		var n := (b - a).cross(c - a)
		if absf(n.y) < 1e-9:
			continue
		var y := a.y - (n.x * (at.x - a.x) + n.z * (at.z - a.z)) / n.y
		if y <= at.y + up and y >= at.y - down:
			var kind := int(info["floor_kind"][i]) & 255
			if kind > 0 and kind < 100:
				door = kind
			if best.is_empty() or y > best[0]:
				best = [y, kind]
	if door:
		best[1] = door
	return best


## Where somebody stands who came in by this door: the disc marks that floor with door + 100.
## Without such a piece the spot beside the door, or else the middle of the largest piece.
func entry(door: int) -> Vector3:
	var d: Dictionary = info["doors"].get(str(door), {})
	var at := Vector3(d["pos"][0], d["pos"][1], d["pos"][2]) if d.has("pos") else Vector3.INF
	var best := Vector3.ZERO
	var size := -1.0
	var front := Vector3.INF
	for i in _boxes.size():
		var kind := int(info["floor_kind"][i]) & 255
		var middle := (_tri[i * 3] + _tri[i * 3 + 1] + _tri[i * 3 + 2]) / 3
		if door > 0 and kind == door + 100:
			var spot := middle
			if at.is_finite():                       # long strips: the end at the door
				var near := _tri[i * 3]
				for c: Vector3 in [_tri[i * 3 + 1], _tri[i * 3 + 2]]:
					if c.distance_squared_to(at) < near.distance_squared_to(at):
						near = c
				spot = near.lerp(middle, clampf(0.8 / maxf(near.distance_to(middle), 0.01), 0.1, 1.0))
			var g := ground(spot)
			if g and g[1] != door and (not front.is_finite() or spot.distance_to(at) < front.distance_to(at)):
				front = spot                         # script spots far away use the same numbers, so the nearest
		var a := _boxes[i].get_area()
		if a > size and not int(info["floor_flags"][i]) & 0x80 and (kind == 0 or kind > 100):
			size = a
			best = middle
	if front.is_finite() and (not at.is_finite() or front.distance_to(at) < 6.0):
		return front
	if at.is_finite():
		for far: float in [0.0, 0.5, 1.0, 1.5]:
			for k in (8 if far else 1):
				var q := at + Vector3(far, 0, 0).rotated(Vector3.UP, k * TAU / 8)
				var g := ground(q, 1.0, 1.5)
				if g and (g[1] == 0 or g[1] > 100):
					return Vector3(q.x, g[0], q.z)
	return best
