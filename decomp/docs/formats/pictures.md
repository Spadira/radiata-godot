# Pictures

Numbers, sizes and words: [README](README.md). Reader: `tools/formats/pictures.py`.

The two pieces `FISA` and `FISP` occur only inside of model files and are read by `models.py`.

## FIS: a picture

Files 4, 189, 190, 191, 192, 195, 199, 205, and inside of [model files](models.md).
It is a ready transfer for the graphics chip: palette first, then the dots. `Texture_MakeFile` 00302840 builds the same thing in memory, `Texture_Prepare` 0030b950 reads it, `Texture_MakeTex0` 0030b6d0 makes the texture register.

| part | size | note |
|---|---|---|
| piece head | 10 | at 0 |
| PictureHead | 20 | at 10. **All ways below count from here**, but for the two "once more" at +20 and in PictureDots +10: these are the first word of the filler that follows, so they are its length and the way to the tags at once |
| filler | first byte = its own length | rest 0. Only when there is a palette |
| SendTags, palette | 80 + 4 for each colour | only when there is a palette |
| PictureDots | 10 | |
| filler | first byte = its own length | brings the tags to a multiple of 80, counted from the start of the file, not of the piece |
| SendTags, dots | 80 + dots | |

PictureHead:

| at | type | name | meaning |
|---|---|---|---|
| 0 | u16 | picture_flags | bits 0-2: 0 = 4 bit, 1 = 8 bit, 2 = 16 bit, 3 = 24 bit, 4 = 32 bit. 1000 always. 2000 = dots are sent as 32-bit words. 8000 = has a palette |
| 2 | u16 | palette_colours | 0 = none |
| 4 | u32 | file_key | first name of the picture |
| 8 | u32 | piece_key | second name |
| c | u32 | dots_block | way to PictureDots, 0 = only a palette |
| 10 | u32 | palette_bytes | 4 * colours |
| 14 | u32 | palette_tags | way to the SendTags of the palette, mostly 70, also 30 and 90 |
| 18 | u16 | palette_format | 0 = 4 bytes a colour. Always 0 |
| 1a | 6 bytes | | 0 |
| 20 | u32 | way_to_palette_tags | the SendTags of the palette once more, counted from here. Already the first word of the filler, so only with a palette: without one PictureDots stands here |

PictureDots:

| at | type | name | meaning |
|---|---|---|---|
| 0 | u16 | width | **as sent**, see below |
| 2 | u16 | height | as sent |
| 4 | u32 | dot_bytes | |
| 8 | u32 | dots_tags | way to the SendTags of the dots |
| c | u16 | dot_format | what it really is: 13 = 8 bit, 14 = 4 bit, 0 = 32 bit, 1 = 24 bit |
| e | u8 | width_bits | true width as a power of 2, rounded up |
| f | u8 | height_bits | true height as a power of 2, rounded up |
| 10 | u32 | way_to_tags | the SendTags of the dots once more, counted from here |

SendTags, 80 bytes:

| at | value | meaning |
|---|---|---|
| 0 | 0 | free row, a copy in memory gets a DMA tag here |
| 10 | 1000000000008004, e | GIF tag: four registers follow |
| 20 | BITBLTBUF, 50 | in the file only the buffer width (bits 48-53) and format (56-61). **The place is 0 and is filled in after loading** |
| 30 | 0, 51 | TRXPOS |
| 40 | width, height << 32, 52 | TRXREG |
| 50 | 0, 53 | TRXDIR |
| 60 | 0, 0, 11000000, 51000001 + n | VIF: FLUSHA, DIRECT. n = rows of 10 bytes behind the tags |
| 70 | 0800000000008000 + n, 0 | GIF tag for the picture |

The palette is sent as a picture. Its width is 16 up to 256 colours, 32 up to 1024.

**Reading the dots**
* 2000 not set: plain rows. 4 bit: the lower half of a byte is the left dot.
* 2000 set: the dots were sorted as the chip keeps them. 8 bit: true size = width * 2, height * 2. 4 bit: width * 2, height * 4. A port has to undo the order of the chip's blocks. No picture that is a file of its own does this; most pictures of figures and rooms do.

**Reading the palette**
* 256 colours: swap bits 3 and 4 of the number. More than 256: the next palette begins 256 colours later.
* 16 colours: palettes lie in pairs, 8 colours side by side, two rows for each. Colour i of palette p is at (p / 2) * 32 + (p % 2) * 8 + (i & 7) + (i >> 3) * 16.
* Alpha 80 (hex) is full. Double it, at most 255.

