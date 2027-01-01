# What this decompilation can teach the next one

For anybody who starts on another PlayStation 2 game, above all one built with Metrowerks CodeWarrior (MWCC).
The details are in `README.md` and `hand-match.md`; this page says what to do in which order and what cost us time.

Where we ended: 10,428 of 10,601 functions byte for byte (95.6 % of the bytes), 41 of the remaining 173 proven equal by other
means (`equivalent/`), the other 132 are no C: hand-written assembly, pieces of functions and a few data records.

## 1. Before the first function

1. **Find out which compiler it was.** Read the `.comment` section of the ELF; ours names MW MIPS C 2.4.1.01. Then match a
   dozen small functions with every build you can get. The stamp is not the whole truth: the build that fits best here
   is 3.0b38, which stamps something else, and the game's own build is not public.
2. **Settle the flags by counting.** One flag at a time over all easy functions, count exact matches, keep the winner.
   Ours: `-O4,p`, no small data (`-sdatathreshold 0`), loop rotation off, tail calls off, exceptions and RTTI off. These are only the starting point: the game itself was
   compiled with C++ exceptions ON (it shows in few functions, see 3), 613 of our source files need loop rotation ON and more than 400 another optimiser switch changed (`#pragma`), so test each flag per function as well, not only on the total.
3. **Get the list of functions right.** Everything else stands on it. Faults we found in an automatic list:
   - functions above 8,192 bytes cut into pieces;
   - tables and vector unit code counted as functions;
   - an end placed before the delay slot of the last branch;
   - tiny thunks glued to the function behind them;
   - functions that lie behind the data of an image and are only reachable through its header.
4. **Look for overlays early.** Two address ranges here are loaded from five images. The same address is then several
   functions. Give the image a digit in the name from the first day (`f_2038....`).
5. **Let the libraries name themselves.** With any library files of the console's kit, even of another version, `tools/py/libnames.py`
   finds the functions that lie in the game word for word. Do this first: 283 functions had their real names within a second, and
   nobody has to read them.
6. **Name by address** (`f_<8 hex>`, `D_<8 hex>`). A tool can then check every call and every global in the relocations, and
   a match with the wrong callee can't slip through. Real names go into a table (`docs/functions.txt`) and from there into comments.

## 2. The order that paid

| step | what it gave |
|---|---|
| a checker that compares bytes *and* resolves every reference | nothing counts without it |
| an automatic drafter: symbolic execution of the assembly, many spellings each, keep only exact ones | the bulk of the game |
| looking at *why* drafts fail, ranked by bytes blocked | each rule found brought dozens to hundreds |
| generators for constructors, destructors and thunks | hundreds of boring functions |
| a random permuter on the nearest drafts | those 1 to 12 instructions off |
| matching by hand | the long ones |
| proof by symbolic comparison for what doesn't match | the stubborn rest |

**Look for known library code before the long functions.** Two collision routines of 555 and 978 instructions came from a published
library (Magic Software, later Wild Magic); with its source as a model each was exact after four rounds (notes 313 and 314).

Fix the *rule*, not the function: when one function finally matches, ask which other fifty have the same shape.

## 3. How MWCC thinks (the rules with the most effect)

- **Real structs, not offsets.** `*(int*)(p + 8)` and `p->m8` compile differently. Typed structs, one per pointer, were
  the largest single gain by hand and by machine.
- **What the programmer wrote once is read once.** A value in a saved register was a local variable. A value loaded twice was
  written twice, or is `volatile`.
- **Only registers differ? First look for a missing argument.** A constant or pointer that sits in an argument register for no
  reason is an argument the draft does not pass. Six functions lay for days as register puzzles and lacked just that
  (note 268 in [hand-match.md](hand-match.md)).
- **Exact is not yet true.** A call can leave out an argument that already lies in its register, or declare a float in
  another place of the list: the bytes are right, a port gets rubbish. Here over 700 calls were like that, because each
  function was only ever compared by itself. Compare declarations across files from the first day
  (`tools/py/callcheck.py`), and write in what is only passed on: if the result stays exact, it was meant.
