class_name PortLetters
## The game's own letters (tools/export_screens.py): 32 dots each, their widths, and a font of them for everything that is written with labels.
## Without the picture nothing here is there, and the plain letters stay.

const CELL := 32  # dots from letter to letter in the picture
const SPACE := 12.0                # Text_Width: a space is always so wide
const ROW := 16  # letters in a row
const LOW := 11                    # dots left out above and below in the font, where hardly a letter has any

static var _all := {}              # folder -> the letters, or null

var picture: Texture2D  # all letters
var font: FontFile  # for labels
var _of := {}                      # letter -> [place in the picture, width]


## The letters of this folder; null without the exported picture. A mod may replace it as "letters".
static func of(data: String, mods: Mods = null) -> PortLetters:
	if not _all.has(data):
		_all[data] = null
		var path := data.path_join("flat/letters")
		if FileAccess.file_exists(path + ".png") and FileAccess.file_exists(path + ".json"):
			var l := PortLetters.new()
			var image := Image.load_from_file(mods.texture_path("letters", path + ".png") if mods else path + ".png")
			l._read(image, JSON.parse_string(FileAccess.get_file_as_string(path + ".json")))
			_all[data] = l
	return _all[data]


## From now on labels are written with them. What they lack comes from the plain ones.
static func use(data: String, mods: Mods = null) -> void:
	var l := of(data, mods)
	if l:
		ThemeDB.get_default_theme().default_font = l.font


## all: [letter, width] in the order of the picture. Makes the font: each letter twice as high as it is stored, with its own width.
func _read(image: Image, all: Array) -> void:
	image.convert(Image.FORMAT_RGBA8)
	picture = ImageTexture.create_from_image(image)
	for i in all.size():
		if not _of.has(all[i][0]):
			_of[all[i][0]] = [i, float(all[i][1])]
	if _of.has("”"):
		_of["\""] = _of["”"]                              # the texts in data/ write the plain sign; on the disc it is this one before and behind the words
	font = FontFile.new()                                # twice as high as wide, as the game writes nearly everywhere
	var tall := image.duplicate() as Image
	tall.resize(image.get_width(), image.get_height() * 2, Image.INTERPOLATE_BILINEAR)
	var size := CELL * 2 - LOW * 2
	var at := Vector2i(size, 0)
	font.fixed_size = size
	font.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_ENABLED
	font.generate_mipmaps = true
	font.set_texture_image(0, at, 0, tall)
	font.set_cache_ascent(0, size, size * 0.8)
	font.set_cache_descent(0, size, size * 0.2)
	for c: String in _of:
		var n := c.unicode_at(0)
		var i: int = _of[c][0]
		font.set_glyph_advance(0, size, n, Vector2(_of[c][1], 0))
		font.set_glyph_offset(0, at, n, Vector2(0, -size * 0.8 - LOW))
		font.set_glyph_size(0, at, n, Vector2(CELL, CELL * 2))
		font.set_glyph_uv_rect(0, at, n, Rect2(i % ROW * CELL, i / ROW * CELL * 2, CELL, CELL * 2))
		font.set_glyph_texture_idx(0, at, n, 0)
	font.set_glyph_advance(0, size, 32, Vector2(SPACE, 0))
	font.set_glyph_size(0, at, 32, Vector2.ZERO)
	font.set_glyph_texture_idx(0, at, 32, 0)
	font.fallbacks = [ThemeDB.fallback_font]


## Width of a text in dots; letters that are missing count as a space.
func width(text: String) -> float:
	var all := 0.0
	for c in text:
		all += _of[c][1] if _of.has(c) else _extra_width(c)
	return all


## Where in the picture a letter lies, and how wide it is; a letter that is not there is a space.
func cut(c: String) -> Array:
	return [Vector2(_of[c][0] % ROW, _of[c][0] / ROW) * CELL, _of[c][1]] if _of.has(c) else [Vector2(-1, -1), _extra_width(c)]


func _extra_width(c: String) -> float:
	if not Mods.content.language_pack or c.strip_edges().is_empty():
		return SPACE
	return maxf(1, ThemeDB.fallback_font.get_string_size(c, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x)
