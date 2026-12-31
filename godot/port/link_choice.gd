class_name PortLinkChoice
extends CanvasLayer
## The small page of links in a fight: a direction button opens it for three seconds, then each of the four directions begins the link that the menu page put on it;
## the one that runs is ended by its own button (LinkPage_Open, LinkPage_ReadPad, BattleMenu_StartLink). Also the name of a link, on the strip at the right, and what links let hear.
## On the keyboard X opens it, since the direction keys walk. Drawn as LinkPage_Draw does it, out of data/flat/fight.json; without that file plain words stand in its place.

const LOCK := 0x1bb                # flags: this one and the next both set = links are locked (the line Links of the pause menu)
const OPEN := 180                  # rounds
const NO_PAGE := 0x800             # of PortFight.forbidden: the page of links
const NAME := 150                  # rounds the name of a link stays
const WAYS := ["left", "up", "right", "down"]  # buttons 0 to 3
const KEY := KEY_X  # opens it on the keyboard
const PAPER := 0x14                # moving picture: four papers, one at each side of the picture
const COMES := 0x16
const GOES := 0x18
const NAMES := 5                   # its pieces from here on: the names left, above, right, below
const CROSSES := 9                 # and the crosses on what is not possible now
const CALLS := 0x1b                # shout of Jack for link n: this + n, in the second file of shouts
const NONE := "~"                  # stands where a button has no link
const CANCEL := [13, "Cancel Link"]      # line of the menu's own words
const PALE := 0x80464646           # colour of what is not possible now
const GREY := Color(0.55, 0.55, 0.55)  # cannot be begun now
const GOLD := Color(1.0, 0.86, 0.45)  # name of a link

var field: PortField  # the game with the fight
var up := 0                        # rounds it is still open
var closed := 0                    # LinkPage +dc: 1 it closed because the link was not learned, 2 a link began or ended
var _lines: Array[Label] = []  # one for each direction
var _name := Label.new()  # of a link that begins
var _named := 0  # rounds the name is still seen
var _box := PanelContainer.new()  # around the lines
var _page: PortFlat.Thing          # the four papers while they are up


## Makes the page for a field; it is added to the tree by the field beside the fight's display.
static func open(of: PortField) -> PortLinkChoice:
	var c := PortLinkChoice.new()
	c.field = of
	c.layer = 5
	return c


## Builds the box with four lines (one for each direction button) and the line for the link's name.
func _ready() -> void:
	var rows := VBoxContainer.new()
	for w: String in WAYS:
		var l := Label.new()
		l.add_theme_font_size_override("font_size", 20)
		rows.add_child(l)
		_lines.append(l)
	_box.add_child(rows)
	_box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_box.position.x = 40
	_box.visible = false
	add_child(_box)
	_name.add_theme_font_size_override("font_size", 34)
	_name.add_theme_color_override("font_color", GOLD)
	_name.add_theme_color_override("font_outline_color", Color.BLACK)
	_name.add_theme_constant_override("outline_size", 6)
	_name.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_name.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_name.position.y = 110
	_name.visible = false
	add_child(_name)


## The name of link 1 to 10 as the game's own text has it.
func called(n: int) -> String:
	return PortBag.more(field.data).links.get(str(n), ["Link %d" % n, ""])[0]


## The fighter the player leads; null outside a fight.
func _me() -> PortFighter:
	var f := field.fight
	return f.led.actor as PortFighter if f and f.led else null


## BattleStatus order 3eb: only while the fighter is the player's to lead and nothing else holds the fight. Bit 800 (hex) of what is forbidden
## shuts it too (PadBrain_Update 203a3300): a lesson that talks or asks has the direction buttons for itself.
func may_open() -> bool:
	var f := field.fight
	var a := _me()
	return a != null and a.shown and not a.defeated and a.leads and not field.showing and not f.blast and not f.end.runs(f.led) and f.links.held <= 0 and not (f.played and f.played.arrow()) and _unlocked() and not f.forbidden & NO_PAGE and not is_instance_valid(field.zoom)      # not before the picture of the fight is there


## BattleMenu_MayOpenLinks: the page is locked while the flags 1bb and 1bc (hex) are both set (from the start of a game
## to the lesson about links) and while no link 1 to 10 is known.
func _unlocked() -> bool:
	var flags: Variant = field.state.flags
	if flags[LOCK] and flags[LOCK + 1]:
		return false
	for n in range(1, 11):
		if flags[PortLinks.KNOWN + n]:
			return true
	return false


## A button went down. true = it was for this page.
func pressed(e: InputEvent, b: String) -> bool:
	var by_key := e is InputEventKey
	if not up:
		if (by_key and e.pressed and not e.echo and e.physical_keycode == KEY or not by_key and b in WAYS) and may_open():
			up = OPEN
			closed = 0
			field.calls.end_heard()                      # what is being said fades
			_hear(PortPage.CHOOSE)                       # BattleMenu_StepClosed
			_write()
			return true
		if (by_key and e.pressed and not e.echo and e.physical_keycode == KEY or not by_key and b in WAYS) and _me() and field.fight.forbidden & NO_PAGE and field.fight.forbidden & PortRefusals.HEARD:
			field.fight.refused = true
		return false
	if not b in WAYS:
		return false
	choose(WAYS.find(b))
	return true


