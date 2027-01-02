class_name PortFlat
extends Control
## The game's own bars, numbers and words over the picture: pieces cut from one sheet and moved by keys (PAF1; Animation_Step, Sprite_Write, PartBar_Set, PartNumber_Set of the game).
## Exported by tools/export_fight_show.py and export_screens.py. Places are counted from the middle of a picture of 640 columns and 480 lines;
## a wider picture shows more columns, and what belongs to an edge moves outwards with it.

const LINES := 480.0  # height the places are counted in
const COLUMNS := 640.0  # and width of the narrow picture
const BROADEST := 854.0  # columns of a picture of 16:9: so broad they were made for
const WHOLE := 850.0  # columns; a piece as broad as that is a sheet over the whole picture
const FADES := 6.0  # columns in which the sheet of a dark strip fades out at its sides
const HIDDEN := 0x80000000  # bit of a piece
const DIGIT := [Vector2(0, 0xe0), Vector2(0xc8, 0xe0), Vector2(0x14, 0x20), 0x2c, 4]      # the 0, the stroke, size, how the sheet is read, palette

## One rectangle of a moving picture: where it lies, what is cut out of the sheet, how it is turned, scaled and coloured.
class Piece:
	var bits := HIDDEN  # only HIDDEN is used
	var order := 0                 # a smaller one lies in front
	var at := Vector2.ZERO  # place of its middle
	var cut := Vector2.ZERO  # upper left corner on the sheet
	var middle := Vector2.ZERO  # point it is turned and scaled about
	var size := Vector2.ZERO  # in columns and lines
	var scale := Vector2.ONE  # below 0 = mirrored
	var colours: Array[Color] = [Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 1)]      # upper left, upper right, lower left, lower right; 1 = as the sheet has it
	var turn := 0.0  # radians, against the clock
	var place := 0                 # which of the sheets
	var kind := 0x2c  # how the sheet is read (format of the pixels)
	var palette := 0  # which colours
	var adds := false              # its light is added to what lies below, instead of covering it: the sparks
	var picture: Texture2D         # instead of the sheet
	var full := 0.0                # width of a bar when it is full
	var number: Array = []         # digits instead of the sheet, -1 = a gap, 10 = the stroke
	var tint := Color(0, 0, 0, 0)  # of the digits, if not the piece's own
	var digit: Array = DIGIT  # where the digits lie
	var text := ""                 # letters instead of the sheet
	var seen := -1                 # so many of them, -1 = all
	var shadow := Vector2.ZERO     # of the letters: how far it lies off
	var side := 0                  # of letters: 0 from the left edge of the piece, 1 in its middle, 2 up to its right edge
	var gap := 0.0                 # lines from one line of letters to the next, 0 = as high as the letters

	var to_edge := false           # in a window broader than 16:9 it goes on to the left edge of the picture

	var fresh := 1.0               # share of its opacity: below 1 while new contents come in

	var was: Array = []            # place, size, scale and opacity of the round before

	## Shows or hides it.
	func show(on := true) -> void:
		bits = bits & ~HIDDEN if on else bits | HIDDEN

	## Is it drawn? Parts for letters and digits are hidden on the disc and seen by what is written on them.
	func seen_now() -> bool:
		return not number.is_empty() or text != "" or not bits & HIDDEN

	## One colour for all four corners; 1 = as the sheet has it.
	func colour(c: Color) -> void:
		colours.fill(c)

	## How much of the bar is there.
	func share(value: int, most: int) -> void:
		if not full:
			full = size.x
		show(value > 0)
		size.x = int(full * value / maxf(most, 1))


## One moving picture that runs.
class Run:
	var move: Array  # [length, what happens at the end, pieces, keys, side]
	var time := 0.0  # rounds since it began
	var next := 0  # the key that comes next
	var often := -1                # 0 = once, whatever the file says

