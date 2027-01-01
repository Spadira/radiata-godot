# Spell progression for all 36 mages

**A design of ours, not the rules of the original game.** The recompilation has it as an extra. `mage_spells.csv` has the same list for a program to read.

## Rules

* Everybody starts with one spell and learns the rest at fixed levels; whoever joins later already knows what lies below their level.
* On joining, each mage knows a spell that is theirs in the original game.
* Every spell exists in the game. Lv.2 and Lv.3 use the game's own stronger entries where there are any.
* The element next to the name is the main one of the list. Nobody learns its opposite (Earth and Wind, Fire and Water), except
  Alan and Row, who have both in the original.
* Mages whose spells knock foes down get one that does not, or a drain or shield, where it suits them, so that they work in Links.
* The strongest spells stay rare: Felix alone gets the full Cold Arrow, Leona alone the runes, Gil alone the Light Javelin.

**Power** is multiplied by ATK. `*` = a new value or a new user of a heal amount, not on the disc. The last column is power x ATK at
the level of learning, for one hit, before the foe's DEF. ATK is the game's own at the starting level and the guide's above it;
`-` = a healing spell, or learned before the mage can join. Spells with several hits do more, and a
later spell with a smaller number is there for its effect.

## Human mages

### Aidan (Earth, joins at 5)

Starts as the weakest caster and grows into his father's Megaton Quake.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Stone Javelin Lv.1 | Earth | 1.6 | 1 hit, knocks down | - |
| 15 | Stone Javelin Lv.2 | Earth | 1.8 | 1 hit, knocks down | 124 |
| 30 | Earth Glaive Lv.1 | Earth | 1.6 | launches | 171 |
| 46 | Earth Glaive Lv.2 | Earth | 1.6 | launches | 236 |
| 65 | Megaton Quake Lv.1 | Earth | 1.0 | huge area, launches | 196 |

### Ardoph (None, joins at 15)

Tough curse caster.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Demon Spirit Lv.1 | None | 1.8 | 1 hit, knocks down, Curse 1.3 | - |
| 24 | Dark Meteor Lv.1 | None | 1.6 | almost never misses, knocks down | 160 |
| 40 | Demon Spirit Lv.2 | None | 2.0* | 1 hit, knocks down, Curse 1.3 | 296 |
| 56 | Energy Drain Lv.1 | None | 1.0 | homing, ignores guard, heals the caster | 196 |
| 72 | Demon Spirit Lv.3 | None | 2.2* | 1 hit, knocks down, Curse 1.3 | 537 |

### Cecil (Earth, joins at 40)

Controls the whole field; the second Quake fixes his weak late game.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Stone Javelin Lv.1 | Earth | 1.7 | 1 hit, knocks down | - |
| 20 | Earth Glaive Lv.1 | Earth | 1.6 | launches | - |
| 38 | Megaton Quake Lv.1 | Earth | 1.0 | huge area, launches | - |
| 55 | Earth Glaive Lv.3 | Earth | 1.6 | launches | 350 |
| 70 | Megaton Quake Lv.2 | Earth | 1.4* | huge area, launches | 359 |

### Christoph (Wind, joins at 21)

Area control and protection, then one clean single-target spell.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Thunderstorm Lv.1 | Wind | 1.4 | area, knocks away | - |
| 18 | Thunderstorm Lv.2 | Wind | 1.5 | area, knocks away | - |
| 30 | Barrier Tornado Lv.1 | Wind | 1.4 | shield around self, knocks away | 174 |
| 46 | Thunderstorm Lv.3 | Wind | 1.6 | area, knocks away | 261 |
| 62 | Lightning Bolt Lv.1 | Wind | 1.6 | no knockdown, Bind | 324 |

### Claudia (None, joins at 23)

