class_name Bridge
extends Node3D
## Draws what the running game shows: room, camera, and everybody in the pose the game worked out. Packets: tools/bridge.py.

const PORT := 5317  # of this computer, where the packets come in
const Shade := preload("res://shade.gd")  # shadows
const Glow := preload("res://glow.gd")  # the soft glow
const Flare := preload("res://flare.gd")  # lens flare
const Mosaic := preload("res://mosaic.gd")  # coarse blocks
const Flat := preload("res://flat.gd")  # text and menus
const Seats := preload("res://seats.gd")  # views of their own
const Trail := preload("res://trail.gd")  # trail of a weapon or spell
const Effect := preload("res://effect.gd")  # particles

var _order := PackedByteArray()  # the last list of clear things, in the game's order
var _room_at := 0                      # address of the room in the game's memory
var data: String  # folder of the converted data
var mods: Mods  # what is changed
var room: Room  # that is shown
var room_id := -1  # its number, -1 = none
var picture := 0  # number the game gave the last one
var half := Vector2(0.4, 0.2)       # of the picture, at distance 1
var eye := Vector3.ZERO  # of the camera, metres
var target := Vector3.FORWARD  # it looks at
var up := Vector3.UP                # special attacks tilt the camera
var people := {}                    # the figure's address in the game -> {who, seen, mark}
var unknown := {}  # what came and is not converted: mark -> number of parts
var pictures := 0  # how many have come
var sent := 0.0                     # when the game sent the last picture
var shade := Shade.new()  # draws shadows
var glow: Glow                      # set by whoever shows the picture
var flare: Flare  # set by whoever shows the picture
var mosaic: Mosaic  # the same
var flat: Flat                      # text and menus
var seats: Seats                    # what has a camera of its own: bars, large speaking figures
var trails := {}                    # address in the game -> Trail
var effects := {}                   # the carrier's address in the game -> Effect
var _marks := {}  # figure in the game -> its file (persons/index.json)
var _scenery := {}                  # room -> checksum of its scene tree
var _whose := {}                    # that checksum -> room
var _named := -1                    # the room the game names
var _named_seen := -100             # the last picture in which its scenery was there
var _other := -1                    # another room whose scenery was there: the title and some scenes, or the last room while the next one loads
var _other_seen := -100  # the last picture with it
var _in := PacketPeerUDP.new()  # packets come in here
var _came: Array[PackedByteArray] = []           # packets the listener has taken in
var _lock := Mutex.new()  # for what both threads touch
var _listener := Thread.new()  # thread that always listens
var _over := false  # it has to stop


## Reads the lists and begins to listen. false = the port is taken.
func start(from: String, with: Mods) -> bool:
	PortFigureOrder.off = true
	data = from
	mods = with
	var index := data.path_join("persons/index.json")
	if FileAccess.file_exists(index):
		_marks = JSON.parse_string(FileAccess.get_file_as_string(index))
	var rooms := data.path_join("rooms.json")
	if FileAccess.file_exists(rooms):
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(rooms))
		for id: String in all:
			var tree := (all[id] as String).get_slice("_", 1)
			_scenery[id.hex_to_int()] = tree
			if tree and not _whose.has(tree):
				_whose[tree] = id.hex_to_int()
	Effect.open(data, mods)
	add_child(shade)
	if _in.bind(PORT, "127.0.0.1", 4 << 20) != OK:
		return false
	_listener.start(_listen)
	return true


## Windows keeps no more than some 64 KB for whoever is not listening at the moment, and one picture of the menus alone has 130: so somebody always listens.
func _listen() -> void:
	while not _over:
		if _in.wait() != OK:
			OS.delay_msec(1)
			continue
		while _in.get_available_packet_count() > 0:
			var b := _in.get_packet()
			_lock.lock()
			_came.append(b)
			_lock.unlock()


## Stops the listener.
func _exit_tree() -> void:
	_over = true
	if _listener.is_started():
		var bell := PacketPeerUDP.new()                  # wakes the listener
		bell.connect_to_host("127.0.0.1", PORT)
		bell.put_packet("over".to_ascii_buffer())
		_listener.wait_to_finish()
	_in.close()


## Three numbers of the game (cm, downwards) as a place here.
static func _place(b: PackedByteArray, at: int) -> Vector3:
	return Vector3(b.decode_float(at), -b.decode_float(at + 4), -b.decode_float(at + 8)) * 0.01


