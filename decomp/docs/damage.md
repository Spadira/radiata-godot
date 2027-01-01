# How a hit is worked out

Read from the matching code of `Fighter_TakeHit` (2039b5f0), `Fight_WorkOutHit` (20387fe0) and what they call.

**Checked in the running game (12-27):** the computed values of 56 different fighters in saved states, all equal; 45 logged hits in six fights,
all inside the range the formula gives (one or two points wide), three of them critical. The tool is `hits.py` in the engine folder.
**Only read, not seen:** missing, guarding, broken guard, fixed damage, damage that ignores defence, elements other than none, ailments, item drops.

All divisions of whole numbers drop the rest. `rand(n)` is 0 to n - 1.

## The values

ATK, DEF, EVA, LUK are the numbers on the page Status (record +14, +18, +1c, +20 as in [creatures.md](creatures.md); in the data of a person the record begins at +c; each with a bonus of 16 bits behind it, 0 to 999).
`Stats_Compute` (203bb4c0) makes from them:

| value | at | formula |
|---|---|---|
| attack | +78 | ATK + weapon, at most 999 |
| defence | +7a | DEF + armour + EVA / 2 + LUK / 5, at most 999; 0 with effect 89 (numbers as in [effects.md](effects.md)) |
| resistance | +7c | EVA / 10 + LUK / 20 |
| extra damage | +7d | EVA / 10 + LUK / 20 |
| luck with ailments | +7e | LUK / 8 |
| resistance to each ailment | +7f + n, n = 1 to 10 | 25, 50 or 100 %, the best piece worn; of a creature its own resistance (+50 of its record) counts with them, the largest wins |
| element of attack, of defence | +8a, +8b | weapon, armour; without armour the element of the person or creature itself (bits 1-3 of +10 of the record). The one of the weapon counts only when the attack says 5, "as the weapon" |

They are computed anew by `Stats_FromEquipment` (203bb690) when something is put on.

## Does it hit?

Only swings (attack kind 0) with damage kind 1 can miss, not shots and spells. That goes for everybody with a number below 2000, creatures too; a thing or helper of 2000 and up counts as its owner, and without an owner it never misses. Never missing either: fighters with the mark "blows never miss" (`fight_member`, bit 19 hex of w2), hits with bit 7 of +23, and the damage kinds 3, 4 and 5.

    d = (LUK + level of the attacker) - (EVA + level of the target)

| d | above 0 | 0 to -20 | -21 to -50 | -51 to -100 | below |
|---|---|---|---|---|---|
| misses | never | 4 % | 9 % | 14 % | 24 % |

So luck is what makes one hit, evasion what makes one dodge.

The counts of hits in a row go up after the damage is worked out, so the first hit finds 0. Broken guards count as plain hits, guarded ones only in the count of guarded hits, a hit stopped by a barrier counts too; a miss and damage kind 0 count nowhere. The time is 75/60 s for both. The count of hits in the air has no time.

## Damage

    base   = (2 * attack - defence) * 0.25, not below 0       (kind of damage 1, the usual one; a float, the quarters are kept)
    base   = attack                                           (kind 5: ignores defence)
    damage = (base * 0.98 to 1.02 + extra damage)
             * (1 + 0.01 * hits the target took just before)  (99 at most; the count is lost after a time of 75 without a hit, in 60ths of a second, whatever the frame rate)
             * power of the hit                               (from the attack set)
             * element
             * (100 + effect 110) / 100                       (only for the hit of a volty blast; after the step below)
    2 or less becomes 1 or 2 (by chance); then the volty blast bonus; then the rest behind the point is cut off; then guard, broken guard or critical

- Kind 3: 1 point in 60 % of all cases (153 of 256), else 0; always 0 when guarded. Kind 4: the power itself, without chance, count of hits, element table, guard percentage or critical; but barrier, effect 78 while guarding and the element percentage still count. Any other kind (0): no damage at all.
- **Elements:** earth (1) and wind (4) hurt each other 1.4 times, water (2) and fire (3) too. The same element on both sides: half. Table at 3f32b0, five by five.
- **Guarded:** the first hit does 10 %, the second 5 % (both rounded up: 0.99 is added before cutting), more in a row nothing. This count is lost after the same time, and when he begins to guard anew. It works against everything that does not come from behind, 120 degrees to each side; with effect 76 from all sides. Effect 97 guards without his doing anything. Hits with bit 4 of +23 cannot be guarded.
- **Guard broken** by a hit that can do so (bit 1 of +23): 40 %, rounded up. With the chance in values +22 the guard holds all the same.
- **Critical**, 1.4 times (cut to a whole number): `LUK / level of the attacker - LUK / level of the target + bonus + rand(100)` has to be 95 or more; each division is cut by itself. Never when guarded or broken, only for damage kinds 1 and 5, and only once in one attack. The bonus is effect 111 of the attacker. A missile or helper never makes a critical hit: `Fighter_TakeHit` asks the attacker's own mind whether the attack already had one, and the empty mind of a missile always says yes. (The bonus of its owner is worked out, but has no use then.)
  With equal numbers that is 5 %. Luck counts for much at a low level and for little later.
- Last, in this order: with effect 78 a guarded hit does nothing with that chance; then resistance to the element from equipment and abilities takes off its percentage. The percentages add up and the code sets no limit: above 100 the damage would be negative.
- **Barrier** (values +2a, effect 94): while it is not -1, only attacks of that one kind work, every other hit does nothing (`Fighter_TakeHit`).
- **Ailment by touch** (values +1e, effect 74): who strikes such a fighter with a plain, unguarded attack (attack kind 0) gets, with that chance, the ailment the struck one has, if it takes hold as well (`Ailment_Works` with strength 3). Not "defeated" (10).