Drains to stay alive, curses what she cannot kill.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Energy Drain Lv.1 | None | 1.0 | homing, ignores guard, heals the caster | - |
| 22 | Demon Spirit Lv.1 | None | 1.8 | 1 hit, knocks down, Curse 1.3 | - |
| 38 | Energy Drain Lv.2 | None | 1.3* | homing, ignores guard, heals the caster | 213 |
| 54 | Energy Drain Lv.3 | None | 1.6* | homing, ignores guard, heals the caster | 339 |
| 72 | Dark Meteor Lv.1 | None | 1.7 | almost never misses, knocks down | 454 |

### Cornelia / Rachel (Wind, joins at 10)

Moving shield; learns to reach distant foes.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Barrier Tornado Lv.1 | Wind | 1.4 | shield around self, knocks away | - |
| 18 | Barrier Tornado Lv.2 | Wind | 1.6* | shield around self, knocks away | 146 |
| 32 | Wind Cutter Lv.1 | Wind | 0.8 | 3 blades, no knockdown | 105 |
| 48 | Barrier Tornado Lv.3 | Wind | 1.8* | shield around self, knocks away | 317 |
| 66 | Thunderstorm Lv.3 | Wind | 1.6 | area, knocks away | 364 |

### Curtis (Fire, joins at 49)

Biggest explosions; full Fireball gives him a boss spell without knockdown.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.7 | no knockdown, Blaze | - |
| 20 | Explosion Lv.1 | Fire | 1.9 | large area, knocks down, Blaze | - |
| 42 | Explosion Lv.2 | Fire | 2.1* | large area, knocks down, Blaze | - |
| 60 | Explosion Lv.3 | Fire | 2.3* | large area, knocks down, Blaze | 578 |
| 75 | Fireball Lv.3 | Fire | 1.9 | no knockdown, Blaze | 576 |

### Derek (Fire, joins at 32)

Fireball specialist.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.7 | no knockdown, Blaze | - |
| 22 | Fireball Lv.2 | Fire | 1.7 | no knockdown, Blaze | - |
| 38 | Snake Fire Lv.2 | Fire | 1.7 | close cone, knocks down, Blaze | 296 |
| 50 | Fireball Lv.3 | Fire | 1.9 | no knockdown, Blaze | 391 |
| 68 | Explosion Lv.1 | Fire | 1.9 | large area, knocks down, Blaze | 482 |

### Dimitri (None, joins at 14)

Meteors that spread ailments through Bad Carrier.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Dark Meteor Lv.1 | None | 1.7 | almost never misses, knocks down | - |
| 24 | Demon Spirit Lv.1 | None | 1.8 | 1 hit, knocks down, Curse 1.3 | 195 |
| 38 | Dark Meteor Lv.2 | None | 1.9* | almost never misses, knocks down | 280 |
| 54 | Dark Meteor Lv.3 | None | 2.1* | almost never misses, knocks down | 404 |
| 70 | Energy Drain Lv.1 | None | 1.0 | homing, ignores guard, heals the caster | 237 |

### Ernest (None, joins at 14)

Meteors first; the drain helps his poor defences.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Dark Meteor Lv.1 | None | 1.6 | almost never misses, knocks down | - |
| 20 | Dark Meteor Lv.2 | None | 1.8* | almost never misses, knocks down | 162 |
| 34 | Energy Drain Lv.1 | None | 1.0 | homing, ignores guard, heals the caster | 124 |
| 50 | Dark Meteor Lv.3 | None | 2.0* | almost never misses, knocks down | 326 |
| 66 | Demon Spirit Lv.1 | None | 1.8 | 1 hit, knocks down, Curse 1.3 | 364 |

### Faraus (Water, joins at 9)

The doctor: ice in front, and at last a healing spell.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Frozen Sword Lv.1 | Water | 1.7 | no knockdown, Freeze | - |
| 15 | Frozen Sword Lv.2 | Water | 1.7 | no knockdown, Freeze | 120 |
| 28 | Healing Lv.1 | Curative | 20% | one ally | - |
| 42 | Frozen Sword Lv.3 | Water | 1.7 | no knockdown, Freeze | 219 |
| 62 | Cold Arrow Lv.1 | Water | 1.7 | homing, no knockdown, Freeze | 292 |

