class_name PortBusts
extends CanvasLayer
## The live picture of the one who speaks, at the left or right edge: a copy of the figure in the same movement, seen by a camera of its own
## (texts 14.0 and 14.1, command 8b; TalkPortraits_Show, _Aim, _SetCameras, TalkPortrait_HoldBody, Message_SortSpeakers of the game). Made by tools/export_busts.py.
## What he holds and what hangs on him is copied with him (TalkPortrait_CopyParts 002ef9c0); the original hangs a thing that hangs on a carried one in no place, here it goes with that one.

const ANGLE := 30.0                # across a picture of 4:3
const POINTS := 576.0              # width of the picture the shift is counted in
const COMES := 2.0                 # rounds before it is seen, and before it begins to go
const STAYS := 65535               # instead of these rounds: it stays until it is taken away
const GOES := 5.0  # rounds it takes to fade
const KEPT := 4                    # copies that stay ready
const WIDEST := 16 / 9.0           # width of the picture by its height up to which the original knows it
const LOWEST := 0.1  # solidity below which it is not drawn at all

## One figure from the chest upwards beside the words, in a small world of its own that is drawn as a picture.
class Bust:
	var who := 0  # figure: person, the copy in the bits above 16
	var side := 0                      # 0 left, 1 right
	var kind := 0  # how the figure is cut out, 0 to 2, from the line's order
	var figure: Person
	var file := ""  # of the figure, to use the copy again
	var arms: PortWeapons              # what he holds, once more
	var arms_of: PortWeapons           # and whose copy that is
	var hung := {}                     # figure that hangs on him, or on what hangs on him -> [its file, copy, its colours, its sparks]
	var sparks: PortMarkSparks         # the particles of his body, those of the copy alone
	var view := SubViewport.new()
	var eye := Camera3D.new()
	var picture := TextureRect.new()
	var holder := Control.new()        # cuts it off
	var age := 0.0  # rounds since it came
	var comes := COMES                 # rounds of it that are over before it is seen
	var leaves := -1.0                 # rounds since it was sent away, below 0 = stays
	var waits := COMES                 # rounds until it begins to go
	var fade := GOES  # rounds it takes to go
	var clear := 1.0  # how solid it is, 0 to 1
	var of: PortActor                  # whose copy it is
	var paint: PortPaint               # the colours it was made with, and what is ordered for copies since; null = plain

var eyes := {}                     # file -> where the camera stands for the other kind of picture, that of a call in a fight
var cut := Rect2()                 # and what is seen of it
var carries := Callable()          # figure -> [what he holds (PortWeapons) or null, everybody who hangs on him]; none = nobody carries anything
var _all: Array = [null, null]         # by side
static var _over_nothing: Shader
var _made := {}                    # file -> copies that are not used
var _of := {}  # data/scripts/busts.json: measures of the figures, and orders of the lines
var data := ""
var mods: Mods
var orders: Array = []             # of the line that is up: per page [how the speaker is shown, [speaker, what] ..]
var _line := -1                    # which of all lines is up (PortMessage.begun), -1 = none
var _done := -1                    # page whose orders have been carried out
var _who: Array = []               # figures of the line that is up
var _sides: Array = []             # for each of them the side of his picture: 0 left, 1 right; found once, when the line begins
var _stay: Array = []              # and how many rounds his picture stays after his turn
var _spoke := -1                   # which of them spoke last, -1 = nobody yet


## Reads which lines have pictures. Without the file nobody gets one.
static func open(folder: String, with: Mods) -> PortBusts:
	var b := PortBusts.new()
	b.data = folder
	b.mods = with
	b.layer = 4
	var file := folder.path_join("scripts/busts.json")
	b._of = PortKnown.take(file) if FileAccess.file_exists(file) else {"figures": {}, "lines": {}}
	return b


## Is there a figure with this number, even one with nothing to see?
func has_file(number: int) -> bool:
	return _of["figures"].has(str(number))


## Before a line begins: which text it is from.
func line(from: String, number: int) -> void:
	orders = _of["lines"].get(from, {}).get(str(number), [])


