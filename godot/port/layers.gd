class_name PortLayers
extends CanvasLayer
## The flat pictures scripts put over the scene: three layers of fifty sprites, pictures for them, changes over a time, and moving pictures out of a file
## (commands 60 to 66, 69 and 6a; Cmd62_Sprite, Sprite_Animate and Script_ResetSprites of the game). Made by tools/export_scene_pictures.py.

const MANY := 50  # sprites in a layer
const SHOWN := 0x80000000          # this bit hides a sprite
const PICTURED := 0x10000000  # it has a picture; without this bit it is one colour
const KINDS := {1: 0x1b, 2: 0x24, 3: 0x2c}  # how a picture is read: number in the script -> format
const ALL_WIDE := 640.0  # columns of the game's picture

## A layer: the sprites that are mixed with what lies behind, and those that are added to it.
class Sheet extends PortFlat:
	var by_place := {}                 # texture place -> name of the picture in it

	## The picture a sprite shows, in its palette if that was exported by itself; plain white for one that has only a colour.
	func _sheet(p: PortFlat.Piece, kind: int, palette: int) -> Texture2D:
		if not p.bits & PICTURED:
			return blank()
		var called: String = by_place.get(p.place, "")
		var way := _folder.path_join("%s_%x_%d.png" % [called, kind, palette])
		return _open(way) if FileAccess.file_exists(way) else _open(_folder.path_join(called + ".png"))

	static var _blank: ImageTexture  # one white point, for all

	## That white point; made when it is first asked for.
	static func blank() -> Texture2D:
		if not _blank:
			var i := Image.create(1, 1, false, Image.FORMAT_RGBA8)
			i.fill(Color.WHITE)
			_blank = ImageTexture.create_from_image(i)
		return _blank

## One change over time of a sprite: place, colour, size or turn.
class Change:
	var layer := 0  # of the sprite
	var sprite := 0  # 0 to 49
	var kind := 0                      # 6 place in the picture, 7 colour, 8 place, 9 size, 10 turn
	var part := 0  # x or y, or which of the four colour numbers
	var from: Array[float] = []        # what it was when the order came; of a colour for each corner
	var by := 0.0  # how much it changes in all
	var steps := 1                     # it moves on in multiples of this only, but for size and turn
	var time := 0.0  # rounds since it began
	var rounds := 1.0  # rounds it takes
	var back := false                  # the time runs backwards
	var again := false                 # begins anew at its end, or turns round
	var over := false                  # shows its last value once more, then it goes
	var smooth := false  # slow at both ends

static var _bright: ShaderMaterial  # look of the sprites that are added
var _mix: Array[Sheet] = []  # a sheet for each layer: what is mixed
var _add: Array[Sheet] = []  # and what is added
var _all: Array = []                   # per layer the fifty sprites
var _changes: Array[Change] = []  # those that run
var _files := {}                       # place -> number of the moving pictures loaded there
var _moving := {}                      # [layer, place, number, run] -> run

# Cmd64 addresses the original sprite array, independently of the draw batches.
class LayerRun extends PortFlat.Thing:
	var shift := 0

	func _change(p: PortFlat.Piece, kind: int, add: bool, v: Variant) -> void:
		super(p, kind, add, v)
		if kind == 2 and not add:
			displace(p)

	func displace(p: PortFlat.Piece) -> void:
		if shift:
			p.at = Vector2(PortLayers._half(int(p.at.x) + shift, 0), PortLayers._half(int(p.at.y) + shift, 0))
var _pictures := {}  # place -> name of the picture there
var data := ""
var mods: Mods


## The look of sprites that are added. One of its own: that of the pages is shared by all of them. from: any flat thing, which has that one.
static func bright(from: PortFlat) -> ShaderMaterial:
	if not _bright:
		_bright = ShaderMaterial.new()
		_bright.shader = Shader.new()
		_bright.shader.code = from.material.shader.code.replace("covers = 1.0", "covers = 0.0")      # all of it is light that is added (PortFlat.ADDS)
	return _bright


## Three layers with fifty hidden sprites each, over the scene and under the messages.
static func open(folder: String, with: Mods) -> PortLayers:
	var l := PortLayers.new()
	l.data = folder
	l.mods = with
	l.layer = 3
	for i in 3:
		var many := []
		for two: Array in [l._mix, l._add]:
			var s := Sheet.new()
			s._folder = folder.path_join("flat")
			s._mods = with
			s.by_place = l._pictures
			s.things.append(PortFlat.Thing.new(s, -1))
			if is_same(two, l._add):                      # not ==: at first both are empty, and then equal
				s.material = bright(s)
			l.add_child(s)
			two.append(s)
		for k in MANY:
			var p := PortFlat.Piece.new()
			l._mix[i].things[0].pieces.append(p)
			many.append(p)
		l._all.append(many)
	l.visible = false
	return l


