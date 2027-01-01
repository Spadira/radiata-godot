# The big menu

Pause menu, status, items, links, maps and settings are one program in swap area 2 (3f5800 to 41b000, source `src/ovl_3f5800`). It lies there together with the field; a battle puts its second half into the same place.
Shops, the save page and the like are windows of the field: [windows.md](windows.md).

## How a page is made

Everything on the screen is a widget with nine methods. The address of its class table stands at +4.

| method | |
|---|---|
| 0 | takes it apart |
| 1 | (list of parts, animation) builds: once the files are there makes the parts and loads the animation, 1. 0 = a file is missing or it was built already; method 4 then leaves everything out and is not called again by itself |
| 2 | leave: last animation, children go too |
| 3 | kind: 0 for nearly all. 1 item picture and the notes made like it, 5 list of attacks. Not 0: a new one waits unseen until older ones of the same kind are gone |
| 4 | build: parts, children, first animation |
| 5 | write: lets go of all letters and writes texts and numbers again |
| 6 | every picture. 7: redraws all parts. 8: shows or hides all parts |

Lists and pages one can move in are of a class with callbacks: called when something is chosen or pressed. The second table at +d0 is for the sounds. How it all works: [widgets.md](widgets.md).
A text is written by part and line: `Widget_Part(w, 4)->v15(Widget_LetterOwner(w, 0), 0x11, -1)` puts line 11 of the page's usual text file (method 11 of its text side) into part 4; the first value only says whose letters they are. So a changed text needs no change in the program, only in the file.

Pages do not call each other. An object that controls the menu holds the next step as a pointer to a method (pause menu: +188) and changes it when a step is over.

## Entries of the pause menu

1 Status, 2 Items, 3 Links, 4 Friends, 5 Settings, 6 Load. Two flags each decide about them, from 1b7 (hex) on (1b7 and 1b8 for Status, 1b9 and 1ba for Items ...), first flag = 1, second = 2: 0 usual, 1 not in the list, 2 in the list but it cannot be opened, 3 the entry is not even made. In a fight (flag dc, hex) Friends and Load are left out as well. The story switches the links on late, for example.

## Classes

| class | name in functions.txt | page | what |
|---|---|---|---|
| 161e50 | Panel |  | base of the panels beside the pause menu |
| 162f00 | PartyStrip | pause | who is in the party, right half of the pause menu |
| 162e30 | PartyFirst | pause | the first of the party there, with gauge and money above |
| 163e70 | Gauge | pause | volty gauge, 0 to 100 |
| 163ed0 | Money | pause | dagols |
| 163ea0 | Clock | pause | the clock, a dial of twelve hours |
| 163fc0 | DayTint | pause | colour of the picture by time of day |
| 163f00 | MenuPauseEntry | pause | one entry of the list; `PauseMenu_Build` makes one object for each |
| 163790 | Items | items | the page Items |
| 163420 | ItemList | items | the list of items, eight lines |
| 162fc0 | ItemTabOther | items | tab: everything else |
| 1630a0 | ItemTabWorn | items | tab: weapons, armour, ornaments |
| 163180 | ItemTabUsedUp | items | tab: things that are used up |
| 163260 | ItemTabAll | items | tab: all |
| 163340 | ItemTab | items | base of the tabs |
| 163530 | ItemUse | items | "Use" and "Discard" |
| 163900 | ItemWhom | items | whom to give or use it on |
| 1636d0 | ItemAsk | items | the question "Really?", "Sure", "Naw" before an item is used or thrown away |
| 163c70 | ItemHeal | items | card of a person with the HP they would have |
| 163aa0 | ItemRaise | items | card of a person: STR, DEF, EVA, LCK before and after a thing that raises them for good |
| 163b90 | ItemTarget | items | card with a name; for an enemy, too, when opened in battle |
| 163d60 | PersonCard | pause, items | card of a person: picture, name, level, HP |
| 1639d0 | PersonStrip |  | base of the first card and of the page for whom |
| 162460 | Links | links | the page Links |
| 1623a0 | LinkCross | links | the four links on the cross of the pad |
| 162220 | LinkShape | links | picture of the link and who stands where |
| 1622e0 | LinkList | links | the list of links to choose from |
| 162d70 | Status | status | the page Status |
| 162c50 | StatusValues | status | left side: name, level, EXP, HP, values, ability |
| 162a90 | StatusWorn | status | equipment, four lines |
| 162890 | StatusMoves | status | attacks, five lines |
| 162660 | StatusCommands | status | "Commands" |
| 162b90 | StatusVolty | status | "Volty Attacks" |
| 162d10 | StatusFigure | status | the figure of the person, comes in from the side when the person changes |
| 162d40 | StatusNote | status | the note that explains the line under the cursor |
| 162790 | MovesList | status | the attacks one can choose from |
| 162950 | WornList | status | the things one can wear |
| 162520 | AbilityList | status | "List of Skills": the abilities to choose from |
| 164810 | WorldMap | map | the map of the world |
| 164730 | TownMap | map | the map of the town |
| 164650 | FloorMap | map | a map with several floors |
| 1645f0 | FloorPicture | map | one floor of it, moves up and down |
| 1648f0 | Map |  | base of the maps |
| 164530 | MapHere | map | where one is |
| 164200 | MapSpot | map | a place on the map that is known |
| 1642c0 | MapGoal | map | mark of a goal, saved part + 578 (places of sort 6) |
| 164390 | MapGoal2 | map | mark of a goal, saved part + 574 (places of sort 5) |
| 164460 | MapMark | map | base of the marks, and itself the mark of the goals in saved part + 534 and + 588 (places of sort 4) |
| 164bc0 | SettingsList | settings | the list of settings |
| 164fc0 | SettingScreen | settings | Screen |
| 164ef0 | SettingVibration | settings | Vibration |
| 164e20 | SettingSound | settings | Sound |
| 164d50 | SettingVoices | settings | Voices |
| 164c80 | SettingCamera | settings | Battle Camera |