## A line has begun: who has a picture already keeps it, and where each stands decides the sides, once for the whole line (Message_Start).
func _begin(message: PortMessage, actor_of: Callable, eye: Vector3, target: Vector3) -> void:
	if _line == message.begun:
		return
	_end()
	_line = message.begun
	_done = -1
	_spoke = -1
	_who = message._speakers.duplicate()
	_stay = _who.map(func(who: int) -> int:
		var b := _picture_of(who)
		return STAYS if b and b.leaves < 0 else int(COMES))
	_sides = sides(_who.map(func(who: int) -> float:
		var a: Variant = actor_of.call(who)
		return _beside(a.at, eye, target) if a else 0.0))      # nobody there counts as in the middle


## The line is over: the pictures of all who had to do with it go, but those that are meant to stay (Message_Close).
func _end() -> void:
	if _line >= 0:
		for n in _who.size():
			_goes(n)
	_line = -1


## One round. actor_of: figure, person with the copy above 16 -> PortActor or null. Without a message nothing but the coming and going (calls in a fight order their picture themselves).
func step(message: PortMessage, actor_of: Callable, eye: Vector3, target: Vector3) -> void:
	if message and not message.up:
		_end()
	elif message:
		_begin(message, actor_of, eye, target)
		if _done != message._page:
			_done = message._page
			_page(orders[_done] if _done < orders.size() else [1], message, actor_of)
	for i in 2:
		var b: Bust = _all[i]
		if not b:
			continue
		b.age += 1
		if b.paint:
			b.paint.step()
		if b.arms and b.arms.weapon:
			b.arms.weapon.step_fades()
		_step_sparks(b, b.sparks, actor_of.call(b.who) as PortActor)
		for p: Variant in b.hung:
			var x: Array = b.hung[p]
			if x[2]:
				x[2].step()
			if is_instance_valid(p):
				_step_sparks(b, x[3], p as PortActor)
		if b.leaves >= 0:
			b.leaves += 1
			if b.leaves > b.waits and b.leaves <= b.waits + 1:
				_third_whole(b, 2)
			b.clear = clampf(1 - (b.leaves - b.waits) / maxf(b.fade, 1), 0, 1)
		if b.clear <= 0 or not actor_of.call(b.who):
			_drop(i)


## Does his live portrait stand at the right? false without one.
func at_right(who: int) -> bool:
	return _all[1] != null and _all[1].who == who


## Will his live portrait stand at the right on this page? false without one. The page's own orders count although they are carried out only later in the round: in the text they stand before the
## answers (14.0 and 14.1 before 15.4), and a portrait counts from its order on (TalkPortrait_Start 002f03b0 notes at once that it is shown; MessageCmd_Choice 002f1cd0 asks for that and for its side).
func will_be_right(who: int, page: int, message: PortMessage, actor_of: Callable, eye: Vector3, target: Vector3) -> bool:
	_begin(message, actor_of, eye, target)
	var side := -1
	for i in 2:
		if _all[i] and _all[i].who == who:
			side = i
	var all: Array = orders[page] if page < orders.size() else [1]
	var each := [[_who.find(message.speaker()), int([1, 0, 2, 3][int(all[0])])]] if all[0] >= 0 else []      # [which of the line, what as in _order]
	for o: Array in all.slice(1):
		each.append([int(o[0]) - 1, int(o[1])])
	for x: Array in each:
		var n: int = x[0]
		if x[1] < 1 or x[1] > 3 or n < 0 or n >= _who.size() or not _can(actor_of.call(_who[n])):
			continue
		var there: int = x[1] - 2 if x[1] > 1 else _sides[n]
		if _who[n] == who:
			side = there
		elif side == there:                              # another one takes his place
			side = -1
	return side == 1


## What a page orders: the picture of the one before goes, even if it is the same one, and his own comes (MessageCmd_Speaker); then what is said of single ones (MessageCmd_Portrait, _PortraitTime).
func _page(page: Array, message: PortMessage, actor_of: Callable) -> void:
	if page[0] >= 0:
		_goes(_spoke)
		_spoke = _who.find(message.speaker())
		_order(int([1, 0, 2, 3][int(page[0])]), _spoke, actor_of)
	for o: Array in page.slice(1):
		var n := int(o[0]) - 1
		if n < 0 or n >= _who.size():
			continue
		if o[1] < 0:
			_stay[n] = int(o[2])
		elif o[1] == 0:
			_goes(n, true)
		else:
			_order(int(o[1]), n, actor_of)


