class_name PortSigns
extends Node3D
## Figures that show something at a fighter and go along with him: his ailment, healing, the flash of a just guard, the flames of a full gauge; and all that is seen of a link:
## its name across the picture, the flash at its end, the box between its members, the barrier, who runs, leaps or attacks in it.
## Class FigureSign and what comes from it in the game (Ailment_Show, Ailment_PlaceFigure, Ailment_SizeFigure, AttachedFigure_Update), Link_Update, Link_End. Which figures: data/battle/signs.json of tools/export_signs.py.

enum {FEET = 1, HIPS = 2, HEAD = 3, MIDDLE = 4, TOP = 5, FLOOR = 6}      # where on him: node Root, Bip01, LOOK, half his height, his whole height, the floor below him (only for the height)
enum {PARALYZED = 1, CONFUSED, FROZEN, BLAZING, PETRIFIED, POISONED, BOUND, BLIND, CURSED}      # the numbers of PortEffects.ailment

## What each looks like. file; at, high: place and what gives the height (0 = the place itself); turns: 1 = with him; sized: 1 = as large as he is; off: beside the place, seen from that part, cm; up: added to the height, cm;
## later: other values of at and high once its opening is over; begins: movement; then: the one that follows without end, with rests only once, and it stays as it is then; ends: the movement in which it goes, or fades: rounds in which it fades; heard, over: noises of set 0 at both moments.
const KINDS := {
	PARALYZED: {file = "1999", at = HEAD, begins = 1, ends = 2, heard = 0x4e, over = 0x4f},
	CONFUSED: {file = "2000", at = HEAD, high = HEAD, off = Vector3(0, 0, -10), up = -20.0, sized = 0, begins = 1, then = 2, ends = 3, heard = 0x5c, over = 0x5d},
	FROZEN: {file = "2001", at = HEAD, off = Vector3(0, 0, -10), begins = 1, ends = 2, heard = 0x52, over = 0x53, colours = 2},
	BLAZING: {file = "2002", at = HIPS, turns = 2, ends = 1, heard = 0x56, over = 0x57},
	PETRIFIED: {file = "2003", at = MIDDLE, high = HIPS, begins = 1, then = 2, rests = true, ends = 3, heard = 0x5a, over = 0x5b, colours = 3},
	POISONED: {file = "2004", at = TOP, later = [MIDDLE, HIPS], begins = 1, then = 2, ends = 3, heard = 0x4c, over = 0x4d},
	BOUND: {file = "2005", at = MIDDLE, high = HIPS, begins = 1, ends = 2, heard = 0x54, over = 0x55, colours = 4},
	BLIND: {file = "2006", at = HEAD, begins = 1, ends = 2, heard = 0x50, over = 0x51},
	CURSED: {file = "2007", at = MIDDLE, high = FEET, begins = 1, then = 2, ends = 3, heard = 0x58, over = 0x59},
	"full": {file = "2050", at = FEET, high = FLOOR, turns = 1, begins = 1, then = 2, fades = 20.0},
	"guarded": {file = "2140", at = FEET, high = MIDDLE, begins = 1},
	"healed": {file = "2039", at = FEET, begins = 1},
	"cured": {file = "2039", at = FEET, begins = 4},
	"back": {file = "2039", at = FEET, begins = 3},
	"boxed": {file = "2010", at = FEET, high = MIDDLE, turns = 1, begins = 2},
	"attacks": {file = "2255", at = FEET, high = FEET, turns = 1, begins = 1, ends = 2},
	"barrier": {file = "2232", at = FEET, high = FEET, turns = 1, sized = 0, begins = 1, then = 1, fades = 15.0},
	"runs": {file = "2228", at = HEAD, high = TOP, turns = 1, ends = 1},
	"sparks": {file = "1997", begins = 9, then = 9},
	"leaps": {file = "2067", at = FEET, high = MIDDLE, turns = 1, sized = 0, begins = 2, ends = 3},
}
const NAMES := "2171"              # figure 104f (hex): the names of links and other big words
const NAME_COMES := 5              # its movement at the beginning of a link
const NAME_BREAKS := 6             # and at its end
const FLASH := "2231"              # figure 108b: at each member when a link ends
const BOX := "2289"                # figure 10c5: between the members of the Box Link
const CORNERS := ["DummyBox02", "DummyBox03", "DummyBox05", "DummyBox04"]      # its corners for members 0 to 3; 0 lies across from 3
const BOX_FADES := 6.0             # rounds in which the box comes and goes
const RUNS_FROM := 1.3             # times the usual speed: from here on a member runs
const COLOURS_IN := 30.0           # rounds in which he takes on the colour of ice, stone or ropes
const BLINDFOLD := 100.0           # so far before the head of who is blind, towards the camera, cm
const SPARKS_BEFORE := 30.0        # the sparks of an Arrow Link fly so far before the edge of its leader, cm
const SPARKS_UP := 75.0            # and so far above the ground
const CAMERA_BACK := 60.0          # rounds the camera takes to follow the leader again after the whirl of a Square Link
const PIECES := 4                  # node of the blindfold's figure that gives the pieces of the coarse picture (P_mosaicbreak01)
const SMOKE := 3                   # node of the figure of a hit out of a Box Link that gives its smoke (P_smoke01)
const PIECES_AT := 90.0            # they fly so far before the camera, cm: 50 behind the nearest that is drawn
const PIECES_HIGH := 0.8           # and over this share of the picture's height, all of its width
const PIECES_LARGE := 0.206        # they are made for a picture 600 away; this one is 123.6 away, seen with the lens of the fight
const ICE_FACE := "snowface01"     # the face on the ice
const ICE_FACE_GROWS := 0.8        # so much of what somebody is larger than Jack the face takes on (Freeze_SizeFigure)
const ICE_FACE_SEEN := 12.5        # rounds from which on it is more than half seen
const STONE := "stonebase01"       # the stone round a petrified one
const FILE_LESS := 4               # the name of a figure's file is so much less than the number its noises know it by (PortFigureNoises.begin)
const BOX_TURNED := [2, 0, 3, 1]   # corners of the box for members 0 to 3 when 1 and 2 stand on the same side of the line from 0 to 3 (BoxFigure_OrderA)
const HEAD_TURNS := deg_to_rad(80.0)      # so far beside where he looks it may be turned
const ILL_LOUD := 0x7f             # how loud an ailment begins and ends, of 127; most noises of a fight have 112 (the _Update and _End functions of the ailments)
const LEAP_HEARD := 8              # rounds between two whistles of who leaps (Leap_PlaySound)
const HEALS_AGAIN := 60.0          # rounds between two signs of healing of a Circle Link

