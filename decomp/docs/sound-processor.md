# The sound processor's own programs (IOP)
Addresses are `module:address`, hexadecimal, from 0 in each module. "Blank" = vertical blank (60 per second). SPU2 = the sound chip: 2 cores of 24 voices, own memory of 2 MB, 48000 Hz; pitch 1000h = 48000 Hz.
"Tested" = the original machine code was run in a small interpreter against the formula given here. "States" = checked in saved states of our engine, which runs these modules as they are.
The modules lie in disc file 1. Function list: [sound-processor-functions.txt](sound-processor-functions.txt). Not repeated here: the packed music ([music-format.md](music-format.md)), what sets and echoes the game asks for ([sound.md](sound.md)), how the main program sends ([platform.md](platform.md) section 8).

## 1. The modules
| No. | Name in the file | Version | Whose | For |
|---|---|---|---|---|
| 00 | sio2man | 3.1 | Sony | port of pads and cards |
| 01 | sio2d | 3.3 | Sony | the same, driver |
| 02 | Dbc Manager | 3.10 | Sony | pads |
| 03 | ds1o_d (pdman_pl) | 3.5 | Sony | pads |
| 04 | Sound_Device_Library (libsd) | 3.3 | Sony | registers and DMA of the SPU2 |
| **05** | **Csm_** | 1.1 | **game** | mixer: 128 channels, 48 voices, echo, memory of the SPU2 |
| **06** | **Csd_** | 1.1 | **game** | driver: sounds, sets, music, film sound, disc |
| **07** | **Csi_** | 1.1 | **game** | takes the commands of the main program, calls 05 and 06 |
| 08 | hdd | 2.4 | Sony | hard disk |
| 09 | pfs | 2.1 | Sony | file system of the hard disk |
| 10 | mcman | 2.26 | Sony | memory card |
| 11 | mcserv | 2.10 | Sony | memory card, commands |

Sony's carry the mark `PsII`; 05, 06, 07 do not.

| Thread | Prio (small = first) | Stack | Woken by | Does |
|---|---|---|---|---|
| 07:78 commands | 20h, 1bh while it works | 800h | command (service 1234h) | section 2 |
| 06:90 driver loop | 1eh | 1000h | each blank (05:58) | one tick of everything |
| 06:437c set loader | 1fh, 1bh while it works | 800h | message 1 | one piece of a set |
| 06:31e0 block taker | 1dh | 800h | message 0, 06:1770 | decoded music into the output ring |
| 06:1a58 packed ring | 1eh | 800h | message 3 | data sent by the main program into the disc ring |
| 05:5258 volume steps | 1ch | 800h | timer, every 33 scan lines (about 477 per second) | brings volumes nearer to their targets |

Interrupts: blank 05:58; timer 05:5228; end of a DMA to the SPU2 05:4a40, which calls 06:1770 (half of the output ring played) or 06:4930 (samples of a set sent). Priorities and stacks: states.

One tick (06:90): echo change 06:194; film sound 1ae0; music 1b64; 05:bc; then for each of 48 sounds: ramps (224), and as often as its clock says: note lengths (117c), events (7bc); last 05:1b4.
05:1b4: controls; echo; voices' own lengths; note-offs; KEY OFF; note-ons; pitch and volume of all voices; echo bits; KEY ON. So all notes of one tick start together.

## 2. Commands (service 1234h)
40h bytes in, 40h bytes out; answer = word 0 unless said. `n` = word n of the input. A number above 26h or without a function gives nothing useful. Bold = used by the game.