## Does the name on this page stand at the right? Only opposite a picture at the left (MessageCmd_Plate).
func name_right(page: int, message: PortMessage, actor_of: Callable, eye: Vector3, target: Vector3) -> bool:
	return side_of(page, message, actor_of, eye, target) == 0


## Where the picture of who speaks on this page stands: 0 left, 1 right, -1 = there is none.
func side_of(page: int, message: PortMessage, actor_of: Callable, eye: Vector3, target: Vector3) -> int:
	_begin(message, actor_of, eye, target)
	var how := int(orders[page][0]) if page < orders.size() else 1
	var who := message.speaker()
	var n := _who.find(who)
	if how in [0, 2, 3] and n >= 0 and _can(actor_of.call(who)):
		return 0 if how == 2 or how == 0 and _sides[n] == 0 else 1
	for i in _all.size():
		if _all[i] and _all[i].who == who:
			return i
	return -1


## what: 0 nothing, 1 on the side where he stands, 2 left, 3 right. n: which of the line.
func _order(what: int, n: int, actor_of: Callable) -> void:
	if what > 0 and what < 4 and n >= 0:
		show_of(_who[n], what - 2 if what > 1 else _sides[n], 0, actor_of)


## The picture of one of the line goes when his time is over; not if it is meant to stay, unless the text says so (Message_HidePortrait).
func _goes(n: int, always := false) -> void:
	if n < 0 or n >= _who.size() or _stay[n] == STAYS and not always:
		return
	var b := _picture_of(_who[n])
	if b and b.leaves < 0:
		_leave(b, GOES, _stay[n])


## His picture, null = he has none.
func _picture_of(who: int) -> Bust:
	for b: Bust in _all:
		if b and b.who == who:
			return b
	return null


## Can there be a picture of him?
func _can(a: Variant) -> bool:
	return a is PortActor and a.moves and a.moves._file


## This person's picture goes at once.
func hide_of(who: int) -> void:
	for i in 2:
		if _all[i] and _all[i].who == who:
			_drop(i)


## Has he a picture up, also one that is fading? His figure then has a copy (+54 of the actor), which the marks for "out of the picture" ask for.
func shows(who: int) -> bool:
	return _all.any(func(b: Bust) -> bool: return b != null and b.who == who)


## This person's picture fades in so many rounds.
func leave_of(who: int, fade: float, waits := COMES) -> void:
	for b: Bust in _all:
		if b and b.who == who and b.leaves < 0:
			_leave(b, fade, waits)


## All of them go at once, without fading (TalkPortraits_RemoveAll with 0, 0).
func away() -> void:
	_line = -1
	for i in 2:
		_drop(i)


## Begins the going of one: so many rounds later it fades.
func _leave(b: Bust, fade: float, waits := COMES) -> void:
	b.leaves = 0
	b.waits = waits
	b.fade = fade


## How far beside the middle of the picture a place is, below 0 = at the right.
static func _beside(at: Vector3, eye: Vector3, target: Vector3) -> float:
	var ahead := Vector3(target.x - eye.x, 0, target.z - eye.z).normalized()
	return (at - eye).dot(Vector3(-ahead.z, 0, ahead.x))   # heights grow downwards in the game's numbers, so left and right are changed over


## The side for each of these places beside the middle: the outermost two get 100 and -100, those between them their share of the way; from 0 on it is the right (Message_SortSpeakers).
## Two slips of the original are kept: the share begins at 0 only if one is below 0, and it is one byte with a sign.
static func sides(beside: Array) -> Array:
	if beside.size() == 1:
		return [int(beside[0] < 0)]
	var lo: float = beside.min() if beside else 0.0
	var hi: float = beside.max() if beside else 0.0
	var out := beside.map(func(x: float) -> int:
		if x == lo:
			return 100
		if x == hi:
			return -100
		return _byte(-_byte(int(200 * (x - minf(lo, 0)) / (hi - lo) - 100))))
	if out and out.min() == out.max():                   # all alike: the first one is moved by 1
		out[0] += 1 if out[0] < 0 else -1
	return out.map(func(x: int) -> int: return int(x >= 0))


