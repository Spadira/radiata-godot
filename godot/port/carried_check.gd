extends SceneTree
## Is what people hold and wear really there to be seen?  --headless -s port/carried_check.gd
## Everybody with a weapon in a fight and in a room, Jack with every weapon there is, the double of a volty film, the live picture beside a text: each thing hangs at a hand,
## is visible in the tree, is not faded, and all its surfaces have a picture. It is gone only while an order takes it away. Then the bodies: hair, bags, bows, lanterns are
## parts of the figure; whichever of them is not drawn must be hidden by a table of parts or by a track of its movement.
## Nothing is drawn here, so whether something covers it is not seen.

const ROOM := "266"                # any room will do
const ALL_GET := [800, 2]          # the scene in which everybody gets what he has, as in a new game
const TOGETHER := 20               # so many fighters at once
const LAMPS := {207: "a lantern"}  # who carries one about

var wrong := 0                     # faults
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
var field: PortField
var mods := Mods.new("", false)
var held: Dictionary               # thing -> [figure, second figure, part it hangs on]
var hidden := {}                   # why parts of bodies are not drawn -> how many


## The tree has to stand first.
func _init() -> void:
	_go.call_deferred()


## All parts, one after the other.
func _go() -> void:
	held = PortKnown.json(data.path_join("battle/held.json"))
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, mods, ROOM, 1)
	field.people.show_figures = true
	field.people.play_scene(ALL_GET[0], ALL_GET[1], false)
	for i in 600:
		field._physics_process(1 / 60.0)
		if not field.people.scripts.running(1, -1):
			break
	var who := field.state.worn.keys().filter(func(n: int) -> bool: return n < PortRecords.PEOPLE and field.state.worn_by(n).any(func(t: int) -> bool: return held.has(str(t))))
	who.sort()
	_tell("people who own something that is held", who.size() > 100, true)
	_jack()
	_in_fights(who)
	_in_rooms(who)
	_creatures()
	print("parts of bodies that are not drawn, and why: ", hidden)
	print("carried_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One comparison; says it either way.
func _tell(what: String, got: Variant, want: Variant) -> void:
	var right: bool = got == want
	wrong += int(not right)
	print("%s  %s: %s%s" % ["right" if right else "WRONG", what, str(got).left(600), "" if right else ", not %s" % str(want)])


## Why this mesh is not to be seen; "" = it is.
func _unseen(o: Node3D) -> String:
	if not o.is_visible_in_tree():
		return "not visible"
	for m: MeshInstance3D in o.find_children("*", "MeshInstance3D", true, false) + ([o] if o is MeshInstance3D else []):
		if not m.layers or not m.mesh or not m.mesh.get_surface_count():
			return "nothing to draw"
		for s in m.mesh.get_surface_count():
			var how := m.get_active_material(s) as ShaderMaterial
			if not how or not how.get_shader_parameter("picture") is Texture2D:
				return "surface %d has no picture" % s
			var tint: Variant = how.get_shader_parameter("tint")
			if tint != null and tint.w <= 0:
				return "surface %d is faded away" % s
	return ""


## Why none of the things somebody holds can be seen, one entry each; [] = all are there. many: how many he should have.
func _missing(arms: PortWeapons, who: PortActor, many: int) -> Array:
	var out := []
	if not arms or arms._arms.size() != many:
		return ["%d things in place of %d" % [arms._arms.size() if arms else 0, many]]
	for a: Array in arms._arms:
		var figure: Person = a[0]
		if figure._solid >> 24 < 64:
			out.append("faded to %d of 64" % (figure._solid >> 24))
		var drawn := 0
		for i: int in figure._meshes:
			if figure.casters.has(i):
				continue
			var why := _unseen(figure._meshes[i])
			drawn += int(not why)
			if why and not (a[2] and a[2]._colour.get(i, a[2]._tint.get(i, Vector4.ONE)).w <= 0):      # its own movement may hide a part of it
				out.append(why)
		if not drawn:
			out.append("no part of it is drawn")
		if figure.global_transform.origin.distance_to(who._is[a[1]].origin) > 0.001:
			out.append("not at the part it hangs on")
		if absf(figure.transform.basis.determinant()) < 1e-6:
			out.append("shrunk to nothing")
		var names: Array = (who.figure if who.figure else field.figure).info["nodes"]      # the body of the leader in a room is the field's
		var up: int = a[1]
		while up >= 0 and not str(names[up]).ends_with("Hand"):
			up = who.moves.parent[up]
		if up < 0:
			out.append("%s belongs to no hand" % names[a[1]])
	return out


## How many of these things are figures that find their part on somebody.
func _fitting(things: Array, moves: PortMoves) -> int:
	return things.filter(func(n: int) -> bool: return held.has(str(n)) and moves.numbered(held[str(n)][2]) >= 0 and PortPeople.figure_of(data, int(held[str(n)][0]), 1) != "").size()


## Jack with every weapon that has a figure and a part on him, one after the other; and the orders that take it away.
func _jack() -> void:
	var bad := {}
	var tried := 0
	var others := 0
	field.jack.note(true)
	for t: String in held:
		if not _fitting([int(t)], field.jack.moves):
			others += 1
			continue
		tried += 1
		var arms := PortWeapons.open(data, mods, [int(t)], field.jack.moves)
		root.add_child(arms)
		arms.show_with(field.jack, 1)
		var why := _missing(arms, field.jack, 1)
		if why:
			bad[t] = why
		arms.free()
	_tell("Jack with %d weapons, %d have no place on him; not seen" % [tried, others], bad, {})
	var one := PortWeapons.open(data, mods, [held.keys().filter(func(t: String) -> bool: return _fitting([int(t)], field.jack.moves) == 1)[0].to_int()], field.jack.moves)
	root.add_child(one)
	var seen := func() -> bool:
		one.show_with(field.jack, 1)
		return _missing(one, field.jack, 1).is_empty()
	var got := []
	for order: Array in [[one.weapon, "shown", false], [one.weapon, "clear", 0.0], [field.jack, "shown", false], [field.jack, "clear", 0.0], [field.jack, "seen", 0.0]]:
		var was: Variant = order[0].get(order[1])
		order[0].set(order[1], order[2])
		got.append(seen.call())
		order[0].set(order[1], was)
		got.append(seen.call())
	_tell("weapon hidden, faded, Jack hidden, faded, in the camera's way: seen meanwhile and afterwards", got, [false, true, false, true, false, true, false, true, false, true])
	one.free()


## Why parts of a body are not drawn: notes the reason, or gives back those without one.
func _body(a: PortActor) -> Array:
	var out := []
	for i: int in a.figure._meshes:
		if a.figure.casters.has(i):
			continue
		var why := _unseen(a.figure._meshes[i])
		if not why:
			continue
		var because := ""
		if a.parts and a.parts.tone(i)[0] <= 0:
			because = "table of parts"
		elif a.own and (a.own._colour.get(i, Vector4.ONE).w <= 0 or a.own._tint.get(i, Vector4.ONE).w <= 0):
			because = "track of a movement"
		if because:
			hidden[because] = hidden.get(because, 0) + 1
		else:
			out.append("%s %s" % [a.figure.info["nodes"][i], why])
	return out


## Everybody in fights, with what he holds, and the same things on his double in a film and in his live picture.
func _in_fights(who: Array) -> void:
	var bad := {}
	var bodies := {}
	var doubles := {}
	var pictures := {}
	var things := 0
	var walk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	for from in range(0, who.size(), TOGETHER):
		var f := PortFight.new(data)
		root.add_child(f)
		var order := who.slice(from, from + TOGETHER).map(func(n: int) -> Dictionary: return {who = n, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]})
		f.begin(data, mods, PortGround.open(walk), order, [], 0, {}, true, field.state)
		f.show_between(1)
		var film := PortFilm.new()
		film.fight = f
		film.data = data
		film.mods = mods
		film.ground = f._ground
		film.room = 0x142
		root.add_child(film)
		for o in f.fighters:
			var many := _fitting(field.state.worn_by(o.id), o.actor.moves)
			things += many
			var why := _missing(o.arms, o.actor, many)
			if why:
				bad[o.id] = why
			why = _body(o.actor)
			if why:
				bodies[o.id] = why
			var id := film._double(o.id)
			var a: PortActor = film.ones[id].actor
			var arms: PortWeapons = film._extras[id].arms
			a.note(true)
			arms.show_with(a, 1)
			if arms.visible:
				doubles[o.id] = ["seen before the script shows him"]
			a.shown = true
			arms.show_with(a, 1)
			why = _missing(arms, a, many)
			if why:
				doubles[o.id] = why
			var picture := o.arms.again(o.actor.moves)
			root.add_child(picture)
			picture.show_like(o.arms, o.actor, 1, null)
			why = _missing(picture, o.actor, many)
			if why:
				pictures[o.id] = why
			picture.free()
		film.free()
		f.free()
	_tell("%d people in fights hold %d things; not seen" % [who.size(), things], bad, {})
	_tell("the same on their doubles in films", doubles, {})
	_tell("and in live pictures", pictures, {})
	_tell("parts of their bodies that nothing hides, and yet they are not drawn", bodies, {})


