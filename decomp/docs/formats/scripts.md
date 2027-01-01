# Texts and scripts

Numbers, sizes and words: [README](README.md). Reader: `tools/formats/scripts.py`.

## RMF1: texts

2,038 different files, 3,036 with copies (decimal).
Used for: each room (piece 6), events (part 7 of a bundle, files 186 and 187), menus (204). Asked for by Message_OrderText (2ec990), taken by Message_TakeFile (2ec790), a line is found by Message_FindLine (2eb180), drawn by Text_Draw (2b8d30).

| place | type | name | meaning |
|---|---|---|---|
| 0 | 4 letters | mark | `RMF1` |
| 4 | u32 | version | 206 (decimal; 201-205 in 16 old files) |
| 8 | u32 | own_letters_size | bytes of the file's own letters, 512 (decimal) for each; 0 = none |
| c | u32 | own_letters | where they begin; without own letters the length of the file |
| 10 | u32 | line_count | how many lines |
| 14 | u32 | own_widths | = `own_letters` + `own_letters_size`; one byte for each own letter |
| 18 | u32 x line_count | lines | where each line begins; 0 or ffffffff = no such line |

A line, always at a multiple of 4:

| place | type | meaning |
|---|---|---|
| 0 | u32 | number of letters, without spaces and commands; with a choice those of all its texts together |
| 4 | u32 | number of speakers, n |
| 8 | n x (u16, u16) | person, copy |
| 8 + 4n | 2 bytes each | letters and commands ([texts.md](../texts.md)) |

* A letter has a first byte of 10 hex or more. A command has a lower first byte; the high half of its second byte says how many words of 2 bytes follow. Command 0 ends the text.
* **A line can have more than one end.** Behind command 15.4 (decimal: first byte 0f hex, low half of the second byte 4; choice in boxes; second word = how many, without bit 7) stand that many texts, each with its own command 0. A reader that stops at the first end loses the answers. About 150 files have such lines.
* Own letters: 32 x 32 points, 4 bits each, first point in the low half. Letter n lies at `own_letters` + 200 n. In the text they have 2 in the top two bits of the second byte.
* Filler up to a multiple of 4 is 0.
* **Old form:** 16 files of version 201-205 and two of 206 (files 1201 and 2615) have no word `own_widths`. Their list of lines begins at 14 already. Test: the word at 14 is not `own_letters` + `own_letters_size`. The program reads only the new form.
* Room 962 has a second text behind the end of its last line. Nobody reads it.
* In one file (1815, decimal) 652 zeros follow behind the place `own_letters` names, though it has no own letters.

## EVD: scripts of the story

**Where:** rooms, persons (parts 0-3 and 7), bundles, files 184 to 187. 16,845 different scripts, 65,686 with copies (decimal; 65,981 when the 295 places of file 185 that point to the same script as the next one count too).

**Who:** `Script_Start` 2c6390 starts it, `Script_Run` 2c5990 carries it out, table of functions 37fef0. A picture of time runs the commands until one waits.

| at | type | name | meaning |
|---|---|---|---|
| 0 | 4 bytes | letters | `EVD`, then 1 = version |
| 4 | u32 | how it starts | bit 0: its first part runs inside the call that starts it. Bits 1-2: only once at a time: 0 no rule, 1 the same script, 2 any running script of this actor, whatever its kind and number, 3 the same script of this actor. Scripts that are put off do not count. When it is started for nobody (person 0), "this actor" means anybody. Bit 3: a script of an actor (kind 2) does not stop together with its actor. One script has it |
| 8 | u32 | labels | place of the table of labels **in words** of 4 bytes, 0 = no table |
| c | commands | | up to the table of labels |

**A command** is one word, then its arguments:

| bits | meaning |
|---|---|
| 0-7 | number of the command |
| 8-15 | how many words of arguments follow; from number f0 on there are none and the bits mean something else |
| 16-23 | bits for the command, called b in [story-commands.md](../story-commands.md); bit 0 mostly: the first argument is a person |
| 24-30 | not read. 0, but 23 commands (all 59) have bit 24 |
| 31 | 1 = go on with the next command in the same picture |

The numbers of the commands and their arguments: [story-commands.md](../story-commands.md).

