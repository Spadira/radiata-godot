# Known faults and gaps

What the port (`godot/port/`) does wrong, does not do, or does without anybody having compared it. Each line: **what one sees**, then what is known. Whoever mends something takes its line out here.
Things that look like faults and are the original's own stand at the end. What was found by reading the original's functions, and is not repeated here, stands in differences.md (work notes, not in this repository). "Not compared" means: built as the code of the original reads, never laid beside a recording.

## Setting up

* **Without radiata-decomp the data of fights, menus and sound cannot be made,** and it is not published. Most of these steps of `SETUP.cmd` read its `disc.py` (opens the packed files of the disc) or `texts.py` (letters and texts), those for sound its `music.py`. `SETUP.cmd` passes over them and says so: rooms, figures and people are there then; fights, menus, maps and sound are not. The port says so in one sentence over its title, and every fight counts as won.

## Tests

* **Nobody has played it from beginning to end yet.** Test robots have, on both sides of the story. They notice when the story does not go on, not when something looks or sounds wrong.
* **A crash that is not explained.** On 30 December 2026 the program ended without a word when a fight had just begun, in a test in a window (`sound_wait_check`, the twelfth fight in room 16c). It was no fault of the main thread, for Godot would have written something. An hour of further runs did not bring it back.

## Story and scripts

* **The second clock of the calendar is missing.** No script of the disc uses it.
* **A few orders of scripts are passed over:** those in `QUIET` in `people.gd` (nothing of them can be seen or heard here), and orders to a fighter 3 (slow standing) and 7 (a link begins) in `fight_scene.gd`. What the port knows and what not, number by number: [coverage.md](coverage.md).
* **A script that asks how long a message has been up always hears no** (condition 5, bit 0, in `scripts.gd`).
* **"Look as the stick says" does nothing** (`people.gd`, `_look`, what 6).
* **40 pages of speech stand at the usual height instead of one of their own** (captions of 802 and 416.20, one shout in 602.11, one line in 406.1 and in 700.3).
* **500:3: somebody holds a rice ball the original does not show.** No script was found that hides it.
* **650.6 and 658.4: a flat floor without a picture.** 753.4, third line: the camera stands 2 cm above the ground. Not compared.
* **The second kind of after-image (command 68, bit 1) is missing.** It would take a mark for each mesh that the port does not have (parts drawn without the top bit of the alpha, Model_SetAlphaMark) and a small copy of the picture kept from round to round (128 x 256, ScreenFeedback_BuildPacket).
  Hardly to be seen. The order comes 35 times, always with the same values: 7 at the start of scenes beside fights, 28 at the end of great blows, where it only puts the same back. So it is on in every fight, but it takes only pixels with an alpha below 128. Rooms and figures are always drawn with 128 or more; the mark that lifts this has one of 2,543 sources of particles (P_HitL, file 2184), and a paralysed fighter from the end of the movement he falls ill with (Paralyze_Update). How much of his body has such an alpha was not looked at. With these values: a picture of 128 x 256 kept from round to round, a fifth of its light stays, its edges move by 1.5 points, and it is laid over the screen once at full opacity.
* **The title card of 501:5 has never been looked at.** Of the scenes only the first answers were played through all of them.

## Walking and rooms

* **Falls, splashes and what feet leave on the ground** follow the code of the original; they were not laid beside its pictures.
* **Tilting on slopes, and people fading before the camera,** are right by numbers, but no picture of the original was found to compare.
* **Somebody who enters a room can be seen in its middle for one to four rounds** (the cart of room d).
* **Three kinds of creatures did not answer a kick** (1012, 1024, 1037) when it was last tried; why was not looked into.
* **20 of 556 things that can be kicked did not move or were not reached** in the rooms tried; not looked into. For 8 doors the check finds no ground to stand on, 17 door scripts do not begin.
* **Doors in rooms 1c3, 4d, 86 (door 8) and fa cannot be reached** from where the test program arrives.
* **Very bright places are a little brighter than in the game** (lit windows): the original limits colour x light before the picture comes in. `LIMIT_FIRST` in `surface.gdshaderinc` is the original's rule and is off.
* **Lamps that light every corner by itself** (rooms 53, d9, 2a, 2b) and the lens flare of room 186 were not seen beside the original; all others were (_lamps.md (work notes, not in this repository), _eyes.md (work notes, not in this repository)).
* What single rooms show otherwise than the original (dc and others) stands in _eyes.md (work notes, not in this repository).
* **Fairies with a body, and the chameleon,** follow from the program and the portraits; no saved moment of the original shows one.
* **Hair and cloth:** no winds that are a tube or a point, no hair of rooms' own (200, f7); in the moment a fight stands still after a blow it hangs otherwise than in the original. More in _hair.md (work notes, not in this repository).
* **Rooms 218 and 21b show a black strip at the left edge in 16:9:** the dark surroundings there are parts of the room (`post05`, `kabe04`), and beyond their edge is nothing. A picture of 4:3 does not reach so far.
* **Room 1b6 is no room to walk in:** it has no doors, and only the endings (660.4, 760.4, 760.5) go there, with cameras of their own. Whoever enters it as a room looks out of a wall.
* **Surfaces with one colour for each triangle** (118 batches of rooms, 23 of figures) are drawn with a colour for each corner.
* **Models of mods made from an older export** keep hair and skirts 7 to 13 cm too high; they have to be made again.