## The same people in a room, when a script lets what they own be seen (command 1a).
func _in_rooms(who: Array) -> void:
	var people := field.people
	var bad := {}
	var bodies := {}
	for n: int in who + LAMPS.keys():
		var one := people._bring(n, 255)
		if not one or not one.actor:
			bad[n] = ["he does not come"]
			continue
		people._switch_worn(n, 0, 0, 2)
		var a := one.actor
		a.shown = true
		a.note(true)
		a.show_between(1)
		people._show_worn(one, 1)
		var many := _fitting(field.state.worn_by(n), a.moves)
		var why := _missing(one.arms, a, many) if many else []
		if why:
			bad[n] = why
		why = _body(a) if a.figure else ["no figure"] if one != people.led else []      # the leader's is drawn by the field
		if why:
			bodies[n] = why
	_tell("in a room; not seen", bad, {})
	_tell("parts of their bodies there", bodies, {})


## Creatures and guards: what they carry is part of their figure.
func _creatures() -> void:
	var bodies := {}
	var many := 0
	for t: String in PortKnown.json(data.path_join("battle/creatures.json")):
		var file := PortPeople.figure_of(data, int(t), 1)
		var figure := Person.open(data, file, mods) if file else null
		if not figure:
			continue
		many += 1
		root.add_child(figure)
		var a := PortActor.new()
		a.id = int(t)
		a.moves = PortMoves.open(data, file)
		a.figure = figure
		a.own = PortOwn.open(data, file, figure)
		a.parts = PortParts.open(data, file, figure)
		a.on_ground = false
		a.shown = true
		a.usual(1)
		a.note(true)
		a.show_between(1)
		a.dye(figure)
		var why := _body(a)
		if why:
			bodies[int(t)] = why
		figure.free()
	_tell("%d creatures; parts that nothing hides, and yet they are not drawn" % many, bodies, {})