## One sign over or round somebody.
class Sign:
	var kind: Variant              # key of KINDS, or "name", "flash", "box"
	var of: PortFighter            # whom it goes along with; null = it stays where it is
	var link: PortLinks.Link       # of the box
	var breaks := false            # pieces of the coarse picture, before the camera
	var loose: PortLoosePieces      # parts of it that fall to the ground; null = none
	var how := {}                  # its row of KINDS
	var mark: PortMark             # null in checks
	var goes := false              # it has been told to go
	var fades := 0.0               # rounds it takes to fade, 0 = it does not
	var left := 0.0                # of them
	var time := 0                  # rounds it has been there
	var at: Vector3:               # where its noises come from
		get: return mark.at if mark else Vector3.ZERO

var all: Array[Sign] = []          # those that are seen
var heard: Array = []              # [noise of set 0, place or the fighter it goes along with, how loud if not as usual] of this round, for fight_show.gd
var colours_elsewhere := false     # a scene runs beside the fight and lets the colours of the fighters change (fight_scene.gd)
var bodies: PortBodies             # how high and wide everybody is
var blinded := false               # the one led by hand is blind: fight_show.gd shows a coarse picture
var _sparks := {}                  # Arrow Link -> the sparks before its leader
var _held := {}                    # fighter -> kind -> Sign: those that last
var _ill := {}                     # fighter -> the ailment his sign is for
var _boxes := {}                   # link -> its box
var _rest := {}                    # Circle Link -> [did all stand still in the round before, rounds until the sign may come again]
var _names := {}                   # link number -> [u, v] of its name
var _fight: PortFight
var _data := ""                    # folder of the converted data
var _mods: Mods                    # may replace pictures
var _show := false                 # false: nothing is drawn, only counted
var _spent := {}                   # file -> figures that are over and wait for their next use


