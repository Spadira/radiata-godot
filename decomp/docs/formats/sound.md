# Sound, music, films

Numbers, sizes and words: [README](README.md). Reader: `tools/formats/sound.py`.

IOP = sound processor; `06:44b0` = address in its module 06. "File" and the numbers of files and pieces are decimal. "Blank" = one picture of the screen, 1/60 s.

## Sound sets and voices: `SEQW`, `WAV `, `LIP `

One block behind the other; each says at +4 how long it is.

| file | what | list in file 5 | order of its keys |
|---|---|---|---|
| 3 | set 0, always there | - | |
| room, piece 9 | set 8 | - | |
| 176 | 3,504 voices | piece 29 (1d hex) | number x 10000 (decimal) + person |
| 177 | 1,305 voices | 28 | the same |
| 178 | 254 sets, places 1-6 | 27 | 10000 (decimal) + person and others |
| 179 | 50 sets, place 7 | 26 | |
| 180 | 4,214 voices of scenes | 30 | scene x 1000 + number |
| 188 | 246 sets in place of all seven | 31 | |

Loaded by SoundSet_Load (2de740), SoundSet_LoadForAll (2de610), voices by DiscVoice_Add (13e700). The place comes from Sound_FindFile (2a9080). The numbers 1c-21 hex in that function are two higher than the pieces of file 5, because they count from the head of the pack. SoundSet_SendStep (13e1c0) sends notes, instruments and samples to the IOP, where 06:44b0 takes them apart. The mouth part stays on the main processor.
**Take whole entries by the list in file 5.** Who cuts at sectors gets the mouth part of a set from file 178 or 179 without its beginning.

**Keys.** The lists of 176, 177, 179 and 188 are not in order of size; `Pack_FindKey` goes through a list from the front.
- 176, 177: persons 401 to 408 (decimal) are in them, too, and 178 has 10401 to 10408. No figure has these numbers.
- 179: number x 10000 + person, number 0 to 3.
- 180: "scene" is not a scene of file 186 but a number of its own, 10101 to 370601, given by script command 74 with 1f (hex).
- 188: scene of file 186 x 1000 + a multiple of 10.

### Notes: `SEQW`

| place | type | name | meaning |
|---|---|---|---|
| 0 | 4 letters | mark | `SEQW`; `SEQ ` = notes without instruments (not on the disc) |
| 4 | u32 | size | distance to `WAV ` |
| 8 | u32 | notes_size | bytes of notes from 20 on. Voices: below fc hex, or DiscVoice_Add refuses |
| c | u32 | instruments_size | the same as +c of `WAV `. Voices: below fc hex |
| 10 | u32 | 0 | |
| 14 | u32 | samples_size | the same as +14 of `WAV ` |
| 18 | u8 | has_mouths | 1 = `LIP ` follows. In every set of the disc but set 0 |
| 1a | u16 | instrument | voices: number of their one instrument; sets: 0. The code does not read it |
| 20 | | sounds | see below |

If the word at 20 is ffffffff, a table follows: for each number the place of its sound, counted from 20. It ends where the first sound begins. Many numbers share one sound. The number at +4 of a sound is not its number in this table: they differ in 7,096 of 7,590 sounds (decimal, different sets). Ask by the place in the table. Otherwise (voices) the sounds stand one behind the other.

| sound | type | meaning |
|---|---|---|
| 0 | u32 | length |
| 4 | u16 | number |
| 6 | u16 | group and limit |
| 8 | u8 | importance |
| 9 | u8 | channels, n |
| a | u8 | ticks for a beat, 75 (decimal); two sounds of set 0 (94 and 95, decimal) have 80 |
| b | u8 | form; 1 = the length of a note is its wait and is not written |
| c | n x u32 | place of each channel's events, counted from behind these 12 bytes; 0 = none |

Events: [sound-processor.md](../sound-processor.md) section 4.1. They run to `b0`, wait, `7f`, any byte.

### Instruments and samples: `WAV `

