# How windows, pages, widgets and menus work
For people who want to add a page of their own, or draw the pages of the game with another system.
All numbers are hexadecimal, method numbers and counts are decimal. Read from the code; "likely" marks what is not proven.

Other guides: which window has which number, and all orders: [windows.md](windows.md). The pages of the big menu: [menu.md](menu.md).
Text files and letters: [texts.md](texts.md). A large example, the shop: [shops.md](shops.md). Packs and file numbers: [disc.md](disc.md).

    window (order, state)  ->  page (files, list of widgets)  ->  widget (one flat animation)  ->  part  ->  sprite
                                  |                                   |
                                  +-- text side at +29c               +-- up to 16 animations running at once
                                  +-- menu with the hand at +2a4

| class | table | size | constructor | main fields |
|---|---|---|---|---|
| window | 158310 | 38 | 317c70 | +8 page, +c shown, +10 in or out, +14 +18 +1c +20 answers, +28 step (3 words), +34 bits |
| page | 158430, 158498 | 2a8 | 317eb0 | +0 first widget, +8 count, +c table, +10 text side, +18 owner numbers, +34 51 files, +298 how many, +29c second table, +2a0 window, +2a4 menu |
| widget | 158bd0 | d0 | 321a30 | +8 order for the animation player, +34 16 animations, +74 queue of 8, +94 +98 its ends, +a0 parts, +a4 4 letter owners, +b4 count, +b8 bits, +bc layer, +c0 sprites, +c4 page, +c8 text side, +cc fades |
| widget with callbacks | 158a10, 158a3c | e4 | 31df10 | +d0 second table, +d4 entry wanted, +d8 listens, +dc scroll bar, +e0 highlight |
| list | 158910, 15893c, 1589c8 | 100 | 31d950 | +e4 third table, +e8 first entry shown, +ec entries, +f0 lines, +f4 +f8 +fc animations: down, up, after every movement of the list |
| menu | 158b30, 158b5c | 494 | 320070 | below |
| part | 158fc0 | 18 | 326030 | +4 table, +8 layer, +c sprite, +10 text side, +14 what it shows |

Windows, widgets and parts have their table at +4, a page at +c. (Text file and pack numbers, window numbers and the numbers 189 and 203 on this page are decimal.) The page is itself the ring list of its widgets: the last one points back to the page.
The field program has its own copies of many small methods (38c5f0 to 38db80).
Bits at +b8 of a widget: 0 an animation ran last time, 1 delete when nothing moves, 2 shown, 3 waits for an older widget of the same kind, 4 waits for its picture.
Bits at +34 of a window: 0 files are there, 1 held, 2 look for replaced files.

## How methods are counted
A table begins with two empty words. Method 0 stands at table + 8, method n at table + 8 + 4n.
Page, menu, widget with callbacks and list have more than one base class. Their tables lie back to back. **The count goes on through both, and the two empty words between them count, too.**

| class | first base | second base | own methods |
|---|---|---|---|
| widget with callbacks | 0-8 widget | 11-32 = sounds 0-21, pointer +d0 | 33-43, pointer +4 |
| list | the same | the same | 33-43; 46-51 = third base, scroll methods 0-5, pointer +e4; 52-59 |
| menu | 0-8 widget | 11-32 = sounds 0-21, pointer +d0 | 33-36, pointer +4 |
| page | 0-23 files and widgets, pointer +c | 26-61 = text side 0-35, pointer +29c | 62-76, pointer +c |

So the pointer at +d0 is for the **sounds** only. The callbacks 33 to 43 are called through +4.
Example: "back" is `(w+d0)->method 1`, which is number 12 of the whole. Entering the menu is `w->method 33`.
In functions.txt "method n of the text side" counts from the second table: 31 there is number 57 of the whole.
A method that a class has replaced in a second base is a **thunk**: it takes 29c or e4 off the pointer and jumps on (327280: `a0 - 29c`, to 326600). A port with one pointer for each object does not need them.

