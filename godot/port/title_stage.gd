class_name PortTitleStage
extends PortPeople
## What is seen and heard of the title: the firm's name, the poem with its pictures, the name of the game with the pen, and the film when nobody does anything.
## Title_ShowLogo and script 100 (hexadecimal) of room 3de; data/title of tools/export_title.py.
## The script does what it does in the original, except for the buttons: which line is chosen, the page itself knows (title.gd).

signal arrived                     # the menu can be used
signal film_over                   # nobody did anything, and the film has been shown

const ROOM := "3de"  # where it is
const SCRIPT := 0x100  # that runs it
const VIEW := 44.53                # degrees across a 4:3 picture; measured in a picture of the original
const RAIL := 2                    # the camera of the pictures
const IDLE := 192                  # word of the script where its half minute of waiting begins anew
const MENU := 198                  # and where it asks for buttons
const ALONE := 355                # and from where on it asks no more: nobody did anything, it grows dark and the film comes
const MENU_TIME := 3109.0          # of the room's movement, when the name of the game stands
const LOGO := [30.0, 120.0, 30.0]  # rounds: comes, stays, goes
const QUICK := 15.0                # rounds in which it comes, or goes, with cross held
const CURSOR := "EVA_CuMove"       # pen and line hang on it
const CAPTIONS := {"New game": "TitleCaption1", "Continue": "TitleCaption2"}      # the lines the original has pictures of
const FIRST_LINE := -46.0          # height of the first of our lines, and how far apart they are; the original has two, 37 apart
const LINE := 21.5  # from line to line
const SMALLER := 0.82             # than there, so that five of them stand above the line about the rights
const BESIDE := -4.87              # a caption above its line
const LEFT := 293.0                # where they begin, across the picture
const DEEP := -5651.9  # how far back the lines stand
const DIM := 0.3                   # a line that is not chosen
const PALE := 0.4                  # how solid one is that cannot be
const WORDS := 0.72                # size of the letters beside those of the pictures
const EDGE := 39.0                 # from the middle of a caption to its left edge
const FRONT := ["L_licensee", "TitleCaption1", "TitleCaption2", "cuLine", "cosorPen01"]      # lie over the town
const GLIDE := 6.0                 # rounds from line to line
const SKIPS := 0x4000              # the button, as the script asks for it
const SETTINGS_PIECE := 0x26       # music of the settings, at the title only
const SETTINGS_LOUD := 25000.0     # its loudness, of 32767
const SETTINGS_END := 45.0         # rounds in which it fades when they are closed
const GOES_DARK := 20.0            # rounds in which the picture goes before a game begins
const MUSIC_ENDS := 45.0           # and the music (script 100 of the room, word 355)

var skip := false                  # a button was pressed
var quiet := false                 # a page lies over it: it does not get bored
var in_settings := false           # the settings are open: they have a piece of their own
var _title_piece := []             # number and loudness of the music before them; empty = theirs does not play
var _piece_before := []            # the same of the music that was faded out before a new game; the settings that follow give it back
var camera := Camera3D.new()  # of the title
var _room: Room  # town and pictures
var _run: PortScripts.Run  # the script
var _rail: PortRails.Rail  # way of the camera
var _veil := ColorRect.new()  # black over everything
var _gone := Callable()            # called once when it is dark before a game
var _logo := TextureRect.new()  # the firm's name
var _logo_age := 0.0  # rounds since it came, INF = over
var _logo_comes := 30.0            # rounds in which it comes
var _logo_goes := 0.0              # rounds in which it goes, 0 = it stays yet
var _logo_from := 0.0              # its age when it began to go
var _film: VideoStreamPlayer  # null = none runs
var _film_pane: PortFilmPane       # its picture
var _old := TextureRect.new()  # the picture before, going slowly
var _old_step := 0.0  # how much of it goes in a round
var _there := false  # the menu can be used
var _pale := {}                    # part -> how solid a line is that cannot be chosen
var _lines: Array[Held] = []       # how bright each line is
var _heights: Array[Held] = []  # how high each line stands
var _pen: Held  # height of the pen
var _words: Array[Label] = []      # lines the original has no picture of; null = it has
var _words_on: CanvasLayer  # layer they are written on


## A value that goes to another one in some rounds; stands in the place of a finished movement.
class Held:
	extends PortTrack
	var from := 0.0  # where it begins
	var to := 0.0  # where it goes
	var gone := GLIDE  # rounds of that
	var rest := Vector3.ZERO           # the other two numbers of a place; without a place it is a grey
	var is_place := false  # a height, else a brightness

	## Its value in this round.
	func now() -> float:
		return lerpf(from, to, smoothstep(0, 1, gone / GLIDE))

	## To x, within GLIDE rounds or at once.
	func send(x: float, at_once := false) -> void:
		if x != to or at_once:
			from = x if at_once else now()
			to = x
			gone = GLIDE if at_once else 0.0

	## As a track gives it, whatever the time.
	func place(_t: float) -> Vector3:
		return Vector3(rest.x, now(), rest.z) if is_place else Vector3.ONE * now()