### Felix (Water, joins at 27)

Still the best, but Cold Arrow now has to be earned.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Frozen Sword Lv.1 | Water | 1.7 | no knockdown, Freeze | - |
| 18 | Cold Arrow Lv.1 | Water | 1.7 | homing, no knockdown, Freeze | - |
| 30 | Frozen Sword Lv.2 | Water | 1.7 | no knockdown, Freeze | 235 |
| 44 | Cold Arrow Lv.2 | Water | 1.9 | homing, no knockdown, Freeze | 335 |
| 64 | Cold Arrow Lv.3 | Water | 1.9 | homing, no knockdown, Freeze | 440 |

### Franklin (Fire, joins at 13)

Close-range fire, with a ranged spell so he need not stand in front.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Snake Fire Lv.1 | Fire | 1.7 | close cone, knocks down, Blaze | - |
| 18 | Snake Fire Lv.2 | Fire | 1.7 | close cone, knocks down, Blaze | 154 |
| 34 | Fireball Lv.1 | Fire | 1.7 | no knockdown, Blaze | 228 |
| 48 | Snake Fire Lv.3 | Fire | 1.9 | close cone, knocks down, Blaze | 328 |
| 66 | Explosion Lv.1 | Fire | 1.9 | large area, knocks down, Blaze | 422 |

### Genius (Wind, joins at 17)

Fast casts in two elements; joins with all three of his own spells.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Wind Cutter Lv.1 | Wind | 0.8 | 3 blades, no knockdown | - |
| 10 | Healing Lv.1 | Curative | 30% | self | - |
| 17 | Ice Missile Lv.1 | Water | 1.4 | 1 hit, no knockdown | 126 |
| 36 | Frozen Sword Lv.3 | Water | 1.7 | no knockdown, Freeze | 254 |
| 52 | Wind Cutter Lv.2 | Wind | 1.2* | 3 blades, no knockdown | 239 |
| 70 | Cold Arrow Lv.1 | Water | 1.7 | homing, no knockdown, Freeze | 436 |

### Jill (Earth, joins at 25)

Bombs and spikes; the bombs grow into Explosion.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Bomb Blast Lv.1 | Fire | 1.0 | 1 hit, knocks down, Blaze 1.5 | - |
| 15 | Earth Glaive Lv.1 | Earth | 1.6 | launches | - |
| 32 | Earth Glaive Lv.2 | Earth | 1.6 | launches | 222 |
| 48 | Earth Glaive Lv.3 | Earth | 1.6 | launches | 282 |
| 65 | Explosion Lv.1 | Fire | 1.9 | large area, knocks down, Blaze | 412 |

### Johan (Wind, joins at 6)

Many small hits to spread Bad Carrier.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Thunderstorm Lv.1 | Wind | 1.4 | area, knocks away | - |
| 14 | Wind Cutter Lv.1 | Wind | 0.8 | 3 blades, no knockdown | 58 |
| 30 | Thunderstorm Lv.2 | Wind | 1.5 | area, knocks away | 174 |
| 46 | Thunderstorm Lv.3 | Wind | 1.6 | area, knocks away | 257 |
| 64 | Lightning Bolt Lv.1 | Wind | 1.6 | no knockdown | 338 |

### Leona (None, joins at 3)

Runes only she can read; nobody else learns them.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Na Rhubi Lv.1 | None | 0.8 | ignores DEF and guard | - |
| 12 | Khar-fu Lv.1 | None | 1.3 | ignores DEF and guard | 106 |
| 34 | Na Rhubi Lv.2 | None | 1.1* | ignores DEF and guard | 178 |
| 52 | Khar-fu Lv.2 | None | 1.5* | ignores DEF and guard | 341 |
| 72 | Khar-fu Lv.3 | None | 1.7* | ignores DEF and guard | 510 |