## Methods of a window (158310)
| no. | base | what |
|---|---|---|
| 0, 1 | 317b80, 3175f0 | destroy; every picture |
| 2 | empty | its number. Every window must fill this |
| 3 | 317280 = 2 | the program it belongs to: 0 none (stays open when a program leaves), 2 field, 4 battle, 5 results of a battle. Used only by `Window_CloseProgram`; the save window of the title says 2, too |
| 4 | 317970 | an order comes in; spreads it over the methods below |
| 5 | 3023e0 = 0 | **make the page**. Every window with a page must fill this. 0 = no page: with the usual method 1 the window is then deleted in its first picture (the step gives -1) |
| 6 | 3021e0 | in the base class it is 3025a0, in a battle's base class 3021e0, but both stand only while a window is being constructed; a finished window has 390120 (field), 10386c40 (title), 203e2e00 (battle), 203e2a40 (window 4) or 204005d0 (window 3): calls 5 once, writes itself into page +2a0, sets up the letter owners |
| 7-10 | 317550, 3174b0, 317330, 317290 | orders 3, 4, b, c: show, hide, come in, go out |
| 11, 12 | 3023f0, 302410 | orders 8 and 9: hold, go on |
| 13, 15, 16, 17 | 302430, 302460, 302480, 3024a0 | orders 5, 6, 3e8, 3e9: answer +14, +18, +1c, +20 to saved part + 458 |
| 14 | 302450 | order 7: new contents, a block that begins with its kind. Empty in the base; filled by windows 4, 7, 10, 16, 18, 19, 20, 21, 23, 24 and 27 |
| 18 | 3024c0 | order d: state |
| 19, 20 | 302540, 302550 | 19: order a, the big menu opens; empty in the base. Windows 8 and 21 send their bars away by page method 69 and count as gone out (+10 = -2); window 16 asks the same method, which is empty there. 20: order 2 and destructor: clears bit 2 |
| 21 | 302570 | called when the files are there: sets bit 2 |

## Methods of a page (158430)
| no. | base | what |
|---|---|---|
| 0, 1, 3 | 317dc0, 30fd80, 30fce0 | destroys menu and widgets, but frees **no** files; list: append, take out. 2 only gives 0 |
| 4, 5 | 2f6af0, 2fc290 | add a widget and build it; take it out |
| 6 | 2fc2b0 | every picture: method 6 of all widgets, then all fades |
| 7, 17-20 | 318620, 3189b0, 3188f0, 318780, 3186b0 | order again what somebody else has replaced: 7 = flat pictures, texts and packs together (NOT the pictures of method 14), 17 flat pictures, 18 pictures, 19 texts, 20 packs |
| 8-11, 12 | 2fc340.., 319240 | nobody asks them: 8 and 9 answer 1, 10 and 11 do nothing, in every page; does a texture place hold exactly this picture? |
| 13 | 319080 | need a flat picture (place, number): file 203 |
| 14 | 318e70 | need a picture (kind, number, place): file 189 + kind |
| 15, 16 | 318c40, 318a60 | need a text file (object, see "Texts"); need a pack (object) |
| 21 | 3182c0 | 1 = something is missing; orders failed ones again |
| 22 | 317d50 | free files (mask of kinds: 1, 2, 4, 8) |
| 23 | 2fb250 | its window |

Text side: questions a part or widget asks its page. Number = this + 26 in the whole table. All of them, also those that are missing below, are in `methods.txt` under table 159080.
The second and third table of a class follow the first without a gap, and the code often calls through the first pointer: widgets number at +d0 + 11, number at +e4 + 46; pause menu number at +4 + 38, number at +c + 66.

| no. | who asks | what |
|---|---|---|
| 0 | `Page_AddWidget` | **place of the flat animations** all widgets of this page use (+c of the widget) |
| 2 | icon parts | texture place of the icon sheet |
| 5 | scroll bar | its first animation; it uses n, n + 2, n + 4 |
| 4 | big picture of an item | its texture place |
| 9 | texts | palette of the letters, less 1: 1 as a rule, 0 on both maps |
| 10 | portraits | the sheet with small portraits |
| 11-26 | text parts | text files 11 to 26 of this page. Which method asks for which: see "Parts" |
| 28 | widgets | **the menu**, 0 = none |
| 30, 31, 35 | numbers, page arrows, pictures by table | look of the digits, common animations, table of icons |
| 34 | highlight | animation to start when it moves, -1 none |
| 1, 3 | 1: `Page_DigitLook` 326120 (method 30); 3: nobody | 1: place of picture 23 (hex) with the digits, 0 in the base; 3: 0 in every page |
| 6-8 | pages of the big menu | 6 how many people are in the party, 7 which of them is shown (from 0), 8 (n) number of the nth person; 0 in the base |
| 27, 29, 32, 33 | pages of the big menu, lists of people | 27 pack with the persons' files, 29 the pause menu itself (its table at +c), 32 entry 9 of that pack, 33 fixed order of a list of people (asked by the page's own number); 0 in the base |

