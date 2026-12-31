class_name PortHome
## Where data/ and mods/ lie. Played from the project they are beside godot/; in the finished program (docs/package.md) beside the program itself, whatever folder it is started from.


## Is this the finished program, its scripts out of a pack? The project file as a plain file is only there in the project.
static func packed() -> bool:
	return not FileAccess.file_exists(ProjectSettings.globalize_path("res://").path_join("project.godot"))


## The folder of the converted data. In the finished program data.txt beside it may name another place, on its first line.
static func data() -> String:
	var note := folder().path_join("data.txt")
	var said := FileAccess.get_file_as_string(note).get_slice("\n", 0).strip_edges().trim_prefix("\"").trim_suffix("\"").replace("\\", "/") if packed() and FileAccess.file_exists(note) else ""
	if not said:
		return folder().path_join("data")
	return said if said.is_absolute_path() else folder().path_join(said).simplify_path()


## What the finished program says when there is no data: where it belongs, or that the place data.txt names is empty.
static func nowhere(looked: String) -> String:
	if FileAccess.file_exists(folder().path_join("data.txt")):
		return "The game's data is not in the folder that data.txt names:\n%s\nWas it moved? Write its new place into data.txt (see README.txt). Your saved games are not touched." % looked.replace("/", "\\")
	return "The game's data is not there. It belongs into the folder data beside the program (see README.txt)."


## How the player gets the data anew.
static func again() -> String:
	return "Make it again (see README.txt)." if packed() else "Run SETUP.cmd again (see README.md)."


## The folder that holds data/ and mods/.
static func folder() -> String:
	return OS.get_executable_path().get_base_dir() if packed() else ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