- **Order of declarations decides registers.** First declared, highest register. Swapping two declarations is the first thing to try.
- **`bool` is a type of its own**: `daddiu` for true, where `int` gets `addiu`.
- **Bit fields are real**: a load with `dsll32`/`dsrl32` is one.
- **Inline functions leave traces**: a compare through `$at`, returns that meet in one place, a null check in front of `p + K`
  (a cast to a second base class), `new` with its test in the delay slot.
- **Struct passed by value**: a value that goes through the stack for no reason.
- **Order in which arguments are loaded** shows the types: a conversion on an argument makes it load earlier.
- **Virtual calls go through `$t9`**, plain function pointers through `$v0`. First virtual function at +8 of the class table.
- **Optimiser pragmas differ by source file.** When a function is one instruction off for no reason, try each optimiser
  pragma off. Hits come in neighbourhoods: the neighbours belong to the same file.
- **C++ exceptions leave traces.** A pointer copied before the constructor of a base class and never read again, or `new` blocks
  that no spelling gives: the unwinder needs them. `#pragma exceptions on` alone changes nothing; the classes must be real,
  with DECLARED destructors, and made with `new`. 40 of our files need it, and they had looked like register puzzles for weeks
  (notes 230, 368 and 371). If the ELF has an exception index, its tables also name the destructors.
- **A setter for bits gives odd leftovers**: `dsll32`/`dsrl32` on a plain word or `andi x,zero,1` come from a general
  `(w & ~mask) | (value & mask)` called with a constant (note 376).
- **One `volatile` assembly statement changes the whole function** (branch slots, loads, folding); `asm { }` does not. When such
  differences appear everywhere, change the style of the vector instruction first (notes 330 and 355).
- **A whole and a float argument in the wrong order in a prototype** show only as two swapped moves in front of the call, because
  they use separate registers. Try the float at every place (notes 215, 248, 363 and 367).
- **Every order of declarations equally far off?** Then a type is wrong, not the order: the return type of a helper, or a
  parameter that is unsigned (notes 240 and 243).
- **Vector code is inline assembly** and lives happily inside C. Use the GCC form with `volatile` where the original looks
  unoptimised.

### What a strange piece of code means

Each line cost us days. The numbers are notes in [hand-match.md](hand-match.md).

| what one sees | what it was |
|---|---|
| a branch that tests `$zero` (`bnez $zero`) | an inline called with a constant, in a file with `#pragma opt_foldconstants off` (199). Search the whole ELF for such words |
| nothing merged in the whole function: two `xori 1`, repeated `andi 0xff` | `#pragma peephole off` (194) |
| unmerged code only near vector instructions, empty branch slots further on | one GCC `__asm__ volatile` piece; it can be a single `sqrt.s` or `abs.s` (199, 330) |
| C loads in the middle of a run of vector instructions | C statements between several separate `__asm__ volatile` pieces (199) |
| `movz`/`movn` with a zero held in a register, or a needless `andi 0xff` on the flag | a small clamp in inline assembly, not the compiler's own (210, 211) |
| a pointer or constant that sits in `a3` or `t0` for no reason | an argument of a call whose prototype is too short (225, 268) |
| `move s0,s3` at a base constructor, never read | C++ exceptions are on (371) |
| a loop that clears bytes, with a test of a stack address for zero | `= {0}` at a local struct or array (188) |
| a pointer step that stays an instruction of its own in front of a call | `#pragma opt_lifetimes off` AND the step written through an int; each alone looks useless (193) |
| a branch to a wrong place, nothing else different | a statement without effect was dropped later: assign the value the variable already has (256, 267) |
| `dsll32`/`dsrl32` on a plain word | a general setter for bits with a mask of all ones (376) |
| `addi` where the compiler gives `addiu` | the compiler itself, see 4 |

