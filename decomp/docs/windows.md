# Windows: everything that opens over the picture

Shops, conversations, the world map, the save screen, HP in battle: each is a window with a number. The object at 37fea0 keeps the list of the open ones.

    Window_Tell(windows, number, order, value)      301200

is the only door. `Window_Open` (301440) holds the class of every number. A window is made only while its program is loaded. The story scripts use the same numbers with command 1b (low half of its first word the window, high half the order).
The big menu (items, status, moves) is not among them; it is a program of its own: [menu.md](menu.md).

## Numbers

| number | program | what | how sure |
|---|---|---|---|
| 1 | field | jobs of the guild ("Client List") | seen |
| 2 | field | the leader's money; runs up or down to a new value | read |
| 3 | results | what a battle brought: EXP, items, levels | seen |
| 4 | battle | information about an enemy (effect 123) | read |
| 5 | field | name of the place one enters | seen |
| 6 | any | what is said, with the name | seen |
| 7 | field | shop, bookcase and phonograph; ten sorts with five kinds of page ([shops.md](shops.md)) | seen |
| 8 | battle | HP of the player's fighter, always there | read |
| 9 | any | question with answers ("Save, Sleep, Cancel", "Which floor?"); with a time limit (+74) the line the hand is at counts as the answer when the time is over | seen |
| 10 | field | a thing is found or given; "no room" | read |
| 12 | field | the game with the four reels | read |
| 13 | field | who comes along ("List of Friends") | seen |
| 14 | battle | numbers over the fighters (HP lost or gained), 14 at once | read |
| 15 | battle | a figure in the scene, not a page: an actor (person at +10, 104e hex when not told). Orders 7 and b make it load, b lets it start. It gets motion 1, whose place is set in each picture: 1734 (hex) minus the script variable at +18; while it is held (order 8) that place is left alone. Nothing in the program opens it | read |
| 16 | battle | effects of commands and links: begins, ends soon, ends | read |
| 17 | field | the 20 lessons for the leader's kind of weapon; two flags each say hidden, open or done | read |
| 18 | field | world map | seen |
| 19 | field, title | save or load: order 7 with +4 = 0 saves, 1 loads. Loading is used by the title and by "Load" in the pause menu | seen |
| 20 | field | "... leaves your party!", "Party disbanded" | seen |
| 21 | battle | HP, gauge and portraits | read |
| 22 | field | the friends' book | read |
| 23 | field | "(name) added to Friend List" | read |
| 24 | field | "Obtained ..." | seen |
| 25 | any | black bars of scenes (script command 8a) | read |
| 26 | field | the clock, open all the time | read |
| 27 | battle | sum of the damage while a big spell or finisher has the picture | seen open, meaning read |

"Seen": the window was in the list of a saved memory image and the picture of the same moment shows it. "Read": from the code. 11 does not exist.
In the field 26 is always there and 25 from the first scene or conversation on, in battle 25, 8, 14, 16 and 21.

## Orders

| order | |
|---|---|
| 1 | open; the value goes to the new window |
| 2 | close |
| 3, 4 | show, hide |
| 5 | tell the answer; each window has its own. In general -1 = none, else the entry from 0 on. Map (18): 1 = closed, else the chosen place + 2. Found thing (10): 1 = got it, 2 = no room. Saving (19): 1 = left, 2 or 3 = a save was loaded. Battle (21): 1 = the page of links is open, 2 = the menu is open. The four reels (12): 1 = nothing, 2 to 5 = four equal signs, -1 once they are gone. Friends' book (22): 2 = closed. For window 9 the first answer is 1, 0 = none yet, -1 = left with circle. The answer lies at saved part (37f9b4) + 458 |
| 6, 3e8, 3e9 | tell another number of the window (+18, +1c, +20), at the same place as order 5. Window 1 answers order 6 with the number of guild jobs that are in state 1 |
| 7 | new contents; the value points to a block whose first word says its kind |
| 8, 9 | hold, go on |
| b, c | come in, go out, with the movement on the screen. Order a, the menu opens in a battle: 8 and 21 send their bars away, 14 throws its numbers away; 16 has nothing for it and is hidden and held instead (orders 4 and 8) |
| d | ask for the state; the value points to a block of kind 1 |
| 3ea.. | orders only one window knows (21: 3ea L1, 3eb a direction button: the page of links, 3ed closes that page; 25: 3ec = at once) |

A window is small (38 bytes in most cases) and only carries the state; the page behind it (+8) has the widgets, loads the pictures and is made at first use (method 5).
Order b or c waits when the files are not there yet; showing and hiding never wait. +c shown or hidden, +10 in or out, 2 = done, 1 (only at +10) = still to do, negative the same for the opposite.

## For a port

To know what the player sees it is enough to walk through this list: number and state tell shop, map, question or conversation, without looking at the picture. The question window answers with one number, so a menu of one's own can stand in for it. How the windows over the picture behave in detail stands with their functions in functions.txt: signs and name plates (5, 6) at `TextWindow_Update` and `PlaceName_ComeIn`, HP and gauge (8) at `PlayerPage_Update`, rising numbers (14) at `HitNumbers_Update` and `HitNumber_Set`, party and hits in a row (21) at `BattleMenu_UpdatePeople`, the clock (26) at `FieldClock_Step`. Messages are no window: `Message_Update` and the commands `MessageCmd_...`.

`python statepic.py OUT.png STATE ...` of the engine shows the picture inside a saved state without starting anything; that is how the table was checked.
