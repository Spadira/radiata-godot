class_name PortMap
extends PortPage
## The map of the world, of a town or of a building, with a hand that moves freely over it (MapMenu_*, MenuMap_*). Two things open it: the player while walking, and a travel statue (window 18, TravelMap_*).
## Which map it is, and where on it one stands, says variable 35: a number below 1000 the world, below 2000 a town, below 3000 a building.

const HERE := 35  # variable
const FOUND := 0x63f               # flags: statue n is known
const REFUSES := 0x1231            # and these: not at this point of the story
const NO_MAP := 0x313              # the statues sleep, the map shows no places
const REGION := 0x5dc              # flags: region n is known
const SECRET := {0 : 0x1b57, 1000 : 0xecf, 2000 : 0x1463}  # flags: this + number of the place: its name is not shown
const GOALS := [[4, 73, "sleep"], [4, 94, "back"], [5, 89, "story"], [6, 90, "job"]]      # sort of the mark, variable with the number of its room
const TRAVEL := 1  # sorts of places: a statue one can travel to
const SIGN := 2  # has a name
const ALWAYS := 3  # is seen even in unknown regions
const BALL := 50.0                 # what stands in an area: a ball of this size
const SNAP := 4                    # rounds the hand is drawn to a place, and to one that a button asked for
const JUMP := 6  # rounds
const AGAIN := 13  # rounds after the press until a held button leads on to the next floor,
const NEXT := 4    # and from there to the one after it (Pad_Read)
const FADE_IN := 15.0  # rounds
const FADE_OUT := 20.0  # rounds

static var _maps := {}  # scripts/maps.json: places of each map, names
static var _areas := {}  # scripts/areas.json

var field: PortField  # the game
var travels := false               # places can be chosen
var from := 0                      # the statue it was opened at
var which := "world"  # world, town or floors
var places: Array = []  # of this map: [number, x, y, reach, .., sort, region, floor, .., statue]
var own: Array = []                # the place where one is
var known: Array = []              # places one can travel to
var goals := {}                    # name of the goal -> its place
var chosen: Array = []             # travel goal under the hand
var under_hand: Array = []         # place whose name is shown
var hand_at := Vector2.ZERO  # points from the middle
var level := 0                     # which floor is looked at
var _go := []                      # from, to, rounds, rounds gone: the hand is on its way
var _drawn: Array = []             # the sign that has drawn the hand to it
var _on_own := false  # the hand is on the place where he is
var _heard := true                 # another statue under the hand makes a noise
var _dark := ColorRect.new()  # over everything while it opens and closes
var _fade := 0.0  # 0 to 1
var _leaving := false  # it closes
var _answer: Variant = null  # 1 = nothing chosen, else statue + 2
var _left_over := 0.0  # parts of a round
var _held := 0                     # rounds a button for the floors is down


## The page for where he stands. statue: number of the travel statue that asks where to, -1 = he only looks (Jack_NoteMapPlace noted the place before).
static func of(f: PortField, statue := -1) -> PortMap:
	var m := PortMap.new()
	m.field = f
	m.travels = statue >= 0
	m.from = maxi(statue, 0)
	return m


## Reads the places and areas once. false = the exporter has not made them, or the pictures of the menu are missing; then there is no map.
static func there(data: String) -> bool:
	if not _maps:
		_maps = PortKnown.json(data.path_join("scripts/maps.json"))
		_areas = PortKnown.json(data.path_join("scripts/areas.json"))
	return not _maps.is_empty() and PortLook.have()


## Before a menu opens the area he stands in is noted. In none of them the number of the last one stays (Jack_NoteMapPlace).
static func note_place(state: PortState, data: String, room: String, at: Vector3) -> void:
	if not there(data):
		return
	for area: Array in _areas.get(room, []):
		for s: Array in area.slice(1):
			var node := Transform3D(Basis(Vector3(s[7], s[11], s[15]), Vector3(s[8], s[12], s[16]), Vector3(s[9], s[13], s[17])), Vector3(s[10], s[14], s[18]))
			var p := node.affine_inverse() * at - Vector3(s[1], s[2], s[3])
			var half := Vector3(s[4], s[5], s[6])
			var off := p.length() - half.x if int(s[0]) == 1 else (p - p.clamp(-half, half)).length()
			if off <= BALL:
				state.vars[HERE] = int(area[0])
				return