## Everything away: a new scene, or none.
func clear() -> void:
	_changes.clear()
	_moving.clear()
	for many: Array in _all:
		for p: PortFlat.Piece in many:
			p.show(false)
	_seen()


## Visible only while something is shown or moves; all sheets are drawn anew.
func _seen() -> void:
	visible = _all.any(func(many: Array) -> bool: return many.any(func(p: PortFlat.Piece) -> bool: return not p.bits & SHOWN)) or not _moving.is_empty()
	for s: Sheet in _mix + _add:
		s.queue_redraw()


## Lower (0) or upper (1) half of a word, with its sign.
static func _half(w: int, which: int) -> int:
	var x := w >> 16 * which & 0xffff
	return x - 65536 if x > 32767 else x


## false = not moved over.
func command(op: int, bits: int, a: PackedInt64Array) -> bool:
	match op:
		0x60:
			var n := int(a[0]) & 0xffff
			_pictures[bits & 31] = "scene_%d_%d" % [int(a[0]) >> 16 & 255, n] if n else ""
		0x61:
			_files[bits & 31] = int(a[0]) & 0xffff
		0x62: _sprite(bits & 3, a)
		0x63:
			var from := 0
			var to := MANY
			if not bits & 0x80:
				from = int(a[0]) & 0xffff
				to = mini(from + (int(a[0]) >> 16), MANY) if int(a[0]) >> 16 else MANY
			if bits & 7 > 2:
				return true
			for i in range(from, to):
				_all[bits & 7][i].show(false)
			if bits & 0x40:
				_changes = _changes.filter(func(c: Change) -> bool: return c.layer != bits & 7 or c.sprite < from or c.sprite >= to)
		0x64: _start(bits, a)
		0x65:
			_stop(bits >> 2 & 31, int(a[0]) & 0xffff)
		0x66:
			_mix[bits & 3].z_index = clampi(int(a[0]) - 100, -500, 500)
			_add[bits & 3].z_index = _mix[bits & 3].z_index
		0x69:
			if bits & 7 < 3:
				for p: PortFlat.Piece in _all[bits & 7]:
					p.place = bits >> 3
		0x6a:
			var c := Change.new()
			c.layer = bits & 3
			c.sprite = int(a[0]) & 0xffff
			var how := int(a[0]) >> 16
			c.kind = 6 + (bits >> 4)
			c.part = how & 3
			c.smooth = how & 0x1000 != 0
			c.back = how & 0x2000 != 0
			c.again = how >> 14 & 3 != 0 and int(a[3]) >> 16 & 0xffff != 0
			c.rounds = PortScripts.real(int(a[1]))
			c.by = PortScripts.real(int(a[2]))
			c.steps = maxi(int(a[3]) & 0xffff, 1)
			c.time = c.rounds - 1 if c.back else 0.0
			if c.sprite < MANY and c.layer < 3 and c.kind <= 10:
				c.from = _now(c)
				_changes.append(c)
		_: return false
	_seen()
	return true


## Command 62: sets values of one sprite. Top byte of the first word: which; each of its low bits says that a value follows, in this order: bits, order, place, palette and kind, corner in the picture, middle, size, colour, scale, turn, added or mixed (Cmd62_Sprite).
func _sprite(which: int, a: PackedInt64Array) -> void:
	var w := int(a[0])
	if which > 2 or w >> 24 >= MANY:
		return
	var p: PortFlat.Piece = _all[which][w >> 24]
	var read := [1]                                      # the next word; in a list, for a function like the one below keeps a number of its own and would read the same word each time
	var next := func() -> int:
		var k: int = read[0]
		read[0] = k + 1
		return int(a[k]) if k < a.size() else 0
	if w & 1:
		p.bits = next.call()
	if w & 2:
		p.order = next.call()
	if w & 4:
		var v: int = next.call()
		p.at = Vector2(_half(v, 0), _half(v, 1))
	if w & 8:
		var v: int = next.call()
		p.palette = v & 255
		p.kind = KINDS.get(v >> 8 & 15, 0)
	if w & 16:
		var v: int = next.call()
		p.cut = Vector2(v & 0xffff, v >> 16)
	if w & 32:
		var v: int = next.call()
		p.middle = Vector2(v & 0xffff, v >> 16)
	if w & 64:
		var v: int = next.call()
		p.size = Vector2(v & 0xffff, v >> 16)
	if w & 128:
		p.colour(PortFlat.Thing.tone(next.call()))
	if w & 256:
		p.scale.x = PortScripts.real(next.call())
		p.scale.y = PortScripts.real(next.call())
	if w & 512:
		p.turn = PortScripts.real(next.call())
	if w & 1024:
		var adds: bool = next.call() & 255 == 1
		var here: Array = _add[which].things[0].pieces
		if adds != here.has(p):
			var from := _mix if adds else _add
			from[which].things[0].pieces.erase(p)
			(_add if adds else _mix)[which].things[0].pieces.append(p)
	if not p.bits & PICTURED and p.at.x <= -ALL_WIDE / 2 and p.size.x >= ALL_WIDE:      # one colour over the whole picture: over a wide one too
		p.at.x = -ALL_WIDE
		p.size.x = ALL_WIDE * 2