## One moving picture on the screen: its pieces and the movements that run on them.
class Thing:
	var pieces: Array[Piece] = []  # part n is piece n - 1
	var runs := {}                 # place among the running ones -> Run
	var at := Vector2.ZERO         # added to all
	var place := Vector2.ZERO      # and where in the picture that is
	var pieces_shown := true  # all of them
	var leaves := false            # goes when its movement is over
	var side := 0.0                # columns it moves outwards in a picture of 16:9
	var built := -1                # number of the movement that says how it is built
	var came := -1                 # movement it has come in with, -1 = none
	var _flat: PortFlat  # whose sheets they use
	static var _fields: Array[String] = []   # names of all a piece is made of, for twin()

	## Makes the pieces and lets the first key of movement `build` put them in their places.
	func _init(flat: PortFlat, build: int) -> void:
		_flat = flat
		built = build
		var m := flat.move(build)
		side = m[4]
		for i in int(m[2]):
			pieces.append(Piece.new())
		begin(build)
		runs.clear()

	## The same once more on another picture of the same pack, as it stands now and without its movements.
	func twin(flat: PortFlat) -> Thing:
		var t := Thing.new(flat, built)
		t.at = at
		t.place = place
		t.side = side
		t.pieces.clear()
		for p in pieces:
			var q := Piece.new()
			for name_of in _made_of(p):
				var v: Variant = p.get(name_of)
				q.set(name_of, v.duplicate() if v is Array else v)
			t.pieces.append(q)
		return t

	## The names of all that makes a piece, asked for once: it is a long list each time.
	static func _made_of(p: Piece) -> Array[String]:
		if not _fields:
			for of: Dictionary in p.get_property_list():
				if of.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
					_fields.append(of.name)
		return _fields

	## Part n of the game's lists is piece n - 1.
	func part(n: int) -> Piece:
		return pieces[n - 1]

	## Starts one; in the first free place if none is named. Its first key counts at once.
	func begin(n: int, place := -1, often := -1) -> int:
		if place < 0:
			place = 0
			while runs.has(place):
				place += 1
		var r := Run.new()
		r.move = _flat.move(n)
		r.often = often
		runs[place] = r
		_keys(r)
		return place

	## Ends the movement in this place.
	func stop(place: int) -> void:
		runs.erase(place)

	## Does a movement run, in this place or in any, that comes to an end? One that begins anew for ever is nothing to wait for.
	func moves(place := -1) -> bool:
		return runs.keys().any(func(k: int) -> bool: return (place < 0 or k == place) and (runs[k].move[1] == 0 or runs[k].often == 0))

	## Applies every key the time has reached.
	func _keys(r: Run) -> void:
		var keys: Array = r.move[3]
		while r.next >= 0 and r.next < keys.size() and r.time >= keys[r.next][0]:
			for c: Array in keys[r.next][1]:
				if c[0] < pieces.size():
					for w: Array in c[1]:
						_change(pieces[c[0]], int(w[0]), w[1] != 0, w[2])
			r.next += 1

	## As if the movements were over; those that begin anew stay in their first round.
	func finish() -> void:
		for k: int in runs.keys():
			var r: Run = runs[k]
			if r.move[1] == 0 or r.often == 0:
				r.time = r.move[0]
				_keys(r)
				runs.erase(k)

	## One round or part of one. At its end a movement is over (0) or begins anew (1, and 2 too). 2 means back and forth, but by a slip of the original the way back
	## starts at time 0 and is over within one round: the corner below a spoken line climbs and drops at once (Animation_Advance 00309990, Animation_Rewind 003083b0).
	func step(rounds := 1.0) -> void:
		for k: int in runs.keys():
			var r: Run = runs[k]
			var long: float = r.move[0]
			r.time += rounds
			_keys(r)
			if r.time < long:
				continue
			var end: int = r.move[1]
			if end == 0 or r.often == 0:
				runs.erase(k)
			else:
				r.time -= long
				r.next = 0
				_keys(r)

	## A colour out of four bytes; 128 is full.
	static func tone(v: int) -> Color:
		return Color(v & 255, v >> 8 & 255, v >> 16 & 255, v >> 24 & 255) / 128.0

	## Adds four bytes with a sign to a colour.
	static func _added(v: int, on: Color) -> Color:      # four bytes with a sign, kept within a byte
		var c := on
		for i in 4:
			var b := v >> 8 * i & 255
			c[i] = clampf(on[i] * 128 + (b - 256 if b > 127 else b), 0, 255) / 128.0
		return c

	## One change of a key: kind says which quality, `add` whether it is added or put in place. 0 bits, 1 order, 2 place, 3 cut, 4 middle, 5 size, 6 scale, 7 colour of all corners, 8 sheet, 9 turn, 10 colour of each corner, 11 how it is mixed with what lies below
	## (low byte of the ALPHA register: 0x48 = added, all others here are the usual 0x44). 12, the filter, is left out: pictures are always softened here.
	func _change(p: Piece, kind: int, add: bool, v: Variant) -> void:
		match kind:
			0:
				p.bits = p.bits & ~int(v[1]) | int(v[0]) & int(v[1])
			1:
				p.order = int(v) + (p.order if add else 0)
			2:
				p.at = Vector2(v[0], v[1]) + (p.at if add else Vector2.ZERO)
			3:
				p.cut = Vector2(v[0], v[1]) + (p.cut if add else Vector2.ZERO)
				if add:                                  # a step back is written as one of nearly 65536
					p.cut = Vector2(int(p.cut.x) & 0xffff, int(p.cut.y) & 0xffff)
			4:
				p.middle = Vector2(v[0], v[1]) + (p.middle if add else Vector2.ZERO)
			5:
				p.size = Vector2(v[0], v[1]) + (p.size if add else Vector2.ZERO)
				p.full = 0
			6:
				p.scale = Vector2(v[0], v[1]) + (p.scale if add else Vector2.ZERO)
			7:
				for i in 4:
					p.colours[i] = _added(int(v), p.colours[i]) if add else tone(int(v))
			8:
				var w := int(v)
				if w & 255 != 255:
					p.place = w & 255
				if w >> 8 & 255 != 255:
					p.kind = w >> 8 & 255
				elif w & 255 != 255:
					p.kind = AS_STORED                    # a sheet, but no way to read it (Sprite_SetTexture)
				p.palette = w >> 20
			9:
				p.turn = float(v) + (p.turn if add else 0.0)
			10:
				for i in 4:
					p.colours[i] = _added(int(v[i]), p.colours[i]) if add else tone(int(v[i]))
			11:
				p.adds = int(v) & 255 == ADDS