## Chooses the sheet by the number of the place (below 1000 world, below 2000 town, else floors), finds his own place, the known statues and the goals of the story, and draws all (MenuMap_Build, TravelMap_MakePlaces).
func _ready() -> void:
	var state := field.state
	var here := state.vars[HERE]
	which = "world" if here < 1000 else "town" if here < 2000 else "floors"
	travels = travels and which == "world"
	places = _maps[which]
	for p: Array in places:
		if p[0] == here and not own:
			own = p
		if p[5] == TRAVEL and p[9] and state.flag(FOUND + int(p[9])) and not state.flag(NO_MAP) and known.size() < 24:
			known.append(p)
		for g: Array in GOALS:
			if p[5] == g[0] and p[9] and p[9] == state.vars[g[1]] and not goals.has(g[2]):
				goals[g[2]] = p
				break
	level = int(own[7]) if own else 1
	hand_at = _place(own) if own else Vector2.ZERO
	if travels:
		for p: Array in known:
			if p[9] == from:
				hand_at = _place(p)
	_dark.color = Color.BLACK
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark.z_index = 1
	var ground_of := ColorRect.new()
	ground_of.color = Color.BLACK
	ground_of.set_anchors_preset(Control.PRESET_FULL_RECT)
	ground_of.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ground_of)
	dress()
	ground_of.visible = true
	add_child(_dark)
	_heard = false                                       # the statue he stands at is chosen without a noise (TravelMap_Build 003a6c60)
	_look_under()
	_heard = true


## The page is dressed at the end of _ready, not when it enters the tree: its picture needs the places first.
func _notification(_what: int) -> void:
	pass                                                 # it puts its picture on by itself, above


## The look that belongs to this page.
func _picture() -> PortLook:
	return PortLookMap.new()


## Where a place lies on the sheet: from its middle, in the points of the original (640 x 448), downwards.
static func _place(p: Array) -> Vector2:
	return Vector2(p[1], p[2])


## A statue that refuses at the moment, as during some parts of the story.
func locked(p: Array) -> bool:
	return field.state.flag(REFUSES + int(p[9])) != 0


## Has he been in this region of the world map? Else a cover lies over it.
func region_known(n: int) -> bool:
	return n <= 0x24 and field.state.flag(REGION + n) != 0


## What the plate says: the name of the room while the hand is on his own place, also when a sign beside it wins, else that of the place under the hand; "" for none (MenuMap_WriteName).
func name_under() -> String:
	if not under_hand:
		return ""
	if _on_own:
		return PortPage.said(field.data, "rooms", field.room.id, "")
	return _maps.names[which][int(under_hand[0]) % 1000]


## The story keeps this place hidden (a flag for each).
func _secret(p: Array) -> bool:
	var n := int(p[0])
	return field.state.flag(int(SECRET[n / 1000 * 1000]) + n) != 0


## Is the place on the sheet now: on this floor, and its region uncovered?
func _seen(p: Array) -> bool:
	if which == "floors" and int(p[7]) != level:
		return false
	return p[5] == ALWAYS or p[5] == SIGN and (which != "world" or region_known(int(p[6])))


## Is the hand on it? p[3] is how near it must be, in points.
func _near(p: Array) -> bool:
	return _place(p).distance_to(Vector2(int(hand_at.x), int(hand_at.y))) < p[3]      # cut towards 0 (MenuMap_Step 004165f0)


## The place under the hand (MenuMap_Step). Signs go before what is always there; of several of one sort the last in the table wins, and only that one is asked whether the story hides it.
## Where he is himself goes before both, unless a sign under the hand lies within the radius of his own place.
func _look_under() -> void:
	var found := []
	for p: Array in places:
		if _seen(p) and _near(p) and (p[5] == SIGN or p[5] == ALWAYS and (not found or found[5] != SIGN)):
			found = p
	_on_own = not own.is_empty() and not travels and _near(own) and (which != "floors" or int(own[7]) == level)
	if _on_own:
		if not found or found[5] != SIGN or _place(found).distance_to(_place(own)) >= own[3]:
			found = own
	elif found and _secret(found):
		found = []
	if found != under_hand:
		under_hand = found
		if picture:
			picture.touched = true
		if found and found[5] == SIGN and not travels:
			_send(_place(found), SNAP)
	if travels:
		var on := []
		for p: Array in known:
			if _near(p) and not locked(p):
				on = p
				break
		if on and on != _drawn:
			_send(_place(on), SNAP)
		_drawn = on
		if _go:                                          # until the hand is there nothing is chosen (TravelMap_StepCursor 003a6210)
			on = []
		if on != chosen:
			chosen = on
			if on and _heard:
				noise(MOVE)
			if picture:
				picture.touched = true


## Moves the hand there within so many rounds; until then nothing else moves it.
func _send(to: Vector2, rounds: int) -> void:
	if to != hand_at:
		_go = [hand_at, to, rounds, 0]


## Rounds of 1/60 s, whatever the picture rate; at most six of them are caught up.
func _process(delta: float) -> void:
	_left_over = minf(_left_over + delta * 60, 6)
	while _left_over >= 1:
		_left_over -= 1
		_round()


