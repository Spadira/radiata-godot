# Scenes: where to find what happens in the story

For people who port the game or change it and look for a scene. The full list is `scenes.csv`: 842 scripts in 107 scenes. The table at the end gives every scene a title.

Everything here was read from the scripts of the disc (file 186). It was not watched in the running game.

## Reading the list

One row is one script of a scene. "506.3" means scene 506, script 3. Scene and script numbers are decimal; rooms and flags are hexadecimal.
Scripts that are empty or hold only one command are left out (17).

| column | what |
|---|---|
| kind | scene (611); remark (184): a line or two at a door or a spot, mostly a refusal; service (9): no story, see 800; test (38): for the developers |
| room | where it plays, in this order. "+" = the script moves on to another room. Rooms without a real name have only a number. Empty for 161 rows: the script stays in the room where it was started, or can be started in several. rooms.csv has the 829 rooms (decimal) whose file holds a name text; 57 more room files have none (0, 42-45, 50-53, 95, 334-338, 349-363, 469-488, 681, 741, 995-999). 23 rows hold only the placeholder Map Name. |
| people | at most 8, in no special order. "figure 1062" = a figure without a name in `people.csv` (soldiers, monsters, passers-by) |
| starts | what starts it, see below. Conditions stand in brackets: "(flag f3)" = the flag is on. A plain "is not" condition is not listed |
| leads_to | what comes next: a script that follows at once, a fight and the script after it, or "later 506.4 (flag 1146)" = this script switches on the flag which that scene waits for |
| flags_set | flags that matter for the story, "(story mark)" = one of the marks 3e8 to 42d. "698 = 2" = days to wait. Left out: camera, menu and walking switches, and flags that many scenes set |
| film_music | numbers as the commands give them. Music that is only stopped is not listed |
| lines | number of speech pages. A window with three pages counts as 3 |
| first_line | at most 60 letters. Empty when nobody speaks, the text is still Japanese, or the pages are menus of the developers (802, counted as 0 lines) |
| used | yes (562) = a start was found that the finished game can reach; no start found (241); developer (39) = only their own menus start it |
| certainty | sure (812) or likely (30). "Likely": the room is known only from the part for the developers |

89 rows have no start at all; 29 of them (800.6 and all of 802) are started from the menus of the developers: scripts 2.101 to 2.149 and 2.197 of room 3e2. There are 9758 speech pages.

## How a scene is started

Two commands do it: `scene 506`, then `start script 3 kind 1`.

What happens in between, in the order of the pictures:

1. `scene` only notes the number (and ends scripts of kind 1 that are still put off from an earlier order).
2. `start script 3 kind 1` finds the file missing. The script is put off: it takes a place among the 48 with its actor, part and variables, and the answer is that place, as if it ran.
3. After the last script of this picture the running scripts of kind 1 are stopped, with their closing parts, also the one that gave the order. Scripts that are put off stay. Then the new file is read. If the same scene is loaded already, nothing is stopped and nothing is read.
4. When the file is there, each script that was put off starts in the lowest free place.

A script of a scene that is running cannot be started a second time if its file says "only once" (bits 1-2 of +4): 803 of the 859 scripts of file 186. The other 56 (for example scene 214 script 2, 445.3, 469.1, 501.4) and all 34 of file 187 have no rule and would run twice.

The words in the list:

| in the list | what happens |
|---|---|
| enter room .. | script 0 of the room runs when one comes in. It asks flags and starts the scene |
| door 4 of room .. | the list of doors in the room file holds an entry without a target. Under its conditions the door starts a room script instead of leading out. Refusals work the same way |
| floor area 133 of room .. | an area on the floor (layer "event", see `walking.md`) starts the room script with that number |
| talk to .. | script 4 of the person, the usual talk |
| speak to .. | no row needs this any more: the scripts of Ganz and Daniel lie in packs of their own behind piece 5 of the pack before (each at the start of a sector); Ganz is a talk (entry 4), Daniel is script 2.2 |
| story director | person 265. It waits for a flag and a time, see `flags.md` |
| follows 506.3 | that script starts this one, or turns into it (`become script`) |
| after the fight ordered in .. | the command that prepares a fight also names the scene and script that run afterwards |
| [never] | the condition needs a flag which nothing in the finished game sets |
| [nothing runs it] | a room script starts the scene, but no door, no floor area and no other script of the room runs that room script |
| [old group] | the first group of the story director, which is never started. When a row has a start that can happen, dead starts ([never], [nothing runs it], [old group]) and those of the developers are left out of it |
| +2 more | the list was cut; the other starts are in the scripts only |

