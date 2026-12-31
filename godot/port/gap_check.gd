extends SceneTree
## Command d4 of the films (Actor_Gap 203bed90, Target_Gap 203bebf0): put as far apart as it answers, two bodies are as far apart as it was told. Point 1564.
## Against a round creature and long ones, from the front and from the side.  Run: --headless -s port/gap_check.gd

const FOES := [1020, 1001, 1018]   # a wolf's size, a long one, a very long one
const APART := 200.0               # what the film asks for
const NEAR := 15.0                 # both breathe meanwhile

var wrong := 0                     # faults


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Each creature in a fight of its own.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://gap_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	for foe: int in FOES:
		await _one(data, foe)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Jack before one creature and beside it.
func _one(data: String, foe: int) -> void:
	var field := PortField.new()
	field.fights = true
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	var order := [{who = 1, copy = 0, words = [0, 20, 0]}, {who = foe, copy = 0, words = [160, 20, 1]}]
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = order}
	field.people.days.fighting = true
	while not field.fight:
		await process_frame
	var both: Array[PortFighter] = []
	for f in field.fight.fighters:
		f.actor.brain = null
		both.append(f.actor)
	for i in 90:
		await physics_frame
	var jack := both[0] if both[0].id == 1 else both[1]
	var other := both[1] if both[0].id == 1 else both[0]
	var film := PortFilm.new()
	film.bodies = field.people.bodies
	for side: float in [0.0, PI / 2]:
		var far := 0.0
		for i in 3:                                          # the nearest point wanders a little with the place
			far = APART + film._halves(jack, other)
			var way := Vector3.BACK.rotated(Vector3.UP, other.heading + side)
			jack.at = film._middle_of(other) + way * far
			jack.at.y = other.at.y
			jack.heading = atan2(-way.x, -way.z)
			await physics_frame
			await physics_frame
		var s: Vector3 = jack.blows.nearest(jack, PortBlows.IS_HIT, film._middle_of(other))[0]
		var t: Vector3 = other.blows.nearest(other, PortBlows.IS_HIT, film._middle_of(jack))[0]
		var here := Vector2(s.x - t.x, s.z - t.z).length()
		var good := absf(here - APART) < NEAR
		wrong += int(not good)
		print("%s  %d from %s: bodies %.0f apart, should be %.0f; middles %.0f, by the radii it was %.0f" % ["right" if good else "WRONG", foe, "the side" if side else "the front", here, APART, far, APART + jack.wide + other.wide])
	film.free()
	field.free()