## Sound

* **The echo is Godot's,** not the sound chip's: when and how strong follows the original, how it sounds was not compared.
* **Where a noise comes from was off by up to 0.2 in one room** beside a recording (139); in Jack's room it agrees.

## Fights

* **After the zoom into a fight the original lets its camera fly for about 110 rounds,** in which nobody can move. Left out on purpose.
* **Links:** what is open or was not compared stands at the end of _links.md (work notes, not in this repository). The wave of the Line and Wide Link does not end when the floor rises before it.
* **A fighter who is not of size 1 sends off his figures from the same distance as others**; in the original from further away or nearer.
* **In a fight whoever steps off an edge is put on the lower ground at once;** in the original he falls (`Throw_Update`).
* **On slopes the movement of a fall ends too early or too late** (`throw.gd`, `hurry`).
* **Never seen in a recording:** a dodge or a throw into a wall, a guarded hit, a hit on one who stands firm, a foe of the heaviest class (weight 0).
* **One light of a healing (file 1259) follows a friend where the original's stands still**, as long as `data/battle/missiles.json` comes from an older export.
* **Built from the code and compared with a recording only in single places, or not at all:** ailments, effects of commands and things, big spells, all 26 miracles, most of the links, rewards of a whole fight.
* **Particles are sorted by the zero point of their store,** not by the ball round all living ones. An opacity above 1 counts for figures and what they send off, but not yet in rooms.
* **An area of strong pink was once seen in a film of a fight.** Never again in four films. Probably the spark of a second guarded hit in a row, which was a flat pink sheet until 2028 of differences.md; the film itself was not looked at again.

## Menus

* **The title is ours in part:** five lines where the original has pictures for two.
* **Bonuses that count only by day or by night change when a page or a fight begins**, not at six o'clock.
* **Saved games of the original lose** the second calendar, the time of waking up and the settings.
* **Pages were looked at in 16:9 and 4:3 only.**

## Input and speed

* **Nobody has played with a real controller while a check looked on.** Everything was tried with made-up events. The mouse too.
* **On a controller there is no "camera behind you"**, since R3 is turbo; it is on the key F. "Towards the enemy" (L3 in the original) is only there with `help` in `extras.gd` off.
* **The picture stands still for 40 to 210 ms when a fight begins**, longest the first time. That is loading.
* **Turbo above 3 times, most of the 36 mages' spells, and "CP UP" in a story played normally were not tried.**

## Checks

* `stride_check.gd` with g3 agrees in 98 of 119 rounds: 18 differ by 0.02 to 0.03 in time only, three in place at the end of a wall. In b1 most of the difference is 0.8 to 1.9 degrees of turning. e2 was not looked into.

## Leftovers in the code

Nothing is wrong to be seen; whoever tidies up may look here: `throw.gd` `_was_down` (set, never asked), `particles.gd` `LEVEL`, `_keys`, `_none`, `_bare`, `plate.gd` the argument of `_digits`, `weapons.gd` (`held.json` names two figures for each thing, only the first is used), `brain.gd` `W_BEHIND` and `W_CLOSE` (never true, in the original neither).

## Not faults: so in the original

More of them, as a list to choose from: [original-bugs.md](original-bugs.md).

* People in daily life walk over closed ground: their scripts switch the walls off for them.
* Fighters sink a little into walls at their ends and leap out again by up to their radius; they stand in each other for a moment after a push. A thrown body in a corner between a wall and somebody flips between two places.
* Scene 656.2 sets the calendar back to day 0.
* 753.2 is meant to be lost. Aphelion heals himself. A fight lost against Parsec ends the game.
* **Leban (151) can be lost for good.** After Wyze has told of him he waits in room 139, and the end part of his script (2.100, label 7) sends him home. It runs whenever he is taken out of the room (`Fight_Enter`, step 4 and 5; `Script_Stop`), so also when a fight with ordinary creatures begins on the way. Wyze orders him there only once (154, 13.0, word 412). Wal (153) waits on.
* 142 things and one ability have Japanese names on the American disc; they are leftovers nobody can get.
* Two lines called "Total" in shops.
* Nobody of the party follows Jack outside of fights.
* Taking single things away counts each piece in use that is passed over as a try. After a change of weapon an attack that is thrown out still counts for those behind it. Money is asked by the full price, how many one can buy by the lowered one.
