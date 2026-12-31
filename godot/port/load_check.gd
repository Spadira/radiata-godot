extends SceneTree
## Can every script be read? One that a change elsewhere has broken is found by nobody until it is used: a check then ends without a word, or runs for ever.
## Run: --headless -s port/load_check.gd


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Loads them all; what the engine says about one stands above its line.
func _go() -> void:
	var wrong := 0
	var all := 0
	for folder in ["res://port", "res://"]:
		for name in DirAccess.get_files_at(folder):
			if name.get_extension() != "gd":
				continue
			all += 1
			var one := load(folder.path_join(name)) as GDScript
			if not one or not one.can_instantiate() and not one.is_abstract():
				wrong += 1
				print("WRONG  %s cannot be read" % folder.path_join(name))
	print(preload("res://port/verdict.gd").line("load_check", all, wrong, "scripts"))
	quit()