### Marietta (Earth, joins at 12)

Harder-hitting Javelin than Aidan, plus water for her Water Defense side.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Stone Javelin Lv.1 | Earth | 1.7 | 1 hit, knocks down | - |
| 12 | Stone Javelin Lv.2 | Earth | 1.8 | 1 hit, knocks down | 135 |
| 28 | Water Blast Lv.1 | Water | 1.6 | close line, knocks down | 195 |
| 45 | Earth Glaive Lv.2 | Earth | 1.6 | launches | 274 |
| 64 | Water Blast Lv.3 | Water | 1.9 | close line, knocks down | 432 |

### Morgan (None, joins at 37)

Black magic for the team's Volty.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Energy Drain Lv.1 | None | 1.0 | homing, ignores guard, heals the caster | - |
| 18 | Dark Meteor Lv.1 | None | 1.6 | almost never misses, knocks down | - |
| 36 | Demon Spirit Lv.1 | None | 1.8 | 1 hit, knocks down, Curse 1.3 | - |
| 52 | Energy Drain Lv.2 | None | 1.3* | homing, ignores guard, heals the caster | 275 |
| 70 | Energy Drain Lv.3 | None | 1.6* | homing, ignores guard, heals the caster | 419 |

### Ursula (Water, joins at 34)

Water Blast grows; earth magic from her golem work.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Water Blast Lv.1 | Water | 1.6 | close line, knocks down | - |
| 20 | Water Blast Lv.2 | Water | 1.8 | close line, knocks down | - |
| 36 | Earth Glaive Lv.1 | Earth | 1.6 | launches | 257 |
| 50 | Water Blast Lv.3 | Water | 1.9 | close line, knocks down | 378 |
| 68 | Earth Glaive Lv.3 | Earth | 1.6 | launches | 398 |

## Elf mages

### Alan (Wind, joins at 12)

Slow start, heavy guard-breaker at the end, like his ATK.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Leaf Barrier Lv.1 | Wind | 0.9 | shield around self, knocks away | - |
| 6 | Light Bow Lv.1 | None | 1.4 | 1 hit, no knockdown | - |
| 12 | Earth Needles Lv.1 | Earth | 1.3 | breaks guard, launches | 94 |
| 40 | Earth Needles Lv.2 | Earth | 1.6* | breaks guard, launches | 241 |
| 58 | Light Bow Lv.2 | None | 1.7* | 1 hit, no knockdown | 342 |
| 76 | Earth Needles Lv.3 | Earth | 1.9* | breaks guard, launches | 483 |

### Coco (Fire, joins at 26)

Plain fire and lightning, sharpened late.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.3 | no knockdown, Blaze | - |
| 14 | Lightning Bolt Lv.1 | Wind | 1.6 | no knockdown | - |
| 34 | Fireball Lv.2 | Fire | 1.5* | no knockdown, Blaze | 212 |
| 50 | Lightning Bolt Lv.2 | Wind | 1.8* | no knockdown | 328 |
| 68 | Wave of Thunder Lv.1 | Wind | 1.5 | longest reach of the elf spells, Bind | 343 |

### Fan (Wind, joins at 30)

Support: paralyse, heal, cure.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Leaf Barrier Lv.1 | Wind | 0.9 | shield around self, knocks away | - |
| 12 | Light Bow Lv.1 | None | 1.4 | 1 hit, no knockdown, Paralyze 1.5 | - |
| 26 | Forest Blessing Lv.1 | Curative | 20% | one ally, cures all ailments | - |
| 44 | Light Bow Lv.2 | None | 1.6* | 1 hit, no knockdown, Paralyze 1.5 | 303 |
| 60 | Leaf Barrier Lv.2 | Wind | 1.2* | shield around self, knocks away | 281 |
| 74 | Forest Blessing Lv.2 | Curative | 30%* | one ally, cures all ailments | - |