| No. | Input | What it does | Answer | Sent by |
|---|---|---|---|---|
| **1** | 0-2: memory for note parts 18000h, instruments 3000h, messages 1000h; 3: how many undecoded blocks may wait, 3; 4: source, 1 = disc by sector; 5: not 0 = no ring for packed music, every start of music is then refused, 0; 6: 50 Hz, 0 | starts everything | 0; below 0 = failed | SoundPort_Start 140ac0 |
| **2** | 0, 1: two places of 40h bytes in main memory where messages 1 and 4 (receipts) are sent | exchange of addresses. The state blocks have their own addresses, in commands 9 and a | where pieces of sets go (1000h bytes) | 140920 |
| **3** | 0: message (section 4.3) | straight to the mixer. The game: F2070000h + v and F2080000h + v = main volume of core 1 | 0 | Sound_SetMasterVolume 13d770 |
| **6** | 0: 0 stereo, 1 mono, 2 surround by phase, 3 pan by curve | output kind | 0 | 1407a0 |
| **7** | 0: where to look for room: 0 = first gap from the start of the memory, not 0 = first gap from its end. The game always sends 0; 1-3: bytes for notes, instruments, samples | makes a slot | slot (an address); 0 no room, 1 busy | SoundPort_Start, SoundSet_MakeSlots 12ebc0 |
| **9** | 0: address of a state block; 1: 1 = room for undecoded blocks, 0 = send none (not a number of blocks); 2: order 0 none, 1 open, 2 read the next piece, 3 close; 5: first sector, with order 1 | music, sent all the time while music runs | by message 0 (section 3) | Voice_Update 13ba50 |
| **a** | 0: address | film sound: writes one word there: where the next 2000h bytes go, 0 = nowhere | by message 2 | 13b820 |
| **b** | 0: buffer of command 2; 1: slot, below 4 = make a temporary one; 2: append; 3: 1 = no samples come | a set begins | 0 | 140400 (SoundSet_SendStep 13e1c0) |
| **c** | - | has the set arrived | 0 = not yet, **or failed for ever**; else the slot. Never below 0 | SoundSet_SendFinish 140290 |
| **e** | - | four fixed words: the inverted words at 07:d28 | 1; words 1-4 | Sound_GetDiscKey 13da00 |
| **10** | below | play | below | 13fd50, 13ff10, 1400d0, 13fb90 |
| **12** | 0: handle, 1 = music, 2 = film; 1: blanks; 2: temporary slot to free | end, with fade | 0, also for unknown handles | Sound_SendEnd 13f970 |
| **13** | 0: handle | does it still play | 1/0 | 13f7a0 |
| **14** | 0: how many (15 at most), then handles | the same for a list | words 1/0 | 13f560 |
| **15** | 0: handle; 1: which; 2: target; 3: blanks | changes a value over a time. Which: 0 to 6 = table in 4.2; -1 echo share, -2 left/right at once | 0; -1 unknown handle, -2 bad number | 13f3b0 (only which = 0) |
| **16** | 8 pairs: echo share << 24 + handle; left/right word | new places of moving sounds. Handles 1 and 2 are skipped; 0 writes into a free place and does nothing. The echo share counts only with bit 7 set (as word 7 of command 10) | 0 | Sound_DriverUpdate_Rest 12f728 |
| **17** | 0: volume, 0-7fffh | volume of the music (absolute value) | 0 | Sound_SendMusicVolume 13f140 |
| **18** | - | keeps decoder and place of the music that plays | 0; -1 = nothing to keep | 13f2c0 |
| **19** | - | blanks since the music began to sound | number | Music_AskPlace 13ddc0 |
| **1b** | 0: kind; 1: strength; 2: delay; 3: feedback | sets the echo, takes several blanks | 0 | Sound_SetEcho 13dc30 |
| **1c** | - | is the change still running | **1 = still running**, 0 = done | Sound_IsEchoSet 13db40 |
| 4, 5, 8, d, 11, 1a, 20-26 | | 4/5 sequencer stands still/goes on; 8 frees a slot; d is a DMA running; 11 play several; 1a pass the next loop end; 23 free memory; 24 load a file by name; 21, 22 marks nobody reads; 20, 25, 26 nothing | | nobody |

**Command 10, input:**

| Word | Meaning |
|---|---|
| 0 | slot |
| 1 | number of the sound. -1 music, -3 music from memory, -4 packed stream from the main program, -5 music from the disc whose first 9c000h bytes the main program sends (message 3): starts at its beginning, not at a kept place, never used by the game; -2 plain film sound |
| 2 | blanks to fade in |
| 3 | temporary slot, freed when the sound ends |
| 4 | volume << 24, pan << 16, pitch bend (16 bits with sign) |
| 5 | left (low half) and right (high half), 15 bits with sign; bit 15 of a half = use it. Not 0 = replaces pan |
| 6 | music: not 0 = go on at the place kept with command 18, if the piece has the same first sector; otherwise from the beginning |
| 7 | 80h + echo share (0-7fh) |

