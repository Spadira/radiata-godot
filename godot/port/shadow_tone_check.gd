extends SceneTree
## The colour of flat shadows (FloorShadow_Draw 00216390, Mesh_SetLight 0020c770):  --headless -s port/shadow_tone_check.gd
## What the bodies of some figures say, and that such a colour gets a map of its own only when no lamp needs it.

const Shade := preload("res://shade.gd")
const Shadows := preload("res://port/shadows.gd")
const BODIES := {"1387": [0, 33, 51, 1], "1449": [19, 51, 43, 1], "1565": [0, 29, 51, 1], "1570": [0, 23, 40, 1], "1572": [0, 0, 0, 1], "2030": [19, 39, 51, 1], "1083": [19, 51, 43, 0]}      # corner colours of the file, lit by the room

var _wrong := 0


## One line of the result; counts what is not as it should be.
func _tell(what: String, got: Variant, want: Variant) -> void:
	_wrong += int(got != want)
	print("%s: %s%s" % [what, got, "" if got == want else "  WRONG, should be %s" % [want]])


## One packet for shade.take: a lamp at this place (cm), the plane of the ground, full strength.
func _packet(x: float) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(20)
	b.encode_u32(16, 1)
	b.append_array(PackedFloat32Array([x, -300, 0, 1, 0, -1, 0, 0, 1]).to_byte_array())
	return b


## The figures, then the maps.
func _initialize() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	for file: String in BODIES:
		var who := Person.open(data, file, Mods.new("", false))
		if not who or not who.casters:
			_tell(file, "no figure or no body", "a body")
			continue
		root.add_child(who)
		var c: Vector4 = Shadows._tone(who.casters.values()[0])
		var want: Array = BODIES[file]
		var got := [roundi(c.x * 255), roundi(c.y * 255), roundi(c.z * 255), int(c.w)]
		var off := 0                                      # the figures' files hold half of each number, so one step may be lost
		for i in 3:
			off = maxi(off, absi(got[i] - want[i]))
		_tell("%s %s" % [file, got], [off <= 1, got[3]], [true, want[3]])
	var shade := Shade.new()
	root.add_child(shade)
	var blue := Vector4(0, 33 / 255.0, 51 / 255.0, 1)
	var o := MeshInstance3D.new()
	o.mesh = BoxMesh.new()
	root.add_child(o)
	for of: Array in [[1, true, 2, "two colours under one lamp: two maps"], [1, false, 1, "one alone: only his map"], [3, true, 4, "three lamps: one map to spare"], [4, true, 4, "four lamps: none to spare"]]:
		for x: int in of[0]:
			if of[1]:
				shade.take(o, _packet(x * 100), Vector3.ZERO)
		shade.take(o, _packet(0), Vector3.ZERO, blue)
		shade.draw(Vector3(0, 1, 5), Vector3.ZERO)
		var used := shade._maps.filter(func(v: SubViewport) -> bool: return v.render_target_update_mode == SubViewport.UPDATE_ALWAYS).size()
		_tell(of[3], [used, shade.shown], [of[2], of[0] * int(of[1]) + 1])
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())
