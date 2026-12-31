class_name PortResultPage
extends CanvasLayer
## The page after a fight as the game draws it: ResultExp, WonItems, ResultPeople, ResultRow, LevelNotice, AbilityNotice, SkillNotice, WeaponNotice, NewAbility and NewLink,
## each one moving picture of the sheet of fights. What is on it, and when, comes from result_show.gd.

const EXP := [0x64, 0x66, 0x68]    # how it is built, comes in, goes out
const THINGS := [0x6a, 0x6c, 0x6e]  # what was found
const ROLLS := {1: 0x8c, -1: 0x8e}  # the lines move for the next one below or above; it comes in part 13 and its number in part 19 (WonItems_ReadPad)
const ROLLED := 0x8a  # the lines stand in their places again
const PEOPLE := 0x70               # only places: rows from part 1 on, levels from 5, abilities from 9
const ROW := [0x72, 0x74, 0x76]  # a person
const LEVEL := [0x78, 0x7a, 0x7c]  # level reached, with the values
const ABILITY := [0x9c, 0x9e, 0xa0]  # its marks
const NOTES := 0xe6                # only places
const NEWS := {full = [0xca, 0xcc, 0xce, 0, [3]], attack = [0x7e, 0x80, 0x82, 1, [4, 3, 2]], mastered = [0x104, 0x106, 0x108, 4, [5, 4, 3]], ability = [0x84, 0x86, 0x88, 2, [3, 2]], link = [0xdc, 0xde, 0xe0, 3, [3, 2]]}      # and its place, and the parts from the left
const SHINE := 0xd2  # over a value that rose
const MORE := [0x5a, 0x5c]         # the arrows blink
const SEEN := 5  # lines at once
const ILL := [0xfa, 0xfc]          # the small picture of an ailment beside a person: built, trembles; it comes where part 14 of his row is (BattleWidget_MakeFa)
const ILL_AT := Vector2(320, -50)  # where these pictures lie in the sheet of fights, seen from where they lie in that of the menu (BattlePage_IconTable)
const VALUES := [["level", 8, 2, 0xe], ["hp_most", 9, 4, 0xf], ["atk", 0xa, 3, 0x10], ["eva", 0xb, 3, 0x11], ["def", 0xc, 3, 0x12], ["luk", 0xd, 3, 0x13]]      # what, its part, digits, where the shine comes
const HIGHER := 0x8028416e  # colour of a value that rose
const LOWER := 0x80500a00  # and of one that sank
const REACHED := 0x80006480  # marks of an ability
const MOST := 0x80053264  # when it is the highest level
const CHANGES := 30                # rounds until the marks of an ability change (AbilityNotice_Update)
const CP_AT := Vector2(-52, -4)    # "CP UP" on the card of a level, seen from MAX HP: in the gap before it
const CP_BIG := 0.78               # and how large its letters are beside those
const FIVE := [0xd4, 5, 6]         # shines of a mastered weapon: movement, rounds from one to the next, part where the first comes (WeaponNotice_Update)

## The fight behind the page is out of focus.
const BLUR := "shader_type canvas_item; uniform sampler2D seen : hint_screen_texture, repeat_disable, filter_linear_mipmap; uniform float much = 0.0; void fragment() { vec3 c = vec3(0.0); for (int i = -2; i <= 2; i++) for (int k = -2; k <= 2; k++) c += textureLod(seen, SCREEN_UV + vec2(float(i), float(k)) * vec2(0.0042, 0.0075) * much, 2.0 * much).rgb; COLOR = vec4(c / 25.0, 1.0); }"
const SOFTER := 30.0               # rounds in which that happens, from the button on (camera command 78 of the script beside a fight)

var flat: PortFlat  # sheet of the fight
static var _soft_shader: Shader  # one for all
var _blur := ColorRect.new()  # lies over the fight
var _soft := 0.0  # how far it is out of focus, 0 to 1
var _words: Array = []  # the page's own words
var _data: PortFightData  # names of things
var _icons := {}  # thing -> [tile, palette]
var _sums: PortFlat.Thing  # experience and money
var _list: PortFlat.Thing  # things found
var _people: PortFlat.Thing  # places for the rows
var _places: PortFlat.Thing  # places for the notes
var _rows: Array[PortFlat.Thing] = []  # one for each person
var _levels := {}                  # row -> [the card, how often it was written, the piece with "CP UP"]
var _ills := {}  # row -> picture of his ailment
var _note: PortFlat.Thing  # what is told now
var _note_out := -1  # movement with which it goes
var _beside: Array[PortFlat.Thing] = []      # notes beside several people
var _rising: Array = []            # [the note, marks to colour, their colour, rounds left]
var _five := -1                    # rounds since the first of the five shines, -1 = none
var _move := 0                     # the lines of the things move: 1 for the next below, -1 for the one above
var _won := {}  # what was won (rewards.gd, hand_out)
var _from := -1  # first thing seen; -1 = not filled yet


