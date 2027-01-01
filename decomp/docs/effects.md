# Effects, abilities, commands and links

This page is about what effects DO. What they look like: fire, smoke, sparks of a hit and trails of weapons in [particles.md](particles.md), screen effects in [drawing.md](drawing.md).

What equipment, abilities, spells, food, commands and links *do* is one list of running effects (`[37fe88] + 60`). `Effect_Start` (2e02f0) begins one; there is a class for each.
How numbers and names were found: the table that ties abilities to effects (file kind 5, piece 2; on the disc in file 206, piece 11) and the item table (basic table 5, 28 bytes each: effect +6, value +8) lie in memory, names and texts of the abilities are pieces 5 and 6 of room 0. The texts of the 38 named abilities fit their effects but for one: "Bad Carrier" says it gives afflictions to foes when attacking, the code does it the other way round (74). Number 32 is a leftover: its name and text are still Japanese ("Auto Guard", guards by itself when idle), its effect is only LUK.

**All effect numbers here are decimal.** In the source some stand in hexadecimal (`0x4c` = 76).

An effect's number is 16 bits: the lower 12 say which, the upper 4 where it comes from.

| upper bits | from |
|---|---|
| 0, 1 | a hit or a spell; 1 goes back to the attacker |
| 2 | equipment |
| 5 | what a weapon gives to those it hits |
| 9 | using an item (also outside of fights), and orders of the story scripts (command d5, for instance 9013 hex = cure every ailment) |
| 11, 13 | commands and links, for a time |
| 12 | an ability |
| 14 | what a fighter does itself, as "Play Dead" |

Kinds 0, 1, 11 and 13 only begin while a fight runs, 3, 4, 6 to 8 and 10 never begin (`Effect_Start`, first switch).

An order for an effect (`Effect_Start`, second argument): +0 number, +4 / +8 who causes it (person, copy), +c / +10 on whom, +14 value. For 25-29, 31, 32, 57, 88, 108 and 113 the lower 16 bits of the value are the strength, the upper 16 how long it lasts in 1/60 seconds (0 = no end); for 56, 61 (from an item) and 84 the whole value is the time.

## Effects that last

"values" = the block at body + 8c of a fighter.

**Several at once:** equipment, ability and link add up, unless the row says something else. An item, a command or a hit does not add to another item, command or hit: the same effect from sources 0, 1, 9 and 11 is ended first. An ability (12), a link (13) and what a fighter does itself (14) end the same effect of these four sources too when they start; only equipment (2) and weapons (5) end nothing. Whoever is in a link gets nothing from 25-29, 31, 32, 57, 61, 88, 89 by a command (26-29, 31, 32 also not by a hit, 61 also not by an item), and `Link_Begin` ends those of 26-29, 31, 32, 88, 108 that come from hits, items and commands.