## null = not converted; then the title stays plain.
static func open_title(folder: String, with: Mods) -> PortTitleStage:
	var home := folder.path_join("title")
	var at := home.path_join("rooms").path_join(ROOM)
	if not FileAccess.file_exists(at.path_join("walk.json")) or not FileAccess.file_exists(folder.path_join("scripts/rooms/%s.json" % ROOM)):
		return null
	var s := PortTitleStage.new()
	s._room = Room.open(home, ROOM, with)
	if not s._room:
		return null
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(at.path_join("walk.json")))
	s.data = folder
	s.mods = with
	s.state = PortState.new()
	s.scripts.state = s.state
	s.scripts.stage = s
	s._of_room = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("scripts/rooms/%s.json" % ROOM)))
	s._tree = info["tree"]
	s.ground = PortGround.open(info)
	s.motion = PortMotion.open(at, info, 0)
	for p: PortMotion.Part in s.motion.parts.values():
		if p.by_order:                                   # not to be seen before their time
			s.motion._set_values(p, 0)
	s.air = PortAir.open(info, s.motion)
	for r in PortRails.open(info).rails:
		if r.number == RAIL:
			s._rail = r
	s.add_child(s._room)
	s.add_child(s.message)                               # says nothing here, but goes when the title goes
	s.add_child(s.sound)
	s.sound.open(folder, with)
	var logo := home.path_join("logo.png")
	if FileAccess.file_exists(logo):
		s._logo.texture = ImageTexture.create_from_image(Image.load_from_file(with.texture_path("title-logo", logo)))
	return s


## Camera, veil, firm's name and the picture before; pen and captions are drawn over the town.
func _ready() -> void:
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.near = 0.1
	camera.far = 1500
	PortFraming.on(camera)
	add_child(camera)
	var layer := CanvasLayer.new()
	layer.layer = 0
	add_child(layer)
	for r: TextureRect in [_old, _logo]:
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_old.set_anchors_preset(Control.PRESET_FULL_RECT)
	_old.visible = false
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_veil.color = Color.BLACK
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_words_on = layer
	_room._know()
	for n: String in FRONT:
		var i := motion._names.find(n)
		if _room._live.has(i):
			(_room._live[i][0] as GeometryInstance3D).sorting_offset = 20
	layer.add_child(_old)
	layer.add_child(_veil)
	layer.add_child(_logo)
	begin()


## The lines of the page in place of the original's two: each [name, may be chosen].
func set_lines(all: Array, at: int) -> void:
	for i in all.size():
		var bright := Held.new()
		bright.send(1.0 if i == at else DIM, true)
		_lines.append(bright)
		var part: String = CAPTIONS.get(all[i][0], "")
		if part:
			var p: PortMotion.Part = _keep(part, bright, "colour")
			if not all[i][1]:
				_pale[motion._names.find(part)] = PALE
			p.size *= SMALLER
			p.place.z -= EDGE * (1 - SMALLER)
			var high := Held.new()
			high.is_place = true
			high.rest = p.place
			high.send(FIRST_LINE + i * LINE + BESIDE, true)
			_keep(part, high, "place")
			_words.append(null)
			continue
		var l := Label.new()
		l.text = all[i][0]
		l.add_theme_font_size_override("font_size", 40)
		_words_on.add_child(l)
		_words_on.move_child(l, 0)
		_words.append(l)
	_pen = Held.new()
	_pen.is_place = true
	_pen.rest = (motion.parts[motion._names.find(CURSOR)] as PortMotion.Part).place
	_pen.send(FIRST_LINE + at * LINE, true)
	_keep(CURSOR, _pen, "place")
	_choices = all


var _choices := []  # lines of the page: [name, may be chosen]


## Puts a value of ours in the place of a track of this part. what: "place" or "colour".
func _keep(part: String, by: Held, what: String) -> PortMotion.Part:
	var i := motion._names.find(part)
	var p: PortMotion.Part = motion.parts[i]
	p.tracks = p.tracks.filter(func(t: Array) -> bool: return t[0] != what)
	p.tracks.append([what, -1, by])
	if not i in motion._always:
		motion._always.append(i)
	return p


## The pen goes to another line.
func move_to(at: int) -> void:
	for i in _lines.size():
		_lines[i].send(1.0 if i == at else DIM)
	_pen.send(FIRST_LINE + at * LINE)
	motion.play("EVA_TitleCursol", 26, 1, 2, 1, 0)
	touched()