## The menu of the fight opens: the page of links makes room for it and does not come back (BattleMenu_StepLinks).
func put_away() -> void:
	up = 0


## The fight is decided: it goes at once, for nothing asks for this page any more (StatusPage_Update).
func end() -> void:
	put_away()
	_show_page()
	_box.visible = false


## Button 0 to 3: left, up, right, down.
func choose(button: int) -> void:
	var f := field.fight
	var a := _me()
	if not a:
		return
	var n := PortLinksPage.on_button(field.state, button)
	var everybody := f.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	if n <= 0 or n > 10:
		_no()
		return
	var wanted := 0 if n == f.links.leads(a) else n
	if not _possible(a, wanted, everybody):
		_no()
		return
	if not field.state.flags[PortLinks.KNOWN + n]:
		closed = 1
		up = 0
		_hear(PortPage.REFUSE)
		return
	f.links.begin(a, wanted, everybody)
	if wanted and _flat():                               # on the strip of things and commands, whose old name goes; also when the link did not begin
		if field.fight_show.called:
			field.fight_show.called.leave()
		field.fight_show.called = PortActionName.open(_flat(), called(wanted))
		field.fight_show.called.of_link = true
	elif wanted and not f.signs.shows():
		_named = NAME
		_name.text = called(wanted)
	closed = 2
	up = 0
	_hear(PortPage.CHOOSE)


## Can he begin link n now, or end the running one (0)? Nobody begins one while he uses a thing (Fighter_CanLink: he has to stand or walk).
func _possible(a: PortFighter, n: int, everybody: Array) -> bool:
	var uses := field.fight.thing != null and field.fight.thing.by == a
	return not (n and uses) and not field.fight.links.can(a, n, everybody).is_empty()


## The sound for "not possible"; the page stays open for another three seconds (LinkPage_ReadPad).
func _no() -> void:
	up = OPEN
	_hear(PortPage.REFUSE)


## One of the noises every page of the fight has (BattleSound_Ok, BattleSound_No).
func _hear(n: int) -> void:
	field.people.sound.noise(0, n, PortPage.LOUD, 0)


## Whether the direction buttons and keys are for this page now and not for walking.
func takes_ways() -> bool:
	return up > 0


## The bars and the menu of the fight are drawn there, and this page among them.
func _flat() -> PortFlat:
	return field.fight_show.flat if field.fight_show and field.fight_show.flat.there() else null


## The strip with the name of a link goes when the player's fighter leads none any more, in the next round if it did not even begin (BattleMenu_UpdatePeople).
func _end_name() -> void:
	var strip := field.fight_show.called if field.fight_show else null
	if strip and strip.of_link and not (_me() and field.fight.links.leads(_me())):
		strip.leave()
		field.fight_show.called = null


## The papers come or go with the page.
func _show_page() -> void:
	var flat := _flat()
	if up > 0 and not _page and flat:
		_page = flat.make(PAPER)
		_page.begin(COMES)
		_write()
	elif up <= 0 and _page:
		if flat and _page in flat.things:
			flat.leave(_page, GOES)
		_page = null


## Writes the four links: the one that runs has "Cancel Link", what is not possible is grey under a cross. LinkPage_Draw.
func _write() -> void:
	var f := field.fight
	var a := _me()
	var everybody := f.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	for i in 4:
		var n := PortLinksPage.on_button(field.state, i)
		var runs := a != null and n > 0 and n == f.links.leads(a)
		var can := a != null and n > 0 and n <= 10 and _possible(a, 0 if runs else n, everybody)
		_lines[i].text = "%s   %s" % [PortControls.called(WAYS[i], PortPad.by_pad), "-" if n <= 0 else "End %s" % called(n) if runs else called(n)]
		_lines[i].add_theme_color_override("font_color", Color.WHITE if can else GREY)
		if _page:
			var p := _page.part(NAMES + i)
			p.side = 1
			p.text = NONE if n <= 0 else PortFightMenu.word(field.data, CANCEL[0], CANCEL[1]) if runs else called(n)
			p.tint = PortFlat.Thing.tone(PALE) if n > 0 and not can else Color(0, 0, 0, 0)
			_page.part(CROSSES + i).show(n > 0 and not can)


## Once a round of the fight.
func step() -> void:
	var f := field.fight
	if not f:
		up = 0
		_named = 0
	else:
		for n: Array in f.links.news:
			f.signs.tell(n)
			match n[0]:
				"sign":
					field.calls.end_heard(true)
					_named = 0 if f.signs.shows() else NAME      # the game's own sign carries the name
					_name.text = called((n[1] as PortLinks.Link).number)
					if (n[2] as PortFighter).id == 1:         # only Jack calls its name
						var jack := n[2] as PortFighter     # the only voice that comes from a place: his (Link_Update)
						field.people.sound.say("voices2", ((n[1] as PortLinks.Link).number + CALLS) * 10000 + 1, 0x70, 0x80000000, func() -> Vector3: return jack.at)
					field.people.sound.noise(0, 0x85, 0x70, 0x80000000)
				"end":
					field.people.sound.noise(0, 0x7f, 0x70, 0x80000000)
		f.links.news.clear()
		_end_name()
	if up > 0:
		up -= 1
		_write()
	_named = maxi(_named - 1, 0)
	_show_page()
	_box.visible = up > 0 and not _page
	_name.visible = _named > 0
