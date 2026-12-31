class_name PortLookBig
extends PortLook
## The sheet with a large picture (ItemPicture_Build, ItemPicture_Update): the picture fades in within eight rounds.

const SHEETS := {menu = 0x20c, screens = 0x16c}      # how the sheet is built in each pack (ShopPicture_Build)
const LINES_APART := 0x20  # from line to line of the explanation

var _ground_of: Thing  # the sheet
var _solid := 0.0  # of the picture, 0 to 1
var _formation: Thing  # line-up of a link in its place


## The pack: "menu", or "screens" for the shop.
func _own() -> String:
	return (page as PortBigPage).style


## Name, explanation and large picture, or the line-up of a link.
func _build() -> void:
	var p := page as PortBigPage
	_ground_of = put(SHEETS[p.style], 6)
	say(_ground_of.part(3), p.called)
	say(_ground_of.part(5), p.told, 0, 0, LINES_APART)
	var large := _ground_of.part(6)
	if p.shown and FileAccess.file_exists(p.shown):
		large.picture = _open(p.shown)
	large.show(large.picture != null)
	_form()
	_fade()


## The line-up of a link comes when the sheet has arrived (MenuLinkHelp_Update).
func _form() -> void:
	var p := page as PortBigPage
	if p.formation and not _formation and not _ground_of.moves(0):
		_formation = put(PortLookLinks.FORMATIONS + 2 * p.formation, 0x23e)
		for i in 12:
			_formation.part(1 + i).order = _ground_of.part(6).order - 1 - _formation.part(1 + i).order
		follow(_formation, _ground_of, 7)


## Nothing changes on it.
func _paint() -> void:
	pass


## The picture gets solid.
func step() -> void:
	super.step()
	_form()
	_fade()


## By an eighth in each round.
func _fade() -> void:
	_solid = minf(_solid + 0.125, 1)
	_ground_of.part(6).colour(Color(1, 1, 1, _solid))