## What else a hit does

- **The push.** Every hit that did not miss and was not stopped by a barrier prepares a throw away from the attacker, guarded ones too: speed = push of the hit (+0), + 20 * values +14 of the attacker when it is above 0.001; angle = lift (+4), below 0 = up; divided by the weight of the target (table 3f3410, 0 = never moves). Unit: 0.01 m per 1/60 s. The flight itself is in [walking.md](walking.md), "Falling and being thrown".
  - Target falls (motion 16): the throw begins when the script of the motion says so (command a0, order 1).
  - Any other case: it begins at once **without its upward part**, he slides back along the ground. It is dropped when he stands firm, but not after a broken guard or the pain of blaze: then he slides all the same.
  - Already flying (state of the throw 2 to 6, [walking.md](walking.md); sliding along the ground, state 0, is not flying, nor is being held in the air, a to c hex): push * 0.9, 0.7, 0.6, 0.5, 0.4 for the first to fifth hit in the air, then 0.01 and no new fall. When no new fall begins, the new throw is dropped, but his running flight gets half of the x and z of that NEW throw as its speed (the old x and z speed is lost); the height part of the running flight stays.

- Less than 5 % of the target's full health does not make it flinch, unless the attacker has effect 128. This is so only for a hit that would just make him flinch; one that throws him down does so with any damage.
- **What the target does**, first line that fits (motions and states decimal):
  - defeated: motion 19 where he stands; without one he falls (16, then 17);
  - the hit broke his guard: motion 9 (state 7);
  - the hit brought pain from blaze and he has ailment 4: motion 21; not while he flies and not when the hit throws him down;
  - guarded, missed, barrier, bit 3 of +23 set, or less than 5 % by a hit that does not throw down: no motion;
  - bit 0 of +23 (throws down): motion 16, then 17 = lies (states 9, 10). Not with weight 0 and not when he stands firm (chance in values +24): then as below;
  - every other hit: **motion 24, state 8** (`Motion_Fly`), with the times of table 3f3200 by the hits in a row before this one (0 to 6). From the eighth hit in a row on no motion, he is only pushed.
  Except for a guard, a miss and "no motion", two things turn it into a fall: he is in the air and not already falling (state 9), or he is lying; when he cannot be moved (+2c1) no motion comes instead. One already falling (state 9) keeps his fall: only a hit that throws down (bit 0) starts a new one. How hard the push is never decides whether he falls. Motions 5 and 6 are not begun by a hit.
  "From in front" = more than 90 degrees between the direction of the blow (from attacker to target) and his look: he falls on his back (first block of motions), else on his face (second block, + 50). In the air the block of the motion at hand is kept.
- Ailments of a hit are effects (`Effect_Start`); a guarded hit brings none. `Ailment_Works` (20387d00) is asked only in a fight and only for a strength of 0 or more; a negative one always takes hold. Immune people (f as the ailment they bring along in the order of the fight, bits 8-b; or effect 61) and percent resistance first, then
  `strength * rand(100) + luck with ailments - resistance` has to reach 91, then the percentage of what is worn; then a target that is in a link still gets away in half of all cases.
- The gauge for volty blows: the attacker gets `(int)(0.99 + (float)(2 * damage) / attack)`, a division of floats, but only when damage was done, only for damage kinds 1 and 5 and nothing for a volty blow; the target gets `(int)(1.99 + (float)(2 * damage) / defence)`, a division of floats (so at least 1), for every kind of damage and for volty blows too, but only when damage was done and it is NOT on Jack's side (side 0 gets nothing for being hit). A miss gives nothing. `damage` is the final number, after critical, guard and resistances, and it is not limited to the HP the target had left. The percent bonus (values +10) multiplies the points after they were cut to a whole number; parts of a point are kept for the next time (values +70). For a port: with defence 0 (effect 89) this divides by 0; the PS2 then gives its largest number, not an error.
- **The stop at a hit:** when the player's own fighter strikes or is struck, everything stands still for the time at +18 of the hit (1/60 s), not only the two (float at 37f9c8; motions, counters and brains too). Also for a guarded hit, not for a miss, not below 0.01 and not while pausing is forbidden. Hits between others stop nothing.
- Jack's average with his party decides whether the thing of a defeated person (number below 131 hex) is left: only one thing in a fight, that of the last one defeated ([rewards.md](rewards.md)); creatures' things go by their own percentage alone (`Item_LuckRoll`, 203879e0): `average LUK / 8 + factor * rand(100) >= 2 * (LUK / 8 of the enemy) + rand(250)`.

## Where to change it

The fields of a hit (push, lift, time until it can hit again, kind, power, stop, bits of +23) stand in [objects.txt](objects.txt) under Hit; the counters and times at the one who is struck (+190 to +1a4, +2a0 to +2b0) in [fields.md](fields.md), section 8c; the tables of the fight (state by motion 3f1ec0, knock times 3f3200, weight and drag 3f3410, ailments a hit ends 3f2360, elements 3f32b0) in [globals.txt](globals.txt).

- One number for everybody: the constants in `Fight_WorkOutHit`.
- One attack: power, kind of damage and effects in the attack set, read through `AttackSet_GetHitOrDefault`.
- One person: the record; let `Stats_Compute` run afterwards.