## fight: whose people are looked at; show_figures: false in checks.
static func open(data: String, mods: Mods, fight: PortFight, show_figures: bool) -> PortSigns:
	var s := PortSigns.new()
	s._data = data
	s._mods = mods
	s._fight = fight
	s._show = show_figures
	var path := data.path_join("battle/signs.json")
	if FileAccess.file_exists(path):
		s._names = PortKnown.json(path)["names"]
	else:
		s._show = false
	return s


## The files of the figures a fight may need: always the short ones, and those of links if there can be one.
static func files(links: bool) -> Array[String]:
	var out: Array[String] = []
	for k: Variant in KINDS:
		if not KINDS[k].file in out and (links or k is int or k in ["full", "guarded", "healed"]):
			out.append(KINDS[k].file)
	if links:
		out.append_array([NAMES, FLASH, BOX])
	return out


## Are the figures there? Not in checks, nor with data from before tools/export_signs.py.
func shows() -> bool:
	return _show


## One round, after everybody has moved.
func step() -> void:
	heard.clear()
	for f in _fight.fighters:
		var a := f.actor as PortFighter
		_look_at(a)
		if not colours_elsewhere and a.fading() and not a.vanishes() and not a.returning:      # those fade by themselves (fighter.gd)
			a.step_fades()
	for f: PortFighter in _held.keys():
		if not _fight.fighters.any(func(o: PortFight.Fighter) -> bool: return o.actor == f):
			_let_all_go(f, false)
	_look_at_links()
	_go_on(all.duplicate())


## The fight stands still. words: for the sign of a link, whose words go on meanwhile; everything else stays as it is, the whirls of the leaps too (seen in the original).
func wait(words: bool) -> void:
	var on: Array[Sign] = []
	for s in all:
		if words and s.kind is String and s.kind == "name":
			on.append(s)
		elif s.mark:
			s.mark.rest()
	_go_on(on)


## One round of these.
func _go_on(those: Array[Sign]) -> void:
	for s in those:
		s.time += 1
		if s.kind is String and s.kind == "leaps" and not s.goes and s.time % LEAP_HEARD == 1:
			heard.append([0x3a, s.of, 0x40])
		if s.goes and s.fades:
			s.left -= 1
		if s.goes and s.fades and s.left <= 0:
			_away(s)
		elif s.mark:
			if s.link:
				_stretch(s)
			else:
				_place(s)
			if s.kind is int and s.kind == FROZEN and s.of and not s.goes and not s.mark.turned and s.mark._moves.time >= ICE_FACE_SEEN:
				_face_camera(s)
			if s.loose:
				s.loose.step()
			if s.how.has("then") and not s.goes and s.mark._moves.now == s.how.get("begins") and s.mark._moves.ended:      # Motion_Play with a second order behind the first
				s.mark.play(s.how.then)
			s.mark.step(s.how.has("then") and not s.how.has("rests") and not s.goes and s.mark._moves.now == s.how.then)
			_fight.missiles.noises.moved(s, s.mark._moves.now, s.mark._moves.time)
			if s.goes and s.fades:
				s.mark.clear = s.left / s.fades
			elif s.mark.over and not s.mark.holds:
				_away(s)
		elif s.goes or not s.kind in _held.get(s.of, {}) and not s.link:      # in checks what plays once is over at once
			_away(s)


## His ailment, his gauge, and what he has told of himself in this round.
func _look_at(f: PortFighter) -> void:
	var there := f.shown and not f.defeated
	var ill := f.effects.ailment if there and f.effects.ailment in range(PARALYZED, CURSED + 1) else 0
	if ill != _ill.get(f, 0):
		if _ill.get(f, 0):
			_let_go(f, _ill[f], f.shown)
			_colour(f, _ill[f], 0.0)
		if ill:
			var quiet := f.effects.lasted > 1                # he has brought it along: no opening and no noise
			_hold(f, ill, quiet)
			_colour(f, ill, 1.0)
		_ill[f] = ill
	_keep(f, "full", f.shows_full())
	for k: String in f.signs_due:
		_once(f, k)
	f.signs_due.clear()


## A sign that lasts is there exactly as long as `wanted`.
func _keep(f: PortFighter, kind: Variant, wanted: bool) -> void:
	var has: bool = _held.get(f, {}).has(kind)
	if wanted and not has:
		_hold(f, kind)
	elif has and not wanted:
		_let_go(f, kind, f.shown)