const AS_STORED := 0x1b            # a way to read a sheet: one byte a dot, as its file has it
const ADDS := 0x48                 # ALPHA register: light of the piece times its opacity, and all of what is below
const ASIDE := 4.0                 # added to the places on the sheet of a piece whose light is added: so the shader knows it
const LEAP := 60.0                 # what moves further than this in a round is not seen on its way

var between := 1.0                 # how much of the last round is over, for pictures between two rounds
var things: Array[Thing] = []  # all that is on this picture
var streak: PortHandTrail          # behind the hand, null = there is no hand here
var streak_order := 0              # where it lies among the pieces: a larger number is further behind
var _moves := {}  # number -> movement
var _righted := {}                 # path of a paper -> that of the one in its right colours, or its own when there is none
var _sheets := {}  # path -> picture
var _moved := false                # the last round changed something that is seen on its way
const YOUNG := "paper_1f"          # frame, paper and signs of the pause menu in the first ten hours; there are three older ones
const OLDER := 10 * PortState.HOUR  # rounds played after which the next of them is taken
static var _look: ShaderMaterial  # one material for all
static var _paper_age := 0               # which paper the pause menu has now, 0 to 3
var _folder := ""  # data/flat
var _pack := ""                    # the file the moving pictures come from
var _names := {}                   # place of a sheet -> its name, if the pieces come from several
var _letters: PortLetters  # the game's own letters, or plain ones
var _mods: Mods  # may replace a sheet


## name_of: the pack, for example "fight" or "common".
static func open(data: String, name_of: String, mods: Mods = null) -> PortFlat:
	var f := PortFlat.new()
	f.read(data, name_of, mods)
	return f


## Loads movements and letters; the sheets come when they are first drawn.
func read(data: String, name_of: String, mods: Mods = null) -> void:
	_folder = data.path_join("flat")
	_moves = PortKnown.json(PortKnown.tried(_folder.path_join(name_of + ".json")))
	name = name_of
	_pack = name_of
	_mods = mods
	_names = _moves.get("sheets", {"1": "common"})     # place 1 is the common sheet everywhere
	_letters = PortLetters.of(data, mods)


