extends SceneTree
## Writes the licences of Godot and its parts into the file named behind "--"; for tools/make_program.py.


func _init() -> void:
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	file.store_string("This program is made with Godot Engine, https://godotengine.org\n\n%s\n\nGodot Engine contains parts by others:\n\n" % Engine.get_license_text())
	for part: Dictionary in Engine.get_copyright_info():
		file.store_string("%s\n" % part.name)
		for one: Dictionary in part.parts:
			file.store_string("    (c) %s\n    Licence: %s\n" % ["\n    (c) ".join(PackedStringArray(one.copyright)), one.license])
	var all := Engine.get_license_info()
	for name: String in all:
		file.store_string("\n---- %s\n\n%s\n" % [name, all[name]])
	quit()