## Begins one that lasts. quiet: he had it before; the end of its opening is all that is seen.
func _hold(f: PortFighter, kind: Variant, quiet := false) -> void:
	var s := _new(kind, KINDS[kind].file, f)
	s.how = KINDS[kind]
	_held.get_or_add(f, {})[kind] = s
	if s.mark:
		s.mark.holds = true
		if kind is int and kind == BLIND and f.by_hand:       # another movement for the one the player leads; he also sees a coarse picture (blind_sight.gd)
			s.mark.play(3)                                   # it hides the band before his eyes. Brought along, no movement is ordered, and then the file hides it (Blind_Update)
			blinded = true
		elif quiet and kind is int and kind in [PARALYZED, BOUND]:      # these two get no movement at all then, and all their parts are seen (Paralyze_Update, Bind_Update)
			s.mark.unmoved()
		elif quiet and s.how.has("then"):
			s.mark.play(s.how.then)
		elif s.how.has("begins"):
			s.mark.play(s.how.begins)
			if quiet:
				s.mark._moves.time = s.mark._moves.end()
		_place(s)
	if not quiet and s.how.has("heard"):
		heard.append([s.how.heard, f, ILL_LOUD])


## One that plays once and is over.
func _once(f: PortFighter, kind: String) -> void:
	var s := _new(kind, KINDS[kind].file, f)
	s.how = KINDS[kind]
	if s.mark:
		s.mark.play(s.how.begins)
		_place(s)


## It goes: with its last movement or by fading; at once if nobody would see that.
func _let_go(f: PortFighter, kind: Variant, slowly: bool) -> void:
	var s: Sign = _held.get(f, {}).get(kind)
	if not s:
		return
	_held[f].erase(kind)
	var saw_nothing: bool = blinded and kind is int and kind == BLIND and f.by_hand
	if saw_nothing:
		blinded = false
	if not slowly:
		_away(s)
		return
	s.goes = true
	s.fades = s.how.get("fades", 0.0)
	s.left = s.fades
	if s.mark:
		s.mark.holds = false
		if s.how.has("ends"):
			s.mark.play(s.how.ends)
	if saw_nothing:
		_break_up(s)
	if s.how.has("over"):
		heard.append([s.how.over, f, ILL_LOUD])
	if kind is int and kind == POISONED:                     # its cloud stays where it is (Poison_End)
		s.of = null
	elif kind is int and kind == CONFUSED and s.mark:        # what danced over his head falls off (Confuse_End)
		s.loose = PortLoosePieces.of(s.mark, f.ground)
	elif kind is int and kind in [PARALYZED, FROZEN]:        # the last sparks and the breaking ice come from the middle of his body (Paralyze_End, Freeze_End)
		s.how = s.how.merged({at = MIDDLE, high = HIPS, off = Vector3.ZERO}, true)


## The player leads somebody else: the picture is coarse only while that one is blind, and the band before the eyes is for all others.
func lead_goes(from: PortFighter, to: PortFighter) -> void:
	for f: PortFighter in [from, to]:
		var s: Sign = _held.get(f, {}).get(BLIND)
		if s and s.mark:
			s.mark.play(3 if f.by_hand else s.how.get("then", s.how.begins))
	blinded = to.by_hand and _held.get(to, {}).has(BLIND)


## The coarse picture breaks: pieces of it fly before the camera, spread over all of it (BlindEnd_Construct).
func _break_up(s: Sign) -> void:
	s.breaks = true
	s.of = null
	if not s.mark:
		return
	s.mark.play(4)
	var pieces: Dictionary = s.mark.source(PIECES)
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if pieces and camera:
		var seen := camera.get_viewport().get_visible_rect().size
		var half := tan(deg_to_rad(camera.fov) / 2)          # of the side the camera's angle counts for
		var wide := PIECES_AT * (half if camera.keep_aspect == Camera3D.KEEP_WIDTH else half * seen.x / seen.y)
		pieces["size_of_shape"] = [wide, PIECES_HIGH * wide * 9 / 16, 0.0]
		for what: String in ["size", "size_speed"]:
			pieces[what] = (pieces[what] as Array).map(func(x: float) -> float: return x * PIECES_LARGE)


## Everything of somebody goes.
func _let_all_go(f: PortFighter, slowly: bool) -> void:
	for k: Variant in _held.get(f, {}).keys():
		_let_go(f, k, slowly)
	_held.erase(f)
	_ill.erase(f)


