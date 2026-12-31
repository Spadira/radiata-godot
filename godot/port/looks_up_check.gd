extends SceneTree
## Command 2d at somebody with bit 6: the body turns up or down towards him, without the bit it stays upright (Turner_Target 0029ea00, Angles_LookAt 001eaee0). Point 1562.
## Run: --headless -s port/looks_up_check.gd

const LEADER := 0x26ac             # as the scripts name him

var wrong := 0                     # faults


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## A line of the answer: right, or WRONG and counted.
func _say(what: String, here: float, due: float) -> void:
	var good := absf(wrapf(here - due, -PI, PI)) < 0.02
	wrong += int(not good)
	print("%s  %s: %.3f, should be %.3f" % ["right" if good else "WRONG", what, here, due])


## A person and a creature, 300 beside the leader and 300 above or below him. Heights grow downwards, and a lean above 0 looks up (dy = his place - own place, x = atan2(-dy, how far)).
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://looks_up_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var f := PortField.new()
	root.add_child(f)
	f.start(data, Mods.new(data.path_join("../mods"), false), "a9", 1)
	f.set_physics_process(false)
	f.set_process(false)
	var r := PortScripts.Run.new()
	var he: PortActor
	for one: PortPeople.One in f.people.ones.values():
		if one.actor and one.id > 1 and one.id < 1000 and not one.actor is PortBeast:
			he = one.actor
			break
	if not he:
		print("WRONG  nobody to try it with")
		OS.kill(OS.get_process_id())
	for lower: float in [300.0, -300.0]:                 # he stands so much lower than the leader
		he.at = f.jack.at + Vector3(300, lower, 0)
		f.people._look(he, 2, PackedInt64Array([0x100c1, 0, 0, LEADER]), r)
		_say("a person at once, %d lower" % lower, he._tilt_to.x, atan2(lower, 300))
		f.people._look(he, 2, PackedInt64Array([0xffff00d1, 0, 0, LEADER]), r)
		he.at.y = f.jack.at.y + lower / 2                  # he moves meanwhile
		he.look_on()
		_say("a person who keeps looking", he._tilt_to.x, atan2(lower / 2, 300))
		f.people._look(he, 2, PackedInt64Array([0x10081, 0, LEADER]), r)
		_say("without the bit", he._tilt_to.x, 0)
		var beast := PortBeast.new()
		beast.free = true
		beast.at = f.jack.at + Vector3(300, lower, 0)
		f.people._look(beast, 2, PackedInt64Array([0x101c1, 0, 0, 0, LEADER]), r)
		_say("a creature, up or down", beast.lean.x, atan2(lower, 300))
		_say("a creature, heading", beast.heading, -PI / 2)
		f.people._look(beast, 2, PackedInt64Array([0x10081, 0, LEADER]), r)
		_say("a creature without the bit", beast.lean.x, 0)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