### Few (Water, joins at 20)

Ice blade fighter; ends with the elder's blizzard.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Projection Bash Lv.1 | Wind | 1.0 | no knockdown | - |
| 14 | Sword of Ice Lv.1 | Water | 1.4 | close slash, Freeze | - |
| 34 | Projection Bash Lv.2 | Wind | 1.2* | no knockdown | 172 |
| 50 | Sword of Ice Lv.2 | Water | 1.7* | close slash, Freeze | 328 |
| 68 | Freezer Lv.1 | Water | 0.6* | area around self, Freeze 1.5 | 149 |

### Gil (Water, joins at 34)

Assassin; as Zane's right hand he learns the elder's Light Javelin.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Projection Bash Lv.1 | Wind | 1.0 | no knockdown | - |
| 18 | Sword of Ice Lv.1 | Water | 0.8 | close slash, up to 3 hits, Freeze | - |
| 48 | Sword of Ice Lv.2 | Water | 1.0* | close slash, up to 3 hits, Freeze | 244 |
| 62 | Projection Bash Lv.2 | Wind | 1.2* | no knockdown | 340 |
| 76 | Light Javelin Lv.1 | None | 2.0 | 1 hit, knocks down | 645 |

### Hyann (Fire, joins at 16)

Hits hard, then sets everything near him alight.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.3 | no knockdown, Blaze | - |
| 14 | Lightning Bolt Lv.1 | Wind | 1.6 | no knockdown | - |
| 34 | Fireball Lv.2 | Fire | 1.5* | no knockdown, Blaze | 210 |
| 52 | Lightning Bolt Lv.2 | Wind | 1.8* | no knockdown | 353 |
| 70 | Inferno Lv.1 | Fire | 1.2* | close range, Blaze | 303 |

### Keane (Wind, joins at 18)

Fastest healer; heals more, then also cures.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Forest Drop Lv.1 | Curative | 20% | one ally, fastest cast in the game | - |
| 10 | Light Bow Lv.1 | None | 1.4 | 1 hit, no knockdown | - |
| 18 | Leaf Barrier Lv.1 | Wind | 0.9 | shield around self, knocks away | 81 |
| 38 | Forest Drop Lv.2 | Curative | 25%* | one ally, fastest cast in the game | - |
| 54 | Light Bow Lv.2 | None | 1.6* | 1 hit, no knockdown | 301 |
| 72 | Forest Blessing Lv.1 | Curative | 20% | one ally, cures all ailments | - |

### Lufa (Fire, joins at 23)

Sturdy healer; a cook ends with an Inferno.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.3 | no knockdown, Blaze | - |
| 12 | Healing Lv.1 | Curative | 20% | one ally | - |
| 32 | Fireball Lv.2 | Fire | 1.5* | no knockdown, Blaze | 202 |
| 48 | Healing Lv.2 | Curative | 30%* | one ally | - |
| 66 | Inferno Lv.1 | Fire | 1.0* | close range, Blaze | 235 |

### Marsha (Fire, joins at 9)

Binding lightning.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.3 | no knockdown, Blaze | - |
| 9 | Lightning Bolt Lv.1 | Wind | 1.6 | no knockdown, Bind | 112 |
| 30 | Fireball Lv.2 | Fire | 1.5* | no knockdown, Blaze | 208 |
| 48 | Lightning Bolt Lv.2 | Wind | 1.8* | no knockdown, Bind | 355 |
| 66 | Wave of Thunder Lv.1 | Wind | 1.5 | longest reach of the elf spells, Bind | 386 |

### Mikey (Fire, joins at 10)

Learns old elf magic from his books.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.3 | no knockdown, Blaze | - |
| 10 | Lightning Bolt Lv.1 | Wind | 1.6 | no knockdown | 106 |
| 30 | Lightning Bolt Lv.2 | Wind | 1.8* | no knockdown | 226 |
| 48 | Fireball Lv.2 | Fire | 1.5* | no knockdown, Blaze | 273 |
| 66 | Magma Gash Lv.1 | Fire | 1.4* | breaks guard, launches, Blaze | 331 |

