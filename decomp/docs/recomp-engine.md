# Engine for the recompilation: PS2Recomp, driven by the decompilation

Decided 2026-12-24, before building anything. Work starts when the last C functions are proven.

## The two candidates

| | Build `src/` natively | PS2Recomp + this decompilation |
|---|---|---|
| Code | 3,561 source files; 637 use `__int128`, 441 contain EE assembly | translates the machine code itself, all instructions |
| Compiler | needs GCC or Clang, neither installed; MSVC has no `__int128` and no such assembly | builds with the installed MSVC |
| Pointers | 4-byte pointers and fixed addresses in every struct: a 32-bit build or a rewrite of the types | keeps the PS2 memory image, nothing to change |
| Swap banks | five images, three of them at one address: needs its own loader | function table per bank, partly there |
| Hardware (GS, VU1, sound, disc) | to be written | there, reaches the field |

PS2Recomp wins on every row that decides whether the game runs at all. The native build stays
possible later, function by function: a PS2Recomp override can call a native version of one
function, and the C source is what that version is written from.

## What the decompilation found in the existing port (measured, `build/_hand/me_201a.py`, `me_201b.py`)

- **No battle code.** The battle pair of images has 2,332 + 334 functions; the port compiles none
  of them as such (`radiata_overrides.cpp`: index 4 "is not compiled at all"). Addresses that happen to
  coincide with a function of another image hold that other image's code.
- **No way back.** After the switch from bank 2 to bank 3 there is no table for bank 2.
- 49 places in the main code are treated as functions but are the inside of longer ones (the
  function list cuts everything above 8,192 bytes into pieces).
- 8 functions of the default `0x3f5800` image and one of the main code (`0x276a30`) are not in the list.

- 0x10d118, called from the field and battle code, is listed as 0x10d120 (two instructions late).

`tools/py/recomp_banks.py` writes the recompiler's input for all five images (`radiata-recomp\ps2recomp\banks`:
`base` = main code with banks 2 and 5, `b3` field, `b4`/`b6` battle) and checks that every call lands on a
function start. Trial run of the recompiler: all four builds complete, 7,866 + 1,090 + 2,332 + 334 functions.
Of the port's 684 hand-made interior entries the generated list has all but 10; the eight looked at are
plain branch targets.

## Where the bank switch goes

The matched source answers it: every loaded code image is activated by `f_001418e0(base, size)`, called through
`f_00124270` by both boot loaders (`f_00124290`, `f_00124330`) and by the module manager (`f_002b4d40`,
state 4). At that point the image is complete in memory, and the function clears its bss and runs its
constructors. `tools/py/recomp_switch.py` generates a switch that swaps the dispatch table entries on
entry to it, by the index in the image's header, for both ranges and in every direction. Calls into a
bank go through the table by address, so nothing else has to change. It replaces the port's two detectors
(`[hdrswap]` in the unpacker, `[bankswap]` once per frame). It compiles against the engine; not run yet.

## Building

    python tools/py/recomp_banks.py      function lists, entry points, images, configs
    (ps2_recomp.exe on each banks\*\config.toml)
    python tools/py/recomp_switch.py     the bank switch and the merged header
    python tools/py/recomp_install.py    generated code into radiata-recomp\engine
    radiata-recomp\engine\configure.bat, build.bat

`radiata-recomp\engine` is a copy of the working port's PS2Recomp tree with its own local git; the tree in
The untranslated instructions reported for `base` at 0x142b00 are
data (floats, "PsII" version tags); nothing calls into them.

## First runs (2026-12-24)

- Full build with all five images: 470 steps, no errors, about nine minutes.
- `engine\drive.py SECONDS TAG [skip] [NAME=VALUE]` boots it and presses the buttons through the runtime's pad file.
  Every full run so far (7 of 7) went boot, title, New Game, field image active (scene 0x62) with nothing forced,
  most of them after 23 to 32 s; the old port managed 6 of 10. No missing-function reports.
- The first version of the switch reloaded image 2 over itself and wiped the port's hooks on it (boot fixes, scene
  log). The switch now leaves an image alone when it is activated again, and restores the startup images with hooks.
- The intro video was grey because the disc key was wrong by one bit in two words (e6/7a instead of e7/7b).
  Startup (f_00124630) computes the key at 0x19e9f0 from the drive's answer to command 14 with a VU0 program,
  `answer * c1 + c2`. The old port had solved that answer backwards from the key with round-to-nearest; the VU0
  rounds toward zero. With truncation exactly one input fits each word, 0x46FCC888 and 0x793CC535. The same key
  decrypts the code images. After the fix 5,601,000 of 5,601,000 compared stream bytes match the disc.
- Video pacing: the port raised the stream pump every display frame, which emptied the ring into the decoder at once
  and dropped all but 8 frames. The pump now runs from the decode call when fewer than 3 frames wait, as the IPU does.
- A long run shows the opening video ends after about 490 frames; the game then loads and draws the letterboxed opening cutscene.
  The logic gets there unforced; the picture is wrong (green stripes, almost no scene).
- **The command stream is right, the renderer is wrong.** `PS2X_GSDUMP=<present>:<count>` records the GS input,
  `gsrec2gs.py` makes a PCSX2 `.gs` dump of it and `gsplay.py` plays it there. PCSX2 draws the settings menu perfectly
  from the port's commands (present 960); the port's own back end shows cyan fragments for the same frame. The flat
  brown at present 480 is what the game sends. The seven real dumps in `Documents\PCSX2\snaps` play as controls.
- New renderer: `engine\gssoft` (own code, software, threaded, no dependencies). `gsreplay DUMP.gs PREFIX` draws a dump
  offline. All seven real dumps (title, town, two battles, menu, book video) and the port's menu look right;
  7 to 38 ms a frame before any tuning. It still has to be wired into the engine. In a `.gs` file the GS memory
  starts at byte 425 of the state (84 bytes of path tags and Q follow), not at 509 as older notes say.
- The renderer is wired in (`PS2X_GSBACKEND=soft`): logo, title, menu and book video look right in the running game.
- 3D scenes: three faults, all found with the decompiled source beside the live values.
  1. `rsqrt.s` was translated as 1/sqrt(fs) (old recompiler build): no vector was ever normalised, camera matrix garbage.
     The fix was already in the recompiler's source; regenerating changed 25 functions of the main image, none in the banks.
  2. The VU interpreter's shortcut for VU1 programs was also taken by VU0 programs at the same address and skipped `waitq`:
     focus distance about 486,000 times too large (f_001b5b00, f_001cbcc0), whole scene blurred.
  3. A vblank with every thread waiting ended the game (stack for a SIF callback taken from "the current thread").
  The opening cutscene now shows the house interior with its depth of field.
- Black intro (once listed here as "the video sometimes never starts") was a freeze of the game thread, not a video fault; fixed.
- Blue objects by firelight: `cvt.w.s` rounded to nearest. The EE always truncates, so `(int)(t / 119)` in the curve evaluator
  (f_001d6ef0, f_001d8620) gave 1 instead of 0 and an extrapolated colour of -18.43 (f_002203f0). Conversion, division, square root and
  rounding mode now follow the hardware, in the recompiler and in the generated code (`ps2recomp/fpu_exact.py`).
- Save states: F5 saves `quick.rss`, F8 loads it. Headless: `PS2X_SAVESTATE=<present>,...` and `PS2X_LOADSTATE=<file>[@present]`;
  `drive.py` takes both. Taken at the top of the scheduler loop, where no guest function is on the host stack; a wait that
  carries a host callback has to finish first. Loading selects the code image of each bank. Not saved: sounds that are playing, a running
  video, open memory card files.
- VU1 programs are translated to C++ ahead of time (`engine\vunative`): five images, pipeline timing resolved during translation.
  3,000 recorded runs give the interpreter's registers, memory and packets exactly (final MAC value not compared).
  A store in the pair after XGKICK still belongs to the packet. Unknown code is dumped as `vu1code_<sum>.bin` and interpreted.
  Record with `PS2X_VUNATIVE=0 PS2X_VUFLAGGATE=0`: the interpreter's flag shortcut leaves wrong values in flag results.
- Speed, opening cutscene: about 90 ms a frame became 20 (goal 16.7). Renderer on its own thread (`gs_soft_async.h`; SIGNAL and FINISH are
  still found on the game thread), page conflicts judged by the texels a primitive really uses (textures are declared 1024 x 1024), bands
  taken by whichever thread is free, AVX2 pixel loop. Each step gave identical pictures on the recordings. The VU interpreter cleared
  a 64 KB packet buffer on every run. Now the game thread is the limit: VU0 interpreter, VU1 programs, VIF unpack, timers.
- The opening stops at "Hey, sis, where's breakfast?" because its voice stream never ends. f_0013ba50 sends command 9 (request id 2) and waits for
  +0x28, set by SIF command 0 through f_0013c2f0; the status block (words 8 position, c, 10, 14 started, 18/1c next buffer, 20 finished,
  24 wants data) comes from the sound processor. `radiata_snd.cpp` only acknowledges commands and reports nothing.
- The game's own sound driver now runs. It is on the disc at sector 495006, twelve SLZ blocks (`engine/slz.py FILE OUTDIR`; version 2 = LZSS
  with runs): 04 libsd, 05 Csm (sequencer), 06 Csd (streams), 07 the RPC server (SID 0x1234). `ps2xIOP/src/emu/iop_machine.cpp` is an R3000
  interpreter with the imported kernel functions done natively, `spu2.cpp` the sound chip. Vblank inside the machine comes from its own
  clock, because a command may wait for one. The status block, the key query and the stream protocol are answered by the driver itself,
  so `PS2X_SND_CID0/IOPACK` are not needed. `PS2X_IOPEMU=0` brings the old stand-in back, `PS2X_IOPTRACE=1` logs the traffic,
  `PS2X_AUDIODUMP=FILE` records raw 48 kHz stereo s16, `PS2X_MUTE=1` is silent. States from before the driver do not load.
- Jack never walked in: his step became NaN. f_002b22a0 (mover, +0x40) computes x + 0 - x on a position the game never cleared; the leftover
  heap bytes were fffffffd ffffffff. The PS2 has no NaN and no infinity, exponent 255 is an ordinary number up to 2^129, so there the
  result is 0. The float macros (`ps2_runtime_macros.h`) now compute such operands like the hardware, and the recompiled code is built
  with /fp:precise. This class of fault depends on what lies in memory, so it looks random from run to run.
  Method: check the registers for a new NaN after every instruction of the suspected functions; the first hit names the source.
- Open: speed; field, input, battle, sound quality against PCSX2, saving to the memory card.

## Order of work

1. One function list per image from `tools/py/rs.py`, not from the mixed CSV.
2. Compile all five images; one registration function per image, clearing and refilling its range.
3. Switch on the header the game itself writes (`{0, index, address, size}` at the bank base), for
   both ranges and in every direction.
4. Rerun the port's own acceptance test (boot, title, New Game, field), then a battle.
5. After that: the remaining rows of the acceptance test (input, frame time, save and load, sound).

Standing rules of the port (`radiata-recomp\CLAUDE.md`) apply: PCSX2 is the ground truth.
Its rule about `PS2X_SND_CID0=1` with `PS2X_SND_IOPACK=1` only concerns the old sound stand-in.

## 24 December, later: VU0 memory writes were translated wrongly

* The recompiler emitted `vsqi vfS, (viT++)` with the two registers swapped, and stored to main memory
  instead of VU0 data memory. `f_001b3ec0` uploads the camera's view planes that way, so the visibility
  test in `f_001f3da0` (VU0 programs 2912 and 3208) worked with leftover values. Large objects passed,
  small ones did not: faces, the sword, the fire, the hill in the vineyard.
* Only `f_001b3ec0` and `f_001f5bd0` use these instructions. Loads (`vlqi`, `vlqd`, `vilwr`) had the
  wrong memory too and are corrected in the translator, though this game does not use them.
* Mesh object +0x6c: bit 0x10 is set before the test and cleared when the object is on screen.
* VU0 programs run translated (`PS2X_VU0NATIVE=0` off, `=check` compares); 2912 and 3208 are still
  interpreted because of the sticky status flags.
* `PS2X_VIFTIME=1` turns the VIF1 clocks on; `PS2X_LOGDIRECT=1` writes the log unbuffered.

## 24 December, 09:45: Radiata Castle and the knight trial

* The runtime must not keep anything of its own in the game's memory above 0x100000: the heap reaches
  0x01F1xxxx. Its service records there were overwritten by a texture and then used as addresses. They
  are now at 0x90000 to 0xC0FFF, in the kernel's megabyte. The interrupt stacks (0x01F80000 up) are
  still in the old place; that area was empty in every state looked at.
* Interrupt stacks are reused once nobody is on them (16 stacks of 16 KB).
* `PS2X_HWWATCH=address,present` with `hwwatch.py` names any writer, the runtime's own code included.

## 24 December: the battle image's start-up routine

The first fight (Ridley, in the arena) stopped on a dark screen: main thread jumped to 0x48b450. Cause: 0x3f3e00,
the routine the game runs when it starts the battle image, had no translated code. It fills five tables of
pointers to member functions. It lies behind the image's data, where the function finder had already
stopped; image header words 6 and 7 name the list that holds it. Only this image has one.

After a change to the translator run `build_recomp.bat` first: an old `ps2_recomp.exe` silently brings fixed
bugs back. Check: regenerate all four images to a scratch place and compare; they must be identical.

The hang itself had two more causes, both in the translation:
* 0x2d79f0 was listed as 3 instructions, cut before the delay slot of its branch (`addiu $sp`), so its ending
  released stack nobody had reserved. `rs.functions()` now joins such pieces.
* `sqrt.s` takes its operand from ft on the R5900; the translator read fs (always f0). 100 roots in 56 files.
  Until then nobody moved in battle and the camera hung over Jack.

## 24 December: the first battle to its end, free field control, and the glow

* Ridley never attacked: the old port's native unpacker for 0x12B480 (`radiata_overrides.cpp`) returned 0, which
  the game reads as "failed", so every move list stayed empty. It returns 1 now. `overrides.py` lists the 240 old
  hooks and which of them replace functions or write memory.
* After the battle the story goes on to free control in the Trainee's Room (`run/m2/state_p004000.rss`). Jack walks
  with the stick, leaves by the door, and the next area loads.
* Lamp glow and hit flashes filled the screen: the vector unit's ESIN, EATAN, EEXP and ERSQRT had wrong codes in the
  interpreter and in `vutrans.py` (right: ERSQRT 0x79, ESIN 0x7C, EATAN 0x7D, EEXP 0x7E). Comparing translation with
  interpreter could not show it, because both used the same table. `vudis.py` had it right.
* VU0's `vrnext` never wrote its result. The game's particle systems use it.
* In a GS dump, path 3 is VU1's output (XGKICK), not DMA path 3.
* Speed: the window's loop had its own 60 Hz limit with an inexact sleep, and its passes were counted as "presents".
  That was the 19-20 ms; the game kept its 60 ticks a second. The window now waits for the game's vertical blank
  (`ps2WaitVBlank`): 16.7 ms, in the crowded waiting room too. Earlier frame times in these notes include that error.
* Works in the free field: main menu, friends book, pause, talking, searching for items, kicking.

### Saves from the memory card (12-24)

The Load screen (`f_003b4790`) lists `BASLUS-21262-*` twice: first with a maximum of -1, which asks only for the number of entries, then with a table of that size. The engine's `sceMcGetDir` answered 0 to the first question, so every card looked empty. With that fixed, saves made in PCSX2 load and play (early game, and a 30-hour game in the city). `mcread.py` in the engine copies saves out of a PCSX2 card image.

### Saving, and a wrong `lwu` (12-24)

Save flags never lit up. The flag (object 0x84E/0x64) stands on floor marking 0x65, whose script ends early when variable 1 (this spot) differs from variable 0x49 (the last spot used). The condition's argument is put together from two `lwu` loads (`f_002cd580`); the translator wrote them with the helper that sign-extends, so an argument with bit 31 set wiped out its upper half and variable -1 was read in place of 0x49. Only `lwu` was wrong; 258 loads in 70 files changed.

With it: Circle at the flag gives Save / Sleep / Cancel, saving writes the card, Sleep plays, and Continue on the title screen loads.

Script format, as read from the game: a script starts with `EVD`; a command word is `oo` (command, table 0x34fe80, entry oo+1), `aa` (number of argument words), a flag byte, and bit 31. The room's scripts are found through 16-bit offsets, counted in words from the end of the offset table.

**Buttons and facing (12-24).** Circle is talk, examine and open door; Cross is kick. Doors tried with Cross only were wrongly noted as not opening: with Circle all three doors of the Basement 1st Floor Hall open, and the right one leads to the Radiata Castle Small Tower. Script condition 9 (`f_002c8e10`) tests which way an actor faces, so the save flag and people only answer when Jack looks towards them; heading = yaw of the placement's quaternion + 90 degrees. After Sleep he looks at 180 degrees, away from both. Save No. 6, made in PCSX2, has its clock stopped at day 1 12:00 as well, so that is the game's doing at this point of the story.

**Story as far as played (12-24).** Tower to the 2nd floor hall, stairs (sign 3/2) to the 3rd floor hall, right-hand door to the next hall, first door behind the guard: Ganz calls "Come in", the founding of the Rose Cochon Brigade plays to its end, then Ganz's battle training in the arena; the attack lesson was completed. Ridley's and Natalie's rooms open too. In the city night turns to morning and the lamps go out. States: `run/na3/end.rss` (meeting starts), `run/nd1/end.rss` (its end), `run/ne1/end.rss` (training, attack).

`walk.py STATE TAG "go X Z,press 2000,talk 4,save NAME"` plays such steps, steering by the real position (`PS2X_POSFILE`), so routes no longer depend on timing.

**Later the same day.** Ganz's training: attack, volty blow, parry and item lessons work (quick menu L1, menu Triangle). In its menu Up does not wrap round; Quit is five Downs, and the question after it starts on "Er, wait a sec...". After it comes the next morning with Lord Jasne outside the castle (`run/oj1/morning.rss`). Late game: kicking Flau on the wall in the Path of Swords and Wisdom (`run/oa2/a.rss`, walk towards the camera) twice starts a fight that plays to the end, results and return to the city included.

