class_name PortLeadNews
extends RefCounted
## Who is led now, auto battle on or off: told in a fight on the bar the original tells something learned with (AbilityNotice of the results), as wide as its words.

const BAR := [0x84, 0x86, 0x88]    # how it is built, comes in, goes out
const STAYS := 100                 # rounds
const GLIDES := 630.0              # columns it comes in from the left
const HIGH := -132.0               # under the bars of the HP
const EDGE := 26.0  # columns left free beside the words

var _flat: PortFlat  # pictures of the fight
var _bar: PortFlat.Thing  # null = away
var _left := 0  # rounds until it goes


## On this sheet.
static func open(flat: PortFlat) -> PortLeadNews:
	var n := PortLeadNews.new()
	n._flat = flat
	return n


## false = the original's pictures are not there
func say(text: String) -> bool:
	if not _flat.there():
		return false
	if _bar:
		_flat.leave(_bar)
	_bar = _flat.make(BAR[0])
	var words := _bar.part(2)
	words.at.x = EDGE
	words.text = text
	_bar.part(3).text = ""
	var ground := _bar.part(1)
	var wide := _flat.wide(text, words.scale.x) + 2 * EDGE
	ground.scale.x = wide / ground.size.x
	_bar.place = Vector2(-GLIDES - wide / 2, HIGH)
	_bar.begin(BAR[1])
	_left = STAYS
	return true


## A film takes the picture: the line goes at once.
func drop() -> void:
	if _bar:
		_flat.leave(_bar)
	_bar = null


## One round; after its time the bar slides out.
func step() -> void:
	_left -= 1
	if _bar and _left <= 0:
		_flat.leave(_bar, BAR[2])
		_bar = null
