# Music and sounds

    python tools/py/sounds.py FILE                  # what is in a piece of music or a sound set
    python tools/py/sounds.py FILE -wav FOLDER      # the samples of a sound set as WAV
    python tools/py/sounds.py -scripts FOLDER...    # which music and sounds the story scripts start
    python tools/py/sounds.py -check DISC           # test every file below an unpacked disc

Two objects: the **manager** `[37fe30]` decides what plays (this page). The **driver** `[37f208]` talks to the sound processor.

## File numbers

The game's own numbers are explained in [disc.md](disc.md). An unpacker that leaves out the empty files counts lower: **one lower** for everything on this page above 16. Both are given as game / unpacked. Rooms: game file = room + 206 (`f_002a9000`); `rooms.py` of the engine turns that into a folder.

## Music

**File = 41 + number**, unpacked 40 + number (table at 14673e; number 0 = silence). 134 pieces, 2 hours and 23 minutes in all.

The format is tri-Ace's own. **vgmstream reads it**, under the name TAC, and names this game in its source (`src/meta/tac.c`). It expects files without an ending or with `.aac` (not tried here). **[music-format.md](music-format.md) describes the format to the last step**, and `python tools/py/music.py ISO 9 piece.wav` turns a piece into a WAV file. That is the short way for a port: convert once, keep the loop point.

| at | what |
|---|---|
| 0 | where the table for unpacking begins. In pieces that loop everything before it is empty |
| 4 | samples for each byte x 2^18; only used to tell how many seconds are loaded |
| 8, a | the loop begins in this frame (counted from 1), at this sample (from 0) |
| c, e | number of frames, last sample of the last one |
| 10 | block in which the loop begins; the same as 14 = plays once |
| 14 | length of the file |
| 18 | 1 = left and right are stored as sum and difference (one piece, number 17) |

48000 samples a second, stereo, 1024 samples a frame. Frames follow the table: checksum (2 bytes, CRC-16 with polynomial 1021 (hex), start ffff, turned round at the end, from byte 4 to the end of the frame), length without 8 (15 bits), number of the frame from 1 (2 bytes), how many numbers it holds (2 bytes, not read by the game), then the packed data. The file is cut into blocks of 4e000 bytes; `ffffffff` in place of a frame = go on in the next block. 79 pieces loop, 68 of them from exactly 10.00 seconds.

The sound processor reads the bits; the arithmetic after that is done on **VU1**, once for each channel (`Music_QueueBlock`, `Music_FetchSamples`), so an engine that skips VU1 is silent.

**The manager has three places for music** and plays one:

| place | used for |
|---|---|
| 0 | the room |
| 1 | fights (`Fight_Enter` orders it; 28-31 and 39 in saved states) |
| 2 | scenes |

Ordering music for the place that plays changes it: the old piece ends, the new one is read, then it starts (states 0-7 at +68, `Sound_Update`). `Music_BackTo` with another place **goes back to that place's piece**. `Music_Keep` remembers where the old piece was, and it can go on from there.

Only one piece can be kept: keeping another one empties the place of the first. It is given up too when another number is ordered for its place while that does not play.

An order for a place that does not play is **only noted** and makes no sound; it is heard when `Music_BackTo` (command 71) calls that place. The same number for the place that plays does not start the piece anew: only its volume changes, over the fade-out time of the order.  It does not call off a change that is ordered already: 72 (silence) and then 70 with the piece that still plays end in silence, and after an order for B the old number A again still leads to B.

**A change of music, one step a picture** (+68, `Sound_Update`):

1. A piece plays: fade its volume to 0 over the fade-out of the new order. Nothing plays: go to step 4 at once. The original begins this fade at half the volume by a slip: 12500 goes to 6250 in the first picture (see [original-bugs.md](original-bugs.md), `Sound_Update` 2dd580). The first value is sent one picture after the order is taken up.
2. When the fade is over, stop the piece with 0 pictures.
3. Wait until it no longer plays.
4. Number 0: no place plays any more (+50 = -1), done. Else, only with bit 0 of the order, order the whole file from the disc first (step 5), otherwise go to step 6.
5. Wait until that file is there.
6. Start the piece with its fade-in and send its volume **right after the start**. A kept piece goes on where it was, always with a fade-in of 60 pictures. Refused: try again in the next picture.
7. Wait until it has sounded for more than 0 blanks; only then is a further change begun.