Go back to old drafts after every new rule, with their pragmas taken out: a switch that hid one fault early can hide the
real shape for weeks (236).

## 4. When the compiler itself is wrong

Two things in the original were impossible with any build we have. Both turned out to be one small difference in the compiler,
found by reading its own passes (it can dump them: `#pragma opt_alwaysdumpopts on`). `tools/py/patch_mwcc.py` makes the
patched copy. How we knew it was time for that:

- many functions with *the same* difference (the second patch rests on only 15 places, but on all there are),
- no flag, level or pragma changes it,
- the difference never appears the other way round in the whole game (it has not one `addi`, for example).

Before you blame registers, check the targets of the branches and the constants once more: several drafts with "only registers"
left were misread logic, and a comparison by a program found real mistakes in six more (notes 354 and 380 to 383). Search the
matched functions for the same run of instructions, registers ignored: a brother that is solved has the inline helpers you need
(note 361).

A patch must not break a single function that matched before. Test it on all of them.

## 5. Working on this project from a fresh copy

Not in the repository, and needed: the compilers in `tools/mwcc/` (3.0b38 and the replaced licence library; `tools/py/patch_mwcc.py`
makes the patched copies), the game's own files (`SLUS_212.62` and the unpacked images, looked for in the folder `INPUT` of
`tools/py/rs.py`, beside this project), and everything in `build/`, among it the two small scripts `build/_mwv2/mk.py` and
`sc.py` that the experiments in [argorder.md](argorder.md) use.  Also needed: the list of functions `ps2recomp/radiata_functions.csv` in the folder `RECOMP` of the same `rs.py`, and Python with `capstone`. `named/` is not in the repository either: `python tools/py/named.py` makes it, and `objects_h.py` reads it. Start the tools from the top folder of a git working copy: several take the list of sources from git, and without it `read.py` says "No C for ..." and `callcheck.py` finds nothing.

## 6. Traps

- **"Equal" means proven, not looked at.** Keep three classes apart: exact, proven equal, assembly.
- **No assembly for ordinary logic.** It always matches and says nothing.
- **Generated files get overwritten.** Keep knowledge in a table and write it into the sources with a tool (`annotate.py`).
- **Disassemblers get the R5900 wrong**: `lqc2`/`sqc2` shown as branches, the operand of `sqrt.s`, `rsqrt.s`, packed instructions. Check
  against the manual, not against the tool.
- **Scores by position mislead** as soon as the lengths differ. Align first.
- **A generator needs a ceiling.** One function had 16,575 spellings.
- **Generated code on one line is matched, but not readable.** Lay it out as soon as it is exact (`tools/py/unfold.py`:
  4,154 functions here, only white space changes, so the bytes cannot). One exception: inside `asm { }` a line break ends
  an instruction.
- **Give every compile a time limit.** Some settings hang the compiler.
- **Newer builds may open a licence window** on the screen instead of failing. Only use builds you know.

## 7. What to write down while you are at it

Names cost nothing at the moment you understand something and a day when you come back. Most useful, in this order:
the helpers called from everywhere, the manager objects behind global pointers,
the tables of handlers (one table of script commands leads to 139 functions at once), file magics, and the units of numbers (ticks, angles, distances).

**Count what is missing from the start.** We believed every function had a description, because nobody had compared the list with the list of all functions. 3,542 of 10,601 were missing. A script that prints the gap costs ten minutes.

**A C++ game: get the classes from the machine code, not from reading.** A constructor calls the one of the base class and then stores its own table; a destructor stores its own first. From that order alone a script finds
which class is built on which, and `operator new` in front of the constructor gives the size (`tools/py/classtree.py`; it agreed with all cases that had been found by hand).
The same script reads the virtual calls: `lw` of the table, `lw` of the method, `jalr`. So one gets "who calls number 81", and that is what tells the meaning of the thousand methods that only return 0.
Write the meaning once for the number in the base class (`docs/methods.txt`), not at each function.

