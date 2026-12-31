extends "res://port/rooms_check.gd"
## Every chest of the game but the four with a fight inside (rooms_check.gd, fights) is kicked open once: what comes out, that it stays open and empty in a saved and loaded game,
## and that it is open when he comes back into the room:  godot --headless -s port/chests_check.gd [-- FROM-TO | ROOM ..]      places in the list below; five of them take about a minute.

const FULL := 900                  # rounds from the kick until the thing is his and he is free again
const MONEY := 6                   # value of somebody: his dagols
## room, script of the chest, number of its part, thing (0 = dagols), how many, flag (two bits, 3 = emptied), flags on before, thing he has already, and whether nobody can get at it:
## 8 and a are room 1 under other numbers, without ground there, 1b5 and 2e8:207 have no area for the kick, 20b is always hidden. From the lists radiata-decomp makes of the disc (docs/finds.csv).
const CHESTS := [
	["1", 228, 1, 846, 1, 0x7e6, [], 0, false], ["8", 228, 1, 846, 1, 0x7e6, [], 0, true], ["a", 228, 1, 846, 1, 0x7e6, [], 0, true], ["2e", 207, 1, 845, 1, 0x7e4, [], 0, false],
	["2f", 207, 1, 824, 1, 0x7e4, [], 0, false], ["50", 210, 1, 787, 1, 0x7ee, [], 0, false], ["53", 202, 1, 585, 1, 0x806, [], 0, false], ["54", 202, 1, 848, 1, 0x808, [], 0, false],
	["58", 202, 1, 913, 1, 0x838, [], 0, false], ["71", 208, 1, 847, 1, 0x7ea, [], 0, false], ["71", 209, 3, 828, 1, 0x7ec, [], 0, false], ["72", 211, 1, 830, 1, 0x82e, [], 0, false],
	["72", 212, 3, 139, 1, 0x830, [], 0, false], ["72", 213, 5, 848, 1, 0x832, [], 0, false], ["76", 206, 1, 851, 1, 0x834, [], 0, false], ["78", 216, 1, 850, 1, 0x7f0, [], 0, false],
	["78", 217, 3, 853, 1, 0x7f2, [], 0, false], ["7e", 202, 1, 329, 1, 0x804, [], 0, false], ["dc", 226, 1, 848, 1, 0x7fe, [], 0, false], ["dc", 227, 3, 325, 1, 0x800, [], 0, false],
	["de", 202, 1, 830, 1, 0x818, [], 0, false], ["e7", 202, 1, 587, 1, 0x802, [], 0, false], ["ee", 206, 1, 848, 1, 0x7e8, [], 0, false], ["fa", 204, 1, 156, 1, 0x7de, [], 0, false],
	["fa", 205, 3, 847, 1, 0x7e0, [], 0, false], ["114", 203, 1, 852, 1, 0x7d4, [], 0, false], ["116", 210, 1, 863, 1, 0x7dc, [], 0, false], ["117", 217, 1, 0, 300, 0x7da, [], 0, false],
	["11c", 214, 1, 851, 1, 0x7d6, [], 0, false], ["123", 208, 1, 868, 1, 0x7d0, [], 0, false], ["125", 208, 1, 848, 1, 0x7d2, [], 0, false], ["130", 211, 1, 125, 1, 0x850, [], 0, false],
	["138", 220, 1, 845, 1, 0x7e2, [], 0, false], ["13a", 210, 1, 83, 1, 0x856, [], 0, false], ["14b", 202, 1, 848, 1, 0x7f6, [], 0, false], ["14d", 202, 1, 938, 1, 0x7f4, [], 0, false],
	["156", 202, 1, 848, 1, 0x82a, [], 0, false], ["158", 202, 1, 826, 1, 0x82c, [], 0, false], ["15c", 202, 1, 164, 1, 0x822, [], 0, false], ["15c", 203, 3, 0, 3000, 0x824, [], 0, false],
	["15c", 204, 5, 868, 1, 0x826, [], 0, false], ["15c", 205, 7, 337, 1, 0x828, [], 0, false], ["18a", 202, 1, 865, 1, 0x7f8, [], 0, false], ["18a", 203, 3, 583, 1, 0x7fa, [], 0, false],
	["19a", 202, 1, 622, 1, 0x80a, [], 0, false], ["19a", 202, 1, 826, 1, 0x80a, [], 622, false], ["19e", 202, 1, 103, 1, 0x80c, [], 0, false], ["1a5", 204, 1, 648, 1, 0x80e, [], 0, false],
	["1b1", 202, 1, 843, 1, 0x84e, [], 0, false], ["1b5", 202, 1, 145, 1, 0x86e, [], 0, true], ["1ba", 224, 1, 829, 1, 0x812, [], 0, false], ["1bf", 232, 1, 842, 1, 0x814, [], 0, false],
	["1c4", 202, 1, 841, 1, 0x810, [], 0, false], ["1cd", 216, 1, 586, 1, 0x854, [], 0, false], ["203", 203, 1, 617, 1, 0x820, [], 0, false], ["20b", 216, 1, 336, 1, 0x86a, [], 0, true],
	["215", 207, 1, 848, 1, 0x836, [], 0, false], ["22d", 202, 1, 865, 1, 0x848, [], 0, false], ["22e", 202, 1, 843, 1, 0x84a, [], 0, false], ["279", 202, 1, 334, 1, 0x84c, [], 0, false],
	["27d", 202, 1, 845, 1, 0x846, [], 0, false], ["283", 202, 1, 939, 1, 0x852, [], 0, false], ["287", 202, 1, 851, 1, 0x842, [], 0, false], ["289", 202, 1, 145, 1, 0x844, [], 0, false],
	["295", 212, 1, 333, 1, 0x868, [0x329], 0, false], ["2a7", 202, 1, 126, 1, 0x840, [], 0, false], ["2c0", 202, 1, 865, 1, 0x83c, [], 0, false], ["2cc", 202, 1, 865, 1, 0x83c, [], 0, false],
	["2d2", 202, 1, 830, 1, 0x83e, [], 0, false], ["2e0", 202, 1, 579, 1, 0x83a, [], 0, false], ["2e8", 203, 1, 0, 1000, 0x81c, [], 0, false], ["2e8", 207, 1, 0, 500, 0x81c, [], 0, true],
	["30c", 209, 1, 846, 1, 0x81e, [], 0, false], ["3e2", 200, 1, 827, 1, 0x1f8f, [], 0, false],
]