## Reads everything that has come in; true if there was a new picture.
func poll() -> bool:
	var fresh := false
	_lock.lock()
	var came := _came
	_came = []
	_lock.unlock()
	for b in came:
		if b.size() < 12:
			continue
		match b.slice(0, 4).get_string_from_ascii():
			"RDR1":
				if b.size() < 96 or not (b.decode_float(44) > 0.01 and b.decode_float(44) < 10):         # no camera yet
					continue
				picture = b.decode_u32(4)
				eye = _place(b, 16)
				target = _place(b, 28)
				half = Vector2(b.decode_float(40), b.decode_float(44))
				RenderingServer.global_shader_parameter_set("light", Vector3(b.decode_float(48), b.decode_float(52), b.decode_float(56)))
				RenderingServer.global_shader_parameter_set("fog", Vector3(b.decode_float(60), b.decode_float(64), b.decode_float(68)))
				RenderingServer.global_shader_parameter_set("fog_curve", Vector2(b.decode_float(72), b.decode_float(76) * 0.01) / 255.0)
				var way := (target - eye).normalized()
				up = Vector3.UP.rotated(-way, b.decode_float(80)) if way.is_normalized() else Vector3.UP
				sent = b.decode_double(88)
				_named = b.decode_u32(8)
				var named := absi(picture - _named_seen) <= 3
				var other := absi(picture - _other_seen) <= 3
				_enter(_named if named or not other else _other)
				if room:
					room.visible = named or other or not _scenery.get(room_id, "")
				pictures += 1
				fresh = true
				if mods.stale():                          # saved in Blender just now
					change(Mods.new(mods.folder))
				for k: int in people.keys():
					if picture - people[k]["seen"] > 3 or picture < people[k]["seen"]:
						people[k]["who"].queue_free()
						people.erase(k)
				shade.draw(eye, target)
				if glow:
					glow.draw(picture)
				if mosaic:
					mosaic.show_with(picture)
				if seats:
					seats.show_with(picture, people)
				if flat:
					flat.show_with(picture)
				if flare:
					flare.show_with(picture, eye, target, up, half)
				for k: int in trails.keys():
					trails[k].visible = trails[k].seen == picture
					if picture - trails[k].seen > 3 or picture < trails[k].seen:
						trails[k].queue_free()
						trails.erase(k)
				for k: int in effects.keys():
					if picture - effects[k].seen > 3 or picture < effects[k].seen:
						effects[k].queue_free()
						effects.erase(k)
					else:
						effects[k].visible = effects[k].seen == picture
						if effects[k].visible:
							effects[k].draw(eye, target, up, half)
				_sort()
			"RDF1":
				if b.size() < 24:
					continue
				_figure(b)
			"RDS1":
				if b.size() < 20:
					continue
				var who: Dictionary = people.get(b.decode_u32(8), {})
				if who and who["who"].casters.has(b.decode_u32(12)) and b.size() >= 20 + b.decode_u32(16) * 36:
					shade.take(who["who"].casters[b.decode_u32(12)], b)
			"RDO1":
				_order = b
			"RDU1":
				if b.size() < 16:
					continue
				var k := b.decode_u32(8)
				var whose: Node3D = people[k]["who"] if people.has(k) else room if k == _room_at else null
				if whose and b.size() >= 16 + b.decode_u32(12) * 12:
					for i in b.decode_u32(12):
						var node := b.decode_u32(16 + i * 12)
						whose.slides(node & 0x7fffffff, Vector2(b.decode_float(20 + i * 12), b.decode_float(24 + i * 12)), &"drift" if node >> 31 else &"slide")
			"RDC1":
				if b.size() < 16:
					continue
				var k := b.decode_u32(8)
				var whose: Node3D = people[k]["who"] if people.has(k) else room if k == _room_at else null
				if whose and b.size() >= 16 + b.decode_u32(12) * 8:
					for i in b.decode_u32(12):
						whose.colour(b.decode_u32(16 + i * 8), b.decode_u32(20 + i * 8))
			"RDG1":
				if glow and b.size() >= 28:
					glow.take(b)
			"RDB1":
				if glow and b.size() >= 20 + b.decode_u32(8) * 48:
					glow.take_blur(b)
			"RDL1":
				if flare and b.size() >= 64:
					flare.take(b)
			"RDT1":
				var t := b.decode_u32(8)
				if not trails.has(t):
					trails[t] = Trail.new()
					add_child(trails[t])
				trails[t].take(b)
			"RDI1":
				if flat and b.size() > 32:
					flat.image(b)
			"RDV1":
				if seats and b.size() >= 100:
					seats.take(b)
			"RDX1":
				if flat:
					flat.take(b)
			"RDM1":
				if mosaic and b.size() >= 32:
					mosaic.take(b)
			"RDP1":
				if b.size() < 24:
					continue
				var k := b.decode_u32(8)
				if not effects.has(k):
					effects[k] = Effect.new()
					add_child(effects[k])
				effects[k].take(b)
				if glow and b[18] & 2:
					glow.marked = b.decode_u32(4)
	return fresh