## won: of PortRewards.hand_out, words: the page's own. null when the pictures were not exported.
static func open(data: String, mods: Mods, won: Dictionary, words: Array, things: PortFightData) -> PortResultPage:
	var f := PortFlat.open(data, "fight", mods)
	if not f.there() or not FileAccess.file_exists(data.path_join("flat/icons.json")):
		f.free()
		return null
	var p := PortResultPage.new()
	p.layer = 6
	p.flat = f
	p._words = words
	p._data = things
	p._won = won
	p._icons = PortKnown.json(data.path_join("flat/icons.json"))
	p._blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	p._blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p._blur.material = soft()
	p._blur.visible = false
	p.add_child(p._blur)
	p.add_child(f)
	return p


## What puts the picture out of focus; the shader is one for all, translated before it is needed (warm.gd).
static func soft() -> ShaderMaterial:
	if not _soft_shader:
		_soft_shader = Shader.new()
		_soft_shader.code = BLUR
	var m := ShaderMaterial.new()
	m.shader = _soft_shader
	return m


## Line n of these words.
func _word(n: int) -> String:
	return str(_words[n]) if n < _words.size() else ""


## Puts a moving picture up and lets it come in. how: [built, comes, goes].
func _make(how: Array) -> PortFlat.Thing:
	var t := flat.make(how[0])
	t.begin(how[1])
	return t


## Is it ordered: is what lies behind it getting soft?
func up() -> bool:
	return _blur.visible


## Puts something over the blurred picture, but under the page.
func put_under(what: Control) -> void:
	add_child(what)
	move_child(what, _blur.get_index() + 1)


## The button behind the cheering: the fight gets soft, the page itself comes later.
func soften() -> void:
	_blur.visible = true


## The page comes. models: person -> the figure he wears in the fight, for his portrait.
func begin(models: Dictionary) -> void:
	_sums = _make(EXP)
	_sums.part(3).text = _word(19)
	_sums.part(6).text = _word(20)
	_list = _make(THINGS)
	_list.part(0x1a).text = _word(6)
	_people = flat.make(PEOPLE)
	_places = flat.make(NOTES)
	for i in mini(_won.people.size(), 4):
		var one: Dictionary = _won.people[i]
		var t := _make(ROW)
		t.side = _people.side
		t.place = _people.part(1 + i).at
		var face := t.part(2)
		face.picture = flat.face(one.who, models.get(one.who, 1))
		face.show(face.picture != null)
		face.cut = Vector2.ONE
		face.size = Vector2(62, 62)
		t.part(3).text = one.name
		t.part(0xa).show(not one.stands and not one.leads)
		t.part(0xd).show(one.marked)                     # ResultRow_Draw asks for the mark of the party, not for who is led
		_rows.append(t)


## One round, with what result_show.gd has counted out: experience given, first thing seen, how far everybody is.
func step(given: int, from: int, rows: Array[Dictionary], over: bool) -> void:
	if up():
		_soft = minf(_soft + 1 / SOFTER, 1)
		(_blur.material as ShaderMaterial).set_shader_parameter("much", _soft)
	if not _sums:
		return
	flat.step()
	if over:
		return
	_sums.part(4).number = PortFlat.digits(int(_won.experience) - given, 7)
	_sums.part(7).number = PortFlat.digits(int(_won.dagols), 8)
	if _move and not _list.runs.has(0):
		_move = 0
		_fill_list()
		_list.begin(ROLLED, 0)
	if from != _from:
		var by := from - _from
		if _from >= 0 and absi(by) == 1:
			_move = by
			_from = from
			_thing_line(13, 19, 7, from if by < 0 else from + SEEN - 1)
			_list.begin(ROLLS[by], 0)
		else:
			_from = from
			_fill_list()
	for i in _rows.size():
		_fill_row(i, rows[i])
	for r: Array in _rising.duplicate():
		if (r[0] as PortFlat.Thing).runs:
			continue
		r[3] -= 1
		if r[3] < 0:
			for p: PortFlat.Piece in r[1]:
				p.colour(PortFlat.Thing.tone(r[2]))
			_shine(r[0], r[1][-1])
			_rising.erase(r)
	if _five >= 0 and not _note.runs.has(0):
		if _five % FIVE[1] == 0 and _five / FIVE[1] < 5:
			_shine(_note, _note.part(FIVE[2] + _five / FIVE[1]), FIVE[0])
		_five += 1


