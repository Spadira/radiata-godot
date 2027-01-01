# After a fight: dagols, experience, things, levels

`Reward_FighterDefeated` (203830b0) collects while the fight goes on, `Fight_CountUp` (20381680) hands out when it is over, and only when it was **won**: else money, experience and things are all set to 0. The object is at +24 of the battle.
Read from the code; the tables were checked in the memory of a running game.

The order in `Fight_CountUp`: practice, the one lucky thing of a person, all things into the **leader's** bag, marked things out of the pockets of the beaten, dagols, experience, link counters and learned abilities, friendship, links. Then it waits until the new levels are worked in, and last come the points of the own abilities.
Experience, abilities and friendship are only for people of the party who took part in the fight. Guests get nothing, and friends who are not in the party gain nothing: they keep the level of their record until they come along. Only the first four places of the party count here: whoever stands in the fifth, which the story uses, is treated like a guest.
Percentages: sum * ((100 + percent) / 100), the bracket first and as a single float cut as the PS2 does, then cut to a whole number: 100 with 15 percent can give 114, then held to the highest value. The percents of effects 64, 65 and 117 are sums over the wearers in the list of the fight, collected in +244, +248 and +24c of the object. A companion who was defeated still counts; brought back by Celestial Nectar he counts twice (once more for each return). The start does not ask for the side, but only the party's percents are left at the counting: whoever is not in one of the five places of the party loses all effects, and with them the percents, at the moment of his defeat (`Defeated_Begin`), and whoever still stands at the end in `Fight_Over`.

| what | how |
|---|---|
| Dagols | sum of all defeated (`Fighter_Dagols`), + 100 % per 100 of effect 64; at most 99,999,999 |
| Experience | sum of all defeated (`Fighter_Experience`), + effect 117 in percent, at most 9,999,999. **Every member of the party who is still standing gets the whole sum**, it is not divided; so does the player's own fighter, even when he is down. Defeated companions get nothing |
| Things of enemies | each enemy has one chance in percent (+68), rolled for every thing it may leave; twice the chance with effect 65, whatever its value. Things that raise a value and records come in 1 to n pieces; all others as one piece, and none of these once the creature has been robbed. Only fighters of the fight's own list leave things, not helpers. For the five places of a creature see "Drops" in [creatures.md](creatures.md). A fight gives at most 30 entries, more are lost; things that stack share one entry (up to 255), each weapon, armour or ornament takes one of its own. If the bag has no room, the result page lets the player give up a thing of his own for a won weapon, armour or ornament (won things that stack cannot be chosen and are lost), as long as it is not worn and may be thrown away; what is left over is lost. Of a thing he has 99 of, further pieces are lost without a question |
| Things of people, by luck | one thing in the whole fight, and none if he was robbed: picked at random from his marked things when the fighter is made. Only the last one defeated counts, a creature defeated after him takes the chance away. *p* + *f* * (0..99) >= 2 * *e* + (0..249); *p* = average LUK / 8 of all people on side 0 in the order of the fight, guests and defeated ones too, cut twice (average, then / 8), *e* = LUK / 8 of the enemy, *f* = 1 + effect 65 / 100 |
| Things of people, for certain | all his marked things that raise a value and all his marked records, in full number. "Raises a value" is 1 in bits 3-5 of +15 of the item table, but not books (kind 6): those count as ordinary things. After the fight every marked thing of these kinds is taken out of his pockets, but only when an entry of the list bears his number: an entry that grows keeps the number of the first who left that thing, and the second keeps his. A thing is marked by its last byte, bits 1-2 ([shops.md](shops.md)) |
| Friendship | + 1 for every companion still standing without an ailment, not for the player's own fighter. Each defeat costs a companion 25, at once and also when the fight is lost later. Celestial Nectar gives 10 |
| Practice | one point for each opponent the player's own fighter defeats, for the kind of weapon in his hand at that moment, plus effects 66 to 69; nothing without a weapon, and the sum has no highest value. Kept in variables 16 to 19 (hex). Only blows of the leader himself count, not poison and not his companions. Each limit reached in the table "0DTH" (numbers in [formats/people.md](formats/people.md)) opens one more move for the combo, several at once if the points suffice; the 11th limit makes one a master (flags 20b to 20e). A won lesson fight makes him a master at once |
| Abilities | a companion who was in a **link** and still stands at the end of a won fight gets 1 on his counter (5b, up to 100). From 15 on Jack learns his ability at level 1, if he does not know it yet; it is not put into use by itself. The own ability of the leader (even when he is down) and of every companion still standing gets 1 point for each won fight. At 2 * level + 5 points it rises by one level and the points go back to 0; the running effect is exchanged for that of the new level at once, and the HP stay as they are; at level 5 they only go on counting, to 160. For the leader level and points are kept in the flags too (708 and fa0 on, hex) |
| Links | every 15 won fights Jack learns the next link of his list he does not know (count in flags 62e, 8 bits, back to 0 at 15 even when there is nothing left to learn, and not going on while the lesson is open; list of 10 from 6d6 on, 4 bits each), only while the two flags at 1bb are 0 |

## Levels

`Level_GiveExperience` (2add90). File kind 5, piece 1: three curves of 99 totals each; see also `LevelNotice_Heal` in [functions.txt](functions.txt) for the healing after a level up, and "Growth" in [formats/people.md](formats/people.md) for the layout of the tables. bits 9-10 of +10 of the record say which one a person has. An entry is the experience needed for that level. The level stops at 99, ATK, DEF, EVA and LUK at 999, the most HP at the limit in the record. `Level_GiveExperience` itself leaves the health at hand as it is. After a fight the notice "Level up" does the rest: 1 second after it opens, and again when it closes, everybody who rose a level and still stands gets full HP and loses his ailment; a leader who is down gets full HP in his record, a companion who is down gets nothing. Experience given by a script heals nobody. The growth of all levels passed is added one level after the other, and a level is reached as soon as the experience is equal to its entry. At level 99 experience goes on rising to 9,999,999.

| level | curve 0 | curve 1 | curve 2 |
|---|---|---|---|
| 2 | 63 | 70 | 77 |
| 5 | 810 | 900 | 990 |
| 10 | 4,995 | 5,550 | 6,105 |
| 20 | 32,490 | 36,100 | 39,710 |
| 30 | 100,485 | 111,650 | 122,815 |
| 50 | 429,975 | 477,750 | 525,525 |
| 99 | 3,128,895 | 3,476,550 | 3,824,205 |

After the fight nobody stays at 0 HP: whoever still has 0 HP goes on with 1 HP, and his ailment is gone; a defeated leader who rose a level keeps the full HP he got for it.

File kind 6: for each of 350 people and 99 levels five bytes, what HP, ATK, DEF, EVA and LUK gain on reaching that level. So growth is fixed, there is no chance in it.

The rows up to the level a person starts with are all 0: Ganz starts at level 7 and gains for the first time at level 8.
Example Jack: he starts at level 1 with HP 89, ATK 25, DEF 30, EVA 13, LUK 27 on curve 1. Level 2 gives 9, 3, 2, 3, 3; level 3 gives 8, 2, 1, 2, 4; level 4 gives 12, 2, 3, 3, 2. All levels to 99 together: HP 2,573, ATK 213, DEF 188, EVA 221, LUK 232.

