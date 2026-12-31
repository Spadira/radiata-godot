class_name PortLookLinks
extends PortLookMenu
## The cross of the four buttons, below it the link on the one pointed at, and the list to choose from (MenuLinkCross_Write, MenuLinkShape_Write, MenuLinkList_Write).

const FORMATIONS := 0x240          # the one of link 1 is two further
const FORMATION_GOES := 0x240               # their last movement (MenuLinkFormation_Leave)

var _cross: Thing  # the four buttons
var _shape: Thing  # the link with its places
var _list: Thing  # links to choose from, null = shut
var _formation: Thing  # picture of the line-up
var _formed := 0  # of which link that is
var _link := 0                     # the link that shall be seen
var _shaded := false               # the paper of the cross is darker: a link or its places are chosen
var _lit := false                  # the paper of the link has its other colour: places are chosen
var _taken := -1                   # the place that stands out


## The page as what it is.
func _p() -> PortLinksPage:
	return page as PortLinksPage


## Cross and link are always there.
func _build() -> void:
	ground("Links")
	put(0x226)
	_cross = put(0x22c)
	_shape = put(0x232)


## The links on the buttons, the list while one is chosen, and who stands where.
func _paint() -> void:
	var p := _p()
	var state := p.field.state
	say(_cross.part(3), caption(36, "Link Settings"))
	for i in 4:
		say(_cross.part(0xc + i), p._called(PortLinksPage.on_button(state, i)), 0, 1)
		spots[i] = [_cross, 0x10 + i]
	if p._button >= 0 and not p._link:
		if not _list:
			_list = put(0x238)
		spots.clear()
		say(_list.part(4), caption(37, "List of Links"))
		for i in 11:
			var text: Array = p.list.texts[i] if i < p.list.texts.size() else ["", "", false]
			var part := 0x1a if i == 0 else 0xf + i
			say(_list.part(part), text[0], 0 if text[2] else DARK)
			if i < p.list.texts.size():
				spots[i] = [_list, 0xf if i == 0 else 4 + i]
	elif _list:
		away(_list, 0x23c)
		_list = null
	if p._button >= 0 != _shaded:                        # MenuLinkCross_Pressed, MenuLinkCross_Step
		_shaded = not _shaded
		then(_cross, 0x268 if _shaded else 0x266)
	var n := p.shown()
	say(_shape.part(3), p._called(n) if n else "", 0, 1)
	var party := PortMenu.party_of(state)
	var places := p.places if p._link else PortMore.places(state, data, n) if n else [0, 1, 2, 3]
	for i in 4:                                          # the name belongs to the place, not to the number in the party
		_shape.part(9 + i).show()
		_shape.part(0xd + i).show()
		_shape.part(0x11 + i).show()
		var who := places.find(i)
		say(_shape.part(5 + i), PortMenu.name_of(data, party[who]) if n and who >= 0 and who < party.size() else "")
	if p._link > 0 != _lit:                              # MenuLinkShape_Listen 003f8220
		_lit = not _lit
		then(_shape, 0x26a if _lit else 0x26c)
	say(_shape.part(0x19), caption(40, "End") if p._link else "")
	if p._link:
		spots.clear()
		for i in p.list.texts.size():
			spots[i] = [_shape, 0x1a if p.held < 0 and i == p.list.texts.size() - 1 else 0x16 + i]
	if p.held != _taken:                                 # taken up it moves 24 to the left
		if _taken > 0:
			_shape.begin(0x25e + 2 * _taken, -1, 0)
		if p.held > 0:
			_shape.begin(0x256 + 2 * p.held, -1, 0)
		_taken = p.held
	_link = n
	_form()


## The line-up changes with the link, once nothing of the paper moves any more.
func step() -> void:
	super()
	_form()


## The picture of the formation, one for each link (MenuLinkFormation_Build).
func _form() -> void:
	var n := _link
	if n == _formed or _shape.moves(0) or _waiting.has(_shape):
		return
	_formed = n
	if _formation:                                       # it fades out under the new one (MenuLinkShape_Update)
		leave(_formation, FORMATION_GOES)
		_formation = null
	if n:
		_formation = put(FORMATIONS + 2 * n, 0x23e)
		_formation.at = Vector2(-210, -2)
		for i in 12:
			_formation.part(1 + i).order = 997 - _formation.part(1 + i).order
