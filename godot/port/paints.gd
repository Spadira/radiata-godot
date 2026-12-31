class_name PortPaints
extends RefCounted
## The pictures rooms and figures are painted with. Making room for a new one on the graphics card costs the game 2.4 ms however small it is, and 10 for a large one, while painting over one of the same
## measure costs 0.06 (measured with the card busy). So places for them are laid out while the title stands and in the dark between rooms, a picture nobody shows any more stays until its place is needed, and whoever asks for one
## that is still there gets the same. A picture from here is shared: nobody may paint on it.

const LAID_OUT := {                # width, height -> so many places from the start, all together 121 MB; the share each measure has in data/textures, and never fewer than two full rooms need
	Vector2i(128, 128): 180, Vector2i(128, 64): 140, Vector2i(128, 256): 72, Vector2i(256, 256): 64, Vector2i(64, 64): 48, Vector2i(256, 128): 40, Vector2i(256, 512): 20,
	Vector2i(512, 256): 24, Vector2i(512, 512): 14, Vector2i(64, 16): 14, Vector2i(64, 32): 14, Vector2i(512, 128): 8, Vector2i(256, 64): 8, Vector2i(128, 512): 6, Vector2i(128, 16): 6}
const EACH := 6.0                  # ms of a picture of the game that are spent on laying out

static var seen := false           # a room is to be seen: nothing is laid out until it is dark again
static var made := 0               # places made since the program began, for checks
static var painted := 0            # pictures put into a place that was there already
static var found := 0              # asked for while it was still there
static var _lock := Mutex.new()    # threads paint too, all below is only touched with it
static var _places := {}           # measure -> [Place, ..], the one asked for last stands last, those still empty first
static var _by_file := {}          # file and when it was written -> Place
static var _to_lay := []           # [measure, how many] still to be laid out
static var _alone := -1            # references a picture has that nobody shows


## Room for one picture on the graphics card.
class Place:
	var picture: ImageTexture
	var file := ""                 # what it shows, "" = nothing yet


## The picture in this file with its smaller copies, null if there is none. Any thread may ask. Without a window every picture is new: there painting over does nothing.
static func of(path: String) -> ImageTexture:
	if DisplayServer.get_name() == "headless":
		var plain := _read(path)
		return ImageTexture.create_from_image(plain) if plain else null
	var key := "%s %d" % [path, FileAccess.get_modified_time(path)]      # a mod may be changed while one plays
	_lock.lock()
	var got := _still_there(key)
	_lock.unlock()
	if got:
		return got
	var image := _read(path)                             # the longest part, so others may go on meanwhile
	if not image:
		return null
	_lock.lock()
	var before := made
	got = _still_there(key)                              # another thread may have been faster
	if not got:
		got = _put(key, image)
	var new := made > before
	_lock.unlock()
	if new:
		PortStock.breathe()
	return got


## The picture as the file has it, and its smaller copies.
static func _read(path: String) -> Image:
	var image := Image.load_from_file(path)
	if image:
		image.generate_mipmaps()
	return image


## That picture if its place has not been painted over since.
static func _still_there(key: String) -> ImageTexture:
	var p: Place = _by_file.get(key)
	if not p:
		return null
	found += 1
	_to_the_end(p)
	return p.picture


## Paints it into the place nobody has shown for longest, an empty one before all others, or makes a new one.
static func _put(key: String, image: Image) -> ImageTexture:
	var to: Place = null
	for p: Place in _places.get(_measure(image), []):
		if _references(p) == _alone:
			to = p
			break
	if to:
		_by_file.erase(to.file)
		to.picture.update(image)
		painted += 1
	else:
		to = _make(image)
	to.file = key
	_by_file[key] = to
	_to_the_end(to)
	return to.picture


## A new place that shows this.
static func _make(image: Image) -> Place:
	var p := Place.new()
	p.picture = ImageTexture.create_from_image(image)
	if _alone < 0:
		_alone = _references(p)
	(_places.get_or_add(_measure(image), []) as Array).append(p)
	made += 1
	return p


## How many hold its picture, with whatever asking for it adds.
static func _references(p: Place) -> int:
	return p.picture.get_reference_count()


## It was asked for just now.
static func _to_the_end(p: Place) -> void:
	var all: Array = _places[Vector3i(p.picture.get_width(), p.picture.get_height(), p.picture.get_format())]
	all.erase(p)
	all.append(p)


## Width, height and way of storing: a place fits only what agrees in all three.
static func _measure(image: Image) -> Vector3i:
	return Vector3i(image.get_width(), image.get_height(), image.get_format())


## Lays the first places out, a few in each picture, once for the whole program.
static func lay_out() -> void:
	if made or _to_lay or DisplayServer.get_name() == "headless":
		return
	for of_size: Vector2i in LAID_OUT:
		_to_lay.append([of_size, LAID_OUT[of_size]])
	(Engine.get_main_loop() as SceneTree).process_frame.connect(_some)


## Once a picture: as many as EACH allows, one at least.
static func _some() -> void:
	if seen:
		return
	var until := Time.get_ticks_usec() + int(EACH * 1000)
	_lock.lock()
	while _to_lay:
		var next: Array = _to_lay[-1]
		var p := _make(Image.create_empty(next[0].x, next[0].y, true, Image.FORMAT_RGBA8))
		var all: Array = _places[Vector3i(next[0].x, next[0].y, Image.FORMAT_RGBA8)]
		all.pop_back()
		all.push_front(p)                                # before those that show something already
		next[1] -= 1
		if not next[1]:
			_to_lay.pop_back()
		RenderingServer.force_sync()                     # else the time it takes is not seen here
		if Time.get_ticks_usec() >= until:
			break
	_lock.unlock()
	if not _to_lay:
		(Engine.get_main_loop() as SceneTree).process_frame.disconnect(_some)
