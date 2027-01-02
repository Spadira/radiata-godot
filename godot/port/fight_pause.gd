class_name PortFightPause
## The big menu in the middle of a fight (triangle): when it opens, and what is done when it closes (PadBrain_Update, Fight_OpenMenu, PauseMenu_End, PauseMenu_UseInFight).

const FORBIDS := 0x400             # of what the player may not do now
const OPENS := 5                   # noise


## He stands or walks, and his ailment lets him use things.
static func may_open(of: PortField) -> bool:
	var f := of.fight
	if not f or not f.led or of.page or of.showing or of.people.message.up or f.blast or f.thing or f.still > 1 or f.is_held():
		return false
	var a := f.led.actor as PortFighter
	return a.shown and not a.defeated and not f.links.leads(a) and not f.end.runs(f.led) and a.state() in [1, 2] and not f.forbidden & FORBIDS and a.effects.lets(PortEffects.LETS_USE)


## Opens the pause menu over the fight; bars and marks are away meanwhile, and the fight stands. Fight_OpenMenu.
static func open(of: PortField) -> void:
	var m := PortMenu.open(of)
	of._show_page(m, func(order: Variant) -> void: _closed(of, order))
	m.come_up(func() -> void: of.people.sound.mute(true))                             # noises of the fight go on unheard (Program_ToMenu)
	of.people.sound.noise(0, OPENS, PortPage.LOUD, 0x50000000)
	of.fight_show.flat.visible = false
	of.fight_show.visible = false


## order: [thing, for whom] or nothing.
static func _closed(of: PortField, order: Variant) -> void:
	of.people.sound.mute(false)
	PortVeil.bright(of, PortPage.COMES)
	of.fight_show.flat.visible = true
	of.fight_show.visible = true
	for f in friends(of.fight):
		if f.copy == 0:
			renew(of, f)
	of.fight_show.come_in()                              # after the values are renewed, or they would move at once
	if order is Array:
		var fight := of.fight
		fight.thing = PortFightThing.open(fight, order[0], fight.led.actor, order[1])
		if fight.thing:
			fight.thing.used_up = PortFightMenu.take_out.bind(of.state, fight.data, order[0])


## The fighters on the player's side.
static func friends(fight: PortFight) -> Array:
	return fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 0)


## What was put on or chosen in the menu counts at once. With another weapon or other clothes he gets the figure and the movements for it, and drops what he was doing (Fighter_ChangeWeapon).
static func renew(of: PortField, f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	var kept: Dictionary = of.state.records.get(f.id, {})
	if kept and not is_same(kept, f.values.record):      # a fight without consequences has numbers of its own; only what he wears and can comes over
		for k: String in kept:
			if k.ends_with("_bonus") or k in ["ability", "ability_level"]:
				f.values.record[k] = kept[k]
		f.values.record["hp"] = mini(int(f.values.record["hp"]), f.values.most_hp())
	var worn := of.state.worn_by(f.id)
	var other := worn != f.values.worn and of.state.worn.has(f.id)
	if other:
		f.values.dress(worn)
	else:
		f.values.reckon()
	a.effects.renew()
	if other and f.id == of.state.leads:
		of.fight.refit(f, of.data, of.mods, of.people.led.clothes)
		if of.fight.played:
			of.fight.played.other_weapon(f)
	if f.id == 1:
		a.blows.combo = of.state.combo(int(f.values.weapon["weapon"]["sort"]) if f.values.weapon else 0)
	elif f == of.fight.led and not a.alone and PortCompanion.is_one(of.state, f.id):
		a.blows.combo = PortCompanion.combo(of.state, of.data, f.id).filter(func(n: int) -> bool: return n < PortCompanion.BIG)
