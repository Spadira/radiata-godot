class_name PortSceneShow
extends Node
## What a scene lays over the picture besides bars and speech: sprites (layers.gd), films, the old picture that fades over the new one, the name of the place,
## and blur by distance (commands 60 to 6a, 7c, 7d, 67 kind 1, window 5, 5a; Cmd67_Fade, CrossFade_Start, Film_Start, PlaceName_ComeIn, Dof_* of the game).

const NEAR_FILM := 0x100000        # a film with a larger order lies behind the fade
const PICTURES := 30.0             # of a film, a second
const PACKED := [6, 7, 8, 9]        # films with packed sound: that does not begin while music plays (Movie_FeedSound)
const MAY_STOP := [6]              # films that a button ends; the others are seen to their end
const FILM := 3.5                  # width of the lens picture, cm

var data := ""  # folder of the converted data
var layers: PortLayers  # sprites of the scene
var cross := 0.0                   # how much of the old picture is there
var film := 0  # number of the film that runs, 0 = none
var film_at := 0.0                 # seconds
var _film_long := 0.0  # seconds
var _longs := {}  # film -> seconds
var _player: VideoStreamPlayer  # of the film
var _films := CanvasLayer.new()  # they lie on
var _screen: Control               # where the film is drawn
var music_plays := false           # told every round
var silent := false                # the sound of the film has not begun
var ghost := PortGhost.new()  # the look of a dream
var _held := true  # a button was down in the round before
var _old := TextureRect.new()  # the picture before
var _cross_wait := 0.0  # rounds until it begins to fade, below 0 = it stays
var _cross_step := 0.0  # how much of it goes in a round
var _over := CanvasLayer.new()  # the old picture and the name lie on it
var name_of_place: PortPlaceSign  # on entering a room
var _sign_of := ""  # the room whose name that is
var _lens: PortLens  # blur by distance, made when it is first needed
var blur := 0                      # bits of command 5a
var sharp_at_target := true        # what the camera looks at is sharp; as command 5a left it, also after the scene (+2c6 of the camera's lead)


## Makes the layers; nothing is seen yet.
static func open(folder: String, mods: Mods) -> PortSceneShow:
	var s := PortSceneShow.new()
	s.data = folder
	s.layers = PortLayers.open(folder, mods)
	s.add_child(s.layers)
	s.add_child(s._films)
	s.add_child(s.ghost)
	s._over.layer = 2
	s.add_child(s._over)
	s._old.set_anchors_preset(Control.PRESET_FULL_RECT)
	s._old.expand_mode = TextureRect.EXPAND_IGNORE_SIZE     # else its size would follow the points of the window, not the measure pages are laid out in
	s._old.stretch_mode = TextureRect.STRETCH_SCALE
	s._old.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._old.visible = false
	s._over.add_child(s._old)
	s.name_of_place = PortPlaceSign.over(s._over, folder, mods)
	var longs := folder.path_join("films/long.json")
	if FileAccess.file_exists(longs):
		s._longs = JSON.parse_string(FileAccess.get_file_as_string(longs))
	return s


## Something else that is drawn on the same layer.
func carry(what: Control) -> void:
	_over.add_child(what)


## The scene is over, or another begins.
func clear() -> void:
	layers.clear()
	end_film()
	ghost.set_to(0)
	cross = 0
	_old.visible = false
	blur = 0


## false = not moved over.
func command(op: int, bits: int, a: PackedInt64Array) -> bool:
	match op:
		0x7c: _film(int(a[0]) & 0xffff, int(a[2]) if a.size() > 2 else 0)
		0x7d: end_film()
		0x68:
			if bits & 1:
				ghost.set_to(PortScripts.real(int(a[0])))
			if bits & 2:
				return false
		0x5a:
			blur = bits & 7
			sharp_at_target = bits & 4 != 0
		0x67: _cross(float(int(a[0]) & 0xffff), 0.0 if not int(a[0]) >> 16 & 1 else -1.0 if int(a[1]) & 0xffff == 0xffff else float(int(a[1]) & 0xffff))
		_: return layers.command(op, bits, a)
	return true


## Keeps the picture as it is now and lets it fade over the new one. rounds: how long, wait: before it begins.
func _cross(rounds: float, wait: float) -> void:
	if rounds <= 0 or PortSkip.now:
		return
	cross = 1
	_cross_wait = wait
	_cross_step = 1 / rounds
	if DisplayServer.get_name() != "headless":
		_old.texture = PortKeptPicture.of(get_viewport(), _old)
		_old.modulate.a = 1
		_old.visible = true


