class_name PortRoomOrder
extends RefCounted
## The order in which the see-through parts of a room are drawn, as in the original (Renderer_OrderPicture 001f1830; tools/export_order.py): one drawing layer after the other, and in layers
## 2, 3 and 7 the farthest first; the others stay in the order of the file. How far a part is, the nearest point of the ball round it says: the depth of its middle minus its radius (Models_CullAll 001f3da0). So a wide pane of water is drawn
## after a small thing at the same place, and the sky before everything. Godot alone would go by the middle of each part's box, and would not know the layers.

const TURNS := {1: -1, 2: 0, 3: 1, 6: 3, 7: 4, 8: 5, 11: 6}   # drawing layer -> render_priority; particles use the same numbers (particles.gd, LAYERS), those of layer 5 have 2

static var _all := {}              # room_order.json and wall_order.json, read once for a folder
static var _all_of := ""           # that folder
static var _reads := Mutex.new()   # rooms are read in several threads

var _rows: Array = []              # [the part, its meshes, middle of its ball in its own axes, radius, drawing layer, node], metres


## The rows of a room as in the two lists; [] = none. The first call reads them, so it belongs to the main thread (PortStock.lists).
static func of(data: String, id: String) -> Array:
	_reads.lock()
	if not _all or _all_of != data:
		_all_of = data
		_all = {}
		for name: String in ["room_order.json", "wall_order.json"]:
			if FileAccess.file_exists(data.path_join(name)):
				var more: Dictionary = PortKnown.take(data.path_join(name))
				for r: String in more:
					_all[r] = _all.get(r, []) + more[r]
	var result: Array = _all.get(id, [])
	_reads.unlock()
	return result


## Gives the see-through parts of a room and the walls that fade before the camera their drawing layers; a material that others use as well becomes one of their own for it. Done while the
## room is read (Room.open), before anybody holds on to its materials, as what moves its pictures does.
static func prepare(data: String, id: String, room: Room) -> void:
	for r: Array in of(data, id):
		var part := room.part(int(r[0]))
		if not part:
			continue
		var meshes := _meshes(part)
		if meshes.size() == 1 and part is MeshInstance3D and r.size() > 6:
			PortFigureOrder.split(part, r[6])
			meshes = _meshes(part)
		for m: MeshInstance3D in meshes:
			m.sorting_use_aabb_center = false
			for i in m.get_surface_override_material_count():
				var how := m.get_surface_override_material(i)
				if how and how.render_priority != TURNS[int(r[1])]:
					how = how.duplicate()
					how.render_priority = TURNS[int(r[1])]
					m.set_surface_override_material(i, how)


## What draws a part; what was split off its mesh in its order.
static func _meshes(part: Node3D) -> Array:
	var then := PortFigureOrder.things(part)
	return then if then.size() > 1 else part.find_children("*", "MeshInstance3D", true, false) + ([part] if part is MeshInstance3D else [])


## The see-through parts of a room, id = its number in hex.
static func open(data: String, id: String, room: Room) -> PortRoomOrder:
	var o := PortRoomOrder.new()
	for r: Array in of(data, id):
		var part := room.part(int(r[0]))
		if part:
			o._rows.append([part, _meshes(part), Vector3(r[2], r[3], r[4]), float(r[5]), int(r[1]), int(r[0])])
	return o


## Once a picture, with the place of the camera. Godot takes the depth of a mesh's zero point minus sorting_offset: the offset makes the depth of the ball's nearest point of it.
func look(eye: Transform3D) -> void:
	var ahead := -eye.basis.z.normalized()
	for r: Array in _rows:
		var part: Node3D = r[0]
		if not is_instance_valid(part) or not part.visible:
			continue
		var by_number: bool = r[4] in PortFigureOrder.UNSORTED                       # sky and the like: as they stand in the file, before those of figures
		var far: float = 2 * PortFigureOrder.BEHIND - r[5] if by_number else PortFigureOrder.distance(part.global_transform, r[2], r[3], eye.origin, ahead)
		for k: int in r[1].size():
			var m: MeshInstance3D = r[1][k]
			m.sorting_offset = (m.global_position - eye.origin).dot(ahead) - far + k * (PortFigureOrder.BY_NUMBER if by_number else PortFigureOrder.NEARER)