## The colours of his pictures go over into those of ice, stone or ropes, or back (Ailment_Colour).
func _colour(f: PortFighter, ill: int, how_far: float) -> void:
	if ill and KINDS[ill].has("colours"):
		if not f.paint:
			f.paint = PortPaint.of_moves(f.moves)
		f.paint.set_out(PortPaint.OVER, KINDS[ill].colours, [], Vector3.INF, Vector3.ONE * how_far, COLOURS_IN, false, false)


## A figure out of those that wait, or a new one.
func _new(kind: Variant, file: String, of: PortFighter) -> Sign:
	var s := Sign.new()
	s.kind = kind
	s.of = of
	if _show:
		s.mark = _spent[file].pop_back() if _spent.get(file) else null
		if not s.mark:
			s.mark = PortMark.open(_data, _mods, file)
			if s.mark:
				add_child(s.mark)
		if s.mark:
			s.mark.begin_new()
			_fight.missiles.noises.begin(s, int(file) + FILE_LESS, file, 0, all.filter(func(o: Sign) -> bool: return o.mark and o.mark.file == file).size())
	all.append(s)
	return s


## Reads figures before they are needed, so that no round waits for them.
func get_ready(file: String) -> void:
	if _show and not _spent.has(file):
		var m := PortMark.open(_data, _mods, file)
		_spent[file] = []
		if m:
			m.visible = false
			add_child(m)
			_spent[file].append(m)


## Out of sight; the figure waits for its next use.
func _away(s: Sign) -> void:
	all.erase(s)
	if s.mark:
		_fight.missiles.noises.gone(s)
		s.mark.visible = false
		_spent.get_or_add(s.mark.file, []).append(s.mark)


# --- where they are

## [half the sum of height and width against 170 and 30, height in cm] of a fighter: 1 = as large as Jack. Ailment_SizeFigure.
func measure(f: PortFighter) -> Array:
	var own := f.moves.numbered("AutoScaleAdjust")
	if not bodies:
		bodies = PortBodies.open(_data)
	var body: Dictionary = bodies.of(f.id)
	if not body.has("high"):
		body = bodies.creatures.get(f.id, {})
	var high: float = body.get("high", 10.0)
	if own >= 0:
		var x := f.moves.size[own]
		return [(x.x + x.y + x.z) / 3, high]
	var wide: float = body.radius * (1.2 if int(body.kind) == 1 else 0.8) if body.has("radius") else 10.0      # FigureSign_Width
	return [(high / 170 + wide / 30) / 2, high]