| file | pictures | size and kind |
|---|---|---|
| 4 | 1 | 256 x 80, 4 bit, 32 colours: letters of the debug text (`DebugText_LoadLetters` 00315370) |
| 189 (kind 0) | 39 | mostly 512 x 256, 8 bit; one of 512 x 480, two of 4 bit |
| 190 (kind 1) | 1 | 512 x 256, 8 bit |
| 191 (kind 2) | 509 | 256 x 256, 8 bit, 256 colours |
| 192 (kind 3) | 182 | 512 x 256, 8 bit, 256 colours. 1,005 numbers, the others are empty |
| 193, 194, 196-198, 200, 201 | 0 | not on the disc |
| 195 (kind 6) | 1 | 512 x 256, 8 bit, 192 colours |
| 199 (kind 10) | 42 | 512 x 256 or 512 x 128, 8 and 4 bit, one behind the other, each at a sector |
| 205 | 231 | 64 x 64, 4 bit, 32 colours: portraits |

File 205 is one pack with keys. It has 1,026 places, 795 of them are marked as missing. Key = person, or person + 2000 (decimal) for each two numbers of clothes. `PictureSheet_Copy` 003164c0 uses only the first 16 colours of a portrait.

Traps:
* The dots must lie on a multiple of 80 bytes for the DMA. A port without DMA can ignore this.
* Behind the picture in 190 and 195 lie bytes nobody reads. Trust `bytes`, not the size of the block.
* Read 199 by its list, not as one picture.

## FISA and FISP: moving pictures

A picture is a small chain of pieces: one `FIS`; or several `FIS` and a `FISA` (a film); or a `FIS` and a `FISP` (cut out for particles).

**FISA** (film), from +10 of the piece: u16 how many steps (16 of 120 films have more steps than pictures), u16 what follows the last (0 again from the start, 1 back, 2 stay), u32 length of a round, then for each step u32 place of the PictureHead of its picture (10 behind its tag `FIS`), counted from the first tag of the chain, and u32 how long. Times are 1/60 s, their sum is the length of the round. A picture can come up in several steps.

**FISP** (particles): u32 how many layouts, then their places, counted from +10 of the piece. A particle keeps the time left for its picture: it goes down by dt, and while it is 0 or less the next picture comes and its time is added, so what was over is kept and several can pass at once. A round is counted each time the last picture is over; with "stay" the last picture is shown again and again and counts a round each time. To and fro counts one at the end and one when the first picture is over on the way back (the last and the first picture are shown twice in a row). (1 to 6 layouts; the 1,191 pieces in the different model files are 456 different ones: 257 have just one, 24 have six.) `Particles_SetPicture` (002024a0) takes the layout with the number `picture_number` of the particles. A layout:

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u8 | frame_count | frames f |
| 1 | u8 | layer_count | layers l drawn one over the other: 1, 2 or 4 |
| 2 | u8 | sub_palette | pictures with 16 colours: which palette of the picture |
| 3 | u8 | end_way | 0 again from the start, 1 back (not on the disc), 2 stay |
| 4 | u32 | round_length | sum of the times of one layer, cut off. Not read |
| 8 | u16 | width | width on the screen; the diagonal is added to the ball round the particles |
| a | u16 | height | height |
| c-f | u8 x 4 | layer_blends | blending of each layer: 0 solid, 1 adds (ALPHA_1 = 48), 3 mixes (ALPHA_1 = 44). For layers in use only 1 and 3 occur. Any one not 0 = no depth is written |
| 1c | u32 | unpack | VIF 6c0902e0, 9 rows |
| 20 | u32 | layers | l |
| 24 | u32 | frames | f |
| 28 | u32 | rows_of_a_layer | 5 x f |
| 30-3f | u32 x 4 | picture_tag | GIF tag |
| 40-5f | u32 x 8 | picture_registers | TEX0_1 twice, filled in by the game |
| 60-6f | u32 x 4 | blend_tag | GIF tag |
| 70-af | u32 x 10 | blend_registers | ALPHA_1 of each of four layers, unused ones 4a |
| bc | u32 | unpack_frames | VIF 6cNN02e9, NN = 5 x f x l rows |
| c0 | row x NN | frames | layer after layer, frame after frame, 50 bytes each |

A frame, 50 bytes:

| offset | type | name | meaning |
|---|---|---|---|
| 0-7 | float x 2 | first_corner | x y |
| c | float | show_time | 1/60 s. Only that of layer 0 is read |
| 10-17 | float x 2 | second_corner | x y |
| 1c | float | show_time_again | the same time |
| 20-2f | float x 4 | first_texture_place | u v 1 1 |
| 30-3f | float x 4 | second_texture_place | u v 1 1 |
| 40-4f | float x 4 | tint | red green blue opacity; can be above 1 |

Trap: a layout number equal to the count gets through the test of the original; no file has it.

## PAF1: a flat animation

File 203, always in a pack. Entry n is animation n. The key of an entry is how far the widget moves in x when the picture is wide. Player: `Animation_Start` 00309fa0, `Animation_Step` 003083f0, backwards `Animation_Rewind` 003083b0.

| at | type | name | meaning |
|---|---|---|---|
| 0 | char[4] | | `PAF1` |
| 4 | u16 | play_flags | bits 14-15 at the end: 0 stop, 1 again, 2 back and forth. Bit 13 backwards, never set on the disc |
| 6 | u16 | | 0 |
| 8 | u16 | length | in 1/60 s |
| a | u16 | sprite_count | |
| c | u16 | last_key | way from the first key to the last, in words |
| e | u16 | | 0 |
| 10 | | | first key |

Key: u16 time, u16 number of changes, u32 way back, u32 way on (both in words of 4 bytes, 0 = none), then the changes.
Change: u16 sprite, u16 0, u32 mask, then values. The mask has 2 bits for each kind, kind 0 lowest: 0 no, 1 set, 2 add. Bits 26 to 31 are 0.

| kind | words | value |
|---|---|---|
| 0 | 2 | flags, mask of flags |
| 1 | 1 | order of drawing |
| 2 | 1 | s16 x, y |
| 3 | 1 | u, v in the texture |
| 4 | 1 | middle for turning |
| 5 | 1 | width, height |
| 6 | 2 | float scale x, y |
| 7 | 1 | colour of all corners, 80 = full |
| 8 | 1 | texture: 0-7 place, 8-15 format, 16 opacity, 17-18 mode, 20 on palette (bit numbers decimal); ff = leave |
| 9 | 1 | float turn |
| 10 | 4 | colour of each corner |
| 11 | 1 | blending |
| 12 | 1 | filter |

Traps: kind 7 and 10 change the same thing. Values with "add" go on top of what is there, so keys cannot be skipped.

## Letters: file 26

One pack, each entry SLZ. `Font_Order` 002ba510, `Font_Take` 002ba200. More in [texts.md](../texts.md).

| entry | what |
|---|---|
| 0 | 32 signs |
| 2, 3 | 304 and 121 letters |
| 10, 11 | their codes, Shift-JIS, 2 bytes each, first byte first |
| 22, 23 | their widths in dots, u8: from the left edge of the picture to the last dot used, that dot not counted |

A letter has 32 x 32 dots of 4 bits: 200 bytes, plain rows, the lower half of a byte is the left dot. There is no palette in the file. The program has one of 64 colours (`Text_Palette` 0034fad0).
Trap: the code never sends these pictures as they are. `Text_Draw` 002b8d30 copies each letter into a sheet of 512 x 192, up to 192 letters at once. The sheet has 8 bits a dot and holds two letters in one place, one in the lower and one in the upper 4 bits.

## Files 6 and 7: for the browser of the console

The game does not read them. They belong to an installation on a hard disk and come from another game of the same makers ([disc.md](../disc.md)).

| file | piece | what |
|---|---|---|
| 6 | 0 | text with lines `NAME = value`: how the program is started |
| 6 | 1 | the letters `PS2X` in a line of their own, then such lines: title, colours and lights for the browser |
| 6 | 2 | icon, below |
| 7 | 0, 1 | two PNG pictures |
| 7 | 2 | text with such lines |

Icon: u32 10000, u32 number of shapes (1), u32 kind of picture (bit 3 = packed), float 1, u32 number of corners. For each corner: s16 x 4 for each shape (place), s16 x 4 direction, s16 x 2 place in the picture, u8 x 4 colour. Then the motion: u32 1, u32 length, float speed (this file has the whole number 1 there, as a float almost 0), u32 start, u32 number of frames; for each frame u32 shape, u32 number of keys, float x 2 for each key.
Then the picture of 128 x 128 (decimal) dots of 16 bits: u32 packed length, then a u16 n, over and over. n up to feff: the next dot n times. From ff00 on: 10000 - n dots follow as they are.