## Which line lies under the mouse, -1 = none.
func under(point: Vector2) -> int:
	for i in _lines.size():
		var spot := _line_at(i)
		var high := _line_at(1).y - _line_at(0).y
		if absf(point.y - spot.y) < high / 2 and point.x > spot.x - high and point.x < spot.x + high * 4:
			return i
	return -1


## Where line i begins in the picture, in points.
func _line_at(i: int) -> Vector2:
	return PortFraming.seen_at(camera, Vector3(DEEP, 910.747 - FIRST_LINE - i * LINE - BESIDE, -LEFT) * 0.01)


## From the firm's name on.
func begin() -> void:
	_there = false
	_logo_age = 0.0 if _logo.texture else INF
	_logo_goes = 0
	_logo.modulate.a = 0
	dark = 1
	_dark_to = 1
	_run = null
	_paint_parts()


## Without anything before it, for tests and when one comes back from a page.
func at_once() -> void:
	_logo_age = INF
	state.set_flag(0x3a2, 1, 1)
	_step_script()
	_step_script()
	if _run and _run.pc < MENU:                          # it waits until the picture has come
		_step_script()
	dark = 0
	_dark_to = 0
	_say_there()


## Tells once that the menu can be used.
func _say_there() -> void:
	if not _there:
		_there = true
		arrived.emit()


## Can the menu be used?
func there() -> bool:
	return _there


## Somebody has done something: the half minute begins anew.
func touched() -> void:
	if _there and _run and _run.pc:
		_run.waits.clear()
		_run.pc = IDLE


## The settings begin their piece once no other change of the music is under way, and end it themselves when they close (Settings_Build, Settings_StartClose). The original then runs the title from its beginning, which orders its piece anew; here the title still stands, so the piece from before follows at once.
func _settings_music() -> void:
	if in_settings and not _title_piece and not sound.changing():
		_title_piece = [sound.places[0].number, sound.places[0].loud] if sound.places[0].number or not _piece_before else _piece_before
		_piece_before = []
		sound.music(0, SETTINGS_PIECE, SETTINGS_LOUD, 0, 0)
		sound.back_to(0)
	elif not in_settings and _title_piece:
		sound.music(0, _title_piece[0], _title_piece[1], SETTINGS_END, 0)
		sound.back_to(0)
		_title_piece = []


## A game was chosen: the picture grows dark; then(): it is.
func grow_dark(then: Callable) -> void:
	_gone = then
	_piece_before = [sound.places[0].number, sound.places[0].loud]
	sound.clear(0, MUSIC_ENDS)


## It is dark already, by a page that lay over it, and stays so; also in this picture, whose sheets are written already.
func stay_dark() -> void:
	dark = 1
	_veil.modulate.a = 1


## Back from there.
func grow_bright() -> void:
	dark = 0
	_dark_to = 0


## One round: the film, or the firm's name, or the script of the room. After the film it all begins anew.
func _physics_process(_delta: float) -> void:
	_settings_music()
	sound.step(0)
	if _gone.is_valid():
		if dark < 1:
			dark = minf(dark + 1 / GOES_DARK, 1)
			return
		var then := _gone
		_gone = Callable()
		then.call()
		return
	if _film:
		if skip or not _film.is_playing():
			PortFilmAhead.drop((_film.stream as VideoStreamTheora).file)
			_film.queue_free()
			_film_pane.queue_free()
			_film = null
			skip = false
		return
	if _logo_age < INF:
		_step_logo()
		return
	if dark != _dark_to:
		dark = move_toward(dark, _dark_to, _dark_step)
	if quiet:
		touched()
	_step_script()
	if _run and _run.pc >= ALONE:
		_there = false                                   # a press now ends the film and chooses nothing behind it
	elif _run and _run.pc > IDLE and not _there and dark == 0:
		_say_there()
	if not _run or not _run.pc:                          # the film has been shown
		film_over.emit()
		begin()


## One round of the firm's name. It always comes whole, in half the time when cross is held as it begins; while it stays, cross held or a press makes it go in half the time (Title_ShowLogo).
func _step_logo() -> void:
	var hurried := skip or PortPad.down("cross")
	skip = false
	if _logo_age == 0:
		_logo_comes = QUICK if hurried else LOGO[0]
	_logo_age += 1
	if not _logo_goes and _logo_age > _logo_comes:
		if _logo_age >= _logo_comes + LOGO[1]:
			_logo_goes = LOGO[2]
			_logo_from = _logo_age
		elif hurried:                                    # the fade makes its first step at once (Fades_Start)
			_logo_goes = QUICK
			_logo_from = _logo_age - 1
	_logo.modulate.a = clampf(1 - (_logo_age - _logo_from) / _logo_goes if _logo_goes else _logo_age / _logo_comes, 0, 1)
	if _logo_goes and _logo_age >= _logo_from + _logo_goes:
		_logo_age = INF
		_logo.modulate.a = 0