An order for another piece in the place that plays, given up to step 4, takes the place of the one before: number, volume, fade-in and bits are the new ones. In steps 5 and 6, while a piece from memory (bit 0) is being read or started, only the numbers change: the file already read is played under the new number, a slip of the original ([original-bugs.md](original-bugs.md)). The steps do not begin again, and a fade-out that runs keeps its length.

The volume fade is a straight line in 1/60 s: value = whole part of from + time x (to - from) / length. It begins with time 0, and the end value is sent too. Length 0 is not handled: the console divides 0 by 0, gets the largest number and ends at volume 0; a port must test for it and send 0. A piece without a loop that has ended leaves its place: +50 becomes -1, and command 71 for the same place starts it again.

Volume is 0 to 7fff; scripts nearly always say 25000. What is sent is volume x 4000 / 7fff (hex), fraction cut: 12500 for 25000. In a pause with the pause sign the main volume of everything goes from 3fff to 17ff (hex) at once and back at its end; music and sounds run on. With bit 7 of command 70 the music follows the clock: it gets quieter from 6:30 to 7:00 and from 18:00 to 18:30, so that the piece for the day or the night can take over. The share is 1 - m / 30 with m = whole minutes since 6:30 or 18:00 (1 to 29), times the volume of the place. At 7:00 and 18:30 **nothing is sent any more**: the piece stays at 1/30 of its volume until another one is ordered. Do not let it jump back to full. A piece started at any other time begins with its whole volume. The share is used only while no change of music is going on, and it wins over a running volume fade.

## Sounds

A sound is asked for by **set and number** (`Sound_Play`). The program keeps up to 60 at once, the sound processor plays 48 of them. With all 60 places taken a new sound is refused; none is thrown out for it. A place becomes free when the sound processor says that its sound is over (asked again and again, up to 15 sounds in one question).

**How loud the program itself plays** (volume of `Sound_Play`; 127 = full; pitch 0, side 64 = middle, no fade-in; decimal, hex in brackets):

