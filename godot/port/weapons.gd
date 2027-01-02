class_name PortWeapons
extends Node3D
## What a fighter holds: weapons and shields are figures of their own and hang on a node of his (Worn_Attach and Worn_Switch of the game).
## battle/held.json of tools/export_fight_show.py says which figure and which node a thing has.

static var _held_root := ""
static var _held := {}  # thing -> [figure, second figure (not used here), node]

var _arms: Array = []              # [figure, number of the node in his tree, its own movement or null] each
var weapon: PortActor              # the weapon as scripts of films speak of it: how solid and where, id = number of its figure; null = he has none
var _weapon_at := -1               # which of _arms it is
var _over_was := {}                # how far his ice, stone or ropes had gone when the weapons were last coloured: number -> 0 to 1
var _worn: Array = []              # the things it was made of, and where its files are
var _folder := ""
var _mods: Mods


static func _select_data(folder: String) -> void:
	if folder != _held_root:
		_held_root = folder
		_held = {}
	if not _held and FileAccess.file_exists(folder.path_join("battle/held.json")):
		_held = PortKnown.json(folder.path_join("battle/held.json"))


## Number of the figure of a thing, 0 = it has none.
static func figure_of(folder: String, thing: int) -> int:
	_select_data(folder)
	return int(_held.get(str(thing), [0])[0])


## worn: his things, moves: his bones. What has no figure or no node on him is left out.
static func open(folder: String, mods: Mods, worn: Array, moves: PortMoves) -> PortWeapons:
	_select_data(folder)
	var w := PortWeapons.new()
	w._worn = worn
	w._folder = folder
	w._mods = mods
	for thing: int in worn:
		var how: Array = _held.get(str(thing), [])
		if not how:
			continue
		var node := moves.numbered(how[2])
		var file := PortPeople.figure_of(folder, int(how[0]), 1)
		var figure := Person.open(folder, file, mods) if node >= 0 and file else null
		if figure:
			w.add_child(figure)
			w._arms.append([figure, node, PortOwn.open(folder, file, figure)])
			if not w.weapon and str(how[2]).begins_with("Weapon"):
				w.weapon = PortActor.new()
				w.weapon.id = int(how[0])
				w.weapon.shown = true                        # it is there from the start; only an order takes it away (Worn_MakeFigure)
				w.weapon.moves = PortMoves.empty()
				w._weapon_at = w._arms.size() - 1
	return w


## The same things once more, for a live picture of who holds them.
func again(moves: PortMoves) -> PortWeapons:
	return open(_folder, _mods, _worn, moves)


## The things of a live picture stand as those they are of, hidden or not; in colour and opacity they are as when they were copied. paint: of who holds them there.
func show_like(of: PortWeapons, who: PortActor, u: float, paint: PortPaint) -> void:
	if weapon and of.weapon:
		weapon.shown = of.weapon.shown
	show_with(who, u, paint.clear() if paint else 1.0, paint.value(PortPaint.COLOUR, PortActor.GLOWS, -1) if paint else Vector3.ONE, false)


## As he stands between the last two rounds; what he holds is seen and fades with him. clear, light: as solid and bright as this instead, in his picture.
## coloured: with him it turns to ice or stone, for the original colours an actor with all that hangs on it (ActorFade_Layer).
func show_with(who: PortActor, u: float, clear := who.clear * who.seen, light := who.light(), coloured := true) -> void:
	visible = who.shown and not who._is.is_empty()
	if not visible:
		return
	var over := who.paint.over(-1) if coloured and who.paint else {}
	var turns := over != _over_was
	_over_was = over
	for a: Array in _arms:
		if turns:
			a[0].colours_over(func(_n: int) -> Dictionary: return over)
		a[0].transform = PortActor.between_rounds(who._was[a[1]], who._is[a[1]], u)
		var much := clear
		if weapon and a == _arms[_weapon_at]:            # a script can hide the weapon alone
			much *= weapon.clear
			a[0].visible = weapon.shown
			if weapon.paint and not over:                # by a script of a film
				a[0].colours_over(weapon._over)
		a[0].fade(much, light)
		if a[2]:
			a[2].at(who.held_for + (0.0 if who.rests else u))
			a[2].show(null, much)


## One round for the weapon: it fades on, and it is where his hand has it, for noises that come from it.
func step(who: PortActor) -> void:
	if not weapon or who._is.is_empty():
		return
	weapon.step_fades()
	var at: Vector3 = who._is[_arms[_weapon_at][1]].origin
	weapon.at = Vector3(at.x, -at.y, -at.z) * 100
