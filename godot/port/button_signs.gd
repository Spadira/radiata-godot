class_name PortButtonSigns
extends RefCounted
## The small signs of buttons in the pages. The game has pictures of L1, R1, SELECT and of the direction buttons up and down; with an Xbox controller or the keyboard in hand
## our own (tools/make_button_signs.py) lie in their place, on the same paper and as large. Any other controller sees the game's, untouched.

const CELL := 32.0                 # columns and lines of a sign, on the game's sheets and on ours
const L1 := 0                      # the signs, in the order of our sheet
const R1 := 1
const UP := 2
const DOWN := 3
const SELECT := 4                  # a word in a box, behind the word "Sort" and on one piece with it
## which of them lies where: [sheet, how it is read, upper left corner] -> [sign, row of our sheet with the same ink]
const WHERE := {["common", 0x24, Vector2(64, 128)]: [L1, 0], ["common", 0x24, Vector2(96, 128)]: [R1, 0], ["common", 0x24, Vector2(64, 160)]: [UP, 0], ["common", 0x24, Vector2(96, 160)]: [DOWN, 0],
		["paper_2f", 0x24, Vector2(448, 0)]: [UP, 0], ["paper_2f", 0x24, Vector2(480, 0)]: [DOWN, 0],
		["paper_1f", 0x24, Vector2(64, 64)]: [L1, 1], ["paper_1f", 0x24, Vector2(96, 64)]: [R1, 1],
		["paper_23", 0x2c, Vector2(192, 160)]: [L1, 1], ["paper_23", 0x2c, Vector2(224, 160)]: [R1, 1], ["paper_23", 0x2c, Vector2(128, 192)]: [SELECT, 0]}
const COLUMN := {"xbox": [0, 1, -1, -1], "keys": [2, 3, 4, 5]}     # of our sheet for the first four signs; -1 = the game's own will do: the direction buttons look alike
const WORDS := {"xbox": 0.0, "keys": 57.0}     # where the box with View, or with the key, begins; they lie below the two rows
const SORT := 48.0                 # columns of the word "Sort" before the box
const BOX := Vector2(57, 32)       # room of the box
const COVERS := [1003, 1004]       # large pictures: the covers of the book of friends, with "O button...Close" written by hand; they lie on their side
const CLOSES := Vector2i(48, 347)  # where our word lies on them once they stand upright
const GONE := {"xbox": Vector2i(30, 28), "keys": Vector2i(95, 28)}     # how much of the game's words goes: the ring, or "O button"
const HANDWRITING := {"xbox": 0, "keys": 96}   # column of our word, below the boxes
static var _covers := {}           # [picture, hand] -> the one with our word


## Where our sheet lies.
static func path() -> String:
	return "res://port/pictures/button_signs.png"


## The sheet itself. Read as bytes: Image.load_from_file warns of every picture inside the project, and that warning, with its way through the scripts, held the first shop up for 90 ms.
static func sheet() -> Image:
	var image := Image.new()
	return image if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path())) == OK else null


## A cover of the book of friends with the button that shuts it by its name in this hand; the picture itself when the hand is one of Sony's.
static func cover(of: Texture2D, hand: String) -> Texture2D:
	if not of or not GONE.has(hand) or not FileAccess.file_exists(path()):
		return of
	if not _covers.has([of, hand]):
		var all := of.get_image()
		var fine := maxi(all.get_width() / 512, 1)       # a mod's may be larger
		var word := sheet().get_region(Rect2i(Vector2i(HANDWRITING[hand], int(CELL) * 3), GONE[hand]))
		if fine > 1:
			word.resize(word.get_width() * fine, word.get_height() * fine)
		all.convert(word.get_format())
		all.rotate_90(COUNTERCLOCKWISE)
		all.blit_rect(word, Rect2i(Vector2i.ZERO, word.get_size()), CLOSES * fine)
		all.rotate_90(CLOCKWISE)
		_covers[[of, hand]] = ImageTexture.create_from_image(all)
	return _covers[[of, hand]]


## What to draw of our sheet instead of a piece of the game's: [upper left corner there, size, columns of the game's piece that stay before it]. Empty = the game's as it is.
## hand = what the player has in hand (PortControls.in_hand).
static func instead(hand: String, sheet: String, kind: int, cut: Vector2, size: Vector2) -> Array:
	if not COLUMN.has(hand):
		return []
	var found: Array = WHERE.get([sheet, kind, cut], [])
	if not found:
		return []
	if found[0] == SELECT:
		return [Vector2(WORDS[hand], CELL * 2), BOX, SORT]
	var column: int = COLUMN[hand][found[0]]
	return [Vector2(column, found[1]) * CELL, size, 0.0] if column >= 0 else []
