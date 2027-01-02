extends SceneTree
## Parts that are only there from their front (facing.json, Models_CullAll 001f3da0): the front is that of the whole matrix of the part or of the one it hangs on, with its own second place and turn
## (Object_Matrix 001b3e40). Two rooms where the second turn decides, from the camera one enters with; then a part that moves, whose second turn has to come along.
## godot --headless -s port/facing_check.gd      FACING=file tries another facing.json; PICTURES=FOLDER, in a window: a picture of each room

const ROOMS := [["20b", 55, 1.0, "the dark cover before the entrance"], ["20b", 51, 0.0, "the walls of the entrance"], ["325", 11, 0.0, "the door between camera and room"]]      # room, node, how much of it is seen, what it is

var wrong := 0
var _cases := 0                    # and how many were tried


## Begins; rooms take some rounds to be there.
func _initialize() -> void:
	_run()


## The rooms, then the part that moves.
func _run() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var other := OS.get_environment("FACING")
	PortFacing._read(data)
	if other:
		PortFacing._all = JSON.parse_string(FileAccess.get_file_as_string(other))
	PortField.silent = true
	await process_frame
	for id: String in ["20b", "325"]:
		var field := PortField.new()
		field.state.clock = 12 * PortState.HOUR
		root.add_child(field)
		field.start(data, Mods.new("", true), id, 1)
		for i in 60:
			await physics_frame
		for x: Array in ROOMS:
			if x[0] == id:
				_tell("%s, node %d, %s" % [id, x[1], x[3]], field.facing.shares.get(x[1], 1.0), x[2])
		if OS.get_environment("PICTURES"):
			for i in 3:
				await process_frame
			root.get_texture().get_image().save_png("%s/%s.png" % [OS.get_environment("PICTURES"), id])
		field.queue_free()
		for i in 4:
			await process_frame
	_moves()
	print(preload("res://port/verdict.gd").line("facing_check", _cases, wrong))
	PortStock.clear()  # Standalone checks bypass main._exit_tree().
	quit(mini(wrong, 1))


## A part that looks along +z and has a second half turn: its front is seen from the side of +z. Once it is turned by the room's motion, from the other.
func _moves() -> void:
	var f := PortFacing.new()
	f._motion = PortMotion.new()
	var part := PortMotion.Part.new()
	var half := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	f._motion.parts[1] = part
	f._rows = [[1, PortFacing.FRONT, 1, half, half]]
	var eye := Transform3D(Basis.IDENTITY, Vector3(0, 0, 5))      # the game's z is -500 there
	part.world = Transform3D.IDENTITY
	f.look(eye, null)
	_tell("a moving part with a second half turn, from its front", f.shares.get(1, 1.0), 1.0)
	part.world = half
	f.look(eye, null)
	_tell("the same turned round", f.shares.get(1, 1.0), 0.0)


## One case: what is and what should be.
func _tell(what: String, found: float, should: float) -> void:
	_cases += 1
	if not is_equal_approx(found, should):
		wrong += 1
		print("WRONG  %s: %.2f of it is seen, should be %.2f" % [what, found, should])