| place | type | name | meaning |
|---|---|---|---|
| 0 | 4 letters | mark | `WAV ` |
| 4 | u32 | size | distance to the next block |
| 8 | u32 | samples | where the samples begin, from this head on |
| c | u32 | instruments_size | bytes of instruments from 20 on, **without** a 0 at the end. In one set they reach right up to the samples: do not wait for a 0 |
| 10 | u32 | samples_room | samples, filled up to a multiple of 80 hex |
| 14 | u32 | samples_size | bytes of samples |
| 18, 1a | u16, u16 | instruments, regions | how many. Filled in only for voices (1, 1) and set 0 (98, 98 decimal), else 0. The code does not read them |

Instrument: u16 length, u16 number, then regions. A length of 0 ends the regions; this end is 4 bytes (hex 00000000) and counts in the length of the instrument.

| region | type | meaning |
|---|---|---|
| 0 | u16 | length: 14 hex alone, more with a tone |
| 2 | u16 | **the tone begins so many bytes before the end of the region**; 0 = standard tone |
| 4 | u8 | bits (velocity curve, glide, release) ; on the disc only 4 (the sample loops, tested by nobody) or 0 |
| 5 | u8 | exclusive group |
| 6 | u16 | length in blanks |
| 8, 9 | u8, u8 | lowest and highest key |
| a, b | u8, u8 | lowest and highest velocity |
| c, d | u8, u8 | left, right |
| e, f | s8, s8 | half tones, 1/64 half tones |
| 10 | u32 | place of the sample, from the first one on |

| tone (18 hex) | type | meaning |
|---|---|---|
| 0, 2 | u16, u16 | envelope of the sound chip, ADSR1 and ADSR2 |
| 4, 5 | u8, u8 | volume, pan |
| 6 | u16 | pitch |
| 8 | u8 | time of the glide |
| 9-b | | 0 |
| c, e | u16, u16 | curve of the volume, where it begins again. Places from the tone on, 0 = none |
| 10, 12 | u16, u16 | the same for pan |
| 14, 16 | u16, u16 | the same for pitch |

Curve: words, high half the value, low half in how many blanks it is reached; ffffffff = end, or back to the second place.

Samples: blocks of 16 bytes for 28 values. First byte: low half shift, high half filter. Second byte: bit 0 last block, bit 1 repeat, bit 2 the loop begins here. Then 14 bytes, low half first. Every sample ends with bit 0. In a voice the block `WAV ` is filled with 0 beyond samples_room, so that it ends at a multiple of 400 (hex) of the entry. Go by +4, not by +8 and +10. Between two samples and behind the last there can be filler blocks, all 0 or a first byte of any value, then 07 (hex), then 0 or 77 (hex) in every byte. No region points at them.

### Mouth: `LIP `

| place | type | meaning |
|---|---|---|
| 0 | 4 letters | `LIP ` |
| 4 | u32 | length of the block |
| 8 | u32 | bytes from 10 on; 0 = nothing for the mouth (rooms, set 0, file 188) |
| c | u32 | 0 |
| 10 | | blocks, each with a mark of 4 letters and its length at +4; then 0 |

`LIPT` (only the sets of files 178 and 179): 0 at +8 and +c, from 10 on one word for each sound: number of its table, 0 = none. The end is filled with 0.

`VSC `:

| place | type | meaning |
|---|---|---|
| 0, 4 | 4 letters, u32 | mark, length |
| 8 | u32 | number of the table |
| c | u32 | 0 |
| 10 | u32 | bytes from here on |
| 14 | u32 | n, how many entries |
| 18, 1c | u32, u32 | where times and values begin, from 10 on |
| 20 | n x u16 | times in 1/60 s, never falling; equal neighbours are usual. The values follow at once, without filling, also when n is odd |
| then | n x u8 | value: 1 to 7, 0 = shut; it holds from this time to the next. Then 0 up to a multiple of 10 |

Voice_FindLips (13df30) looks up, Sound_MouthAt (12e270) asks, Face_StepMouth (2af6b0) uses it. It only tests "not 0". A voice has one `VSC ` and no `LIPT`. A table can be empty (n = 0, 62 different voices and 5 tables of sets, decimal): the mouth stays shut.

Which value holds: t = whole part of (3 + time the voice has played + pictures ahead asked for), in 1/60 s from the moment the sound processor began it. The answer is value[j - 1] for the first j from 1 on with times[j] >= t, and 0 when there is none. The face asks 6 pictures ahead (`Face_StepMouth` 002af6b0), so with the fixed 3 the mouth runs 9 pictures ahead of the sound, which gives it time to open.