## Covers the whole picture, hears no mouse. The shader doubles the colour, because Godot's corners end at 1 and the game's go to twice that.
## It also adds the light of some pieces (ASIDE) and covers with all others; both in one pass, so the opacity is multiplied in here.
func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if not _look:                                        # one for all, or each page stops for it
		_look = ShaderMaterial.new()
		_look.shader = Shader.new()
		_look.shader.code = "shader_type canvas_item; render_mode unshaded, blend_premul_alpha; varying vec4 tone; varying float covers; void vertex() { tone = COLOR * 2.0; covers = 1.0; if (UV.x > %.1f) { UV.x -= %.1f; covers = 0.0; } } void fragment() { vec4 c = clamp(texture(TEXTURE, UV) * tone, 0.0, 1.0); COLOR = vec4(c.rgb * c.a, c.a * covers); }" % [ASIDE - 1, ASIDE]
	material = _look


## Was the pack exported?
func there() -> bool:
	return not _moves.is_empty()


## Movement n; an empty one when it is not there.
func move(n: int) -> Array:
	return _moves.get(str(n), [0, 0, 0, [], 0])


## Puts thing `build` on the picture.
func make(build: int) -> Thing:
	var t := Thing.new(self, build)
	things.append(t)
	return t


## Lets one go: with its last movement, or at once.
func leave(t: Thing, closing := -1) -> void:
	if closing < 0:
		things.erase(t)
		queue_redraw()
		return
	t.runs.clear()
	t.begin(closing)
	t.leaves = true


## One round of all; the places before are kept for pictures in between. Things that leave go when their movement is over.
func step() -> void:
	for t in things:
		for p in t.pieces:
			p.was = [p.at, p.size, p.scale, p.colours[0].a]
	for t in things.duplicate() as Array[Thing]:
		if t.leaves and not t.runs:
			things.erase(t)
			continue
		t.step()
	_moved = things.any(func(t: Thing) -> bool: return t.pieces.any(func(p: Piece) -> bool: return p.was and (p.at != p.was[0] or p.size != p.was[1] or p.scale != p.was[2])))
	_draw_soon()


## A round in which all movements stand still (bit 31 of the player's +14; Time_DrawStandstill, Animations_Update): nothing slides between the pictures either.
func rest() -> void:
	for t in things:
		for p in t.pieces:
			p.was = [p.at, p.size, p.scale, p.colours[0].a]
	_moved = false
	_draw_soon()


## Is drawn anew once before the next picture. Asked for in a round of the game it would be drawn behind every round, also behind one that no picture shows, and once more by show_between.
func _draw_soon() -> void:
	if Engine.is_in_physics_frame():
		set_process(true)
	else:
		queue_redraw()


## Once, when a round has asked for it.
func _process(_time: float) -> void:
	set_process(false)
	queue_redraw()


## For a picture between two rounds: u = how much of the round is over.
func show_between(u: float) -> void:
	between = u
	if _moved:
		queue_redraw()


## The small portrait of somebody in these clothes, or in the first ones; null when there is none.
func face(who: int, clothes := 1) -> Texture2D:
	for key: int in [who + (clothes - 1) / 2 * 2000, who]:
		var path := _folder.path_join("faces/%d.png" % key)
		if FileAccess.file_exists(path):
			return _open(path)
	return null


## A sheet by its path, or the mod's in its place.
func _open(path: String) -> Texture2D:
	if not _sheets.has(path):
		var from := _mods.texture_path(path.get_file().get_basename(), path) if _mods else path
		_sheets[path] = PortSheets.picture(from) if FileAccess.file_exists(path) else null
	return _sheets[path]


## One of the game's columns and lines in points of this picture.
func unit() -> Vector2:
	return Vector2(size.y, size.y) / LINES


## Sheet name_of, read this way with these colours.
func sheet(name_of: String, kind: int, palette: int) -> Texture2D:
	var path := _folder.path_join("%s_%x_%d.png" % [name_of, kind, palette])
	var better := path.replace("/paper_", "/sheet_")     # the paper of the menus in its right colours (tools/export_sheets.py)
	if better == path:
		return _open(path)
	if not _righted.has(path):                           # asked of the disc once, not for each piece in every picture
		_righted[path] = better if FileAccess.file_exists(better) else path
	return _open(_righted[path])


## The paper of the pause menu gets darker, creased and torn with the hours played (PauseMenu_Begin); windows of the field, shops and the page for saving keep the first one (FieldPage_OrderFiles).
static func grow_old(rounds: int) -> void:
	_paper_age = clampi(rounds / OLDER, 0, 3)