## The chests that were asked for.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	no_creatures = true                                  # one that comes by would get the kick
	var args := OS.get_cmdline_user_args()
	var some := CHESTS
	if args and "-" in args[0]:
		some = CHESTS.slice(int(args[0].get_slice("-", 0)), int(args[0].get_slice("-", 1)))
	elif args:
		some = CHESTS.filter(func(c: Array) -> bool: return c[0] in args)
	for c: Array in some:
		await _kick_open(c)
	print("%d chests" % some.size())
	print(preload("res://port/verdict.gd").line("chests_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Does the lid stand open? Asked in the first round in a room: the movement of an emptied chest is put to its end at once, and is over then.
func _is_open(part: int) -> bool:
	for i: int in field.motion.orders:
		if str(field.motion._names[i]).begins_with("EVA_treasure%02d" % part):
			return field.motion.orders[i].begin == field.motion.orders[i].end
	return false


## What he has: of the thing, or dagols.
func _has(n: int) -> int:
	return field.people.days.count(1, n) if n else int(field.people.value(1, MONEY))


## A kick at the chest, and all that follows. Returns whether there was a place to kick from.
func _kick_at(c: Array) -> bool:
	if not _put_before(c[1]):
		return false
	await play(5)
	field._kick = true
	var rest := 0
	for i in FULL:
		field._talk = field.people.plate != null and field.people.plate.up and i % 30 == 0
		await play(1)
		rest = rest + 1 if i > 90 and at_leisure() and not (field.people.plate and field.people.plate.up) else 0
		if rest > 30:
			break
	return true


## One chest from the first kick to the third visit.
func _kick_open(c: Array) -> void:
	var what := "%s:%d" % [c[0], c[1]]
	if not await open(c[0], 1, c[6], 12.0, 0):
		return
	if c[7]:
		PortBag.add(field.state, data, 1, c[7], 1)
	var shut := not _is_open(c[2])
	await play(400, at_leisure)
	var had := _has(c[3])
	var there := await _kick_at(c)
	if c[8]:
		tell(what + " cannot be kicked", there, false)
		return
	tell(what + " shut, kicked, emptied, what came, he is free", [shut, there, field.state.flag(c[5], 1), _has(c[3]) - had, at_leisure()], [true, true, 3, c[4], true])
	if field.state.flag(c[5], 1) != 3:
		return
	var next := PortSave.go_on(root, JSON.parse_string(JSON.stringify(PortSave.take(field))), data, Mods.new(data.path_join("../mods"), false), field)
	if not next:
		tell(what + " saved and loaded", false, true)
		return
	field = next
	field.set_physics_process(false)
	var kept := _is_open(c[2])
	await play(400, at_leisure)
	had = _has(c[3])
	await _kick_at(c)
	tell(what + " loaded: open, and a kick brings nothing more", [field.room.id, kept, _has(c[3]) - had, at_leisure()], [c[0], true, 0, true])
	field.enter(c[0], 1)
	tell(what + " open when he comes back", [_is_open(c[2]), field.state.flag(c[5], 1)], [true, 3])