* 32 (20): footsteps, landing, splash.
* 48 (30): Jack's kick: the swing (sound 33 hex, set 0) and the kick that meets something (sound 32 hex, or 16 hex when flags 378 and 379 are not both 0).
* 64 (40): somebody leaps to his place in a link (sound 3a hex), again every 8/60 s until he is there.
* 112 (70): windows, menus, messages, spoken lines, a blow that lands, is guarded or breaks the guard, a fight begins (63), a link begins (85, with Jack's call) or breaks (7f), target changed (c), a defeated one fades (65; all hex).
* 127 (7f): an ailment begins or ends.
* 220 (dc): a blow that misses (sound 11 hex).

Scripts give their own volume (command 75).

| set | what | file |
|---|---|---|
| 0 | always there, 286 sounds | 3 / 3 |
| 1-6 | voices of those in the fight: `Fight_LoadEnemies` puts the party into places 1 to 4 and enemies with the bit for voices into 5 and 6. No script on the disc loads these places. A set from file 188 (command 74 with 9) lies in place 1. Set 1 is number 10001 most of the time | 178 / 177 |
| 7 | the same, from another file | 179 / 178 |
| 8 | **the room's own**: piece 9 of its file (piece 7 is the vibration). About a sixth of the sounds of story scripts (2,069 of 13,287); 4,479 come from set -3, about 3,900 from set 0 | room |
| 9 | the same as 1 | |
| 15 | the set of the person who acts: the one of 1-7 whose number is 10000 + person; none loaded = no sound. So "set 1, number 10001" is Jack's | |

Each set has its own limit (table from +78, one word for each set): a number at or above it is not played. While a new set is loaded into a place, the sounds of the old one end at once and the limit is 0, so nothing of that set is played until it has arrived. An order for a place that is still loading is refused; the same number again does nothing. Three more kinds come straight from the disc, one file for each sound:

| set in a script | number | file |
|---|---|---|
| -3 (29) | number x 10000 + person: a voice of whoever acts | 176 / 175 |
| -2 (30) | the same, second file | 177 / 176 |
| -1 (31) | number + scene x 1000 (command 74 with 31 names the scene) | 180 / 179, 200 MB |

`Sound_FindFile` holds these numbers; its sixth kind is 188 / 187.

The number + person of sets -3 and -2 is decimal: number 3 of person 12 is 30012. A spoken line of a message (15.8 with 1f) is number + scene x 1000 of set -1: flat, in the middle, volume 112 (decimal). A new page or the end of the message fades it out in 6 pictures. With the setting "Text Only" neither the line nor any other sound of command 15.8 is played; the sounds of a choice (cursor, chosen, back) are still heard. When command 75 names an actor (bits 6-7 = 1) it makes this number itself and plays these two **flat, in the middle**; only -1 can hang on somebody. Without an actor (0) the number stands complete in the command and the side is the one given there; at a part of the room (2) they do hang on that part.

**At most four sounds from the disc play at once** (four slots of 64 KB; a longer one takes several, 256 KB and more is refused). If one with the same group word (+26 hex of the file, not 0) lies in a slot, the new one takes its place, or is dropped when its importance number (+28 hex) is larger. Otherwise it goes into the first free slot; with none free the one loaded longest ago is cut off.

**A set** begins with `SEQW`: length of the head, bytes used, number. At 20 is a table: sound number -> place, counted from 20. A sound is a tiny score: events of a few bytes, `b0` = control value, `c0` = choose an instrument, others = notes. At the end of the head follows `WAV `: the instruments, then samples; then `LIP `, when a voice opens the mouth (+18 = 1) in the PS2's usual form (16 bytes = 28 samples).

An instrument has its length, its number, where its samples are listed, then lowest and highest key, volume, and two bytes for the pitch.

## Where a sound comes from

`Sound_Direction` turns the place into angle and strength, seen from the **listener**. That is normally the camera, moved 500 forward. Command 79 can put it on a person, a part of a room, or a place. Louder than full is not possible: strength = (1000 / distance) squared, up to 1. The 1000 is the reach at full strength and the 500 the way forward; command 79 with bit 5 changes both. The distance counts height too and is measured from the moved ear, at least 1. The four loudspeakers stand at 45, 135, 220 and 320 degrees.

**From angle to left and right.** Only the direction on the level counts, in the listener's own axes: a = atan2(z, x), 0 to 360 degrees, 0 = right, 90 = ahead, 180 = left, 270 = behind. Find the two loudspeakers a lies between and stretch that part to the angle s:

| a, degrees | s at its beginning | s at its end (radians) |
|---|---|---|
| 45 to 135, ahead | 1.571 | 0 |
| 135 to 220, left | 3.142 | 2.635 |
| 220 to 320, behind | 2.635 | 2.077 |
| 320 to 45, right | 2.077 | 1.571 |

left = cos s, right = sin s; if cos s is below 0 and sin s below 0.707, both change their sign. Then both x 16383 x strength, fraction cut. So a sound at 45 degrees is heard only on the right, one at 135 only on the left; between them both values are plus, everywhere else one of the two is minus. Mono and stereo drop the sign.

**Sounds that move.** Once a picture the place, left and right and the echo share of **every** sound that hangs on an object are worked out anew and sent (command 16, eight at a time, as often as needed). Left out are muted sounds and those whose object is gone: they keep the last values. A new sound does not end an older one of the same owner; both play. If the object is hidden, shows another detail or has an opacity below 0.5 (bits 1, 8, 40 hex of its +6c), left and right are 0: the sound runs on unheard. This is asked at the start of a sound too.

**Change of room.** With the fade to black the sounds of actors (kind 3) and the noises of the room and of steps (kind 4) fade out in 45 pictures; only if the change makes this fade itself. If a fade stands or runs already, this is left out and they go on until the end below. When the picture is black every new sound is refused until the new room stands and its files are there. Before the rooms change places, all sounds of kinds 0, 1, 3 and 4 end at once; speech (kind 2) goes on.

The echo share is that of the near value up to the near distance, that of the far value beyond the far one, a straight line over the distance in between, kept from 1 to 126, fraction cut.

## Echo

Command 78 at the start of a room chooses one of these. A row that is set already does nothing. For another one **all sounds end at once**, the change waits until none of the 60 places is taken, and until the sound processor reports that it is running every new sound is refused. Music goes on. The first column is the value given with the command, the second the type of the PS2's own echo unit.  No script asks for rows 1 and 7.

| value | type | strength | echo share near, far | from, to (distance, 100 = 1 m; not squared) |
|---|---|---|---|---|
| 0 | 5 hall | 8191 | 1, 126 | 5000, -31072 |
| 1 | 1 room | 8191 | 1, 126 | 1000, 20000 |
| 2 | 2 studio A | 8191 | 1, 126 | 1000, 20000 |
| 3 | 3 studio B | 12287 | 1, 126 | 1000, 15000 |
| 4 | 4 studio C | 16383 | 1, 126 | 500, 10000 |
| 5 | 5 hall | 12287 | 40, 126 | 1, 20000 |
| 6 | 5 hall | 20479 | 60, 126 | 1, 10000 |
| 7 | 6 space | 16383 | 50, 126 | 1, 10000 |

(Table at 146960, all numbers decimal. The far value of row 0 was surely meant to be 34464, but the game reads it with sign: from 5000 on the share is 126 at once.)

## Script commands

| | |
|---|---|
| 70 | music: number and volume in one word, then the fade-out of the old piece and the fade-in of the new one |
| 71 | back to the music of a place (0-2). Nothing happens for the place that plays, nor for 0 and 1 while +e8 is set: that is so once 2 was called back, or new music was ordered for 2 while 2 played. `72` for place 2 clears it, so scripts end a scene's music with 72 first |
| 72 | silence for a place; bit 7: remember the old piece  (no script uses the bit; `Fight_Enter` keeps the room's piece itself) |
| 73 | volume over a time, 0 pictures = at once. While a fade is running a new order is only noted for the place, and the fade goes on to its old end |
| 74 | **loads a sound set** (1-7; the scripts only use 7), 9 = one from file 188 in place of all seven; 31 = scene number for speech |
| 75 | sound: set and pitch, number, volume, side |
| 76, 7a | stop; mute (they go on unheard), with bit 0 they are heard again; the volume goes to 0 or back within 12 pictures (decimal), and only sounds that have begun and are not of kind 5 are muted |
| 78 | echo |
| 79 | where the listener is |

## How sure this is

* **Music format:** all 134 files read from the first to the last frame: the number of frames is the one in the head in every file, and the checksum is right in all frames tried (at least 8 in each). The meaning of the head agrees with vgmstream. The checksums of all frames of all files are right.
* **Sound sets:** all 711 room sets read; each of the 4,485 samples begins behind the end of another or behind a silent block.
* **File numbers:** the sizes in the table of the game are those of the unpacked files in all 141 compared.
* **Manager:** looked at in 600 saved states: music number, volume and the seven sets make sense in all of them. Echo 5 in one state has exactly the values of row 5.
* **Pitch bytes:** transposition in semitones and 1/64 of a semitone ([sound-processor.md](sound-processor.md) section 4.4); the usual pair f4 ce gives 24012 Hz.
* **Instruments:** every one that a room set asks for is in the set itself or in set 0. The numbers 1exx that seemed to be missing were a misread event: `c0 a b` means instrument b x 128 + a. Set 0 asks for 19 that it lacks; 17 of them are in some room sets, 892 and 8bc (hex) in none.