## How a scene is built

1. It asks flag 1f40. If that is on, the developers jumped here: the script then sets up people, party, marks and room by itself. In play this part is skipped. **Do not take rooms or flags from it.**
2. It closes the screen, switches off the free play (flag 0) and loads its room.
3. It puts people in place, then runs pictures, moves and text. The texts are the piece beside the script (`N.1` belongs to script `N.0`).
4. At the end it sets the flag for the next scene, the days to wait (698) if there are any, and a story mark. Then it gives the control back, starts the next script or begins a fight.

To follow the story, read "leads_to" and look for the same flag under "starts". To move a scene to another place or time, change the start and leave the scene alone.
Read one with `python tools/py/storyscript.py ISO scene:506`.

## Left over from development

* **504, 511, 600 to 606, 700 to 707:** an older version of the second half, and the first versions of two earlier scenes. The game uses 561, 650 to 660 and 750 to 760 instead. Many lines still have no full stop or are not translated.
* **708** is the old end of the nonhuman side. One of Zane's talk scripts starts 708.1, but that set of talks belongs to his plan 2, which needs flag 303, and only 707.1 sets that: never in the finished game.
* **413 and 418** (earth dragon in the tunnel, duels with Elwen): complete, but nothing sets their flags.
* **801, 802, 803, 811 and 800.6:** tests, jump menus, the E3 demo of 2005, a menu for guild jobs. 500.10 still asks for the demo (flags 1d2 to 1d4 = 3).
* **804, 806, 807.8:** shots without a start. Like 801 and 803 they switch flag 1f86 on and off; only the old scene 511 uses it besides, and nothing asks it.
* **800.8 and 807.9:** new goods for shops, never handed out.
* **Refusals:** 73 of the 184 remarks have no start any more. Many exist twice, once in the scene and once in 807, 809 or 810.

## All scenes

"scripts" = rows in the list, "used" = how many of them say yes. "main 2" and "job 4" = the number the game's own lists give. Titles are ours.
"main" = before the choice of side; "human" and "nonhuman" = after it. "old" = replaced version. "side" = side story.

