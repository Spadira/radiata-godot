extends SceneTree
## A body that throws its shadow only by the second lamp of a picture must not be seen by the eye of the player: shade.gd makes its copy for the first map too.
## Counts a fault for every copy on one of the 20 layers a camera sees by itself, and if the copy for the second map is not on the layer of that map.
## Then somebody 100 m away beside one near by, under the same lamp: he has a map of his own and the near one keeps the points of his. With four lamps near by he gets one of theirs. Then a fifth near by, whose lamp has no map: he borrows one.
## At last nobody throws a shadow for a while: the maps give their memory back, and have their size again as soon as somebody does.
## Godot --headless -s port/shade_check.gd

const Shade := preload("res://shade.gd")
const SEEN := (1 << 20) - 1        # layers of a camera nobody has changed


## One packet for shade.take: a lamp at this place (cm), the plane of the ground, full strength.
func _packet(lamp: Vector3) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(20)
	b.encode_u32(16, 1)
	b.append_array(PackedFloat32Array([lamp.x, lamp.y, lamp.z, 1, 0, -1, 0, 0, 1]).to_byte_array())
	return b


## Two bodies, each with a lamp of its own: their copies must lie on the layers of the maps only, never on one the player sees.
func _initialize() -> void:
	var shade := Shade.new()
	root.add_child(shade)
	var bodies: Array[MeshInstance3D] = []
	for i in 2:
		var o := MeshInstance3D.new()
		o.mesh = BoxMesh.new()
		o.layers = 0
		root.add_child(o)
		bodies.append(o)
		shade.take(o, _packet(Vector3(100 * i, -300, 0)), Vector3.ZERO)       # each has its own lamp
	shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
	var wrong := 0
	for i in 2:
		var copies: Array = shade._bodies[bodies[i]]
		print("body %d: layers of its copies %s" % [i, copies.map(func(o: MeshInstance3D) -> int: return o.layers)])
		for o: MeshInstance3D in copies:
			wrong += int(o.layers & SEEN != 0)
		wrong += int(copies[i].layers != 1 << (Shade.FIRST_LAYER + i))
	var far := Vector3(0, 0, -100)
	for lamps in [1, 4]:
		for i in lamps:
			shade.take(bodies[0], _packet(Vector3(100 * i, -300, 0)), Vector3.ZERO)
		shade.take(bodies[1], _packet(Vector3(0, -300, 0)), far)
		shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
		var wide: float = shade._maps[0].get_child(0).size
		print("%d lamps near by: %d shadows, the near map shows %d m" % [lamps, shade.shown, wide])
		wrong += int(shade.shown != mini(lamps + 1, 4)) + int(wide != shade.WIDE)
		var seen: Array = shade._bodies[bodies[1]].filter(func(o: MeshInstance3D) -> bool: return o.layers != 0)
		wrong += int(seen.size() != 1)
		if lamps == 1:
			var c: Camera3D = shade._seen[1].get_child(0)
			wrong += int(maxf(absf(c.position.x - far.x), absf(c.position.z - far.z)) > 0.1)
	for i in 4:
		shade.take(bodies[0], _packet(Vector3(100 * i, -300, 0)), Vector3.ZERO)
	shade.take(bodies[1], _packet(Vector3(450, -300, 0)), Vector3(1, 0, 0))
	shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
	var lent: Array = shade._bodies[bodies[1]].filter(func(o: MeshInstance3D) -> bool: return o.layers != 0)
	var own: Vector4 = lent[0].material_override.get_shader_parameter("own_lamp") if lent else Vector4.ZERO
	print("a fifth lamp near by: %d shadows, that of the fifth by %s" % [shade.shown, own])
	wrong += int(shade.shown != 5 or not own.is_equal_approx(Vector4(4.5, 3, 0, 1)))
	var sizes := func() -> Array: return shade._maps.map(func(v: SubViewport) -> int: return v.size.x)
	for i in Shade.RESTS - 1:
		shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
	wrong += int(sizes.call().min() < Shade.POINTS)
	shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
	var asleep: Array = sizes.call()
	shade.take(bodies[0], _packet(Vector3(0, -300, 0)), Vector3.ZERO)
	shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
	print("maps nobody needs: %s points across, and with one lamp again %s" % [asleep, sizes.call()])
	var rests := Shade.ASLEEP.x
	wrong += int(asleep != [Shade.POINTS, rests, rests, rests]) + int(sizes.call() != asleep)
	shade.keep(3)                                        # a room with three lamps: their maps stay, whoever needs them
	for i in Shade.RESTS + 1:
		shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
	print("in a room with three lamps, after as long: %s" % [sizes.call()])
	wrong += int(sizes.call() != [Shade.POINTS, Shade.POINTS, Shade.POINTS, rests])
	shade.keep(0)
	wrong += int(sizes.call() != [Shade.POINTS, rests, rests, rests])
	var large := func() -> Array: return shade._large.map(func(v: SubViewport) -> int: return v.size.x if v else 0)
	shade.keep(2, true)                                  # people can stand far apart: two large ones are laid out before anybody does
	var there: Array = large.call()
	for i in Shade.LARGE_RESTS + 1:
		shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
	var stay: Array = large.call()
	shade.keep(1)
	shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
	print("large maps in a wide room: %s, five minutes later %s, in a small room %s" % [there, stay, large.call()])
	wrong += int(there.slice(0, 2) != [Shade.POINTS * 2, Shade.POINTS * 2]) + int(stay.slice(0, 2) != there.slice(0, 2)) + int(large.call().max() != rests)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