| no. | base | what |
|---|---|---|
| 62 | 317950 | **order the files**; 0 = done, go on |
| 63 | 317d70 | 1 = still loading. The base waits for all textures of the game |
| 64 | 317820 | **own step**. 0 = go on. **Anything else ends the window:** the widgets do not run any more, the window is taken out of the list and deleted in the same picture |
| 65 | 317c60 | the window goes: free the files here |
| 66, 67 | 3174a0, 317320 | **come in** (make the widgets), **go out** (send them away). The shop's "method 40 and 41" |
| 68 | 2fc0a0 | (block) order 7 handed on by the window: new contents for an open page. Empty in the base; filled by both save pages (window 19) and by the pages of windows 4, 16, 21 and 27 |
| 69 | 2fc0b0 | order a handed on by windows 8, 16 and 21, the big menu opens in a battle: the pages of 8 and 21 send their bars away, all others are empty |
| 70 | 2fc0c0 = 1 | may the window come in now? 0 = no, it then counts as gone out (+10 = -2). Only the clock (window 26) ever says no |
| 71-76 | 326630.. | the real methods behind the thunks of text side 0, 1, 4, 28 (= +2a4), 5, 30 |

## Methods of a widget (158bd0) and its relatives
| no. | base | what |
|---|---|---|
| 0 | 3219a0 | takes everything apart and signs off from the page |
| 1 | 321020 | (list of parts, n) builds it from animation n. 0 = file not there, no drawing layer free, or built already |
| 2 | 326800 | leave. The base deletes **at once** |
| 3 | 2f6970 = 0 | its kind. A new widget waits, unseen, until older ones of the same kind are gone |
| 4 | 2f6ba0 | build; called once by `Page_AddWidget`. Here one calls method 1, 5 and `Widget_Animate` |
| 5 | 320d80 | write the texts; the base only lets go of the letters |
| 6 | 320960 | every picture: next animation of the queue, redraw, delete when bit 1 is set |
| 7, 8 | 320cd0, 320c00 | redraw all parts; show or hide them |

With callbacks (158a10). (x) = the menu calls it.

| no. | base | when |
|---|---|---|
| 11-32 | 2f7900.. | sounds, see below |
| 33 | 31d090 | enter the lines into the menu. The base only looks for the entry +d4 (31dd00) |
| 34 | 2f7940 | (on) listens or not: +d8 |
| 35 | 31da30 | own step, only while +d8 is on and bit 3 is off |
| 36 | 2fcdb0 | the part the scroll bar stands beside; base: part 2 |
| 37 (x) | 2fcde0 | the hand has arrived at the entry |
| 38, 39 (x) | 2fcdf0, 2fce00 | an entry was added, was removed |
| 40, 41 (x) | 2fce10, 2fce20 | the hand leaves for (entry); comes from (entry) to (entry) |
| 42 (x) | 2fce30 = 1 | (from, to) may the hand go there? |
| 43 (x) | 31c6c0 | **buttons**: (entry, repeating, fresh). The base: circle calls method 34 with 0 |

List (158910): 41 is `MenuList_EntryChosen` (31d8e0). 46-51 = scroll methods 0-5: busy, down, up, page back (L2), page on (R2), afterwards.
They are thunks to 57 busy, 52 down, 53 up, 54 L2, 55 R2, 56 after every movement (one line or a page): animation +fc, method 33, method 5. 58 (entry) = the choice has changed, 59 (entry) = write the line that came in. A list of one's own fills 33, 43, 58 and 59.

What a movement does. Entries count from 0, F = first entry shown (+e8), N = entries (+ec), L = lines (+f0):

