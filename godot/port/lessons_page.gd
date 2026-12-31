class_name PortLessonsPage
extends PortPage
## The book of lessons for the kind of weapon the leader wears (window 17, WeaponBook_*): 20 of them; two flags each say hidden, open or done.
## The answer: 1 = left, else the lesson + 2.

const FLAGS := 0x44c
const APART := 50                  # lessons there is room for with each kind
const MANY := 20
const OPEN := 2
const DONE := 3

static var _words_of: Array = []

var field: PortField
var kind := 0                      # 1 to 4


## The page for the weapon the leader has in his hand.
static func open(of: PortField) -> PortLessonsPage:
	var p := PortLessonsPage.new()
	p.field = of
	if not _words_of:
		var all: Variant = PortKnown.json(of.data.path_join("scripts/lessons.json"))
		_words_of = all if all is Array else []
	var weapon: Dictionary = PortMenu.values_of(of.state, of.data, of.state.leads).weapon
	p.kind = int(weapon["weapon"]["sort"]) if weapon else 0
	return p


## Have the texts been exported?
static func there(data: String) -> bool:
	return FileAccess.file_exists(data.path_join("scripts/lessons.json"))


## How far lesson n (from 0) is: below 2 hidden, 2 open, 3 done. Two flags each, lower one first.
func reached(n: int) -> int:
	return field.state.flag(FLAGS + 2 * (APART * (kind - 1) + n), 1) if kind in [1, 2, 3, 4] else 0


## What to do, where the time stands, the time.
func lesson(n: int) -> Array:
	return _words_of[1][MANY * (kind - 1) + n] if kind in [1, 2, 3, 4] else ["", 0, ""]


## Line n of the head: 0 the word over the times, else the name of the kind of weapon.
func caption(n: int) -> String:
	return _words_of[0][n]


## The list; it begins at the first lesson that is not done. The plain page is for when the pictures are missing.
func _ready() -> void:
	list = Rows.new(10, 520, 20)
	ground(box(column([words(caption(kind), 24, GOLD), list])))
	var rows := []
	var first := MANY - 1
	for i in MANY:
		var how := reached(i)
		var l := lesson(i)
		rows.append(["%02d  %s%s" % [i + 1, l[0] if how >= OPEN else "?".repeat(mini((l[0] as String).length(), 20)), "  *" if how == DONE else ""], l[2] if how >= OPEN else "", how >= OPEN])
		if how < DONE and first == MANY - 1:
			first = i
	list.fill(rows, first)
	noise(PAGE_COMES)


## The answer the script waits for. Hidden ones cannot be chosen.
func _chosen(n: int) -> void:
	close(n + 2)


## Closed without a choice.
func _left() -> void:
	close(1)


## The look that belongs to this page.
func _picture() -> PortLook:
	return PortLookLessons.new()
