extends SceneTree
## Does the map of the shadows say how high a body is, how dark, and where its shadow ends (shade.gdshader)? Sheets of known height over a plane of known height are drawn as the maps are, and the bytes read again.
## The original stops a stretched body at its plane, 10 cm below the ground (ShadowBody_BuildPacket 0022d770), so a step 15 cm lower gets no shadow; that is counted here with the rule of room.gdshader.
## Godot --rendering-driver opengl3 --position 4000,4000 -s port/shade_reach_check.gd   (needs a window)

const ACROSS := 32          # sheets in a row: one for each darkness
const ROWS := 40            # one for each height


## Draws all sheets at once, each four points large, and reads the middle of each.
func _initialize() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(ACROSS, ROWS) * 4
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.size = ROWS
	eye.near = 0.1
	eye.far = 80
	eye.position.y = 40
	eye.rotation.x = -PI / 2
	view.add_child(eye)
	for row in ROWS:
		for i in ACROSS:
			var o := MeshInstance3D.new()
			var sheet := PlaneMesh.new()
			sheet.size = Vector2.ONE
			o.mesh = sheet
			o.position = Vector3(i - ACROSS / 2.0 + 0.5, _height(row), row - ROWS / 2.0 + 0.5)
			var m := ShaderMaterial.new()
			m.shader = preload("res://shade.gdshader")
			m.set_shader_parameter("lamp", Vector4(0, -1, 0, 0))
			m.set_shader_parameter("plane", Vector4(0, 1, 0, 0.1 - _ground(row)))
			m.set_shader_parameter("strength", i / 31.0)
			o.material_override = m
			view.add_child(o)
	for i in 4:
		await process_frame
	var picture := view.get_texture().get_image()
	var wrong := 0
	var beside := {}                  # how often a byte is that far beside what it should be
	for row in ROWS:
		for i in ACROSS:
			var c := picture.get_pixel(i * 4 + 2, row * 4 + 2)
			var got := Vector3i(c.r8, c.g8, c.b8)
			var want := _bytes(row, i)
			for k in 3:
				beside[got[k] - want[k]] = int(beside.get(got[k] - want[k], 0)) + 1
			var high := got.x / 4 + (got.y / 16) / 16.0 - 32.0
			var dark := got.z % 8 * 4 + got.x % 4
			var code := got.z / 8 * 16 + got.y % 16 - 256
			var low := code * 0.025 if absi(code) <= 200 else signi(code) * 5.0 + (code - signi(code) * 200) * 0.5        # nothing below this gets the shadow
			var off := _ground(row) - 0.1 - low
			if dark != i or high < _height(row) - 0.001 or high > _height(row) + 0.064 or off < -0.013 or off > (0.013 if absf(_ground(row)) < 4.8 else 0.5):
				wrong += 1
				if wrong < 12:
					print("height %.3f over %.3f, darkness %d: read %.3f, %d, down to %.3f, bytes %s, should be %s  WRONG" % [_height(row), _ground(row), i, high, dark, low, got, want])
	print("bytes beside what they should be: ", beside)
	print("%d WRONG of %d" % [wrong, ROWS * ACROSS])
	OS.kill(OS.get_process_id())


## Height of the ground under the sheets of this row, in metres over the middle of the map: most near it, some a floor higher or lower.
func _ground(row: int) -> float:
	return row * 0.0137 - 0.25 if row < 32 else (row - 35.5) * 3.0


## Height of the sheets themselves: from the sole of a shoe to a giant.
func _height(row: int) -> float:
	return _ground(row) + 0.03 + row % 16 * 0.31


## The three bytes as shade.gdshader packs them.
func _bytes(row: int, dark: int) -> Vector3i:
	var up := ceili((_height(row) + 32) * 16 - 0.01)
	var low := _ground(row) - 0.1
	var code := (floori(low * 40 + 0.5) if absf(low) < 5 else signi(roundi(low)) * 200 + floori((low - signf(low) * 5) * 2)) + 256
	return Vector3i(up / 16 * 4 + dark % 4, up % 16 * 16 + code % 16, code / 16 * 8 + dark / 4)