## The name of that paper.
static func aged() -> String:
	return "paper_%x" % (0x1f + _paper_age)


## The sheet a piece is cut from.
func _sheet(p: Piece, kind: int, palette: int) -> Texture2D:
	var from: String = _names.get(str(p.place), _pack)
	return sheet(aged() if from == YOUNG and _pack == "menu" else from, kind, palette)


## The small picture of a thing, or of a kind of weapon.
func icon(p: Piece, tile: int, palette := 0) -> void:
	p.picture = sheet("paper_24", 0x14, palette)
	p.cut = Vector2(tile & 15, tile >> 4) * 32
	p.size = Vector2(32, 32)
	p.show(p.picture != null)


## A place of this picture as the game counts.
func from_middle(p: Vector2) -> Vector2:
	return (p - size / 2) / unit()


## How far something that belongs to an edge stands further out than in the narrow picture.
func outwards(side: float) -> float:
	return signf(side) * minf(maxf((size.x / unit().x - COLUMNS) / 2, 0), absf(side))


## Draws everything; between two rounds each piece lies between its last place and the new one, for this drawing only.
func _draw() -> void:
	var real := []
	if between < 1:
		for t in things:
			for p in t.pieces:
				if p.was and p.seen_now() and (p.at != p.was[0] or p.size != p.was[1] or p.scale != p.was[2]) and p.at.distance_to(p.was[0]) < LEAP:
					real.append([p, p.at, p.size, p.scale])
					p.at = (p.was[0] as Vector2).lerp(p.at, between)
					p.size = (p.was[1] as Vector2).lerp(p.size, between)
					p.scale = (p.was[2] as Vector2).lerp(p.scale, between)
	_draw_all()
	for x: Array in real:
		x[0].at = x[1]
		x[0].size = x[2]
		x[0].scale = x[3]


## Sorts all pieces by order, those with a smaller number come last and lie in front; then letters, digits and pieces.
func _draw_all() -> void:
	var all := []
	for t in things:
		if not t.pieces_shown:
			continue
		var shift := Vector2(outwards(t.side), 0)
		for p in t.pieces:
			if p.size and p.seen_now():
				all.append([p.order, all.size(), p, t.at + t.place + shift, t._flat])
	if streak and streak.places.size() > 1:
		all.append([streak_order, all.size(), null, Vector2.ZERO, null])
	all.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or a[0] == b[0] and a[1] < b[1])
	var hand := PortControls.in_hand()                   # the signs of buttons follow it
	for x: Array in all:
		var p: Piece = x[2]
		if not p:
			_streak()
			continue
		if p.text:
			_write(p, x[3])
			continue
		if not p.number:
			if p.size.x * p.scale.x >= WHOLE:            # the dark sheet of a fight, the ground of the book of friends: as broad as the window is now
				_cover(p, x[4])
				continue
			if not (p.to_edge and _on_to_edge(p, x[4], x[3])):
				_picture(x[4], p, x[3], hand)
			continue
		var c := p.colours[0]
		if p.tint.a:
			c = Color(p.tint, c.a)
		var d := p.digit
		var wide := int(d[2].x * p.scale.y)
		for i in p.number.size():
			var n: int = p.number[i]
			if n >= 0:
				_piece(x[4]._sheet(p, d[3], d[4]), p, x[3] + Vector2(wide * i, 0), d[1] if n == 10 else d[0] + Vector2(d[2].x * n, 0), d[2], [c, c, c, c])


## The dark streak behind the hand; half the opacity goes in, for the shader doubles it.
func _streak() -> void:
	for x: Array in streak.pieces():
		var all := PackedVector2Array()
		for v: Vector2 in x[0]:
			all.append(size / 2 + v * unit())
		var old := Color(0, 0, 0, x[1] / 2)
		var new := Color(0, 0, 0, x[2] / 2)
		draw_polygon(all, [old, old, new, new])


