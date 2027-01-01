# How companions are won

[recruiting.csv](recruiting.csv) says for each of the 174 persons who can join what the scripts of the disc ask first: from when, which level, what to do, whom to beat, what to give, who must be there or be won before, and the exact place of the command.
All of it is read in the scripts, not tried in the running game. The numbers of flags are explained in [flags.csv](flags.csv), the marks of the story in [flags.md](flags.md).

## What joining is
The script sets bit 4 of byte 1c of the person's record (`friend_now = 1`; byte 10 of the record in a save). Beside it value 48 becomes 1 (was won once), which stays when the person leaves.
From then on the person can be called into the party. The mark is asked with `ActorValue_IsFriend` (value d).

The scripts that win somebody also fill his HP, cure his ailment and give 30 friendship.

## Who may come along

The page "List of Friends" shows everybody with this mark. It asks neither for level, hour and place nor for friendship. It fills four places, the leader included; the record of the party has a fifth, for the story. The leader and whoever "must stay" cannot be sent away. When it closes, first those who go leave, then the new ones take the free places.
Whoever joins comes with the level, HP and ailment of his own record; `Party_Join` heals nothing. It starts the effects of what he wears and of his ability, `Party_Remove` ends them.

**An ailment is one of these effects:** `Party_Join` takes it out of the record and starts it again, and ending it writes 0 into the record. So whoever is sent away is cured. The page "List of Friends" does the same to every friend outside the party: for the order and for the card it starts all effects and ends them again, so opening it would cure all of them. In the game nothing is seen of it: no person begins with an ailment (file 18, +54), all who leave the party are cured by that, and of the story scripts only one pack gives ailments (file 187, part 6), to persons 1 and 2. HP above the highest that is left without the effects are cut off when they end.

## What is asked almost always
- **3f5**: Jack is in the guild (scene 506.18).
- **Level**: Jack is at most 5 levels below the person. Some scripts ask the level of somebody else: Giske that of Jarvis, Jill that of Christoph, Elwen that of Alicia.
- **An introduction**: the first talk ever is often only a greeting; the next one counts. Many everyday plans are chosen at night, so a change shows on the next day.
- 1f81 skips these questions. No script of the story sets it, so it is a simple switch for a mod.
- Sleeping (scene 800, script 5) gives the first four of the party full HP and cures every ailment. The fifth place gets nothing.

## The choice of sides

109 persons can be won before the choice (scene 516.2), 35 only on the human side after it (Claudia, because no Blood Orc can be reached before 652.6; Nina, Walter, Astor, Patrick and Putt, because the castle is shut until 653.10; Star, Sebastian, Ursula, Ardoph and Dimitri among them: their guild jobs 8, 11 and 6 are offered only there), 29 only on the nonhuman side (Shin, Few and Alan among them, because the City of Flowers is shut until then; Zida, who needs the horn of a Blood Orc; Drew and Doppio, who need a toadstool from Borgandiazo); Valkyrie comes after the end on both.
516.2 takes away everybody who belongs to the other side: 56 persons on the human side, 114 on the nonhuman side. Nobody who belongs to Jack's own side is taken, so nobody can be won too early. Level, things and the mark that somebody was won once stay; only the friendship and own_story are set back. Brie (204), who can be won only before the choice, goes on the human side and stays on the nonhuman side.
The Forest Metropolis, Shangri La and Goblin Haven are open before the choice: no door on the way is locked then. The City of Flowers is not: door 4 of f9 refuses (705) from 500.1 until 751.8. Their two refusals (7a5 at room 116, 1265 at room 115) are first set later: 7a5 in 650.7, 1265 in 651.1 (human side) and in 750.1 (nonhuman side).

## Duels
**A duel that begins with a kick does not win anybody whose scripts ask flag 208**: the kick script sets it, the talk script clears it, and the end of the duel leads away while it is 1. It holds for Rocky, Elwen, Gerald, Vitas, Nyx, Herz, Alba, Lily, Golye, Shin, Doppio and most others. Talk first.
Exceptions: Den joins after five kicks in one day and the duel that follows; Rolec is cured by a kick at the right hour; Pinky wants three kicks while she sleeps; with Romaria (194) three kicks in one day start the duel, and winning it makes her join (she does not ask flag 208).
For Nina, Den, Danny and Shin it does not matter who wins.

## Friendship

From -1000 to 1000 (record +7a in a save); people start at 100, only a few higher or lower (150: 4, 125: 4, 110: 3, 105: 3, 0: 2 persons). The program only counts it, no value of a fight depends on it. The scripts change it: a talk + 2 (only the first two in a row), being won + 30, a kick - 5 (- 10 with 12 persons), each new day in the party + 2, some scenes + 40, + 60 or - 50. The daily script (file 184, piece 0) also fills the HP of every friend who is not in the party and cures his ailment. Fights: [rewards.md](rewards.md).
They ask for it at one mark, **200**: from there on the person's face changes colour (blushes) during a talk; nothing else depends on it except V86. On the last night the one who likes Jack best is noted in V86; if nobody has 200, it is nobody.

## Easy to miss
- **Adele** needs three talks, each in its own part of the story: before 650.1, between 652.6 and 659.2, and after 659.2. Without the first two she can never be won.
- **Elef, Ryan and Hip** join together, only when the blueprint is handed over before 561.1.
- **Jarvis and Giske**: Giske is lost when Jack pays the 5000 at the first demand (see [original-bugs.md](original-bugs.md)); Jarvis is lost when Jack makes him pay. Paying on a second visit wins both.
- **Patrick and Putt**: from the day after one is won, the other's evening no longer comes. Both must be won on the same evening.
- **Rocky** is lost when the fight of guild job 13 is lost.
- **Lily** can only be won while Elwen is not a friend.
- **Gerald, Nocturne and Elwen hang on one quarrel that can be missed** (432.1 to 432.9): do guild job 10, and after scene 513.9 enter Club Vampire (307) and answer Okay before scene 512.1 plays (on entering Jack's Place between 7:00 and 21:00). 512.1 closes it for good, and so does a No way!; once it is accepted, 512.1 waits. Without it Gerald cannot be won, without him neither Nocturne nor Elwen.
- **Human side, Elf Region**: it is shut for good from 651.1 on. Before that pick the flower for Dennis (f9, 19:00 to 4:00) and win five Gobpakken Seeds for Christoph; without them Elwen, Jill, Curtis and Nyx are lost too.
- **Guild job 2** must be finished before the choice, or Dwight, Grant, Elena, Adina, Tony, Kain and Nyx are lost.
- **Leona**: go through door 1 of the Path of Insanity and Fanaticism (26c) before 658.1 (scene 415.1).
- **Nonhuman side**: bring a human record for Martinez and the Recruitment Suit (job 4) along; begin the story of JJ (430) before the first night after 417.2, or Drew, Doppio and Gruel are lost with JJ and Galvados.
- **Whole groups**: Elwen wants 18 warriors, Kain 17 mages, Clarence 13 dark elves, Gruel 15 goblins, all friends at the same moment.

## For a port or a mod
The conditions are in the scripts of the persons (files 1207 to 1510), in the plan choosers (file 184) and in scenes; nothing in the program knows them. A changed script is enough to change them.
`python tools/py/storyscript.py ISO person:37` prints them, `python tools/py/dayplan.py` shows where a person is at which hour.