**Music (12-24).** It had never played. The music decoder is a VU1 program: f_0013ae90 queues a block (chain 0x146b00 for the first of a pair, 0x1490e0 for the second; entries 0xdc, 0x282 and 0x2d2 of the program), and f_0013a870 copies the finished samples out of VU1 data memory at 0x1100E000 into the blocks that f_0013cdb0 sends to the sound processor (0x1040 bytes each). `Ps2IsSpecialAddress` stopped at 0x1100C000, so the main processor read VU1 data memory as ordinary RAM: silence after a normal start, a full-scale buzz with a 1024-sample period after loading a state. The range now covers 0x11000000-0x1100FFFF. No other game code reads VU1 memory this way; the other `lui 0x1100` are VIF FLUSH codes.
Measured afterwards: title, room, city, battle, story scenes have continuous sound, no clipping. States saved before the fix start with about half a second of the old noise, new ones do not.
Tools: `PS2X_AUDIODUMP=a.raw`, `wav.py` (level per second, gaps, clicks), `specgram.py` (spectrograms), `vifchain.py` (VIF1 chain in a saved state), `audvu.py` (the decoder's runs in a PS2X_VU1LOG recording).

**Escort mission (12-24, 12:55).** Briefing at the gate, Natalie and Leonard watching, Ridley and Clive join (each notice needs Cross), then the open area "Radiata Lupus Gate Entrance". The bridge runs from (3275, 98) west to the save flag at (-1326, 400); three ants start a battle there. Fought to the end with Ganz, Ridley and Clive: 34 EXP, 8 Dagols, back to the field. States: engine/run/rf1/free.rss (free to walk), rf1/flag.rss (before the ants), rg1/after.rss (after the battle). In open areas object 0 is the area itself; Jack is the entry with id 1.

**Escort, on the road (12-24, 13:19).** Holding the stick left leads from Lupus Gate through the Adien Region, Nuevo Village and the Adien Region again to "Dova Region-Adien Region". Working: roaming enemies, ambush starts, ants, bats and hogs, healing, Circle Song, level-up, item drops. States in engine/run: ri1/a.rss (Adien), rj1/a.rss (past Nuevo), rn1/c.rss, rn2/d.rss (Dova border). walk.py steps `trek XX YY S` (walks and fights) and `fight S`; word 0x381184 names the loaded program part (3 field, 4 battle).
**VU1 programs.** Seven more code images translated (18 in all). Checking them showed a fault in the interpreter, not in the translations: a taken branch in the delay slot of another branch lost the first one (table entry 0x2A88 of the lighting program). Right: one pair at the first target, then the second target. Afterwards 6,000 of 6,000 recorded runs (city, Dova) were identical. `bash vucheck.sh RUN...` checks a recording made with PS2X_VU1LOG=vu1.log PS2X_VUNATIVE=0 PS2X_VUFLAGGATE=0. A third recording, from m2/state_p004000, came out empty; not looked into.

**Dova Region (12-24, 13:30).** From the Dova border west: the first bend (rock at 2686, 97) needs up-left, then the path goes up and right past a bear. The battle with bear, goblins and hogs was won in one run (237 EXP, Jack level 3, Ridley level 5, ability "Evasion Plus") and lost in another: Game Over, then the title screen. Next battle: snakes and birds. States in engine/run: sb2/last.rss (Dova), sd1/last.rss (before the bear), sf1/last.rss (snake battle). walk.py measures the battle camera's angle itself; it differs from place to place.
VU1 interpreter: a GIF tag with format 3 stopped the unit and froze the game (seen from m2/state_p004000 with PS2X_VUNATIVE=0). It now counts as IMAGE, as in the translated programs. That recording: 3,000 of 3,000 identical, 9,000 of 9,000 over the three places.

**Earth Valley (12-24, 13:49).** From the Dova viewpoint (scene "Far out! Dwarves live in a crazy place like this?") the way is right along the cliff, then up a switchback (walk.py "climb 62 1630"), three goblins on the way (won twice, Jack level 4). At the top Donovitch's gate scene, then the dwarf city. States in engine/run: sd1/last.rss (bear), tg2/last.rss (switchback), tl2/last.rss (gate scene), tm1/state_p003000.rss (inside Earth Valley), tn1/last.rss (by the golden building). Just inside the gate Jack is shaded strongly green, a few steps on he is normal; not compared with PCSX2.
The stick and the ground are mirror images: world angle = camera angle - stick angle. walk.py now steers by his heading (angle in x/z = heading + 90 degrees).
VU0 programs 2912/3208/3416 stay interpreted: they read sticky flags, and in a battle profile the VU0 interpreter does not appear at all.

**Lost music blocks (12-24, 14:05).** Correction: "no clipping, no gaps" was true, but the music did have a fault; wav.py's click test was too coarse. One 1024-sample block in about 12 was replaced by the block after it (Earth Valley 53 of 636, road 128 repeats in 2,338). The driver has one mailbox (0x99940) for blocks; a thread copies it out, and waits there while the sound chip has no free slot. Three timing faults of the port together:
1. The sound processor ran 2,000 cycles per command, not enough for the copy (about 1 ms). It now follows the main processor's clock in 16 steps a frame and before every exchange (`ps2x/iop/frame_clock.h`, `IopMachine::advance`).
2. Its replies reached the game only at the vblank. They now arrive 20 us later as an event (EeEventType::Dmac), or when interrupts are on again.
3. The status request (RPC 9) was answered at once. f_0013ba50 takes status word 0x24 == 0 ("not waiting for a slot") for a reply to its last block, so an early status made it overwrite the waiting one. The request now runs when the driver is idle (`rpcLater`).
Afterwards 0 of 5,894 blocks were overwritten in five runs (city, battle, cold boot, voiced scene, fresh save and load). `dup.py RAW...` counts repeats, `irx.py FROM TO [MODULE]` prints driver code.

**In Earth Valley (12-24, 14:14).** Jack's green tint is the game's own: the area script holds shade zones with the colour (0.54, 0.84, 0.84), faded in over 9 frames (found by comparing states on both sides of a border; `run/sw.py`).
Albers stands in front of the treasury (-2416, -5539); kicking him starts a duel (lost: back in the city with a remark, no Game Over). Golden doors at (-1059, -4360), Circle: "Come in! I'm on the second floor", then the Elder's Residence; stairs at the upper left lead to the scene with Gonovitch (letter to the king, trade goods need time). Afterwards Jack is free in the city. States in engine/run: uc1/b.rss (Albers), ud2/c.rss (residence), ue1/c.rss (scene), uf1/state_p004800.rss (after it).
dup.py also counts steady tones (four in the cold boot, four in the duel); a real copy matches best at lag 1024.

**One clock, fast-forward, opening hours (12-24, 14:35).** Alarms, thread delays and timers had their own real-time deadlines beside the vertical blank; with them the game ran 0.1 s behind its schedule and could never exceed 60 frames a second. They are now due by game cycles alone, and only the vertical blank is tied to real time. After a stall the game continues at most 0.1 s behind instead of racing. Fast-forward: hold F6, or `PS2X_SPEED=N`; the limit is the PC (87 frames a second in Earth Valley). The sound queue holds at most 250 ms. Rechecked: 0 of 3,769 music blocks lost (snake battle, voiced gate scene).
Town time: one minute per second; in the Earth Valley states the minute of the day is at 0x628f18 (heap, other areas differ). Doors obey it: Dawnbay Diner (-2127, -4052) opens 5pm - 2am and does. The gate says "The goods aren't ready yet" until some time has passed. The elder sits on the 3rd floor afterwards.
Battle menu and quick item (L1) work: Herb Extract on Jack, 60 -> 106 HP. New tool `who.py STATE` (people with positions). States: xa1/last.rss (16:55 at the diner), ya1/last.rss (inside).

**Waiting for the cargo (12-24, 14:50).** Time alone does not end it (over 90 minutes of town time, gate still shut); the elder says "Have a stroll around the village while you're waiting for the cargo". The companions are spread over the village: Clive is at Blacksmith Dyvad's. The gate message is a kind 1 script, id 0x17 (a shared "do not leave" event that looks up a line by story step); kind 4 scripts are the villagers' walking routes (`scr.py STATE ADDR` lists commands).
Doors (Jack's position when Circle opened them): Dwarfun General Store (344, -3807; keeper Yevgeni at 543 327), Blacksmith Dyvad (-239, -4571; Clive at -50 318), Blacksmith Brockle (-77, -4128). In Earth Valley the height axis points down, so walk.py "climb" goes down. Stairs down: front left of the golden building (-1000, -4712). Still unseen: Ganz, Ridley; the house at (-227, -3320) did not open (its owner comes home at night).
walk.py: `door X Z` searches for the spot where a door answers; after a dialogue `talk` presses Cross once too often, which is a kick (Clive then calls three knights: 4 against 1). States: aj3/c.rss (with Clive), al1/a.rss (after his line), ag1/d.rss (middle level), ah2/last.rss (lower level).

**More of Earth Valley (12-24, 15:05).** Ten minutes at the gate, 40,000 frames, from day through dusk into the night: nothing went wrong, and the goods are still not ready (only ONE midnight had passed; see the day counter below).
Doors: Dormitory (96, -4418), rooms inside left and right (Room 101 on the left); Sergei's Place (-1144, -5121, face left). Second flight down from the middle landing at (-725, -4892), then the long bridge (-1085, -5750) to (-1085, -10538), which enters the Dwarf Tunnel (miners 0x3fc and 0xad). The bridge east of the dormitory ends at a closed mine (4861, -6388).
OPEN: the Dwarf Tunnel is very dark with an olive cast. It comes from the game's own overlay texture (30, 29, 24) and the usual chain of effects, but was not compared with PCSX2: the graphics card was busy with the user's training run. Recording: run/tunnel.gs, then `gsplay.py run/tunnel.gs OUT.png`.
States: au1/b.rss (tunnel entrance), av1/last.rss (first hall), at1/b.rss (bridge), aq/g6.rss (night at the gate).

**Waiting for the goods, ruled out so far (12-24, 15:17).** At night the elder still says "Have a stroll around the village" and the gate line is unchanged. The bed in Dormitory Room 101 does not react to Circle; the one in Room 102 was not reached.
The dark diner fills up at night (0xa4, 0xa7, 0xae, 0xac). The Dwarf Tunnel has enemies: one battle there was lost and went to Game Over as it should.
Tools: `vars.py STATE STATE...` (variables and flags that differ), `flagrefs.py STATE FLAG...` (script commands carrying a number; hits outside real scripts are noise). States: bd1/last.rss (elder's house, night), bf1/last.rss (beside the elder, night), bc1/last.rss (diner, night).

**The wait is a day counter (12-24, 15:23).** The elder's scene sets flags 0x698-0x69b, one 4-bit number, to 2 (script word `14 f00 30698 2`); it went to 1 between aq/g5 and aq/g6. Not confirmed yet: that 0 ends the wait.
Clock: word 0 of 0x37f850+0x168 counts 60 per second. The counter dropped between ticks 137,035 and 144,888 and again between 208,726 and 227,185; with days of 86,400 ticks (24 minutes) the change falls between 137,035 and 140,785, then one day later. What hour that is, is not known.
Script commands, from the decompiled handlers (table 0x34fe90 + 16 * command): 14 (f_002cc180) = `param, left, right`; param bits 0-2 operator (0 set, 1 +, 2 -, 3 *, 4 /, 5 mod, 6 and, 7 or), bits 4-7 left source, 8-11 right source; sources: 0 flags (bits 16-23 = extra bits), 1 variable (1000-1009 are local to the script), 2 property of a person (top byte), 15 plain number.
02 (f_002cdc90) = conditional jump, type in the top byte (bit 7 inverts, type 1 = flags). The number 0x46c in the gate event is not a story step: it is compared with Jack's own id, never matches, and the event falls through to 89 (show story text).
Shop (Dwarfun General Store, stand at 400 330, face 543 327): buying (757 to 707, 2 to 3 extracts) and selling (757 to 782, 2 to 1) work, sound clean.

**Counter at 0 (12-24, 15:49).** The gate still says the goods are not ready, but the elder (third floor) has a new line: "The cargo will be ready by tomorrow. Why don't you visit the mines?" So at least one more day.
The second passage of the Dwarf Tunnel starts a battle against several enemies (0x430, 0x431); Jack alone at level 4 lost it in both tries.
States: ca/last.rss (gate, counter 0), cg1/last.rss (beside the elder), ch1/d.rss (tunnel mouth). Path in the elder's house: `go -1922 -254`, `room 5`, `go -1905 100`, `trek 80 00 2`, then the last two once more, then `go -1590 -260`, `face -1590 0`.

**The escort starts (12-24, 16:27).** Waiting is enough: about 246,600-248,100 clock ticks, some 20,000 after the counter reached 0, Ganz appears by himself ("It seems that the goods are ready. Let's head to the top of the cliff"), then the scene with the driver Donovitch; Ganz, Ridley and Clive join and the wagon leaves. The wagon only moves while Jack is near; further off Donovitch calls him back.
States: ea1/last.rss (gate, just before; wait about 25 s), da/last.rss (Dova Region with the wagon, morning), eb1/last.rss (battle with bear and goblin), wa1/last.rss (after it, meadow).
Speed fault found there: the end of that battle ran at about 12 frames a second, because the VU1 code image was unknown. The last 112 bytes of VU1 code memory (from 0x3f90), empty in every program, had received a small routine (16 pairs, ends with jr vi10), under eleven different resident programs. `vunative/vutrans.py` now translates that routine once (`gen/tails.inc`), `vu1Find`/`vu1Run` in `vunative/vu1_table.cpp` join it with the resident program. Now 60 a second.
Checked against the interpreter: ve1 3,000 of 3,000, vf520 2,998, vf640 3,000, vf430 2,996 of 3,000 runs identical. The rest: FSSET at 0x0b60 is not translated (the interpreter takes over) and three runs differ only in vf24.x after an overflow, memory and packets equal. None of the recorded runs entered the routine itself, so its own translation is unproven.
`vumissing.py` lists dumped images without a translation: none left.

**The way home and the first boss (12-24, evening).** From the meadow through two more places in the Dova Region (one goblin battle, won) to the farm: scene with the goblin trio, the word game, Natalie and Leonard watching, boss battle ("Box Link", "Link Break!"), scene after it. All played through; sound of the word game without gaps or clicks.
The wagon drives by itself, Jack only has to stay near: `walk.py ... "follow 823 30"` (823 = Donovitch) does that and fights when attacked; `battle` clicks through a scene until a battle starts. In the boss battle Jack dies if he charges in; standing back and joining for 5 seconds at a time wins.
States: ya2/last.rss (meadow, near its end), yb1/last.rss (goblin battle), yc1/last.rss (farm, scene starts), zd1/last.rss (end of the word game), zg1/last.rss (just before the boss), zk1/last.rss (boss beaten), zl1/last.rss (free again, wagon behind the farm).
Speed: three changes, each checked for identical results.
- VIF1 unpacking has direct paths per format, masked ones included (`PS2X_UNPACKFAST=2` runs the general loop as well and compares: 14.8 million unpacks, 0 different; row addition and fill cycles did not occur there). DMA and GIF packet buffers are used again instead of being allocated each time.
- A renderer flush waits for the bands of the picture, not for every helper thread.
- The game counts its shadows with triangles that read the alpha bits of the picture through a palette (T4HH on the frame buffer itself) and write them back in place. Each forced a flush, about 1,700 per frame in a wide shot. When every pixel reads only itself (same base, width and scale, nearest, offset between 0.05 and 0.95 of a pixel) none is needed: 1,717 -> 26-65 flushes, 20.7 -> 13.2 ms for that picture; 257 recorded pictures byte-identical, and the four of the smoke scene.
Now 16.7 ms per tick in the wide shot (was 20-21) and in the meadow (was 17-20; 17.3 ms at its busiest).
Seven more battle effect programs translated. 1,643 of 1,643 recorded runs identical, but only 20 of those belong to five of the new programs; 3a319017 and f374217b were not in the recording. `vulogprogs.py LOG` shows which programs a recording covers.

**Special-attack glow and reflections (12-24, evening).** The flame aura of "Ganz Breaker" and "Wild Pitch" had hard, hatched edges: in each strip every vertex after the second had the same texture coordinate. The coordinates were already frozen in the VIF data (`PS2X_VIFTRACE=<present>` writes vif1trace.txt), so neither VU1 nor the renderer was at fault. `PS2X_HWWATCH` on the mesh led to 0x1EC910, which runs modifiers over a mesh in scratchpad memory; the aura's modifier (vtable 0x155350, method 0x26B800) scrolls the coordinates and packs u and v with `pinteh`.
The runtime's `PS2_PINTEH` took the upper halves of both registers instead of the even halfwords, so it stored leftovers. `PS2_PINTH` was wrong as well, but the game does not use it. Both now equal a plain reference in 100,000 random cases each. The other users are 0x218240 and 0x218920, the reflection mapping of shiny surfaces.
The rest of the packed instructions the game uses were read through (one sample each for those translated without a macro); no other mistake found.
Tools: `cutins.py` with `PS2X_GSDUMP=ask` records GS packets when a special attack appears, `dark.py` lists mostly black pictures, `walk.py ... "lead XX YY SECONDS"` walks ahead of the wagon.
Afterwards one translated sample of every other EE and COP2 instruction in the game code was read as well (`engine/run/mnem.py` lists them; for COP2 the first 90 forms, then one per instruction): all correct in ordinary use. Two known differences at the edge of the number range: `max.s`/`min.s` and `vmax`/`vmini` use the host's comparison, which treats exponent 255 as "not a number", and `vftoi` gives 0x80000000 instead of 0x7fffffff when a positive value is too large. Neither has been seen to matter.
Seen in the game after the rebuild: "Ganz Breaker" has real flames and a burning sword (run As1 against Ap500, 0 frozen strips against 14). The city scene and the castle scene stay at 16.7 ms.
**The first mission is finished:** escort road, arrival at Radiata Castle, Donovitch's farewell, report inside; Jack moves freely again in the castle (state `run/Aw1/last.rss`, -1154,0,-79). In walk.py `talk N` clicks through a scene, `room S` only waits for a change of place; `PS2X_SPEED=3` shortens long scenes.
**Report to Lord Larks (12-24, evening).** Way through the castle, each step tried in the engine: South Gate (go 700 -80, then right) -> 1st Floor Hall -> double door on the right (`push FF 80 80 00`; the left one says "It's locked") -> next hall, right-hand door (-703, 3869) -> carpet hall, stairs beside the green gate (600, 3900) -> 2nd floor, stairs at (1130, 2090) -> 3rd floor, same place -> 4th floor, down past the statues, blue door on the left (-296, 2094) -> hall to the left, last door (-2809, -1694). Ganz blocks every other way with a remark, the last one being a direction. Then the report, Clive's farewell, "Party disbanded", evening in the Trainee's Room with the save flag: `run/Bt2/last.rss`.
New step in walk.py: `push XX YY UU VV` leans on a door in direction XX YY, presses Circle and moves on a little along UU VV until it opens. `small.py OUT COLUMNS TAG...` puts several runs in one picture.
Sound of the report scene: `wav.py` lists gaps at the end; these are rests between single notes (the sound fades out before them, same places in two runs).
**Second mission begins (12-24, evening).** Trainee's Room: Circle at (31, -135) facing right opens Save / Sleep / Cancel. Saving works there (No. 1, level 6, 2:17:05, "Jack's Rm"). Sleep -> next morning, emergency summons, briefing (light elves, a young specialist), gate, "Ganz joins your party!", then free on the road outside the Faucon Gate: `run/Cd1/last.rss`, `run/Cc1/last.rss`. The fine line in menus is the pen cursor's stroke, not a fault.
Way on: Faucon Gate road, stick left -> Fort Helencia (scene; Natalie and Leonard follow in secret) -> "Cuatour Region" (`run/Cm2/a.rss`, 136 HP). Wolves and bison on the road. Jack's health: 0x63E05C now, 0x63E060 most (same in nine states). `walk.py` heals below 45% (L1, Cross); `PS2X_TESTHP=1` keeps his health full in test runs (off by default). Results screen: EXP runs down to 0 while "Left" falls by the same amount (169: 257 -> 88), correct.

**Crash in battles with Genius (12-24, evening), fixed.** The picture turned to noise and the game stopped, in 9 of 10 runs. The ribbon builder (`f_001beb50`, weapon and magic trails, called through `f_003144e0`) sends each piece of a shape from the scratchpad with a destination chain (D8, CHCR 0x105) and fills unused slots with zero quadwords. Those are `cnts` tags of length 0 and the DMAC goes on to the next tag; our copier ended the chain there. The rest of the shape kept whatever the heap held before, and VIF1 ran old object headers as commands. Only tag 7 ends a destination chain. Saves made after such garbage can stay striped (GS registers already spoilt). How it was found: `PS2X_SAVESTATE=900,940,...` until the crash, a save that crashes by itself, `PS2X_VIFTRACE=<present>` (now also writes dmatrace.txt: every VIF1 tag, and the position in vif1trace.txt), `vifodd.py`, `match.py TAG` (bad command -> its tag), `cover.py`, `memat.py`, `hwwatch.py`.
Elf Region: Genius's scene at (8420, 159), he joins (`run/Cs1/last.rss`). The wooden bridge beyond, with the flag: `run/Ct3/last.rss`.
From Genius's house the way on is stick up-left (`trek 00 00`): cave mouth, forest by the water ("Elf Region", lizards, turtles, plants), then the gate of the City of Flowers (`run/Ee3/last.rss`; Shin and Fan refuse), back at the house (`run/Eh1/last.rss`): next the dark elves are to mediate. The wooden bridge leads back to Cuatour. Scene at the gate alone: 16.67 ms per tick, sound without gaps.
To the dark elves ("Forest Metropolis"): from Genius's house right along the path to the wooden bridge (scene: Ganz on being a captain), over it, Cuatour, Fort Helencia square, then `go 1500 200,trek 00 FF` -> birches and pond -> fallen tree "Nowem Region-Cuatour Region" -> Nowem Region (`run/Es2/last.rss`). There down-left into the dark forest with the stream (`run/Et2/last.rss`); the rope bridge on the left is closed by a light elf. Wrong turns are answered by Genius ("isn't that way"). `trek` now clicks through scenes.
In the dark forest: from `Et2/last` `go 843 87,climb 16` (stones -> trunk over the stream) -> scene "The dark elves live close to the land"; then left past the baskets (Genius closes the exit there) to the second stream (`run/Ez1/last.rss`), `trek 00 FF 6,trek 00 00` over the trunk (`run/Fd3/last.rss`), `trek 00 FF 3,trek 00 00` up the zigzag of trunks (`run/Fe3/last.rss`), `trek 00 80` -> next area, walking trees, higher trunks (`run/Fg1/last.rss`). The Sediche road at the waterfall is closed by a dark elf ("Lord Zane said no humans are allowed to pass"). The hollow tree only leads back and forth.
From `Fg1/last` `trek 00 FF` -> clearing with snakes (`run/Fh3/last.rss`), `trek 00 80` -> gate of the Forest Metropolis (`run/Fi1/last.rss`). Guard Mikey = 0xC9 at (-7664, 632): `go -7600 560 60,face -7664 632,press 2000,talk 14` -> scene -> "Forest Metropolis 1st Floor", free at `run/Fk1/last.rss`. Speed 16.6-16.7 ms at three spots, sound clean.
Speed is measured with `rate.py STATE...` (wall clock). `wait N` in walk.py is cut short near the run's time limit: do not compute speed from it.
The round halo with a visible edge at the oven is the game's own art: `uploads.py run/halo.gs 2f40,3c04 OUT.png` unpacks its 128x128 16-colour texture from the packet stream, a hard-edged blob in three steps (alpha 12, 16, 19), scaled up and faded by the game. The firelight on the floor is painted in bands too. `gsreplay.exe` is the engine's own renderer, not a reference.
Upper floor of the Forest Metropolis: up the stairs behind the table (`Fk1/last`: `go 450 500 80,trek 80 00`). Doors with bunk rooms at (-771, 441), (-227, 709) and up at the far end. Audience scene: from `Fp3/last` `trek 80 FF` along the railing to about (1386, 329) -> Lord Nogueira (`run/Ga2/last.rss`, `talk 60` twice), brother of Lord Zane; "Wait in the main hall until the messenger returns" -> free in the Elder's Room (`run/Gc1/last.rss`). 16.67 ms, sound clean.
Back to the main hall: Elder's Room -> large door on the right (`trek FF 80,push FF 80 80 00`), anteroom, `trek FF 00` between the posts -> upper floor (`run/Gf2/last.rss`), `trek 80 FF` -> hall (`run/Gg1/last.rss`). There waiting is enough: after some 7,000-9,000 presents the messenger scene starts by itself (orcs, an unconscious elf). Pressing Cross beside a person is a kick and starts a duel (Ridley, Mikey): duels in town work, losing puts Jack back in the hall. Use `talk` sparingly there.
The messenger to the castle (24 December, evening): left alone in the hall the story runs by itself for some 40,000 presents: messenger, orcs, unconscious elf (Hap), Natalie and Leonard, battle (Ridley absent; won without input, health not kept up), Ridley wounded, Nogueira heals, Cross, castle with Jasne. States `run/Gi1/a.rss`, `b.rss`, `c.rss` (Cross: "Captain Ganz. I think your soldiers need to learn...").
Fast-forward: the game thread (EE + VU1) sets the pace, 76-98 ticks a second at PS2X_SPEED=16 (`ffrate.sh STATE...`). Tried and removed: drawing one picture in N gains nothing measurable; leaving out VU1 as well gains up to 1.7x but hangs in vu1_d885c84d (it loops on values an omitted program would have left). The way to more would be VU1 on its own thread. Kept: `GsSoft::localCopy` copies whole pages or in a tight loop (field: 7.3 -> 6.7 ms per picture, 66 pictures identical); `copies.py FILE.gs` lists such copies.
From the South Gate to Jack's room (24 December, evening; each step tried): go 700 -80, right -> 1st Floor Hall (doors: toilet archway, Information behind the wooden door, lockup behind that; left double door locked) -> double door on the right (`push FF 80 80 FF`) -> next hall, left along the corridor (-2039, 1972), door at its left end (-3925, 1848) -> Small Tower, down the stairs, LEFT door at the foot -> Basement 1st Floor Hall with the two rooms: Jack's (door at (147, 500)), the other trainees' (147, -350). The same hall's far left door leads by stairs to a storeroom and the big stair tower; the tower's RIGHT door leads to the guard hall and the Coliseum Locker Room. The carpet hall has a lift (floors 2-4) at (2325, 3553). State in the room: `run/Ha2/last.rss`. The top of the pillar in front of the stairs is plain black; not compared with PCSX2.
Night and Al (24 December, evening): flag -> Sleep -> "Yes / Just kidding" -> next morning (`run/Hc2/last.rss`; at PS2X_SPEED=4 one Down press can move the cursor twice). Leaving the room starts a scene: Al, "In the basement!", goes out by the left door (`run/Hf1/last.rss`). Way: left door, stairs, left door, left door -> big stair tower at height -5564 (negative = higher). Spiral down by its corners (233,431) (-253,443) (-412,-202) (-245,-453) (347,-205), to the lowest landing at -774 (`run/Hh2/last.rss`). There a ladder hidden behind the landing: Circle near (330, 80) -> floor (`run/Hn4/last.rss`). "Path of the Spider": first chamber -> tunnel (middle of the right wall; creatures 3fe, 411) -> second chamber (`run/Ho1/last.rss`). There the right gate is barred, and the bones and the first chamber's boarded arch do not answer Circle: way on not found yet.
Speed on the stairs: 16.67 ms in 8 of 10 runs, 72 and 95 ms single stutters in the other two, not reproduced in the last six; cause unknown (GPU busy with another job). `rate.py` now prints the presents of any stretch over 30 ms.
Finding where the story waits (24 December, evening): `flagdiff.py STATE STATE` (whole flag block; from about 0x1388 on it is changing data, not story flags), then `evdfind.py path/to/extracted FLAG,...` (all scripts on the disc, 56 s). An area's script `kods/NNNN/0001_slz3_kods/0000_bin.bin` starts with lines like "02 if not flag F skip; 06 play scene S; 10 clear F". `areas.py > run/areas.txt` and `areafile.py` match visited areas (variable 35) to files. After the return to the castle flags 1187, 1218, 1222, 1223 are on; 1222 = Al's scene (file 0359, area 80b). File 0328 plays scene 1f7 on flag 1187; that area has not been visited (neighbours: 0330 = stair tower 7ee, 0336 = first floor hall 7d4). No single-flag test of 1218 or 1223 found on the disc.

**Doors and rooms (24 December, night).** The scene object `[0x37fe78]` (class table 0x1554c0) holds the room number in the low 10 bits of +4. It is not the area number (variable 35), which each area script writes itself after loading. Room = disc file - 196 (files from about 0560 on: - 195). `f_00276200(scene, how, room, 0)` changes the room; doors are handled by `f_003872f0`.
Door list: `[scene+0x14]`, count at +8, records at +0xc; on the disc it is the start of `0000_slz3_RBAD.bin`, records from 0x80. Record of 0x28 bytes: four 64-bit condition values, four condition kinds (bit 7 inverts, checked by `f_002ca180`), u16 destination room (10 bits) + entry point (6 bits), u8 door number (6 bits), u8 kind. Position of door N: `[scene+0x18]+0x30` = h, h + [h+0xc] = table with the count first, 12-byte entries from +8: x, height, z (s16), flags (bit 15 = unused), angle (4096 = full turn). Going through the door means moving along (-sin angle, -cos angle).
Tools: `doors.py STATE` (doors and places of the loaded room), `doormap.py FROM TO` (shortest way, 1554 doors in 696 rooms; `-` lists a room's doors and who leads there), walk.py steps `enter N` and `to ROOM`. The numbers have grown since (774 rooms, files up to 1082). **Shut exits (12-25):** a record with destination 0 and condition kind 0x81 refuses the door while its flag is on (a guard, a companion). Flag 7a0: Fort Helencia closed (3c door 2, 13a door 1); flag 127a: Jarvis refuses 1f5 door 1 and 230 door 1. `doormap.closed(STATE)` or `CLOSED=STATE` reads them, `to ROOM` leaves such doors out; `AVOID="1f4 133"` leaves out rooms by hand. The walker goes over the floor (nav.py) and steps round things that are not in it.

**Mission with Jarvis (12-25).** Fort Helencia is shut ("This fort is a restricted area"), so the way to the elf lands is 3aa, 3ac (Blue Town), 224, 139, 136, 138, 137, 40, 3d, 42, 36, 13a, 37, 43, f8, f9, fa. Black Town = 333, Faucon Gate = 44, road = 3c. Wolves attack on the road; Jarvis fights by himself. VU1 program 19b0349e (Black Town at night) translated, 1225 of 1225 recorded calls identical.
Lift in the carpet hall: menu 4th/3rd/2nd/Cancel, the list does not wrap; the 3rd floor's right-hand door is locked. Library (Ravil) = 7e6, Banquet Hall = 7e5.
Story after Al's call: stair tower (room 86), blue door on the landing at height -3170 (door 4) -> Dungeon Passage (85) -> door 1 -> room 84: scene 1F7, then the dungeon (area 823): Reynos the jailer has gone mad and beaten Putt; Al takes Putt to the infirmary (`run/In1/last.rss`, `run/Io1/last.rss`). Sound over 66 s: no gaps, clicks or clipping.

**Walkable floor (24 December, night).** `RLF2` file of each area (802 on the disc, all fit): u32 magic, u16 sections, u16 points, u32 offset of the points, u32 offset of the door places (count, then 12-byte entries from +8). Points: 4 floats, w 1 = corner, w 0 = normal. Sections from 0x10 without padding: 0x30 header (u16 type, u16 id, u16 triangles, u16 extra pairs, 3 floats centre + 0, lowest, highest), triangles of 12 bytes (u16 corner a, b, c, normal, flags, kind), then the pairs (4 bytes each, meaning unknown). Corners are relative to the section's centre. Low byte of kind = door number, or door + 100 on the triangle in front of it. `nav.py ROOM from to` finds a way over it; 143 of 145 castle door pairs are connected (the other two need the ladder in the big tower). walk.py `to ROOM` uses it.
`waiting.py STATE`: every area script on the disc whose 'play scene' command would run now with the flags of that state. Named exactly the right room for the dungeon scene (84) and Theresa's (aa, flag 114). It does not see scenes that start by talking to someone or at a door.
Story: dungeon scene ends with General Dynas (plague, to be kept secret) -> Theresa in room aa (2nd floor, area 7df) asks Jack to tell Leo something -> scene at Jack's door in room a5 (`run/Iw1/last.rss`).

**Theresa's errand (24 December, late).** Message for Leonard: his package has arrived. Stations, each found with the game's own data: door of Jack's room (a5 door 4, guard: "towards Sir Ganz's room") -> Ganz's room **b5** (door 2 of the 3rd floor hall b4; b6 is the brigade's meeting room) -> training hall **d0** (flag 113c, basement, through cd ce cf) -> Natalie's room **17e** (door 1 of b4, flag 113d; the talk happens in the doorway, scripts 22/23 of file 0376) -> back to Jack's room **a3** (flag 113e). States: `run/Je2`, `run/Jg2`, `run/Jh2`, `run/Jv1`, `run/Jy1` (each last.rss).
walk.py: `to ROOM` now handles the winding stairs of the Small Tower both ways (run-up in line with a flight going up, none going down; no ways under stairs with less than 190 of headroom; plans again after a missed point or a wrong door). `enter N once` for doors that start a scene, `WALKLOG=1` prints every point. `lines.py OUT TAG` puts the text lines of a run on one picture.

**Dismissal from the knights (24 December, around midnight).** After Theresa's errand: Save / Sleep / Cancel by the bed (`go 31 -135 20,stick FF 80 0.15,press 2000`, then down, Cross, Yes). First sleep: Jasne, Lucian and Larks decide to disband the brigade (rooms bb, ae). Day 7, both brigade rooms empty; nothing waits in any area script. SECOND sleep: Ganz brings the letter, flyer of Theater Vancoor, night in the city (room 1f5, area 411) on the way to the entry test. `waiting.py` cannot see scenes started by sleeping. States: `run/Kf1` (Jasne), `run/Ki1` (morning of day 7), `run/Kl1` (letter), `run/Km1` (city at night), each last.rss.
Leonard leaving his chair in room a3 after some 15 s is the game's own routine, not a fault.
New VU1 program in room 1f5: hash d578cb28 (dump `vu1code_989f4dba2e357563.bin`), translated with 0 instructions left over.

### City at night, tavern, Theater Vancoor (12-25)

* Ganz and Jack meet the drunk Jarvis at the tavern door (room 1f7, area 40e). The duel may be lost; the story goes on.
* Tavern = room 2b1 (area 443, disc file 0882). Ganz leaves only after Jack has talked to all four others: Herz, Jasmine,
  Yuri and Giske. A counter sits in the story flag block at +0x23c, bits 12-14: 4 at first, minus one per person, 0 = Ganz leaves.
* Spots that work (x z, stick): Ganz `-123 4, 40 00`; Herz `104 223, C0 00`; Jasmine `97 -134, D0 20`;
  Yuri `-105 -40, face -175 -75`; Giske `-174 8, 00 24` (across the counter, between Yuri and Ganz).
* The yellow hard-edged star at a kick is the game's own effect, not a drawing fault.
* Theater Vancoor: 1f8 outside/front desk scene (Thanos), 1fb second floor (area 42d). Entry test: Jack with Sergeant Caesar.
* VU1 program d578cb28 first appears in the city at night (room 1f5).
* Room number and disc file, corrected: file = room + 196 up to room 16c (hex), + 195 up to 1b6, + 194 up to 224, + 193 up to 2c6, then + 192.
  the doors that lead back to each other and checked with the door lists in saved states (`engine/roomcheck.py`). Older notes with
  "195 from about 0560" are wrong for rooms from 1b8 on. Beyond file 958 (12-25, from doors that lead back to each other): the distance falls in 13 more steps from 189 to 83 at the last room file, 1082; table `STEPS` in `engine/rooms.py`. File 1002 and the last few have hardly any doors to go by. All tools use `engine/rooms.py` now.
* Entry test: Caesar 1fe (door 4 of 1fb), Gerald 200 (door 3 of 1ff), duel in the training facility 1fc (losing is part of the
  story), Elwen 203 (door 2 of 202, reached through 201). Then Thanos, then 2e4 (area 415): Jack's new home; Ganz has failed.
* Jack's health stays at 1 after the lost duel with Jarvis; Gerald's first hit ends the duel then.
* Hecton Squad: Thanos (1f8) -> squad room 206 (door 4 of 204, basement) -> training facility 1fc: duel with Daniel, lesson in giving
  orders (L1 = command list, L1 again = items), Clive joins (party menu), then home: 2f2, save flag at -158 492 (`go -140 400 30`).
  Sleeping there sets flag 1154: the scene of the first squad job waits in 206.
* Open passages (no Circle, he walks on): door 5 of 1f8, door 1 of 1f8, door 3 of 1f5, door 1 of 2e4.
* The lesson's questions: "Next is..." -> Quit (down), "Are you sure?" starts on the second entry (up first).

### 12-25: cold start, disc key, opening video

- **Every engine change needs a cold start** (`engine\coldstart.sh`, one minute). For a day all tests began from saved states, and two faults
  went unseen: no start at all, and no opening video. `engine\film.sh TAG:GFXTHREAD ...` runs the whole opening video.
- Cold start ended in a jump to 0x909600. An interrupt that arrived while every thread waited got the `$sp` its handler was registered with,
  which is the main thread's stack, and overwrote the return address of f_00115f48. Such interrupts now get a stack of their own, like the others.
- The key of the scrambled files is worked out by the game when it starts, with a small program of the vector unit: the arithmetic has to be that of the console to the last bit, or no file opens.
- Video 7 (sector 564346, 128 s, 3,845 pictures) plays after New Game. The player is f_001af330, the reader thread f_001ada30, the splitter
  f_001ac770 with receivers f_001aeff0 (picture) and f_001ad620/f_001ad540 (sound), the pump f_001af1a0.
- The replaced decode call ran the pump as a nested call. The pump waits for a lock, so the scheduler could switch threads in the middle and the
  decoder went on with a stack that was not its own. A replacement must never call guest code that can wait: set `$ra`/`pc` and come back.
- Doors can play scenes: destination 0 and condition 0x81:FLAG. Game clock: the value at 0x37f850+0x168, 60 a second, a day is 86,400.
- Graphics thread: `PS2X_GFXTHREAD=1` (path 3 and VIF1 with VU1). Village 16.4 to 11.7 ms a frame unthrottled.

### 12-25: renderer (engine\gssoft)

- `gsreplay.exe DUMP.gs OUT THREADS` replays a recording (`PS2X_GSDUMP=PRESENT:COUNT`, then `gsrec2gs.py`) and prints a checksum of the whole
  graphics memory per picture. Compare 1, 4 and 12 threads after every change to the renderer: all must agree.
- Inside a page, a pixel's address is (part of x) xor (part of y), and each part the xor of what its groups of three bits give. True for every
  entry of all eight tables. The eight-pixel loop therefore gets addresses from registers instead of tables.
- Eight neighbours of a 32-bit buffer are every other pair of words in one 64-byte column: two loads instead of eight.
- Soft focus draws the picture over itself, slightly shifted. Lines then depend on their neighbours; shared between threads the result was a matter
  of luck. Such images are drawn alone on one thread, top to bottom. What the real chip gives there has not been compared.
- Squad room (206): 4.2 million pixels a picture, about 15 screens. 6.1 to 5.5 ms in the replay; fast-forward in the game about 8.8 to 8.2 ms.
- Story: day 12 (area 430), flag 1167 set in the morning: scene 1fb waits in Jack's home (2f2). Door 5 of 1f8 is an open passage: walk on.
- Day 12, continued: 2f2 (Yuri fetches Jack) -> Vancoor Square 2a8: flag 66 blocks every door; the last two digits of a door's kind are its
  reaction (20 exits, 21 and 26 "This isn't Ms. Sheila's place", 22 = door 15, Sheila's home, plays the scene). Then Ridley's scene; flag 66 off, evening.
- Day 13: 206, the lunch quarrel; it ends in a duel with Jarvis in the training facility.
- A lost fight without PS2X_TESTHP: "Game Over", logo, title, menus. All there.
- VU1 program 41ef811c is the only one of 30 with an untranslated place (0x0b60: FSSET 0, three SUBz.w, FSAND 0x80: is any of three points on the
  far side?). It needs the sticky sign flag, so FSSET must not be dropped; the interpreter does this stretch, correctly but slower. The FSSETs in
  vu0_69e2f218 and vu0_8258a682 are in routines no known entry reaches.
- The duel over lunch may be lost: Jack then goes along to the pub (Carl's, behind door 11 of 2a8), Gerald takes Jarvis with him; evening. With
  PS2X_TESTHP it never ends (Jack cannot fall, the walker does not get past Jarvis's guard).

**What the story waits for (12-25, day 14).** The master script (always in memory; on the disc it is file 1471, the story director, person 265, 74 scripts) sets the trigger flags; `master.py STATE FLAG`
decodes it around a flag. `scenes.py STATE SCENE...` lists which area script plays a scene and on which flags, `flagrefs.py STATE FLAG...` every use of a
flag, `pkset.py FLAG [STATE...]` the commands that change a flag number. Caught with PS2X_HWWATCH=616238 (word of flags 1240-125f):
- Condition of command 02, kind 1 (`f_002ca070`): bits 0-15 = flag, bits 16-19 = further flags taken with it as one number, bits 29-30 = comparison
  (0 equal, 2 at least, 3 greater; the other word is the value). True = jump. Command 14 = (operation, target, value), `f_002cc180`: = += -= *= ...
- Flags 125b-125d are one number. The scene in the evening of day 10 sets it to 2. While it is above 0 the master script does not set 116b
  (needs 116a, 7:00-15:00), and the next chapter does not start. Who lowers it: open.
- Game time: word [[0x37f850+0x164]+8]: 5184000 = a day, 216000 = an hour. (0x37f850+0x168) runs on without the jumps of sleeping: no clock.
- Solved: the counter counts JOBS. Thanos sits behind the counter of 1f8: `go 125 125 25, face 130 260, press 2000`. The first talk is only his
  introduction ("Huh? My name's Thanos"); talk again: "We've got work for you, kid!" -> Client List (16 jobs in all, each with a rank). Variable 13 =
  job taken, 14 = job to report, 5a = room to go to, 12 = answer of the last menu. The report to Thanos does `125b*3 -= 1` while it is above 0
  (command found in the area script of 42d). First job "Vexatious Vermin" (rats at the Vareth Institute, room 3db, 3,000).
- The glowing sheet on the counter (`go 225 125, face 225 230`) is the party list. After the text closes, one more Cross is a kick: duel with Thanos.
- Vexatious Vermin: 3db, stand at -324 411 in front of the desk (Roche, 33), Circle: scene with Roche and Sayna, then the cafeteria; Daniel appears.
  First fight (cafeteria), then the yellow rat (41b, 1288 health at 0xa507c0) with helpers in the sewers (battle place 1f0): `fight 170 41b` goes for it
  first; Jack does 2-9 a hit, about 6 minutes with PS2X_TESTHP. It gets away, Roche pays, Daniel leaves (`run/Yr1/c.rss`). Then report to Thanos.
- After the job variable 13 = 0 and 14 = 1 (report due). The guild (door 14 of 1f5) is shut at night (2:09): sleep first. The institute is about
  8 minutes on foot; the way back ends after midnight if the job was taken in the morning.
- Report: Jarvis often stands at the counter (142 132); then `go 70 132, face 125 240` and Circle. The counter goes 2 -> 1 on the last line of the
  report, seen in the game (`run/Yx1/d.rss` -> `e.rss`). A Cross too many kicks Jarvis: duel in 1f6, no harm to the job.
- Second job "A Masterpiece of Fantasy" (variable 13 = 14 hex e): Warc's weapon shop 214 (door 13 of 1f5), scene starts by itself; then flags 114c-114e
  and 11a0: packages from three dwarves in Earth Valley (14; rooms 21, 22, 23 behind its doors 9, 10, 11). Way: 1f4, 8, 7f, 4, 31, 14. State after
  Warc: `run/Zf1/g.rss`.
- Quill cursor: leaves a thin ink trail that fades within some 15 pictures (seen when "Accept?" slides in); not compared with PCSX2.
- Lost states: Windows does not tell `run/Zk1` from `run/zk1`. The runs of 12-25 overwrote the older `last.rss` of xa1, ya1, yb1, yc1, zd1, zg1, zk1 and zl1
  named further up (meadow, goblin battle, farm, boss, wagon); those names now hold later moments. walk.py refuses a tag whose folder already holds states.
- Road to Earth Valley (corrects the way given above, made with a wrong room table): 1f5, 1f4, 8, 1, a, 3, 31, 14. In 31: `go 2750 860,go 2823 422` round the tree,
  `to 14` as far as the switchback, then `go -5674 -3695,go -5195 -3700,go -4809 -3678,go -4097 -3594,climb 80 1630,climb 40 1688,to 14`. State inside: `run/ev01/f.rss`.
- Earth Valley, job 2: the three houses open at any hour tried (23:14, 00:35, 09:10). Brockle door 10, Dyvad door 9: `to 22`, `to 21`. Gehrmann door 11 is in the wall
  to Jack's right; `enter 11` turns him the wrong way: from `run/ev06/f.rss` `stick FF 80 0.5,stick FF 40 0.4,press 2000`. After the third package variable 5a = 214.
- Quick way home: dolphin statue beside the gate in 31 (`go -3950 -5700 40,face -4004 -5790,press 2000`); feather 220 pixels/s in a 480 wide picture:
  `stick FF 80 0.3`, `stick 80 00 0.1`, `stick FF 80 0.12`, Cross -> 1f4 "Radiata Lupus Gate Entrance", 6 minutes of game time. State `run/ev15/b.rss`.
- **Next chapter (12-25, day 17, 13:39).** Reporting the second job brings the counter to 0 and the master script sets 116b at once (daily 7:00-15:00). It starts when Jack
  TALKS to Thanos again (`run/ev21/b.rss` -> `run/ev22`), not on entering: "The Hecton Squad's been called up for an assignment"; squad room 206,
  bodyguards for someone of high nobility, Jarvis and Daniel join. The check sits in Thanos's own talk script (guild, 9def48 in `run/ev20/d.rss`), which
  scenes.py/flagrefs.py/evdfind.py do not list: search the memory for the bare flag number (word 0000116b) while the area is loaded.
- Bodyguard chapter, step by step: castle (a0) scene runs by itself, client Raymond, the princess as "Arnold"; 3aa: the bandit guild takes the princess (`run/ev24/last.rss`);
  every exit but 3ac refuses (flags 11b7, 79f); 3ac scene 201 (flag 1179): Jarvis and Daniel fall behind (`run/ev26/last.rss`); then 277 scene 201 (flag 117b).
  `open_scenes.py NEW OLD` names the next stop each time.
- Through the open wall: `go 200 2090 25,go 0 2130 15,go 0 2270 12,go 0 2600 25` (the gap is 70 wide) -> scene and fight against Elmo and Joaquel of the bandit guild (`run/ev39/last.rss`).
- Secret passage in 275 (way 3ac, 26c, 272, 275): stairs down (door 3 -> 277) behind a wall, floor barrier section 2. Switch upstairs in 276: `enter 2`,
  `go 150 1900 40,go 330 1500 40,go 530 1350 25,stick 80 00 0.3,stick FF 40 0.15,press 2000` -> flag 281 on (`run/ev36a/b.rss`), the wall then opens on coming back.
- Reading a room's own scripts: `roomscript.py STATE ROOM [NUMBER...]` decodes them all from the disc, `whosets.py FLAG` lists every room script that sets,
  clears or tests a flag. Floor triangles of kind 200+N (nav.floor, section 1) are the spots where a kick starts script N. Faster than trying things.
- Fights against people (Elmo 55, Joaquel 53): walk.py `fight S` only sees monsters (0x300-0x7ff), so name them: `fight 130 55`. After the win: scene in 275,
  Daniel stays behind, then Jack and Jarvis at a save circle further on (`run/ev41/e.rss`, flags 117c, 117d).
- Way from there to 310 (scene 201, needs 117d): 1a1 door 1 -> 1a2; ladder: `go 3150 1465 30,go 3240 1462 20,stick FF 80 0.5,press 2000,wait 2,stick 80 00 2` -> up (`run/ev43/b.rss`); then 1a4 ...
  1a2 brought a new VU1 program (waterfall), translated as 3cccef32: 3000 of 3000 recorded runs identical, 15 of them this program.
- 1a4 -> 19f -> 1a3 -> 1a0 -> 1a8 -> 1aa -> 310 walks by itself from `run/ev43/b.rss` (`to 310`, about 4 minutes). Scene in 310: ambush, Daniel fetches Deputy
  Gerald, duel Gerald against Nocturne (`run/ev44/last.rss`, `run/ev46/last.rss`). Three VU1 programs new on the way: 38b50a6b, 71f5180b, c1dcb330.
- Open: ambush, picture 15360 of ev44: small patch in one flat colour (31,45,158) between the figures, probably the background colour through a gap; compare in PCSX2.
- After the duel (runs by itself, Cross at each line): Ganz with the bandits, Gerald's sickbed, Jack becomes sergeant (`run/ev51`), then Gerald's lesson about
  links (formations) in 205: Box Link, to be assigned in the menu's new link section (`run/ev55/last.rss`, he waits for it).
- 12-25 13:40: C: was full, 256 GB of it test runs. Pictures, logs and sound recordings of old runs now go to `another drive` (same folder names);
  states stay in `engine\run`. walk.py refuses to start below 15 GB free.
- Links (formations): menu (Triangle), two down "Link", Cross; Cross on a direction, Cross on Box Link, Cross on End; out with Triangle. In a fight: direction button opens
  the box, the same direction again calls the link (`press 0080,wait 1,press 0080`), then attack. Gerald only accepts an attack with the link called.
  Lesson passed: `run/ev61a/last.rss`. Menu, box, red square, gauges and dialogue all work.
- End of the link lesson: "You sure?" stands on "Wait a sec...": `press 4000,wait 2,press 0010,wait 1,press 4000`, otherwise it goes round for ever. Then Jack is free again in
  the training yard 1fc (`run/ev65/last.rss`, day 17, 20:36). Next: 2a8 scene 231 (7c6) and 307 scene 1b0 (11da, by way of Black Town 333).
- 2a8 scene 231 (evening): the "Large Man" looks for Aphelion, then Elwen's office 202, then the next morning at home (`run/ev66`, `run/ev67`). On the way in 3ac: Leona and her glasses.
  The walker's "a fight on the way" right after a lesson in the battle program (image 4 still loaded) is no fight.
- **How the story goes on after a scene that "leads nowhere"** (found after the large man's scene): the master script in memory waits for a flag, then for a *day countdown*
  (flags 698-69b as one number), then for a time of day and a room. After 231 it waits for 7c7: countdown 0, 7:00-21:00, Jack NOT at home (2f2) -> sets 7c8; coming home then plays the next scene.
  Read it with `master.py STATE FLAG` for the flag the last scene left on. Room 307 / scene 1b0 (needs 12a8 from scene 19a) belongs to another strand and was the wrong next stop.
- The cutscene and chapter scripts are in the story packs at LBA 1113661 to 1124480, which the disc unpacker never opened: `storypack.py unpack`, then `storypack.py FLAG` lists what sets or clears a flag.
  The directory in memory (0x682210, one word per scene number) gives the pack of a scene. `played.py STATE...` shows which scenes were played. Some packs begin with a leftover debug jump that fakes flags.
- Scene 200: day 21, coming home (2f2) -> Leonard brings Ridley's invitation (`run/ev74`); castle a0, walk to e1 -> birthday party (`run/ev75`); Jack is put back at ad, and after about three minutes of
  waiting there the elves' graveyard with Ridley, Genius and Zane begins (`run/ev76`). The nameplate beside Jack's front door catches the walker: `go -3330 -900 30,go -3330 -700 25,to 2f2`.
- Silences of 230-247 ms between loud music fall on the black picture of a room change (`gapcheck.py`): the old music is cut and the new one starts. Length not compared with the console.
- `mwait.py STATE` lists what the master script waits for right now (ten waits in `run/ev77`; add ALL to see those whose flag is off). Nothing listed = no timer is running, Jack has to start the next step himself.
- After the graveyard (day 21, evening): Thanos has jobs again. From `run/ev78/b.rss` exactly six presses of Cross accept the first one (Dwight, priest guild, Smilodons; target room 24f);
  a seventh kicks Thanos ("What was that?") and more start a fight. State with the job accepted: `run/ev79/f.rss`. The "clicks" in that fight are the drum hits of the battle music (same waveform every 55.2 s).

**Dwight's job (25 December).** Accepting it sets flag 1e8, which takes Dwight (38) and Grant (40) off their daily routine, so neither is anywhere to be met. They wait in Dwight's room 256: Olacion Order 24f -> door 2 -> side corridor 25c -> door 3 (first corner door is 254, the third 258). The scene is 1fd (pack 1114201) and starts by itself on entering. He wants two smilodon fangs. State during the talk: `run/ev95/last.rss`.
- The way to the Order through street 24e: `nav.py` used to lead Jack into a niche at (-1400,-1522). Floor triangles with both bits c0 in their flags are walls or niches: 236 of 241 saved states with a clear reading stand on other triangles. The route search now makes them dear (`walls`), and `to 24f` arrives.
- `names.py STATE [NAME|ID]`: all people with name, object number and the room they are in now (table of 0x370-byte records, room at +0x4c of the name; letters are 16-bit codes, 28 above ASCII, capitals 6 more). The word before the room is 101 while the daily routine runs and 100 when a story flag has stopped it.
- Floor triangles, corrected the same day: bit 80 alone already means wall or bank (outdoors 81 = grass bank beside the road 01); a low kind byte of 01-63 (hex) is the exit of that number. `nav.py` avoids both unless the way leads there; before, Jack kept walking back out of 31 into d. Room 31 now takes under a minute.
- The smilodon job's second stage has target room `ed` (Ocho region): 25c -> 24f -> 24e -> 230 -> 222 -> d -> 31 -> 3 -> a -> 5 -> ed.
- Smilodons are creature 3e9 in `ed` (3ea is a brown relative met in 5d); 417 rhinoceros, 421 cobra, 483 dragon skulls that breathe fire together with armadillos 3f8. One fight with two of them near (1050,-890) gave the message "Obtained Smilodon's Fang", flags 1df, 29c, 128c, and variable 5a goes back to 24f (`run/eva7/last.rss`, in the next fight). `walk.py` has a new step `hunt ID SECONDS`.
- Delivery: back in 256 (25c door 3) Grant and Dwight take the fang by themselves (`run/evb2/last.rss`, day 22, 20.1 h); variable 13 goes 2 -> 0 and 14 becomes 2 (to be reported to Thanos), 1e8/1df/1254 off, 1e7 on. Way back from `ed` to 222 in one run of 9.5 minutes (`run/eva9`).
- Report (`run/evb5a/last.rss`, day 22, 23.6 h): stand at (155,132) or (36,132) and press Circle; then no Cross, or Jack kicks Thanos (flag 208, duel). Talking once more opens the client list: open are Creatures of the Sewer, Treasure of Goblin Cemetery, Stone of Miracles, The Ultimate Battle (B), Gonovitch's Dilemma (A); done Vexatious Vermin, Smilodon Fang, A Masterpiece of Fantasy.
- Note on `mwait.py ALL`: it shows a flag only once, so a missing line does not mean the script moved on.
- **Creatures of the Sewer (job 3 = scene 195, pack 1113685; client unknown).** Accepted from the client list (`run/evb8/c.rss`: 9 presses of Cross, one at a time; flags 122c, 122d, variable 13 = 3). This belongs to the strand 191-19c; its scene 198 calls 202 (entry 2), so the main story very probably goes on here.
  Way: guild 1f8 door 5 -> 204 -> 208 -> 209, a row of barred gates; gate 05 (door 11, walker does not know it): `go 1030 60 15,stick 80 00 1,press 2000,wait 4,stick 80 00 2,press 2000,wait 3,stick 80 00 1.5` -> 190, short scene (122c). Then 191 -> 192 -> 194 -> 1ae, next scene (122d).
- Scene 202 is started by the master script (entry 4) after flag 120d, a kind of alarm clock with the time in flags 11fc/1201/1207, or after 1131, which 202 itself sets. `mscript.py STATE ADDRESS` decodes a script in memory from its beginning.
- Sewer job, continued: 1ae (scene, flag 122d) -> door 2 -> 1ad "Path of the Spider" -> 1b5 (scene, flag 30c) and at once the fight with a giant slug (451, 3150 health at 0xa71bc0 in `run/evc7/last.rss`) and five zombies 442. Square = volty blow, 10 of the 100 on the gauge; in three pairs of 55 s the slug lost 176/219/195 without and 260/215/260 with every second blow a volty blow.
- The slug falls after about 18 minutes in all (PS2X_TESTHP; it curls the zombies into wheels, poisons and paralyses): Rune Saber, Cure Needle, Luck Berry, variable 14 = 3 (report to Thanos), `run/evf1/last.rss`, day 23, 5.1 h.
  Next in this strand: 197 in 2e4 (flag 308), 198 in 24f (31d, 7c0) and 55 (7bf), then 202.
- Way back from the sewers: gate 05 opens from inside too (`stick 80 FF 1,press 2000,wait 4,stick 80 FF 1.5,press 2000,wait 4,stick 80 FF 1.5` in 209), then `to 208,to 1f8` (`run/evf3/g.rss`). Reported to Thanos: `run/evf63/a.rss`, day 23, 9.3 h.
  After "just doing my job!" no more Cross, or Jack kicks Thanos.
- **Guild jobs are scenes 191-19c / 1fd.** Each job's own pack sets its start flag when it is accepted. Job 7 "Stone of Miracles" (client Kain, second row of the list) = scene 198: accepting sets 31d, variable 13 = 7, target room 24f. Clean state: `run/evg3/g.rss`
  (from the "Accept?" box seven presses of Cross; the eighth kicks Thanos). Scene 198 ends in 202 (entry 2), 202 calls 203.
- Correction: the counter 125b-125d was already 0 before the sewer job, and the master script's wait for 116a is left over from the bodyguard chapter. That the sewer job moved the story on is not shown.
- Kain (24f, scene 198 entry 3, `run/evg6/a.rss`, day 23, 11.3 h): the Stone of Miracles lies in Septem Cave beyond the Adien region; sets 7bf, target room 51. Next part of the scene in room 55. Way: 24e -> 230 -> 222 -> d -> 31 -> 3 -> a -> 2 -> 50 -> 59 -> 58 -> 57 -> 55.
- Test switches (savestate.cpp, off unless asked for): `PS2X_TESTPEACE=1` moves monsters away from Jack in the field: the meadow `d` took 8 minutes with about nine fights, now 13 s. It hides monsters, so walk new ground with them as well at some time, and never use it where a job needs a monster.
  `PS2X_TESTHIT=N`: enemies with at most N health fall at the first hit (brings little in small fights: the time goes into the start and the results).
- Live health record of an enemy: now, most, 0, 99999; before it 4d655279, and six words back a pointer to 0x70 behind itself. `run/hprec2.py STATE` lists them. Slug 3150, ant 46, tapir 18. The creature table (0x6c bytes each, same four words) lies before the first enemy's record.
- Correction, way to 55: through the front entrance 50 door 3 -> 51 (the job's target room in variable 5a) -> 53 -> 52 -> 54 -> 55. 59 -> 58 -> 57 is only the way out: 57 has two levels without a link (ledge at (95,-403,-4870), lower floor at -1170).
  `nav.py` took section 1 of a floor for script spots everywhere; in caves (a, 190, 58, 55) nearly the whole floor lies there. `marks()` decides per room.
- Septem Cave by the front entrance walks by itself (`run/evi1`, 2.5 minutes): 51, 53, 52, 54, 55. In 55 the next part of scene 198: the stone sits on the head of a giant octopus (seven parts, all 467), then the fight. It starts only a while after the last line: `fight 520 467` waits for it, plain `fight` gives up.
  New on the way: VU1 program 4e2acc0c (image vu1code_a8070597266f30b2), used in the first cave rooms (51 or 53), not by the octopus as first thought (and as the commit message says); translated, cold start OK. Compared in `run/evi9` (60 recorded runs of it): 379 of 433 runs identical, the other 54 end at the known gap 0b60, none wrong.
- VU1, small leftover: program 41ef811c branches at 0b48 to an FSSET at 0b60, followed by an FSAND of a sticky flag (0x080). `vutrans.py` does not know sticky status flags, so the interpreter goes on from there ("no entry at 0x0b60"; adding b60 to entries.txt does not help). The result is right; speed in the octopus fight is 16.67 ms per present in four measurements, slowest stretch 20.3.
  To do it: status bits 6-11 collect (or) bits 0-5 of every FMAC result, FSSET sets them, both four cycles later. Count faults with "no entry" as well as "no translation".
- Octopus: body 3065, six arms 388 each. In 8 minutes Jack hit only the arms.
- Octopus beaten (`run/evi7/c.rss`, day 23, 19.4 h; 17 minutes fought for real, the rest with `PS2X_TESTHIT=3100`): Leviathan, Strength Berry, flag 7c0, target room 24f (Kain). Its ink pixelates the picture ("Huh? My eyes!"), portrait and text stay sharp; not compared with the console.
  Way back: `AVOID=57` (57 cannot be crossed), then `to 52,to 50,to a,to d,to 24e,to 24f`.
- **The main story goes on here (day 24, 3.1 h).** Delivering the stone in 24f (`run/evj1/f.rss`; no fight on the way with PS2X_TESTPEACE, about 8 minutes): it is not the stone of miracles, Kain gives it to Jack ("It is your destiny to possess this stone"). Without a break follows scene 202 in room c0: Larks and Jasne about the dwarves' demands (`run/evj2/n.rss`, variable 14 = 7: job to be reported).
  So the job "Stone of Miracles" is the one that carries the story on; the order of the other jobs does not matter for it.
- Scene 202 (`run/evj3`, about 60 lines, cleared run/evj6/a.rss, day 24, 3.7 h): war council in c0 (Larks sends the knights to the dwarves as a bluff), then bf: Ridley and Cross, Ridley speaks the ancient elf tongue, Lucian: "The transpiritation was a success." Afterwards Jack stands outside the Order in 24e; flags 1131, 12b7, 698 on = day countdown 1.
  A state written during such a scene goes back to the scene's beginning; write the next one only after it.
- Street 2e4 from 230 to the guild: a street lamp at about (-2450,-1590) stands on the narrow pavement, `to 1f5` gets stuck there; go by the castle square with `AVOID="2e4 230"`.
- Thanos sleeps at his counter at 6:00 ("Zzz..."); from 8:15 he takes the report: no fee, Jack keeps the stone (`run/evk1/f.rss`, day 24). Home by `to 2e4,go -3330 -900 30,go -3330 -700 25,to 2f2`, bed: `run/evk3/b.rss`, day 25, 7.4 h, countdown 0.
- Then the master script waits (after `05.2 1131`, countdown 698-69b = 0) for 18:00 to 23:59 while flags 34c/34d are 0 (7:00 to 23:59 if they say 2), Jack free (flag 0 on, 63 off, variable 1 = 0), and starts scene 202 again.
  Reading such a wait: time words are hours * 216000 (171240 hex = 7:00, 3b5380 = 18:00, 4f0bf0 = 23:59).
- Day 25, 18:00: the next story scene starts by itself while Jack stands in 2e4 (`run/evk5/d.rss`, room 14, then 16: Cross and the knights outdoors). Afterwards Jack is back in 2e4 (`run/evk5/last.rss`, 18.9 h), flags 3ff, 1133, 1271, 1273, 128d, 128e on, 7bc and 1131 off. Waiting until 20.3 h brings nothing more; the master script now waits after 1133 (tests on 1197 and the value 34c).
- The evening scene in full (`run/evk6`, normal speed, no fault, no sound gap): Dynas and Cross negotiate with Gonovitch in the dwarf village, it fails, Cross orders the attack against Dynas's word.
- **Scene 203 begins when Jack sleeps after that evening** (master script at 7972b8: clears 1133, calls 203 entry 1). From `run/evk8/a.rss` (at home, 20.1 h, day 25) go to bed; next morning person b0 stands in 2f2 (`run/evk8/b.rss`). The next wait is on 115f.
  The tests on 34c only choose the hours; correction to the note above: 34c and 1197 do not have to change.
- Scene 203, first part (`run/evk9`, no fault, two sound gaps of 184 and 235 ms, the second at a black room change): Donovitch at the door, the knights have invaded Earth Valley, Jack goes along. Afterwards he stands free outside the gate in 222 (`run/evk9/last.rss`), flags 1135, 1136, 11b9 on. Room 31 holds the next part of 203 (test on 1136).
- Scene 203, second part: walk from 222 by d to 31 (`run/evl4`, about 6 minutes with monsters, no fault, no sound gap). At the entrance of 31 it starts by itself (`b.rss`: Donovitch and Jack talk), then e: the gate of Earth Valley, held by the knights; the dwarf Baade fights them alone (`d.rss`).
  walk.py dropped the last waypoint before an exit when it thinned the path and gave up 600 short of the door in 222; fixed.
  The rest (`run/evl5`, 392 s): Baade is the earth dragon; Dynas and Cross kill him, he turns to stone and dust; Donovitch goes home, Jack is free in 31. Full speed throughout (23460 presents in 392 s of sound), no sound gap; one 'no entry at 0x0b60' (the known sticky-flag gap, the interpreter goes on). Pictures of dragon, dust and white flash look right, not compared with the console.
- After 203 (`run/evl7/last.rss`, free in 31, day 25, 16.2 h): flag 698 on = day countdown 1, 1137 on. The master script (776be8) then wants Jack in 2f2, sets 1138, and room 2f2 (file 0946.0) starts scene 204. So: home, sleep.
- **Scene 204** (correction to the line above: sleeping at home is not enough). The wait at 792940 sends the script back while Jack IS in 2f2; with the day countdown at 0 he must be outside between 7:00 and 12:00 (sets 1138), and coming home then starts 204: `run/evl9/a.rss` (day 26, 7.2 h) -> `to 2e4`, back `to 2f2` (`run/evm1`, no fault, no sound gap). A Heavy Guardsman: Lord Larks requests Jack's presence this evening. Free again: `run/evm2/a.rss`, 8.1 h, flags 1139 and 1164 on.
  Then the wait at 7b8680 (flag 1164): between 19:00 and 23:59, Jack free.
  Test codes seen so far: 0c = back/jump when equal (room of 26ac = Jack), 84../04.. = time from/to. At PS2X_SPEED=2 the steps to the bed miss (52 short); sleep at speed 1.
- **The fork of the story (day 26, 19:00).** From `run/evm3/d.rss` (2e4, 19.0 h) the evening starts by itself: Ridley in Jack's room (2f2), "Goodbye...Jack.", then the choice "Follow Ridley" / "Meet Larks at the castle" (`run/evm3/g.rss`/`last.rss`; shown at present 59040 of evm3). No Circle presses there unless the answer is meant. Keep `evm3/d.rss`: both sides of the story start from it.
- The evening in full at normal speed (`run/evm4`, no fault, sound gaps of 250 and 439 ms, the second at present ~3290 is natural silence between two ticks of a clock, one tick a second). Ridley has left the knights and wants to see Zane in the City of Flowers. `run/evm4/b.rss` holds exactly the question.
  Answers: Cross = "Follow Ridley" (`run/evm5/a.rss`), Down + Cross = "Meet Larks" (`run/evm6/a.rss`). Then a warning (Nonhuman Side / Human Side) with "Yes! / Er, no", pen on "Er, no": Up + Cross confirms.
- Nonhuman side (`run/evm7`): Jack catches up with Ridley, the guard Charlie recognises her; room 139, "Party disbanded" waits for a button (`evm7/d.rss`). Flags 306, 1265 on.
  Human side (`run/evm8`): Al the castle steward takes Jack to a meeting; room 90, same message (`evm8/d.rss`). Flags 305, 1264 on. No faults (one 'no entry at 0x0b60'), no sound gaps in either, both runs at the same time at full speed (350 s of sound, ~21000 presents each).
- After "Party disbanded" (Circle) nonhuman side: "Ridley joins your party!", Jack free in 139 at night (`run/evn1/last.rss`); human side: free in 90, Radiata Castle 1st Floor Hall (`run/evn2/last.rss`). Next tried: 131 (tests flag 665) and c0 (council).
- Human side, council (`run/evn4`, about 80 lines): from 90 by 8c 8e 9c a2 b8 be to the corridor bf, where Al starts the scene; c0: King Jiorus has the two remaining dragons hunted; Larks asks Jack to join. Afterwards free in ae, outside the castle at night (`evn4/last.rss`).
  Nonhuman side (`run/evn3`): with Ridley from 139 by 132 to 131, fights on the way, no scene there yet (`evn3/last.rss`); door 2 of 131 has an entry that tests 665 and leads to 120.
- Nonhuman side: door 2 of 131 starts a scene in Larks's room ae (Dynas, Cross, Larks; `run/evn5`), afterwards Jack is free in a forest. Human side: after the council free at the castle gate a0 (`run/evn6/last.rss`, 19.1 h).
- Nonhuman side: free in 120, Nowem Region (`run/evn7/b.rss`); next 115 (tests 11ce, on). Human side: from a0 the way `to 2e4` by 91 leads back to a0; use `AVOID="91"`.
- Nonhuman side in the forest: 115 door 2 (to 116) is refused by Ridley while 1265 is on ("We don't have time to wander around"): door entries with target 0 and kind 81 are refusals, those with kind 1 (131 door 2: `1:..665`) are scenes. 114 and 11b are open without a scene. `open_scenes.py STATE` filtered by "needs" not empty names the next place: nonhuman room 42 (scene 2ee, flag 666), human room ab (scene 192, flag 309).
- Human side: slept at home, `run/evo4/c.rss` (day 27, 7.2 h).
- Room 42 (nonhuman side): entering starts nothing; its door 1 (to 36) has the scene (`1:..666`), use `enter 1 once` from `run/evo8/a.rss`. Human side to ab: 230 has no usable door 5 from the street, go with `AVOID="230 91"` by 1f5, 20c, a0.
- Nonhuman side: at door 1 of 42 the scene in b3 (Jasne learns that Ridley has run away, Lucian promises a search; `run/evp1`), then free in 36 with a fight. Next: f9 (scene 2ee, flag 667). Human side, day 27: barricades before the castle, door 5 of a0 gives no answer although its list entry has no condition (`run/evp2/last.rss`, 10.4 h).
- Nonhuman side: f9 door 4 (`enter 4 once`) -> scene at the elves' border: Zane, Shin and Fan seize Ridley; Jack offers to capture Fort Helencia for her life; then Ganz, Rynka and Flau overhear Cross and a knight at the camp (the blood orc was Cross's doing). Afterwards Jack is alone in 100 (`run/evp8/last.rss`, in a fight with frogs). 100 is a battle arena without doors; after the fight he is back in f9 (`run/evq5/z.rss`). Next: 13a (scene 2ef, flag 668).
- Human side, day 27: Thanos tells of an old man crying "Ridley!!" in the pub. Jasne sits at the counter of 2b1; the position in his record is relative to the stool. He answers from (-101, 145) facing (-95, 200), `run/evq6/a.rss`; sets 119e and 1256 (`run/evq6/d.rss`). Circle at Thanos, never Cross: Cross afterwards starts a duel.
- Log: script flags, variables and video memory requests are only printed with `PS2X_SCRIPTLOG=1` now.
- **Fort Helencia (nonhuman side).** 13a door 1 (`enter 1 once`) -> scene 2ef: gate guard, Natalie and Leonard accuse Jack of kidnapping Ridley; fight against both in arena 146, then scene in 141 (`run/evr4/a.rss`). People in a story fight have Jack's kind of health record (now, most, 0, 9999; here 651c9c and 6526ec), PS2X_TESTHIT only knows monsters (99999): `run/weaken.py` writes a copy of a state with such words at 1. The fight was watched for about 6 minutes before that.
- **Wind dragon (human side).** Asleep at home after Jasne -> camp scene, then Al at 4:00: the wind dragon is in Wind Valley, Nowem Region (`run/evq7/c.rss`). The scene is 28b in 11d (needs flag 700, on): 139, 132, 131, 120, 115, 114, 113, 11c, 11d. `run/evr3/c.rss` stands in 115.
- With the quieter log an eight minute run writes 52 MB instead of 364 MB. `run/doorscenes.py` (exits where a scene starts) misses scenes started by areas instead of door entries, as in 13a.
- Low memory stopped a build on 26 December (OneTrainer had 74 GB reserved); a build carries on where it stopped.
- **Fort Helencia, continued.** After the fight Natalie calls the garrison; the light elves Gil, Pitt and Row arrive ("That was our plan from the beginning"), battle in 145, afterwards Jack is in f0 (`run/evr5/d.rss`, day 26, 23.4 h). The battle uses four VU1 programs that had no translation (088f7608, 1bd6e68c, 3bd3e595, 54fe66c2): translated, 38 now. Comparison with the interpreter still to be done.
- **Wind Valley (11c)** is nine plateaus. A winged pole stands behind each of 13 spots (floor triangles 100 to 113 of section 1, no 102): kick it (Cross, only works right beside it, flag 15c is on for some three seconds), then stand on the spot, and the gust carries Jack over (scripts 0002-0014 and 0017-0029). Way to 11d: spots 101, 104, 105, 108, then the bridge. `walk.py` step `gust X Z TX TZ`:
  `gust -109 -2434 -2200 -900,gust -2436 115 -1500 2500,gust -885 2551 1550 3450,gust 2115 3549 4450 4700,go 4378 6640 30,go 4378 6900 30`. Spots 100 and 110 lead to plateaus from which 109 only leads back. `run/evt3/last.rss` stands in 11d.
- In the field Cross does nothing when there is nothing to kick within reach (no kick into the air).
- **Comparison of the four new VU1 programs done:** 990 of 990 recorded runs identical (`run/evt6`, the fort battle). `vunative/check.bat` (six compilers at once) was stopped once by low memory; `vunative/checklow.bat FILE...` compiles one file at a time. After such a stop half-written .obj files are left over (LNK1136): compile everything again that carries the time of the stop.
- **Wind dragon beaten (human side).** 11d: scene 28b, Dynas joins, fight in 11f; Dynas falls, second fight alone against the dragon (record 65ff7c, 4900, heals 4 at a time) and Gil. Watched for more than seven minutes, then finished from a copy with health 1 (`run/evu5in/w.rss`): PS2X_TESTHIT searches from 0x800000 on and misses this record. Afterwards: Lucian's "Cepheid...", the fort has fallen, Gawain with Ridley before it, Jack loses against him, Larks in ae wants the fort retaken (`run/evu6/last.rss`, day 27, 19.0 h).
- **Council of the nonhumans.** f0 door 6 -> f6 (scene 2ef): Zane keeps his word; Jasne scolds Natalie; in 141 Parsec turns out to be the fire dragon, Aphelion (silver) hides in Radiata Castle, Jack and Ridley are to go to Goblin Haven, Coco leads them. Free in 141 (`run/evu4/a.rss`); Coco stands in 13d; next scene 1aa in 134 (needs 11a2, not 1197). 140 door 1 leads to 130, from there `to 13d`.
- **Silence of 203 ms in evu6 (25.9 s) explained:** the scene in Lucian's room has no music, only single noises; one fades out, the next one starts 0.2 s later. Not a fault.
- **Day 27/28 further.** Human side: infirmary with Al, Ganz and Cody on the roof, free before the castle (`run/evu8/b.rss`); slept at home, day 28, 7.2 h (`run/evv1/b.rss`); no scene starts by itself, next Thanos. Elf side: talking to Coco in 13d (stand at 290 440, face 304 535, Circle) leads out to 13a (`run/evv2/last.rss`); Goblin Haven is in the Sediche region, next scene 2f1 in 126 (flag 672). In 134 the walker started the side job of Keane and Marsha ("report back to us"), unimportant for the story.
- **Sediche region, 123 (snowy giant mushrooms):** four mushroom lifts (scripts 11-14, effects "kinokoev01-04"; floor sections e, 13, 18, 1b below; tops at 757 -401 -851, -1506 -645 -1142, -2314 -361 -2612, -3583 -381 -2588). A kick (Cross) sets one going; it waits about a second at the top. Way to door 3 (-> 125 -> 126 Goblin Haven): `go 850 -745 15,shroom 746 -835 -401 560 -800,over -3440 -50 -2480,over -3650 -53 -2700,shroom -3576 -2571 -381 -3760 -2480,to 125`. Mushroom 4 is reached only from the larger red cap (-3641, -2671); from the small one in front of it the step is too high. The other two were not tried.
- Script conditions 1100-1102 (0x44c-0x44e) read bits 0-1, 2 and 3 of the byte at +1 of the script's own record (f_002c7390).
- **Human side, day 28:** Thanos: treasure in the goblin cemetery (Dorse region, 3,000 dagols, flag 30e, job 4); the entrance is sealed, first ask in the library of the Vareth Institute (3db).
- **125 and 126:** from 123 one arrives on the plateau of 125; the lift there goes DOWN: `over -9690 -415 -3140,shroom -9736 -3367 -55 -9960 -3300,to 126`. In 126: `over 860 -80 -740,shroom 748 -835 -402 560 -800,to 122`; on the way to door 2 scene 2f1: Coco turns back, "this place really stinks". 122 is Goblin Haven; next scene 2f1 in 129 (flag 679, door 2 of 122). Free state `run/evw6/d.rss`.
- **Goblin cemetery, library:** 29c (from 3db door 2 -> 28a door 2), on the gallery: `over -540 -255 860,face -540 953,press 2000`: password "Sesame seeds!", flags 30f, 12ac, variable 5a = 153. State `run/evw8/c.rss`.
- **Gawain in Goblin Haven (elf side):** 129: Gawain jumps out, scene fight in 12a (Jack loses), free in 129 (`run/evx1/last.rss`). Exits: door 2 (128) refused while 7a3 is on; door 3 -> 12d. Ridley (Circle at 2790 790): "don't try to talk me out of it. I have to fight the guy." Talking to Gawain (stand 2880 600, face 2900 500) starts another fight in 12a. Script 35 of 3e2 (three-way menu) clears 7a3, 7a7, 7ab, 1144, 1145 and sets 702, 706, 1266.
- **Goblin cemetery (human side):** the spot before the gate in 14c is (-7470, -2376): Jack says the password, the hill opens (`run/evx2/b.rss`). Rooms 153 to 15c in one row (door 2 onwards, door 1 back). 30e/30f are read together as one two-bit number (`1030e`).
- Sound gaps in evv1 (174.1 and 176.2 s: between ticks of the clock at bedtime) and evw2 (105.5 s: room change) are natural.
- **People's health records:** one every 0x370 bytes from 63e05c (Jack = person 1); person N at 63e05c + (N-1)*0x370: now, max, 0, 9999. Gawain (a) = 63ff4c, begins with 350 of 1350.
- **Gawain must be beaten** for the story to go on (elf side). His finishing move "Leo" does 957 and ends the fight whatever PS2X_TESTHP does; afterwards "Is that all you've got", flag 1284, any number of rematches. Watched twice, then won from a copy with his health at 1 (`run/evx8in/w.rss`): flag 62e, "You didn't really kill my father, did you?", story of the water dragon (`run/evy1/last.rss`).
- **Goblin cemetery with monsters** (`run/evx7`, 9 min without PS2X_TESTPEACE): ghosts (48a), spiders (481), skeletons (43c), poison, weakness; no missing program, no unknown entry, no sound gap.
- **Gawain's story and back (elf side):** Cairn killed the water dragon, caught the algandars disease, Zane had him killed, Gawain looked away; he joins. Free in 128 (`run/evy2/last.rss`); scenes wait in 13a (1b3, flag 128a) and 13d (2f1, flag 124c). Way back: `to 123` (arrives on the top plateau by door 4), then down: `over -1590 -638 -1050,shroom -1506 -1142 -371 -1500 -1310,over 640 -412 -785,shroom 746 -835 -112 850 -745,to 13a` (`run/evy6/c.rss` at the bottom).
- **Goblin cemetery, 15c:** ghost king Gobblehope IX (person 122) with skeletons (43c), battle place 16e (`run/evy3/b.rss`). In a fight `talk` only presses Cross; use `fight S 122`.
- **Ghost king beaten** (`run/evy4in/w.rss`: his record 67c1cc = the rule above for person 122, 1650 health; 375 taken off in four minutes, then finished from a copy with health 1). Flags 62e, 1254, 1273, number 30e = 3. `run/evy8/last.rss`; the report goes to Thanos.
- **Treasure of the cemetery:** after the ghost king it still has to be fetched: chest 205 at (983, 447) in 15c: `go 880 447 15,face 983 447,press 2000,wait 2,press 4000`; then variable 13 = 0, 14 = 4 (report due) (`run/evz1/last.rss`). Chests: floor kinds 202, 203, ... belong to scripts 3, 4, ... of the room.
- **Elf side, 13a (scene 1b3):** Jarvis and Daniel want to take Jack home; fight with Gawain and Ridley at his side; Jarvis gives in ("Sir Gawain, take good care of this idiot"). `run/evy7/last.rss`, day 28, 2.5 h; next 2f1 in 13d (124c).
- **Out of the cemetery:** passages without doors (15c, 158): walk.py used to miss the change of room (the jump fell into its own pause) and ran back out; fixed, as were "in X instead of Y" (now plans again) and "door not reached" after a finished path. `run/evaa9/b.rss` stands before Thanos (day 29, 5.1 h; he sleeps until about 8:15; use Circle only, Cross kicks bystanders into a duel).
- **After 2f1 (elf side):** Gawain, Zane, Clarence, Coco sit in 141 and only chat. The next chapter is scene 2f2 (pack 1114886: rooms 133, b2, 173, 141, b3, 141; sets 1286, which opens 1b4 in fe). No room script starts it. The master script in memory (8d8e2c) starts it when 7ad is on, 1197 off and the two-bit number 34c is 2 (rested); 7ad is only named in scene 1a8. (Corrected: those rooms hold chests, not beds; 34c is set to 2 by the common script after a night's sleep, so scenes with this test do need a real bed.)
- **Some chapters start by talking to one person.** The library of person scripts (disc block 0183, one script per person) tests story flags; `persons.py STATE` lists who has something new to say. After 2f1 (elf side) it is Mikey (c9) in 13d, flag 1171: "Mikey joins your party!", on to Algandars Castle (6f, scene 1a8, flag 1172, then 6d, 6b, ea, 13d; sets 7ad, which starts 2f2). `run/evab7/last.rss`. `whocalls.py SCENE [STATE]` lists every caller of a scene; `rawpack.py` opens 522 script blocks that lie uncompressed on the disc (timed scripts of each area).
- On the elf side Jack counts as a traitor: institute mages (2a, 2b, 2c) attack on the road in 132 although monsters are switched off.
- **Human side, day 29:** Thanos takes the cemetery report at 8:30; next job "The Ultimate Battle" (variable 13 = a): list opens with the third Circle press from `run/evab3/c.rss`, then Down, Cross. Letter to Chief Elwen in 202 (scene 19a, flag 115c): fight Ursula's golem at Echidna Gate, 224 (`run/evac3/last.rss`).
- **Golem job done:** monster 43e "Melissa" (3200 health, 825 taken off in four minutes, then finished from a copy with health 1; `run/evac7/last.rss`), report to Thanos (`run/evac8/last.rss`). Flag 119c is on: after the next sleep at home scene 28d (entry 1) starts. `run/dec.py STATE ADDRESS` prints a script in memory with its jumps.
- **Road fights on the elf side:** 132: institute mages (nine minutes watched), then Iris and Herz with bandits. `PS2X_TESTFRIENDS=3,c9` (with PS2X_TESTHIT) lets the helper hit people as well, except the companions named.
- **A night without a new day is the game's own doing (12-26).** Script command `c5.1 dddd hhmm` (handler `f_002da8a0`; the handler table at 0x34fe90 has 16-byte entries, command = index) sets when Jack wakes up. Day `ffff` = today: the function first puts the calendar back one day, the night (`f_00383b70`, step 5) adds it again. The scripts on the disc use `ffff` hundreds of times ("7:00, same day" 52 times). So the day staying at 29 after the sleep before scene 28d is no fault. Found with `PS2X_HWWATCH=<clock address>` + `hwwatch.py TAG`.
- **Scene 28d** (after the sleep): Al sends for Jack, the Large Man (seeks Aphelion) comes along, past the gate guard into the castle: `run/evad3/last.rss` (room 90). Next: General Dynas (door 2 of a0).
- **Ladders:** door entries with target room 0 and a small kind (1b8: places 4-5 and 2-3) are ladders inside the room. Stand on the place, lean on it, Circle; `walk.py` step `ladder N` (tested on both in 1b8: heights -66, -942, -1819). Way of the elf side through the mine: 132, 139, 136, 138, 137, 1bd, 1bc, 1bb, 1ba, 1b8 (`ladder 4,ladder 2,enter 1`), 14, 31.
- **Human side after scene 28d:** the Large Man pays with "Really Funny Money"; Jack refuses other doors while flag 1262 is on ("I shouldn't keep the general waiting"). The general waits in room a9 (flag 681): `run/evad9/a.rss`.
- **The general's scene (human side):** in a9 it starts at door 6 (`enter 6 once`): Dynas makes Jack a knight with a squad of his own choice, Jasne is confined to quarters, the Large Man and Lucian (Aphelion) talk about the changing of the dragons. Then free in 20c (`run/evae2/c.rss`, day 29). Flag 685 waits for the countdown (number 698/699, now 1) and a night in bed.
- **Algandars Castle (elf side):** arrival scene in 6f (Mikey: "sealed with a curse"), 1172 -> 1173 (`run/evae4/b.rss`); then 6d, 6b, ea, 13d.
- `walk.py` `to ROOM` climbs ladders by itself: two places without a room behind them, less than 150 apart and more than 200 apart in height.
- **Algandars Castle:** scenes in 6d, 6b and ea (grave of the elf king) played, 1173 -> 1176; ladder down in 62 (place 3), then door 4 -> 58 on the way to 13d (`run/evae9/a.rss`). `walk.py` ladders now turn Jack by the place's own angle (opposite sense to doors), up and down.
- **Fort Helencia (human side):** the second night brings the scouts (Natalie, Leonard) and Al's orders for midday (scene 28e, sets 69d; `run/evae6/e.rss`). One more night leads straight to room 44 at 15:00: the dragon ambushes the army (`run/evaf2/b.rss`, goes back to the start of the scene). Dynas turning black at present ~2760 of evaf3 is the story (dragon fire), not a fault: only he changes, together with the flames.
- **Disk:** `squeeze.py [MINUTES]` compresses finished run files in place (Windows LZX: .rss 47 -> 15 MB, same contents, read as before).
- **Room 58 from the castle side** (62 door 4) is a niche with a chest; only wall triangles (flag c2) link it to the rest of 58: no way out. Leave Algandars Castle by 6f and 50 (`AVOID=58`).
- **After the dragon:** Dynas is dead, Larks sends Cross and Jack to Fire Mountain, Lucian gives a pendant; free in 20c (`run/evaf3/c.rss`, day 30, 17.4 h). Flag 6fe: scene 28e in room dc.
- **Correction to "niche in 58":** right that it is a dead end (chest: Book of Angels, Cross opens it). The castle's exit is 6e door 2, and it is not locked: it only answers right up against the door (z 1773-1782, not at 1765). Looked like a story lock (flag 1176) until the control runs with the unchanged state opened it as well. `enter` now leans on longer from the second try on. Lesson: several runs of the unchanged state before blaming a flag.
- **Fire Mountain (human side):** 20c -> ... 78, 7a, 79, fe, dc (`run/evaf6/last.rss`), arrival scene, then dd (lava cave, `run/evag1/c.rss`); scene spot at place 3 (-9444,-604,-785), door 4 -> de.
- `run/setflag.py IN OUT +F -F` copies a state with flags changed; `run/flaguse.py STATE FLAG` lists the script commands in memory that name a flag.
- **Parsec, the fire dragon (human side):** dd place 3 leads to the dragon's hall: the Large Man is Parsec. Fight in 102: dragon 10a (record 676f4c, 7,780 health; Jack alone takes off next to nothing; watched some seven minutes, then finished from a copy with health 1). After it he burns away; Cross: "Where is it?"; Lucian: "The fourth dragon... now sleeps." State: home, day 31, 8.1 h (`run/evah2/b.rss`).
- **Pond of 3d (elf side):** passing by starts a side scene with the fairy Fan (`run/evah3/a.rss`). Exit 2 of 3d has no place of its own; `walk.py` now crosses such edges by the floor marks.
- Open: a floor slab in the dragon's hall is much darker than the others (evag8 picture 14880, lower right); not compared with the original.
- **Human side after Parsec (day 31):** no scene waits by itself. Chain read from the scripts: guild job number 10 (hex; case at word 363 of the guild's accept script, sets flag 1198) -> scene 28f in room 19b (pack 1114599, sets 119a) -> home 2f2 sets 687 -> scene 290. Job 10 is "Secret of the Sewer", fourth row of the Client List (corrected: it was on the list all along; accepted in `run/evaj4/b.rss`). Offered now (row: number, target room): The Alien Monster 6, 6f; Please Stop Lord Star 8, 1f8; The Real Ultimate Battle b, 224; Secret of the Sewer 10, 1f8 (this is the story job); Top Secret Mission 12, 44. The open list lies at a2efb4: one word per row = job number - 1. States: `run/evai1/c.rss` (at the counter), `run/evai3/d.rss` (Top Secret Mission taken).
- At the counter use `go 40 40 20,go 130 130 12,face 130 260,press 2000`; in the list Cross accepts, Circle cancels.
- **Mikey's farewell (elf side):** scene 1176 in 13d played: he leaves the party (`run/evai2/c.rss`, day 30, 4.2 h). 7ad and 1177 on. Next is scene 2f2, which needs a night's sleep (34c = 2). Bed on this side: Jack's hideout 148 (13d door 2 -> 133 door 4 -> 130 door 3): `go 70 150 25,go 28 245 10,face -100 245,press 2000,wait 2,press 0040,wait 1,press 4000,wait 2,press 4000`; scene 2f2 starts at once (`run/evaj2/b.rss`).
- 3d door 2: the crossing by floor marks (`edge`) did not get Jack out; use AVOID=3d and leave by door 1 to 40.
- **Chapter 2f2 (elf side) played:** Ridley's fever; Cross has someone questioned; Parsec visits Lucian, who then sends Dynas after him; Shin brings the news to Fort Helencia, Ridley leaves the party, Jack free in 146 (Fort Helencia Passage). 1286 on, next scene 1b4 in fe. Do not press Cross there: the dwarf Naom stands beside Jack and answers a kick with a duel.
- Story flag 0 is on exactly while a scene or conversation runs. The engine's position report carries it (third number of `hp=`), and `talk N` of walk.py stops when it has been off for 6 s (engine not linked and not tested yet at the time of writing).
- Secret of the Sewer: 209 gate 05 -> 190 -> 193 -> 197 -> 195 -> 199 -> 19b.
- **Scene 28f, the frescoes (human side), played** in 19b / 1b3: the "ghost" of the sewer is Genius; the pictures show day and night, the gold and silver dragons, and the end of humankind when the two change places. Afterwards 119a is on, variable 14 = 10 (report due), number 698 is set (countdown, falls with a night's sleep), free in 19b (`run/evaj9/a.rss`). Next: home 2f2 -> 687 -> scene 290.
- 190 door 9 -> 209 only answers from its own floor (z up to 846): `go -400 780 25,go -440 700 30,to 209`; from (-349, 896) beside it there is no answer.
- **Elf side after 2f2:** on the way through 132 Iris (4a) and Herz (4c) attack Jack; with PS2X_TESTHIT also give PS2X_TESTFRIENDS=3,c9, otherwise people keep their full health. One of the enemies steals an item ("Book of Recovery got stolen!"). Route to fe: 132, 139, ..., 1b8, 14, 31, 3, a, ...
- `talk N` with the scene flag tested: stopped by itself after the frescoes scene (cold start of that build: 0 faults).
- **Scene 290 (human side) begins at home** (`run/evak3/c.rss`): Ganz's farewell letter (Void guild, Rynka, Flau; "that man should be called Gawain Rothschild"), then Leonard and Natalie watch the fort in 35c to free Ridley (`run/evak3/e.rss`). No need to sleep by hand: the scene starts on entering 2f2. One silence of 401 ms at a dark change of scene (481.3 s of evak3), longer than the usual 150-350.
- **Elf side, area 78 (Dorse Region):** three goblins (Gob, Monki) attack with a Box Link; blue link lines and the "Box Link" banner drawn, look right, not compared with the console. After the fight Jack offers to take them on, Gob declines (`run/evak4/a.rss`). One 'no entry at 0x0b60' (known).
- **Day 32 becomes day 1 at the end of scene 290 (human side): the game's own slip, not the engine's.** Script command 12 (`f_002cc8d0`): kind 1 stores the clock in a variable, kind 2 sets it from one. Variables 3e8-3f1 are ten values belonging to the script itself (`f_002c7310`, `f_002c7390`). The scene's script (pack 1114609_c38 as on the disc) stores the clock in 3e8 (at 6a4) and at the end (6568) restores it from 3f1, its scratch value, which is 0; the wake-up routine `f_00383b70` then adds one day. Same result in a run without a break in the scene (`run/eval1`, writers named with PS2X_HWWATCH=615fe8). `run/clockvars.py`: 16 of the 18 scripts that restore the clock use the variable they stored it in, this one does not. Not checked on the console. The states evak5, evak6, evak9 are therefore good. The calendar itself has 365 days.
- After scene 290: 688 waits for the countdown 698; a sleep that begins after midnight ends on the same day and does not count, the second one did (698 off in `run/evak9/a.rss`).
- Elf side: scene 1b4 in fe starts on the way to door 2 (`to dc` from door 1): Chief Elwen with the flaming sword (`run/evak7`).
- **Elwen on the bridge (elf side, scene 1b4) played:** duel, "You have grown strong, Jack", then Jack is on the Fire Mountain dc (`run/evak7/c.rss`), on his way to Parsec.
- Human side after 290: 308 is on, scene 197 waits outside the front door (2e4).
- **Scene 291 played (human side, `run/eval3`):** after the night Ridley stands in Jack's room, leaves with Gawain ("the end of the world"), Larks sends Jack and Cross to the Lupus Gate, the nonhumans attack. State inside the scene: `run/eval3/e.rss`; goes on in `run/eval5`. Scene 197 (2e4, needs 308) did not play when leaving the house; 308 and 309 go off when 291 begins. Not explained yet.
- **Dragon's hall (elf side, scene 2f3, `run/eval4`):** dd place 3; one monster fight on the way, then fight against Cross and the knights, Cross kills the dragon.
- Sound: silences of 334 and 368 ms around going to bed (`run/eval3` 71.5 s and 75.5 s), 301 and 418 ms in evak6/evak9. Not compared with the original.
- **Hang in scene after 2f3 (elf side, room b2, `run/eval6/hang.rss`): caused by the test switch PS2X_TESTPEACE, not by the engine.** The switch put actor 428 (guardsman, id in the monster range) 6000 aside during the scene; the script waits for him to have walked his route (command 03, kind 6, flag 2). The switch now rests while story flag 0 is on (savestate.cpp). Earlier scenes played with it may have lacked such actors. New helpers: `run/running.py STATE` (running scripts and the command they stand on; the position is the NEXT command), `run/mover.py STATE ID`.
- Command 03 waits: kind 1 time, 4 motion entry, 6 a character (2 = until the route is walked). Command 89 only starts a motion entry.
- **New VU1 program** (dragon's hall, special attack about present 10800 of `run/eval4`): image c211a201580477d4, translated as 65e01d79 (39 programs now), nothing left out. Recording for the comparison: `run/eval7/vu1.log`.
- Gate battle (human side, `run/eval5`): orcs f7 (3900), fd (2204), fe (2778 health) are persons; PS2X_TESTHIT needs PS2X_TESTFRIENDS there.
- **Comparison of VU1 program 65e01d79 done:** 3000 of 3000 recorded runs identical, 54 of them this program (run by the interpreter when recorded). Built with it, cold start OK (`run/evam2`).
- **walk.py:** `talk` now fights when the story leads into a fight; with PS2X_TESTFRIENDS people count as opponents (gate orcs). Before that Jack only tapped Cross there, and the gate battle took nine minutes without an end.
- **Gate battle and Zane (human side, `run/evam5`):** orcs beaten, Zane (b1) turns out to have the algandars disease, fight, "The vessel has awakened. Soon it will arrive... at the castle of the gold dragon."
- **Elf side after the dragon (`run/eval8`):** Cross's room b2, Ganz tells how he joined the bandits and freed Adele, stays with Jack. Free in the hideout 148 (`run/eval8/a.rss`), next morning `run/evam4/c.rss`; next lead is person script 9 (Gawain, a) with flag 1189: he sits in 141 (935, 574), beside Zane and c5 (`run/evam6/a.rss`).
- **After Zane (human side, `run/evam5/b.rss`):** a silver dragon rises over the city and flies to the end of the world; Cross hunts it with Noire Mouton, Jack wants to follow. Next: scene 293 in 187 (68f on), way 8 -> 1 -> ... -> 186 -> 187 (`run/evam8`).
- **Gawain's test (elf side, `run/evam7/c.rss`):** talk to him in 141 (stand at 939, 460), duel, he gives Jack Cairn's sword, the Arbitrator. Next: scene 1ae in 141 (11c0 on, 1197 off); 7ac waits for a night (34c = 2).
- **Scene 1ae (elf side, 141) must be played before the next sleep:** the bed script clears 11c0 (also 7ac, 7bc, 1254) and turns on 66d, 705, 7c2, 1232-123f, the next part of the story; then scene 2f5 waits in room 3c. `run/evam9` slept first and lost it; go on from `run/evam7/c.rss`.
- **Read-backs from the GS (engine commit b7b1d30):** `f_00268bf0` stores an image from GS memory: VIF1 DMA with CHCR 0x100 (direction bit 0 = to memory), the rest through the FIFO 0x10005000 with VIF1_STAT.FQC. The engine never looked at the direction bit and ran the *target buffer* as VIF commands. Mostly harmless leftovers, sometimes not: `run/evam8` had a noise picture from 60 -> 4f on and 118 times "GS does not terminate" (three repeats did not show it, so the link is the mechanism, not a repeated test). Now the bytes really go to memory; `[gsread]` in the log counts them. Use: 16 x 16 depths (Z24, 768 bytes) nearly every picture in 4f/186, object of `f_002694a0`, two buffers; and four 106496-byte pictures between presents 600 and 900 of a cold start. Before the fix the depths were leftovers (000000, 200000, 70001f), now a slope (00a2f5, 00a2f8, ...).
- Checked with it: cold start OK (`run/evan1`), 60 -> 4f -> 186 with over 5000 read-backs, none short (`run/evan2`), 16.66-16.67 ms per present at four places.
- **Scene 293 (human side, `run/evan3`):** Gawain waits in the canyon 187, duel, dies without telling whether he killed Cairn. Then 18c: scene 294, Cross sends Jack home (`run/evan5/c.rss`, in 18a). Next: scene 294 in 189 (693 on), way 18a door 2 -> 188 -> 189.
- **The spiral at the end of the world (18a)** is a maze over ten rings, and it works as built: ladders carry one number at both ends; places 32-42 with one end only (35 has two) are false ladders that crumble; 24 sand falls (floor sections 42-65; even flag = rim, odd = hole) carry Jack one ring down. A step on the rim starts the pour, it runs about 6 s; step back beyond the rim, wait, cross. The rings also have real gaps (floor flag 82 across the way). **Solution: one false ladder is the way on:** 7, 15, 19, then climb false ladder 38, which drops Jack to (3784, 8203, -2399), the ring with ladder 35 that nothing else leads to; then 35, 20, 23, 26, 28, 30, door 2. The landing places stand in the room's scripts (command 2a.7). ca, cb, cc are treasure chests. walk.py: `to 188` does the ladders and sand falls by itself, `rise X H Z` goes to a point, before it `rise 3053 6250 -1955,ladder 38`.
- **Elf side after Gawain's test:** scene 1ae (141, `run/evan4`): Zane and Ridley ask Jack to win over JJ (e8), the elder of the green orcs, in fa at (3923, 13681). Way out of the fort: `to 13a,stick 40 E0 0.8,go 4900 900 40,to fa` (arriving in 13a Jack stands on the door, a step the wrong way takes him back in). JJ wants his kidnapped friends freed from the blood orcs (`run/evap5`).
- JJ's request (elf side, `run/evap5/c.rss`): free his friends in Borgandiazo, room 77, Desneuf region (11c2 on); scene 1ae goes on there. Way: fort, 36, 42, 113-115, 120, 131, 132, 139, 136-138, Dwarf Tunnel 1bd-1b8 ...
- **The last sand falls of 18a overlap** (sections 63 and 64, beside ladder 30): the rim of 64 lies in the hole of 63. A pour takes about 5.2 s, then 5.3 s quiet (the script waits 240 ticks before it arms again; standing on the rim repeats it). Worked twice, from `run/evaq5/b.rss` (just up ladder 30): `wait 1,wait 4.2,go 2190 -850 40,go 2320 -640 40,wait 7.2,go 2100 -1020 70,go 1850 -1330 70,go 1600 -1560 60` -> `run/evar4/b.rss`.
- **Golden castle (human side):** 188 -> 189, Lucian: "Ridley's consciousness has been overtaken by the elf within her" (`run/evar7/d.rss`); then up the ramp to the top (`over 94 1 -168`), where scene 294 goes on (695, `run/evar9`).
- **Last boss, human side** (`run/evar9/boss.rss`, person a2, 18,000 health): he gets 10 back about every second (green numbers), more than this under-trained Jack takes off (2 or 12 a hit), and below a low health he turns the sky red. To pass: `PS2X_TESTHIT=50000 PS2X_TESTFRIENDS=3`, `fight 200 a2` (the target must be named). The ending follows in room 189 (`run/evat1`).
- **Borgandiazo (elf side):** in 77 `rise 65 1 120,enter 1 once` (two ladders down) starts scene 1ae, then the fight with Galvados (f7, 3,900). **Not with PS2X_TESTHIT:** it takes him to 0 within seconds and he fights on for ever; without it he loses health normally (3,900 -> 3,627, `run/evat2/g1.rss`). The game's own order there is not looked into.
- **Only the first film after a start could play** (fixed): the replaced decode call raises event 1 (the stream pump, f_001af1a0) on an object that
  was taken only at the first registration. The staff roll is the second film of the ending and stayed magenta (the filler for "no picture").
  Now it is taken at every registration (f_001a86f0) and the decoder is cleared. The object is 0xCE500 into the film's player; its table of handlers
  hangs at +0x40 (12 bytes each: function, player, gp). Check of any film: `grep fmv` in the log, `fedBytes` must grow.
- **The human side is played to its end**: staff roll, Jack on the hill, "Would you like to save the completed game data?" (`run/evat9`, `run/evat1/a.rss`
  is the state right after the last boss).
- Correction to Galvados above: the hit switch is not the cause. Without it he also reaches 0 and fights on (`run/evat3/g2.rss`). Open: with
  PS2X_TESTHP Jack cannot lose; without it he lost (`run/evat4`), what follows has not been looked at.
- **Galvados, settled:** the fight has two stages. At 0 health he comes back in flames as f7 variant 1 with the mount fd6 and a health record of its own
  outside the table of people (`run/evau2`: 0x120E2E0, 3,900 again). The game is right; about 14 a hit makes it long. Losing = Game Over, title.
  To find such a counter: `run/fall.py A B` lists pairs (now, most) in which now fell between two states. `run/weaken60.py` sets one to 60.
- The whole ending of the human side in one run (`run/evau1`, 577 s): both films, staff roll complete, epilogue, save screen; no fault, no magenta
  picture, no gap in the sound.
- Elf side after Galvados (`run/evau3/d.rss`): the blood orcs obey the stronger one; back to JJ in fa (11c3 on).
- **Finished game saved and loaded** (`run/evav1`, `run/evav3`): "Save complete" (level 29, 18:40:07, star), from the title Continue -> card 1 -> the file
  offers Continue ("Start from before the last battle") / Strong from Start; Continue brings Jack back in his house. Strong from Start begins a new game with the book and the opening film (`run/evav5`, no fault; what Jack keeps has not been checked).
  Loaded from a saved state of the title screen, not from a cold start. walk.py waits for a Jack, so on the title press through
  `run/TAG/TAG_pad.txt` with `drive.py SECONDS TAG force PS2X_LOADSTATE=...`.
- **VU1 gap 0b60 closed** (program 41ef811c): `vutrans.py` follows the sticky flags from an FSSET to the first FSAND that asks for them, across stretches,
  by a ninth entry in the pipeline state. A product-sum in between ends it (its product's flags stick too and MAC lacks them; then the interpreter takes
  over). 2366 of 2366 recorded runs identical, 27 instead of 37 us a run. Known programs left without a translation: none.
- Elf side: JJ and the green orcs join (`run/evau9/d.rss`, 11c4 on); next scene 1ae in 141 (fort).
- Elf side after JJ (`run/evav4`): Zane in 141, then a night's sleep in 148 (1197 off, 34c = 2) wakes Jack early (66d on, `run/evav6/c.rss`); `to 3c` starts
  scene 2f5: the knights attack the fort, Ganz defends the gate; battle in 12f against 425 and 438 (`run/evav7/fight.rss`).
- Second wave: Cross (person 106, 1,297) with 426s (`run/evav9/now60.rss`). At low health he uses his finisher (1,141 in one blow: Game Over even with
  PS2X_TESTHP). Past him with `PS2X_TESTHIT=5000 PS2X_TESTFRIENDS=3,c9,e8` and `fight 200 106`; then a scene with Gawain (`run/evaw2/b.rss`).
- After Cross: Dynas orders the withdrawal, Gawain and Ridley hold Jack back, Lucian "It is time" (`run/evaw2`, 0 faults, no sound gap). Jack then stands in 133
  (`run/evaw2/d.rss`, 7ae-7b8 on) with no scene open: Ridley, Gawain and Zane are in 141.
- **The fort after the attack: talk to 13 people.** The scene sets a four-bit number at flag 7b5 to 13 and shuts the gate (7b0); the clock stays at 12:00 and
  sleeping changes nothing. Every person's script takes 1 off after the first talk (repeats do not count); `run/talkcount.py STATE` prints the number.
  In the fort: 133 Franz c1, Ganz 2, Vladimir a5, Dyvad aa, Serva bd; 135 Naom ad, Marsha c3; 130 Grigory a8, Coco c5; 134 Keane ba; 13d Gil b3,
  Clarence bc, JJ e8; 141 Zane b1; 138 Sarval 91, Sora 93. walk.py has `chat ID` for this: beside the person (nav.py), Circle, Cross only while their
  portrait is up (a second object of the same id at 0,0), because a Cross too many is a kick.
- The thirteenth talk (Zane, `run/evax4/a.rss`) starts the next scene by itself: "the vessel awakens", Ridley leaves, Cross kills Dynas on the bridge, Genius.
- Then (`run/evax4/c.rss`, 148, gate open, clock running) sleep once: at 20:00 the farewell with Ridley under the tree in 3f, then Larks makes Cross general and
  sends him to retake the fort, Lucian leaves the castle (`run/evax5`).
- Elf side, last stretch: back to 148, sleep; at breakfast Zane says Ridley and Gawain have gone to the end of the world; the silver dragon passes over the city, Cross
  hunts it; Ganz joins at the gate and Jack starts in 36 (`run/evax6/d.rss`, 674 and 1288 on, 0 faults). Open: 1b5 in 186, 2f7 in 18c (same road as on the human side).
- **The way round the city** (elf side: exit 44 -> 333 is shut by 704/11bd): 36, 42, 113-115, 120, 131, 132, 139, 136, 138, 137, 1bd-1ba, 1b8 (`ladder 4,ladder 2,
  enter 1`), 14, 31, 3, a, 2, 50, 60, 4f, 186: two runs of 575 s, `run/evax8`, `run/evax9/f.rss`, 0 faults. `run/ways.py STATE FROM TO` prints the open way and
  which shut exits lie on the direct one. Ganz (2) fights along: PS2X_TESTFRIENDS=2,3,c9,e8. After an ambush magenta imps dance round the party: same outline as
  the status icon on the portrait, so taken for the game's own status sign (not compared with PCSX2).
- **187, elf side:** Gerald (d, 1,605 at 0x64099c) duels Jack "for the honor of Theater Vancoor" and lets him go; then 18c: scene 2f7, Cross (2,305) with three 426
  (`run/evay1`, `run/evay2`, start of the fight `run/evay2/x1.rss`).
- After Cross (elf side, `run/evay2/d.rss`): the silver dragon kills Cross, "Young hero! I shall..."; Jack and Ganz go on together. Next scene 2f8 in 18a (67a on).
- Spiral, elf side (`run/evay3`, 0 faults, no sound gap): scene 2f8 at the entrance (67b, 12aa on), then the known way up to ladder 30 in one run (`run/evay3/e.rss`).
- **Golden castle, elf side:** sand falls first try with the known timing (`run/evay4`), 189: Lucian sends Jack and Ganz up; `over 94 1 -168` starts the last scene:
  Ridley and the gold dragon, Lucian = Aphelion, Gawain falls; last boss again a2, now with Ganz at Jack's side (`run/evay5/boss.rss`).
- **Elf side played to its END** (`run/evay6`, 576 s from `run/evay5/boss.rss`): Aphelion beaten, Ridley lives, staff roll with film, epilogue at night, "save the
  completed game?" screen. 0 faults, no magenta picture, one 218 ms gap in the sound. With `run/evau1` both sides of the story now run through to their end.
  All of it with test switches on (health, blows, truce): nothing said about difficulty or about long play without them.
- **Without test switches** (`run/evaz1`, `run/evaz2`, from `run/evax6/d.rss`): 36 -> 132 with real fights, poison, level-ups, 0 faults; in 132 Jack is beaten: Game Over, title.
  His bag was empty: L1 opens the items, without any it opens the orders to a companion. Healing checked again (`run/evaz4`): Herb Extract 20 -> 89 of 89.
  Gerald's Dual Wave Blade plays in full (`run/evaz3`), and losing to him leads to the same scene as winning.
- **Finished save from a true cold start** (`run/evaz5`, `run/evaz6`, card copied from evav1): title puts the cursor on Continue by itself, "Loading complete", Jack's Place; 0 faults, no gap.
- Keane's shop (134, `chat ba`) works: list, amount, total, "Continue?"; accessories only. Dwarfun General Store (18) at 15.6 h on the elf side: open, but no keeper; not looked into.
- Real play with the full party (`run/evba2`, `run/evba3`, no switches, side by side): medicine 20 -> 89, fights won, level-up, a skill learned, 0 faults.
- Purchase at Keane's completed (`run/evba5`): 69075 -> 66675, Saint's Trophy 1 -> 2.
- `run/evba4` (no switches, 375 s, 0 faults): Jack ran in place before a bear for minutes. Not the engine: the walker pushed him into the edge of the path. From the same state (`evba4/a.rss`) other directions work: `trek D0 20` and `trek 80 00` start the fight with the bear (`run/evba7`, `run/evba8`), `trek FF 80` leads back to Ganz's "that's not the way" (`run/evba6`). The bear beats the level 2 party easily.
- **A whole leg without switches** (`run/evbb2`, `run/evbb3`, 360 s, 0 faults): bear, snake, three goblins won with medicine, Jack level 2 -> 4, picnic scene, gate scene, Earth Valley (`evbb3/b.rss`). One 248 ms silence, at the room change.
- General store early (day 1, 16.3 h): Yevgeni is in; three Herb Extracts 1839 -> 1689, own 0 -> 3 (`run/evbb5`). His absence on day 33 (`evba1`) goes with the story: person record +0x70 is 1 for people in play, 0 for those taken out. All 14 dwarves are 0 at the fork (`evm3/d`), 10 of 14 later on the elf side, with most of the city (230 people). Read from saved states, not compared with PCSX2.
- **Launcher and controller** (`PLAY.bat`, checked minimised and muted): boots to the title with the whole poem, 0 faults; a state as argument works, about 60 presents a second. Input goes `dbcman.cpp` -> `ps2_iop_host.cpp readPadState` -> `ps2_pad.cpp`; `Stubs/Pad.cpp applyGamepadState` is not used by this game.
  `ps2_pad.cpp` used to read only the first device; now all four slots, only with the window in front (`PS2X_PAD_BACKGROUND=1`: always), and logs `[pad] device N connected: NAME` ("Xbox Controller" on this PC). At rest Jack does not drift. The D-pad walks as well as the stick. Not tested: real presses on the controller, sound by ear.
- **The real window, looked at for the first time** (`winshot.ps1 PID OUT.png show`; `soft_p*` pictures come from the renderer and do not show it). Three faults, all left from the old port: the debugger was open at the start; a makeshift hook (`PS2X_SKIPFMV` not 0, override of f_00383af0) laid `extract/fmv/Attract.mpg` over the window for 65 s without sound, over title and loaded states; the picture was 640x448 dot for dot, unsmoothed.
  Now: `PS2X_SKIPFMV=0` in `drive.py` and `play.py` (boot reaches the title the same way, cold start OK), 1280x960, 4:3 (`PS2X_SQUAREPIXELS=1`: old shape), F11 full screen, Esc must be held 1.2 s, quitting waits at most 2 s for the game thread. F5, F8, F6 (about 2.3 times normal speed) and WASD checked with `postkey.ps1` (window messages to that window only).
  Title left alone: after about 30 s the game plays its own film with sound (about 65 s, 0 faults), then logos, poem and title again.
- **The player's way in the real window** (`PLAY.bat saves`, keys as window messages): all six saves of the PCSX2 card listed (the card itself unchanged, same md5), No. 5 and No. 6 loaded, 60 presents a second with the window visible, menu with the party of four fine. Window title "Radiata Stories" (`PS2X_TITLE`).
  `run/evbb9/party.rss` = save No. 5: Jack level 51 with Gene, Marietta, Romaria, day 27, Jack's house. Good for fights without switches.
- **Level 51 party without switches** (`run/evbc1`, 567 s, 0 faults): home, city at night, Heliforde Gate, Dova Region 31 and back through the city to 139; several fights won, Jack still 1172/1242 in the last one seen. Three silences of 231-248 ms at room changes.
- **Saving from play** (copies of the card; `go` to the bed is not needed from `evbb9/party.rss`, just Circle): overwrite asks with No first, writes only that file (`evbc3`); an empty slot likewise (`evbc5`).
- **Clock fault found by it:** sceCdReadClock (sid 0x80000593, function 1) was answered with "1" and no time, so saves carried date zero and Continue put the cursor on an older file. `cdvdfsv.cpp` now returns the time, in Japanese time like the console. After it the newest save is chosen and loads from a cold start (`evbc8`, `evbc9`).
- **Clock, checked against the decompiled code:** f_00101e40 = sceCdReadClock (function 1, 16-byte reply, copies 8 bytes from +4); its only caller, the thread f_00136400, reads it over and over and keeps it at +0x24..+0x2b of its object. The many calls are this polling.
- **Party, further legs** (`run/evbd1`, `run/evbd2`, no switches, 0 faults, no gaps): 132, Tria Region, vineyards, Solieu Village, lake shore 3d; four more fights won. Door 2 of 3d stays a weakness of walk.py (`edge`).
- **Open picture questions, looked at again (12-26, 15:50):**
  Pink imps after an ambush: settled, the game's own. Colour (255, 28, 255), not the filler (255, 0, 255), with the outline of the status icon on the portraits; the filler would fill whole rectangles.
  Dark slab in the dragon's hall: two such slabs are in view from another camera (`run/evbd6`), with painted shading (92 colours) and clean edges; probably the floor's design. Recording `run/dragonhall.gs`.
  Blue patch at the ambush: flat (31, 45, 158), about 400 pixels, seen again from `run/ev44/d.rss`. Recording `run/ambush.gs`.
  `bash compare3.sh` plays these and `run/tunnel.gs` in PCSX2 when the graphics card is free.
- **Party to the dwarf city** (`run/evbd7`, 243 s of sound, no switches): 31, up the cliff, 14, 18 (general store). Fights on the way won, 0 faults, one 232 ms gap at a room change. Yevgeni's Buy/Sell/Quit opens (`c.rss`), so he is in on day 27.

## Better than the console (12-26, asked for by the user)

- **Trembling.** The game draws 576x416 into frame buffer 187 and copies it, in 18 strips, into a 224-line buffer (117 or 304) per field, the source shifted by 0 or 0.875 lines in turn. On a television that is interlacing; on a monitor the picture hops. `GsSoft::copyToDisplay` keeps the picture as it was before that copy and `full()` shows it. Still scene: mean difference from picture to picture 3.5 (hops) before, at most 0.25 after. `PS2X_INTERLACED=1`: as before.
- **Resolution.** `PS2X_SCALE=2`: four renderers take the same packets, shifted by half a pixel (`setShift`), and their pictures are interleaved to 1152x832. Renderer 0 has no shift and works in the game's own memory, which stays bit-identical (five recordings). Rules: a sprite showing something already drawn, or a texture dot for dot, is not shifted; triangles that read a drawn picture get their coordinates taken back. `gsreplay DUMP.gs OUT THREADS SCALE ROUNDS` times it: 8 to 13 ms a picture on average at 2x (single pictures up to 24 ms), against 4 to 7 ms at 1x. In the engine 16.7 ms per present held in rooms, in the city and in the dragon fight.
- **Loading.** The disc answers at once; the pause at a door was about 55 black ticks, one piece loaded per tick. While the picture is black and the room number has just changed, the clock is let go (`g_loading`): same door 1033 -> 402 ms. Black pauses in the story without a new room keep their length. `PS2X_FASTLOAD=0`: off; `PS2X_LOADLOG=1`: a line per pause.
- Freezes of 0.5 to 0.8 s seen in walks are walk.py's own snapshots (`look.rss`), not the game.
- `PLAY.bat` has all three on; `PLAY.bat plain` is the console's picture and pauses. Test runs stay at 1x unless PS2X_SCALE is given, but progressive: pictures are 576x416 now.
- Not yet seen: the real window at 2x (someone was at the PC).
- walk.py on the way to 78 goes back and forth between 7 and 4 (`run/evbd8`): a weakness of the script, not looked into.

### 12-26, evening: widescreen, save anywhere, turbo, quick start (all asked for by the user)
- **Loading:** at doors only one picture in three is drawn behind the black: 379 -> 272 ms and 903 -> 768 ms (rooms 18 -> 14 -> 31). `profload.py` samples only while a room loads.
- **Widescreen:** the game's own setting (Settings, Screen, 16:9) is bit 1 of `[0x37F9B4]`; `f_00276f30(0x37F850, on)` sets it and sets up the cameras. `EeScheduler::followWindow` calls it when setting and
  window shape differ, also after a save is loaded. The picture then fills 16:9, else 4:3. So choosing the other one in the game's menu is undone at once. `PS2X_WIDE=auto|1|0`; unset (test runs): left alone.
- **Save anywhere:** `player_menu.cpp`, `savestate.cpp`, `savepack.cpp`: F7 or both sticks pressed in; one file per save (`run/play/saves/*.sav`, 9-18 MB: head, preview, packed state). It is a saved state, so a change
  to the layout of the engine's own data makes old files unreadable (they are refused, not misread). Written as `.part` first; quitting waits for it. The game's own saves are files in `run/play/mc0`.
- **Turbo:** F6 or the right stick pressed in; 3x wished, one picture in three drawn, sound played faster instead of being cut. Measured: 158 ticks/s in the dragon fight, 90 in the forest (room d), where the VU1 thread is the limit.
- **Quick start:** `PS2X_QUICKSTART=440`: Start is tapped behind a black window; the title menu stands 1.8 s after the window opens (before: about 50 s). `PLAY.bat logos` shows them.
- The game does not react visibly to L3, R3, Select in the field (`evbg4`); L3/R3 are no longer passed on to it.
- `wintest.py`: the real window, hidden, with keys sent only to it, and pictures of what it shows. Use this instead of waiting for the PC to be free.

## 12-26, late: settings page, 21:9, game menus lead to the save menu, faster turbo

* **Menu** (`player_menu.cpp`): pages Save / Load / Settings. Settings: picture shape (fits the window, 4:3, 16:9, 21:9), resolution 1x-4x (changes while running), turbo speed, full screen, logos. Kept in `PS2X_SETTINGS` (`run/play/settings.ini`).
* **Hooks** (`PS2X_OWNMENUS=1`, `dispatchGuestBranch`): pause menu row 6 "Load" (`f_0040ffb0`) opens our Load page; its last row leads to the game's own memory card page. Settings > Screen (`f_00417a00`) opens our Settings page. Both are reached by a jump through a thunk, so the hook returns to `ra`.
* **21:9**: `widepatch.py` patches constants in the generated (git-ignored) runner files. Run it again after a regeneration.
* **Cost of resolution** (gsreplay, `still.gs`, renderer alone, per picture): 1x 7.8 ms, 2x 13.3, 3x 27.1, 4x 40.3. In the forest the game ran at 38 ticks/s at 3x and 22 at 4x (needs 60).
* **Turbo "as fast as possible"**, ticks/s before -> after: shop 135 -> 165, forest 94 -> 133, dragon fight 145 -> 166.
* **Trap:** resting VU1 completely in undrawn pictures was faster still (181/143/182) but destroyed the "Game Over" letters for good: entry 0x678 starts texture transfers the game makes only once. Only the loop at 0x880 of four checked programs is left out. `PS2X_VU1TRACE=1` lists per entry what it leaves behind; use it before adding a program.

## 12-26, evening: the graphics card draws (Vulkan)

* `gssoft/gs_kernels.hlsl`: the GS as compute programs, one HLSL source for Vulkan and Direct3D 12 (`kernels.bat` -> `gen/`). Per 16x16 tile the primitives are gone through in order, so the console's drawing order is kept. Depth in doubles, edges in 64-bit integers, 1/q corrected to the last bit.
* `gs_gpu.*`: common to both interfaces; knows page by page who has the newest memory (own / stale / dirty). `gs_vulkan.cpp`: the thin device layer. `GsSoft` still reads the packets and decides what may be drawn together.
* Choose with the setting "Drawn by" (`renderer = 1`) or `PS2X_RENDERER=1`; default is the processor. Falls back by itself if Vulkan can't start (fallback not tested).
* Checked: `still.gs` at 1x gives bd4c949dc310faf4, the software renderer's checksum. In the game: forest, shop, dragon fight, Game Over, menus, quick save/load, switching while running, 0 faults.
* Speed at 4x, card shared with another job: forest 21 ticks/s on the processor -> 60; full turbo 145-147 there, 153 in the dragon fight.
* Open: comparing the other recordings; primitives that read their own surroundings (soft focus) use a snapshot, which may differ from the software renderer; window through Vulkan; Direct3D 12.

## 12-26, night: companions, Jack by the computer, DirectX 12

* SELECT / Tab: tap = play the next companion, held 0.4 s = everybody by the computer (setting `battle`). `player_battle.cpp`; hooks at 3A3300 (pad brain), 3A15A0
  (script brain), 3D5A80 (a script asks for a move by sort), 3D5960 (may another hit follow?), 3D0340 (fight over).
* Scripts are file type 8 of a person, number 1. Jack has none and borrows one by weapon (item record +4: 0 one hand Elwen, 1 two hands Ganz, 2 axe Ridley, 3 spear Gil);
  checked against the item names. The scripts are 81-98 % alike. They ask by sort: 64 hit, 65 finisher, 66..69 / C8 / C9 help; help that is not in the list ends a script for good.
* Method 110 of the body: move -1 = next hit of the equipped combo (what the attack button does), -3 = Volty, 0..9 = one attack directly.
  Equipped combo: bytes at [[fighter+70]+9C]+10 (five, FF = empty), then 0A = Volty. Jack's style (`kStyles`) uses only -1 and -3.
* Tests: PS2X_BATTLELOG=1, PS2X_JACKWEAPON=0..3, PS2X_JACKCOMBO=8,2,5,3,6.
* Direct3D 12 (`gs_d3d12.cpp`) is the backup of Vulkan, the processor the last resort, also when a card fails in play.

## 12-26, late night: the card shows its pictures itself, and the television look

**The window.** Vulkan and Direct3D 12 put each finished picture straight into a child window over raylib's (`gs_window.cpp`, `GsDevice::window`). Films and the F1 panel still take the old way
(card, memory, OpenGL). The renderer never waits for the window: what the window has no time for is passed over. The first attempt stalled for another reason: skipping `UploadFrame` also skipped
`latchHostPresentationFrame`, which is what orders the next picture. Menu, notes and the turbo sign are drawn into a transparent picture (`playerMenuOver`) that the compute program LOOK lays over
the game's; while the menu is open the picture is shown again and again, so settings can be judged at once. `PS2X_GLWINDOW=1` = always the old way.

**Soft shading** (setting `shading`: 1 on, 2 strong; off = the console's picture), kernel LIGHT in `gs_kernels.hlsl`, Vulkan and Direct3D 12. For every pixel of the finished scene
12 samples around it are taken from the depth picture (24 bits at base 0; the menus keep letters in the top byte), and what fills the space above the surface darkens it. Distance = b / (value - a),
a and b at `+328` and `+32C` of the room's eye `[[37F268] + 94]`, pixels at distance 1 at `+300` and `+314` (`player_light.cpp`). Moment: `GsSoft::queue`, when the game reads its scene for the first time
to make the glow or the blur; text, portraits and bars are drawn later and stay as they are. Left out: sky, what is over 90 m away, near-black surfaces (the empty dark around a room is walls).
Weaker and shorter close to the camera, where the flat faces of the figures would show. Each of the N x N instances turns its samples another way. 12 samples up to 2 x, 8 at 3 x, 6 at 4 x.

**Light from lamps** (setting `lamps`: 1 on, 2 strong), kernels LAMPS and LIGHT. The game's own lamps (`light.md`) mostly only throw shadows and do not stand where the lanterns are, so what glows is
taken from the finished scene: LAMPS goes through tiles of 32 x 32 pixels, and where something is brighter than a threshold (100 + 160 x the room's light) it notes place, size and colour in `temp`, 64 at most.
How large a lamp is, is asked around its middle, not in the tile: otherwise its strength would swing by up to 68% when the camera moves it over the tiles (now 15% at worst, `pulse` test with drawn shapes).
LIGHT adds them up for every pixel: facing, distance (r² / (r² + d²), r = 120, as the game's kind 2), divided by the room's colour at `room +1460`, which the picture already has in it.
Cost of both at 4 x with `LIGHT=12 gsreplay`: field 9.3-10.5 -> 12.1-13.2 ms, `e1` 10.9 -> 11.5 (quiet) and 17.2 -> 18.9 (busy computer). Off: memory equal to the processor's in two recordings, Vulkan and D3D12.

**Television look** (setting `tvlook`: 1 aperture grille, 2 slot mask, 3 shadow mask), kernel LOOK in `gs_kernels.hlsl`. The idea is from "Sony Megatron Colour Video Monitor" by MajorPainTheCactus;
the files read state no licence, so nothing was copied. Each line is a bell-shaped beam, summed over the whole pixel (no uneven lines at 3.46 pixels a line), wider where it is brighter. The mask is
made of single screen pixels; light it takes is given to the lit stripes, and what the screen cannot give there goes to the dark ones. Measured at 2560 x 1440, mean light per colour: without
0.1546 / 0.1617 / 0.0454, SDR look 0.1547 / 0.1617 / 0.0455, HDR the same after scaling. HDR10 is used only while a look is on and Windows has HDR on; white = Windows' SDR brightness, peak = what
the screen reports (`[window] the screen: ...`). `PS2X_HDR=0` or `PS2X_HDR=white,peak` for tests. Not shown on films, nor with the processor as renderer.

**Tests**: `wintest.py ... --aside` (a real window beside the screens). Sizes, all three looks, switching renderer inside the menu, quick save, turbo: fine; 60 a second at 2304 x 1664 alone.
Not tested: full screen on a real monitor, how HDR looks to the eye.

## 12-26, late night: own textures

`gssoft/gs_textures.*`, setting `textures` (0 own, 1 replaced where there is a picture, 2 the same and save), folder `engine/textures` (`PS2X_TEXTURES`), instructions in `textures/README.txt`. Vulkan and
Direct3D 12 only.

**How the game uses textures** (measured): only palette formats are real textures, 8 and 4 bits, each loaded in one piece as 32-bit pixels at 0,0. Everything direct-coloured is something drawn (shadows,
glow). Format 2C at base 1760 is the picture itself read through a palette, for the cel shading: 240 to 360 uses a picture. Later loads may cover part of a texture whose rest is still used, so the
content is numbered when a load is complete, not when it is used. The menus keep their textures (1B, and 24 / 2C in pairs) in the top byte of picture memory at base 0 and load 17 to 19 MB of them again
for every picture; that byte is tracked as a memory of its own.
**Name** = content number + palette number (25 characters). **On the card**: a pool of 768 MB, only if there are files; the oldest make room; smaller versions are made on loading.
**Checked**: forest, battle, title, settings page, status menu; same files put back = same picture as without; marked ones appear with both cards; switching during play, save and load; 58 to 60 a second
at 2304 x 1664 alone. `PS2X_TEXLOG=1` prints counts. Not checked: large sets that overflow the pool, a real pack.

**Found on the way**: the status menu ran at 32 a second (40 with the processor) because loads in format 1B were written pixel by pixel; now 55 to 60.

## Frame rate and right-stick camera (2026-12-26)

`player_view.cpp`; settings `fps` (0 as the console, 60 default, 120), `camera` (0 right stick, 1 both, 2 L2 / R2), `camspeed`, `camturn`. F7 menu, pages Picture and Play.

**Frame rate.** The game moves everything by the step at 0x37F330 (1 = 1/60 second). Battles wait for a second vertical blank because of bit 0x20 of 0x37F9C7; the bit is hidden from that one test
(0x141720 to 0x12B780). Above 60 the scheduler adds beats between vertical blanks and the step becomes a fraction. Only in free play (image 3 or 4, no scene open: bit 0 of [[0x37F9B4]+0x10]): scenes
count pictures, the story book at the beginning was over at once at 120. The battle camera moves in whole steps, so its speeds are stretched for one step a picture and put back before the game sets them.
If 30 vertical blanks take more than 0.55 s three times running, there are 60 for 5 s, then 10, 20 ... 60 s. (Lateness against the clock is no measure: a loading stall leaves it behind for good.)
**Checked** at 0 / 60 / 120: walking 76.8 units in 8 ticks (60, 120), running in battle 9.5 a tick, a dash 9.6 a tick, camera by stick, R2 and R1, victory and results, New Game, quick save and load, turbo,
changing it during play. Speeds with another job at 99 % of the card: 120 in the field and 110 to 118 in battle at 1152 x 832; at 2304 x 1664 it falls back to 60, as on the results screen.
**Camera.** Only in battle; in the field it runs on rails laid for each place and no button ever moved it.
**Judder.** The window's thread read the display address while the game was already flipping: 40 of 60 pictures in the field were new, now 60 (`PS2X_NEWPICS=1` counts them).
**Not checked**: a real controller, jumping at 120, long play at 120.
Test tools: `PS2X_PAD_TEST`, `PS2X_PAD_TESTFROM`, `PS2X_TICKDUMP`, `PS2X_TICKPOS`; `wintest.py` step `pad`.

## L2 / R2 in battle, and attacks of the companions (2026-12-26)

**L2 / R2** = the fighter before / after in the game's list of our side (f_003b6c60), only with setting `camera` 0; SELECT as before. Read from the wire (`g_padHeld`), because `player_view.cpp`
hides both from the game.

**Attack sets.** `f_203846c0` loads them from the library of file kind 4 (index by person, SLZ type 3, magic 0CPA, version 20a). Head 0x40, then records: +0..2 key (0 in the 2nd and 3rd = fits all),
+3 number of motions, +4 n of the matrix, +5 combo of five, +A length, then the matrix n x (n + 1) (only Jack), then attacks of 16 + 60 x hits bytes: +0 motion (25 + attack, 75 Volty), +2 hits,
+4 reach, +6 kind (0 hit, 1 shot, 3 and 5 help, 6 / 7 others), +7 form; in a hit +14 (hex) the strength as float. In memory: object 0x15E378 at [[fighter + 0x70] + 0x9C], combo at +10, person +30, key +34.
Jack's combo comes from story flags (table 0x372680, by weapon; `f_203851c0`), the others' from the record. `attacks.py STATE` lists everybody, `attacks.py write STATE` makes `player_attacks.inc`.
**Ours** (`player_attacks.cpp`): setting `attacks<person hex>`, one hex digit a place, f = empty, -1 = as on the disc; the same for all saved games. Written into the object in battle for people of the party
([0x37F9B4] + 0x838, three places of 4 bytes). Offered: kinds 0 and 1 that do harm, and what the disc's combo has; 197 of 215 people have something. A script that asks for a hit gets -1 (next of the combo);
casters' scripts never go on after an attack, so they get the places one after the other. Help (sorts 66 to 69, C8, C9) is left alone.
**Checked**: Ganz by the computer 0 0 1 1 0 in full, Genius 2 0 2 in turn, both led by the player, change and reset in the middle of a fight, party page in a room, quick save, 60 and 120, cold start.
**Not checked**: other people in a fight, Ridley's changing records, chains by the player beyond the third attack, a real controller. "Strength" is the file's number, not measured damage.

## Healing and support on SELECT, borrowed attacks (12-26)

**L3** (until the evening of 27 December: SELECT tapped) = the next of the three places for help (page Attacks, setting `support<person hex>`, digit a = the big spell); held = the computer plays everybody. L2 / R2 change the fighter; when the
setting `camera` gives them to the camera, SELECT held + L2 / R2 do it. Up to three taps wait; a refused start is tried again for a second.
**How the game begins help**: method 110 (`f_20399d20`) for moves 0 to 9, 111 (`f_2039a620`) for the big spell (motion 14), 112 (`f_2039a3f0`) for kinds 6 and 7. +7 of the attack (form) = for whom: 0 a friend,
1 oneself, 3 enemies. **For form 0 the target given to 110 does not count.** The caster has to aim at nobody ([self + 0x94] = 0); then the motion asks his BRAIN for the friend: `f_203a1480` for scripts,
`f_203a0cf0` for the pad, and that one always returns 0. We answer there with the friend whose share of health is lowest (for a cure somebody with a condition, method 21). While that lasts `f_203a3300`
is not run, it would aim at the enemy again at once.
**Borrowed attacks**: 18 people have no normal attack (17 of them do have a big spell). They get Jack's 0 to 2 as numbers 1 to 3 (0 is a support move of Marietta and Belflower), default 1, 2. Nothing is copied: `f_00304dd0`
(motion archive), `f_0028c880` (makes the motion) and `f_00385180` (what the hit does) are sent to Jack's tables. The computer leaves these people as they were until the player chooses a combo for them; then it takes turns with the spell.
**Checked**: Romaria heals Jack 385 -> 633, then Gene 213 -> 356, the same with 120 asked for; Genius himself 83 -> 149; Marietta support move, spell, borrowed combo by pad and by computer, damage; menu; quick save and load; end of the fight; cold start.
**Not checked**: the other 16 borrowers, cures, kinds 6 and 7 (method 112), what kind 5 does (the menu only says "support"), Jack with other weapons as the lender, a real controller.
One run of four with the same steps ended early under load (`zo3`), not explained; the repeats were good. `PS2X_TESTHURT=1` = our side begins with a third of its health, monsters keep theirs.

## Levelled spells, own spells on Circle, all options in Settings (26 December)

* **Spell list built in:** `docs/mage_spells.csv` -> `spells.py STATE.rss` -> `player_spells.inc` (187 rows, 36 mages); code `player_spells.cpp`. A mage knows, of each spell, the strongest rank its level allows (level: person's record +25; the table of records begins at `[37f9b4]` + 2837c, in one old test state at + 2807c).
* **Foreign spells:** motion and events are cut from the owner's pack (`f_002abb70(store, person, c01, 80000000, 0, 0)`; the last two arguments must be 0, else it only answers 2 = "is there"), the hit from a set made with `f_003846c0`. Pieces lie in low memory 14100-74000, 84000-9f000, a2000-ff000 (mark at 14000), are kept by the engine and laid in again after a state is loaded. Objects a spell starts are fetched by the game itself when they start.
* **Numbers:** attack 40 + k = motion 225 + k; a spell with motion 14 of somebody who has a big spell runs as that one (method 111). `spellsHook` answers 304DD0, 28C880 and 385180. Hits are fetched by 3AD400 (flying things) or 3AEB60 with -1 (contact with the caster); both end in 385180, so strength and healing of the list count.
* **Circle:** for mages the places of the page Attacks in turn, without a choice all attack spells learned. Only Belflower (58) still borrows from Jack. **Select:** healing spells, shields, then other help. **Computer:** `begins()` puts a learned spell in place of the one the disc gives.
* **Menu:** "Settings" (entry 5 of the pause menu) opens the page Picture; its last row goes on to the game's own settings. New: `steady`, `loading`, `volume`, page Spells.
* **Checked:** each of the 32 distinct attack spells touched the enemy (cast by Marietta, `PS2X_TESTSPELLS`, `PS2X_TESTNEAR`), all six healing spells healed 20 % or 30 %, Barrier Tornado seen, Leaf Barrier only started; 120 pictures, quick save and load in a fight, victory, menus, cold start; faults 0.
* **Not checked:** each mage with their own body and staff (only Marietta, Romaria, Genius), what the ailments do, learning a spell by levelling up in play, Belflower, a real controller.
* Test switches: `PS2X_TESTLEVEL=60`, `PS2X_TESTSPELLS=2f,<rows>`, `PS2X_TESTNEAR=<distance>` (Marietta only).

## Mods for rooms (26 December, late)

`player_mods.cpp`, setting `mods` (page Play, off at first), folder `PS2X_MODS` (play.py: `radiata-godot/mods`; format in its `docs/modding.md`). `f_0023a480` builds every room from the scene tree (FSS) of its
graphics file; just before it runs, `playerModsHook` corrects the entries (only for the calls at 2758f4 and 275f24, rooms). Read anew at every door.
**Entry:** +04 parent, +08 mesh, +18 entry whose mesh is shared (0 = its own), +24 inverse turn, +34 place, +44 size, +54 / +64 / +74 the same for its own mesh only, +50 always 1.0: 3f800001 there marks "corrected".
**Checked:** all 862 rooms outside the game (`radiata-godot/tests/check_engine_mods.cmd`); in the game Jack's room with mods on and off, menu, leaving and returning, faulty files, processor and Vulkan, cold start; no faults.
**Not checked:** other rooms in the game, scenes that move an object a mod has moved.
**Pictures of mods** (Vulkan and DirectX 12 only): `gs_textures.cpp` gives each picture the converter's name, first 12 hex digits of SHA-1 over its RGBA pixels + "(h, w, 4)", at the first full sight,
and takes `PS2X_MODS/<mod>/textures/<name>.png` unless `textures/replace` has one. Switching mods on or off counts at once. `PS2X_TEXLOG=1` prints the names. Checked in rooms a3 and a5: all 71 room pictures named right, no faults.
**Figures** (files 1083 on, `0001`): format in `radiata-godot/docs/formats.md`.

### Window and screen resolution (26 December)

* `player_window.cpp`: settings `window` (0 windowed, 1 borderless, 2 full screen) and `screen` (width * 10000 + height). Full screen switches the monitor to that size; borderless always has the screen's own. F11 = between windowed and the last large one. A size is used only when Cross is pressed.
* "Drawn at" (`resolution`): 0 = automatic (`PS2X_SCALE=0` in play.py), the fewest pixels that fill the window's height; the processor stops at 2 x. Taken up during play at the next moment where the game may stand still.
* Checked: windowed 1280 x 720, 1920 x 1080, 2560 x 1440, from the menu and from the settings file; automatic 2, 3, 4 x. Borderless, full screen at 2560 x 1440 and 1920 x 1080, F11 and a start in full screen checked on the real screen (`wintest.py --shown`): 120 Hz and HDR stay, the desktop's mode comes back. raylib's own switch took 180 Hz and lost HDR, so `player_window.cpp` calls GLFW itself. Not checked: Alt+Tab out of full screen, a second monitor.

### Buttons (26 December)

* `player_buttons.cpp`: 30 actions (pad, D-pad, walking, camera, hotkeys) with two keys and one controller input each; settings `key1..`, `key2..`, `pad..` + the action's word. `ps2_pad.cpp` only asks it. Page Buttons in our menu; an input that is used already changes places; arrows, Enter and Backspace always work there; Esc cancels, Esc held quits (fixed).
* Tests: `PS2X_PAD_RAW=<file>` holds controller codes, `wintest.py` step `raw 7 35`. Checked: swapping, clearing, cancelling, reset, restart, sticks exchanged, a hotkey on the controller, a fight with other buttons, cold start. Not checked: a real controller.

## The bridge to Godot (`player_bridge.cpp`)

Only with the environment variable `PS2X_BRIDGE=5317`: once per vertical blank room, camera and the matrices of every loaded figure go to this PC's port as UDP packets.
Godot (radiata-godot, `docs/bridge.md`) draws the same moment. Addresses and packets are described there.

## Companions: names, moves and ability (12-27)

- **Page Status, a companion, Cross** opens our page Attacks for that companion (the original does nothing there). `playerStatusHook` at 4147F0; page object: +0x14 people, +0x18 their numbers, +0x28 which one.
- **Names** of moves come from the disc (`movenames.py`: the "0FDC" pieces of 0197/0009, "RMF1" text) into `player_names.inc` and `player_abilities.inc`.
- **Ability**: person record +0x64 (skill 1..39), level +0x65. The byte alone only changes what the page shows. The effect is an entry in the list `[0x37FE88]+0x60`, made when somebody joins (2773B0 -> 2DFA70 -> 2DF980); at the start of a fight only the enemies get theirs. So `abilityWorks` exchanges the entry as the game does in 3C5360: 2E4970(list, 0xC000, who, 0, 0xF000, -1) until it is negative, then 2DF980(list, who, 0).
- 403A20(page) draws Status again; the page is known from 404DB0, its +0xC8 is the object of 4147F0.
- While a fight is counted (381680) everybody has the own ability again, so Jack learns the right one. The own one is kept in the setting `own<hex>`.
- **A mage's Circle during a cast** is kept for three seconds, one press.
- Checked: Auto Cure heals 10 at a time in a fight; Max HP Plus 715 -> 1015, still 1015 after a fight, 715 again with the own ability; one press / two presses of Romaria = 1 / 2 casts.
- A fresh fight in seconds: `run/evbd1/look.rss`, the enemy stands beside Jack. `ENGINE_EXE` lets wintest.py use a private copy of the program.

## Vibration (12-27)

- The game asks which motors there are (dbcman address 0x01038002, one byte: 1 small, 2 big) at its first vibration, then sends the values packed in bits, lowest motor first, to the services 0x8000131E and 0x8000131F in turn (address 0x0103400B). The driver used to answer "none", so nothing was ever sent.
- The game's own switch (pads `[37F1F8]+298`) is off in the saved states looked at; the row "Vibration" of our menu (setting `rumble`: 0 off, 1 weak, 2 as on the console, 3 strong) sets it on every read of the controller. States saved before this hold the answer "none" at +2AA; the engine clears +29C so that the game asks again.
- `player_rumble.cpp` stops the motors when the window is not in front, the menu is open, or the game has not read the controller for 0.3 s.
- Tests: `PS2X_RUMBLELOG=1` writes the values down and leaves the real controller alone. `run/zvs/v.rss` is a state with a vibration of 60 pictures just started. Checked with it: off sends nothing, weak 80/96, console 160/192, strong 255/255, and all end with 0/0. A DualSense on the cable accepted the reports. Real kicks (Cross; Albers in run/uc1/b.rss, Clive in run/aj3/c.rss) send big 200 for ten pictures, as their scripts say. Not tried: XInput, DualShock 4.

## Page People (27 December)

F7, page People: who is where at this hour, how many doors away, and the way. Lists: friends, who is here, at most 3 doors away, everybody (290).

* **Where from:** the records of the people (field.md): room +84 (low 10 bits, 0 = nowhere), friend bits 3-4 of +1D. The table is [[[37FE88] + 54] + 20]. The game moves everybody by their day plan, so the page only has to look.
* **Names of the rooms:** each room's file has a packed block `RMF1` with its texts; the first is the name shown on entering. Header: `RMF1`, ce, 0, size, count, size, then the places of the texts; a text is its length, 0, letters of 16 bits. 795 of 885 rooms have one. Digits are ASCII + 29h, small letters + 1Ch, capitals + 22h; 1 = space, 15 `,` 17 `?` 21 `'` 24 `(` 25 `)` 37 `-` 45 `&`.
* **Way:** the doors of all rooms from the disc (1,652); 43 of 43 doors in the memory of 14 rooms were in the table. 115 door entries have no way back, a few of them leftovers (castle, 4th floor -> a house in Nuevo Village); the page takes those only where nothing else leads. Whether a door is open just now is not looked at. From places reached only by script no way is known.
* Not known: who can become a friend at all. `record+1c.4` in the scripts asks for "is a friend"; the scripts that set it were not found by that name.

## Shadows from lamps (27 December)

Settings `lamps` 3 and 4 (F7, page Picture: "on, with shadows", "strong, with shadows"). For every pixel a lamp reaches, 20 steps are taken towards the lamp (`gets` in
`gs_kernels.hlsl`); if the depth picture has something up to about 75 cm in front of the ray, the lamp's light is held back there. Only the light the lamp ADDS is taken away, never the
game's own. Limits: only what the camera sees throws a shadow; the last 50 cm before the lamp are left out (its own frame).
Cost with recordings at 4x in `gsreplay` (`LIGHT=0101`, the fourth digit): field 11.4 -> 12.4 ms, wide 16.4 -> 17.1 ms a picture (two runs each, nothing else running).
Checked: Vulkan in seven places, DirectX 12 in one, walking past a lantern; 0 faults.

## Short shadows from the sun and moon (27 December)

Setting `sun` (F7, page Picture, "Shadows from the sun"): 0 off, 1 on, 2 strong. Grass, planks, rails and rocks throw short shadows outdoors; the game itself gives only figures one.

**Which light** (`sunOf` in `player_light.cpp`): the strongest light of kind 0 in the list at 37f260 that is on, throws shadows and has darkness (+284) 22 or less. Darkness was 20 in all
outdoor places among 36 saved states, 25-50 in halls and tunnels: that number tells outdoors from indoors. A room that has 20 all the same would get shadows. The names in rooms.csv do not
help: several "rooms" are open country. The direction goes through the camera's matrix (+2C0). Strength follows the game's, so at night (.015) it is about a third of the day's (.040).

**How** (`shaded` in `gs_kernels.hlsl`, part of LIGHT): 16 steps, up to 70 cm towards the light. Something 1.5 to 24 cm in front of the ray holds the light back. It fades with length,
on faces turned away, beyond 20-50 m, and nearer than 8 m (none under 3 m).
Tried and dropped: things 60 cm thick (upright smears behind legs); no fade near the camera (hard edges across the flat faces of figures in talk scenes); only slanting light (no effect in
fights, where the sun stands overhead).

**Limits:** only what the camera sees throws a shadow. Under figures the game's own shadow gets slightly darker: its mark in the top bit is wiped before the next figure, so it cannot be asked.
Nothing in states whose list is empty (some scenes). Hardly visible at night and where there is little grass.

Checks: off = memory equal in `field` and `wide` (processor, Vulkan, D3D12); soft shading alone = equal to the code before. With shading AND lamps on, `gsreplay` differs from run to run; the
code before does the same, cause not looked for. Cost at 4x (`LIGHT=10001` against `10000`, five runs each): field 10.8 and 10.9 ms, wide 15.5 and 15.7: within the scatter.
Seen in the game by day, evening and night, in three fights and walking, D3D12 in one place; 0 faults. Flicker while walking, measured on pictures one after the other with the movement taken out (what is left over, mean of all patches): grass at night 2.16 off, 2.28 on, 1.91 strong; by day 3.03 off, 2.55 on, 2.56 strong (three pairs only). No more than without; the shadows stay with the grass. Evening looked at again after the last tuning.

## No more grain in the shading (27 December)

LIGHT looks in a few directions only, others for every pixel; one by one the pixels were grain, seen at 4x round boots and on smooth stone. Now it takes two steps: LIGHT writes shade, sun and lamp light
into the buffer `temp`, CALM takes the mean of 20 places within 2.4 console pixels, across all instances and only on the same surface, and then colours the picture. Grain of the shade alone in `field` at 4x: 2.29 before, 0.64 now;
its mean .68 and .65. Off = memory equal as before (Vulkan, D3D12). The same recording now gives the same checksum each time.

## Soft shadows of figures (27 December)

Setting `shadows`: 0 as on the console, 1 soft (6 cm), 2 very soft (12 cm); kernel SOFTEN, `GsGpu::soften`, called from `GsSoft::queue`.

**How the game draws them**, once for each figure and light, in the scene itself (base 5984, 32 bits):

1. A full-size plain rectangle, mask 00ffffff: the top byte of every pixel becomes 70.
2. The shadow's body, mask 00ffffff, depth test "greater", texture = the picture itself as T4HH with a palette: counts up and down in the top four bits. 80 and more = in the shadow.
3. A full-size rectangle in strips, plain, blend 44, only where the top bit is set (DATE, DATM), FBA on: colour 13 33 2b, opacity 33 of 80.

**What we do:** step 3 is left out and SOFTEN runs over the part of the picture that step 2 touched. For each pixel it asks 56 places around how many lie in the shadow. The reach is the same on the ground across and in depth, and places on another surface (boots, walls) don't count.
The places are taken from the fine picture, all N x N coarse ones together: with whole console pixels a level edge moved in blocks of four.

Checks: off = memory equal in `field`, `ambush` and `wide` (processor, Vulkan, D3D12). Cost at 4x too small to tell from the scatter (15-16 ms for `wide`, 11 ms for `field`, card busy with something else).
Not touched: the second kind of shadow, a body pressed flat (monsters, animals), and shadows painted on the ground.

## Looking around while walking (27 December)

Setting `look` (page Play, on). `player_view.cpp`, `lookAround`. It uses what camera.md found out: on a rail the game writes eye and target anew in every picture.

* `Camera_Update` (278e30) has placed both and calls `Camera_SetShape` (27a3f0): there the target (+20) is turned round the eye, 15 degrees to the sides and 7 up or down at most, softly in and out. The eye is not moved, so it cannot get into a wall.
* The next `Camera_Update` begins: the game's own value is put back, unless somebody else has written there. Scripts never read ours.
* Only in mode 3, not in fights, not while the player may not act, and not in conversations: there the view swings back even with the stick held. How we know: the message window `[37fe80]` + b5 is ff when nothing is up (the game asks the same way, `Any()` in `Jack_Update`; right in 17 saved states).

Seen: five places, through a door and into a conversation with the stick held, battle camera as before. In small rooms one sees that there is nothing beside them; more than 15 degrees also loses Jack.

## Own music, and the echo (27 December)

**Own music** (`player_music.cpp`, setting `mods`). `Music_FetchSamples` (13a870) calls 13ad90 when both halves of a block are there. Then stream +50 = the samples, 1024 left and 1024 right, stream +1c0 = the number of the block; we write ours over them. The piece comes from the manager `[37fe30]`: +50 the place that plays, its number at place x 14 + 4; while a piece starts (+68 = 6) from +40. Our own count goes on by itself; the game's number is only used when a piece begins or goes on after a pause.
`PS2X_MUSICLOG=FILE` prints the first 400 blocks and writes their original samples.

**The echo works** as sound.md describes it. Read out of the sound chip in five saved states (registers at 24169cf of the file): cave type 5 at 12287, castle type 4 at 16383, dwarf shop and a fight at 8191; both cores on, effect inputs from the right voices.

## What companions may choose, and settings only in the game's menus

* **Attacks:** only those of the record that fits the companion now (key part 1 = byte +77 behind the head of the person's record: 1, 3, 5 ..; Ridley gets better ones in the story).
* **Accessories for companions (user's wish, 12-27, `player_worn.cpp`).** The game's page Status and its list "Select item to equip", for lines of kind 3 and the free line. Tried from the pause menu: put on,
    a second one, swap, take off, Jack's own list, a thing lent to somebody absent. Things move between the persons' lists (record +b8, all saved); bit 5 of an entry's last byte = lent by the leader.
    `Guest::call` must not be used for anything that makes objects: `operator new` lets another thread run (`[alloc] interrupted`), and the call is lost. So we prepare the list and let the game's function run.
    The menu's word at +458 is a **pointer** to the chosen entry, not its number.
    In a fight it counts: Gene's EVA is 96+10 with the Thief Bangle, 96+0 without (`run/evwo2`, `run/evwo3`, same walk). Three minutes of play each with two parties: 5 fights, 0 faults (`evwo4`, `evwo5`).
* **CP, as with Jack (user's wish, 12-27).** The game's rule (`f_003fcc20`, `f_003fd4d0`): a weapon carries CP (item table, 28 bytes each, bits 3-6 of the word at +18; bits 7-10 = kind of weapon), a move costs CP
  (0FDC record +a, 12 bytes). Jack's moves cost 1 1 2 2 3 3 3 4 4 4 with all four kinds; his weapons carry 4 to 15. Everybody else (except person 108) has 0 in both, so theirs are ours:
  * Cost by strength: up to 80 % 1, 110 2, 150 3, 200 4, 300 5, above 6; no strength on the disc 3. A spell costs what its first rank does.
  * Limit at the level they have at the start of the game (`player_levels.inc`) = cost of the full combo of the disc, a mage's = the spells known then. It grows to 15 at level 99 along the curve of what Jack can carry:
    4 at level 1, 6 at 10, 8 at 20, 10 at 35, 11 at 50, 12.5 at 70 (from the shops' stock: 4 to 6 CP at first, 8 to 10 around level 20). Who learns a spell gets the CP for it.
    When a level brings CP, "CP UP" stands on the level-up panel of the results screen, in the orange of the raised values (`playerLevelNotice`, instead of `f_203fb390`): MAX HP (part 3, line 14) is written
    again with a line of ours, "MAX HP" first because the first letter stands where the part is, then place, size and colour codes. Seen for 9 -> 10 and 6 -> 7; nothing at 10 -> 11, 7 -> 8 and for Jack.
  * Up to five moves. By hand the next press must fall between the first blow and order 03 of the motion.
  * Only while the player plays them. The computer keeps the programmed combos; its mages cast the spells learned, in turn.
* **Ability:** their own, or one that Jack has learned (story flags 708 + 3 x (k - 1), three bits, and the one he uses now), at his level. The own level is kept in the setting `ownlevel<hex>` and comes back with the own ability,
  also while a fight is counted up. Older choices that are not allowed are passed over and stay in the settings.
* **No F7 window any more**, also not by pressing both sticks. Our pages open from "Settings" and "Load" of the pause menu, from a companion's Status page, and from "Continue" on the title (`f_10386b00`) when a save of ours exists.
  Leaving that page sets the title back to step 31, as the game's own page does.

**Checked:** Ridley with four attacks chosen got two, Clive one; an ability Jack has not was refused; Jack's Luck Plus level 2 on Ridley, the own one came back after the fight; title: back, memory card, loading a save.
Ridley at stages 5 and 7: four attacks, a fifth one chosen is dropped; a mage's page.
**Not checked:** a real controller, a companion's level going up while an ability is lent.

### Colour in turbo, and the game's own progressive mode (27 December)

**Turbo looked yellower.** Leaving pictures out caused it, not one of our additions: with all of them off, on the processor, the shift was the same.
* The game's after-image (`+4478`, 207420) lives in a small picture of its own (page 1e4, 128 x 256) that is carried from picture to picture: what was in it, weaker, plus the scene's pixels with alpha below 128, times 130/130/80 (yellow).
* In a picture left out the scene buffer still holds the finished picture, whose alpha the glow has wiped to 0. So all of it went in, and the next picture shown had the tint everywhere.
* Now `GsSoft::queue` leaves the small picture alone in pictures that are left out (`m_trail`). Turbo minus normal, mean R/G/B: rope bridge +4.7/+5.0/-1.9 (areas up to +9) -> +0.0/+0.0/-0.0; recording `field.gs` +8.8/+9.5/-3.7 -> 0.
* Checked with the user's settings: four places by day and night, two rooms, a cave, a fight, 3x, 8x. Without turbo the memory checksums are the same.
* A second fault: with `steady` off, turbo showed torn pictures (VU1 left the scene out, the renderer drew it all the same). `steady` is gone now, see below; turbo leaves pictures out in the progressive mode as well (155 ticks a second in a room, 150 in the usual mode).

**The game has a progressive mode.** Cross and triangle held at power on (`Title_StartButtons` 10381550) lead to its question "Switch to progressive scan display?": square 16:9, circle 4:3, cross no; then cross within 15 seconds.
`Video_SetProgressive` 124150 notes it at 19e9c4 and calls sceGsResetGraph(0, 0, 50, 1). On the console it is off at every start. **Ours is always on:** `steady` was given up as a hack. `player_progressive.cpp` sets the flag before StartUp reads it and changes saves made in the usual mode after loading.
* It draws the same 576 x 416 picture as usual. Usual: copied twice into 224 lines, one per field. Progressive: copied once into 640 x 448. No extra detail is drawn.
* At a higher resolution `copyToDisplay` makes this one copy with more pixels. `steady`, now removed, did the same with the copies for the two fields.

| same room, additions off | vertical detail | trembling between pictures |
|---|---|---|
| console's usual picture | 1.17 | 2.30 |
| game's progressive mode alone | 0.95 | 0.28 |
| `steady`, resolution 1 | 1.29 | 0.43 |
| `steady`, resolution automatic (2x here) | 2.71 | 0.51 |

(The trembling left over is the room's own movement.) The table is why higher resolutions still use the finer copy. A state carries the mode it was made in.
* `copyToDisplay` knows the copy into 448 lines: menu pages come out identical, the room differs by 0.08 of 255, native recording `real1.gs` goes from 640 x 448 to 1152 x 832.
* After such a change the new buffers are shown once before anything is copied into them: `g_holdPictures = 2` (player_progressive.cpp) keeps the last picture on screen. SMODE2 cannot tell, it has changed before the first picture.
* Movement between pictures, walking in a forest, processor, resolution 1: 0.006 lines on average, 0.17 at most; usual mode 0.40 / 0.82.
* Speed: 60 ticks a second alone, as before. 
* **After-image and the number of pictures: no need to correct.** It does fade once per picture, but with the settings of the story (`+b0` 5dc88180, `+11c` 0.2) only 0.73 x 0.2 = 14 % are left one picture later. Scaling it by the time step
  (fights: 60 instead of 30) changed no pixel in 400 pictures of the same fight, so it was taken out again. The start values (`+b0` 7c808080, 2b5a40) hold until a story scene (2d79fc) sets the warm ones.
  Changing a save to the progressive mode makes the screen again and set them back; now they are kept (`playerTrailKeep` / `playerTrailBack` in player_view.cpp). No visible difference in a room and a fight.
* `ALLOCATION FAILED` in older logs was a false alarm: the log hook read v0 while Heap_Alloc was only interrupted by the scheduler. A hook that calls the original must check `pc == ra` before it uses the result (`Guest::call` does). The hook now says `interrupted at`; in five fights no request really failed.
* New Game: about 4 s from End to the first glimpse of the book (once about 10). After the opening film about 3 s black (once 13), then Jack's room fades in; film to first talk scene in the progressive mode, also in turbo 8x: no fault. Start does not skip that film.
* Pictures: `engine/run/tb_pics`; `native_room.rss` there is a state in the progressive mode.

## Light from spells and hits in fights (27 December)

Part of `lamps`, no setting of its own. LAMPS and LIGHT always ran in fights and the camera's numbers are right there (level ground in the depth picture agrees with the camera's own "down"
in ordinary fight views). In the dark it worked: a big hit adds up to 60 levels to the ground, also in the effect's own colour. By day hardly anything came: the lamps' strength is
(0.95 - room) x 2, .28 on a sunny meadow and 0 where the room's colour is 1.

**How an effect is told from bright ground:** when LIGHT runs, everything solid has 128 in the top byte of the picture; what is drawn see-through (spells, fire, trails of swords, glowing wings) has left its own opacity there.
In a fight (word 381184 = 4) such pixels keep at least half the lamps' strength (`kFlash` in `gs_gpu.cpp`) and glow from 100 + 130 x room on (205 at most) instead of 100 + 160 x room. Solid things keep the weak strength.
In a fight LAMPS also reads every pixel, not every second one each way: small sparks made the light jump between pictures.

**Measured** on three recordings, 1x, lamps 4 against 0, before -> after: mean light added, night fight 1.03 -> 1.07, meadow by day .08 -> .19, yellow field by day .90 -> 1.75. Part of the light that goes
up and down again within three pictures: night 3.2 -> 1.8%, meadow 2.7 -> 1.6%, field 1.0 -> 1.1% (the effects themselves .3 to .6%). New pure white .02% of the picture at most.
Cost at 4x: lost in the scatter (10.8 -> 10.9 ms and 15.1 -> 14.1, card busy).
Checks: lamps 0, and lamps 4 with the fight switched off = memory equal to the code before. Vulkan and D3D12: equal with everything off; with shading or lamps on they differ slightly, as before.

### Light where the effect is, fading in and out (28 December)

An effect leaves no depth, so its light hung on whatever lies behind it. Colour and strength still come from the picture; the place now comes from the game.
- `effects()` in `player_light.cpp` reads the renderer's list of candidates ([37F250] + 7C, + C many) once a tick, in fights only: see-through meshes (157B70, layers 2, 3, 7, with a place of their own unlike the room's pieces), particles (157A80, the middle of what is alive)
  and trails of weapons (156A60: the newest place and the middle of the ring). At most 24 places, 7 to 40 us at worst. The list can hold junk pointers, everything is checked. Blend modes do not tell light from dust.
- LAMPS moves an effect's light to the places within 110 pixels that are nearer to us than the background, as a weighted mean (the nearest one alone made it jump).
- `fade()` in `gs_kernels.hlsl` (LAMPS with v[7].x = 3, one group): the lamps of the picture before are kept behind the list of sparks in temp, moved from the old camera to the new one, and each lamp found now is counted to the nearest kept one within 150 units.
  Up in 35 ms, down in 100 ms, place in 35 ms (time constants), by the game's 60 ticks a second and not by pictures. Starts afresh after half a second without pictures, when a fight begins or when the room's light changes. Sparks go through it too.
- Limit: beyond a total strength of 3.0 in the dark, 0.8 by day, only a quarter of any more light counts. Without it the fire boss got 10.6 levels instead of 6.3.
- PS2X_DYNLIGHT=0 gives the light as it was before (for comparisons). PS2X_DYNLOG=file writes camera and places at each tick; replaying a recording needs them.

**Measured** on 22 recorded fights, lamps 4, before -> after. Mean light added: night 2.65 -> 3.81, dark hall .72 -> 1.14, green cave 1.57 -> 3.15, fire boss 6.26 -> 6.05, dragon's fire 6.57 -> 4.86, meadow by day .63 -> .92. Flicker (tiles that go up and back by more than 3 levels):
.59 -> .58, .40 -> .37, 1.08 -> .97, 1.45 -> 1.45, 3.86 -> 3.45 %; lower or equal in 19 of 22, three are .01 to .02 higher. Cost at 4x: within the scatter on Vulkan and D3D12 (+-.2 to .6 ms); there are fewer lamps than before.
Equal to the code before: PS2X_DYNLIGHT=0 in 8 fights on both interfaces, and switched on in 22 places outside fights.
Still open: effects outside the picture give no light; a trail also lights itself; light of a very short flash comes a picture or two late.

**Near white the light gives less and less** (end of CALM, only in fights): above 150 it levels off towards 225. In a Volty the fighter stands in his own glow and the game's glow comes on top later; without this his armour and face burnt to
plain white (up to 5.5% of the picture newly white, now 2.2%). Dark ground gets as much as before (night 4.59 -> 4.68).
**Cuts:** the list of the picture before was looked at over one whole Volty with its return to the fight and over the beginning of a fight: at every hard cut it gave nothing, so nothing drops it. A cut in the middle of a shower of sparks would show their light for one picture.
**120 pictures a second:** two stretches of about 195 pictures: light even from picture to picture, no more flicker than at 60. They had few hits in them. The field bit of CSR in a recording tells which part really ran at 120 (it changes every second picture).

**Limits:**
See-through scenery that is very bright (light shafts, foam) would count as an effect in a fight; none turned up in 17 other fight states.

**Sparks drawn later.** In a fight the order is: scene and part of the effects, after-image (LIGHT runs just before it), then sparks, fire, rays and healing light, then the glow (a picture 4 x 64 wide), then portraits, numbers and texts.
What comes after LIGHT is 10 to 54% of everything bright in most fights looked at, nearly nothing in some, all of it in one. So `GsGpu::beforeSparks` copies the scene when the first of these is drawn, and `GsGpu::sparks`, just before the glow,
runs LAMPS once more over what is brighter than in the copy. The top byte cannot be asked there, the after-image has gone over it. The list waits in `temp` and shines with the NEXT picture's LIGHT: one picture late, no second LIGHT. It counts .6, because
most sparks fly inside something that gives light already. Only in fights and with `lamps` on.
Measured at 1x, eight recordings: mean light added, night 3.58 -> 4.86, dark cellar .38 -> .55, fire boss 4.90 -> 6.56, meadow .29 -> .50, yellow field 1.97 -> 2.30, village .59 -> 1.20, stone yard 1.62 -> 1.79, wood 1.07 -> 1.13.
Share that goes up and down within three pictures: the same or less in six, slightly more with the fire boss (.5 -> .8%) and in the wood (.6 -> .7%). Cost at 4x: .4 to .8 ms a picture in fights. Lamps 0 and outside fights: memory equal to before on both cards.

## Light from street lamps (27 December)

Part of `lamps`. The halo of a street lamp is drawn after the after-image, so LIGHT had run already and never saw it: in the town at night `lamps` added nothing at all. Outside fights the second search (`sparks`, see above) now runs too and its list lights the next picture.
What is different for halos (`halo()` in LAMPS):
* Only what the halo ADDS to the picture counts, and near 255 it is measured against the ground without our light. Otherwise the light of one picture changes the search for the next and the lamp swings on and off with every second picture (12% of the tiles in a room by day). **A single picture does not show this: measure while walking.**
* What the first search found at the same place is taken off, so a lantern whose flame counts already gives no more than before.
* A halo has no depth of its own: it hangs 60 cm in front of what is behind it. Tiles of 64 instead of 32, every third pixel: finer cost 0.7 to 0.9 ms at 4x.
* The list is dropped when the lens, the room's light (more than .05) or fight/field changes.

Measured: walking past a lamp at night, light added -0.55 -> 1.01 (mean of the picture), tiles that flicker 0.68 -> 0.63% (0.74 without our light); a kitchen by day -3.01 -> -1.23, 0.48 -> 0.53%. Eleven of thirteen places have no such halo above the threshold and are the same to the bit; so are fights, and everything with `lamps` off (Vulkan, D3D12). Cost at 4x +0.45 +- 0.3 ms in the street.
### Dim lights at night: windows, door lamps, flowers (27 December)

Part of `lamps`, LAMPS and LIGHT in `gssoft/gs_kernels.hlsl`, one number in `gs_gpu.cpp` (`v[7].y`). These are too dim for the threshold (lit windows (101 137 75), where it lies at about 180), and a lower one would take in bright walls. What tells them apart is the light of the room: **a white thing cannot be brighter than room light x 255 in any channel, a lamp can.** Measured: windows 1.19 to 1.24 times that on average, door lamp 1.40, flower 1.13; signs, clothes and snow mostly stay below 1. So what lies above 1.1 counts (`outshines()`), full at 1.5.
* Only where the room's light is below .56 (full from .51), never in fights. By day and at dusk nothing changes; the thin window bars of the castle town at dusk (.563) fluttered and gave almost no light.
* Not the ground: the pool under a street lamp is lit, it is no lamp.
* Every pixel is counted, but only in tiles where the coarse search met something. Size is asked around the middle, not in the tile, or a window loses its light when a tile's edge cuts it.
* The light hangs 60 in front of the wall, .7 as strong, without shadows, and a dim window does not light itself. Nearer and stronger it made a hot spot that jumped while walking.
* What glowed before keeps its light: the larger of old and new counts. A halo found later must take off only the OLD light of the first list (`temp[at + 7]`), or the street lamp gets darker.

Measured (mean of the picture, before -> now): light around the windows of the night town: 40 pixels around two of them (33 46 55) -> (39 58 58); door lamp only (42 59 47) -> (43 62 47); left flower of the ruined hall (96 94 45) -> (104 102 48). Flicker while walking .634 -> .636%, night town .424 -> .418 and .267 -> .255%. The same to the bit: fights (8 recordings) and `lamps` off, both on Vulkan and D3D12; day kitchen, bright rooms, lava, snow and mushrooms, captions. Cost at 4x on a card busy with other work: Vulkan 0 to +.4 ms, D3D12 +.2 to +.5 ms (middle of 20 pairs; single series up to +.9).
Still without light: flowers whose petals stay below 1.1 (the right one of the same hall), leaves in the door there, the castle town's windows at dusk. The opening of a cave to daylight counts as a light and gives a little. Pictures: `engine/run/windows/`.

* **The smiths (user's wish, 12-27, `player_forge.cpp`).** Warc (112, Survivor Armory, Radiata) and Vladimir (165, Triston Armory in Earth Valley; on the nonhuman side the courtyard of Fort Helencia, 307) offer "Forge" beside Buy, Sell, Quit when a companion is in the party. The dwarves Dyvad and Brockle have no shop in their scripts, only talk.
  * All weapons of companions have attack 0 on the disc. A step is worth +12; it goes where the game keeps a weapon's value (`Items_WornValue`, values +90 in a fight), so Status, the shop and damage agree.
  * Number of steps: what is missing at level 70 to Jack with a late weapon (181 + 120), divided by 12, 2 to 10. Growth table: file 206, byte 915456, 350 people x 99 levels x (HP, ATK, DEF, EVA, LUK).
  * Prices: 3,000, 6,000, 12,000, 20,000, 32,000, 48,000, 70,000, 100,000, 140,000, 200,000.
  * Kept in the variables 200 to 238, four bits a person: inside the saved part, cleared by a new game (`Save_Clear`), not carried into a new round.
  * The question: `15.4 time n|80`, then n answers, each ended by 0. The window works with the empty things 974 to 978. The game unpacks the table of names for each drawing, so names are put in by `player_items.cpp` each time. Page +2d4 is the person of the values and also whose money is counted.
  * Shown: the level behind the name ("Glory Sword+1", in the list and on the page Status), the last column is the strength of the weapon, the box says "Strength: 66 > 78" and after the purchase "Forged to +1!" (own lines through `g_ownLine`; with colour 80808080 for the part the letters keep the colours of the line).
  * Hammer: no set of the smithies holds one (looked at rooms 33, 34, 35, 307), so `player_sound.cpp` makes it: nine tones that do not fit each other, a click and a thud, three blows. The coins that count down are the game's and stay.
  * Checked: both shops, buying, last step, Sell, Quit; Status; a fight entered with 0 and with 2 steps: +0 and +24 (values +78 and +90). A save at the bed, then a fresh start and Continue: the steps of three companions (2 each) are still there.

## Buttons as the player has them, and words about the console (27 December)

**Signs in texts.** Set 3 of the letters holds twelve buttons, `{10c0}` to `{1bc0}`: circle, cross, square, triangle, R1, R2, L1, L2, up, down, right, left. Their pictures are 32 cells of 512 bytes at `[[37fe60]+a2c]`, twelve used. `player_symbols.cpp` writes its own there (originals kept in the free cells) and repaints letters that are drawn already, so a standing text changes too.
**Buttons in window pictures.** L1/R1 flags, SELECT on the items page and "button...Close" on the friends page are part of 4-bit and 8-bit pictures in files 189, 190 and 192. The engine knows a picture by its content when it is sent to the GS and changes the copy that goes there; the game's memory stays. Where the label is the console's own, nothing is changed.
**Which set.** The device used last: PlayStation shapes (SELECT is CREATE on a DualSense, SHARE on a DualShock 4), Xbox letters or keys, always with the player's own bindings from `player_buttons.cpp`. By hand: menu, Settings, page Buttons, row "Buttons in the game".
**Words.** `player_wording.inc` has the number of a line (see `player_texts.cpp`) and new words: the two memory cards are "save folder 1" and "2" (data/mc0, mc1), warnings about pulling out a card or switching off are gone, settings point to the pages Picture and Play. It works with mods off too; words of a mod come first. Any own text may now use the twelve signs.
**Not changed.** The debugging map (1196) and the hard disk installation (1197) are never shown. One story line says "controller" and means something else.
**Tools.** `PS2X_SYMBOLS=1|2|3` forces a set, `PS2X_SYMBOLLOG=1` prints changes, `PS2X_TEXTLOG=1` prints each line with its number.
**Checked** with pictures: title (Continue, Sound, Vibration), save page from the field, Ganz's lesson, Warc's shop, Status, Items, Friends, Buttons; three sets, exchanged buttons, change of device while a page stands; no faults. `radiata-godot/tests/texts.py`: all 30,209 lines, none changed by mistake. Also seen: a new save, overwriting, Save complete, Continue and loading. A folder that cannot be used says "Could not load file."; a full one cannot happen, the engine always reports free space. After loading at the bed triangle counts from about a second after the room appears (pressed about once a second, 28 December); an earlier note about dead buttons came from presses during the loading. Not seen in the game: the picture settings, the lesson on links and the one line with a round sign.

## Walking around as a companion (27 December): removed

Built and taken out the same evening again: a second figure followed Jack outside fights and moved jumpily. Do not build it again unasked. Changing people in fights stays.

## Charging, prayers, volty blows (27 December, `player_charge.cpp`)

* **Charging.** 1.0 to 1.5 in two seconds while Circle is held. A big spell counts its time at mind +2d8 (so far) and +2dc (needed): needed is put far away until the button is let go. Spells that begin at once wait before they begin. The power goes into the hits of the attack (+14 power, effect 17 = healing) and is taken back afterwards. Damage is a product with the power, so it is exactly 1.5 times; measured on healing: 20 % and 30 %.
* **Prayers.** Only the game's own; two invented ones (Grace, Feather Dome) were built and removed the same day. `Fighter_Miracle` (39a3f0) puts an attack of the set in the place of the big spell. The light of a prayer heals only whom it touches, for the computer's clerics too. For whoever is played, the one under the arrow gets the prayer's part of their health 4.2 seconds after it went off, unless the game's own light has come by then: it takes 1.9 to 3.4 seconds, and a big prayer (number 10) reaches everybody (at 2.5 seconds, until 28 December, people were healed twice) (`Fighter_GainHp`, body method 18), unless the light healed them by then. Others the light touches get theirs as always.
* **Signs.** Class at 15e790 = sign of healing (18 bytes, +14 = 1). Made with 124f10 and 38f790, method 4 begins it on a fighter, method 3 with 1 ends it. Arrow and ring are drawn over the window's picture.
* **Volty.** Only Jack and Blackjack have a blow (motion 75). The others: their strongest attack times two, byte +2 of the hit bit 2 = breaks a guard, byte +3 = 2 falls; 10 of the gauge. Blast = attack 12, 35 people; 3cf020 is refused for all others.
* **Computer.** Clerics pray as their script says.
* **Saved states.** Changed hits are written to `kStack + 2000` in the unused part of the main thread's stack, with a number that tells a loaded state from our own. A prayer under way when a state is saved heals only by its light after loading. Small hits do not end a charge (seen twice); Fighter_Flinch and Fighter_FlyAndDrop do (seen twice, 28 December: knocked down right after the prayer began, no light). L3 pressed while lying on the ground is remembered until they stand again. Defeated while praying: the prayer ends, the pad goes back to Jack. L3 pressed in a real fight on 27 and 28 December: clerics 35, 36, 37, 38, 39, 40, 43, 44, 45; mages 8, b4, b5, b7, ba, c0, c2, c4, c8; b1 and de. 3c, 41, 42 as well. 3b: prayer begun, the fight was over before its light; what heals comes before their other moves.
* **Tested 28 December**: ring and arrow in 21:9, 4:3 and turbo; R2 and triangle while charging (ignored until let go); a full charge held 27 s; a fight won while charging; the played person defeated (back to Jack).
* **Picture shape in fights** (`EeScheduler.cpp`): faces and gauges are placed once, for 4:3 or wide, so no change between the two while the fight program is loaded ([381184] = 4); the wish is carried out afterwards.
* **Sweep**: one saved state in each of 292 rooms started for some seconds: no faults, pictures looked through.
* **Light from effects in fights**: pilot behind `PS2X_DYNLIGHT=1`, off by default: colour and strength from the picture, place from the game's lists. Pictures `engine/run/windows/dynlight_pilot.png`. Open: flicker, a limit for large fires.
* Person ffc in the list of the party is a thing nobody sees with 1 HP: leave it out.
* The plate with the name of a prayer is a picture ("Recovery Ray SE").
* Hidden test windows (`PS2X_HIDDEN`) no longer take the focus or listen to the controller. Before, the presses of whoever sat at the computer played along.

* **Who was left without a lead.** `Fighter_Update` (38a3c0) looks at +18 of a lead after its turn. We change the lead inside that turn and the pad's lead is freed (its method 8 returns 1), so now and then other data with a 1 there made the game put in the empty lead (100): the fighter stood idle and SELECT did nothing any more. About 1 change in 5; `s_left` in `player_battle.cpp` looks again in the next fighter's turn and puts it right. SELECT is held 0.8 s now, and each fight led by the computer says so.

**Checked**, 0 faults: Dwight (Marietta 196 -> 459 = 40 %; charged, Ganz 100 -> 387 = 60 %), Marietta, Genius, Romaria, Ganz, Ridley; tap, charge, SELECT, left/right, Square, Square + Cross; states saved while charging. Not tried: other clerics, 120 pictures a second with the ring.

## What counts pictures, put right (28 December)

`player_pace.cpp`, from the list in [picture-rate.md](picture-rate.md). `g_picturePart` = the length of this picture / the length the original gives it there (2 in fights, else 1); below 1 the hook runs before the game's function. `PS2X_PACE=0` leaves it out, `PS2X_PACELOG=1` reports.

* **Seen at work in the game, at 60:** trails (`Trail_AddPoint`: the newest piece is written again until it covers as much time as in the original; a weapon has 18 pieces of 1 point, not 4 of 8), guard lowered after 6 pictures instead of 3, L2 / R2 push of the camera x 1/2 (setting camera = 1).
* **Built from the code, never reached in a test:** eyes, their chance to wander, water with rings, the leap in a link, the shaken figure, the mosaic of a blinded player.
* **Trails compared** picture by picture in two recordings of the same night fight, with and without: every other point of the picture is the same; the trail differs by at most 130 points of 640 x 448. The big orange crescents are figures, not trails, and were right already.
* **L2 / R2:** the original's two steps a picture brake once (the first after a push is spared), ours one step never: old push x 0.8 x part, the same as the list's 0.0035 x step.
* **Hair and cloth: tried and taken out.** Wind, push, springs and the pull back scaled by the part, the braking of the pull restored. Mean turn away from the normal turn in the night fight, same place in the motion: original 30 pictures 16.55 degrees, 60 untouched 14.52, 60 with the forces scaled 19.60. So the plain scaling is wrong by more than doing nothing; probably the longer step also brakes more where the pieces are pulled to their length. One fight, one set of hair; six variations gave the same numbers, because the buttons pressed did not change it.
* **Left out:** camera that follows, sparks, boss scripts with a chance in each picture, Wide Link, all of section 2 (above 60 only).

**Reviewed the same night** (a second reader, against the original's sources). Put right: a prayer begun 3.5 to 4.2 seconds after another wiped the healing of the first (one record for all; now one each, `s_lights`; seen: Jack 385 -> 819 -> 1242 with two clerics); drops counted for each water grid; own healing before learned shields (person b7). Known and left: another's healing in the same second can be taken for the light of a prayer.

**Voices of opponents who are people** (`player_voice.cpp`, 2026-12-28): the slip in `Fight_LoadEnemies` (original-bugs.md) is put right. Voices really do stay loaded after a fight (seen in saved states), and with that of 5d in place 4 the one of 60 was about to be read over it; now it goes to place 5. Checked with a pretended leftover (`PS2X_TESTVOICE`), by the log, not by ear.

**Decided by the user, 2026-12-28:** the yellow glare on the wall behind standing torches (state `Ih3/last`) stays, it is part of the style: versions A and B of the light outside fights are dropped. After a change of weapon the combo loses its moves the original's way (`MenuStatus_CheckMoves`), too. Checked and nothing to do: the zone layer in `Floor_Height` (no zone on the disc) and search 20 of the battle scripts (not used in 17 scripts of 11 saved fights).

**A prayer while walking** (2026-12-28): with a tapped L3 the pad reached the fighter again while the spell still gathered (phase 1 to 4), and one step or blow broke it off: stick, Circle and Cross did, in `hlr3`. `chargeStep` now holds the pad back until the spell goes off (phase 5), except for Cross. Seen with 44, 35 and 3c, stick held all the time: healed.

**Light from candles** (2026-12-28; part of the lamp setting, only on the graphics card): the flames are solid meshes of their own (type 157B70, layer 7, 420 hex bytes of data) and are drawn after the light pass, so the lamp search never met them. `player_light.cpp` (`candles`) reads them from the game's list, `gs_gpu.cpp` puts them into the lamp list before the search; strength `kCandle` = 0.35. At least ten rooms (c0 e1 1fb 1fd 1ff 201 202 24f 254 256). Torches and fights stay bit-identical. Open: the chandelier in e1 shows no change.

## Our options in the game's own menus (2026-12-28)

The user's ruling: each option in its own place, in the game's look, no window of our own.

**Settings** (`player_settings.cpp`) are pages of the game's own Settings Menu, objects of two of its classes: the list (164bc0) and the page Vibration (164ef0). We replace what is written (418c50, 4197a0), the menu entries (418a30, 419f20) and what an answer reads, stores and counts (419730, 419760, 41a590). Settings_Update (417a00) opens and closes them. Which page an object is stands in its word +e8 (5A000000 + group * 10000h + row), so saved states work. The list has room for six rows and End, a page for five answers; more of them scroll. Whatever touches the window waits for the window's thread (`playerSettingsFrame`).

**Companions' moves on the Status page** (`player_moves.cpp`). The boxes Attacks, Commands and Equipped Skill are the game's own; it opens them only for the leader. The hook fills them for a companion from `attacksOf`, `helpsOf` and `knownSpells`, and lets the companion stand in for the leader until the next call. Inside the box a move is its line number, 0-9, because the game keeps it in half a byte; needs and costs come from small tables of ours. Never run the game's Write functions through `Guest::call`: they may switch thread ("missing-target 0xffff0"). Note the stack pointer instead and let the native function run. Choices stay in `settings.ini` (`circle..`, `select..`, `ability..`).

Both only with `PS2X_OWNMENUS`. Test pictures need `renderer = 1` for the lamp light. A program linked without a manifest cannot be packed by playtest/make.py. 

**Saves and People** are part of the pause menu. `player_saves.cpp` puts our list into the game's page for saves (window 19; field 3ac900 to 3b1500, title 387200 to 38c000). Its state is in the page's unused bytes +7c6 and +7c7. Day, level, playing time, place and party are written into the head of the save (mark RSI1). `player_menu.cpp` leads entries 4 and 6 to our lists by giving the entry the number of Settings for a moment (40ffb0). The names of the entries are pictures; ours are drawn by `player_symbols.cpp`. Sounds may wait, so a hook must not call them: it names the sound's function as the one to run next. Tested with a copy of seven real card saves: listed, loaded from the title and from the pause menu, saved at the bed (only that save changes), saved anywhere and loaded. The overlay is gone.

**Place in our saves.** The game's title number (below 20h) goes with the last place to sleep. Ours keeps the room as well, in bits 5 to 14 of the same half word (bit 15 = it is there); older saves show the old title.

**The menu while the computer plays.** In a fight PadBrain_Update (3a3300) reads Triangle, and nobody has that lead then. `menuStep` in `player_battle.cpp` gives the followed fighter the pad, waits until it stands or walks, writes a fresh Triangle to 37fd78 + 26 and gives the pad back 20 steps after the menu has closed. Fight_AskForMenu (3cedf0) must not be called through `Guest::call`: it changes the thread.

**Words in our menus (user, 28 December).** Usual terms of PC games: Display, Graphics, Audio, Camera, Gameplay, Controls; "Restore defaults", "Default", "Render scale", "Renderer", "Dynamic lights". Older notes here use the first names (Drawn at, Drawn by, Lamps, Soft shading, As at first, Standard). The keys in settings.ini are the same as before.

