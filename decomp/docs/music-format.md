# The packed music: format and decoder

All numbers with "hex" or behind `0x` are hexadecimal. IOP = sound processor. "06:27a4" = address in its module 06
(block 6 of disc file 1); "vu 14e" = pair address in `vu1.py 0x146b00`. Addresses with eight digits = main program.

**In one sentence:** a frame is 2 x (28 scale numbers + up to 864 whole numbers) packed with a range coder (fixed table); then
power 4/3, scale, 16 rotations at each band border, an inverse cosine transform of 32 for each band, and the **synthesis filter of
MPEG-1 audio** (32 bands, window D[512]).

**Relation to known formats.** A relative of MP3 (MPEG-1 layer III): same filter bank and window, same power 4/3, same steps of
2^(1/4), 8 of the 16 rotations are layer III's alias coefficients. Different: range coder and one table per file in place of Huffman
codes, cosine transform of 32 without window or overlap in place of the MDCT of 18/36, 27 bands of 32 numbers, no bit
reservoir, no block types. vgmstream calls the format TAC.

## 1. Who does what

| step | where | proof |
|---|---|---|
| read the disc, checksum, range decoder | **IOP**, module 06 | 06:22c8, 2f74, 3080 |
| blocks of 0x1000 bytes to main memory | IOP -> main | six places, voice object +3c and +40, each +0x80 |
| start VU1 once for each channel | Music_QueueBlock, Music_StartVu | 146b00 = left with the program, 1490e0 = right |
| power, scale, rotations | VU1, entry 0xdc | |
| cosine transform | VU1, entry 0x282 | |
| filter bank, 16 bits | VU1, entry 0x2d2 | |
| collect, pack to 16 bits, keep the filter's memory | Music_FetchSamples | |
| sum and difference, first and last sample, mono, film sound mixed in | **IOP** | 06:3358, 1f4c |

The main processor reads no bits at all. It only passes blocks on.

## 2. File head (additions to docs/sound.md)

| at | what |
|---|---|
| 0 | place of the table; the frames follow right behind it; behind the last frame of a looping piece stand its first loop frames once more, for the case that the disc is late |
| 4 | samples for each byte x 2^18, about 2^28 / mean length of a frame. Only used to tell the game how many seconds are loaded beyond the output (06:3c70: (bytes waiting in the disc ring - 0x18000, not below 0) x (this >> 8) / 49152000), word +4 of the state block (docs/sound-processor.md section 3) |
| 8, a | loop: number of the frame (from 1, as frames count themselves; 0 = the piece does not loop) and first sample in it (from 0). c, e: last frame and last sample in it (that one is still played) |
| 18 | 1 = channels are sum and difference |

**Table** (06:3080): 256 frequencies f[0..255], 7 bits each, or 15: byte b < 0x80 -> b; else (b & 0x7f) | next << 7.
The sum is always **16383** (134 of 134 files). cum[0] = 0, cum[s+1] = cum[s] + f[s]. One table for the whole file; it never changes.

**Frame**

| at | what |
|---|---|
| 0 | CRC-16 from byte 4 to the end: polynomial 1021 (hex), highest bit first, start ffff, all bits turned round at the end |
| 2 | bits 0-14 length - 8; **bit 15: scale numbers are differences to the frame before** |
| 4 | number of the frame, from 1 |
| 6 | how many numbers the frame holds: 56 + 32 x bands in use. The game does not read it |
| 8 | range coder: starts here, ends exactly at the end of the frame |

Frames 1, 65, 129 ... and the loop frame carry whole scale numbers (bit 15 = 0). In all 79 looping files the loop frame does, and
it begins its block of 0x4e000 bytes. Those are the places where one can begin.

## 3. Range decoder (06:27a4-2be8)

A carryless coder of Subbotin's kind, 32 bits, unsigned arithmetic. New for each frame, both channels in one stream.

    start:   code = 4 bytes, highest first; low = 0; range = 0xffffffff
    norm():  while ((low ^ (low + range)) < 0x1000000) { range <<= 8; shift(); }      // 06:2870
             while (range < 0x10000) { range = ((0 - low) & 0xffff) << 8; shift(); }  // 06:28d0
    shift(): code = code << 8 | next byte; low <<= 8
    symbol():  range >>= 14; q = (code - low) / range;  s = symbol with cum[s] <= q < cum[s+1]
               low += cum[s] * range; range *= f[s]; norm()
    raw(n):    range >>= n;  q = (code - low) / range;  low += q * range; norm(); return q

    number():  s = symbol()
               v = s                if s < 254
               v = 254 + raw(8)     if s = 254     (06:2950)
               v = raw(13)          if s = 255     (06:2a70)
               return v odd ? -(v + 1) / 2 : v / 2                               // 0, -1, 1, -2, 2 ...

