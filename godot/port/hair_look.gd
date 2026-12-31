extends SceneTree
## Pictures of hair and cloth beside the original:  -s port/hair_look.gd -- RECORDING OUT [ROUND]   (not headless)
## For every figure of a recording (see hair_check.gd) three pictures of the same round, seen from behind and a little from the side:
## OUT_<n>_<figure>_o.png  every bone as the original had it
## OUT_<n>_<figure>_b.png  before: the bones of hair and cloth as the file has them
## OUT_<n>_<figure>_a.png  after: those bones as PortHair works them out from the first round on

const SIZE := Vector2i(320, 420)


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Takes the three pictures of every figure of the recording, in the round asked for.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var head: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0] + ".json"))
	var all := FileAccess.get_file_as_bytes(args[0] + ".bin").to_float32_array()
	var rounds := int(head["rounds"])
	var shown := clampi(int(args[2]), 1, rounds - 1) if args.size() > 2 else rounds - 1
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = SIZE
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var camera := Camera3D.new()
	var around := Environment.new()
	around.background_mode = Environment.BG_COLOR
	around.background_color = Color(0.32, 0.36, 0.4)
	camera.environment = around
	camera.fov = 30
	view.add_child(camera)
	root.add_child(view)
	RenderingServer.global_shader_parameter_set("light", Vector3.ONE)
	RenderingServer.global_shader_parameter_set("fog_curve", Vector2(1, 0))
	var none := Mods.new("", true)
	var number := 0
	for f: Dictionary in head["figures"]:
		number += 1
		var m := PortMoves.open(data, f["name"])
		var h := m.hair
		var figure := Person.open(data, f["name"], none)
		if not h or not figure:
			continue
		view.add_child(figure)
		var n := int(f["nodes"])
		var from := int(f["at"])
		var rest_turn := m.turn.duplicate()
		var rest_place := m.place.duplicate()
		h.pace = float(head["step"])
		h.damp = float(f["hairs"][0]["damp"])
		h._begun = true
		h._m = m
		for k in h.chains.size():
			var c := h.chains[k]
			var points: Array = f["hairs"][k]["points"]
			for i in points.size():
				var p: Array = points[i]
				c.at[i] = Vector3(p[0], p[1], p[2])
				c.was[i] = Vector3(p[3], p[4], p[5])
				c.speed[i] = Vector3(p[6], p[7], p[8])
				c.last[i] = Quaternion(p[9], p[10], p[11], p[12])
				c.normal[i] = Quaternion(p[13], p[14], p[15], p[16])
				c.goal[i] = Quaternion(p[17], p[18], p[19], p[20])
		var sets := {}
		for r in range(1, shown + 1):
			var at := from + r * n * 22
			for i in n:
				var o := at + i * 10
				var q := Quaternion(all[o + 3], all[o + 4], all[o + 5], all[o + 6])
				if absf(q.length_squared() - 1) > 0.01:      # no bone: a face, a mesh
					m.turn[i] = rest_turn[i]
					m.place[i] = rest_place[i]
					continue
				m.place[i] = Vector3(all[o], all[o + 1], all[o + 2])
				m.turn[i] = q.normalized()
				m.size[i] = Vector3(all[o + 7], all[o + 8], all[o + 9])
			var w := at + n * 10
			var stands := Transform3D(Basis(Vector3(all[w], all[w + 4], all[w + 8]), Vector3(all[w + 1], all[w + 5], all[w + 9]), Vector3(all[w + 2], all[w + 6], all[w + 10])), Vector3(all[w + 3], all[w + 7], all[w + 11]))
			if r == shown:
				sets["o"] = _places(m, stands)
			for b: int in h._bones:
				m.turn[b] = rest_turn[b]
			if r == shown:
				var kept := m.place.duplicate()
				for b: int in h._bones:
					m.place[b] = rest_place[b]
				sets["b"] = _places(m, stands)
				m.place = kept
			for k in h.chains.size():
				h.chains[k].stiff = f["hairs"][k]["stiff"][r]
				var goals: Array = f["hairs"][k]["goals"]
				if goals:
					for i in h.chains[k].bone.size():
						m.turn[h.chains[k].bone[i]] = Quaternion(goals[r][i * 4], goals[r][i * 4 + 1], goals[r][i * 4 + 2], goals[r][i * 4 + 3])
			if f.has("damps") and f["damps"][r] > h.damp:
				h.damp = f["damps"][r] + h.pace
			for node: int in h._bodies.keys() + h._walls.keys():
				var g := w + node * 12
				h.given[node] = Transform3D(Basis(Vector3(all[g], all[g + 4], all[g + 8]), Vector3(all[g + 1], all[g + 5], all[g + 9]), Vector3(all[g + 2], all[g + 6], all[g + 10])), Vector3(all[g + 3], all[g + 7], all[g + 11]))
			var by: Array = f["shifts"][r]
			if by[0] or by[1] or by[2]:
				h.shift(Vector3(by[0], by[1], by[2]))
			h._stood = Vector3.INF
			h._m = m                                     # give_back() has let go of them
			if head["seconds"][r] > 0:
				h.step_at(m, stands)
			if r == shown:
				sets["a"] = _places(m, stands)
			h.give_back()
		var o: Array[Transform3D] = sets["o"]
		var low := o[0].origin
		var high := o[0].origin
		for t: Transform3D in o:
			if t.origin.distance_to(o[0].origin) < 4:
				low = low.min(t.origin)
				high = high.max(t.origin)
		var middle := (low + high) / 2
		var back := (o[0].basis * Vector3(0.45, 0, 1)).normalized()      # people look towards -z
		var far := maxf((high - low).length(), 0.8) * 2.2            # metres: far enough for the whole of him
		camera.look_at_from_position(middle + Vector3(back.x, 0.12, back.z) * far, middle)
		figure.stand(sets["o"])                           # a few pictures for nothing: the first ones of a run still show the camera and the figure as they were made
		for i in 4:
			await process_frame
			await RenderingServer.frame_post_draw
		for which: String in ["o", "b", "a"]:
			figure.stand(sets[which])
			await process_frame
			await process_frame                            # the first picture after a figure is made still shows it as it was made
			await RenderingServer.frame_post_draw
			view.get_texture().get_image().save_png("%s_%d_%s_%s.png" % [args[1], number, f["name"], which])
		figure.free()
	print("pictures of ", number, " figures, round ", shown)
	quit()


## Every node in the room as Godot has it, from where it is under its parent as the game has it.
func _places(m: PortMoves, stands: Transform3D) -> Array[Transform3D]:
	var game: Array[Transform3D] = []
	var out: Array[Transform3D] = []
	for i in m.parent.size():
		var own := Transform3D(Basis(m.turn[i].inverse()).scaled_local(m.size[i]), m.place[i])
		game.append(stands if i == 0 else own if m.parent[i] < 0 else game[m.parent[i]] * own)
		var b := game[i].basis
		out.append(Transform3D(Basis(Vector3(b.x.x, -b.x.y, -b.x.z), Vector3(-b.y.x, b.y.y, b.y.z), Vector3(-b.z.x, b.z.y, b.z.z)), Vector3(game[i].origin.x, -game[i].origin.y, -game[i].origin.z) * 0.01))
	return out