## One piece of a sheet of `of`; the sign of a button that the player does not have in hand gives way to ours.
func _picture(of: PortFlat, p: Piece, at: Vector2, hand: String) -> void:
	var sheet_of := p.picture if p.picture else of._sheet(p, p.kind, p.palette)
	var own := [] if p.picture or not sheet_of else PortButtonSigns.instead(hand, of._names.get(str(p.place), of._pack), p.kind, p.cut, p.size)
	var ours := of._open(PortButtonSigns.path()) if own else null
	if not ours:
		_piece(sheet_of, p, at, p.cut, p.size, p.colours)
		return
	if own[2]:                                           # what stands before the sign on the same piece
		_piece(sheet_of, p, at, p.cut, Vector2(own[2], p.size.y), p.colours)
	_piece(ours, p, at + Vector2(own[2], 0) * p.scale.abs(), own[0], own[1], p.colours)


## A piece that goes on to the left edge of the window. Its sheet fades out at its sides, so its own first columns are left out; what is missing is laid down beside it in the colours of its
## left edge, mirrored, so that no seam is seen. The original knows no picture broader than 16:9, in which such a piece already begins outside. true = it is drawn, false = nothing is missing.
func _on_to_edge(p: Piece, of: PortFlat, at: Vector2) -> bool:
	var gap := p.at.x + at.x + size.x / unit().x / 2     # columns still to cover
	if gap <= 0:
		return false
	var was := [p.at, p.scale]
	var from := p.picture if p.picture else of._sheet(p, p.kind, p.palette)
	var c := p.colours
	var inner := p.cut + Vector2(FADES, 0)               # the part without its two soft sides
	var broad := p.size - Vector2(FADES * 2, 0)
	p.at.x += FADES * p.scale.x
	_piece(from, p, at, inner, broad + Vector2(FADES, 0), c)
	gap += FADES * p.scale.x
	while gap > 0:
		var part := minf(gap / absf(p.scale.x), broad.x)  # columns of the sheet
		p.at.x -= part * absf(p.scale.x)
		p.scale.x = -p.scale.x                           # every other length is mirrored
		_piece(from, p, at, inner if p.scale.x < 0 else inner + Vector2(broad.x - part, 0), Vector2(part, p.size.y), [c[0], c[0], c[2], c[2]])
		gap -= part * absf(p.scale.x)
	p.at = was[0]
	p.scale = was[1]
	return true


## A piece that is to cover the picture from edge to edge, also in a window broader than 16:9 and in one that has just been made broader.
func _cover(p: Piece, of: PortFlat) -> void:
	var broad := p.size.x * p.scale.x * maxf(size.x / unit().x / BROADEST, 1)
	var at := p.at
	p.at.x = -broad / 2
	_piece(p.picture if p.picture else of._sheet(p, p.kind, p.palette), p, Vector2.ZERO, p.cut, p.size, p.colours, Vector2(broad / p.size.x, p.scale.y))
	p.at = at


