extends SceneTree
## What a kick does to Jack himself: godot --headless -s port/kick_hold_check.gd
## Somebody who answers a kick holds him until his script is over, and not a round longer. A script of the floor that is over at once does not keep his foot from the wall.

const MOST := 4000                 # rounds an answer may take
const SIGNS := {"14": [101, 104, 105, 106, 107], "2d": [108], "242": [101], "280": [101, 104], "2a8": [105, 107, 109, 110, 122, 124, 125], "302": [106, 107, 108, 110, 111, 112, 113], "320": [101, 102, 103], "1f8": [100, 108, 109, 112]}      # room -> areas whose script asks for the button to speak and is over at once when it is a kick

var wrong := 0                     # lines that are not as they should be
var field: PortField               # the game
var p: PortPeople                  # its people


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## Both parts, one after the other.
func _run() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	Room.bare = true
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.set_process(false)
	field.start(data, Mods.new("", true), "1f8", 1)
	field.hand = Vector2.ZERO
	p = field.people
	_rounds(20)
	_held()
	var tried := 0
	for room: String in SIGNS:
		field.enter(room, 1)
		_rounds(20)
		tried += int(_wall(SIGNS[room]))
	tell("places before a wall with such an area were found", tried, SIGNS.size())
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## So many rounds go by.
func _rounds(n: int) -> void:
	for i in n:
		field._physics_process(1 / 60.0)


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## The stick is pushed all the time while somebody complains, and another kick is asked for.
func _held() -> void:
	var one: PortPeople.One = null
	for o: PortPeople.One in p.ones.values():
		if o.actor and o.actor.shown and o.id > 1 and o.id <= PortPeople.PEOPLE and p.temper(o) != 3 and p.words_of(12, 0, o.id):
			one = o
			break
	tell("somebody is here to be kicked", one != null, true)
	if not one:
		return
	field.hand = Vector2(0, 1)
	_rounds(10)
	var walked := field.jack.at
	_rounds(5)
	tell("with the stick pushed he walks", field.jack.at.distance_to(walked) > 1, true)
	tell("he answers the kick", p.kicked(one), true)
	var stands := field.jack.at
	var kicks := false
	var n := 0
	while p.scripts.running(12, 0) and n < MOST:
		n += 1
		field._kick = true
		field._talk = p.message.up and n % 8 == 0
		field._physics_process(1 / 60.0)
		kicks = kicks or field.jack.moves.now == PortJack.KICK
		if n == 15:                                      # until he has come to a stand
			stands = field.jack.at
	tell("person %d: the answer ends" % one.id, n > 15 and n < MOST, true)
	tell("Jack has not moved, nor kicked again", [field.jack.at.distance_to(stands) < 0.5, kicks], [true, false])
	stands = field.jack.at
	field._kick = false
	_rounds(5)
	tell("then he walks at once", field.jack.at.distance_to(stands) > 0.5, true)
	field.hand = Vector2.ZERO


## Before a wall with such an area: his foot is in it, he himself is not. false = the room has no such place.
func _wall(areas: Array) -> bool:
	for o: PortPeople.One in p.ones.values():
		if o.actor and o.id > 1:
			o.actor.shown = false
	var g := field.ground
	for piece: Dictionary in g.pieces:
		if piece.layer != 1 or piece.off:
			continue
		for t: PackedFloat32Array in piece.tri:
			for share: Vector3 in [Vector3(1, 1, 1) / 3, Vector3(0.8, 0.1, 0.1), Vector3(0.1, 0.8, 0.1), Vector3(0.1, 0.1, 0.8), Vector3(0.45, 0.45, 0.1), Vector3(0.45, 0.1, 0.45), Vector3(0.1, 0.45, 0.45)]:
				var foot := Vector3(t[0], t[1], t[2]) * share.x + Vector3(t[3], t[4], t[5]) * share.y + Vector3(t[6], t[7], t[8]) * share.z
				for k in 72:
					var way := Vector3(sin(k * TAU / 72), 0, cos(k * TAU / 72))
					var from := foot - way * 55
					g.under(from)
					from.y = g.y
					var area := _before(g, from, way, areas)
					if not area:
						continue
					field.jack.enter(g, from, k * TAU / 72)
					p.met = false
					p.flash = 0
					p.foot = true
					p.floor_events()
					p.foot = false
					tell("room %s, area %d: its script is over at once, and his foot meets the wall" % [field.room.id, area], [p.scripts.running(3, area), p.struck], [null, 2])
					return true
	return false


## The number of such an area his foot is in, when he stands on open ground outside of it and right before a wall; 0 = it is no such place.
func _before(g: PortGround, from: Vector3, way: Vector3, areas: Array) -> int:
	if g.word < 0 or g.word & 0x80 or not p._kicks_wall(from, from + way * 10):
		return 0
	g.under(from)
	var own := g.event
	g.under(from + way * 55)
	var found := 0
	for i in 3:
		var n := g.event >> 8 * i & 255
		if n and n != own >> 8 * i & 255 and p.words_of(3, n, 1):
			if not n in areas:                           # another one, which may well go on
				return 0
			found = n
	return found