| button | case | what happens |
|---|---|---|
| down on the last line | F + L below N | F + 1, animation +f4 lined up, 58 and 59 with entry F + L - 1. The hand stays. 59 writes it into a spare line behind the L usual ones, which the animation brings into view; method 56 writes all lines when the animation is over |
| | at the end, fresh press only | F = 0, the hand goes to the first line in 6/60 s, 58 with entry 0. No animation; the lines are written by 56 when the hand has arrived |
| up on the first line | F above 0 | F - 1, animation +f8, 58 and 59 with entry F |
| | at the start, fresh press only | F = N - L, hand to the last line in 6/60 s, 58 with entry N - 1 |
| R2 | F below N - L | F + L, at most N - L; the hand stays on its line, 58 with the entry now there, method 5 at once |
| | last page, hand not on the last line | hand to the last line, 58 with N - 1 |
| | last page, last line, fresh press only | F = 0, hand to the first line, 58 with 0, method 5 |
| L2 | | the same the other way round |

While 57 says busy (an animation runs or waits) nothing happens. A list that fits on the page (N not above L) has no scroll object: its first and last entry are neighbours, and its own method 43 calls 54 and 55 for L2 and R2.

Menu (158b30): 33 where the hand stands (31fc40), 34 nothing (free hand: who gets the buttons), 35 go to an entry in a time (31f970), 36 put the hand there (31f860). `MenuFree` (1587f0) has a hand that moves freely, for the maps.

## Life of a window
1. `Window_Tell(windows, n, 1, value)` (301200). `Window_Open` (301440) makes the object, but only if its program is there (302150) and it is not open yet.
2. Step 1, `Window_StepMake` (3178c0): method 6 makes the page, then page 62 orders the files. While 62 is not 0 it is asked again every picture. No page = -1, the window is deleted.
3. Step 2, `Window_StepLoad` (317830): waits for page 63 = 0. Sets bit 0, calls method 21.
4. Step 3, `Window_StepRun` (3177c0): page 64, and if that gives 0, page 6. So every picture until order 2 comes, the program leaves, or page 64 gives something else than 0: then `World_Update` (2c4be0) deletes the window at once.
5. Order b: `Window_ComeIn` (317330) calls page 66. **The usual page makes its widgets only there, so nothing is seen before.** If it comes too early, +10 becomes 1 and `Window_Update` repeats it. Before that an answer +14 of -1 becomes 0, also when the window is in already; not when page method 70 refuses (then +10 = -2, only the clock does that).
6. The page puts its answer into +14. The caller asks with order 5.
7. Order c: `Window_GoOut` (317290) calls page 67. Order 2: method 20, taken out of the list, deleted. The destructor (317b80) calls page 65, then method 20 a second time, then deletes the page.

The step is a pointer to a method at +28 (values at 3515f8, 351608, 351618). Starting values of all fields of window, page, widget, list and menu: [fields.md](fields.md), sections 16 to 19; those of single pages and widgets: `class-fields.txt` and `objects.txt`.
A page can close its own window: page 64 gives something else than 0 (windows 2, 4, 10, 20 and 24 do). The others stay open until somebody gives order 2. When only the menu and its trail are left in the list (without a menu: nothing), `Window_Update` sets +14 to -1; the caller must have read the answer before.
When a program leaves, `Window_CloseProgram` (301380) closes all windows whose method 3 names it.

## Flat animations: `PAF1`
The player is the object at 37fe50 (`Animations_Construct`, 30b030): +18 how many places (42 seen), +1c files of 20 bytes, +14 bit 31 = all stands still.
A place holds a pack ("Kods"). Entry n is animation n. The **key** of an entry is how far the widget moves in x when the picture is wide (30acd0).
With 16:9 on, animation n + 1 is taken instead of n when it exists (320e60). So most numbers in the code are even.

| at | what |
|---|---|
| 0 | `PAF1` |
| 4 | bits 14-15 at the end: 0 stop, 1 from the start, 2 back and forth; bit 13 backwards |
| 8 | length in 1/60 s |
| a | **number of sprites** |
| c | way from the first key to the last, in words of 4 bytes; for playing backwards (`Animation_Rewind`) |
| 6, e | not read by the player; 0 in all files seen |
| 10 | first key |