## Begins film n; its order says whether it lies before or behind the dark. A film that is not there is passed over. Without a window only its time runs.
func _film(n: int, order: int) -> void:
	if film or n == 0 or PortSkip.now:                   # in a skipped scene it is over at once
		return
	var file := data.path_join("films/%d.ogv" % n)
	if n in [8, 9] and not FileAccess.file_exists(file) and FileAccess.file_exists(data.path_join("films/pending")) and is_inside_tree():
		var wait := CanvasLayer.new()
		wait.layer = 120
		wait.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(wait)
		var shade := ColorRect.new()
		shade.color = Color(0.02, 0.03, 0.05, 0.94)
		wait.add_child(shade)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var message := Label.new()
		message.text = "Preparing this film…\nKeep Setup running or restart it to resume."
		message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		shade.add_child(message)
		message.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var tree := get_tree()
		var previous := tree.paused
		tree.paused = true
		wait.tree_exiting.connect(func() -> void: tree.paused = previous, CONNECT_ONE_SHOT)
		film = n
		while not FileAccess.file_exists(file) and film == n:
			await tree.create_timer(0.25, true, false, true).timeout
		wait.queue_free()
		if film != n:
			return
		film = 0
	if not FileAccess.file_exists(file):
		return
	if n in [8, 9] and not _longs.has(str(n)):
		var latest: Variant = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("films/long.json")))
		if latest is Dictionary:
			_longs = latest
	film = n
	film_at = 0
	silent = n in PACKED
	_film_long = _longs.get(str(n), 10.0)
	_films.layer = 0 if order > NEAR_FILM else 4
	if DisplayServer.get_name() == "headless":
		return
	PortFilmAhead.order(file, true)
	_player = VideoStreamPlayer.new()
	var stream := VideoStreamTheora.new()
	stream.file = file
	_player.stream = stream
	_player.expand = true
	_player.size = Vector2.ONE
	_player.modulate.a = 0                               # only its picture is needed
	_player.bus = PortSettings.bus("music")
	_films.add_child(_player)
	_screen = PortFilmPane.of(_player)
	_films.add_child(_screen)
	_player.play()


## Where the film is after this round, in seconds. The scene asks the film itself: picture and sound of a film keep their speed while turbo makes three rounds out of one, and a film counted in rounds
## was over then after a third of its length. The original counts the pictures that were shown, too (Film_Update, Wait_GoesOn). Behind its last picture, and without a window, the time of the rounds goes on.
func _film_time() -> float:
	if _player and _player.is_playing():
		return maxf(film_at, _player.stream_position)
	return film_at + (1.0 / Engine.physics_ticks_per_second if _player else 1 / 60.0)


## A pause: the film stands in its picture and is silent, or goes on. Its pane would let it go on by itself.
func stand(on: bool) -> void:
	if _player:
		_screen.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
		_player.paused = on


## The film is over.
func end_film() -> void:
	film = 0
	if _player:
		PortFilmAhead.drop((_player.stream as VideoStreamTheora).file)
		_player.queue_free()
		_player = null
		_screen.queue_free()
		_screen = null


## Condition 11 of a wait: 0 until it is over, 1 until it has begun, 2 until that picture.
func film_met(what: int, picture: float) -> bool:
	return not film or what == 1 and film_at > 0 or what == 2 and film_at * PICTURES >= picture


## Window 5: 0 to 3 = not there, coming, standing, going.
func sign_state() -> int:
	return name_of_place.state()


## 7 is all a script has to say: it fills the sign, and with that it comes in (Cmd1b_Window).
func sign_order(order: int, a: PackedInt64Array, room: String) -> void:
	match order:
		7:
			_sign_of = room
			name_of_place.say(PortPage.said(data, "rooms", room), a.size() < 2 or int(a[1]) >> 1 & 1 == 1)
		8: name_of_place.held = true
		9: name_of_place.held = false
		12: name_of_place.go()
		2: close_sign()


## The name is only for the room it was said in; in another one it is gone at once, unless it is held (PlaceName_IsLeft 003905c0).
func sign_leaves(room: String) -> void:
	if name_of_place.visible and not name_of_place.held and room != _sign_of:
		close_sign()


## The name of the place goes at once.
func close_sign() -> void:
	name_of_place.visible = false


## One round: sprites, film, fading, name.
func step() -> void:
	layers.step()
	if film:
		film_at = _film_time()
		silent = silent and music_plays
		if _player:
			_player.volume = 0.0 if silent else 1.0
		var held := PortPad.down("cross") or PortPad.down("circle") or PortPad.down("start")
		if film_at >= _film_long or film in MAY_STOP and held and not _held:
			end_film()
		_held = held
	if cross > 0:
		if _cross_wait > 0:
			_cross_wait -= 1
		elif _cross_wait == 0:
			cross = maxf(cross - _cross_step, 0)
			_old.modulate.a = cross
			_old.visible = cross > 0 and _old.texture != null
	name_of_place.round_done()


## Blur by distance, as the lens makes it. half: half the width of the picture at distance 1.
func lens(camera: Camera3D, shot: PortShot, half: float, blur := self.blur) -> void:
	if not blur & 1 or not shot.on or half <= 0:
		if _lens:
			_lens.visible = false
		return
	if not _lens:
		_lens = PortLens.new()
		camera.add_child(_lens)
	var focal := FILM / (2 * half)
	var stop: float = shot.numbers[PortShot.LENS] if shot.numbers[PortShot.LENS] > 0 else 2.8
	var sharp: float = shot.eye.distance_to(shot.target) if blur & 4 else shot.numbers[PortShot.FOCUS] if shot.numbers[PortShot.FOCUS] > 0 else 10000.0
	sharp = maxf(sharp, focal * 2)
	_lens.set_to(sharp / 100, focal * focal / (sharp - focal) * 128 / (2 * stop * FILM), blur & 2 != 0)
