extends SceneTree
## Particles that need more than their own numbers (particles.gd). Needs a picture:
##   Godot --rendering-driver opengl3 --path godot -s port/particles_check.gd [-- FOLDER]      with FOLDER a picture of each figure is saved there
## Fires born on a mesh: something is born, on the mesh. Head start of kind 2: how far from its source a spark begins. Tails, the colour handed on at death.

const ON_MESH := ["f_1532", "f_1533", "f_1534", "f_1535", "f_1536", "f_1537", "f_1243", "f_1606", "f_2015", "f_2118", "f_2121", "f_2184", "f_2197", "f_2198", "f_2213", "f_2214", "f_2227", "f_2246", "f_2252", "f_2288", "100", "f0", "f8", "f9", "fa"]

var _wrong := 0
var _data := ""
var _camera: Camera3D


## Begins; the rest has to wait for pictures.
func _init() -> void:
	_go.call_deferred()


## One line for each thing that is not as it should be.
func _hold(right: bool, what: String) -> void:
	if not right:
		_wrong += 1
		print("WRONG: ", what)


## All of it. Without a screen there are no particles at all, so nothing could be said about them.
func _go() -> void:
	if DisplayServer.get_name() == "headless":
		print("particles_check: 1 WRONG: it needs a picture, so start it with --rendering-driver opengl3 and without --headless")
		quit(1)
		return
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.make_current()
	for name_: String in ON_MESH:
		await _on_mesh(name_)
	_head_start()
	_death()
	_balls()
	_leaves()
	_turns()
	_thinned()
	_held()
	_timed()
	_from_circle()
	print("particles_check: %d WRONG" % _wrong)
	quit()


## Those that end after so many turns of their pictures (ParticlesFadePic_StepPictures): 12 + 15 + 7 rounds twice, and 90 + 3 with the last one, which stays, once more.
func _turns() -> void:
	for x: Array in [["1d7", "P_awa03", [68, 56, 41]], ["f_2073", "P_bubble01", [96]]]:
		var p := PortParticles.open(_data, x[0], Mods.new("", true))
		for s: PortParticles.Source in p.sources.values():
			if s.store and s.row["name"] == x[1]:
				p.emit(s, 1)
				_hold(int(s.store.rows[11]) in x[2], "%s: %s lives %s rounds" % [x[0], x[1], s.store.rows[11]])
		p.free()


## Far away every second of the living ones is left out, whatever places they have (1463).
func _thinned() -> void:
	var t := PortParticles.Store.new()
	t.most = 9
	t.wide = 8
	t.now = 5
	t.every = 2
	t.rows.resize(9 * 32)
	t.ends.resize(9)
	for i in 9:
		t.ends[i] = 0.0 if i in [1, 2, 5] else 50.0
	PortParticles._thin_out(t)
	_hold([0, 3, 4, 6, 7, 8].map(func(i: int) -> float: return t.rows[i * 32 + 30]) == [0.0, 1.0, 0.0, 1.0, 0.0, 1.0], "of the living ones not every second is left out")
	t.every = 1
	PortParticles._thin_out(t)
	_hold(range(9).all(func(i: int) -> bool: return t.rows[i * 32 + 30] == 0), "near again some are still left out")


## The colour is held between 0 and 255 at the first step, not at birth (1462).
func _held() -> void:
	var many := 0
	for name_: String in ["f_2224", "f_2057", "f_1413", "f_2214", "f_2073"]:
		var p := PortParticles.open(_data, name_, Mods.new("", true))
		root.add_child(p)
		for s: PortParticles.Source in p.sources.values():
			if not s.store or int(s.row.get("work", 0)) <= 1:
				continue
			p.emit(s, 3)
			for i in mini(3, s.store.most):
				for k in 4:
					var o := i * s.store.wide * 4
					var after := s.store.rows[o + 12 + k] + s.store.rows[o + 16 + k] * PortParticles.STEP
					_hold(s.store.ends[i] <= 0 or after > -0.01 and after < 255.01, "%s: a colour is %s after its first step" % [name_, after])
					many += 1
		p.free()
	_hold(many > 40, "only %d colours were looked at" % many)


## A particle that calls others does so a whole period after its birth, not at once (1460).
func _timed() -> void:
	var seen := 0
	for name_: String in PortParticles._timed:
		if seen > 2:
			break
		var p := PortParticles.open(_data, name_, Mods.new("", true))
		root.add_child(p)
		for s: PortParticles.Source in p.sources.values():
			if not s.store or not s.store.calls or not p.sources.has(int(s.store.calls["node"])):
				continue
			var t := s.store
			var to: PortParticles.Store = p.sources[int(t.calls["node"])].store
			if not to or to == t or int(t.calls["count"]) < 1:
				continue
			t.now = 1
			p.emit(s, 1)
			var each := PortParticles.rounds_of(t.calls["every"])
			var first := -1
			for i in each + 3:
				to.now = t.now
				p._call_while_alive(t)
				if first < 0 and Array(to.ends).any(func(x: float) -> bool: return x > to.now):
					first = i + 1
				t.now += 1
			print("%s: calls every %d rounds, first in round %d, lives %s" % [name_, each, first, t.rows[11]])
			_hold(first == each or t.rows[11] < each, "%s: the first call comes in round %d, not %d" % [name_, first, each])
			seen += 1
		p.free()
	_hold(seen > 0, "nothing calls others")