**Let a program describe the smallest functions, and let a second one check it.** A fifth of all functions was one to a few instructions long. Our first program put ten constructors into the wrong class and gave some methods the name of a method
with the same number in a neighbour class. The second program found the first kind of mistake; people reading the callers found the other.

**Have every description read a second time, by somebody who only looks for mistakes.** Of 1,239 function texts, about one in ten had something wrong; of 260 fields 7, of 130 class lines 10, of 110 method numbers 4. Where the mistakes sat:

- **Outside the function.** Its own lines were nearly always described correctly. Wrong was what others do with the answer: who asks, what a called function does with the argument, whether "only" and "never" hold. Read one caller before writing the purpose down.
- **Copied sentences.** One wrong sentence stood in 24 lines, another in 15. Check a sentence for a family of functions before it is copied, then fix it by script.
- **Lists of values.** "0 off, 1 on" when the code goes up to 9, or one flag that is really the first of four. Look at every `switch` and every comparison.
- **Hex without a mark.** Volume "70" was 112.
- **Tables that seem to end.** A class table does not end at a zero word: an abstract base class has a zero for each method it leaves open. Our count stopped there and lost up to 46 methods of 46 classes. Go on to the start of the next known table, and take off only the zeros at the end.

**A short function is soon read, a long one is where the text is wrong.** A later pass read every function of ten statements and more beside its description: of 2,848 functions, 625 descriptions were wrong or
left out something that matters. By size: about one in six up to 30 statements, two in five above. The mistakes had a pattern, so look for these first: what is returned (0, 1, -1, a count, a place) is not said; a condition is told the
wrong way round; a limit is off by one; something done in one branch is told as if it always happened; the number or the flag of a neighbour is described.

**That pass finds the slips of the original as well.** Somebody who asks "does the text say what the code does" notices code that does not do what it was meant to do. Write these down apart
([original-bugs.md](original-bugs.md)), sorted by what they do elsewhere: harmless on the console but not on a PC, visible to the player, only in the picture, without effect. The first group is the most useful list for a port.

## 8. A readable copy, made by a program

The sources have to keep addresses in their names as long as several programs share the same addresses, and many odd spellings because the bytes need them. Do not fight that. Let a program write a second copy for reading (`tools/py/named.py`, folder
`named/`): names for addresses, for fields, for arguments, for numbers and for virtual calls. It takes everything from tables, so a name is corrected in one place and is right everywhere the next time.

- **Compile the copy too and compare it with the game** (`--check`). Then a wrong replacement cannot hide, and the copy may be trusted as much as the source.
- **Follow the types, do not match words.** `x->m70` means nothing until it is known what `x` is. The program follows variables, results and pointers in fields from function to function (`tools/py/fieldtypes.py`). What it
  cannot see is told in three tables: which object an argument is ([objects.txt](objects.txt)), where a pointer leads ([pointers.txt](pointers.txt)), what a number means at a certain call ([numbers.txt](numbers.txt)).
- **One pointer is worth fifty single names.** One line that says where a field leads names calls in dozens of functions. Write the general rule first, exceptions for single functions afterwards.
- **A structure invented for one function needs its own rule** ("in this function, `struct X` is the fighter"): matching leaves hundreds of them, each a small piece of a class that is well known elsewhere.
- **Short words are dangerous.** `order`, `list`, `state` mean another class in each part of the game. A rule for a bare word needs a limit (which program, which functions).
- **Look at the difference after every change of a table**, not only at the totals. A new rule that names a hundred fields can take a right name away or put a wrong one in ten other functions; the count goes up all the same.
- **Variables last.** Once fields, functions and arguments have names, most variables name themselves (what is put into them, what their type is). The rest has to be read function by function; keep those names in a table of their own
  ([locals.txt](locals.txt); small inline helpers, which stand in many files, once for each text in `helpers.txt`), so that the sources stay as the compiler wants them. Reading for names also finds wrong remarks, wrong field names and bugs of the game.
- **A wrong name is worse than none.** With no name the reader looks; with a wrong one nobody does.