## Everything see-through in the order of the game: group after group, and in a group as far away as the game says. Godot alone would go by the middle of each object: a sky full of clouds would cover the wind.
func _sort() -> void:
	var ahead := eye.direction_to(target)
	for i in mini(_order.decode_u32(8), (_order.size() - 12) / 16) if _order else 0:
		var at := 12 + i * 16
		var whose := _order.decode_u32(at)
		var node := _order.decode_u32(at + 4)
		var o: Node3D
		if node == 0xffffffff:
			o = effects.get(whose, trails.get(whose))
		elif people.has(whose):
			o = people[whose]["who"].part(node)
		elif whose == _room_at and room:
			o = room.part(node)
		if o:
			Room.sort(o, _order.decode_float(at + 12) * 0.01 - 1000.0 * _order.decode_u32(at + 8), eye, ahead)


## Other mods, or the same after a change: everything shown is read again.
func change(to: Mods) -> void:
	mods = to
	Effect.open(data, mods)
	for effect in effects.values():
		effect._drawn = -1
	for k: int in people:
		people[k]["who"].queue_free()
	people.clear()
	var id := room_id
	room_id = -1
	_enter(id)
	print("mods: ", ", ".join(mods.active) if mods.active else "off")


## Shows another room.
func _enter(id: int) -> void:
	if id == room_id:
		return
	room_id = id
	if room:
		room.queue_free()
	room = Room.open(data, "%x" % id, mods)
	if room:
		add_child(room)


## A figure in its pose (packet with n parts, 12 numbers and a tint each). Rooms come the same way and are known by their scene tree.
func _figure(b: PackedByteArray) -> void:
	var k := b.decode_u32(8)
	var mark := "%x_%08x" % [b.decode_u32(12), b.decode_u32(16)]
	var n := b.decode_u32(20)
	if b.size() < 24 + n * 52:
		return
	var tints := b.slice(24 + n * 48, 24 + n * 52)
	var marks := b.slice(24 + n * 52)                   # what glows; mostly not there
	if marks and glow:
		glow.marked = b.decode_u32(4)
	var tree := mark.get_slice("_", 1)                     # its place differs, rooms are packed with other files
	if _scenery.get(_named, "") == tree:
		_named_seen = b.decode_u32(4)
	elif _whose.has(tree) and _whose[tree] != _named:
		_other = _whose[tree]
		_other_seen = b.decode_u32(4)
	if room and _scenery.get(room_id, "") == tree:
		_room_at = k
		room.follow(b.slice(24, 24 + n * 48).to_float32_array(), tints)
		room.mark(marks)
		return
	if _whose.has(tree):                                  # a room that is not shown (yet)
		return
	if not _marks.has(mark):
		unknown[mark] = n
		return
	if people.has(k) and people[k]["mark"] != mark:
		people[k]["who"].queue_free()
		people.erase(k)
	if not people.has(k):
		var who := Person.open(data, _marks[mark], mods)
		if not who:
			return
		add_child(who)
		people[k] = {"who": who, "mark": mark}
	people[k]["seen"] = b.decode_u32(4)
	people[k]["who"].pose(b.slice(24, 24 + n * 48).to_float32_array(), tints)
	people[k]["who"].glows(marks)


## Puts the camera where the game has it.
func aim(camera: Camera3D) -> void:
	if eye.distance_to(target) > 0.01:
		camera.look_at_from_position(eye, target, up)


## Who stands where, for tests.
func places() -> Dictionary:
	var all := {}
	for k: int in people:
		all[_marks[people[k]["mark"]]] = people[k]["who"].spot()
	return all