## One round: fading in or out, the hand on its way or pushed by the stick, the floors by a held button, then what lies under the hand (MenuMap_Step).
func _round() -> void:
	if _leaving:
		_fade += 1 / FADE_OUT
		_dark.modulate.a = _fade
		if _fade >= 1:
			_leaving = false
			close(_answer)
		return
	_fade = minf(_fade + 1 / FADE_IN, 1)
	_dark.modulate.a = 1 - _fade
	if _go:
		_go[3] += 1
		hand_at = (_go[0] as Vector2).lerp(_go[1], float(_go[3]) / _go[2])
		if _go[3] >= _go[2]:
			hand_at = _go[1]
			_go = []
		else:
			return
	var push := PortPad.stick() * PortPad.FULL if DisplayServer.get_name() != "headless" or field.has_meta("pages") else Vector2.ZERO
	if which == "floors" and _button_way():              # those buttons are for the floors there; held they go on, up to the last one
		push = Vector2.ZERO
		_held += 1
		if _held > AGAIN and (_held - 1 - AGAIN) % NEXT == 0 and not (picture as PortLookMap).moves():
			var n := level + (1 if PortPad.down("up") else -1)
			_floor(clampi(n if n else 1 if level < 0 else -1, -2, 6))
	else:
		_held = 0
	if push:
		hand_at = (hand_at + Vector2(int(push.x / 16), int(push.y / 16))).clamp(Vector2(-304, -224), Vector2(320, 240))
	_look_under()


## Direction buttons and keys, not the stick.
static func _button_way() -> bool:
	return PortPad._is_down("up") or PortPad._is_down("down")


## One press; also for tests. The original hears none while the hand is on its way (MenuFree_Update 0031c220) or the picture of a floor moves (MenuFloorMap_Pressed 004158d0).
func act(what: String) -> void:
	if _leaving or _fade < 1 or _go or which == "floors" and picture and (picture as PortLookMap).moves():
		return
	match what:
		"no":
			noise(BACK)
			_leave(1)
		"yes":
			if travels:
				if chosen:
					noise(CHOOSE)
					_leave(int(chosen[9]) + 2)
				else:
					noise(REFUSE)
		"R1", "L1":
			if travels:
				_jump(1 if what == "R1" else -1)
			elif what == "R1":
				noise(BACK)
				_leave(1)
			elif own:
				_send(_place(own), JUMP)
				_floor(int(own[7]))                          # with the noise of every other floor (FloorMap_Pressed 003a5cc0)
		"up", "down":
			if which == "floors" and not again:          # a held one goes on by itself, see _round
				var n := level + (1 if what == "up" else -1)
				n += (1 if what == "up" else -1) if n == 0 else 0
				_floor(-2 if n > 6 else 6 if n < -2 else n)


## Another floor; not while the picture of the one before still moves.
func _floor(n: int) -> void:
	if which != "floors" or n == level or (picture as PortLookMap).moves():
		return
	level = n
	noise(15)
	(picture as PortLookMap).to_floor(n)
	_look_under()
	picture.touched = true


## The next statue, round and round, past those that refuse.
func _jump(by: int) -> void:
	var at := known.find(chosen)
	if at < 0:
		for i in known.size():
			if known[i][9] == from:
				at = i
	for i in known.size():
		at = wrapi(at + by, 0, known.size())
		if not locked(known[at]):
			_send(_place(known[at]), JUMP)
			if _go:                                      # the ring goes at once and comes when the hand is there
				chosen = []
				picture.touched = true
			return


## Fades out, then closes with this answer: 1 = nowhere, else number of the statue + 2.
func _leave(answer: int) -> void:
	_answer = answer
	_leaving = true
	_fade = 0


## Mouse: moving carries the hand, left chooses, right goes back. Buttons and keys go to act; the direction buttons of a controller too, for the floors
## (FloorMap_Pressed: at once with each press, round and round).
func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		if e.relative and _fade >= 1 and not _go and picture:
			hand_at = picture.from_middle(e.position).clamp(Vector2(-304, -224), Vector2(320, 240))
		return
	if e is InputEventMouseButton and e.pressed:
		get_viewport().set_input_as_handled()
		if e.button_index == MOUSE_BUTTON_LEFT:
			act("yes")
		elif e.button_index == MOUSE_BUTTON_RIGHT:
			act("no")
		elif e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			act("up" if e.button_index == MOUSE_BUTTON_WHEEL_UP else "down")
		return
	var way := PortPad.pressed(e) if e is InputEventJoypadButton else ""
	if way == "up" or way == "down":
		get_viewport().set_input_as_handled()
		act(way)
		return
	super._input(e)