## What a circling particle calls begins on its circle, 45 cm wide in effect 2124 (1850); a clock of 0.25 seconds takes 16 rounds, one of 0.1 takes 6.
func _from_circle() -> void:
	_hold(PortParticles.rounds_of(0.25) == 16 and PortParticles.rounds_of(0.1) == 6 and PortParticles.rounds_of(0.05) == 3, "rounds of a clock")
	var p := PortParticles.open(_data, "f_2124", Mods.new("", true))
	root.add_child(p)
	var s: PortParticles.Source = p.sources[2]
	var t := s.store
	t.now = 1
	p.emit(s, 1)
	var most := 0.0
	for i in 31:
		t.now = 1 + i
		var there: Vector3 = p._of_particle(t, 0, [1, 0, 0, 0], 1.0)["place"]
		var age := (t.now - t.rows[3]) / 60.0
		var angles := Vector2(t.rows[32] + t.rows[34] * age, t.rows[33] + t.rows[35] * age)          # nothing changes these speeds in this file
		var on := PortParticles._on_circle(angles, Vector3(t.rows[40], t.rows[41], t.rows[42]) + Vector3(t.rows[44], t.rows[45], t.rows[46]) * age)
		var straight := Vector3(t.rows[0], t.rows[1], t.rows[2]) + Vector3(t.rows[4], t.rows[5], t.rows[6]) * age + Vector3(t.rows[8], t.rows[9], t.rows[10]) * 0.5 * age * (age - 1 / 60.0)
		var begun := PortParticles._on_circle(Vector2(t.rows[32], t.rows[33]), Vector3(t.rows[40], t.rows[41], t.rows[42]))
		_hold(there.distance_to(t.home * (straight + on - begun)) < 0.1, "round %d: born %.1f cm off the circle" % [i, there.distance_to(t.home * (straight + on - begun))])
		most = maxf(most, there.distance_to(t.home * straight))
	print("f_2124: born up to %.0f cm from the straight way" % most)
	_hold(most > 20, "f_2124: does not circle")
	p.free()


## Leaves tilt all alike, at the speed that should have been the random part (Emitter_SetKind6SecondRandom).
func _leaves() -> void:
	var p := PortParticles.open(_data, "f_2057", Mods.new("", true))
	root.add_child(p)
	for s: PortParticles.Source in p.sources.values():
		if s.store and int(s.row["drawn"]) == 6:
			p.emit(s, 5)
			for i in 5:
				_hold(is_equal_approx(s.store.rows[i * s.store.wide * 4 + 28], 8.726637), "leaf %d tilts at %s" % [i, s.store.rows[i * s.store.wide * 4 + 28]])
	p.free()


## Balls that particles bounce off: the rule by hand, then the Ogre's poison and effect 2214, whose particles never lie inside a ball at the end of a round and do not circle.
func _balls() -> void:
	var b := PortParticles.Ball.new()
	b.radius = 100
	b.friction = 0.35
	b.bounce = 0.5
	var at: Array[Vector3] = [Vector3(0, 10, 0)]
	var one: Array[PortParticles.Ball] = [b]
	_hold(PortParticles.bounced(Vector3(0, -120, 0), Vector3(0, -95, 0), Vector3(20, 300, 0), at, one) == [], "outside of the ball something is thrown back")
	var after := PortParticles.bounced(Vector3(0, -95, 0), Vector3(0, -85, 0), Vector3(20, 300, 0), at, one)
	_hold(after.size() == 2 and after[0].is_equal_approx(Vector3(0, -90, 0)) and after[1].is_equal_approx(Vector3(13, -97.5, 0)), "a bounce: %s" % [after])
	b.speed = Vector3(0, -40, 0)
	after = PortParticles.bounced(Vector3(0, -95, 0), Vector3(0, -85, 0), Vector3(20, 300, 0), at, one)
	_hold(after.size() == 2 and after[1].is_equal_approx(Vector3(13, -136.5, 0)), "a bounce off a ball that moves: %s" % [after])
	for name_: String in ["f_1413", "f_2214"]:
		var p := PortParticles.open(_data, name_, Mods.new("", true))
		root.add_child(p)
		var touched := 0
		var inside := 0
		var seen := 0
		for n in 240:
			p.step()
			for t in p.stores:
				if int(t.row["work"]) != 4:
					continue
				_hold(t.wide < 13, "%s: they circle" % name_)
				for i in t.most:
					if t.ends[i] < t.now:
						continue
					var is_: Vector3 = p._of_particle(t, i, [1, 0, 0, 0], 1)["place"]
					var near := INF
					for ball in p._balls:
						near = minf(near, is_.distance_to(ball.fixed.origin) - ball.radius)
					seen += 1
					inside += int(near < -0.5 and p._balls.size() == 1 or near < -40)
					touched += int(absf(near) < 0.01)
		print("%s: %d balls, %d places of particles, %d on a ball" % [name_, p._balls.size(), seen, touched])
		_hold(p._balls.size() == (2 if name_ == "f_1413" else 3), "%s: balls" % name_)
		_hold(seen > 100 and touched > 0 and inside == 0, "%s: %d places, %d on a ball, %d inside" % [name_, seen, touched, inside])
		p.queue_free()