A key: +0 time (2 bytes), +2 number of changes (2), +4 way back to the key before, +8 way to the next (both in words, 0 = none), from +c on the changes.
A change: +0 sprite (2 bytes), +4 mask, then values. The mask has 2 bits for each kind (kind 0 lowest): 0 no, 1 set, 2 add. The values follow in the order of the kinds.

| kind | words | what |
|---|---|---|
| 0 | 2 | flags: value, mask. 80000000 = not seen |
| 1, 2 | 1 | order of drawing; x, y (+14, +16). When set (1), the place of the animation is added; when added (2), it is not |
| 3, 4, 5 | 1 | u, v in the texture; middle for turning; width, height |
| 6 | 2 | scale x, y (floats) |
| 7, 10 | 1, 4 | colour of all four corners at once; of each corner. 80 = full |
| 8 | 1 | texture: 0-7 place, counted from the texture place the animation was started with (ff = stay), 8-15 pixel format of the GS (PSM; ff = as in the file), 16 use the opacity of the texture (TCC), 17-18 mode (TFX), 20- palette, counted from the first one of the picture. Bit numbers decimal |
| 9 | 1 | turn (float) |
| 11, 12 | 1 | blending: +44 = low byte of the ALPHA register (44 = usual), +45 = its fixed value; two bits for the filter (+46: bit 0 when enlarged, bit 1 when made smaller) |

Checked: all 782 animations that were loaded in four saved memory images could be read to the end this way. `Animation_Step` (3083f0) is the reader.

`Widget_Build` makes as many sprites and parts as +a says. **Sprite k of the file = sprite k of the widget = part k + 1.** Nothing is looked up by name.
So all animations of one widget must mean the same thing by the same number. Texts have a sprite, too: it gives place, size, scale and colour, and stays unseen.
Each part has a layer of its own (`Draw_Layer`, 30b630) in the drawing object 37fe48; the order comes from the sprite (+10).

| function | what |
|---|---|
| `Widget_Animate` 3205d0 (w, n, wait, slot) | wait 1 = line up behind the running one (7 at most; when the line is full it starts at once), slot -1 = first free of the 16, looked for from place +9c on. Answer: the place, -1 = put in line or not started |
| `Widget_LeaveWith` 320410 (w, n) | stops all, plays n if the widget is shown, **and marks the widget for deletion**. For leaving |
| `Widget_StopAnimations` 320490 (w, mask) | -1 = all, and empties the queue |
| `Widget_IsAnimating` 320360 | mask of running ones. Most code also asks whether +94 differs from +98 |

Usual habit: coming in n, resting n + 2, going out n + 4.

Order in one round: first `Animations_Update` (30ae70) moves all running animations on (it belongs to the flat drawing, which comes before the world), then the story scripts, then the windows in the order in which they were opened, then `Message_Update` (2eb2f0: buttons, end of the message), the portraits, the letters of all texts (`Text_Draw`, 2b8d30) and last the fades. So a button pressed counts for the letters of the same picture. A window opened by a script gets its first step in the same round.
An animation shows its time 0 in the picture in which it is started. One of length L is over L/60 s later, and in that same round the widget starts the next one of its queue, so there is no picture between them. A widget marked with bit 1 is deleted in the round in which its last animation is over.

## Parts
The list for method 1 has 2 bytes a part: number, kind. It ends with number 0. Parts that are not in it become plain ones. Bit 7 of the kind adds a fade (31cf00).

| kind | table | size | what | methods it fills |
|---|---|---|---|---|
| other | 158fc0 | 18 | plain: the sprite as the file says | 0-4 |
| 2 | 158f00 | 18 | picture loaded later; part 1 with it keeps the widget unseen until the picture is there | 0-2 |
| 4 | 158e40 | 40 | text | 0-35 without 8 |
| 5 | 158d80 | 28 | number | 0-4, 37-39, 45 (place the digits) |
| 6 | 158cc0 | 24 | highlight | 0, 2, 40-43 |
| 7 | 158c00 | 1c | bar | 0, 44 |

