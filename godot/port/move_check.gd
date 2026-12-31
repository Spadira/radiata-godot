extends SceneTree
## Which drawn parts of a room really move: godot --headless -s port/move_check.gd -- ROOM [EVENT NUMBER to kick]


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## Watches 90 pictures and prints the parts that moved (metres and turn together).
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var field := PortField.new()
	field.state.clock = 12 * PortState.HOUR
	root.add_child(field)
	field.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new(OS.get_user_data_dir().path_join("no mods"), true), args[0], 1)
	for i in 60:
		await physics_frame
	field.state.flags[0] = 0
	field.room._know()
	if args.size() > 1:
		field.people.scripts.start(3, int(args[1]), 1)
		field.people.foot = true
		field.people.scripts.start(3, int(args[1]), 1)
	var first := {}
	var far := {}
	for i in 90:
		await process_frame
		for n in field.motion.parts:
			var node: Node3D = field.room._live[n][0] if field.room._live.has(n) else null
			if node:
				if not first.has(n):
					first[n] = node.global_transform
				var a: Transform3D = first[n]
				var b := node.global_transform
				far[n] = maxf(far.get(n, 0.0), maxf(a.origin.distance_to(b.origin), (a.basis.x - b.basis.x).length() + (a.basis.y - b.basis.y).length()))
	var out := []
	for n in far:
		if far[n] > 0.0001:
			out.append("%s %.3f" % [field.motion._names[n], far[n]])
	print("%d of %d drawn parts move: %s" % [out.size(), far.size(), out.slice(0, 40)])
	quit()