In set 0 (file 3) the empty mouth part stands **before** `WAV `, inside the block of the notes.

Traps for a port: the last value of a `VSC ` is never used (it only marks the end). How many numbers a set has: (word at +24 hex - 4) / 4, because the first sound begins right behind the table. The game takes this for the sets 1 to 8; for set 0 it is fixed at 286 (decimal).

## Music

[music-format.md](../music-format.md) has the head and the arithmetic. Besides:

* Every checksum of all frames is right in all 134 files. The game does not stop for the few numbers in the file that it does not need.
* **Behind the last frame of a piece that loops stand its first loop frames once more**, byte for byte, with their old numbers (938, 939 ... behind 8080), up to the end of the block. 79 of 79 pieces have them, 17 to 25,759 frames.
* In file 58 (music 17) the copies go round more than once: behind the copy of its last frame, 1080, frame 469 comes again.
* What they are for (06:2d38-2e48): after the last frame the decoder goes to the next half of its ring, where the disc has put the block of the loop, and looks there for the loop frame by number. If that half is not filled yet, it goes on with the copies; with each one the number it looks for grows by one. So a slow disc makes no gap.
* A port that has the whole file leaves the copies out: after frame "last" go to the loop frame.
* Order of a file: head (20 hex), zeros, table, frames; `ffffffff` where a block of 4e000 bytes ends early, then zeros; behind the last frame also `ffffffff` and zeros.
* The place of the loop, +10, is where the loop frame begins.
* Files 85 and 116 (music 44 and 75) are the same.

## Films, files 8-16

Started by Film_Start (2bd780; film n = file n + 7), read by Movie_ReadThread (1ada30), taken apart by Movie_Split (1ac770).

**Unscramble first** (Movie_Unscramble, 1aea50). In blocks of 64 bytes, 8 numbers of 64 bits each:

    plain[i] = (stored[i] xor K[i] xor C[i]) - 57 - b          57 decimal; b = number of the block, 0-31 over and over (2048 bytes a round)
    K = low half of the 16-byte key of the scrambled program files for even i, high half for odd i (19e9f0; KEY in tools/py/disc.py)
    C = 432f96439f773428 7726fdc15439f654 35f437939fff7ccd 64327fccdf7ef358 5432678932464312 ccdefacd32432146 43299f7658321943 7739fd014df73254

All with 64 bits, what is too large falls off. The filler in the last sector was not scrambled; it is 0 on the disc.

**Then it is a plain MPEG-2 program stream** (ISO 13818-1):

| start code | what |
|---|---|
| 1ba | head of a pack, 14 bytes, at the start of a sector |
| 1bb | system head, once |
| 1e0 | picture: MPEG-2 video, 640 x 448 (ISO 13818-2) |
| 1bd | sound. Its data begin with ff 90 00 and the channel, 0 or 1 |
| 1be | filler |
| 1b9 | end, alone in the last sector. Movie_ReadThread tests just this |

| channel | sound |
|---|---|
| 0 (films 1-5) | 16 bits, 48000 a second, **blocks of 1000 hex bytes: 1024 values left, then 1024 right**. Not in turns, as players expect |
| 1 (films 6-9) | **a whole piece of music in the format of the section above**, head and all. All checksums are right |

Films 8 and 9 carry music 44 byte for byte. Films have no loop.

| film | pictures | a second | sound |
|---|---|---|---|
| 1, 2, 3, 4 | 1219, 530, 464, 935 | 30 | plain |
| 5 | 151 | 29.97 | plain |
| 6, 7 | 1950, 3851 | 30 | packed, 3047 and 6018 frames |
| 8, 9 | 7704, 7704 | 30 | packed, 12038 frames |

Trap: the sound of films 6 and 7 breaks off before the length its head names, right behind the last frame. Go by the number of frames.
For a port: unscramble, cut out picture and sound, convert both once.

## File 1: modules of the sound processor

Twelve packed blocks (`SLZ`) in a chain, each an ELF file for the MIPS R3000, relocatable: heads, `.text`, `.rodata`, `.data`, `.iopmod` (name and version), relocations. Which is which: [sound-processor.md](../sound-processor.md) section 1. A port needs none of them.