## Do the lines of the things move just now, or does their box still slide in? Then up and down are lost (WonItems_ReadPad).
func rolling() -> bool:
	return _move != 0 or _list != null and _list.runs.has(0)


## Does the notice that is up still slide in?
func note_moves() -> bool:
	return _note != null and _note.runs.has(0) or _rising.any(func(r: Array) -> bool: return not (r[0] as PortFlat.Thing).runs.is_empty())


## Does the card of this row still slide in, or is it not made yet?
func comes(row: int) -> bool:
	return not _levels.has(row) or (_levels[row][0] as PortFlat.Thing).runs.has(0)


## Five things with number and picture; the arrows blink when there are more.
func _fill_list() -> void:
	for i in SEEN:
		_thing_line(8 + i, 0xe + i, 2 + i, _from + i)
	for k in 2:
		var more: bool = _from > 0 if k == 0 else _from + SEEN < _won.things.size()
		_list.part(0x1c + k).show(more)


## One line: name into part `text`, number into `number`, picture into `icon`; k = which of the things, behind the last one nothing.
func _thing_line(text: int, number: int, icon: int, k: int) -> void:
	var there: bool = k < _won.things.size()
	var x: Array = _won.things[k] if there else []
	_list.part(text).text = _data.thing(x[0]).get("name", "?") if there else ""
	_list.part(number).number = PortFlat.digits(x[1], 2) if there else []
	var how: Array = _icons.get(str(int(x[0])), []) if there else []
	if how:
		flat.icon(_list.part(icon), int(how[0]), int(how[1]))
	else:
		_list.part(icon).show(false)


## One person: level, experience still needed, HP. With a new level a card with the values lies over it: first the old ones, then the new.
func _fill_row(i: int, r: Dictionary) -> void:
	var t := _rows[i]
	t.part(5).number = PortFlat.digits(int(r.level), 2)
	t.part(7).number = PortFlat.digits(int(r.next), 7)
	t.part(9).share(int(r.hp), int(r.most))
	_fill_ailment(i, r.ill)
	if r.card:
		if not _levels.has(i):
			var n := _make(LEVEL)
			n.side = _people.side
			n.place = _people.part(5 + i).at
			for k in 5:
				n.part(3 + k).text = _word(14 + k)
			_levels[i] = [n, 0, null]
		var l: Array = _levels[i]
		if l[1] != r.drawn:
			l[1] = r.drawn
			_values(l[0], r.shows, r.was if r.new else {})
			if r.more_cp and not l[2]:
				l[2] = _cp_up(l[0])
		if l[2]:
			l[2].at = l[0].part(3).at + CP_AT
	elif _levels.has(i):
		if _levels[i][2]:
			(_levels[i][2] as PortFlat.Piece).show(false)
		flat.leave(_levels[i][0], LEVEL[2])
		_levels.erase(i)


## The ailment of the person in row i, 0 = none or no longer. It comes only when the row has come in (ResultRow_Draw).
func _fill_ailment(i: int, ill: int) -> void:
	var t := _rows[i]
	if _ills.has(i) and not ill:
		flat.leave(_ills[i])
		_ills.erase(i)
	elif ill and not _ills.has(i) and not t.runs and PortLookMenu.AILMENTS.has(ill):
		var n := _make(ILL)
		var how: Array = PortLookMenu.AILMENTS[ill]
		n.side = t.side
		n.place = t.place + t.part(0xe).at
		n.part(1).order = t.part(0xe).order
		n.part(2).order = t.part(0xe).order - 1
		n.part(2).show()
		n.part(2).cut = Vector2(how[0], how[1]) + ILL_AT
		n.part(2).colour(Color(PortFlat.Thing.tone(how[2]), n.part(2).colours[0].a))
		_ills[i] = n


