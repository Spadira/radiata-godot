class_name PortPartyCard
## The card of one person beside the four places of the party: face, name, HP, level, values, ability. Windows 13 and 20 have it (PartyCard_Write of the game).

const UNKNOWN := 0x64052350        # an ability the leader has not learned
const CAPTIONS := {0x14: [17, "Str."], 0x15: [18, "Def."], 0x16: [19, "Eva."], 0x17: [20, "Lck."]}  # part -> line of the windows' own words
const HP_BAR := 9                  # part numbers: the bar
const HP := 0xa                    # "a / b"
const LEVEL := 7                   # of the person
const FACE := 5                    # the small portrait
const NAME := 3
const ABILITY := 0xb               # its name; the five marks of its level follow
const TO_NEXT := 0x12              # experience to the next level
const NEVER := 0x13                # the original hides this part with and without a person
const VALUES := 0x18               # attack, defence, evasion, luck


## Fills card t of this look with person who; 0 = nobody: only the four captions and the empty marks stay. Somebody who is not with us is shown with full HP,
## an ability the leader has not learned himself is faint. PartyCard_Write.
static func write(look: PortLook, t: PortFlat.Thing, state: PortState, who: int) -> void:
	for part: int in CAPTIONS:
		look.say(t.part(part), PortShopPage.told(look.data, CAPTIONS[part][0], CAPTIONS[part][1]))
	t.part(NEVER).show(false)
	var v := PortMenu.values_of(state, look.data, who) if who else null
	if not v or not v.record:
		look.portrait(t.part(FACE), 0)
		t.part(HP_BAR).show(false)
		for part: int in [NAME, ABILITY]:
			look.say(t.part(part), "")
		for part: int in [HP, LEVEL, TO_NEXT, VALUES, VALUES + 1, VALUES + 2, VALUES + 3]:
			t.part(part).number = []
		look.level(t, ABILITY + 1, 0)
		return
	var most := v.most_hp()
	var hp := int(v.record["hp"]) if state.party.any(func(x: Array) -> bool: return x[0] == who) else most
	look.portrait(t.part(FACE), who, look.clothes_of(who))
	look.say(t.part(NAME), PortMenu.name_of(look.data, who))
	t.part(HP_BAR).share(hp, most)
	look.pair(t, HP, hp, most, 4)
	look.count(t, LEVEL, int(v.record["level"]), 2)
	look.count(t, TO_NEXT, PortMenu.to_next(v, who), 7)
	var values := [v.attack, PortShopPage.worn_defence(v), v.with_bonus("eva"), v.with_bonus("luk")]
	for i in 4:
		look.count(t, VALUES + i, values[i], 3)
	var skill := int(v.record["ability"])
	look.say(t.part(ABILITY), PortPage.said(look.data, "abilities", skill) if skill else "", 0 if skill and PortCombo.level(state, skill) else UNKNOWN)
	look.level(t, ABILITY + 1, int(v.record["ability_level"]) if skill else 0)
