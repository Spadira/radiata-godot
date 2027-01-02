extends SceneTree
## Point 834: a source of particles that a script has hidden gives out nothing, and goes on when it is shown (EmitterInModel_Update, Model_SetOpacityOf).
##   Godot --rendering-driver opengl3 --path godot -s port/hidden_sparks_check.gd      needs a window: a headless Godot makes no particles

const ROOMS := {"2f2": ["EVA_NOTE"], "18a": ["EVA_bl01", "EVA_bl08"], "285": ["EVA_cover01"], "310": ["EVA_rouya01X"], "42": ["EVA_tent03x"], "2f9": ["EVA_hikari01"]}      # room -> parts its script 0 hides

var _wrong := 0


## Begins; the field needs a frame first.
func _initialize() -> void:
	_go.call_deferred()


## One comparison.
func tell(what: String, is_so: Variant, should: Variant) -> void:
	_wrong += int(is_so != should)
	print("%s  %s: %s%s" % ["right" if is_so == should else "WRONG", what, is_so, "" if is_so == should else ", should be %s" % should])


## How many particles of a store live now.
static func living(t: PortParticles.Store) -> int:
	var n := 0
	for e in t.ends:
		n += int(e > t.now)
	return n


## All rooms, then the gramophone shown.
func _go() -> void:
	if DisplayServer.get_name() == "headless":
		print("hidden_sparks_check needs a window")
		quit(1)
		return
	PortField.silent = true
	var f := PortField.new()
	root.add_child(f)
	f.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", false), "a3", 1)
	f.set_physics_process(false)
	for id: String in ROOMS:
		f.enter(id, 1)
		for i in 200:
			f.particles.step()
			f._look_of_room()
		var hidden := {}
		for n in f.people._tree.size():
			if ROOMS[id].any(func(x: String) -> bool: return str(f.people._tree[n][0]).begins_with(x)) or hidden.has(int(f.people._tree[n][1])):
				hidden[n] = true
		var off := 0
		var born := 0
		var others := 0
		for s: PortParticles.Source in f.particles.sources.values():
			if s.store and s.store.row == s.row:
				if hidden.has(s.node):
					off += 1
					born += living(s.store)
				else:
					others += living(s.store)
		tell("%s: hidden stores, particles in them" % id, [off > 0, born], [true, 0])
		print("       %d hidden, %d particles in the others" % [off, others])
	f.enter("2f2", 1)
	f.people.show_part("EVA_NOTE", false, 1.0)
	f._look_of_room()
	var came := false
	for i in 1200:                                        # when a note comes is chance
		f.particles.step()
		came = f.particles.sources.values().any(func(s: PortParticles.Source) -> bool: return s.row["name"] == "EVA_NOTE" and living(s.store) > 0)
		if came:
			break
	tell("notes come once the gramophone plays", came, true)
	print("hidden_sparks_check: %d WRONG" % _wrong)
	PortStock.clear()
	quit(int(_wrong > 0))