## Puts a figure to the part of him it belongs to (AttachedFigure_Update).
func _place(s: Sign) -> void:
	var f := s.of
	if not f or not f._is:
		return
	var m := s.mark
	var by := measure(f)
	var at: int = s.how.at
	var high: int = s.how.get("high", 0)
	if s.how.has("later") and m._moves.now != s.how.begins:   # Poison_Update: from above him down to his middle
		at = s.how.later[0]
		high = s.how.later[1]
	var turns: int = s.how.get("turns", 0)
	var off: Vector3 = s.how.get("off", Vector3.ZERO)
	var body: Dictionary = bodies.of(f.id)
	if not body.has("high"):
		body = bodies.creatures.get(f.id, {})
	if body.has("high"):
		var deep: float = body.radius if int(body.kind) == 1 else body.deep
		if at in [MIDDLE, TOP]:                               # the middle of his shape lies beside his root
			off += Vector3(body.x, 0, body.z)
		elif s.kind is int and s.kind == BLAZING:             # Blaze_PlaceFlames: beside the hips
			off = Vector3(-0.65 * deep, 0, 0)
			if f.face and f.face.turns_about_z():               # with these figures behind the root, upright
				at = FEET
				high = HIPS
				turns = 1
				off = Vector3(0, 0, -0.85 * (deep - body.z))
	var from := _part(f, at)
	var place := PortBlows._back(from * (Vector3(off.x, -off.y, -off.z) * 0.01))
	if at in [MIDDLE, TOP]:
		place.y -= by[1] * (0.5 if at == MIDDLE else 1.0)
	match high:
		FLOOR:
			if f.ground:
				f.ground.under(f.at)
				if f.ground._open():
					place.y = f.ground.y
		MIDDLE, TOP:
			place.y = f.at.y - by[1] * (0.5 if high == MIDDLE else 1.0)
		FEET, HIPS, HEAD:
			place.y = PortBlows._back(_part(f, high).origin).y + float(s.how.get("up", 0.0))
	m.at = place
	m.heading = f.heading if turns == 1 else 0.0
	m.tilt = from.basis.orthonormalized() * Basis(Vector3.UP, -PI / 2) if turns == 2 else Basis.IDENTITY      # a quarter turn more than the hips (Blaze_PlaceFlames)
	var k: float = by[0] if s.how.get("sized", 1) else 1.0
	m.large = Vector3.ONE * k * (f.moves.size[0] if not (s.kind is int and s.kind == BLIND) else Vector3.ONE)      # the band before the eyes hangs on nobody (Blind_Update)
	if s.kind is String and s.kind == "boxed":               # the smoke takes on a quarter of what he is larger or smaller (Ailment_MakeFollower, AilmentFollower_Update)
		m.stretch(SMOKE, 1 + (by[0] - 1) / 4)
	if s.kind is String and s.kind == "leaps":               # LeapFigure_Begin
		m.large = Vector3(0.6, 1.5, 0.6)
	if s.kind is int:
		match s.kind:
			CURSED:                                             # its sign hangs above his head (Curse_Update)
				m.puts = {"BillDummy01": Vector3(f.at.x, f.at.y - by[1], f.at.z)}
			FROZEN:
				m.swells = [ICE_FACE, m.made_large(ICE_FACE) * (1 + (by[0] - 1) * ICE_FACE_GROWS) / by[0]]
			PETRIFIED:                                          # the stone stands around the middle of his body, turned as he is and as wide (Petrify_PlaceFigure)
				m.puts = {STONE: f.at + Vector3(body.get("x", 0.0), 0, body.get("z", 0.0)).rotated(Vector3.UP, f.heading)}
				if not m.turned:
					m.turned = {STONE: Basis.from_euler(Vector3(0, -f.heading, 0))}
				if body.has("high"):
					var side: float = body.radius if int(body.kind) == 1 else body.wide
					var deep: float = body.radius if int(body.kind) == 1 else body.deep
					m.swells = [STONE, Vector3((30 + side) / 50, 1 + (body.high / 170 - 1) / 2, (30 + deep) / 50) / m.large]


## The face on the ice turns to the camera once, when it is first seen, but only as far as a head can turn; then it stays so (Freeze_Update).
func _face_camera(s: Sign) -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var from := s.mark.part_and_parent(ICE_FACE)
	if camera and from:
		s.mark.turned = {ICE_FACE: ice_face(from[0], PortBlows._back(camera.global_position), _part(s.of, HEAD).basis)}


## How it is turned: from its place, that of the camera (both as the game counts), and how the head is turned.
static func ice_face(from: Vector3, eye: Vector3, head: Basis) -> Basis:
	var way := _angles(eye - from)
	var looks := _angles(PortBlows._back(-head.z))
	for i in 2:
		way[i] = looks[i] + clampf(angle_difference(looks[i], way[i]), -HEAD_TURNS, HEAD_TURNS)
	return Basis.from_euler(Vector3(way.x, -way.y, 0))


## Up and down, and heading, of a way as the game counts (Angles_LookAt).
static func _angles(way: Vector3) -> Vector2:
	return Vector2(atan2(-way.y, Vector2(way.x, way.z).length()), atan2(way.x, way.z))


## A part of him in the room; a missing one counts as the hips, those as his root.
func _part(f: PortFighter, which: int) -> Transform3D:
	var i := f.moves.numbered("LOOK") if which == HEAD else -1
	if i < 0 and which in [HIPS, HEAD]:
		i = f.moves.numbered("Bip01")
	return f._is[i] if i >= 0 and i < f._is.size() else f._is[0]


## between the last two rounds, u from 0 to 1. camera: the one of the room.
func show_between(u: float, camera: Camera3D) -> void:
	for s in all:
		if not s.mark:
			continue
		s.mark.visible = not s.of or s.of.shown
		if not s.mark.visible:
			continue
		if s.breaks:
			s.mark.at = PortBlows._back(camera.global_transform * Vector3(0, 0, -PIECES_AT * 0.01))
			s.mark._was = Vector3.INF
		elif s.kind is int and s.kind == BLIND and s.of:           # between his eyes and the camera, wherever that is
			var head := s.of.head_at()
			s.mark.at = head + (PortBlows._back(camera.global_position) - head).normalized() * BLINDFOLD
		if s.kind is String and s.kind == "name":
			s.mark.show_between(u, Basis.IDENTITY, PortMark.flat_room(camera))
		else:
			s.mark.show_between(u, camera.global_basis)