| effect | what it does |
|---|---|
| 1-9 | the ailments, see [fighter.md](fighter.md) |
| 54 | an ailment ends by itself after so long, in 1/60 seconds (960 = 16 seconds); only in fights. A new ailment starts the time again |
| 55 | every second so many HP, only in fights; below 0 they are lost, and that can defeat him |
| 61 | no ailment takes hold (one he already has stays); does not help against death at once (20) |
| 93 | nobody can aim at it |
| 96 | cannot be defeated: 1 HP stays; against death at once (20) he keeps all he had |
| 97 | guards without doing anything, but not against blows from behind (within 60 degrees of straight behind him) |
| 108 | more HP at most |
| 114 | percent off when buying in shops; only when the leader wears it |
| 116 | Jack, led by the player, always walks with motion set 2, which else belongs to a stick pushed halfway (Leprechaun) |
| 118 | ailments are gone after the fight |
| 119 | tsuchinokos are met more often: flag 392 (hex) is on while anybody wears it, and each night it is on doubles the number of the 8 places where one stands (starts at 1; set back every tenth day, then doubled again) |
| 120 | outside of fights 1 HP for the wearer each time the leader has gone as far as the value (Power Stone: 60) |
| 128 | his small hits (under 5 % of the target's most HP) make the target flinch too |
| 25-29, 31, 32, 88, 113 | Adds to the bonus of ATK (25, 26, 27), DEF (31, 88), EVA (28, 29) or LUK (32, 113); 27, 88 and 29 as percent of the own number without any bonus, cut to a whole number (15 % of ATK 25 = 3). This is worked out once, when the effect starts: a new level or a berry changes nothing until the thing is put on again, the leader's cursor in the equipment list stands on another thing for the same place (the comparison takes the worn one off and starts it anew), the wearer leaves and joins, or a save is loaded |
| 25 (more) | besides the ATK his attacks hit everybody, his own side too, as when confused (Berserker); not those that only go for one target or himself |
| 113 (more) | with the leader wearing it, the slot machine has only 3 of the 4 signs |
| 129 | Adds the same number of points to the bonus of ATK, DEF, EVA, LUK and to the most HP |
| 35, 36 | ATK, DEF, EVA and LUK up by so many points (not the HP), 35 by day (6 to 18 o'clock), 36 by night; looks at the clock every picture |
| 38-41 | Percent less damage from an element: values +2 earth (41), +4 water (39), +6 fire (38), +8 wind (40) |
| 24 | Percent of the damage dealt that comes back as HP: values +50 |
| 57 | Walking speed in percent: values +a, at most 50 count. The leader in a fight has 20 percent anyway, and this counts INSTEAD of them: below 20 it makes him slower. For Jack it is also added to his pace outside (saved part +4e0, 120, at most 150) |
| 59 | The big spell is ready sooner by so many 1/60 seconds (not percent), of 60 for level 2 and 120 for level 3: values +c |
| 60 | Miracles are ready sooner by so many 1/60 seconds (not percent), of 120: values +e |
| 62 | The volty gauge fills faster, percent, for hits he gives and, only for those who are not on Jack's side, for hits they take: values +10 |
| 63 | His hits throw harder: 20 times the value is added to the push, but only of blows that push at all; so the target flies or slides further; whether it falls is decided by the bits of the hit, not by the push: values +14 |
| 64 | Percent more dagols after a fight, for the whole party: +244 of the reward |
| 65 | Better chance of things after a fight, for the whole party: +248 of the reward. Things of monsters are left TWICE as often as soon as it is above 0, whatever the value; only for the thing of a person does the value count, in percent |
| 117 | Percent more experience after a fight, for everybody who gets some: +24c of the reward |
| 66-69 | More practice points for each opponent he DEFEATS with one hand (66), two hands (67), axe (68), spear (69), 1 point without it; only for the one the player leads, no more damage: values +18 to +1b |
| 73 | Chance to keep 1 HP when he would lose the last (by a blow or by poison), but not against death at once (20): values +1c |
| 74 | Chance that whoever strikes him with a plain attack, not guarded, catches the ailment he has himself, if it takes hold; without an ailment of his own it does nothing: values +1e. The game's text says the opposite ("Gives afflictions to foes when attacking") |
| 75 | Chance that stealing from him fails: values +20 |
| 76 | Chance that a blow that breaks guards does not break his: values +22. Whoever has it, even with value 0, also guards against blows from every side |
| 77 | Chance not to be knocked down: values +24 |
| 78 | Chance of no damage while guarding: values +26 |
| 89 | The defence is 0 while it lasts |
| 94 | Barrier: only the kind of attack with this number still works on him (kind = +6 of the attack on the disc), all others do no damage, give no ailment and do not make him flinch: values +2a (-1 = no barrier). Not added up, the last one counts |
| 98-107 | Resistance to ailment n (97 + n) or to all (107), percent, added up, 100 = never: values +2a + 2 * n. A roll of its own before the usual one; does not help against death at once |
| 109 | In a link each hit on him costs less of the gauge, percent; of up to four the largest counts: values +46 |
| 110 | The volty blast is stronger, percent: values +48 |
| 111 | More critical hits: so many points are added to a roll of 0 to 99 (plus LUK / level of the attacker, less that of the target) that needs 95; never on a guarded hit: values +4a |
| 112 | Commands and the links 3, 6 and 9 of the leader who wears it, and the wearer's own volty blast (100) and volty blow (10), cost less of the gauge, percent, at most 100: values +4c |
| 115 | Chance that a surprise attack on the party is called off, added up over all who are in the fight: values +4e |
| 125 | He STEALS more easily (21): 10 times the value is added to a roll that needs 100. It does nothing for ailments: values +54. No thing and no ability of the game has it |

## Effects that happen once

| effect | what it does |
|---|---|
| 10-18 | cures ailment n - 9 |
| 19 | cures every ailment |
| 20 | death at once, if it takes hold: a hit only notes it, and only when the resistance in percent of the one hit lets it through (as with an ailment); the roll comes at the end of the combo: attack / 200 + 0..99 + LUK / 8 of the attacker - resistance above 100 |
| 21 | steals: enemies any thing that is not worn, Jack's side what the enemy leaves behind (values +76), once from each. Enemies steal only from the leader |
| 22, 23 | HP: points (22); percent of the most HP with its bonus, cut to a whole number (23) |
| 24 (from a hit) | HP for the attacker, percent of the damage |
| 44, 46, 47, 48 | ATK, DEF, EVA, LUK up for good, at most to 999 (berries and the like, not in fights) |
| 49 | more HP at most, for good |
| 51, 52 | 51: all four up for good (not the HP); 52: only one of them, by chance among those still below 999 |
| 90 | the target gets as many HP as the last hit of the same attacker took: Black Magic Song hits the allies and then the leader |
| 91 | gives an item |
| 92 | HP in percent and the same number of points in the gauge (Tsuchinoko Dumpling: 100); outside a fight the points go to Jack (person 1) when the one who eats it is in the party |
| 95 | so many points in the gauge; only from a command (28, which the game does not use, 30 points) |
| 83 | (from a hit) by chance (value in percent) the attacker grabs the target |
| 86 | (book, outside of fights) the leader learns the command with this number: story flag 3b6 + number (hexadecimal) is set, and the lists of commands show those whose flag is on |
| 122 | (Flee Ball, in a fight) the one it is used on and all fighters of his side flee, by chance: 90 percent, 100 when his level is 6 or more above the highest of his opponents; not where the fight forbids it (brain of kind 103, hexadecimal) |
| 123 | (Analysis Ball, in a fight) opens window 4 with the person number of the target, if it is alive: the data of an enemy |
| 124 | (Celestial Nectar, in a fight) one who began this fight and is gone, that is, was defeated, comes back; not the leader. He likes one better for it (+10). He comes back with 20 % of his most HP (cut), without an ailment, at his old place or the nearest free one; until he has faded in nobody can aim at him, hits pass through and he does nothing |

Others: 130 with value 1 or 2 changes the name and look of person 45 (1 Cornelia, 2 Rachel); with 0 (Cornelia's staff) she is Cornelia by day (6:00 to 18:00) and Rachel by night; this changes only outside of fights and while she is in the party. 84: the one it was done to moves at half speed for a time (counted at his values +28); no grab starts it, the only attack with it is motion 28 of person 243; the effect is kept with the one who grabs, `Grab_End` (20394570) ends it. 56: 1 to 5 HP every 20/60 second, only in fights. 121: another sound for kicks (flags 378, 379, sound 16 instead of 32, hexadecimal). 126 sets flag 1cb: people do not answer when bumped into, hunters and birds ignore Jack; 124 scripts in the files of persons ask it (decimal, bundles not counted). No thing and no ability has 121 or 126.

## Using a thing

**Outside a fight** a person can only be chosen if the thing helps him: HP things need missing HP and somebody who is not defeated, a cure needs just that ailment, a berry a value below its limit, a book a command not known yet. For the whole party it is enough that it helps one. The effect comes first, then one piece is taken from the leader's bag, and only if the thing is used up by use (bit 6 of +15 in the item table).

**In a fight** anybody of Jack's side with HP left can be chosen, also with full HP; Celestial Nectar only for one who is no longer there. The menu takes nothing away. The fighter must stand or walk, else he refuses and the thing stays. The script of his motion "use thing" takes the piece at its start and only then throws the helper that carries the effect. So whoever is interrupted in between loses the thing without any effect.

**How much the things give** (item table, +8):
- HP for one: Herb Extract 90, Herb Extract S 300, DX 800, MAX 99,999.
- HP for the whole party: Moon Stone Chip 70, Moon Stone 240, Revival Stone Chip 700, Revival Stone 99,999. Tria Milk and Polpo's Soup 160.
- One ailment: Cure Drop (effect 15), Cure Needle 10, Eye Drops 17, Bell Amulet 16, Heating Tablet 12, Cooling Spray 13, Mint Drop 11, Holy Water 18, Flexibility Lotion 14. Every ailment: Sage for one, Cleansing Stone for the party (19).
- For good: Strength, Defense, Evasion and Luck Berry + 2, Life Berry + 10 to the most HP, Mystery Berry + 2 to one value by chance, Growth Stone + 2 to all four.
- For 60 seconds, only in a fight: Recovery Pills (56), Invincibility Med (61). - Thrown at an enemy, only in a fight, the number is the strength of the ailment: Mud Powder (1) and Mustard Powder (8) 2.0, Panic Powder (2) 2.3, Snow (3), Magma (4), Toadstool (6), Startle Powder (7) and Mass of Enmity (9) 1.8, Cement Powder (5) 1.0.

## Abilities

Number in the record at +64, level at +65. A record of the table: effect, then the value for level 1 to 5. Only the leader can change his ability, to any whose level in the flags from 708 on is above 0. Level and points of the old one are put away in the flags (708 and fa0 on, hex), those of the new one are taken out, and the running effect is exchanged.

| | ability | effect | level 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|---|---|
| 1 | Strength Plus | 26 | 3 | 6 | 10 | 15 | 20 |
| 2 | Defense Plus | 31 | 3 | 6 | 10 | 15 | 20 |
| 3 | Evasion Plus | 28 | 3 | 6 | 10 | 15 | 20 |
| 4 | Luck Plus | 32 | 3 | 6 | 10 | 15 | 20 |
| 5 | Max HP Plus | 108 | 20 | 50 | 100 | 200 | 300 |
| 6 | Prevent Poison | 103 | 20 | 25 | 33 | 50 | 100 |
| 7 | Prevent Paralyze | 98 | 20 | 25 | 33 | 50 | 100 |
| 8 | Prevent Blind | 105 | 20 | 25 | 33 | 50 | 100 |
| 9 | Prevent Freeze | 100 | 20 | 25 | 33 | 50 | 100 |
| 10 | Prevent Blaze | 101 | 20 | 25 | 33 | 50 | 100 |
| 11 | Prevent Petrify | 102 | 20 | 25 | 33 | 50 | 100 |
| 12 | Prevent Curse | 106 | 20 | 25 | 33 | 50 | 100 |
| 13 | Prevent Confuse | 99 | 20 | 25 | 33 | 50 | 100 |
| 14 | Prevent Bind | 104 | 20 | 25 | 33 | 50 | 100 |
| 15 | Prevent Steal | 75 | 20 | 25 | 33 | 50 | 100 |
| 16 | Stop Afflictions | 107 | 12 | 16 | 25 | 33 | 50 |
| 17 | Fire Defense | 38 | 10 | 15 | 20 | 25 | 30 |
| 18 | Water Defense | 39 | 10 | 15 | 20 | 25 | 30 |
| 19 | Wind Defense | 40 | 10 | 15 | 20 | 25 | 30 |
| 20 | Earth Defense | 41 | 10 | 15 | 20 | 25 | 30 |
| 21 | Status Cure | 54 | 960 | 840 | 720 | 600 | 480 |
| 22 | Auto Cure | 55 | 1 | 2 | 4 | 8 | 10 |
| 23 | Fighting Spirit | 62 | 20 | 40 | 60 | 80 | 100 |
| 24 | Nine Lives | 73 | 10 | 15 | 20 | 25 | 30 |
| 25 | 100t Body | 77 | 20 | 25 | 33 | 50 | 100 |
| 26 | Complete Defense | 78 | 20 | 40 | 60 | 80 | 100 |
| 27 | Fierce Defense | 76 | 20 | 25 | 33 | 50 | 100 |
| 28 | Colossal Power | 63 | 0.5 | 0.7 | 1.0 | 1.5 | 2.0 |
| 29 | Iron Link | 109 | 10 | 20 | 30 | 40 | 50 |
| 30 | Absorb HP | 24 | 2 | 4 | 6 | 8 | 10 |
| 31 | Full Power | 110 | 10 | 20 | 30 | 40 | 50 |
| 32 | (Japanese leftover, "Auto Guard") | 32 | 20 | 40 | 60 | 80 | 100 |
| 33 | Berserker | 25 | 20 | 25 | 30 | 35 | 40 |
| 34 | Bad Carrier | 74 | 10 | 15 | 20 | 25 | 30 |
| 35 | Sharp Edge | 111 | 5 | 10 | 15 | 20 | 25 |
| 36 | King of Day | 35 | 5 | 10 | 15 | 20 | 25 |
| 37 | King of Night | 36 | 5 | 10 | 15 | 20 | 25 |
| 38 | Save Volty | 112 | 10 | 15 | 20 | 25 | 30 |
| 39 | Tri-emblem | 129 | 10 | 20 | 30 | 40 | 50 |

## Commands

The leader gives them in a fight (`Fighter_StartCommand`, 203969a0). How long an order lasts, who answers and what the price does when it is broken off: see "Orders and links" in [fight-course.md](fight-course.md). The texts are the game's own; the missing numbers have none. The whole price must be in the gauge, although "Save Volty" then takes less. What is taken is rounded up to a whole number.

| | command | what the game says |
|---|---|---|
| 1 | Attack Enemy | One - Continual - VP Use 0 Attacks the leader's target. Commands everyone to concentrate their attacks. |
| 2 | Cure Friend | One - Continual - VP Use 3 Cures a specified ally's HP and all afflictions. It is useless giving this command to one with no healing abilities. |
| 3 | Backup | One - Continual - VP Use 0 Backs up a specified ally. The foe attacking that ally will get attacked. |
| 4 | Be Bait | One - Continual - VP Use 0 Antagonizes the leader's target and runs around. Does not work on all foes. |
| 5 | Back Away | One - Continual - VP Use 0 Backs away from foes so as to avoid damage. |
| 6 | Play Dead | One - Continual - VP Use 0 Allies fall to the ground to avoid attacks. Beware of damage from those close by. |
| 7 | Go Nuts | One - Continual - VP Use 0 Allies act of their own will. Cancels any other previous command. |
| 8 | Use Volty | One - VP Use 0 Releases a volty blast. The volty gauge must be full. Only works on allies who have volty blasts. |
| 9 | Everyone Go Nuts | All - Continual - VP Use 0 All allies act of their own will. |
| 13 | Power Injection | All - VP Use 20 Temporarily increases the strength of all allies. |
| 15 | Fast Speed | All - VP Use 18 Temporarily increases the agility of all allies. |
| 16 | Endurance | All - VP Use 20 Temporarily increases the defense of all allies. |
| 18 | Last Resort | All - VP Use 12 Temporarily increases the strength of allies greatly. However, defense becomes 0. It may not work on weakened allies. |
| 20 | Heaven's Gate | All - VP Use 40 Temporarily cures and protects party from all afflictions. |
| 21 | Circle Song | All - VP Use 30 Restores a small amount of HP to all allies. A song of courage. |
| 22 | Life Song | All - VP Use 60 Restores a fair amount of HP to all allies. A song of heal. |
| 23 | Black Magic Song | All - VP Use 12 Leader absorbs HP from allies. A song of eccentricity. Too much use may make your allies your foes... |
| 24 | Toadstool Song | All - VP Use 20 Cures all allies of poison. |
| 25 | Mint Song | All - VP Use 18 Cures all allies of confusion. |
| 26 | Crush Song | All - VP Use 24 Cures petrification for all allies. Song of people who worship karate. Hiyah! |
| 27 | Goblin Song | All - VP Use 1 By singing this ancient goblin song... |
| 29 | Earthquake | All - VP Use 4 The leader and all allies fall to the ground to shake the earth. Very harmful to foes on the ground. |
| 30 | Stop | All - VP Use 18 Binds all in the area. However, it does not work on those with resistance. |

In numbers (table "0TPA" of the disc, effects as above): 13 ATK + 40 points for 20 seconds (26). 15 walking + 50 % for 30 (57). 16 DEF + 50 points for 20 (31). 18 ATK + 70 % of his own for 15 (27), defence 0 (89). 20 cures all (19) and 30 seconds without ailments (61). 21, 22 HP + 20 %, + 50 % (23). 23 effect 90. 24 to 26 effects 15, 11, 14. 27 HP + 100 %, but only for persons ca to e7 (hexadecimal, the goblins). 30 bind (7, strength 3) for all in the fight, the own side and the leader too, but not for who holds somebody at the moment. Without a name, but in the table: 14 ATK + 20 % and 17 DEF + 20 % for 20 seconds, 28 gauge + 30. These three (and 19) would do nothing: the code makes the helper that carries the effect only for 13, 15, 16, 18 and 20 to 27, and has cases of its own for 29 and 30.

## Links

`Fighter_SetLink` (20395520). Needs a leader who stands or walks, has no ailment and at least 10 in the gauge, and three or more members with him, not counting those with an ailment, defeated or fleeing. Which member of the party gets which place in a link: see the table 3726b0 in [globals.txt](globals.txt). Empty places close up. On other sides the first four of the list take the places in order.

| | link | what the game says |
|---|---|---|
| 1 | Wave Link | Allies follow the leader's movements and attack the foe in a wave-like formation. Increases speed of party. |
| 2 | Box Link | The party forms a diamond shape and beats on a single foe. Attack when ! appears above the party members' heads. |
| 3 | Line Link | The party forms a line and forces a wave of power onto the foe. Must be in a straight line. Cost 6 VP. |
| 4 | Guard Link | Allies box in and protect the leader from attacks. Defense increases for all and a barrier appears when parrying. |
| 5 | Circle Link | When allies stop movement, all get together to form a circle in which HP is restored. A defensive link. |
| 6 | Wide Link | The party forms a line and each ally forces a wave of power onto the foe. Cost 1 VP. |
| 7 | Arrow Link | Allies form a "V" to charge the foe. The party can only move straight and cannot make sudden stops. VP decreases as the party crashes into a target. |
| 8 | Kamikaze Link | With a signal, the allies increase in strength and throw themselves at the foe. An explosion follows, causing damage to allies as well. |
| 9 | Square Link | The party forms a diamond shape and does a spinning tornado attack. Cost 10 VP. |
| 10 | Attack Link | Allies line up behind the leader, and as the leader attacks a foe, the allies begin a concentrated attack. A strictly offensive link. |

What a link does (`Link_Update`, 203c5490, and a class for each):

- **Everybody in it has the abilities of all members**, each at the highest level one of them has, as long as it runs.
- Every hit that does damage to a member costs 2 of the leader's gauge, a guarded one 1 (none in the Guard Link). "Iron Link" lowers that in percent.
- Only the last hit of a round counts for each member, and a guarded hit without damage is free. "Iron Link" is that of the member who was hit. Parts of a point are kept until they make a whole one.
- It ends, also while they still gather, when any member gets an ailment, leaves the fight, or the gauge is exactly 0. The Guard Link also ends when a member is thrown out of its guard.
- When it breaks in this way every member, the leader too, is thrown backwards from its own look with speed 20, 45 degrees up. When the player ends it himself nobody is thrown. Everybody gets the old brain back.
- The start, exactly: wait until nobody leaps any more; then the sign of the link, 75/60 s, which is not begun while a menu, a halt or a volty blast holds the fight; when it is over all are taken in and get the abilities. Costs count from the next round on. Hits taken before that cost nothing. The kept part of a point starts at 0 with each link and is the link's own, not that of the leader's gauge.

| | link | members get | costs |
|---|---|---|---|
| 1 | Wave | walking + 50 %, small hits make the target flinch | |
| 2 | Box | | |
| 3 | Line | | 6 for the wave |
| 4 | Guard | own DEF + 20 % (without armour), a guard works from every side (its chance to hold does not rise), never knocked down; nobody can aim at the leader | each guarded hit *gives* 4 |
| 5 | Circle | 1 to 10 HP every half second (30/60) while all stand still at their places | |
| 6 | Wide | | 0.5 for each wave |
| 7 | Arrow | ATK + 30 % | 1 every 5/60 second while it slides along a wall |
| 8 | Kamikaze | ATK + 50 %, not the leader | |
| 9 | Square | | 10 |
| 10 | Attack | cannot guard | |

The costs of links 3, 6 and 9 go down with "Save Volty" (effect 112).

**Beginning.** All orders of the members are dropped. Then each member leaps to its place: 0.04/60 s for each unit of the way, on a curve over a point that lies 0.7 of the way (counted as 100 to 1000) above the middle. It turns by 60 degrees each picture, hits pass through it, and it comes down its own radius before a wall. A member who is thrown down ends the leap.

**Places**, in units as seen from the leader: x to the right, z ahead. "Side by side" and "behind" mean both radii plus 20 between the middles. They turn with him; while the player holds cross they no longer turn, but still move along with him: place = his place + the distance (x, z of the room) at the moment cross was pressed, and the look of that moment is kept too.

* Wave, Wide: in a row behind each other. Wave only until the line to the one before it has been shown (+80 of the member); after that it stays where it is as long as it is behind the one before it (135 degrees or more off his front) and nearer than both radii + 35, else it goes straight behind him at that distance, or, when it is not behind him, to the nearest point of a line 45 degrees off his back.
* Box: 1 at -353.55, 353.55; 2 at 353.55, 353.55; 3 at 0, 707.1.
* Line: 1 to the left of the leader, 2 to the right, 3 to the right of 2.
* Guard: 200 away at -60, 60 and 180 degrees, looking outwards.
* Circle: 1 at -141.42, 141.42; 2 at 141.42, 141.42; 3 at 0, 282.84.
* Arrow: 3 behind the leader; 1 (to the right) and 2 (to the left) beside and behind it, at 135 degrees to each side. The distances always take the radius of member 1: 3 stands at leader + member 1 + 20, the others at own radius + member 1 + 20 from there.
* Kamikaze: 250 ahead; 3 in the middle, 1 left and 2 right of it; without 3 the two share the middle.
* Square: 1 at -141.42, -141.42; 2 at 141.42, -141.42; 3 at 0, -282.84.
* Attack: 1 at -200, -200; 2 at 200, -200; 3 at 0, -200.

Look, added to the leader's: Box and Circle 90, -90, 180 degrees for places 1, 2, 3; Square -90, 90, 180; Guard as its place; Wave towards the member before it; Wide 90, -90, 90 degrees added to the direction of the row (that of the leader, or the one kept when his attack began); Line, Arrow, Kamikaze and Attack as the leader.

**Walking to the place.** Speed factor = distance * 0.1 / way of the walk in 1/60 s at the present speed, 0.5 to 3; it rises by at most 0.03 and falls by at most 0.08 per 1/60 s. A member has arrived within 1.5 steps and starts again when it is more than 3 units away (a fixed distance, not steps). If a wall or an enemy (both radii + 10) is in the way, it follows the leader instead: it starts at 500 units (Box 800) and stops at 0.8 of that. From factor 1.3 on it shows the sign of speed and dust.

**What the members do.** They have no battle script while the link runs; they answer what the leader does. He guards: they guard. He dodges: they dodge once. He attacks: each does the attack of its link, or a random one of its own moves; a mage may let go a big spell of level 1. In the Wave Link the attack (only this; guard and dodge still follow the leader) answers the one before it, not the leader, so it runs down the row. In the Circle Link nobody attacks, in the Arrow Link the members only run along, in the Box Link they attack only while the target is inside the box. In the Line and the Wide Link a member that is still walking and more than 50 units from its place does not attack.

**Hits with a helper.** These links hit with a helper (`Fighter_CreateHelper`; a fighter with a figure of its own that is seen: wave, arrow, whirl) and an attack of the set of its owner:

* Arrow: attack 1, person 108a (hex), script 1.
* Line, the wave: attack 2, person 108d, script 1, as wide as the row + 300.
* Wide: attack 3, person 108d, script 2, 250 wide, 85 above the floor.
* Square, the whirl: attack 4, person 108e, script 1.
* Kamikaze: attack 5; the jump person 1028, script 4; the explosion person fd2, blow 1.

**Course of single links.**

* Arrow: the leader runs at speed 1.5 straight at the target, until 120/60 s after the first hit or wall; if he is thrown it ends at once. * Line: one try for the wave in each attack of the leader, at the moment his blow begins (it need not hit). It comes only if every member has been seen attacking or preparing a spell during this attack; else nothing comes and nothing is paid.
* Square: begins when the leader attacks while he stands and all are ready (standing, or within 100 units of their places; if not, he makes his ordinary attack), costs 10 at once, turns for 120/60 s by 9 degrees per 1/60 s, ends early when one is thrown; then 60/60 s rest.
* Wide: each one makes three attacks, straight ahead and 120 degrees to each side, and each attack sends a wave (up to 12 waves, 0.5 each); attacks and spells run at double speed.
* Kamikaze: the jump has speed 30, 20 degrees upwards; the explosion comes at the hit or the landing. The member who jumped pays 40 percent of the damage of the explosion, rounded up; the hit of the jump itself costs nothing. If one explosion hits several in one round, only the last hit counts.
* Attack: the members stand round the target, both radii + 20 away, and walk there at speed 3.
* Wave: after its attack, or 30/60 s after it met somebody, a member leaps back behind the one before it, but only once that one attacks no longer. The leader leaps too, behind the last one, 400 to 550 units.