Methods of all parts: 0 destroy, 1 take a sprite, 2 draw, 3 show, 4 width, 36 what it shows (+14).
What a kind does not fill is empty in every table, so a text method called on a plain part does nothing instead of crashing. `Widget_Part` gives a shared empty part for a number that is not there.
Methods to write with. Texts take (owner, .., colour); colour -1 = as the sprite, 80808080 = each letter keeps its own.

| no. | what |
|---|---|
| 5 | (text file, owner, line, colour): all others end here or in 6, except 10 (name of a thing) and 16 (name of a person), which build the letters themselves |
| 6, 7 | string of the program (Shift-JIS); number as text |
| 9-12 | item: name or explanation, name from table 6, both with icon |
| 15 | line of the page's file 11: **the usual one** |
| 13, 14, 17, 18, 19, 20, 25, 26 | files 11, 13, 14, 17, 18, 18, 23, 24: by key, in groups or plain |
| 16 | name of a person |
| 21-24, 33-35 | line n - 1 of file 19, 20, 21, 22; line n of file 15, 16, 26. 0 clears |
| 27-32 | right, middle, question marks (as many as the text has letters, 20 at most), line spacing, sprite of letter n, clear |
| 37-39 | number (value, digits, colour); "a / b"; clear |
| 40-43, 44 | highlight: lay on a part, keep (set, ask), allow; bar (value, highest) |

Icons and portraits are plain functions on a part: 325a70 tile, 325b40 item, 325830 person.
`Widget_PartSprite` (325ec0) gives the sprite of a part.

## Texts
A text file is a small object with virtual methods: 1 = place 0-3 in the message object 37fe80, 2 = number of the file. `Page_NeedText` orders it.
`part->method 15(owner, line, colour)` asks text side 11 for that object and calls method 5.
The **owner** is a number for letters. Drawn letters are shared; each remembers up to five owners. `Widget_LetterOwner(w, 0..3)` (320f20) takes a free number from the page, from 30 on, and keeps it at +a4.
`Widget_ReleaseLetters` (320d80) gives them back. A page of the base class (3025a0), of the field (390120) and of the title (10386c40) has 8 numbers, a page of a battle 24 (3021e0, 203e2e00), that of window 4 nine from 48 on (203e2a40). One text part or all parts of a widget can use the same.
Method 5 of a widget therefore always begins with `Widget_ReleaseLetters`.
Size of the letters = scale of the sprite. Place, order and transparency follow the sprite in every picture (324ff0).

**Where a letter stands.** x of command 4 is the left edge, **y is the lower edge**: a letter is drawn from y - height to y. Height and width of its square are 32 dots x size / 1000h. The pen goes on by the width of the letter from the table x size / 1000h, a space by 12 dots x size / 1000h, each cut to whole dots; there is no gap between letters. A new line (10) goes back to the x of the last command 4 and down by the height of the square (32 dots at size 1000h). The shadow lies 3 dots right and down whatever the size. When the game centres a line itself, x = -(sum of these widths / 2, rounded down).

**When a letter comes.** The first page starts with size 1000h, colour 80a0a0a0h, no shadow, place 0 0 and letter time 800h (8/60 s); every later page takes over what the page before had. A new page begins with one whole letter time already saved up and is drawn from the next picture on. So the first page of a message, whose 7.0 sets a shorter time than 800h, shows several letters at once in its first picture: with 200h at 60 pictures a second four letters or spaces, then one in every second picture. A later page with 200h shows one in its first picture. Commands cost no time, but they too are only read once a whole letter time is saved up: a 15.0 behind the last letter begins one letter time after that letter. The rest (X, waiting, voice) stands in functions.txt at `Text_Draw`, `Message_Update` and `MessageCmd_Wait`.

## The hand and the pad
Fields of the menu: +d4 32 entries of 1c bytes, +454 how many, +458 chosen, +464 time left, +468 +46c hand, +470 locked, +471 deaf, +474 scroll object, +478 +47c first and last line, +480 list is moving, +482 to +486 pad, +488 idle object, +490 trail.
An entry: +0 widget, +4 part, +8 up, +c down, +10 left, +14 right, +18 number for the widget (-1 none).
`Menu_Clear`, `Menu_AddEntry(menu, w, part, number)` (31fd10), link the neighbours by hand, `Widget_FindFocus(w)` (31dd00), which goes to the entry with number w+d4.
For a list longer than its lines: `Menu_SetScrollList(menu, w + e4, first, last)` (31fdc0).