- Command 0 ends the script. A script without a table of labels has no length anywhere: it ends at the first command 0 that no jump goes past.
- Command 2 jumps. Bits 0-23 of its first word: distance in words, with sign, counted from the word behind the whole command, that is behind the two more words if there is a condition. Top byte: a condition, 0 = always; with one there are two more words.
- Command f0 is a label and does nothing. Bits 8-27 value, 28-30 kind (kind 2: value = part of the script that is over, in 1/100 percent). What the other kinds are for (0, 1, 3 and 7): [story-scripts.md](../story-scripts.md), "Labels".
- Command 8f, kind 0 (kind = bits 5 to 7 of b), carries text in Shift-JIS, ended by 0, filled up to a word.
- **Table of labels:** one word whose lower half is the count, then for each label its place in words. Every place points at an f0. They stand in order.

**Traps**
- Always go on by the count in the word, never by what the function has read. The two differ: 21,304 bytes of arguments stand behind those the function reads.
- 607 commands have fewer words than their function reads (23: 534 times, 24: 68, 55: 3, 37: 2). The function then reads into the next command. The original does the same. A port that checks the length has to give back the words that follow.
- 295 scripts have commands behind the end which nothing jumps to: 6,512 bytes of command words, 19,200 with their arguments. Leave them out. In 1,127 scripts commands before the end cannot be reached either, neither by a jump nor by a label: 36,137 commands, 493,944 bytes. They have to be stepped over by their counts.
- Places and jumps count words, other files count bytes.
- The file is not changed after loading, and several actors run the same file at once: keep the running place, the variables and the waiting time outside.

## 1bcb: scripts of the fighters

**Where:** part 8 of a person, and bundles. 109 different scripts, 1,401 with copies (decimal). **Who:** `ScriptBrain_Load` 203a1850, `BattleScript_Prepare` 203d7cd0 (checks it and builds a tree of modes), `BattleScript_Run` 203d8e60 (runs one block).

| at | type | name | meaning |
|---|---|---|---|
| 0 | 4 bytes | letters | `1bcb` |
| 4 | u32 | version | 116 in the upper 24 bits; the lowest byte is not looked at |
| 8 | u16 | marks | bit 0: a script that chooses scripts, `BattleScript_Prepare` refuses it. Bit 1: 8 bytes stand before every instruction and are passed over |
| a | u16 | modes | how many modes |
| c | u32 | | 0 |
| 10 | u32 | every picture | block that runs in each picture |
| 14 | u32 | start | block at each start |
| 18 | u32 | load | block once after loading |
| 1c, 20, 24, 28 | u32 | events | target lost; order of the leader changed; other set of motions; lying |
| 2c | u32 | unused | kept, never run |
| 30 | u32 | hit | was hit |
| 34, 38 | u32 | choices | which command, which link |
| 3c | u32 | | 0 |
| 40 | 10 each | modes | u16 0, u16 count of states, place of the states, block on entry, block every picture |

- **State**, 14 bytes: u16 0, u16 count of steps, place of the list of steps, block on entry, block every picture, block on leaving.
- **List of steps:** one place (u32) of a block for each step.
- A place 0 = there is no such block. All places count from the start of the file.
- 24 (other set of motions), 2c (unused) and 30 (was hit) are 0 in every script of the disc, and so are the marks at 8.

**Instruction**

| at | type | meaning |
|---|---|---|
| 0 | u16 | number, [battle-scripts.md](../battle-scripts.md) |
| 2 | u8 | bits 0-6 how many words of arguments, bit 7: a word with 16 more marks follows |
| 3 | u8 | marks, two bits for each argument that may be a constant or a variable: lower = a constant (else a variable), upper = a float (for a constant). Words that are always a plain number or always a variable are not counted ([battle-scripts.md](../battle-scripts.md)). 1009: bit 2 = "not" |
| 4 | u32 each | (more marks, then) arguments. Variable: u8 kind, u8 number, u8 bit (ff = the whole), u8 0 |

- A block ends at instructions 0 to 5 and d. 1009 jumps; its first argument is a place in the file, not a distance.
- **Trap:** blocks have no length. To find all bytes one has to walk every block and every jump. 35,616 bytes are instructions that nothing leads to; they are whole instructions and can be stepped over. Besides, 4,573 times an instruction 0 (4 bytes of 0) stands behind one that has already ended its block.
- **Trap:** the block "load" runs inside the call that prepares the script.
- **Trap:** a number is cut to a whole number, not rounded.
