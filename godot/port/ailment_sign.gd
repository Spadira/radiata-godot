class_name PortAilmentSign
extends RefCounted
## The small picture of an ailment beside the face of somebody in the bars of a fight: a dark tile with the sign on it, which trembles a little. BattleWidget_MakeFa, BattleWidget_Write.

const BUILT := 0xfa                # moving picture of the pack "fight": its two pieces, tile and sign
const TREMBLES := 0xfc
const SHEET_FROM := Vector2(96, 50)      # where the first of the nine lies in the sheet of the menus,
const HERE_FROM := Vector2(416, 0)       # and where in that of the fights; else both tables are the same (Page_IconTable, BattlePage_CopyIconTable)


## Puts one where this piece of the bars lies. ill: number of the ailment. null = there is no picture for it.
static func beside(flat: PortFlat, of: PortFlat.Thing, piece: PortFlat.Piece, ill: int) -> PortFlat.Thing:
	if not PortLookMenu.AILMENTS.has(ill):
		return null
	var how: Array = PortLookMenu.AILMENTS[ill]
	var t := flat.make(BUILT)
	t.at = of.at + piece.at
	t.place = of.place
	t.side = of.side
	t.part(1).order = piece.order
	t.part(2).show()
	t.part(2).order = piece.order - 1
	t.part(2).cut = Vector2(how[0], how[1]) - SHEET_FROM + HERE_FROM
	t.part(2).colour(Color(PortFlat.Thing.tone(how[2]), t.part(2).colours[0].a))
	t.begin(TREMBLES)
	return t
