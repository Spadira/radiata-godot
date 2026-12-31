class_name PortBigWord
extends Node3D
## One of the big words that come and go before the camera of a fight: "Ambushed!" when the party was caught from behind, and how a practice fight has ended (practice.gd). Figure 104f (hex), battle/mark_2171.json of tools/export_fight_scenes.py;
## the scene script of a fight shows it. It comes half a second after the room of the fight shows. There the camera still flies over the place, a flight that is left out here.

const FIGURE := "2171"             # the file with all of them
const SURPRISE := 1                # its movement
const NOISE := 0x12                # with it
const LOUD := 0x7f                 # how loud, of 127
const LAST := 20                   # it is drawn later than all particles of the room, so nothing gets before it

var begun := false                 # it is on its way
var over := false                  # it has gone
var _mark: PortMark


## null = the figure is not converted.
static func open(data: String, mods: Mods, word: int) -> PortBigWord:
	var mark := PortMark.open(data, mods, FIGURE)
	if not mark:
		return null
	var w := PortBigWord.new()
	w._mark = mark
	w.add_child(mark)
	_comes_last(mark)
	mark.heading = PI
	mark.play(word)
	w.visible = false
	return w


## One round.
func step() -> void:
	begun = true
	_mark.step()
	over = over or _mark.over


## Between two rounds: seen through the lens for flat things, close before the camera of the room.
func show_between(_u: float, camera: Camera3D) -> void:
	_mark.show_before(PortMark.flat_room(camera))


## All of its parts are drawn after everything else that is see-through.
static func _comes_last(mark: PortMark) -> void:
	for m: MeshInstance3D in mark.find_children("*", "MeshInstance3D", true, false):
		for i in m.get_surface_override_material_count():
			var how := m.get_active_material(i)
			if how:
				how = how.duplicate()
				how.render_priority = LAST
				m.set_surface_override_material(i, how)