## What a byte with a sign keeps of a number.
static func _byte(x: int) -> int:
	return (x + 128 & 255) - 128


## The colours and the opacity a fight gives by itself do not count in his picture: who calls out while he glows or fades is as usual there (Shout_IsOver 203bcc40).
func plain_of(who: int) -> void:
	for b: Bust in _all:
		if b and b.who == who and b.paint:
			b.paint.set_out(PortPaint.COLOUR, PortActor.GLOWS, [], Vector3.INF, Vector3.ONE, 0, false, false)
			b.paint.set_out(PortPaint.OPACITY, PortPaint.OURS, [], Vector3.INF, Vector3.ONE, 0, false, false)


## A picture of `who` at the side (0 left, 1 right). If he already has one there it only stays; at the other side the same picture changes over. A copy that is ready is used again,
## since building a figure takes longer than a picture may. comes: rounds before it is seen. The original hides a new one until its second TalkPortrait_Update, and how much later than
## the order that is depends on who orders: words of a text come behind it in World_Update, a script before it, a call in a fight behind it and with only every second round a picture.
func show_of(who: int, side: int, kind: int, actor_of: Callable, comes := COMES) -> void:
	var a: PortActor = actor_of.call(who) as PortActor
	if not _can(a):
		return
	for i in 2:
		var b: Bust = _all[i]
		if b and b.who == who:
			if b.leaves > b.waits:
				_third_whole(b, -1)
			b.leaves = -1
			b.clear = 1
			if i == side:
				return
			if b.kind == kind:                           # he stands at the other side at once, without the rounds a new one waits (TalkPortraits_Show)
				_all[i] = null
				_drop(side)
				b.side = side
				_all[side] = b
				return
			_drop(i)
	_drop(side)
	if DisplayServer.get_name() == "headless":           # only noted who is where
		var noted := Bust.new()
		noted.who = who
		noted.side = side
		noted.kind = kind
		noted.comes = comes
		noted.of = a
		noted.paint = _paint_of(a)
		_all[side] = noted
		return
	var file: String = a.moves._file
	var ready: Array = _made.get(file, [])
	var figure: Person = ready.pop_back() if ready else Person.open(data, file, mods)
	if not figure:
		return
	var b := Bust.new()
	b.who = who
	b.side = side
	b.kind = kind
	b.comes = comes
	b.file = file
	b.figure = figure
	b.of = a
	b.paint = _paint_of(a)
	figure.visible = true
	for n: int in figure.casters:
		figure.casters[n].visible = false
	b.view.own_world_3d = true
	b.view.transparent_bg = true
	b.view.msaa_3d = get_viewport().msaa_3d
	b.view.add_child(figure)
	b.eye.projection = Camera3D.PROJECTION_FRUSTUM
	b.eye.keep_aspect = Camera3D.KEEP_WIDTH
	b.view.add_child(b.eye)
	b.eye.current = true
	if kind != 1:
		b.picture.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.holder.clip_contents = kind == 1
	b.holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.picture.visible = false
	add_child(b.view)
	b.holder.add_child(b.picture)
	add_child(b.holder)
	b.picture.texture = b.view.get_texture()
	b.sparks = _sparks_of(b, a, file)
	_all[side] = b


## The particles for a copy of `a` in this picture; null = he has none. They begin with none alive (Scene_BuildShared 00235cf0).
func _sparks_of(b: Bust, a: PortActor, file: String) -> PortMarkSparks:
	if not a.sparks:
		return null
	var s := PortMarkSparks.of_body(data, mods, file)
	if s:
		s.copied(a.sparks)
		s.particles.alone()
		b.view.add_child(s)
		if not b.picture.material:                           # light over nothing has no solidity: the picture comes multiplied with its own already
			b.picture.material = ShaderMaterial.new()
			b.picture.material.shader = over_nothing()
	return s


## The sheet of a portrait with sparks, made once (warm.gd).
static func over_nothing() -> Shader:
	if not _over_nothing:
		_over_nothing = Shader.new()
		_over_nothing.code = "shader_type canvas_item; render_mode unshaded, blend_premul_alpha; uniform float clear = 1.0; void fragment() { COLOR = texture(TEXTURE, UV) * clear; }"
	return _over_nothing