### Pitt (Wind, joins at 16)

Second healer who keeps foes away.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Leaf Barrier Lv.1 | Wind | 0.9 | shield around self, knocks away | - |
| 8 | Light Bow Lv.1 | None | 1.4 | 1 hit, no knockdown | - |
| 16 | Forest Drop Lv.1 | Curative | 20% | one ally | - |
| 36 | Leaf Barrier Lv.2 | Wind | 1.2* | shield around self, knocks away | 175 |
| 52 | Light Bow Lv.2 | None | 1.6* | 1 hit, no knockdown | 312 |
| 70 | Forest Drop Lv.2 | Curative | 30%* | one ally | - |

### Rika (Fire, joins at 19)

The most healing of the three Fireball healers.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.3 | no knockdown, Blaze | - |
| 12 | Healing Lv.1 | Curative | 20% | one ally | - |
| 32 | Healing Lv.2 | Curative | 25%* | one ally | - |
| 50 | Fireball Lv.2 | Fire | 1.5* | no knockdown, Blaze | 286 |
| 68 | High Healing Lv.1 | Curative | 20% | one ally; cures the whole party | - |

### Romaria (Fire, joins at 15)

Triple Fireball and the best party cure.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.3 | no knockdown, Blaze | - |
| 15 | High Healing Lv.1 | Curative | 20% | one ally; cures the whole party | - |
| 36 | Fireball Lv.2 | Fire | 1.5* | no knockdown, Blaze | 237 |
| 54 | High Healing Lv.2 | Curative | 30%* | one ally; cures the whole party | - |
| 72 | Inferno Lv.1 | Fire | 1.2* | close range, Blaze | 329 |

### Row (Wind, joins at 29)

Guard-breaker with more reach than before.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Light Bow Lv.1 | None | 1.4 | 1 hit, no knockdown | - |
| 12 | Leaf Barrier Lv.1 | Wind | 0.9 | shield around self, knocks away | - |
| 26 | Earth Needles Lv.1 | Earth | 1.3 | breaks guard, launches | - |
| 44 | Light Bow Lv.2 | None | 1.6* | 1 hit, no knockdown | 273 |
| 58 | Projection Bash Lv.1 | Wind | 1.0 | no knockdown | 209 |
| 74 | Earth Needles Lv.2 | Earth | 1.7* | breaks guard, launches | 431 |

### Shin (Wind, joins at 14)

Evasive helper; wind blades give him damage.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Leaf Barrier Lv.1 | Wind | 0.9 | shield around self, knocks away | - |
| 8 | Light Bow Lv.1 | None | 1.4 | 1 hit, no knockdown | - |
| 14 | Forest Drop Lv.1 | Curative | 20% | one ally | - |
| 34 | Projection Bash Lv.1 | Wind | 1.0 | no knockdown | 136 |
| 50 | Light Bow Lv.2 | None | 1.7* | 1 hit, no knockdown | 311 |
| 68 | Leaf Barrier Lv.2 | Wind | 1.2* | shield around self, knocks away | 284 |

### Zida (Fire, joins at 13)

Fast Fireball that fires faster and wider with age.

| Level | Spell | Element | Power | What it does | ATK x power |
|---|---|---|---|---|---|
| 1 | Fireball Lv.1 | Fire | 1.3 | no knockdown, Blaze | - |
| 13 | Healing Lv.1 | Curative | 20% | one ally | - |
| 30 | Fireball Lv.2 | Fire | 1.5* | no knockdown, Blaze | 194 |
| 46 | Healing Lv.2 | Curative | 25%* | one ally | - |
| 64 | Fireball Lv.3 | Fire | 1.7* | no knockdown, Blaze | 397 |
