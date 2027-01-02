class_name PortGrab
extends RefCounted
## One fighter takes hold of another (effect 83 of a blow, in percent; seven creatures and people have such a blow): he hangs on him and strikes on with the
## movement behind that blow, until the time is over. A computer's fighter is let go after 120 rounds; who is led by hand has to shake stick and buttons.
## Grab_Begin, Grab_Update, Grab_End.

const TIME := 120.0                # rounds he holds somebody the computer leads
const TO_SHAKE := 30.0             # what stick and buttons have to be worked against it, for the one led by hand
const COMES := 3.0                 # cm a round he draws near
const PUSH := 10.0                 # speed with which he is thrown off at the end
const PUSH_UP := 50.0              # degrees

static var folder := "":
	set(value):
		if folder != value:
			_high.clear()
			_bodies.clear()
			folder = value
static var _high := {}             # person -> height of his body, cm, read once
static var _bodies := []           # the two files with it

var held: PortFighter              # whom he holds
var left := 0.0                    # of TIME, or of TO_SHAKE
var _me: PortFighter
var _from := Vector3.ZERO          # where he hung at the beginning, in the axes of the held one
var _to := Vector3.ZERO            # and where he shall
var _time := 0.0                   # rounds since then
var _comes_in := 0.0               # rounds the way between them takes


## He takes hold. false = he holds somebody already, is in a link, or that one cannot be held.
static func begin(who: PortFighter, whom: PortFighter) -> bool:
	if who.grab or who == whom or not can_be_held(whom) or who.link:
		return false
	var next := who.moves.now + 1
	if not who.striking or not who.moves.has(next) or not who.blows.attacks.has(str(next)):
		return false
	var g := PortGrab.new()
	g._me = who
	g.held = whom
	g.left = TO_SHAKE if whom.by_hand and not whom.alone else TIME
	var apart := who.at - whom.at
	var way := atan2(apart.x, apart.z)
	var far := who.wide + whom.wide
	var up := minf(maxf(apart.y, _height(who.id) - _height(whom.id)), 0.0)
	g._from = apart.rotated(Vector3.UP, -whom.heading)
	g._to = Vector3(sin(way) * far, up, cos(way) * far).rotated(Vector3.UP, -whom.heading)
	g._comes_in = g._from.distance_to(g._to) / COMES
	who.grab = g
	who.effects.cure()
	who.lose_from_sight()  # Grab_Begin clears only people targeting the holder.
	who.hang_on()
	return true


## Fighter_CanBeGrabbed: neither falling nor lying, nor defeated, nor the one who has asked for a volty attack that has not begun yet.
static func can_be_held(f: PortFighter) -> bool:
	return f.shown and not f.defeated and not f.returning and not f.state() in [9, 10] and not f.asks_blast and not f.waits_for_blast


## How high somebody is, cm, by the size of his body.
static func _height(who: int) -> float:
	if not _high.has(who):
		if not _bodies:
			for path: String in ["scripts/bodies.json", "battle/feet.json"]:
				var file := folder.path_join(path)
				_bodies.append(JSON.parse_string(FileAccess.get_file_as_string(file)) if FileAccess.file_exists(file) else {})
		var body: Variant = _bodies[0].get(str(who), _bodies[1].get(str(who)))
		_high[who] = float(body.get("high", 0.0)) if body is Dictionary else 0.0
	return _high[who]


## One round, when everybody has moved: he goes along with the held one, looks at him, and the time runs. worked: how much stick and buttons were worked in it.
func step(worked: float) -> void:
	_time += 1
	var part := minf(_time / _comes_in, 1.0) if _comes_in > 0 else 1.0
	_me.at = held.at + _from.lerp(_to, part).rotated(Vector3.UP, held.heading)
	_me.heading = rotate_toward(_me.heading, atan2(held.at.x - _me.at.x, held.at.z - _me.at.z), _me.turns_by)
	_me.wish_heading = _me.heading
	left -= worked if held.by_hand and not held.alone else 1.0
	if left <= 0 or not can_be_held(held):
		end(true)


## He lets go. thrown: he is thrown off, away from the other, and falls.
func end(thrown: bool) -> void:
	if _me.grab != self:
		return
	_me.grab = null
	_me.effects.frees()
	_me.let_go()
	if thrown and not _me.defeated:
		_me.throw_with(PUSH, deg_to_rad(PUSH_UP), atan2(_me.at.x - held.at.x, _me.at.z - held.at.z))