## Moving pictures out of a loaded file, with the sprites of the layer.
func _start(bits: int, a: PackedInt64Array) -> void:
	var place := bits >> 2 & 31
	var on := bits & 3
	if on > 2 or not _files.has(place):
		return
	var s := _mix[on]
	var file := data.path_join("flat/scene_moves_%d.json" % _files[place])
	if not FileAccess.file_exists(file):
		return
	s._moves = JSON.parse_string(FileAccess.get_file_as_string(file))
	var n := int(a[0]) & 0xffff
	if int(s._moves.get(str(n), [0, 0, 0])[2]) + (int(a[0]) >> 16 & 0xffff) >= MANY:      # one that would fill the layer to its last sprite does not begin either (Cmd64_FlatAnimation)
		return
	var first := int(a[0]) >> 16 & 0xffff
	var run := LayerRun.new(s, -1)
	run.pieces.assign(_all[on].slice(first))
	for i in int(s._moves.get(str(n), [0, 0, 0])[2]):
		run.pieces[i].place = place
	run.begin(n)
	if bits & 0x80 and a.size() > 1:
		run.shift = _half(a[1], 0)
		for p in run.pieces:
			run.displace(p)
	_moving[[on, place, n, run]] = run


## Command 65: ends moving picture n of the file in this place, in every layer; its sprites stay as they are. Without a number, or when there is no such picture in that place, all of all files end
## (Cmd65_FlatAnimationStop, Animations_StopFile): 501:5 and 800:1 name a place that holds none.
func _stop(place: int, n: int) -> void:
	var file := data.path_join("flat/scene_moves_%d.json" % _files.get(place, 0))
	var known: bool = n != 0 and _files.has(place) and FileAccess.file_exists(file) and PortKnown.json(file).has(str(n))
	for k: Array in _moving.keys():
		if not known or k[2] == n and _files.get(k[1], -1) == _files[place]:
			_moving.erase(k)


## One round of all changes and moving pictures: the value of the time before, then the time moves on (SpriteMove_Step, Animation_Advance).
## Slip of the original: one that should repeat is deleted at its first end, before it has shown its last value (Animations_Update takes the -1 for "over").
func step() -> void:
	if not visible and not _changes:                     # changes run on hidden sprites too: 701:4 and 703:6 wait for one
		return
	for c in _changes.duplicate() as Array[Change]:
		var u := clampf(c.time / c.rounds, 0, 1) if c.rounds > 0 else 1.0
		_set_to(c, c.by * (u * u * (3 - 2 * u) if c.smooth else u))
		if c.over:
			_changes.erase(c)
			continue
		c.time += -1 if c.back else 1
		if c.time > 0 and c.time < c.rounds:
			continue
		if c.again:
			_changes.erase(c)
			continue
		c.time = 0.0 if c.back else c.rounds
		c.over = true
	for k: Array in _moving.keys():
		var t: LayerRun = _moving[k]
		if not t.runs:
			_moving.erase(k)
		else:
			t.step()
	_seen()


## What the quality is that the change is about; of a colour at each corner, 0 to 255.
func _now(c: Change) -> Array[float]:
	var p: PortFlat.Piece = _all[c.layer][c.sprite]
	match c.kind:
		6: return [p.cut[c.part & 1]]
		7:
			var out: Array[float] = []
			for i in 4:
				out.append(roundf(p.colours[i][c.part] * 128))
			return out
		8: return [p.at[c.part & 1]]
		9: return [p.scale[c.part & 1]]
	return [p.turn]


## Sets the quality to so much more than it was at the beginning; a colour stays between 0 and 255 (SpriteMove_Step 00308f90).
func _set_to(c: Change, more: float) -> void:
	var p: PortFlat.Piece = _all[c.layer][c.sprite]
	for i in c.from.size():
		var first := int(c.from[i])
		var whole := int(0.5 + c.from[i] + more) - first
		whole += first - whole % c.steps
		match c.kind:
			6: p.cut[c.part & 1] = whole
			7: p.colours[i][c.part] = clampi(whole, 0, 255) / 128.0
			8: p.at[c.part & 1] = whole
			9: p.scale[c.part & 1] = c.from[i] + more
			10: p.turn = c.from[i] + more


## Wait of kind c: does something of a sprite still move? 255 = any.
func busy(which: int, sprite: int, kind: int) -> bool:
	return _changes.any(func(c: Change) -> bool: return which in [255, c.layer] and sprite in [255, c.sprite] and kind in [255, c.kind]) or kind == 255 and not _moving.is_empty()