What `Menu_Update` (31eca0) does in every picture:
1. The hand's own animation. If the chosen part has moved, the hand follows.
2. While it travels (6 steps of 1/60 second) no buttons are read. At the end: method 37. The entry is chosen (+458, methods 40 and 41) at the start of the way, not at its end. The way is eased: with t from 0 to 1 the hand is at start + (goal - start) x t x t x (3 - 2t) (curves with slope 0 at both ends). A button pressed on the way is lost, nothing keeps it. The picture in which the hand arrives reads no buttons either; the next one does. With a direction held at 60 pictures a second the hand therefore sets off in picture 0, 13, 21, 29 and so on, every 8.
3. Pad: 37fd78 held, 37fd9c repeating, 37fd9e fresh. At 60 pictures a second a held button repeats in the 13th picture after the press and then every 4th: `Pad_Read` counts 12 and 3 down first and fires one picture later. Any change of the held buttons (one more, one less) sets the 12 back to the start, but not the rest of the 3, so a first repeat can come up to 3 pictures later. A fresh press of any button but the four directions switches off the direction buttons for that picture. X does not count while the hand is outside the picture (320 to each side of the middle, 427 with 16:9, 240 up and down).
4. With a scroll object: up on the first line, down on the last, L2, R2. First method 43, then the scroll object, and sound method 3 if it moved. Only one of the four counts, looked at in this order, and only while the list listens (+d8) and the menu is not locked (+470). All four go by the repeating word. If the scroll object moved something, +480 is 1: from then on neither method 43 nor a direction is called, the hand stays on its line and the highlight is off. In each picture without a travelling hand the menu asks scroll method 0; once that says 0 it calls scroll method 5 (animation +fc, entries, texts anew), clears +480 and reads the buttons again in the same picture. Entering the lines anew empties the menu first (`Menu_Clear` sets the chosen entry +458 to 0), so the menu keeps the chosen entry before the call and puts it back afterwards. The hand stays on its line without a new way; a port that forgets this has no chosen line after every scroll.
5. Else method 43 gets everything. **If it has changed the choice, the directions are skipped.** It is called only in pictures in which the repeating or the fresh word is not 0, and also with buttons it does not know.
6. A direction with a neighbour: 42 asks, then 35 goes: 40 of the old widget, 41 of the new, sound method 3. Looked at in the order up, down, left, right; the first one that is held and has a neighbour counts, even if 42 then says no.
7. The highlight is laid on the part, or taken away while something moves.

Steps 4 to 6 only if the widget has no bit 1. +470 locks movement, but method 43 still comes. +471 cuts off everything.
Buttons: 10 up, 20 right, 40 down, 80 left, 100 L2, 200 R2, 400 L1, 800 R1, 1000 triangle, 2000 circle, 4000 X, 8000 square. The left stick counts as direction buttons while 37fdd0 is 1; a page sets it when it comes in and puts the old value back when it goes out (`Shop_EnterPage` 2fb7b0). See 37fdc8 to 37fdd0 in `globals.txt` and [fields.md](fields.md), 22.
Test X and circle in the **fresh** word (third argument), counting up and down in the repeating one.
Sounds: `(w+d0)->method n`. 0 chosen (sound 1), 1 back (2), 2 not possible (3), 3 move (0), 17 trade or change (f). The rest: `WindowSound_Slot4` to `21`.
The menu calls only method 3. All others are called by the widget itself.

## A page from beginning to end: window 23
A plate with a person's name and one sentence. Field program, all addresses proven.

