extends SceneTree
## Does everything glow that a room has marked for it (mark 1000 of its entries, facing.json)? Every such room is entered like in the game, then the soft glow is asked what it knows.
##   Godot --headless --path godot -s port/glow_check.gd [-- ROOM,ROOM,..]

const EMPTY := {"6e": [50, 53]}    # room -> nodes that are marked but have not a single triangle on the disc: two spheres

var _wrong := 0  # rooms in which something marked is not known to the glow


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## All rooms with marked things, or those asked for.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var rooms: Dictionary = PortKnown.json(data.path_join("facing.json"))["rooms"]
	var args := OS.get_cmdline_user_args()
	var only := args[0].split(",") if args else PackedStringArray()
	var seen := 0  # rooms looked at
	var dark := 0  # rooms in which nothing glows at all
	PortField.silent = true
	for id: String in rooms:
		var marked: Array[int] = []  # numbers of the marked nodes
		for r: Array in rooms[id]:
			if int(r[1]) & PortFacing.GLOWS:
				marked.append(int(r[0]))
		if not marked or only and not id in only or not DirAccess.dir_exists_absolute(data.path_join("rooms/" + id)):
			continue
		var field := PortField.new()
		root.add_child(field)
		field.set_physics_process(false)
		if not field.start(data, Mods.new("", true), id, 1):
			_wrong += 1
			print("WRONG room %s cannot be entered" % id)
			field.free()
			continue
		seen += 1
		marked = marked.filter(func(n: int) -> bool: return not n in EMPTY.get(id, []))
		var lacks := marked.filter(func(n: int) -> bool: return not _glows(field, n))
		if lacks:
			_wrong += 1
			dark += int(lacks.size() == marked.size())
			print("WRONG room %s: %d of %d marked things do not glow: nodes %s" % [id, lacks.size(), marked.size(), lacks.slice(0, 8)])
		field.free()
		await process_frame
	print("%d rooms without any glow" % dark)
	print(preload("res://port/verdict.gd").line("glow_check", seen, _wrong, "rooms with marked things"))
	quit(int(_wrong > 0))


## Is the mesh of node n in the list of the glow?
func _glows(field: PortField, n: int) -> bool:
	var o := field.room.part(n)
	return o != null and field.glow._marked.any(func(m: VisualInstance3D) -> bool: return is_instance_valid(m) and (m == o or o.is_ancestor_of(m)))
