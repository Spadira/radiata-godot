extends SceneTree
## Lets Jack walk straight at somebody who stands: he must not get into them, and must get past when he walks at an angle.
## godot --headless -s port/bump_check.gd -- ROOM HOUR PERSON


## Who is led, without a figure. The game has an actor here, who can be hidden and walked through.
class Leader extends PortJack:
	var shown := true  # he is seen
	var bumps := true  # one bumps into him


## Three walks: straight at him, a little aside, far aside (radians); 150 rounds each. Prints how near they came.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	var state := PortState.new()
	var people := PortPeople.new()
	people.show_figures = false
	var jack := Leader.new()
	jack.moves = PortMoves.open(data, "1083")
	people.leader = jack
	jack.aside = people.leader_aside
	people.open(data, null, state)
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % args[0])))
	var ground := PortGround.open(info)
	for aside in [0.0, 0.25, 0.6]:
		state.clock = int(float(args[1]) * PortState.HOUR)
		people.begin_day()
		people.enter(args[0].hex_to_int(), ground, info)
		people.step()
		var one: PortPeople.One = people.ones.get(int(args[2]))
		if not one or not one.actor:
			print("aside %.2f: nobody %s in room %s at %s h" % [aside, args[2], args[0], args[1]])
			continue
		var a := one.actor
		var start := a.at
		var way := 0.0
		for i in 16:                                      # a free side to come from
			var off := Vector3(sin(i * PI / 8), 0, cos(i * PI / 8)) * 170
			ground.under(a.at + off)
			if ground.word >= 0 and not ground.word & 0x80:
				way = i * PI / 8 + PI
				jack.enter(ground, a.at + off, way)
				break
		var least := INF
		var free := 0
		for i in 150:
			jack.step(way + aside, 90)
			people.step()
			if a.bumps:                                      # a script may switch it off, as for somebody going through a door
				least = minf(least, Vector2(jack.at.x - a.at.x, jack.at.z - a.at.z).length())
			else:
				free += 1
		print("aside %.2f: nearest %.1f cm (both radii %.1f), he moved %.1f, Jack ends %s from him, %d rounds without bumping" % [aside, least, people.bodies.shapes[1]["radius"] + people.bodies.shapes[int(args[2])]["radius"], start.distance_to(a.at), (jack.at - a.at).snappedf(1), free])
	quit()