| step | function | what happens |
|---|---|---|
| open, order 7 | 301440 case 23, 393c00 (14) | 44 bytes, table 15a790; block of kind 16 (hex): person to +3c |
| page | 391930 (5) | 2b8 bytes, tables 15a640 and 15a6a8. +2a8 widget, +2ac state, +2b4 text file object 159d90 |
| text side | 38db10, 393b50 | 0 gives place e; 11 gives page + 2b4, whose methods give place 1 and file 7 |
| files | 3918e0 (62), 391890 (63) | answer -1; needs the text file, picture 1f in place e, flat picture 8 in place e (38d420). Waits by page method 21; then answer 0 |
| order b | 3916b0 (66) | makes the widget (dc bytes, table 15a5a0), adds it by method 4, state 1 |
| build | 391560 (widget 4) | method 1 with (list 3b52d8, animation 1a4); centre; method 5; `Widget_Animate(w, 1a6, 1, -1)`; sound method 16; method 35 with 1 |
| write | 3914a0 (widget 5) | part 3, method 16: name of the person; part 4, method 15: line 3e |
| step | 391750 (64) | calls widget 33 (391390): X held down (37fd78, not the fresh word) or 600/60 seconds (decimal: 10 s) end it, method 35 with 0. Both count only once nothing on the plate moves any more. Then state 1: animation 1a8; state 2: bit 1 of +b8, window +14 = 1 |
| gone | 320960 | the widget deletes itself; the page is empty; +14 becomes -1 |

The list at 3b52d8 is `01 02 02 02 03 04 04 04 00`: parts 1 and 2 pictures, 3 and 4 texts.
Centring (391210) shows how to move a text: take the widths by method 4, change +14 of the sprite, set bit 0 of +2, call part method 2.
This widget has no menu. It comes from the plain widget and has methods 33 to 35 of its own, which are **not** the callbacks above.
With a choice, look at "You sure?" (399cb0, 399b30, 399a20, table 15bdd0): build, +d4 = 1, method 33 fills two entries (parts 7 and 8), 43 writes the answer 1 or 2 to +e4 and calls 34 with 0. The owner looks at +d8 every picture (39a320) and calls method 2.

## A page of one's own
1. A window class: fill 2, 3, 5, and 14 if it takes values. The number needs a case in `Window_Open`; 11 is not used.
2. A page class: text side 0 and 11; 62, 63, 64, 65, 66, 67. In the field start from 38d690, else from 317eb0.
3. A widget: 2, 4, 5; with a choice also 33 and 43. Leave with `Widget_LeaveWith`.
4. If there is a choice: a menu at +2a4, made before the widget (38d4b0). Lines need a `PAF1` with a sprite for each part, or the use of an existing one.
5. Texts: a line in a text file ([texts.md](texts.md)).

To draw pages with another system, two places are enough. The rest of the game sees only the answers +14 to +20 of the window.
* **The meaning:** page list, table address of each widget, part method 5 and 37 (file, line, value), menu +458, list +e8. No picture is needed.
* **The picture:** the sprites. 50 bytes each at +c0; x and y have 0, 0 in the middle. Everything is ready there after page method 6.

## Pitfalls
* Do not use a widget after `Widget_LeaveWith` or bit 1: it deletes itself in one of the next pictures. Clear your pointer.
* Page method 0 frees no files. Forgetting 65 leaves places taken; `Page_FreeFiles` (318080) frees only what is still this page's own.
* Places are shared by all windows. Another window can replace your picture. Bit 2 of the window makes `Window_Update` look for that every picture (not while the window is held or its answer +14 is -1) and order it again (flat pictures, texts and packs; pictures of method 14 are looked at only when the window comes in); until then the page stands still.
* `Widget_Build` fails silently (0) if the file is not there or no drawing layer is free. Method 4 is not called again. Wait in 63.
* `Page_NeedFlatPicture` and the others have room for 51 files and do not check it. A menu takes 32 entries, then `Menu_AddEntry` gives 0.
* If all owner numbers are taken, `Widget_LetterOwner` gives -1. Such letters belong to nobody and can be thrown out (likely).
* `Window_MakePage` of the windows of a battle (3021e0, 203e2e00, window 4: 203e2a40, window 3: 204005d0) clears the owner numbers at **every** call, and order b calls it. The base class (3025a0) and the field's own version (390120) do not.
* When a widget with callbacks is deleted and any entry is its own, `Menu_DropWidget` (31fdf0) empties the **whole** menu. Enter the other lines again (method 33).
* Times count with the length of the picture (37f330). A port with more pictures per second must scale that, not the animations.