## One round of the script, with the button if one was pressed, and of what moves.
func _step_script() -> void:
	if not _run:
		_run = scripts.start(3, SCRIPT, 1)
		if not _run:
			return
	pressed = SKIPS if skip and not _there else 0
	skip = false
	held_down = 0
	for h: Held in _lines + [_pen]:
		if h:
			h.gone = minf(h.gone + 1, GLIDE)
	scripts.step()
	motion.step(0)
	air.step(0)
	air.show()
	_paint_parts()


## The script asks for the time of the film with the kind of wait only films have; here it stands still meanwhile.
func command(op: int, bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	match op:
		0x4d:                                            # it means a caption that is not in the room any more
			return true
		0x4e:                                            # the number a part holds for scripts now
			for p: Array in motion.parts[motion._names.find(_name(a.slice(1)))].tracks:
				if p[0] == "mark":
					scripts.write(int(a[0]) & 0xffff, int(p[2].number(motion.time)), r)
			return true
		0x67 when bits >> 4 == 1:
			_keep_picture(int(a[0]) & 0xffff)
			return true
		0x7c:
			_show_film(int(a[0]) & 0xffff)
			return true
	return super(op, bits, a, r)


## Scripts of this room; people have none here.
func words_of(kind: int, number: int, _who: int) -> Array:
	return _of_room.get(str(number), []) if kind == 3 else []


## The picture as it is now goes slowly over the new one.
func _keep_picture(rounds: int) -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	_old.texture = PortKeptPicture.of(get_viewport(), _old)
	_old.modulate.a = 1 - dark
	_old.visible = true
	_old_step = 1.0 / maxi(rounds, 1)
	dark = 0
	_dark_to = 0


## Plays film n over the whole picture. Without a window or the file it is over at once.
func _show_film(n: int) -> void:
	var file := data.path_join("films/%d.ogv" % n)
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists(file):
		return
	PortFilmAhead.order(file, true)
	_film = VideoStreamPlayer.new()
	var stream := VideoStreamTheora.new()
	stream.file = file
	_film.stream = stream
	_film.expand = true
	_film.size = Vector2.ONE
	_film.modulate.a = 0                                 # only its picture is needed
	_film.bus = PortSettings.bus("music")
	_veil.get_parent().add_child(_film)
	_film_pane = PortFilmPane.of(_film)
	_veil.get_parent().add_child(_film_pane)
	_film.play()


## Colours of the parts after a round, and the camera.
func _paint_parts() -> void:
	for n: int in looks:
		motion.show_node(n, looks[n])
	var anew := motion.paint(_room)
	for n: int in looks:
		if not n in anew:
			anew.append(n)
	looks.clear()
	for n in anew:
		var c := motion.colour(n)
		c.w *= _pale.get(n, 1.0)
		_room.paint_node(n, c, false, motion.tint(n))


## Every picture: parts, veil, camera and the lines the original has no picture for.
func _process(_delta: float) -> void:
	motion.show(_room, Engine.get_physics_interpolation_fraction())
	_veil.modulate.a = 1.0 if _logo_age < INF else dark
	if _old.visible:
		_old.modulate.a -= _old_step * _delta * 60
		_old.visible = _old.modulate.a > 0
	var size := get_viewport().get_visible_rect().size
	var s := size.y / 480
	_logo.size = Vector2(398, 62) * s
	_logo.position = (size - _logo.size) / 2
	var from: Vector3 = PortRails.Rail.at(_rail.eye, motion.time)
	var to: Vector3 = PortRails.Rail.at(_rail.target, motion.time)
	camera.look_at_from_position(Vector3(from.x, -from.y, -from.z) * 0.01, Vector3(to.x, -to.y, -to.z) * 0.01)
	camera.fov = rad_to_deg(2 * atan(tan(deg_to_rad(VIEW) / 2) * 0.75 * size.x / size.y))
	var on := motion.time >= MENU_TIME
	for i in _words.size():
		var l := _words[i]
		if l:
			l.visible = on
			l.scale = Vector2(0.66, 1.0) * s * WORDS
			l.position = _line_at(i) - Vector2(0, l.size.y * l.scale.y / 2)
			l.self_modulate = Color.WHITE * _lines[i].now()
			l.self_modulate.a = 1.0 if _choices[i][1] else PALE
	RenderingServer.global_shader_parameter_set("drop_near", 0.0)