In the first loop of norm the new range is computed before `low` is shifted; in the second also (it uses the old low).

    for channel 0, 1:
        for i in 0..27:  g[i] = number();  if (bit 15) g[i] += prev[channel][i];  prev[channel][i] = g[i]     // 16 bits
        for band 0..26:  if g[1 + band] != 0:  32 numbers q[band][0..31]    else the band is silent

The test for "band in use" is made on the sum, not on the difference (06:2ba4-2bc8), so nobody can read a frame with bit 15
without the frames before it. After a bad frame the game drops frames until one without bit 15 comes (flag at 06:2754); dropped frames are left out, not replaced by silence. If it cannot go on after about 65 tries in a row, the piece ends (06:25f0).

## 4. The block for VU1

0x1000 bytes, 0x800 for each channel, numbers of 16 bits:

| number | what |
|---|---|
| 0, 1 | mark: 0, 1 = the loop starts here (skip its first samples), 2 = last frame. Music_QueueBlock takes the byte and writes 6de80100 (UNPACK V4-16, 232 vectors to 0x100) over it |
| 2 | gain = fade (0-127) x volume >> 7 (06:2c18). In all 8 states looked at 12402 = 127 x 12500 >> 7. Largest possible 32511 (volume 7fff hex, which a film in packed form sets) |
| 3-5 | not used |
| 6-33 | the 28 scale numbers |
| 34- | the numbers of the bands in use, without gaps, 864 at most |

## 5. Data memory of VU1 (addresses in vectors)

| at | first run (0xdc) | second (0x282) | third (0x2d2) |
|---|---|---|---|
| 000-0ff | out: spectrum, band x 8 vectors | in | 000 = gain |
| 100-1e7 | block of one channel | | 100-17f window D, 180-187 constants of the fast cosine transform |
| 1f0-1ff | rotations: 1f0 cs, 1f8 ca | | |
| 200-2ff | .x power table (512), .y scales | | **memory of the filter**, 1024 floats, both in and out |
| 300-3ff | rest of the table | in: matrix 32 x 32, out: [time][band] | in: that, out: 1024 whole numbers |

Music_FetchSamples saves 200-2ff to the voice object's +f0 (left) and +f4 (right). The next chain sends it back. A port needs one such
memory for each channel. Voice_Construct clears them; no other place that does so was found.

## 6. Arithmetic, for one channel

**a) Scale and power** (vu 0e1, 191-281)

    base = g[0] == 0 ? 511/512 : 2^(-g[0]/4)          // table 512 + n, component y; n = 0..127
    step = base * 2^(-g[1 + band])                     // table 640 + n, component y
    a = |q| * step                                     // always below 1
    x[band][k] = sign(q) * 2 * a^(4/3)

The game takes the power from a table of 512 places with straight lines between them (P[i] = 2 (i/512)^(4/3), i = int(a * 512),
P[i] + (a * 512 - i)(P[i+1] - P[i])). To be the same to the last bit do that; the exact power differs a little for small a.
A band number of 0 means silence. The band number counts downwards: larger = quieter. Bands 27-31 are 0 (vu 0df).

**b) Rotations at the band borders** (vu 133-18d), for every border n = 1..27 (the last one fills part of band 27) and i = 0..15:

    u = x[32n - 1 - i];  l = x[32n + i]                // x as one row of 1024
    x[32n - 1 - i] = u * cs[i] - l * ca[i]
    x[32n + i]     = l * cs[i] + u * ca[i]
    cs = 1 / sqrt(1 + c^2),  ca = c / sqrt(1 + c^2)
    c = -0.6 -0.57 -0.535 -0.43 -0.33 -0.26 -0.185 -0.14 -0.095 -0.7 -0.041 -0.2 -0.0142 -0.007 -0.0037 0

-0.7 and -0.2 break the row; likely -0.07 and -0.02 were meant. They are in the tables of the game and must stay.

**c) Cosine transform** (vu 282-2cb), for each band by itself, no overlap with the frame before:

    s[t][band] = 1/4 * SUM k=0..31  x[band][k] * (k == 0 ? sqrt(1/2) : cos((2t + 1) k pi / 64))        t = 0..31

