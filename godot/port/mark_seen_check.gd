extends SceneTree
## Parts of figures of attacks that no movement names are seen, unless the model file hides them (mark.gd, tools/export_mark_seen.py).
## godot --headless -s port/mark_seen_check.gd      PORT_MARK_SEEN=file tries another list; PIC=folder with a window saves a picture of each

const ALL := {"2037": [2, ["lightjavelin01"]], "2094": [1, ["needle01", "needle02"]], "2236": [1, ["needle01", "needle02"]], "2065": [2, ["Trace", "WindScroll01"]], "2106": [2, ["WindScroll05"]],
	"2015": [2, ["lightarrow01", "light_bow01"]], "2082": [1, ["hanamizu01"]], "2197": [1, ["cage01"]], "2229": [1, ["Point01"]]}      # file -> movement, parts it does not name
const HIDDEN := {"2065": [1, "Trace"], "2266": [1, "TailDummyC"]}      # what stays unseen: no movement and nothing else shows it
const AFTER := {"2106": [1, 2, ["WindScroll01"], ["WindScroll02", "WindScroll05"]], "2107": [1, 2, [], ["light_ring01", "light_point01"]], "2109": [1, 2, [], ["light_ring01"]], "2037": [1, 2, ["lightjavelin01"], []],
	"1999": [1, 2, [], ["shock01"]], "2007": [1, 2, [], ["Ghost02"]], "2233": [1, 2, ["shockwave01"], []]}      # file -> movement gone through to its end, the one behind it, parts seen then and parts not
const FILMS := {"2137": ["FireLine"], "2179": ["Plane02"], "2201": ["傘"], "2196": ["light_ring01", "LineWaveB"], "2203": ["ken_uv01"], "2204": ["LineWaveB"], "2206": ["Cylinder01"], "2210": ["ken_uv02"]}      # of volty films, movement 1
const ROUNDS := 8
const LONGEST := 1000              # rounds a movement may last here

var data := ProjectSettings.globalize_path("res://").path_join("../data")
var wrong := 0


## The tree has to stand first.
func _initialize() -> void:
	_run.call_deferred()


## Each of them after a few rounds of its movement.
func _run() -> void:
	var pic := OS.get_environment("PIC")
	var camera := Camera3D.new()
	root.add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.6, 0.6, 0)
	root.add_child(sun)
	for file: String in ALL:
		var m := await _one(file, ALL[file][0], camera, pic)
		if m:
			tell("%s, movement %d: these are seen" % [file, ALL[file][0]], (ALL[file][1] as Array).filter(func(n: String) -> bool: return _seen(m, n)), ALL[file][1])
			_dispose(m)
	for file: String in HIDDEN:
		var m := await _one(file, HIDDEN[file][0], camera, "")
		if m:
			tell("%s, movement %d: %s is not" % [file, HIDDEN[file][0], HIDDEN[file][1]], _seen(m, HIDDEN[file][1]), false)
			_dispose(m)
	for file: String in FILMS:
		var m := await _one(file, 1, camera, pic)
		if m:
			tell("%s, of a film: these are seen" % file, FILMS[file].filter(func(n: String) -> bool: return _seen(m, n)), FILMS[file])
			_dispose(m)
	for file: String in AFTER:
		var x: Array = AFTER[file]
		var m := await _one(file, x[1], camera, "", x[0])
		if m:
			tell("%s, movement %d behind %d: these are seen" % [file, x[1], x[0]], (x[2] + x[3]).filter(func(n: String) -> bool: return _seen(m, n)), x[2])
			m.begin_new()
			m.play(x[1])
			m.step()
			m.show_between(1.0, Basis.IDENTITY)
			tell("%s as good as new: nothing is left of the movement before" % file, m._kept, {})
			_dispose(m)
	_glides()
	print("%d WRONG" % wrong)
	PortStock.clear()
	await process_frame
	quit(wrong)


## The mark on the target turns from yellow to red within the six rounds of its glide, not at once (Motion_GlideFromHere).
func _glides() -> void:
	var m := PortMark.open(data, Mods.new("", false), "2031")
	root.add_child(m)
	m.play(1)
	m.step()
	m.play(2, 6)
	var i := m._names.find("center")
	var seen := []
	for n in 7:
		seen.append(snappedf(m._colour_of(i, m._parts[2][i], maxf(m._moves.time, 0)).y, 0.01))
		m.step()
	tell("the green of the mark on the target, round by round of its glide", seen, [0.9, 0.87, 0.79, 0.68, 0.54, 0.41, 0.3])      # a curved track: soft at the start, and with the slope of its first key at the end
	_dispose(m)


## Says what came out and what should have.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = str(got) == str(should)
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## The figure some rounds into its movement, behind another one if there is one before; null and a fault when it is not there.
func _one(file: String, movement: int, camera: Camera3D, pic: String, before := 0) -> PortMark:
	var m := PortMark.open(data, Mods.new("", false), file)
	if not m:
		tell(file + " can be opened", false, true)
		return null
	root.add_child(m)
	m.holds = true
	if before:
		m.play(before)
		for i in LONGEST:
			if m._moves.ended:
				break
			m.step()
	m.play(movement)
	for i in ROUNDS:
		m.step()
	m.show_between(1.0, Basis.IDENTITY)
	if pic:
		camera.position = Vector3(1.5, 1.2, 3.5)
		camera.look_at(Vector3(0, 0.3, 0))
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(pic.path_join("seen_%s.png" % file))
	return m


## Is this mesh of it drawn?
func _seen(m: PortMark, part: String) -> bool:
	var i := m._names.find(part)
	return m._figure._meshes.has(i) and (m._figure._meshes[i] as Node3D).visible


## Release mesh references while their materials still exist in the dummy renderer.
func _dispose(m: PortMark) -> void:
	if DisplayServer.get_name() == "headless":
		for node in m.find_children("*", "MeshInstance3D", true, false):
			node.mesh = null
	m.free()
