class_name PortFightOpening
extends CanvasLayer
## The flight of the camera at the beginning of a fight: when the room comes through the old picture, the camera flies past the one who is led, on one of four ways, and nobody acts until it is over.
## Then the camera of the fight takes over, with the last picture of the flight fading on top of it. Script 1 of the scenes 1 to 4 beside a fight orders it (its first part, up to command 1b);
## a room can have a script of its own for it, the same but for the four ways.
## Made by over() together with the picture that dissolves (fight_zoom.gd), so not without a window; field.gd steps it.

const LASTS := 150                 # rounds of 1/60 s from the moment the room comes until everybody may act: the script waits for 30 and for 120
const CROSSES := 15.0              # rounds in which the last picture of the flight goes
const LOOKS_AT := Vector3(0, -100, 0)      # cm off the place of the one who is led, y downwards: there the camera looks, and from there its way counts, turned the way he looks
const CAMERA := "AnimCam01"        # the camera of the room that flies; it has an angle of view of its own
const WITHOUT := 40.0              # degrees it sees where a room has none
const OWN_SCRIPT := 0x15e          # a room with this script has ways of its own (room 81, where the fights of 14a, 14c and 78 take place): the script of the scene begins it and ends itself
const WAY := 0x56                  # the command that lets a value of the camera go along keys
const ROOM_IS_THERE := 0x67        # the command behind the four ways

var _fight: PortFight              # whose camera it leads
var _held := PortShot.new()        # what the fight takes eye and target from meanwhile
var _path := PortShot.Bow.new()    # way of the camera, seen from what it looks at
var _rounds := 0                   # since the room came
var _old: TextureRect              # the last picture of the flight


## The opening for this fight. people: of the field, which has entered the room of the fight already. scene: beside the fight, 1 to 4. null = there is none.
static func over(fight: PortFight, people: PortPeople, folder: String, scene: int) -> PortFightOpening:
	if not fight.led:
		return null
	var own := people.words_of(3, OWN_SCRIPT, 1)
	var ways := ways_in(own if own else script_of(folder, scene))
	if not ways:
		return null
	var o := PortFightOpening.new()
	o.layer = 4                                          # over the room, under bars and pages
	o._fight = fight
	for k: Array in ways[mini(int(PortHarm.luck.call() * ways.size()), ways.size() - 1)]:
		o._path.times.append(k[1])
		o._path.keys.append(k[0])
	o._path.smooth(false, false, false)
	o._held.on = true
	o._held.numbers[PortShot.ANGLE] = deg_to_rad(people.rails.angle_of(CAMERA) if people.rails and CAMERA in people.parts else WITHOUT)
	return o


## Script 1 of a scene beside a fight, its words. [] = the scenes of fights are not converted.
static func script_of(folder: String, scene: int) -> Array:
	var path := folder.path_join("battle/scenes.json")
	return PortKnown.json(path).get(str(scene), {}).get("1", {}).get("", []) if FileAccess.file_exists(path) else []


## The ways a script gives the camera, each a list of [place in cm, round].
static func ways_in(words: Array) -> Array:
	var ways := []
	var at := 3
	while at < words.size():
		var w := int(words[at])
		var op := w & 255
		var many := w >> 8 & 255 if op < 0xf0 else 0     # words that follow; the commands from f0 on have none
		if op == ROOM_IS_THERE:
			break
		if op == WAY and w >> 20 & 15 == 0:              # value 0: the place of the camera
			var keys := []
			for k in range(at + 1, mini(at + many, words.size() - 1), 2):
				var first := int(words[k])
				var second := int(words[k + 1])
				keys.append([Vector3(PortPeople._short(first), PortPeople._short(first >> 16), PortPeople._short(second)), second >> 16 & 0xffff])
			if keys.size() > 1:
				ways.append(keys)
		at += 1 + many
	return ways


## Does it still lead the camera? Nobody acts meanwhile.
func flies() -> bool:
	return _rounds < LASTS


## The angle of view of its camera, degrees.
func view() -> float:
	return rad_to_deg(_held.numbers[PortShot.ANGLE])


## One round. true = the camera has jumped: nothing is drawn between this round and the one before.
func step() -> bool:
	if not flies():
		_old.modulate.a -= 1 / CROSSES
		if _old.modulate.a <= 0:
			queue_free()
		return false
	_rounds += 1
	if not flies():
		_give_back()
		return true
	_fight.held_by = _held
	_held.target = _fight.led.actor.at + LOOKS_AT
	_held.eye = _held.target + _path.at(_rounds).rotated(Vector3.UP, _fight.led.actor.heading)
	_fight.look()
	return _rounds == 1


## The camera of the fight leads again, behind its man at once; the picture of now lies over it and goes.
func _give_back() -> void:
	_old = TextureRect.new()
	if DisplayServer.get_name() != "headless":
		_old.texture = PortKeptPicture.of(get_viewport(), _old)
	_old.set_anchors_preset(Control.PRESET_FULL_RECT)
	_old.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_old.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_old)
	_fight.held_by = null
	_fight.camera.let_go()
	_fight.look()
