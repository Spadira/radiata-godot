class_name PortAreas
extends RefCounted
## Scripts of the floor: whoever stands on an area with a number starts the script of the room with that number, round after round, with himself as its person
## (Body_StartEvents, at the end of the step of every body). Most of them end at once if he does not lead; the others are doors that open for everybody and shade that darkens whoever stands in it.
## While a room is being set up everybody already in it starts them too: then a door stands open from the beginning, and what must not begin at once sees flag 63.

const STARTS := 8                  # bit of a body: it starts the scripts of the floor (Actor_SetUpParts takes it from the file of the figure)
const NEVER := 237                 # the only one of the 304 people without it
const THINGS := 3000               # figures from here on have none, unless their file says so
const OPENING := 2                 # rounds a room counts as being set up after he has come in: those who live there are put in their places in the first

var opening := 0                   # rounds left of that; meanwhile script 0 of the room counts as running (PortScripts._asks)
var _people: PortPeople            # who is in the room, and its scripts


## of: whose scripts and ground they are.
func _init(of: PortPeople) -> void:
	_people = of


## Does a figure start them as it comes from its file? who: its number; shape: its body in scripts/bodies.json or wild_bodies.json.
static func starts(who: int, shape: Dictionary) -> bool:
	var n := who & 0xffff
	return int(shape.get("bits", 0 if n == NEVER or n >= THINGS else STARTS)) & STARTS != 0


## A round for one body. Not for who hangs on somebody or takes his height from something else than the floor: for him there is no ground.
func step(who: int, w: PortActor) -> void:
	if not w.shown or not w.starts_areas or not w._from_ground or w.hung_on or w.part or not w.ground:
		return
	var numbers := w.ground.areas(w.at) & 0xffffff  # three script numbers, even for a zone
	while numbers:
		if numbers & 255:
			_people.scripts.start(3, numbers & 255, who)
		numbers >>= 8


## The leader, once for every round in which script 0 sets the room up (Room_SwitchUpdate, step 8).
func while_set_up() -> void:
	if _people.leader is PortActor:
		step(1, _people.leader as PortActor)


## A round of the room is over.
func round_over() -> void:
	opening = maxi(opening - 1, 0)