**d) Filter bank** (vu 2d2-52f) = MPEG-1 audio (ISO 11172-3), unchanged, for t = 0..31:

    move V up by 64;  V[i] = SUM b=0..31  cos((16 + i)(2b + 1) pi / 64) * s[t][b]        i = 0..63
    U[64j + i] = V[128j + i];  U[64j + 32 + i] = V[128j + 96 + i]                        j = 0..7, i = 0..31
    out[32t + i] = gain * SUM j=0..15  U[32j + i] * D[32j + i]                            i = 0..31

D is the standard's synthesis window (0, -0.000015259 ... 1.144989014 ...). It lies at 14b3f8 (256 floats) and 14b800 (256).
The game computes V with a fast 32-point transform (vu 2dc-4cc) and moves a pointer, not the data.

**e) To whole numbers** (vu 509-558): + 0.5, or - 0.5 below zero; clamp to -32768..32767; cut the fraction.

**f) After that, on the IOP** (06:3358): sum and difference if head +18 is 1: left = clamp(a + b), right = clamp(a - b), a = first channel.
In the loop frame the first `loop sample` samples are left out, but only when it is reached by going round (mark 1), not the first time through; in the last frame everything behind `last sample`. Mono is
(left + right) / 2, rounded towards 0 (06:20a8).

## 7. What a port must take care of

* 1 frame = 1024 samples for each channel, 48000 Hz; first channel = left. The filter delays by about 480 samples; the game leaves the delay in.
* **Going round the loop:** play up to and with the last sample, then decode the loop frame **with the filter memory of the last frame**
  and leave out its first samples. Nothing is reset. (The loop sample is 767 in most pieces, so the filter has settled by then.)
* **One sample too many:** in 66 of 78 looping pieces what follows the last sample fits the loop best when the last sample and the
  loop sample are the same moment. The game plays both (06:33cc counts last + 1). A port may leave one of them out.
* Odd bands lie upside down: k = 0 of band 1 is 1500 Hz, k = 31 is 750 Hz. Layer III turns the sign of every second sample of
  the odd bands; this format does not. So the rotations of b) do not join neighbours in frequency. Do not "repair" it.
* Gain: use 32767 for full volume, the gain is the last factor before rounding.
* Look out for `ffffffff` in place of a frame: go on at the next multiple of 0x4e000.
* A player that starts in the middle must start at a frame with bit 15 = 0; its first ~480 samples are still wrong (empty filter).

## 8. Program: `tools/py/music.py`

    python tools/py/music.py ISO                    all pieces, length, where they loop
    python tools/py/music.py ISO 9 piece.wav 1      piece 9 as a WAV file, and once more from the start of the loop

A complete decoder in Python (needs numpy; the window D is read from the main program). `Frequencies`, `Bits` and `Channel.read` are section 3,
`spectrum` 6a-b, `Channel.samples` 6c-e, `Piece.frame` 6f, `Piece.play` the loop.

## 9. Tests

| test | result |
|---|---|
| range decoder ends exactly at the end of the frame, and +6 fits (up to 58 frames of each of the 134 files) | 7030 of 7030 |
| the real VU1 program in a small interpreter against the formulas (files 42, 50, 58, 84, 131, 174; 12 frames, both channels) | spectrum equal to 2e-7; samples differ by 1 at most, 99.6 % and more equal |
| finished blocks in saved states of the engine against the file from the disc (8 states, 6 pieces) | 48 of 48 blocks found; 99.8 % of the numbers equal, largest difference 1 |
| wave of file 50, 200 frames | smooth; steps at the joints of frames only 12 % larger than inside (no overlap in 6c) |
| frame headers of all 402,167 frames | places of whole scale numbers as in section 2 |

The states come from the recompiled engine, not from a PS2. Symbols 254 (2739 times) and 255 (7 times)
occur in the first 60 frames of 34 files, and those frames end at the right place too. The interpreter uses normal rounding, the PS2 cuts: differences of 1 are expected.

## 10. Open

* Sum and difference: the only file with it (58, music 17) is silent (every frame 19 bytes or less). Taken from the code, not heard.
* Film sound in packed form (Stream_PlayFilm) runs through the same decoder by the code; the sound of films 6 to 9 is a whole piece in this format; all its checksums are right.
* The way round the loop was read from the code; that frame and sample fit was tested on all 79 looping pieces (the loop frame has whole scale numbers and begins its block in all of them).
