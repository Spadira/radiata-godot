extends SceneTree
## The turn that lies in a movement goes to the one who makes it, if the order says so (bit 2 of command 23; Player_Advance, Actor_ApplyWay). Else nobody turns.
## Movement 56 of set 1084_2_1 turns him by half a circle. Looked at: his heading behind it, and that the figure looks the same way in the round before and behind
## the change to standing: it must not snap back. -s port/turn_check.gd

const FIGURE := "1084"
const MOVE := 56
const CLOSE := 0.35                        # radians: what the glide of one round may change


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Which way the hips look in the room, in Godot's radians.
func _hips(a: PortActor) -> float:
	var all := a.moves.matrices(a.at, a.heading)
	var b: Basis = all[a.moves.numbered("Bip01")].basis
	return atan2(b.z.x, b.z.z)


## The movement twice, with the order and without: how far he turns, and how far the hips jump when he stands again.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var wrong := 0
	for turning: bool in [true, false]:
		var a := PortActor.new()
		a.id = 1084
		a.shown = true
		a.on_ground = false
		a.moves = PortMoves.open(data, FIGURE)
		a.moves.add(data, 1, FIGURE + "_2_1")
		a.usual(1)
		a.live()
		var before := a.heading
		a.play(PortMoves.SET + MOVE, 0, 0, 0, true, true, turning)
		var rounds := 0
		while not a.moves.ended and rounds < 1000:
			a.live()
			rounds += 1
		a.moves.pose()
		var last := _hips(a)
		var made := absf(wrapf(a.heading - before, -PI, PI))
		a.usual(1)
		a.moves.begin(PortActor.STAND)
		a.moves.pose()
		var jump := absf(wrapf(_hips(a) - last, -PI, PI))
		print("%s the turn: %d rounds, turned by %.0f degrees, the hips jump by %.0f at the change to standing" % ["with" if turning else "without", rounds, rad_to_deg(made), rad_to_deg(jump)])
		wrong += int(absf(made - (PI if turning else 0.0)) > 0.05) + int(jump > CLOSE)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
