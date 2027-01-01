# Guild jobs and side stories

[quests.csv](quests.csv) says for each of them, from the scripts of the disc: from when, until when, who offers it, every step, the fights, how it can fail, what one gets, and the flags and scenes that carry it. Read, not played.
The main story is in [flags.md](flags.md), the persons who join in [recruiting.md](recruiting.md), all scenes in [scenes.csv](scenes.csv).

## How a guild job works
Job n has the number 1d4c + 2(n - 1): 0 not offered, 1 offered or running, 2 done, 3 failed or closed by the story. Thanos (32) offers what stands at 1.
V19 = the job taken, V20 = the job to report, V21 = one failed, V61 = the pay, handed over at the report to Thanos.
**The board does not always tell the truth.** Jobs 7 and 11 set the pay to 0 although 10,000 and 9,000 are promised, job 16 (10,000) never sets one, job 18 (20,000) is a trap, and half of job 1 goes to Daniel.

| job | title | side |
|---|---|---|
| 1 | Vexatious Vermin (rank D) | both (before the choice of sides; still open on the human side) |
| 2 | Smilodon Fang (rank C) | both (before the choice of sides) |
| 3 | Creatures of the Sewer (rank B) | both (before the choice of sides; still open on the human side) |
| 4 | Treasure of Goblin Cemetery (rank B) | both (before the choice of sides; still open on the human side) |
| 5 | Find that Rare Item! (rank S) | never in play |
| 6 | The Alien Monster (rank A) | human |
| 7 | Stone of Miracles (rank B) | both (before the choice of sides) |
| 8 | Please Stop Lord Star (rank C) | human |
| 9 | Bondovitch's Trap (rank C) | never in play |
| 10 | The Ultimate Battle (rank B) | both |
| 11 | The Real Ultimate Battle (rank A) | human |
| 12 | Gonovitch's Dilemma (rank A) | both (only possible before the choice of sides) |
| 13 | Letter of Defiance (rank C, client Rocky, board says 1,000) | human in the usual course; before the choice only by the early way (see from when) |
| 14 | A Masterpiece of Fantasy (rank D, client Warc, board says 2,000) | both (only before the choice) |
| 15 | Beasts by the Bridge (rank B, client Elef, board says 3,000) | both (only before the choice) |
| 16 | Secret of the Sewer (rank B, client Local Residents, board says 10,000) | human |
| 17 | Build that Body! (rank C, client Achilles, board says Paid Accordingly) | both (before the choice) |
| 18 | Top Secret Mission (rank D, client Unknown, board says 20,000) | both until the choice, after it human |

**Lost for good.** Job 2 ends with the choice of sides (516.2), and without it job 3 is never offered. Jobs 12 and 14 end when Kain gets his stone (408.4, the end of job 7); 12 is only offered once 14 is done. Job 15 fails when 513.1 begins.
Thanos joins only when all jobs are done (17 may have failed), and Elwen only after Thanos: whoever hands over the stone too early loses both.

## How a side story works
Most of them set **1197** while they run: then no other side story starts, and the next step of the main story waits. It is cleared by the last scene.
Many scenes begin with a part for the developers' jump to that point: it sets flags and gives things, and is left out in play (flag 1f40 is off). Commands before that question count, those between it and the place it jumps to do not; from there on the scene proper runs.

| scenes | story | side |
|---|---|---|
| 400.1 | Oleg's stolen liquor (goblin trio) | both (before the choice) |
| 401.1 | Clive signs up at the guild | both (before the choice) |
| 402.1 | The visitor in Ridley's room (Fayt Armor) | human |
| 406.1, 406.2 | Nocturne at the Club Vampire (older version of guild job 5) | never in play |
| 407.1, 407.2 | The fireworks festival | human |
| 413.1, 413.2, 413.3 | The earth dragon in the Dwarf Tunnel (leftover) | never in play |
| 414.1, 414.2, 414.3 | Lunch with Jarvis and Daniel | both (before the choice) |
| 415.1 | Leona loses her glasses | both; the door is in the human city |
| 416.1 to 416.28 | The dungeon after the end (Dragon Lair, Distortion Corridor, Shrine of Fray, Space of Imperium, Space of Chaos) | both |
| 417.1, 417.2 | Duel with Gawain, the Arbitrator | nonhuman |
| 418.1 to 418.5 | Duels with Elwen (leftover) | never in play |
| 419.1 to 419.8 | Leonard's package | both (before the choice) |
| 420 | Marco and the History of Goblins | nonhuman |
| 421 | The most fabulous beer | nonhuman |
| 424 | Mikey in Algandars Castle | nonhuman |
| 426 | Keane's shop or Marsha's shop | nonhuman |
| 429.1-429.4 | Dyvad's shining ore | nonhuman |
| 430.1-430.6 | JJ and the blood orcs join the fort | nonhuman |
| 431.1-431.4 | Elven wine for Captain Ganz | both (before the choice) |
| 432.1-432.9 | Nocturne's letter and the duel at the gate | both (before the choice) |
| 433.1-433.2 | Franz challenges Gil | nonhuman |
| 434.1-434.3 | The journey pig statue | both (before the choice) |
| 435.1-435.3 | Jarvis and Daniel come to fetch Jack | nonhuman |
| 436.1-436.3 | Elwen bars the way to Fire Mountain | nonhuman |
| 437.1-437.3 | Gerald waits in the desert | nonhuman |

On the nonhuman side the stories hang together: Mikey (424) belongs to the main line; the shops (426), Franz (433) and the beer (421) come first, follow each other and must be begun before Coco leaves for Goblin Haven (752.8); Marco (420) comes after Mikey and, with Dyvad's ore (429) behind him, must be begun before the first night after it (754.1).

## For a port or a mod
Nothing in the program knows these stories: scripts of persons and rooms, the story director (file 1471) and the scenes (file 186) do it all with flags. `python tools/py/storyscript.py ISO scene:404` prints one.