## Letters from the place of the piece on, their upper edge there. Without the game's own they are plain ones.
func _write(p: Piece, at: Vector2) -> void:
	var text := p.text if p.seen < 0 else p.text.left(p.seen)
	var c := p.colours[0]
	if p.tint.a:
		c = Color(p.tint, c.a)
	if not _letters:
		var font := ThemeDB.fallback_font
		draw_string(font, size / 2 + (p.at + at + Vector2(0, 22 * p.scale.y)) * unit(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(22 * p.scale.y * unit().y), Color(c.r, c.g, c.b, c.a) * 0.5)
		return
	var high := Vector2(whole_dots(PortLetters.CELL, p.scale.x), whole_dots(PortLetters.CELL, p.scale.y)) / PortLetters.CELL      # the letters' own scale: their size is whole, too
	var all := laid(p, text)
	for pass_of in 2:
		var tone := Color(0, 0, 0, c.a * 0.6) if pass_of == 0 else Color(c.r, c.g, c.b, c.a)
		if pass_of == 0 and not p.shadow:
			continue
		for l: Array in all:
			if l.size() == 3:
				var offset: Vector2 = l[1] + (p.shadow if pass_of == 0 else Vector2.ZERO)
				var pos := size / 2 + (p.at + at + offset) * unit()
				draw_set_transform(pos, -p.turn, high * unit())
				draw_string(ThemeDB.fallback_font, Vector2(0, 24) - p.middle, l[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, tone * 0.5)
				draw_set_transform(Vector2.ZERO)
				continue
			_piece(p.picture if p.picture else _letters.picture, p, at + l[1] + (p.shadow if pass_of == 0 else Vector2.ZERO), l[0], Vector2(PortLetters.CELL, PortLetters.CELL), [tone, tone, tone, tone], high, 0.0)


## Where the letters of this text stand: for each that is seen [its place in the picture of letters, its place beside that of the piece in columns and lines] (Text_Draw).
func laid(p: Piece, text: String) -> Array:
	var out := []
	if not _letters:
		return out
	var lines := text.split("\n")
	var broad := whole_dots(PortLetters.CELL, p.scale.x)
	var left := 0.0                                      # of a text in the middle or at the right: all its lines begin at one place (PartText_Centre, PartText_Right)
	if p.side:
		var far := 0.0                                   # the longest line, its last letter counted as broad as it is drawn, not as far as the next would stand
		for l in lines:
			if l:
				far = maxf(far, wide(l.left(-1), p.scale.x) + broad)
		left = floorf((p.size.x * p.scale.x - far) * p.side / 2)
	for i in lines.size():
		var x := left
		var y := i * (p.gap if p.gap else whole_dots(PortLetters.CELL, p.scale.y))
		for l in lines[i]:
			var cut := _letters.cut(l)
			if cut[0].x >= 0:
				out.append([cut[0], Vector2(x, y)])
			elif Mods.content.language_pack and not l.strip_edges().is_empty():
				out.append([cut[0], Vector2(x, y), l])
			x += whole_dots(cut[1], p.scale.x)
	return out


## How wide a text of this piece is, in the game's columns. Letter by letter, for each is cut to whole columns (Text_Draw).
func wide(text: String, scale_of := 1.0) -> float:
	if not _letters:
		return text.length() * 16.0 * scale_of
	var all := 0.0
	for l in text:
		all += whole_dots(_letters.cut(l)[1], scale_of)
	return all


## Dots of a letter at a scale, in whole columns or lines. The game keeps the scale as whole 4096ths (PartText_Line) and lets what lies behind the point fall away:
## 20 dots at 0.6 are 11, not 12.
static func whole_dots(dots: float, scale_of: float) -> float:
	return floorf(floorf(absf(scale_of) * 4096) * dots / 4096)


## One piece: turned, scaled, coloured at each corner. at: beside its place; cut, big: upper left corner and size in the sheet, in dots; colours: four, 0.5 is the plain picture;
## grown: its scale; edge: dots left out all round, or a line of what lies beside it on the sheet shines in where the picture is drawn larger.
func _piece(sheet: Texture2D, p: Piece, at: Vector2, cut: Vector2, big: Vector2, colours: Array, grown := p.scale, edge := 0.5) -> void:
	if not sheet:
		return
	var a := -p.middle * grown.abs()
	var b := (big - p.middle) * grown.abs()
	if p.scale.x < 0:
		var t := a.x
		a.x = b.x
		b.x = t
	if p.scale.y < 0:
		var t := a.y
		a.y = b.y
		b.y = t
	var all := PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])
	var half := size / 2
	var dot := unit()
	for i in 4:
		all[i] = half + ((all[i].rotated(-p.turn) if p.turn else all[i]) + p.at + at) * dot
	var whole := sheet.get_size()
	cut += Vector2(edge, edge)
	big -= Vector2(edge, edge) * 2
	if whole == Vector2.ONE:                             # one white point, for a piece of plain colour: read at its middle, else its right corners would lie ASIDE and add light instead of covering
		cut = whole / 2
		big = Vector2.ZERO
	var fade := Color(0.5, 0.5, 0.5, 0.5 * p.fresh)
	var tones := PackedColorArray([colours[0] * fade, colours[1] * fade, colours[3] * fade, colours[2] * fade])
	var aside := Vector2(ASIDE if p.adds else 0.0, 0)
	draw_polygon(all, tones, PackedVector2Array([cut / whole + aside, (cut + Vector2(big.x, 0)) / whole + aside, (cut + big) / whole + aside, (cut + Vector2(0, big.y)) / whole + aside]), sheet)


## Digits of a number, as many as asked for; zeros in front stay empty.
static func digits(value: int, many: int) -> Array:
	var out := []
	for i in many:
		out.push_front(value % 10 if value or i == 0 else -1)
		value /= 10
	return out