## One round of them; none while the copy is hidden, in its first rounds (TalkPortrait_Start 002f03b0, EmitterInModel_Update 00313280).
static func _step_sparks(b: Bust, s: PortMarkSparks, a: PortActor) -> void:
	if s and a and a._is and not a.numb and b.age > b.comes:
		s.body_step(a.moves, a.own._time if a.own else float(a.rounds), a._is, true)


## Between two rounds, in the colours of the copy.
static func _show_sparks(s: PortMarkSparks, paint: PortPaint, u: float) -> void:
	if s:
		s.particles.show_between(u)
		var c := paint.tone(-1) if paint else Vector4.ONE
		s.particles.colour(Color(c.x, c.y, c.z, c.w))


## The colours a copy of him gets now. The camera makes one that stands in its way go by the third opacity: a copy made meanwhile keeps that for good (a slip of the original, CameraFade_Update 00292160).
static func _paint_of(a: PortActor) -> PortPaint:
	var p := PortPaint.of_copy(a.paint)
	if a.seen < 1:
		if not p:
			p = PortPaint.of_moves(a.moves)
		p._put(PortPaint.OPACITY, 2, [], Vector3.ONE * a.seen)
	return p


## The picture itself goes by the third opacity, which begins at 1 whatever it was. ends: fades of which opacity are over, -1 = of all (TalkPortrait_FadeOut 002ef4f0, _StopFade 002ef450).
func _third_whole(b: Bust, ends: int) -> void:
	if b.paint:
		b.paint.end(PortPaint.OPACITY, ends)
		b.paint._put(PortPaint.OPACITY, 2, [], Vector3.ONE)


## Command 32 with bit 31 for `p`: it reaches the pictures of him, of his copies, and what is copied with them.
func colour_of(p: PortActor, w: PackedInt64Array, bits: int, part: String, rounds: float) -> void:
	for b: Bust in _all:
		if not b:
			continue
		if b.of == p or b.of and b.of.copy_of == p:
			if not b.paint:
				b.paint = PortPaint.of_moves(b.of.moves)
			b.paint.order(w, bits, part, rounds)
		if b.arms and b.arms.weapon and is_instance_valid(b.arms_of) and b.arms_of.weapon == p:
			b.arms.weapon.colour(w, bits, part, rounds)
		if b.hung.has(p):
			if not b.hung[p][2]:
				b.hung[p][2] = PortPaint.of_moves(p.moves)
			b.hung[p][2].order(w, bits, part, rounds)


## Colours onto a copy, if they have changed.
static func _dye(on: Person, paint: PortPaint) -> void:
	if paint and paint.changed:
		paint.changed.clear()
		on.dye(paint.tone)
		on.colours_over(paint.over)


## Takes the picture away; the copy of the figure is kept for the next time unless there are too many.
func _drop(i: int) -> void:
	var b: Bust = _all[i]
	_all[i] = null
	if b and not b.figure:
		for x: Node in [b.view, b.eye, b.picture, b.holder]:
			x.free()
	if not b or not b.figure:
		return
	b.view.remove_child(b.figure)
	if b.paint:                                          # plain again for the next one
		b.figure.dye(func(_n: int) -> Vector4: return Vector4.ONE)
		b.figure.colours_over(func(_n: int) -> Dictionary: return {})
	var ready: Array = _made.get_or_add(b.file, [])
	if _made.size() > KEPT:
		_made.erase(b.file)
		for other: Person in ready:                      # nobody else knows of them
			other.free()
		b.figure.queue_free()
	else:
		ready.append(b.figure)
	b.view.queue_free()
	b.holder.queue_free()