Checked with the pictures in saved states (`statepic.py` of the engine) in which these objects were alive. "Likely" ones were named by their code or by who makes them.
The friends' book ("Me and My Friends") is window 22 ([windows.md](windows.md)). The title menu is no page: it is story script 100 (hex) of room 3de (hex, 990) (flags 3a0 and 3a1 = the line, 3a2 and 3a3 = chosen, 19d = show "Install"); `Title_Update` (10383ff0) runs the steps around it.

## How the pages work

- Module 3 (table 164190) holds at +14 the pause menu (table 164020) if [37f9fc] is 3, the map (161ba0) if it is 4. Each is a chain of steps: the next one stands at +188 of the pause menu, +48 of the map, +34 of the settings.
- Pause menu: +e8 page, +28 person chosen, +84 files of the persons, +178 and +17c item and target in a fight.
- A place on a map takes 10h bytes: number, x, y, radius, +8 angle in degrees between map and room (the arrow turns by it plus the direction the leader faces), +a sort, +c floor, +d 1 = the mark for where one is has an arrow, +e number of the goal, for sort 1 the number of the spot (1 to 25 decimal, flag 63f + number). +b for sort 2 the number of the region: on the map of the world its name is shown once flag 5dc + number (hex, numbers 0 to 24) is on; on the maps of towns and floors no such flag is asked. Whether the name is still secret comes from the place's own number: flag 1b57 + number for 1 to dd, ecf + number for 3e9 to 475, 1463 + number for 7d1 to 885 (all hex); flag on = secret. Places of sort 1 exist only on the map of the world (14 on the disc, 11 of them with a number); they are shown when their flag is on, 24 (decimal) at most, and none while flag 313 (hex, opening part of the story) is on.
- Combo moves: 5 x 4 flags for each kind of weapon (table 372680). A move can be chosen once the variable of the weapon kind (22-25) has reached its number (22-25 are decimal: 16 to 19 hex; the numbers are the table "0DTH" in [formats/people.md](formats/people.md)). The points of the chosen moves together may not be more than the CP of the weapon. After a change of weapon the first move that no longer fits is taken out, and every move behind it too, even a cheap one; the flags are four bits per move, f = none. Links 1 to e: flag 6a3 + link = known (6a4 to 6b1), 8 flags for each button from 6b3 + 8 x button on hold the number of the link on it (0 = none), table 3726b0 = who stands where (all hex).
- Variable 68 (decimal, 44 hex: saved part + 520), when set, names the only item that can be used or thrown away. Flag 212 (hex) locks the equipment, 13f (hex) shows "Commands", for the leader only.
- SELECT in the item list works out an order (+d38, tables 41a980 to 41a9c0), but the sorting does not look at it (a slip in the original): it always sorts by the same table of ranks (+2bc of the list).

The list of a page's own functions is in `docs/functions.txt` under Menu + name.