## Sources of shape 11 in this file: 60 are born; each lies as far from a corner of the mesh as its ball and its lift allow.
func _on_mesh(name_: String) -> void:
	var p := PortParticles.open(_data, name_, Mods.new("", true))
	root.add_child(p)
	for s: PortParticles.Source in p.sources.values():
		if int(s.row["shape"]) != 11:
			continue
		var t := s.store
		t.now = 1
		t.ends.fill(0)                                       # another source may share the store
		for i in 60:
			p._calls = 0
			p.emit(s, 1)
		var born := 0
		var mesh: PortParticles.MeshShape = p._meshes[int(s.row["mesh_node"])]
		var corners := PackedVector3Array()
		for a in mesh.places:
			corners.append_array(a)
		var half := PortParticles._three(s.row["size_of_shape"])
		var free: float = half.length() + absf(s.row["off_mesh"]) + (PortParticles._three(s.row["speed"]).length() + PortParticles._three(s.row["speed_pm"]).length()) * s.row["ahead_s"] / 60 * t.home.basis.x.length() / mesh.fixed.basis.x.length() + 1
		for i in t.most:
			if t.ends[i] < t.now:
				continue
			born += 1
			var o := i * t.wide * 4
			var at: Vector3 = PortParticles._inverse(mesh.fixed) * (t.home * Vector3(t.rows[o], t.rows[o + 1], t.rows[o + 2]))
			var near := INF
			for c in corners:
				near = minf(near, c.distance_to(at))
			if near > free and int(s.row["way"]) != 7 and int(s.row["circles"]) == 0:
				_hold(false, "%s %s: born %.0f cm from the mesh, %.0f at most" % [name_, s.row["name"], near, free])
				break
		_hold(born == mini(60, t.most), "%s %s: %d of 60 born; store %d, ends %s" % [name_, s.row["name"], born, t.most, t.ends.slice(0, 5)])
	var args := OS.get_cmdline_user_args()
	if args and name_.begins_with("f_"):
		for i in 90:
			p.step()
		p.show_between(1)
		_camera.look_at_from_position(Vector3(4, 4, 7), Vector3(0, 1, 0))
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join(name_ + ".png"))
	p.queue_free()
	await process_frame


## The rays and sparks of a blow: moved on by their speed times the number, their tail so many cm from the middle.
func _head_start() -> void:
	var p := PortParticles.open(_data, "f_1997", Mods.new("", true))
	for s: PortParticles.Source in p.sources.values():
		if int(s.row["ahead"]) != 2:
			continue
		var t := s.store
		t.now = 1
		p.emit(s, 20)
		var least := INF
		var most := 0.0
		for i in mini(20, t.most):
			var o := i * t.wide * 4
			if t.ends[i] < t.now:
				continue
			var v := Vector3(t.rows[o + 4], t.rows[o + 5], t.rows[o + 6]).length()
			var ball := PortParticles._three(s.row["size_of_shape"]).length()
			var far := Vector3(t.rows[o], t.rows[o + 1], t.rows[o + 2]).length()
			_hold(absf(far - v * s.row["ahead_s"] / 60) <= ball + 1, "f_1997 %s begins at %.0f cm, its speed says %.0f" % [s.row["name"], far, v * s.row["ahead_s"] / 60])
			var laid := Vector3(t.rows[o + 32], t.rows[o + 33], t.rows[o + 34]).length()
			_hold(absf(laid - s.row["ahead_s"]) < 0.01, "f_1997 %s: its tail is laid at %.2f cm" % [s.row["name"], laid])
			least = minf(least, far)
			most = maxf(most, far)
		print("f_1997 %s begins %.0f to %.0f cm from the middle" % [s.row["name"], least, most])
	p.free()


## The firework: what bursts has the colour of what flew up.
func _death() -> void:
	var p := PortParticles.open(_data, "f_2224", Mods.new("", true))
	for s: PortParticles.Source in p.sources.values():
		if not int(s.row["at_death"]) or not int(s.row["death_gives"][3]):
			continue
		var t := s.store
		t.now = 1
		p.emit(s, 1)
		var to: PortParticles.Source = p.sources[int(s.row["death_node"])]
		to.store.now = 1
		t.now = t.ends[0]
		p._call_at_death(t, 0)
		var mine := Vector4(t.rows[12], t.rows[13], t.rows[14], 0) / 255
		var whole := PortParticles._four(to.row["colour"])
		var its := Vector4(to.store.rows[12], to.store.rows[13], to.store.rows[14], 0)
		print("firework ", mine * 255, " hands on, born with ", its)
		if int(to.row["colour_kind"]) == 0:
			_hold((its - Vector4(whole.x, whole.y, whole.z, 0) * mine).length() < 0.1, "f_2224: the colour is not handed on")
	p.free()