# --- links

## What the links have to tell: "sign", "flash", "end", "round", "round end", "sparks", "sparks end", "whirl", "whirl end" (link_choice.gd hands it on).
func tell(news: Array) -> void:
	match news[0]:
		"sign":
			_word(NAME_COMES, (news[1] as PortLinks.Link).number)
		"flash":
			var f: PortFighter = news[2]
			var s := _new("flash", FLASH, null)
			if s.mark:
				s.mark.at = f.at
				s.mark.heading = f.heading
				s.mark.play(1)
		"end":
			_word(NAME_BREAKS, 0)
		"round":                                               # he sets off round the target (AttackLinkStep_Begin)
			attacks(news[2], true)
		"round end":                                           # and is there, before he strikes
			attacks(news[2], false)
		"sparks":
			_spark_at_wall(news[1], news[2])
		"sparks end":
			_no_sparks(news[1])
		"whirl":                                               # whoever is watched circles too: the camera would turn with him (LinkSquare_Update)
			if _fight.led and (news[1] as PortLinks.Link).all().has(_fight.led.actor):
				_fight.camera.stand()
		"whirl end":
			_fight.camera.comes_back(CAMERA_BACK)


## The leader of an Arrow Link runs against a wall: sparks before him, on the side of the nearest wall. They stay where they are (LinkArrow_Update).
func _spark_at_wall(link: PortLinks.Link, f: PortFighter) -> void:
	_no_sparks(link)
	var wall := PortFightEnd.edge(f.ground, f.at) if f.ground else Vector3.INF
	var way := atan2(wall.x - f.at.x, wall.z - f.at.z) if wall.is_finite() else f.heading
	var s := _new("sparks", KINDS.sparks.file, null)
	s.how = KINDS.sparks
	_sparks[link] = s
	if s.mark:
		s.mark.at = f.at + Vector3(sin(way), 0, cos(way)) * (SPARKS_BEFORE + f.wide) - Vector3(0, SPARKS_UP, 0)
		s.mark.heading = way + PI
		s.mark.play(s.how.begins)
		s.mark.spin()


## He is off the wall or his charge is over: they play to their end (LinkArrow_EndSign).
func _no_sparks(link: PortLinks.Link) -> void:
	var s: Sign = _sparks.get(link)
	if s:
		s.goes = true
	_sparks.erase(link)


## The name of a link comes, or it breaks (Link_Update step 1, Link_End). number: whose name, 0 = none.
func _word(movement: int, number: int) -> void:
	var by: Array = _names.get(str(number), [0.0, 0.0])
	title(movement, Vector2(by[0], by[1]))


## The big words across the picture: figure 104f in the view of flat things, for links and for the miracles of priests (miracle.gd). name_at: how far the picture of all names is shifted.
func title(movement: int, name_at: Vector2) -> void:
	var s := _new("name", NAMES, null)
	if s.mark:
		s.mark.at = Vector3.ZERO
		s.mark.heading = PI
		s.mark.drifts = {"logo_name": name_at}
		s.mark.play(movement)


## A member of an Attack Link goes round the target, or is there: the sign at his feet (AttackLinkStep_Begin, LinkMember_RemoveSign).
func attacks(f: PortFighter, begins: bool) -> void:
	_keep(f, "attacks", begins)


