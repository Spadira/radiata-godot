class_name PortSoundGuard
extends RefCounted
## Keeps Godot from ending without a word when the loudness of a player changes (Godot's issue 124217; docs/_hunt.md, "The thread of the sound").

static var _on := false            # it is at work


## Begins, once for the whole program. Everybody who plays something asks for its bus first, so PortSettings.bus() calls it.
static func begin() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if _on or tree == null:            # no tree yet: a script that asks for settings in its _init; the next sound asks again
		return
	_on = true
	tree.process_frame.connect(wait)


## Once a picture, in the main thread: waits until the thread of the sound is not in the middle of its work. Its driver holds this lock for as long as it mixes.
## Why here: when a loudness changes, the new values are in place at once, but that thread may have taken the old ones just before. AudioServer.update(), at the very end of every picture,
## puts the old ones aside, and the update of the picture after that frees them. This signal comes in each picture before its update. So between the change and the freeing there is always one
## wait, wherever in a picture the change was: whoever took the old values is through with them, and whoever begins afterwards finds only the new ones.
static func wait() -> void:
	AudioServer.lock()
	AudioServer.unlock()