## What he carries stands in his picture as it does in the room, hidden or not: what is new gets a copy, what is gone loses it (TalkPortrait_CopyParts, _DropParts 002ef8f0).
func _carry(b: Bust, a: PortActor, u: float) -> void:
	var has: Array = carries.call(b.who)
	if b.arms_of != has[0] or b.arms and not is_instance_valid(b.arms_of):      # one let go of counts as equal to none
		if b.arms:
			b.arms.queue_free()
		b.arms_of = has[0]
		b.arms = b.arms_of.again(a.moves) if b.arms_of else null
		if b.arms:
			b.view.add_child(b.arms)
			if b.arms.weapon and b.arms_of.weapon:
				b.arms.weapon.paint = _paint_of(b.arms_of.weapon)
				b.arms.weapon.clear = b.arms_of.weapon.clear
	if b.arms:
		b.arms.show_like(b.arms_of, a, u, b.paint)
	var gone := b.hung.duplicate()
	for x: PortActor in has[1]:
		var file := x.moves._file if x.moves else ""
		if not file or x._is.is_empty() or x._is.size() != x._was.size():
			continue
		if b.hung.has(x) and b.hung[x][0] == file:
			gone.erase(x)
		else:
			b.hung[x] = [file, Person.open(data, file, mods), _paint_of(x), _sparks_of(b, x, file)]
			if b.hung[x][1]:
				b.view.add_child(b.hung[x][1])
				for n: int in b.hung[x][1].casters:
					b.hung[x][1].casters[n].visible = false
		var copy: Person = b.hung[x][1]
		if copy:
			copy.visible = x.shown
			var places: Array[Transform3D] = []
			for i in x._is.size():
				places.append(PortActor.between_rounds(x._was[i], x._is[i], u))
			copy.stand(places)
			_dye(copy, b.hung[x][2])
			if b.hung[x][3]:
				b.hung[x][3].visible = x.shown
			_show_sparks(b.hung[x][3], b.hung[x][2], u)
			if x.face:
				x.face.show(copy)
	for x: PortActor in gone:
		for i in [1, 3]:
			if gone[x][i]:
				gone[x][i].queue_free()
		if b.hung[x][1] == gone[x][1]:
			b.hung.erase(x)


## The copies that are ready hang in no tree: they go with the portraits. Every fight has portraits of its own.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for i in 2:                                       # without a window a picture is only noted and stands in no tree
			if _all[i] and not _all[i].figure:
				_drop(i)
		for ready: Array in _made.values():
			for figure: Person in ready:
				figure.free()
		_made.clear()


## Between two rounds: the copies stand like the ones they are of.
func show_between(u: float, actor_of: Callable) -> void:
	var whole := get_viewport().get_visible_rect().size
	for b: Bust in _all:
		var a: PortActor = actor_of.call(b.who) as PortActor if b and b.figure else null
		if not a or not a._is or a._is.size() != a._was.size():
			continue
		var size := Vector2(minf(whole.x, whole.y * WIDEST), whole.y) if b.kind == 1 else whole      # the frame of a call does not go further in than at 16:9, and he stays in it
		b.view.size = Vector2i(size)
		var now: Array[Transform3D] = []
		for i in a._is.size():
			now.append(PortActor.between_rounds(a._was[i], a._is[i], u))
		b.figure.stand(now)
		_dye(b.figure, b.paint)
		_show_sparks(b.sparks, b.paint, u)
		if a.face:
			a.face.show(b.figure)
		if carries.is_valid():
			_carry(b, a, u)
		if b.kind == 1:
			b.holder.position = cut.position
			b.holder.size = cut.size
			b.picture.position = -cut.position
			b.picture.size = size
		var values: Array = eyes.get(b.file.get_slice("_", 0), [-60, 140, 300]) if b.kind == 1 else _of["figures"].get(b.file.get_slice("_", 0), [-60, 140, 300, 0, 0, 0])
		var at := a.moves.bust_base(data, now)
		var where := at * Vector3(0, values[1] * 0.01, 0)
		var back := at.basis * Vector3(0, 0, -maxf(values[2], 1) * 0.01)
		b.eye.look_at_from_position(where + back, where, Vector3.UP)
		var half := tan(minf(deg_to_rad(ANGLE) / 2 * size.x / size.y / (4 / 3.0), 1.4))
		b.eye.near = LOWEST
		b.eye.far = 100
		b.eye.size = 2 * half * LOWEST
		b.eye.frustum_offset.x = 3 * absf(values[0]) / POINTS * b.eye.size * (1 if b.side == 0 else -1)
		b.picture.visible = b.age > b.comes
		if b.picture.material:
			(b.picture.material as ShaderMaterial).set_shader_parameter("clear", b.clear)
		else:
			b.picture.modulate.a = b.clear