| scene | what | scripts | used | title |
|---|---|---|---|---|
| 400 | side | 1 | 1 | Oleg's stolen barrels: the goblin trio Gob, Aesop and Monki |
| 401 | main | 1 | 1 | Clive signs up at the guild; how a party works |
| 402 | side, human | 1 | 1 | A visitor with a broken translator in Ridley's room; Jack wakes up at home |
| 403 | job 4 | 5 | 5 | Fighting in the goblin cemetery |
| 404 | job 6 | 4 | 4 | Ardoph and Dimitri in Algandars Castle |
| 405 | job 3 | 4 | 4 | What groans in the sewer |
| 406 | job 5, never offered (leftover) | 2 | 0 | Nocturne at the Club Vampire; report to Gerald |
| 407 | side | 2 | 2 | A letter, and the evening of the fireworks |
| 408 | job 7 | 4 | 4 | Kain's stone of miracles |
| 409 | job 8 | 2 | 2 | Stopping Star, who is run by a stolen armour (RoboStar), in Yellow Town |
| 410 | job 10 | 3 | 3 | Ursula's golem |
| 411 | job 11 | 2 | 2 | Ursula's next golem |
| 412 | job 12 | 4 | 4 | The dwarves' tunnel (Gonovitch) |
| 413 | leftover | 3 | 0 | The earth dragon in the Dwarf Tunnel |
| 414 | side | 3 | 3 | Jack and Jarvis fight over where to have lunch, Daniel in between |
| 415 | side | 1 | 1 | Leona loses her glasses |
| 416 | after the end | 28 | 28 | The dungeon after the story: dragons, Cairn, Valkyrie and other strong opponents |
| 417 | nonhuman (main line) | 2 | 2 | Duel with Gawain, talk about Jack's father |
| 418 | leftover | 5 | 0 | Duels with Elwen |
| 419 | side | 8 | 8 | A broken-hearted soldier in the castle; Natalie and Leonard |
| 420 | side, nonhuman | 5 | 5 | Marco and the goblin cemetery |
| 421 | side, nonhuman | 5 | 5 | Grigory looks for the best beer |
| 422 | job 13 | 2 | 2 | Rocky's challenge |
| 423 | job 14 | 6 | 6 | Warc's errand to the smiths |
| 424 | side, nonhuman | 7 | 7 | Mikey in Algandars Castle |
| 425 | job 15 | 2 | 2 | The haunted building site |
| 426 | side, nonhuman | 6 | 6 | Keane and Marsha both want the shop |
| 427 | job 17 | 6 | 6 | Trials of the Olacion Order |
| 428 | job 18 | 2 | 2 | The thug of Black Town |
| 429 | side, nonhuman | 4 | 4 | Dyvad's shining ore |
| 430 | side, nonhuman | 6 | 6 | Zane's request: JJ joins the fort |
| 431 | side | 4 | 4 | Ganz's errand to Chatt |
| 432 | side | 9 | 9 | Nocturne, Gerald and the duel at the gate |
| 433 | side, nonhuman | 2 | 2 | Franz trains with Gil |
| 434 | side | 3 | 3 | Jarvis explains the travel statues |
| 435 | side, nonhuman | 3 | 3 | Jarvis and Daniel come to Fort Helencia |
| 436 | side, nonhuman | 3 | 3 | Elwen waits on the road |
| 437 | side, nonhuman | 3 | 3 | Gerald waits in the Dysett region |
| 500 | main 1 | 18 | 16 | The beginning, the knights' trials, the brigade |
| 501 | main 2 | 24 | 17 | Escort of the dwarves |
| 502 | main 3 | 30 | 18 | Message to the light elves, Forest Metropolis |
| 503 | main | 2 | 2 | Reynos in the dungeon |
| 504 | old | 11 | 0 | The search for Lucian's helpers in the castle (first version) |
| 505 | main | 3 | 3 | The brigade is dissolved, Jack and Ganz in Yellow Town |
| 506 | main 7 | 17 | 16 | Theater Vancoor: test and first days |
| 507 | main | 7 | 7 | Yuri and Barbena; the Sheila matter |
| 508 | main 7b | 8 | 8 | The crocogator hide; the lost boy Cody |
| 509 | job 2 | 4 | 3 | The smilodon fangs for Dwight |
| 510 | job 1 | 6 | 6 | Rats in the cafeteria |
| 511 | old | 4 | 0 | Parsec in town (first version of 561, texts not translated) |
| 512 | main | 6 | 6 | Ridley's birthday ball; Genius and Zane |
| 513 | main | 19 | 13 | Bodyguards; Belflower and the Void Community |
| 514 | main | 4 | 4 | Meeting about the dwarves' demands |
| 515 | main 11 | 7 | 7 | War with the dwarves, the earth dragon |
| 516 | main | 6 | 6 | Ridley at Jack's door: the choice of side |
| 554 | main | 2 | 2 | Jasne demands the end of the brigade |
| 561 | main | 8 | 8 | Parsec in town, meeting with Elwen |
| 600 | old human | 13 | 0 | Conference; Ganz leaves |
| 601 | old human | 15 | 0 | The wind dragon |
| 602 | old human | 20 | 0 | Parsec; Jack is made a knight again; Genius in trouble |
| 603 | old human | 7 | 0 | A strange man in the sewers (Genius) |
| 604 | old human | 3 | 0 | Ridley visits Jack in secret |
| 605 | old human | 8 | 0 | Genius; Ganz in prison |
| 606 | old human | 6 | 0 | The gold dragon at the gate, last fights |
| 650 | human | 13 | 10 | The conference |
| 651 | human | 8 | 6 | The wind dragon |
| 652 | human | 6 | 6 | Fort Helencia is lost |
| 653 | human | 11 | 10 | Parsec in the castle, Dynas's plan |
| 654 | human | 11 | 11 | The fire dragon, the general's death |
| 655 | human, job 16 | 2 | 2 | Genius's hidden room and its pictures |
| 656 | human | 5 | 5 | A letter from Ganz; Natalie and Gawain at the fort |
| 657 | human | 2 | 2 | Ridley and Gawain at Jack's house |
| 658 | human | 7 | 7 | Attack on Lupus Gate |
| 659 | human | 2 | 2 | Last duel with Gawain |
| 660 | human | 8 | 6 | Gold Dragon Castle and the human ending |
| 700 | old nonhuman | 9 | 0 | Leaving with Ridley; the elves let her in |
| 701 | old nonhuman | 6 | 0 | Arrival at Fort Helencia, a test |
| 702 | old nonhuman | 4 | 0 | Oleg the cook, Parsec, life in the fort |
| 703 | old nonhuman | 12 | 0 | Goblin Haven and Gawain |
| 704 | old nonhuman | 13 | 0 | Attack on the fort, Fire Mountain |
| 705 | old nonhuman | 12 | 0 | Council with the dwarves, battle |
| 706 | old nonhuman | 9 | 0 | Coco's story of the gold dragon; Ganz |
| 707 | old nonhuman | 1 | 0 | After the general's death; Larks and Cross |
| 708 | old nonhuman | 10 | 0 | Gold Dragon Castle, old ending |
| 750 | nonhuman | 14 | 10 | Away with Ridley |
| 751 | nonhuman | 12 | 11 | Fort Helencia is taken |
| 752 | nonhuman | 9 | 7 | Council of the peoples in the fort |
| 753 | nonhuman | 7 | 5 | Goblin Haven, fight with Gawain |
| 754 | nonhuman | 6 | 6 | Parsec, Dynas and Aphelion; Ridley's worries |
| 755 | nonhuman | 5 | 5 | Fire Mountain: Parsec shows what he is; Cross and Dynas |
| 756 | nonhuman | 10 | 10 | Questioning in the castle; rescue by Ganz |
| 757 | nonhuman | 8 | 8 | Battle at Faucon Gate, Dynas and Genius |
| 758 | nonhuman | 6 | 6 | The death of Dynas, Cross becomes general; Jasne hears about Ridley |
| 759 | nonhuman | 8 | 8 | The fort is besieged, last duel with Cross |
| 760 | nonhuman | 11 | 11 | Gold Dragon Castle and the nonhuman ending |
| 800 | service | 8 | 6 | New game set-up, practice fights, travel statues, sleeping, shop goods |
| 801 | test | 2 | 0 | Crowd shots |
| 802 | test | 28 | 0 | Chapter menus of the developers (jump list) |
| 803 | test | 1 | 0 | One long shot with many people |
| 804 | leftover | 2 | 0 | Shots with Baade, Leonard, Cross and Dynas |
| 805 | service | 1 | 1 | After an ordinary fight (372 fight orders name it); after a duel with a person (V65) it notes who won (value 1e) and starts the person's script 299 |
| 806 | leftover | 1 | 0 | A shot of Aphelion |
| 807 | remarks | 10 | 1 | Refusals; one is still used, the rest are leftovers |
| 808 | main | 1 | 1 | End of a play-through: books, saving |
| 809 | remarks | 98 | 89 | Refusals: "not that way", "it is locked" |
| 810 | remarks | 15 | 15 | More refusals, mostly second half |
| 811 | test | 7 | 0 | The demo for the E3 fair, 2005 |