## Barrier, box, who runs or leaps, and the healing of a circle.
func _look_at_links() -> void:
	for f in _fight.fighters:
		var a := f.actor as PortFighter
		var l := a.link as PortLinks.Link
		_keep(a, "leaps", l != null and l.leaps.has(a))
		_keep(a, "runs", l != null and l.how.has(a) and l.how[a].speed >= RUNS_FROM and a.state() == 2)      # LinkMember_Update
		_keep(a, "barrier", l != null and l.number == PortLinks.GUARD and l.step == 3 and l.leader() == a and a.state() == 5)      # LinkGuard_Update
		if not l or l.number != PortLinks.ATTACK:
			_keep(a, "attacks", false)
	for l in _fight.links.all:
		if l.number == PortLinks.BOX and l.step == 3 and not _boxes.has(l):
			_boxes[l] = _new("box", BOX, null)
			_boxes[l].link = l
			if _boxes[l].mark:
				_boxes[l].mark.holds = true
				_boxes[l].mark.tone = PortLinkLines.OURS if l.leader().side == 0 else PortLinkLines.THEIRS
				_boxes[l].mark.clear = 0.0
				_boxes[l].mark.play(1)
		elif l.number == PortLinks.CIRCLE and l.step == 3:
			var still := l.all().all(func(m: PortFighter) -> bool: return m.state() == 1 and not l.leaps.has(m))
			var was: Array = _rest.get_or_add(l, [false, 0.0])
			was[1] -= 1
			if still and not was[0] and was[1] <= 0:
				was[1] = HEALS_AGAIN
				for m: PortFighter in l.all():
					_once(m, "healed")
			was[0] = still
	for l: PortLinks.Link in _boxes.keys():
		if not l in _fight.links.all:
			_let_box_go(l)


## Does the target of the leader stand between the members of a Box Link (LinkBox_IsInside)? Height plays no part.
static func inside(l: PortLinks.Link) -> bool:
	var to := l.leader().target if l.leader() else null
	if not to:
		return false
	var round_it: Array = [0, 1, 3, 2] if l.all().size() == 4 else [0, 1, 2]
	for i in round_it.size():
		var a: PortFighter = l.members[round_it[i]]
		var b: PortFighter = l.members[round_it[(i + 1) % round_it.size()]]
		if not a or not b:
			return false
		if (b.at.x - a.at.x) * (to.at.z - a.at.z) - (b.at.z - a.at.z) * (to.at.x - a.at.x) > 0:
			return false
	return true


## Whose heads bear a "!" now: all members of a Box Link while the target is inside and none of them strikes, casts, or is held in some other way (LinkBox_Update).
func calling() -> Array[PortFighter]:
	var out: Array[PortFighter] = []
	for l in _fight.links.all:
		if l.number == PortLinks.BOX and l.step == 3 and inside(l) and not l.all().any(func(f: PortFighter) -> bool: return f.state() in [3, 4, 13, 14, 15]):
			out.append_array(l.all())
	return out


## The box fades away.
func _let_box_go(l: PortLinks.Link) -> void:
	var s: Sign = _boxes[l]
	_boxes.erase(l)
	s.goes = true
	s.fades = BOX_FADES * (s.mark.clear if s.mark else 1.0) + 0.01
	s.left = s.fades


## The four corners of the box go to the members, all at the height of the ground under the first (BoxFigure_Update). With three the missing corner lies halfway between its neighbours; when two sides cross it is not seen.
func _stretch(s: Sign) -> void:
	if s.goes:
		return
	var l := s.link
	var at: Array[Vector3] = []
	var y := INF
	var middle := Vector3.ZERO
	var missing := -1
	for i in 4:
		var m: PortFighter = l.members[i]
		at.append(m.at if m else Vector3.ZERO)
		if not m:
			missing = i
			continue
		if y == INF:
			y = m.at.y
			if m.ground:
				m.ground.under(m.at)
				if m.ground._open():
					y = PortTread.height(m.ground)
		at[i].y = y
		middle += at[i]
	var many := l.all().size()
	var seen := many > 2
	if seen:
		middle /= many
		if many == 3:
			var beside: Array = [[1, 2], [0, 3], [0, 3], [1, 2]][missing]
			at[missing] = (at[beside[0]] + at[beside[1]]) / 2
		else:
			var p := at.map(func(v: Vector3) -> Vector2: return Vector2(v.x, v.z))
			if Geometry2D.segment_intersects_segment(p[0], p[1], p[2], p[3]) != null or Geometry2D.segment_intersects_segment(p[0], p[2], p[1], p[3]) != null:
				seen = false
		s.mark.at = middle
		s.mark.puts = {}
		var line := at[3] - at[0]
		var beside_it := [1, 2].map(func(i: int) -> float: return signf(line.x * (at[i].z - at[0].z) - line.z * (at[i].x - at[0].x)))
		for i in 4:
			s.mark.puts[CORNERS[BOX_TURNED[i] if beside_it[0] == beside_it[1] else i]] = at[i]
	s.mark.clear = minf(s.mark.clear + 1 / BOX_FADES, 1.0) if seen else 0.0
