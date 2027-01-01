# Texts: what people say, and every word in the menus

    python tools/py/texts.py ISO room:31                       # all lines of a room
    python tools/py/texts.py ISO -find "fire dragon"           # looks through the whole disc
    python tools/py/texts.py ISO -rooms                        # number and name of every room (docs/rooms.csv)
    python tools/py/texts.py ISO room:31 -set 6 0 "New name" OUT   # writes the changed text file

For a translation, for a port, or just to find a scene by what is said in it.

## Where they are

| place | what |
|---|---|
| each room's file, piece 6 | line 0 = **name of the room**, then what is said there |
| bundles ([disc.md](disc.md)), part 7, piece 1 | what is said in one event |
| file 186 | the same for events that belong to no room |
| file 204 | menus: item texts, questions, people's stories |
| file 206, pack 2 | the fight and its results: captions, commands, links, abilities, item explanations. `texts.py` shows it as room 0 |
| basic table 6 | names of things, 42 bytes each |
| the program | only developers' texts, Shift-JIS (`Text_Show`) |

A text on the screen always comes from a file. Nothing in the program has to change for another language, as long as the letters exist.

## The file, `RMF1`

| at | what |
|---|---|
| 4 | version, 206. The game refuses anything below 200 |
| 8 | size of the pictures of the file's own letters, 0 = none |
| c | where these begin |
| 10 | number of lines |
| 14 | where their widths begin |
| 18 | where each line begins |

A line: number of letters, number of speakers, then for each speaker person and copy (2 x 2 bytes), then the text. The number of letters counts neither spaces nor commands. It says how much room to take, so it has to be right.

## Letters

Two bytes. If the first is **16 or more, it is a letter**, below that a command.

    n = first - 16 + (second & 3f) * 240        which letter
    second >> 6                                 0 usual, 1 second set (Japanese), 2 the file's own, 3 a small set of signs with a palette of its own (file 26, piece 0, 32 pictures)

Which letter that is stands in file 26, piece 10 (304 letters) and 11 (121), as Shift-JIS. The usual set has the Latin letters, digits, signs and all kana. **Accents are missing**: a translation needs own letters in the file (32 x 32 dots, 4 bits, 512 bytes each) or a changed file 26. Quick rule for reading memory: capitals = ASCII + 22h, small = + 1ch, digits = + 29h.

## Commands

First byte: which one. Second: low 4 bits a variant, high 4 bits how many words of 2 bytes follow. In the tables below the command is decimal, the variant behind the point hex. So an unknown command can always be skipped.

| command | what |
|---|---|
| 0 | end |
| 1 | space |
| 2.0, 2.1 | colour of the letters, of their shadow |
| 3.0 | size (width, height), 1000h = 32 dots; 3.1 multiplies the size there is |
| 4.0, 4.1 | place, absolute or from here |
| 5 | which pictures and widths the letters have: 5.1 = the usual ones (file 26, pieces 2, 3, widths 22, 23), with a shadow 3 dots right and down; 5.0 = without shadow, but the sets 0 and 1 then take the pictures of the file's own letters and of piece 0; 5.2 = pieces 4, 5, which the disc does not have. The disc only uses 5.1 |
| 7 | time for each letter, 100h = one step; 0 = all at once |
| 9.0, 9.1 | keep and take back what the bits of the word say: 1 colour, 2 colour of the shadow, 4 x, 8 y, 10h and 20h width and height, 40h kind of letters, 80h time |
| 10 | new line |

These nine belong to every text (`Text_Draw`). The next ones only to messages (table at 380c00). *k* is the speaker, from 1.

| command | what |
|---|---|
| 14.0 k | **k speaks now**: mouth, and its live portrait |
| 14.1 k | only the portrait; low byte of the second word: 0 takes it away, 1 shows it on the side worked out before, 2 in place 0, 3 in place 1 |
| 14.4 k v | face: how the speaker looks |
| 14.5 k | mouth of k: second word bit 0 = 0 holds it still, 1 lets it move again |
| 14.7 k n | affection of the speaker: set to n, or n added (0 to 255); the result stays between -1000 and 1000. **Never used** |
| 14.2, 14.3 | nothing |
| 14.6 k | speed of the mouth (read) |
| 14.a, 14.c k | how the eyes move, and their picture (read) |
| 14.d k v | how long the portrait stays |
| 14.e k .. | plate with the name; third word = height, 76h for one line, 60h for two |
| 15.0 t f | **waits**: t steps, ffff = no end. f 1 = a button goes on, 2 = the end of the voice goes on |
| 15.2 t n .. | choice of n, with a hand at n places |
| 15.4 t n | choice of n, each in its own box; the texts follow. n + 80h = can be left. t = time to decide, 0 and ffff = no end. When it runs out the answer is 0 |
| 15.3 | 1 = the button does not make the text faster any more, 0 = it does again |
| 15.5 .. n | **new page**: clears the old one and takes room for n letters. First word with bit 0 or 1 set: the game counts letters and spaces of the page itself (added to n) and writes the x of every 4.0 itself, so that each line is centred |
| 15.6 what n | puts in a name: 0 person, 1 number, 2 thing. what + 100h = n is a saved variable |
| 15.7 c .. | goes on at another place if a condition is true ([story-scripts.md](story-scripts.md)). **Never used** |
| 15.8 s n | sound; **1f = voice**, line n of the scene's voices |

A page of speech always looks like this:

    {15.5 page}{14.0 speaker}{2.0}{2.1}{3.0}{5.1}{7.0}{4.0 place}{15.8 voice}{14.e plate}Hey!{15.0 wait}

**Lines are centred by hand.** 4.0 holds minus half the width of the line. Whoever changes a text has to work it out again; `-set` does. Or write 2 as the first word of 15.5: then the game works out the places itself.

The answer of a choice is in the message object at +110: 1 for the first line, 0 = left or time over.

## For a port or a translation

* Commands are few and always tell their length: a small reader is enough. The only ones that change anything outside the text are 14.x and 15.8.
* **A text can be on the disc twice**, in the room and in a bundle. Look with `-find` first.
* Voices go by number. A changed text does not move them, but a longer text may still be running when the voice ends.
* The engine takes changed texts from a folder: `mods/<mod>/texts/*.txt`, radiata-godot docs/modding.md (`player_texts.cpp`).

## How sure this is

* All 2,293 text files of the disc were taken apart and put together again: **2,235 came out the same, byte for byte**, with 30,210 lines. In 30,140 the number of letters is right. The rest are nearly all older files (versions 201-205) in unused rooms.
* 21,820 pages, every one built as above.
* Centring worked out from the widths: exact in 306 of 337 lines looked at.
* Commands: read in the code. Marked "likely": seen only by what they call.
* **A changed file has not been tried in the running game.** Not known: 6 (its value goes to message +114; who reads that was not found).
