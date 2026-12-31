class_name PortEnemyCard
extends RefCounted
## What the Analysis Ball tells of somebody in a fight: name, level, HP, element of his defence, and what his attacks can do to others.
## Window 4 of the game: EnemyPage_Update, EnemyWindow_Build and EnemyWindow_Fill. The fight stands while it is up; the bars and the picture stay.

const PAPER := 0xd6                # moving pictures of flat/fight.json: the paper with its texts
const COMES := 0xd8
const GOES := 0xda
const SHADE := 0x1a  # the dark sheet over the picture
const DEAF := 60                   # rounds in which no button closes it
const CLOSES := ["circle", "cross", "square", "triangle", "L1", "L2", "L3", "R1", "R2", "R3"]
const NAME := 2  # parts of the paper
const LEVEL := 4
const HP := 6
const ELEMENT := 8
const DOES := [10, 11]             # two lines
const NO_NUMBERS := 12             # stands in the place of the HP when they are kept secret
const HEADINGS := {5: [21, "HP:"], 7: [22, "ELEMENT:"], 9: [23, "SPECIAL:"]}      # part -> line of the fight's own words, and what it says without them
const ELEMENTS := ["None", "Earth", "Water", "Fire", "Wind"]
# what an attack can do: the word, and the effects that mean it (HitEffect_Numbers). "Petrity" is a slip of the original
const CAN := [["Paralyze", [1]], ["Confuse", [2]], ["Freeze", [3]], ["Blaze", [4]], ["Petrity", [5]], ["Poison", [6]], ["Bind", [7]], ["Blind", [8]], ["Curse", [9]],
	["Steal", [21]], ["HP Heal", [22, 23]], ["Recover", [19]], ["Steal HP", [24, 90]], ["Death", [20]]]
const STEALS_HP := 24
const LINE := 26                   # letters of the first line; what does not fit goes into the second

var who: PortFighter  # told about
var texts := {}                    # part -> what stands there, for checks
var flat: PortFlat                 # the pictures over the fight; null = none, as in checks
var _paper: PortFlat.Thing  # both on the picture
var _shade: PortFlat.Thing
var _age := 0  # rounds
var _pressed := false  # a button that closes it


## Fills it in for this fighter. The pictures come when somebody shows it (show_on).
func _init(fight: PortFight, about: PortFighter) -> void:
	who = about
	var data := fight.missiles._folder
	for f in fight.fighters:
		if f.actor == who:
			texts[NAME] = f.values.record["name"] if f.values.record.get("name") else PortMenu.name_of(data, f.id)
	for n: int in HEADINGS:
		texts[n] = PortFightMenu.word(data, HEADINGS[n][0], HEADINGS[n][1])
	texts[LEVEL] = str(int(who.values.record["level"]))
	if who.unhurt:
		texts[NO_NUMBERS] = "????/????"
	else:
		texts[HP] = "%d/%d" % [int(who.values.record["hp"]), who.values.most_hp()]
	texts[ELEMENT] = ELEMENTS[who.values.element_worn] if who.values.element_worn < ELEMENTS.size() else ELEMENTS[0]
	var lines := can_do(who)
	for i in 2:
		texts[DOES[i]] = lines[i]


## Two lines: what the hits of all his attacks can do to others, what his weapon adds to them, and whether his ability steals HP. AiMoves_Build, Fighter_HitEffectMask and EnemyWindow_Fill.
static func can_do(of: PortFighter) -> Array:
	var met := {}
	for n: String in (of.blows.attacks if of.blows else {}):
		for h: Dictionary in of.blows.attacks[n]["hits"]:
			for e: Array in h["effects"]:
				met[int(e[0]) & 0xfff] = true
	if of.values.weapon and int(of.values.weapon["effect"]) >> 12 == PortEffects.WEAPON:
		met[int(of.values.weapon["effect"]) & 0xfff] = true
	if of.effects.by_ability(STEALS_HP):
		met[STEALS_HP] = true
	var out := ["", ""]
	var at := 0
	for c: Array in CAN:
		if not (c[1] as Array).any(func(e: int) -> bool: return met.has(e)):
			continue
		if out[at]:
			out[at] += "/"
		if at == 0 and LINE - (out[0] as String).length() < (c[0] as String).length():
			at = 1
		out[at] += c[0]
	if not out[0]:
		out[0] = "Nothing"
	return out


## Lays it over the picture of the fight.
func show_on(on: PortFlat) -> void:
	if flat or not on.there():
		return
	flat = on
	_shade = flat.make(SHADE)
	_paper = flat.make(PAPER)
	_paper.begin(COMES)
	for n: int in texts:
		if n <= _paper.pieces.size():
			_paper.part(n).text = texts[n]
	_paper.part(LEVEL).text = ""
	_paper.part(LEVEL).number = PortFlat.digits(int(texts[LEVEL]), 2)
	_paper.part(HP).text = ""
	if texts.has(NO_NUMBERS):
		_paper.part(HP).show(false)
	else:
		_paper.part(HP).number = PortFlat.digits(int(who.values.record["hp"]), 5) + [10] + PortFlat.digits(who.values.most_hp(), 5)
		_paper.part(NO_NUMBERS).show(false)


## A button went down. true = it was for this.
func press(button: String) -> bool:
	if button in CLOSES and _age >= DEAF:
		_pressed = true
	return button != ""


## One round. false = it is over: a button has closed it, or the one it tells of is gone.
func step() -> bool:
	_age += 1
	if not _pressed and who.shown and not who.defeated:
		return true
	if flat:
		flat.leave(_paper, GOES)
		flat.leave(_shade)
		flat = null
	return false