## "CP UP" on the card, in the colour of what rose: a companion's weapon carries more now. The card has no part for it; it gets a piece of its own.
func _cp_up(n: PortFlat.Thing) -> PortFlat.Piece:
	var like := n.part(3)
	var p := PortFlat.Piece.new()
	p.text = "CP UP"
	p.size = like.size
	p.scale = like.scale * CP_BIG
	p.order = like.order
	p.at = like.at + CP_AT
	p.tint = PortFlat.Thing.tone(HIGHER)
	p.show()
	n.pieces.append(p)
	return p


## Writes the values on such a card. before: {} = only write them, else mark what rose or sank.
func _values(n: PortFlat.Thing, now: Dictionary, before: Dictionary) -> void:
	for v: Array in VALUES:
		var p := n.part(v[1])
		p.number = PortFlat.digits(int(now[v[0]]), v[2])
		if not before:
			continue
		var more := int(now[v[0]]) - int(before[v[0]])
		p.tint = PortFlat.Thing.tone(HIGHER if more > 0 else LOWER) if more else Color(0, 0, 0, 0)
		if more > 0:
			_shine(n, n.part(v[3]))


## A short light over a value that rose, or another one, `how`.
func _shine(over: PortFlat.Thing, at: PortFlat.Piece, how := SHINE) -> void:
	var s := flat.make(how)
	s.begin(how, 0, 0)
	s.side = over.side
	s.place = over.place
	s.at = at.at
	s.leaves = true


## The next thing that is told; it takes the place of the last.
func note(n: Dictionary) -> void:
	_drop()
	for x: Dictionary in n.get("abilities", []):         # beside each of them at once
		_risen(x)
	if n.has("abilities"):
		return
	if not n.text:
		return
	var how: Array = NEWS["full" if n.has("full") else n.how]
	_five = 0 if how == NEWS.mastered else -1           # they begin when it stands
	_note = _make(how)
	_note_out = how[2]
	if how[3]:
		_note.place = _places.part(how[3]).at
	var parts: Array = how[4]
	if parts.size() > 1:
		_note.part(parts[-2]).text = _word(5)
	_note.part(parts[-1]).text = n.get("what", n.text)
	if parts.size() == 3:
		flat.icon(_note.part(parts[0]), n.kind - 1)
	_centre(parts)


## An ability that rose, beside the one who has it: the marks he had are bright, the new one follows after a while (AbilityNotice_Open, _Write). x: {who, ability, level}.
func _risen(x: Dictionary) -> void:
	var row := _row_of(x.who)
	if row < 0:
		return
	var t := _make(ABILITY)
	t.side = _people.side
	t.place = _people.part(9 + row).at
	t.part(2).text = x.ability
	var reached := []
	for i in int(x.level):
		reached.append(t.part(3 + i))
		if i < x.level - 1:
			t.part(3 + i).colour(PortFlat.Thing.tone(REACHED))
	_rising.append([t, reached, MOST if x.level == 5 else REACHED, CHANGES])
	_beside.append(t)


## The pieces side by side, all together in the middle of the bar.
func _centre(parts: Array) -> void:
	var wide := []
	var all := 0.0
	for k: int in parts:
		var p := _note.part(k)
		var w := flat.wide(p.text + " ", p.scale.x) if p.text else p.size.x + 4 if p.picture else 0.0
		wide.append(w)
		all += w
	var bar := _note.part(1)
	var x := bar.at.x + (bar.size.x * bar.scale.x - all) / 2
	for i in parts.size():
		_note.part(parts[i]).at.x = x
		x += wide[i]


## The note goes, and what stands beside the people for it.
func _drop() -> void:
	if _note:
		flat.leave(_note, _note_out)
	_note = null
	for t in _beside:
		flat.leave(t, ABILITY[2])
	_beside.clear()
	_rising.clear()
	_five = -1


## Row of this person, -1 = he is not on the page.
func _row_of(who: int) -> int:
	for i in _rows.size():
		if _won.people[i].who == who:
			return i
	return -1


## Everything slides out.
func leave() -> void:
	_drop()
	flat.leave(_sums, EXP[2])
	flat.leave(_list, THINGS[2])
	for i: int in _ills:
		flat.leave(_ills[i])
	_ills.clear()
	for r in _rows:
		flat.leave(r, ROW[2])
	for i: int in _levels:
		flat.leave(_levels[i][0], LEVEL[2])
