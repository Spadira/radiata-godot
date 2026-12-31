class_name PortReelsPage
extends PortPage
## The lottery with four reels (window 12): confirm stops one reel after the other, and once more shows what came of it. There is no way out before that, the ticket is paid (Reels_Step).

const STOPS := 1                   # noise: a reel stands
const WON := 8                     # all four are equal
const LOST := 3                    # they are not

static var chance: RandomNumberGenerator      # draws instead of chance, for tests
var game: PortReels                # the rules
var state: PortState               # of the story: it counts games and wins
var over_it := false               # the last press is done; the picture only has to end
var _plain: Label                  # the signs in words, where the game's pictures are missing


## A new game.
static func open(field: PortField) -> PortReelsPage:
	var p := PortReelsPage.new()
	p.small = true
	p.state = field.state
	p.game = PortReels.begin(field.state, PortReels.is_lucky(field.state, field.data), chance)
	p._plain = words("- - - -", 40)
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	middle.add_child(box(p._plain))
	p.add_child(middle)
	return p


## It opens with its noise.
func _ready() -> void:
	noise(PAGE_COMES)


## Only confirm counts, and only while nothing moves.
func act(what: String) -> void:
	if what != "yes" or over_it or picture and picture.busy():
		return
	if game.drawn.size() < PortReels.REELS:
		var at := game.drawn.size()
		var sign_ := game.stop()
		if picture:
			(picture as PortLookReels).stop(at, sign_)
		_plain.text = " ".join(range(PortReels.REELS).map(func(i: int) -> String: return str(game.signs[game.drawn[i]] + 1) if i < game.drawn.size() else "-"))
		noise(STOPS)
		return
	over_it = true
	var won := game.finish(state)
	noise(WON if won else LOST)
	if picture:
		(picture as PortLookReels).finish(won)


## The page goes when its picture has ended.
func _process(delta: float) -> void:
	super(delta)
	if over_it and not (picture and picture.gone() == false):
		over_it = false
		set_process(false)
		close(game.answer)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookReels.new()
