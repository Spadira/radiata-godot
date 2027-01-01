class_name PortLookGoes
extends CanvasLayer
## Closed pages slide out: their moving pictures stay behind here and play their last movement (Widget_LeaveWith). The script that asked for the window waits until all of it is gone (Window_Update).

## Pack -> how a moving picture is built -> its last movement (method 2 of the widgets). What is not in here goes at once.
const GOES := {
	screens = {0xa: 0xe, 0x16: 0xe, 0x1e: 0x22, 0x2a: 0x2e, 0x30: 0x34, 0x15e: 0x162,                       # boxes: list, words, questions, notice
		0x46: 0x4a, 0x6a: 0x4a, 0x52: 0x56, 0x5e: 0x62, 0x6e: 0x74, 0x82: 0x86, 0x8c: 0x90, 0x96: 0x9a, 0x136: 0x13a, 0x16c: 8, 0x19a: 0x19e,      # shop
		0xd2: 0xe, 0xe4: 0xe8, 0xea: 0xee, 0xfe: 0x102, 0x17e: 0x182, 0x104: 0x108, 0x172: 0x176, 0x184: 0x188,      # party; the friends go with the movement of the boxes, as in the original
		0x10e: 0x112, 0x11a: 0x11e, 0x120: 0x124, 0x126: 0x12a, 0x140: 0x144,                                   # jobs, lessons
		0x1ae: 0x1b2, 0x1be: 0x1c2, 0x1c8: 0x1cc, 0x1ce: 0x1d2, 0x1d4: 0x1d8, 0x1da: 0x1de},                    # full bag
	menu = {0x56: 0x5a, 0x88: 0x5e, 0x172: 0x174, 0x20c: 8, 0x242: 0x240, 0x244: 0x240, 0x246: 0x240, 0x248: 0x240, 0x24a: 0x240, 0x24c: 0x240, 0x24e: 0x240, 0x250: 0x240, 0x252: 0x240, 0x254: 0x240,
		0x2f6: 0x2f8},                      # line-ups of the links; the note over the persons goes on to the right as it came (MenuItemAll_Leave)
	save = {0x1e: 0x22},
	fight = {0xfe: 0x102},
}
const HAND_FADES := 0x168          # of the pack "screens": the hand (FieldCursor_PlayLeave); nobody waits for it

static var _all: Array = []        # those under way

var _flat: PortFlat                # draws and steps them
var _hand: PortFlat.Thing          # null = none
var _rest := 0.0                   # rounds not stepped yet


## Takes over what the page has on the screen. The pages of the pause menu do that among themselves (PortLook.take_over).
static func begin(p: PortPage) -> void:
	var look := p.picture
	if not look or look is PortLookMenu or not p.slides or not p.is_inside_tree():
		return
	var g := PortLookGoes.new()
	g._flat = PortFlat.open(PortLook.data, look._pack, PortLook.mods)
	var packs := {look._pack: g._flat}
	for t: PortFlat.Thing in look.things.duplicate():
		var pack := t._flat._pack
		var last: int = HAND_FADES if t == look.hand and pack == "screens" else GOES.get(pack, {}).get(t.built, -1)
		if not t.pieces_shown or last < 0 and not t.leaves:
			continue
		if not packs.has(pack):
			packs[pack] = PortFlat.open(PortLook.data, pack, PortLook.mods)
			packs[pack].visible = false
			g._flat.add_child(packs[pack])
		t._flat = packs[pack]
		g._flat.things.append(t)
		if t == look.hand:
			g._hand = t
		if not t.leaves:
			g._flat.leave(t, last)
	if not g._flat.things:
		g._flat.free()
		g.free()
		return
	g.add_child(g._flat)
	g.layer = p.layer
	g.add_to_group(PortPage.OVER)
	_all.append(g)
	var at: Node = p
	while at is PortPage:
		at = at.get_parent()
	at.add_child(g)


## Does anything but a hand still slide?
static func running() -> bool:
	_all = _all.filter(func(g: Variant) -> bool: return is_instance_valid(g) and not g.is_queued_for_deletion())
	return _all.any(func(g: PortLookGoes) -> bool: return g._flat.things.any(func(t: PortFlat.Thing) -> bool: return t != g._hand))


## All of it goes at once: the window was closed without waiting (Window_Tell, order 2).
static func drop() -> void:
	if running():
		for g: PortLookGoes in _all:
			g.queue_free()


## Rounds of 1/60 s, at most six at once after a slow picture.
func _process(delta: float) -> void:
	_rest = minf(_rest + delta * 60, 6)
	while _rest >= 1:
		_rest -= 1
		_flat.step()
	_flat.show_between(_rest)
	if not _flat.things:
		queue_free()