**Answer:** 1 music, 2 film sound, from 10h a new handle (counts to ffffffh, then from 10h again); 0 refused by the limit, or a stream already runs; -1 everything else (no object, no channels, empty set, no such number; 07:3c4 makes all of them -1).

## 3. State shared with the main program
| Message to the IOP | Goes to | Then |
|---|---|---|
| 0 decoded music, 1040h | the mailbox, one place only (address in the state block +1c, 06:6f3c) | block taker; when it has taken it: message 4 |
| 1 piece of a set, 1000h | buffer of command 2 | loader; when used up: message 1 |
| 2 plain film sound, 2000h | address given by command a | two parts of 1000h bytes become "full" |
| 3 packed data | disc ring | write place moves |

| Message to the main program | With |
|---|---|
| 0 | state block 40h, and behind it n undecoded blocks of 1000h bytes |
| 1 / 2 / 4 | next piece please / film word is there / mailbox is free |

**State block** (IOP writes, main program reads; two in turn):

| At | Meaning |
|---|---|
| 0 | counter |
| 4 | seconds of music loaded beyond what the output needs, 0 = hurry. -1 = no read wanted now (ring full, more than one half waiting, or the whole file is in it). The game orders the next read only from 0 up and gives the number to the disc queue as urgency |
| 8, c | where the next packed data go and how much fits there |
| 10 | not 0 = the disc is being read, or a read has to be tried again (counts down from 1800 while reading, so test for 0, not for 1). 0 = the game gives the drive to others |
| 14 | 1 = all frames are unpacked. The main program then ends the piece with command 12 |
| 18 | n: undecoded blocks behind the state block |
| 1c | mailbox for the next decoded block, always the same address; 0 when n is 0 |
| 20 | 0 = the stream has ended |
| 24 | 1 = the block taker waits with a full mailbox, because the next half of the output ring is still full. 0 does not prove that the last block sent has been taken: only message 4 does |
| 28 | flag of the decoder (head byte 18h: sum/difference); -1 = decoder is off |
| 2c | how often the loop was passed |
| 30 | 1 = the last read ended with error 31h of the drive (in Sony's list: opened while reading). Other errors are not reported here |
| 34, 38, 3a, 3c, 3e | counters: word, blanks the read has taken; then 16 bits each: reads started, reads that came to an end, broken off after 1800 blanks, ended with error 1 (broken off) |

**Orders that must hold:**

| Order | If broken (concluded from the code, not tried, unless said) |
|---|---|
| wait for message 4, then send the next block to +1c (the game also takes +24 = 0 as leave) | a block is lost: a gap of 21 ms |
| send blocks in order, each with the mark the decoder gave it: 1 only for the loop frame reached by going round, 2 for the last frame, 0 for all others, the first block too (docs/music-format.md, 06:3358) | clicks; mark 1 on the first block would leave out its beginning. The end does not depend on the mark but on +14 |
| one piece of a set, wait for message 1, next piece | the buffer is overwritten: noise |
| a set must begin with `SEQ `, `SEQW` or `WAV `, and a temporary slot (command b, word 1 below 4) must find room | the loader 06:437c ends itself for good: command c answers 0 for ever, no set can be loaded any more (wrong mark: tested up to the error; end of the thread: read in the code) |
| echo: wait until 1c gives 0 before the next 1b | the change that runs is given new values halfway |
| free a slot only when no sound uses it | the notes are read from foreign memory |

Loading samples and clearing the echo share DMA channel 1 of the SPU2 and a lock (06:6ed0); during an echo change sets wait.

## 4. Sound effects
### 4.1 A set
| Part | Layout |
|---|---|
| head | `SEQW`; +4 place of `WAV `; +8 bytes of notes; +c bytes of instruments; +14 bytes of samples; notes from 20h |
| `SEQ ` / `WAV ` alone | only notes / only instruments and samples |
| notes | first word -1: then one word per number: place counted from 20h, 0 = no sound (does not occur on the disc, and the driver tests neither 0 nor a number that is too large). Otherwise sounds follow each other, each begins with its length |
| sound | w length; h number; h group and limit; b importance; b channels; b ticks per beat (75); b form; then w place of each channel's events, counted from behind this 12-byte head, 0 = none |
| `WAV ` | +4 length; +8 length of instruments; +10 bytes of samples; from 20h instruments, then samples |
| instrument | h length, h number, then regions; length 0 = end; in the file the end is given by +c, a 0 may be missing (one set of file 178) |
| region (14h) | h length; h distance from the END of the region back to the tone, 0 = standard tone; b flags; b exclusive group; h length in blanks; b lowest and highest key; b lowest and highest velocity; b left, b right (0-7fh); b transposition; b fine (1/64 semitone); w place of the sample |
| region flags | bits 0-1 velocity curve; 4 nothing in 05 tests it; 40h glide; 80h release sample (played by a note-off, not ended by it) |
| tone | h ADSR1, h ADSR2, b volume, b pan, h pitch, b glide time, then h places of three curves with loop places: volume +c, pan +10, pitch +14. Standard: 053fh, 5fc3h, 7fh, 40h |
| curve | words value << 16 + ticks; straight line between them; ffffffffh = to the loop place, or stop there |

**Curves and the values of the tone.** Volume, pan and pitch of the tone are the values a voice begins with (standard tone: 127, 64, 0). A curve that is missing (place 0) leaves its value as it is for the whole note. So without curves: curveVolume = volume, curvePan = pan, curvePitch = pitch word of the tone. The pitch word has a sign; 8192 = 12 semitones.

With a curve: for each point (value P, ticks T) from = the value now, then in the blanks n = 1 to T: `value = from + (P - from) * n / T`, cut toward 0. The first step is made in the blank in which the note begins. A point with T = 0 is passed over and changes nothing. At the end the value is held; with a loop place the line goes from the value now to the point there. Curves stop at the note-off.

On the disc (set 0, all room sets, files 176 to 180 and 188, read whole) every tone has 127, 64, 0 and no curve; a port may leave all of this out.

**An event:** state byte; wait after it (7 bits per byte, highest first, bit 7 = more follows); two data bytes. State below 80h = note: length (same form; form 1: length = wait, not written), then velocity.
Length 0 = plays only release regions; velocity 0 = note-off. Same note still sounding: only its length is renewed.

| Event | Meaning |
|---|---|
| b0 7a v | tempo v (starts with 64) |
| b0 7b v | lengths differ by chance by 1 tick; v = how often, in percent. Only notes with length and wait of 6 or more |
| b0 7c | loop begins (4 deep) |
| b0 7d n | loop ends: n times in all, 0 = for ever |
| b0 7e | counts (no effect on sound) |
| b0 7f | channel ends. When the last channel has ended the sound is over: notes that still sound get their note-off in the next blank, whatever is left of their length |
| b0 other | control, 4.3 |
| c0 a b | instrument (control 20h << 14) + (b << 7) + a. Fault of the original: bits 10-13 of the number before are not cleared; no channel on the disc is hit by it |
| e0 a b, f0.. | bend 1 = one number of 16 bits with sign, a = high byte, b = low byte (not the 14 bits of MIDI); global message |

Clock: `step = tempo * ticksPerBeat * 1024 / 75` per blank, 10000h = one tick. The game's 75 and 64 give exactly one tick per blank. The count begins with 0 and the step is added before the test, so with one tick per blank the first event is read **in the first blank after the command**, and the note starts at the end of that same blank. With a slower clock it comes in the blank in which the sum first reaches 10000h (step 0.5: the second). There is no wait before the first event; the wait written in an event counts from that event to the next. A new tempo counts from the next blank on. 50 Hz: waits and lengths become `x * 5 / 6`, at least 1.
Search for an instrument: slots from the fifth on, in order; then the first four (disc voices). A missing number = silence. The region is looked up with key + ch.tr1 + ch.tr2, kept from 0 to 127, not with the bare key.

**On the disc:** set 0 has 286 sounds, the 711 room sets 7,928. Only b0, c0, e0 and notes occur. All instruments the room sets ask for are in the set itself (2,634) or in set 0 (10,873).

### 4.2 A sound while it plays
48 at once, each with 1 to 16 channels side by side (first gap of 128). Seven values can move: `v = from + (to - from) * t / time` (toward 0; tested).

| No. | Value | Control sent |
|---|---|---|
| 0 | volume | 0e |
| 1 | pan | 0f |
| 2 | volume (2nd) | 10 |
| 3 | fine pitch | 11 |
| 4 | transposition | 16 |
| 5 | bend | e1 |
| 6 | fade | 12; at 0 after command 12 the sound ends |

**Values at the start of a sound** (05:4428, 06:4cd8), for each of its channels:

| Value | Start |
|---|---|
| volume e | volume of command 10 (word 4, bits 24-31); value 0 |
| pan 2 (control f) | pan of command 10 (bits 16-23); value 1 |
| bend 2 (e1) | the low 16 bits of word 4, with sign, unchanged; value 5 |
| left/right, echo share | words 5 and 7. With bit 7 in word 7 control 5b of the notes is ignored (sounds with a place). Without it the share begins with 0 and 5b sets it (flat sounds: the game sends 0) |
| volumes 7, b, 10, fade | 127 |
| pan 1 (control a) | 40h |
| bend 1, fine 1 and 2, transposition 1 and 2, velocity gain, chance, vibrato depth, delay and fade-in | 0 |
| ranges of both bends | 12 semitones |
| vibrato speed | 32 |
| glide | off, time 4, last key 60 |
| instrument | none: notes before the first c0 are silent |

The driver keeps its own number for each of the seven values, and command 15 starts from that one. For fine pitch (3) and transposition (4) it is 0, but the middle of control 11 is 40h: moving value 3 for the first time begins a whole semitone too low. The game moves only value 0.

**Fade-in.** The first step is made in the first blank after the command, before the first note. With T blanks the fade is `127 * t / T`, cut, in blank t = 1, 2, ...; 127 from blank T on. T = 0 or 1: 127 at once. Example T = 10: 12, 25, 38, 50, 63, 76, 88, 101, 114, 127.

**End.** Command 12 with 0 blanks: all notes get their note-off in the next blank. With T blanks the fade goes in a straight line from where it is now (also out of a fade-in that still runs) to 0; in blank T all notes get their note-off. Both are a note-off **with release**, not a cut. A voice that was let go is no longer worked on: it keeps pitch and volume of the blank before, so the last step to 0 is not heard and the release sounds with about 1/T of the volume (T = 1: with all of it). Command 13 answers 0 from that note-off on (with 0 blanks at once). Command 15 that brings the fade (value 6) to 0 ends the sound in the same way.

**Limit** (06:604, tested): group word g; 0 = none. `limit = g < 300h ? g >> 4 : 1`, at least 1. If so many of the same g play already, the one with the highest importance number counts as least important (of equals the first). New number higher than that: new sound refused (answer 0). Else that one ends. If all numbers are 0 the limit does nothing.

### 4.3 Messages to the mixer (state, channel, data 1, data 2)
| Message | Sets | Message | Sets |
|---|---|---|---|
| 80, 90, 91 | note off, on, release regions only | b0 13, 14 | range of bend 1, 2 (12) |
| b0 1, 2, 3, 4 | vibrato depth, delay, speed (0 = trembles by chance), fade-in | b0 15, 16 | transposition 1, 2 |
| b0 7, b, e, 10 | volumes (all multiplied) | b0 18, 19, 1a, 1b | ADSR: attack, decay, sustain rate, release |
| b0 12 | fade | b0 1c, 1d, 1e, 1f | sustain level, attack kind, sustain kind, release kind |
| b0 8 | not 0 = new notes of the channel are ignored, 0 = heard again; a note that sounds goes on | b0 20 | upper bits of the instrument |
| b0 9 | phase: 1 left, 2 right turned; only with output kind 2, and only for sounds without left/right | b0 21, 40 | pan by key; hold pedal |
| b0 a, f | pan 1, 2 (40h = middle) | b0 5b, 5c | echo share; 5c fixes it against 5b |
| b0 c, 11 | fine 1, 2 (value - 40h) | d0, d1, d2 | velocity gain, left, right |
| b0 d | detune by chance | e0, e1 | bend 1, 2 |
| f0 0-3 | output kind, fine, main factor (127), transposition of all | f1/f2 | core 0/1: 0 echo kind, 1 strength, 2 pan, 3 phase, 4 delay, 5 feedback, 6 end of the echo memory (f1 only, from 0fh), 7-c registers MVOLL, MVOLR, AVOLL, AVOLR, BVOLL, BVOLR (the last two only while a stream runs) |
| b0 5, 41 | glide: time in blanks (4); not 0 = on | b0 17 | velocity by chance |

**Controls 18-1f, v = value.** Each replaces one field of the tone's envelope words; the other fields stay those of the tone:

| Control | Word | Field |
|---|---|---|
| 18 attack | ADSR1 | bits 8-14 = v & 7fh |
| 19 decay | ADSR1 | bits 4-7 = v & 0fh |
| 1c sustain level | ADSR1 | bits 0-3 = v & 0fh |
| 1d attack kind | ADSR1 | bit 15 = v & 1 |
| 1a sustain rate | ADSR2 | bits 6-12 = v & 7fh |
| 1b release | ADSR2 | bits 0-4 = v & 1fh |
| 1e sustain kind | ADSR2 | bits 14-15 = v & 3 |
| 1f release kind | ADSR2 | bit 5 = v & 1 |

For each: `chAnd &= ~field; chOr = chOr & ~field | v << place`. The numbers are those of the chip (small = fast), nothing is converted. **Every c0 clears all eight** (chAnd = ffffh, chOr = 0), so they count only behind the c0. They are heard from the next note of the channel on; that note also gives the new words to notes of the channel that still sound. Used on the disc: 18 and 1a, in set 0 once 19 and 1c.

### 4.4 From note to registers
`>>` as in C on numbers that are never below 0; `/` cuts toward 0. ch = channel, v = voice, rg = region.

**Velocity:** `if (gain) vel += min(127 - vel, 48) * gain >> 7;` curve 1: `vel*(vel+1) >> 7`; curve 2: `vel*(128-vel) >> 7`; 0 and 3: as it is.

**Volume** (05:126c; 6,000 random cases equal; 557 voices of 60 states equal):
```
t = share * curveVolume * mainFactor * vel >> 21;       // share: 127, or the echo split below
t = ch.vol7 * ch.volB * ch.volE * t >> 21;
t = ch.vol10 * ch.fade * t >> 14;
if (left/right given) {                                 // all sounds with a place; 15 bits with sign
    stereo: L = abs(l), R = abs(r);   mono: L = R = (abs(l) + (r < 0 ? -r-1 : r)) / 2;
    L = clamp(L * t / 128, -4000h, 3fffh);              // R the same
} else {
    p = ch.pan1;  e = curvePan;                         // pan by key: clamp(2 * (key + transpositions - 28), 0, 127)
    p = e < 64 ? p * e >> 6 : p + ((128 - p) * (e - 64) >> 6);
    r = clamp(ch.pan2 + p - 64, 0, 127);  l = 127 - r;  // mono: l = r = 90
    L = min(l * rg.left * t >> 6, 3fffh);  R = min(r * rg.right * t >> 6, 3fffh);
}                                                       // kind 3: table 5c38[l] * rg.left * t >> 7
```
Register = value & 7fffh, a negative one turns the phase. A new note is written at once; later changes move by at most 180h per 33 lines (tested).

**Pitch** (05:e64; 6,000 random cases equal; 557 voices equal in memory and register):
```
c = (bend1 * range1 + bend2 * range2 + 12 * curvePitch) / 128;                  // 64 = a semitone
c += ch.fine1 + ch.fine2 + v.chance + rg.fine + global.fine;
n = key + rg.transpose + ch.tr1 + ch.tr2 + global.tr + c / 64;
while (n <= 0) n += 12;   while (n >= 84) n -= 12;
p = F[n];                                               // table 05:59cc, all numbers below
p = c >= 0 ? p + ((F[n+1] - F[n]) * (c & 63) >> 6) : p - ((F[n] - F[n-1]) * (-c & 63) >> 6);
p = min(p, 3fffh);
if (glide && step <= time) p -= (p - F[lastKey]) * (time - (step - 1)) / (time + 1);
```
Key 60 with the bytes f4 ce (-12, -50) gives 801h = 24012 Hz: the usual rate of the samples is 24000 Hz.

**Table F** (05:59cc), exact: `F[n] = T[n % 12] >> (7 - n / 12)` for n = 0 to 84, with T (decimal) =

    17144 18160 19240 20384 21596 22880 24244 25684 27212 28828 30544 32360

So F[0] = 133, F[60] = 4286, F[72] = 8572, F[84] = 17144. Do not work it out with powers of 2: the numbers differ.

**Unit of the bends.** Both are numbers of 16 bits with sign: `semitones = bend * range / 8192`. With the range 12 of the start 8192 = 12 semitones, 683 = 1 semitone, the ends -32768 and 32767 = 48. bend1 comes only from event e0, bend2 only from word 4 of command 10 and from value 5. The pitch of command 75 is passed on unchanged as bend2. Highest n is 83: what lies above falls by octaves.

lastKey = key + ch.tr1 + ch.tr2 of the note before in this channel (60 at the start); rg.transpose and global.tr are added and it is brought to 1 to 83 like n. step is 1 in the blank of the note-on.

Vibrato (tested): `p += ((F[n+1] - F[n]) * sine(phase) >> 7) * depth >> 12`, sine +-4096 over 512 steps, phase += speed per blank, for negative sine the step below n.

**Envelope:** `ADSR = tone & chAnd | chOr` (states: 501 of 501 voices). The chip does the rest.
**Echo share s:** 1-7eh = two voices: one dry with share 7fh - s, one into the echo with share s. 0 = one dry, 7fh = one wet.
**Chance** (tested): `s = (short)(a + b + 3711h); a = b; b = s; r = s % n`, also negative; start 9371h, 5713h.

**Voices** (05:38d0): a free one from a ring. None free: importance numbers of channels, table 5aa4: channels 0-8 have 1-9, channel 9 has 0, 10-15 have 10-15, 16 has 96 and so on. The voice with the highest number is taken (the last of equals), but only if the new channel's number is lower; if it is equal (the same channel) or higher, the note is dropped. The importance byte of the sound plays no part.
End of a voice: start and loop address to the silent block 5000h, KEY OFF. So the release runs with the sample as it is until its next jump back; from there on the voice plays the silent block.

### 4.5 Place in the room

Done by the main program (Sound_Direction 12e3e0, docs/sound.md): angle and strength become left/right with sign, at most 3fffh, + 8000h. The IOP only multiplies (above). Except ahead (45 to 135 degrees) one of the two is negative, never both; kept with output kinds 2 and 3, in stereo and mono the sign is dropped.

## 5. Music and film sound
| Buffer | Size | Holds |
|---|---|---|
| disc ring | 9c000h, two halves of 4e000h | packed file |
| undecoded blocks | 3 x 1000h | after the range decoder |
| mailbox | 1040h, one | decoded: words 1, 0, kind (0, 1 loop, 2 last), count; at 40h 1024 samples left, then 1024 right |
| output ring | 18000h, two halves of c000h | 200h bytes left, 200h right, ... ; a half = 256 ms |
| plain film ring | blocks of 1000h | |

| Step | Who |
|---|---|
| command 9 order 1 with a sector only opens; each order 2 reads one piece: 9c000h the first time (4e000h for a file too short for that), later 4e000h, asked for when +4 of the state block is 0 or more | 06:3678, 1d14 |
| at the end of the file the read place goes back to the loop place | 06:1824 |
| each blank: before the start up to 10 frames, until 2 wait; then 1 frame, while fewer than 3 wait | 06:1b64 |
| undecoded blocks go behind the state block to the main program, VU1 decodes, message 0 brings them back | main program |
| block taker writes them into the half that is free; mono: average of both | 06:31e0, 1f4c |
| first half full: endless DMA over the ring (channel 0, loop), BVOL of core 0 = 7fffh | 05:4bcc |
| interrupt at each half: it is marked empty; the other one not full = the output stops, and starts again by itself when a half is full | 06:1770, 1f4c |

| Matter | Rule |
|---|---|
| gain in the decoder | `fade * volume >> 7`, fade 0-127. States: volume 12500 in 51 of 60, 0 in the others |
| where 12500 comes from | main program: `4000h * 25000 / 7fffh` = 12500; 4000h is its general factor |
| fade | one step per blank, before the decoder: heard only after what already waits (up to about 0.6 s) |
| fade-in | begins in the first blank after command 10, not with the first sound: `127 * t / T`, cut, t = 1, 2, ...; T = 0 or 1: 127 at once. It runs on while the disc is still being read, and that part is not heard |
| fade of a frame | each frame of 1024 samples takes the fade of the blank in which it is unpacked, one gain for the whole frame. A port that decodes straight: t = blanks since the command |
| end | fade to 0, then 18000h / 7200 + 1 = 14 blanks, then DMA off and BVOL 0 |
| end, exactly | command 12 with T blanks: straight line from the fade now to 0 in blank T; the output stops in blank T + 14. With 0: stops in the next blank, a cut without fade |
| loop | in the decoder, exact to the sample (docs/music-format.md); no gap in the ring |
| pause | no command. The main program keeps the place with 18, ends with 12, and goes on with command 10, number -1 and word 6 = 1 |
| film sound, plain | 2000h bytes at a time, added to music if both run; ends at once |
| disc | a read that takes 1800 blanks is broken off and tried again |

## 6. Echo and other settings of the SPU2
| Register | Core 0 | Core 1 |
|---|---|---|
| MMIX | fc0h | fcch |
| MVOL | 3fffh | 3fffh (commands F207, F208) |
| AVOL (from core 0) | 0 | 7fffh |
| BVOL (stream) | 7fffh while a stream runs, else 0 | 0 |
| EVOL (echo) | strength | strength |

States: all as here in 60 of 60; EVOL 1fffh, 2fffh, 3fffh with kinds 2 to 5.
SPU2 memory: 5000h silent block, 5040h to 1c0000h samples, echo work memory ends at 1e0000h (core 0) and 200000h (core 1).
Change of echo (06:194): strength 0 and echo off; work memory of core 0, then core 1 cleared; kind, delay, feedback; strength on. The echo is silent meanwhile. Kinds are Sony's (0 off, 1 room, 2-4 studio, 5 hall, 6 space, 7 echo, 8 delay, 9 pipe).
`EVOLL = L * (127 - pan) / 64; EVOLR = R * pan / 64` (tested) runs 50 blanks after the start (hall, 3fffh, pan 40h) and after messages f1, f2, which the game does not use for this.

## 7. Functions
[sound-processor-functions.txt](sound-processor-functions.txt), 171 lines.

## 8. What a port must do instead
1. Sound output at 48000 Hz with 48 voices: PS2 samples, pitch, ADSR of the SPU2, left/right, a switch into the echo.
2. Load sets: read head, notes, instruments, samples. Slots and pieces are not needed; only "is set n loaded".
3. A clock of 60 per second with the order of section 1; events (4.1), controls of 4.3, limit per group, 4.4. Keep the cuts in the formulas.
4. `play`, `end with fade`, `does it play`, `volume over a time`, `place`: commands 10, 12-16. Handles from 10h; 1 and 2 stay for the streams.
5. Voice taking as in 4.4, or more voices: then nothing is ever cut off.
6. Volume steps of 180h per 2.1 ms, or any smoothing of about 0.1 s for the whole range.
7. Music: decode the file straight (docs/music-format.md), gain, sample-exact loop, fade, keep and continue, blanks since the start (command 19).
8. Film sound as a second stream with its own volume.
9. Echo kinds 0-9 with strength; one echo for all voices (both cores get the same values).
10. Command e: return the four words, or drop it together with the key.

**Can be left out:** commands 4, 5, 8, d, 11, 1a, 20-26; slots; mailboxes, state blocks, halves; DMA; 50 Hz; output kind 3; release regions, exclusive groups, control 7b outside set 0 (they do not occur on the disc); modules 00-03, 08-11 as such.

## 9. Open points

* Region flag 4 marks looped samples: all 2,742 looped ones have it, and besides them only one other (instrument a27h of set 0). It is tested nowhere in 05.
* Set 0 asks 39 times for 19 instruments (883h, 889h, 892h, 8bch...) that it does not hold. 17 of them are in some room sets, so those sounds are heard only in such rooms; 892h and 8bch are in no set and no voice of the disc.
* Files 176 to 180 and 188 were read whole: tones, flags and events hold nothing that is not described here.
* Packed film stream (-4, message 3): understood from code, never seen running in a state.
* Output kinds 1 to 3: tested in the interpreter, in no state.
