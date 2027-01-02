extends SceneTree
## Wind in a tube (wind_tube.gd), figures with nothing but particles, and orders to a weapon in somebody's hand:  --headless -s port/wind_tube_check.gd

var wrong := 0
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()


## The tree has to stand before anything can be played.
func _init() -> void:
	_go.call_deferred()


## The three parts one after the other, then how many were wrong.
func _go() -> void:
	_force()
	await _smoke()
	await _sword()
	print("wind_tube_check: %d WRONG" % wrong)
	PortStock.clear()
	quit(wrong)


## One comparison; says it either way.
func _tell(what: String, got: Variant, want: Variant) -> void:
	var right: bool = got == want
	wrong += int(not right)
	print("%s  %s: %s%s" % ["right" if right else "WRONG", what, str(got), "" if right else ", not %s" % str(want)])


## The push of figure 4283 (file 2279), worked out by hand from the numbers of the disc.
func _force() -> void:
	var t := PortWindTube.open(data, "2279")
	t.step(1, 12, Transform3D.IDENTITY)
	var middle := t._back.affine_inverse().origin
	var way := t._way
	_tell("strength in the middle, least and most", [roundi(t.force(middle, 0).length()), roundi(t.force(middle, 1).length())], [250, 260])
	_tell("half of it 3000 away along the tube, on both sides", [roundi(t.force(middle + way * 3000, 0).length()), roundi(t.force(middle - way * 3000, 0).length())], [125, 125])
	var side := way.cross(Vector3.UP).normalized()
	_tell("inside and outside of the radius", [t.force(middle + side * 299, 0).length() > 200, t.force(middle + side * 301, 0).length()], [true, 0.0])
	_tell("it blows level, to the front of the figure", [way.z > 0.99, absf(way.y) < 0.06], [true, true])
	t.step(1, 168, Transform3D.IDENTITY)
	_tell("at the end of the movement only the random part", [roundi(t.force(middle, 0).length()), roundi(t.force(middle, 1).length())], [0, 10])
	_tell("one blows", PortWindTube.all().size(), 1)
	t = null
	_tell("none once nobody holds it", PortWindTube.all().size(), 0)


## A field in this room.
func _field(room: String) -> PortField:
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), room, 1)
	field.people.show_figures = true
	await process_frame
	return field


## Plays a scene, a button now and then; each: asked every round, true = enough.
func _play(field: PortField, file: int, number: int, each: Callable) -> bool:
	field.people.play_scene(file, number)                 # first it brings whom it needs
	var again := true
	for i in 12000:
		if not field.people.scripts.running(1, -1):
			if not again:
				return false
			again = false
			field.people.play_scene(file, number, false)
		field._talk = i % 20 == 0
		field._kick = i % 600 == 0
		field._physics_process(1 / 60.0)
		if i % 60 == 0:
			await process_frame
		if each.call(i):
			return true
	return false


## 659:1: the smoke 4283 is there and blows.
func _smoke() -> void:
	var field := await _field("187")
	var seen := [false, 0.0]
	await _play(field, 659, 1, func(_i: int) -> bool:
		var one: PortPeople.One = field.people.ones.get(4283)
		if one and one.actor and one.actor.wind:
			seen[0] = one.actor.figure != null
			seen[1] = maxf(seen[1], one.actor.wind.values[0])
		return seen[1] > 200)
	_tell("659:1: figure 4283 is made, and its wind blows", [seen[0], seen[1] > 200], [true, true])
	field.queue_free()
	await process_frame


## 416:16: Valkyrie's sword is away until line 17 and then there.
func _sword() -> void:
	var field := await _field("266")
	field.people.play_scene(800, 2, false)                 # everybody gets what he has, as in a new game
	for i in 600:
		field._physics_process(1 / 60.0)
		if not field.people.scripts.running(1, -1):
			break
	var seen := {}
	var after := [0]                                       # rounds since line 18: it comes back over 60
	await _play(field, 416, 16, func(_i: int) -> bool:
		var w := field.people._weapon_of_number(3185)
		var line: int = field.people.message.line
		if w and line >= 0:
			seen[line] = w.clear * float(w.shown)      # solid is not enough: hidden as well it is not seen
		after[0] += int(line >= 18)
		return after[0] > 90)
	_tell("416:16: her sword at lines 5, 15 and 18", [seen.get(5), seen.get(15), seen.get(18)], [0.0, 0.0, 1.0])
	field.queue_free()
	await process_frame
