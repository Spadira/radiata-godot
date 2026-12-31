class_name PortLookMap
extends PortLook
## What the map looks like: its paper, the covers over regions one has not seen, the marks, the plate with a name (MenuMap_Build, TravelMap_MakePlaces, FloorMap_Build).

const BUILD := {world = 0x19a, town = 0x1a6, floors = 0x26e}  # paper of each map
const OWN := {world = 0x1a2, town = 0x1ac, floors = 0x2b2}  # mark of one's own place
const OWN_RUN := 0x1a0  # its movement
const GOALS := {4: [{world = 0x2b6, town = 0x2b4, floors = 0x2b8}, 0x2ba], 5: [{world = 0x2e2, town = 0x2e0, floors = 0x2e4}, 0x2e6], 6: [{world = 0x2ea, town = 0x2e8, floors = 0x2ec}, 0x2ee]}  # kind of goal -> its mark on each map, and how it moves
const COVERS := [[8, 1], [9, 2], [10, 3], [11, 4], [12, 7], [13, 8], [14, 9], [15, 11], [16, 12], [17, 12], [18, 13], [19, 14], [20, 16], [21, 22], [22, 34], [23, 36]]      # part of the map, region
const PLACE := 0x2da  # mark of a place one can travel to
const PLACE_RUN := [0x2dc, 0x2de]  # any, and the one it was opened at
const CLOTH := 427.0  # columns from the middle to the outer edge of the cloth under the paper
const CLOTH_HIGH := 1.06  # scale of the cloth across
const LOWEST := 1000  # order of the cloth: behind all
const LINE_WIDE := 660.0  # columns for the name on the plate
const HALO := 0x1a4  # ring round what the hand is at
const LEVEL := 0x2a0               # the picture of a floor's number
const LEVEL_CUTS := [Vector2(446, 160), Vector2(448, 192), Vector2.ZERO, Vector2(320, 128), Vector2(352, 128), Vector2(384, 128), Vector2(416, 128), Vector2(448, 128), Vector2(480, 128)]      # from the second cellar up
const PLANS := [0x270, 0x276, 0, 0x27c, 0x282, 0x288, 0x28e, 0x294, 0x29a]      # what lies on each floor; + 2 as it comes and stands, + 4 as it goes
const SIGNS := [[0x2aa, 0x2ac], [0x2ae, 0x2b0]]  # arrows up and down between floors

var _map: Thing  # the paper
var _cloth := {}  # piece of the cloth -> its place in the picture of 16:9
var _own_mark: Thing  # where he is
var _goals := {}  # name -> mark
var _halo: Thing  # ring
var _halo_of: Array = []  # what it lies round
var _bar: Thing  # number of the floor
var _plan: Thing  # plan of the floor
var _level := 0  # which floor, -2 the second cellar
var _next := 0  # way of the change that runs: 1 up, -1 down, 0 none
var _letters_of: Texture2D        # with dark edges, as only the maps have them


## The page this look belongs to, by its own kind.
func _p() -> PortMap:
	return page as PortMap


## Lays out the sheet: paper, covers over unknown regions, statues, his own mark with the arrow of the way he looks, the goals, and in a building the plan of the floor.
func _build() -> void:
	var p := _p()
	var path := data.path_join("flat/letters_edge.png")
	_letters_of = _open(path) if FileAccess.file_exists(path) else null
	black_behind()
	_map = put(BUILD[p.which], -1)
	if p.which == "world":
		for c: Array in COVERS:
			_map.part(c[0]).show(not p.region_known(c[1]))
		for one: Array in p.known:
			var mark := put(PLACE, PLACE_RUN[1 if p.travels and one[9] == p.from else 0])
			mark.at = PortMap._place(one)
	if p.own and not p.travels:
		_own_mark = put(OWN[p.which], OWN_RUN)
		_own_mark.at = PortMap._place(p.own)
		_own_mark.part(2).show(p.own[8] != 0)
		_own_mark.part(2).turn = fposmod(TAU - (p.field.jack.heading + deg_to_rad(p.own[4])), TAU)
	for g: String in p.goals:
		var one: Array = p.goals[g]
		_goals[g] = put(GOALS[int(one[5])][0][p.which], GOALS[int(one[5])][1])
		_goals[g].at = PortMap._place(one)
	if p.which == "floors":
		_level = p.level
		_bar = put(LEVEL, -1)
		_bar.part(1).cut = LEVEL_CUTS[_level + 2]
		_lay_out()
		for i in 2:
			var from := _map.part(8 + i)
			from.show(false)
			var sign_of := put(SIGNS[i][0], SIGNS[i][1])
			sign_of.at = from.at


## The cloth at both sides reaches to the edges, also in a window broader than 16:9 and in one that has just been made broader. Its two pieces lie on their side: their height is across.
func _broaden() -> void:
	super()
	var out := maxf(size.x / unit().x / 2 + 1, CLOTH)
	for p in _map.pieces if _map else []:
		if p.order == LOWEST and absf(sin(p.turn)) > 0.9:
			p.at.x = _cloth.get_or_add(p, p.at.x) + signf(p.at.x) * (out - CLOTH)
			p.scale.y = CLOTH_HIGH * (out - CLOTH + p.size.y * CLOTH_HIGH) / (p.size.y * CLOTH_HIGH)


## The plan of the floor that is shown now; floor 0 does not exist.
func _lay_out() -> void:
	if PLANS[_level + 2]:
		_plan = put(PLANS[_level + 2], PLANS[_level + 2] + 2)


## The number slides, and the plan of the floor goes; the new one comes when the number is there.
func to_floor(n: int) -> void:
	if n == _level:
		return
	play(_bar, 0x2a8 if n < _level else 0x2a4, true)
	if _plan:
		away(_plan, PLANS[_level + 2] + 4)
		_plan = null
	_next = -1 if n < _level else 1
	_level = n


## Do number and plan of a floor still slide? No other floor can be chosen until then.
func moves() -> bool:
	return _next != 0 or not _bar.runs.is_empty()


## What can change while it is open: the name on the plate, the marks of this floor, the halo round a chosen statue.
func _paint() -> void:
	var p := _p()
	var word := _map.part(2)
	var name_of := p.name_under()
	say(word, name_of, 0, 2)
	word.size.x = LINE_WIDE
	word.picture = _letters_of
	if p.which == "floors":
		if _own_mark:
			_own_mark.pieces_shown = int(p.own[7]) == p.level
		for g: String in _goals:
			_goals[g].pieces_shown = g == "back" or int(p.goals[g][7]) == p.level
	if _halo_of != p.chosen:
		if _halo:
			leave(_halo)
			_halo = null
		if p.chosen:
			_halo = put(HALO, HALO)
			_halo.at = PortMap._place(p.chosen)
		_halo_of = p.chosen


## After the number has slid away the new one comes, and with it the plan of its floor.
func step() -> void:
	super.step()
	if _next and not _bar.runs:
		_bar.part(1).cut = LEVEL_CUTS[_level + 2]
		play(_bar, 0x2a2 if _next > 0 else 0x2a6, true)
		_next = 0
		_lay_out()


## The hand goes where the page has it, not beside a line of a list.
func _carry() -> void:
	hand.pieces_shown = true
	hand.at = _p().hand_at
	hand.part(1).at = Vector2.ZERO
