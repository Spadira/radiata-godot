extends Node
## Takes a small picture of every figure and every room for tools/make_catalog.py: catalog=FOLDER, optional only=persons/1083,rooms/a3

const FIGURE := Vector2i(200, 240)  # points of a picture
const ROOM := Vector2i(320, 180)  # points of a picture

var _view := SubViewport.new()  # they are drawn in
var _camera := Camera3D.new()  # that looks


## only: lines "persons/1083" or "rooms/a3"; leaves to/persons/1083.jpg. Of a room several looks are tried, the one with most to see is kept.
func run(data: String, to: String, only: PackedStringArray) -> void:
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var around := Environment.new()
	around.background_mode = Environment.BG_COLOR
	around.background_color = Color(0.2, 0.21, 0.24)
	_camera.environment = around
	_camera.far = 3000
	_view.add_child(_camera)
	add_child(_view)
	RenderingServer.global_shader_parameter_set("light", Vector3.ONE)
	RenderingServer.global_shader_parameter_set("fog_curve", Vector2(1, 0))
	var none := Mods.new("", true)
	var made := 0
	for line: String in only:
		var what := line.strip_edges()
		var name := what.get_slice("/", 1)
		var file := to.path_join(what + ".jpg")
		DirAccess.make_dir_recursive_absolute(file.get_base_dir())
		var room := what.begins_with("rooms")
		var o: Node3D = Room.open(data, name, none) if room else Person.open(data, name, none)
		if not o:
			print("no picture of ", what)
			continue
		_view.size = ROOM if room else FIGURE
		_view.add_child(o)
		var best: Image = null
		var most := -1.0
		for look: Array in (_looks(o) if room else [[]]):
			_camera.near = 0.05
			if room:
				_camera.fov = 55
				_camera.near = look[2]
				_camera.look_at_from_position(look[0], look[1])
			else:
				_look_at_figure(o)
			await get_tree().process_frame                # skeletons take their pose
			await RenderingServer.frame_post_draw
			var img := _view.get_texture().get_image()
			var much := _shows(img) if room else 0.0
			if much > most:
				most = much
				best = img
		if best and best.save_jpg(file, 0.85) == OK:
			made += 1
		else:
			printerr("Cannot save catalog picture: ", file)
		o.free()
	print("catalog: %d of %d pictures" % [made, only.size()])


## The camera so that all bones or parts are in the picture.
func _look_at_figure(p: Person) -> void:
	var points := PackedVector3Array()
	for m: MeshInstance3D in p.find_children("*", "MeshInstance3D", true, false):
		if m in p.casters.values():
			continue
		var bones := m.get_node_or_null(m.skeleton) as Skeleton3D
		if m.skin and bones:
			for i in m.skin.get_bind_count():
				var b := bones.find_bone(m.skin.get_bind_name(i)) if m.skin.get_bind_name(i) else m.skin.get_bind_bone(i)
				if b >= 0:
					points.append(bones.global_transform * bones.get_bone_global_pose(b).origin)
		else:
			for k in 8:
				points.append(m.global_transform * m.get_aabb().get_endpoint(k))
	_frame(points, Vector3(-0.35, 0.12, -1), 26.0, 1.18, 0.12)          # people look towards -z


## Places to look at a room from: [from, to, what is nearer than this is cut away]. The game's camera first, also through a wall it may stand behind; from the doors; from above.
func _looks(r: Room) -> Array:
	var all := []
	var cams: Dictionary = r.info["cameras"]
	var box := AABB(r._tri[0] if r._tri else Vector3.ZERO, Vector3.ZERO)
	for p in r._tri:
		box = box.expand(p)
	var middle := box.get_center()
	if cams.has("RailCam01") and cams.has("RailCam01Target"):
		var a: Array = cams["RailCam01"]
		var b: Array = cams["RailCam01Target"]
		var from := Vector3(a[0], a[1], a[2])
		var to := Vector3(b[0], b[1], b[2])
		for near: float in [0.05, 0.4, 0.65]:
			all.append([from, to, maxf(from.distance_to(to) * near, 0.05)])
	for d: String in Array(r.info["doors"].keys()).slice(0, 3):
		all.append([r.entry(int(d)) + Vector3.UP * 1.7, middle + Vector3.UP * 0.9, 0.05])
	var things := PackedVector3Array()                     # rooms: from the corners of where its things stand, down into it
	for o: MeshInstance3D in r.objects.find_children("*", "MeshInstance3D", true, false):
		if o.visible and o.get_aabb().size.length() < 4.0:
			things.append(o.global_transform * o.get_aabb().get_center())
	if things.size() > 3:
		var xs := Array(things).map(func(v: Vector3) -> float: return v.x)
		var ys := Array(things).map(func(v: Vector3) -> float: return v.y)
		var zs := Array(things).map(func(v: Vector3) -> float: return v.z)
		for l: Array in [xs, ys, zs]:
			l.sort()
		var a := things.size() / 10
		var b := things.size() - 1 - a
		var heart := Vector3((xs[a] + xs[b]) / 2, ys[things.size() / 2], (zs[a] + zs[b]) / 2)
		for x: float in [xs[a], xs[b]]:
			for z: float in [zs[a], zs[b]]:
				all.append([Vector3(x, heart.y + 1.2, z), heart, 0.3])
				var out := (Vector3(x, heart.y + 2.2, z) - heart) * 1.8
				all.append([heart + out, heart, maxf(out.length() * 0.45, 0.05)])
	var far := maxf(box.size.length(), 3.0)
	for way: Vector3 in [Vector3(0.6, 0.7, 1), Vector3(-0.6, 0.7, -1)]:
		var from := middle + way.normalized() * far
		all.append([from, middle, 0.05])
		all.append([from, middle, far * 0.62])
	return all.filter(func(l: Array) -> bool: return l[0].is_finite() and l[1].is_finite() and l[0].distance_to(l[1]) > 0.1 and absf((l[1] - l[0]).normalized().y) < 0.99)


## How much there is to see: how many different colours, with the grain of walls smoothed away; empty space counts against it.
func _shows(img: Image) -> float:
	var small: Image = img.duplicate()
	small.resize(40, 22, Image.INTERPOLATE_LANCZOS)
	var found := {}
	var empty := 0
	for y in 22:
		for x in 40:
			var c := small.get_pixel(x, y)
			if absf(c.r - 0.2) + absf(c.g - 0.21) + absf(c.b - 0.24) < 0.03:
				empty += 1
				continue
			var k := int(c.r * 11) * 256 + int(c.g * 11) * 16 + int(c.b * 11)
			found[k] = found.get(k, 0) + 1
	var much := 0.0
	for k: int in found:
		var part: float = found[k] / 880.0
		much -= part * log(part)
	return much * (1.0 - empty / 880.0)


## The camera so that these points fill the picture. from: direction it looks from, angle: degrees, room: how much is left around, least: metres.
func _frame(points: PackedVector3Array, from: Vector3, angle: float, room: float, least: float) -> void:
	var box := AABB(points[0] if points else Vector3.ZERO, Vector3.ZERO)
	for p in points:
		if p.is_finite() and p.length() < 5000:
			box = box.expand(p)
	var half := maxf(box.size.length() * 0.5 * room, least)
	_camera.fov = angle
	var wide := float(_view.size.x) / _view.size.y
	_camera.look_at_from_position(box.get_center() + from.normalized() * half / sin(deg_to_rad(angle / 2)) / minf(wide, 1.0) * 0.86, box.get_center())
