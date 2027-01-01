# People, skills, spells: names for the data

Types: `include/battle_data.h`. Functions and tables: `docs/labels.csv` (separate from the machine-made catalog). Source of the
checks: *Radiata Stories Mage Guide* 1.0 by Serenitys_Cat (GameFAQs, 2015), compared with saved states of our engine. No source
was renamed: symbols keep their address, as the README asks.

## What was compared

| Label | Check | Result |
|---|---|---|
| `Person` HP, ATK, DEF, EVA, LUK, level | starting values of 36 mages | 33 agree in all six |
| `Person.skill`, `skillLevel` | 36 mages, 27 skill and level pairs | all agree |
| `AttackDisc.element` | 38 spells | all agree |
| `EffectEntry.id`, `strength` | 38 spells | all agree (Paralyze 1, Freeze 3, Blaze 4, Bind 7, Curse 9) |
| `HitDisc.upAngle` = 90 | spells that launch | all agree |
| `HitDisc.flags` & 10 = ignores guard | 38 spells | all but Jill's Earth Glaive |
| `HitDisc.knockback` | 38 spells | all but Cecil and Keane (0.5 on the disc, 1.5 in the guide) |
| `HitDisc.power` | 38 spells | 30 agree entry by entry; the other 8 below |

`Hit_ReadDisc` was compiled with the labelled types and is still byte-exact.

## Where the game says something else than the guide

* Cecil has 906 HP at level **40**, not 30. Mikey starts at 10 and Pitt at 16; they had probably gained levels before the author met them.
* Entries the guide does not list: Franklin 1.9, Ursula 1.8 and 1.9, Cecil 0.9 and 0.8. Dimitri, Ernest and Cornelia have three
  equal entries. Faraus has one entry, used by all his levels. Derek's are 1.7, 1.7, 1.9.
* The guide gives Felix 328 ATK in his own section and 313 in the ranking, and Christoph 3/10 and 2/10.

## Other data

* Experience: three curves of 100 totals each (at level 10: 4995, 5550, 6105), then rows of an effect number and its value at
  skill levels 1 to 5 (the row begins with the number of the effect, not of the ability: effect 24 Absorb HP 2, 4, 6, 8, 10; 73 Nine Lives 10 .. 30; 111 Sharp Edge 5 .. 25). In `run/evbb9/party.rss` at 006f7b10 and 006f7fb4; heap,
  so the address changes. Which person uses which curve is not known.
* Spell names and descriptions: disc block 0197, file 0009, one SLZ block for each person.

## Not known yet

* What sets `HitDisc.index`. It looks like the spell level (Felix, Aidan, Franklin), but may be parts of one attack (Cecil).
* The bit for knockdown: no reading of `flags` and `m3` fits all 38 spells.
* Level_GiveExperience 002add90; growth = file 206, sector 447, 350 people x 99 levels x 5 bytes Ailments 2, 5, 6 and 8 have no name.
* The thought process (Brave, Timid ...) is not a field of `Person`; it is probably in the battle scripts.
