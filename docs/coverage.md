# What of the original's numbers the port acts on

The original reads its data by numbers: kinds of tracks in a movement, commands of a script, conditions. An exporter that knows only some of them drops the rest, and nobody is told.
This page goes through all numbers, kind by kind. "Uses" is how often a number stands on the disc. What is missing and used has a number in differences.md (work notes, not in this repository).

What the states mean:

- **done**, **has a case**: the port knows the number. That each detail is right is not said here.
- **passes over**: known, but the detail behind it is not acted on.
- **skipped**: used on the disc, and nothing happens.
- **elsewhere**: only occurs in scripts that the port does not run word by word but reads as patterns while exporting.

The exporters say at their end what they passed over, one line for each kind of thing ("passed over, tracks of movements: 279 x 81, .."; tools/told.py). A number that turns up there and not here is news.

The options of single orders beside movements of fights are counted by tools/orders_count.py (_fights.md). Not gone through: the parts of rooms (floor, doors, shapes) and the records of things and shops. Read, but not against every case: windows, cameras, films of the volty attacks.

## Tracks of movements

Original: `Motion_SetValues` (002203f0) sets what a track says, `Motion_ReadHeader` (0022aaf0) decides which are taken. A track that keeps the value the thing has anyway is not counted as a use where the text says "change".
Every movement of the disc was read by a program, equal ones once.

| kinds | what | uses | exporter | port | state |
| --- | --- | --- | --- | --- | --- |
| 0-2, 3-6, 309, 336, 7-9 | place, turn, size | nearly every movement | export_walk:18 | moves:522 | done |
| 10-15 | the same for one axis alone | rooms and figures | export_axes:16 | axes:1 | done |
| 16, 18 | roll of a camera or lamp | 3, all of cameras and lamps nobody looks through (rooms 1019, file 609) | - | - | never seen |
| 22-24 | how solid a part is | 31 figures in fights; in rooms 5 creatures | export_fight_show:98 | parts:46 | done; for the first set of a creature in data/battle/parts_own.json (302) |
| 25, 26 | what a part hangs on | 11 movements | export_hangs | hangs, moves:`_hand_on` | done (196 to 198) |
| 28, 29 | a number for scripts | 6,107 | export_move_numbers:11 | moves:93 | done |
| 30, 32, 35, 36 | picture that moves, or runs as a film | about 730 | export_moving_pictures:22 | face:509 | done |
| 37-44 | colour of a part, opacity within it | about 3,000 | export_fight_show:98 | parts:8 | done; one axis of the colour alone (41) in one scene figure: part_slides (308) |
| 45, 47 | angle of view | cameras of scenes and films, 297 | export_volty_films and the scenes | shot, film | done |
| 48-55 | strength and colour of a lamp | rooms 145; figures: 61 lamps, none changes in play but the test lamp of file 2224 | export_walk:56 | motion:236 | done in rooms; the lamps of figures: never seen |
| 62-64 | face that goes over into another; in rooms a thing that changes its shape | 367; in rooms 39 with 140 things | export_walk (KINDS), export_room_shapes | moves:22, room_shapes | done; a face that lives by itself keeps its own (203) |
| 65-67 | moved texture | 223 | export_walk:86 | motion:237 | done; in one scene figure by part_slides (308) |
| 68-75 | tint of the marked faces | about 3,200, only those with form 2 do something | export_own:16 | own:9 | done |
| 76-78 | palette that goes over into another | 5 change: room 18f, a Shrine Knight, a camp fire | export_blends:16, export_room_values | own:`over`, room_values | done; the camp fire is ordered by nobody (307) |
| 79, 82 | colour of the room, colour of the fog | 569 | export_walk:63 | air:1 | done |
| 86, 88 | distances of the fog | 405 | export_walk:56 | air:1 | done |
| 91, 92 | how many particles a second | 1,010 | export_walk:56 | particles:70 | done |
| 96-188 | other values of a source of particles | about 2,100 | export_marks_more:14 | mark_sparks:20 | done; in rooms, where 27 of 744 change, by room_values, but for the fire of room bb, which stays as it is by choice (305) |
| 218-244 | what bends the picture | 63, in 9 files | - | - | read; `tools/export_warps.py`, `warp.gd` (114) |
| 249-254 | drift of a picture | about 2,600 | export_walk:56 | motion:234 | done |
| 255-260 | stream of a picture (second shift) | 587 | export_walk:56 | motion:235 | done; 3 figures of fights and scenes by part_slides (308) |
| 265, 267 | first picture of a particle | 2, neither changes | export_marks_more:20 | mark_sparks:20 | done |
| 279, 280 | how strictly hair and cloth follow the movement | 1,779 movements of 131 persons with a value other than 0 | export_move_hair | moves:`_lead_hair` | in full (301) |
| 302, 304 | wind in a room that swells and dies down | 5, in rooms 56, 11c, 11e | export_room_values | room_values, hair | done (306) |
| 324-331 | size of a striking shape. Odd kinds: half sides x, y, z and radius, curves with slopes (keys of 16 bytes). Even kinds: straight lines (keys of 8 bytes) | 97, in 44 missiles, blasts and spells: 95 curves; two lines, both 330 of figure 4136, which stay at one value | export_shape_sizes:20 | missile_shapes, shape_tree | done (300) |

Never used on the disc: 6-7, 10, 14, 17, 19-21, 25, 27, 31, 34, 38, 40, 46, 52, 54-61, 63, 66, 69, 71, 77, 80-81, 83-85, 87, 89-90, 93-95, 97, 99-111, 113, 119-135, 137-153, 155, 157, 159-163, 165-167, 169, 171, 173, 175, 177, 179, 181-183, 185, 187, 189-217, 219, 221-227, 229-233, 235, 237-243, 245-248, 256, 259, 261-264, 266, 268-278, 281-301, 303, 305-308, 310-324, 326, 328, 332-336. There, but only with the value the thing has anyway: 33, 255, 258.

## Meshes: codes for extra work, materials, marks

Original: the vector programs 0, 1, 2, b, c, d (vu1-meshes.md of radiata-decomp) and `Mesh_Draw` (0020cc20). Counted in 35,886 different meshes.

| number | what | meshes | exporter | port | state |
| --- | --- | --- | --- | --- | --- |
| code 2, 4, 6, 8 | bones, form of normals and places | 629, 558, 25, 848 | roomfile:batches | person | done |
| code c, e | fur and shells round the mesh | 68, 4 | layers.py | coats | done (314) |
| code 10, 12 | second layer | 14, 3 | layers.py | coats | done (315) |
| code 14, 16, 1a, 1c | picture taken as a mirror ball | 22, 3, 22, 2 | layers.py | coats, surface.gdshaderinc | done (315) |
| code 28 | picture of what is behind, shifted | 2 | layers.py | room:glassy, warp.gd | done (323, 1040) |
| code 2c | opacity by the angle one sees it from | 21 | layers.py | coats, surface.gdshaderinc | done (323) |
| code 30, 32 | picture that moves | 2,612, 1 | roomfile:48 | surface.gdshaderinc | done |
| kind of light 0 in a lit mesh | own colour alone | 73 | layers.py | coats | done (322) |
| kind of light 1 | room and lamps | 29,389 | - | shade, room | done |
| kind of light 2 | light to a power (n = 10) | 8, in 3 rooms | - | - | treated as kind 1, so a little too bright at a slant; open |
| sides 0, 1, 2 | drawn from which side | all | roomfile:batches | room, person | done |
| +3e | lit | all | roomfile:marks | room | done |
| mark 1, 8000, 800 | seen from its front, fades from the edge | 284, 137, 257 | export_facing | facing | done |
| mark 4 | no fog | 1,732 | roomfile:marks | room | done |
| mark 8 | opacity only as a switch at one half | 833 | export_switched, export_parts_story, export_mark_seen | motion, parts, mark | done |
| mark 10, 20, 40 | turns to the camera | 260, 290, 42 | export_facing | facing | done |
| mark 200 | picture not repeated | 377 | layers.py | coats, surface.gdshaderinc | done (321) |
| mark 400 | drawn only on marked dots | 1, a shadow in room 200 | - | - | skipped |
| mark 1000 | glows, drawn in layer 7 | 799 | export_order:17 | layers | done |
| node 66 | mirror | rooms and figures | roomfile:movers | surface.gdshaderinc | done |
| node 68, +18 and +1c | how far a picture has slid at first | 44 in 10 rooms, 167 in 66 figures | export_surface_more | surface_more | done (2040) |
| way 2 of a sliding picture | shift by the way to the camera | 13 figures (jewels and other things), 1 thing in room 137 | export_surface_more | surface_more, surface.gdshaderinc | done (2039) |
| PRIM without bit 3 | a triangle has the colour of its last corner | 147 things in 122 rooms, 6 figures; shadows left out, they have one colour | export_surface_more | surface_more | done (2041) |

Never used on the disc: codes a, 18, 1e, 20 to 26, 2a, 2e, 34, 36; kind of light 3; relief.

## What models say and is not carried over

`tools/census.py [--out FILE]` counts every field of the models (docs/formats/models.md of radiata-decomp) in all rooms and figures and prints which values occur. Held against exporters and scripts:

| what | how often | what one sees | state |
| --- | --- | --- | --- |
| blending 44, 48, 42, 46, 49; pictures with colour of the corners; sides; order; marks for fog and glow | all | - | carried over |
| tracks of rooms, by kind and by what they hang on | all | - | carried over, none is left out in silence |
| turning to the camera, films, tints, palettes, faces | all | - | carried over. 18 faces of figures begin with a strength of their own; nearly every movement names it, so nothing shows |
| triangles of one colour | 147 in 122 rooms, 6 figures | edges of candlesticks, shelves and door frames were soft | done (2041) |
| shift by the camera | 13 figures, room 137 | the glint on jewels stood still | done (2039) |
| shift at first | 44 in 10 rooms, 167 in 66 figures | waves, rings and wind began elsewhere in their picture | done (2040) |
| bright glow of a room: piece 9 of the tree (Scene_Build), strength, weight, what is taken off, copies | other than usual in 21 rooms: 1d6 to 1e8 strength 1.5, weight 0, 37 (hex) taken off, 3 copies; 4e 1.5, 0.2, dc, 4 copies; 5f switched off | nothing of these rooms is marked for it, but fights take place in them: sparks and spells glow there | done (2051) |
| light to a power | 8 in 3 rooms (50, 56, 59), all of them painted shadows kage01 to kage03 | their picture is at most 51 of 255 bright, so hardly anything of the light on them is seen | left out |
| mark 400, drawn only on marked dots | 7 particles in 6 figures, 1 shadow in room 200 | Scene_Build (kind a) never reads it for particles, so nothing there; the shadow04 of room 200 is drawn everywhere | particles: nothing to do; shadow left out |
| mark 200 on particles | 15 rooms, P_omni | Scene_Build reads it for meshes only | nothing to do |
| shine of a material, relief, TCC and TFX | always 0, never, always the same | - | nothing to do |

Tracks of figures, all movements of all 1,213 files, by kind and by what they hang on:

| what | how often | state |
| --- | --- | --- |
| place, turn, size, face, what it hangs on, numbers, hair, lamps, shapes that strike | all | carried over; the lamp in movements 1 and 5 of 1289_4_1 since 2057 |
| particles (kinds 91 to 188, 265 to 278, shift of their pictures) | 1,936 that change something | carried over: figure_sparks, story_sparks, marks_more, marks_films, moves_axes |
| colour, opacity, tint, shift of the object's pictures (65 to 75, 249 to 260) | all | carried over; of those left out SandWind of 2226 shifts by whole pictures and pinta_body of 1318 by nothing to be seen. These name what is not there, so the original finds nothing either: r_nami of 2175 has no film, no piece of 1413 is marked for the tint of its movement 28 |
| share of a palette (76 to 78) | 136 | 130 of elves, Zane and what Jack wears in two scenes hold one value, 1 percent: left out, too little to see. Two of the others are the glow of 1556, carried over in blend_moves; four are the camp fire 1570, up to 100 percent, whose movements nobody orders (307): left out |
| shift of a picture in whole texels (30 to 32) | 18 figures in the movement they make all the time | stood still; done (2052). Those of 1473 (one value, -69) and 1476 name pictures their meshes do not have: nothing happens |
| own movement of clothes whose numbers have gaps (1, 3, 5) | lamps of 1469_18 and 1469_19 | went to nobody; done (2053) |

Scripts beside a movement: those of parts 1 and 6 hold nothing but how feet touch the ground (a0); all 19 commands in those of parts 2 and 5 are known to people.gd, scripts.gd or film.gd.

Fields of particles: all are asked for but `ends_itself`, `emits_s` and `gone_s`. The last two count only where `ends_itself` is 1, and it is 0 everywhere on the disc (particles.md and models.md of radiata-decomp).

## Particles

Original: the pieces of a source are read by `Particles_Create` (00234340). 2,543 sources, 1,742 of them different.

| field | what | sources | exporter | port | state |
| --- | --- | --- | --- | --- | --- |
| +58 | share of the lamps in the light | 1,560 | export_particles, export_particle_lamps | particles:_lamps_on | done (316); hardly any of them reaches a lamp |
| +81, +0c, +82, +90, +94 | another source is called again and again by every living particle | 16, two of them name nobody | export_particles | particles | built with the scenes (data/particles_timed.json) |
| +240, +244 | program of its own | 1, figure 4287 | - | particles | nothing to do: the one there is ends after a second, as without it (324) |
| end 5 | life by the way of the room | several | export_particles | particles | does not end in the original either |
| all others | | | export_particles | particles | asked for |

## Noises

Original: the sound processor's programs (sound-processor.md of radiata-decomp). 1,687 different scores in 1,262 sets.

| number | what | scores | tools/noises.py | state |
| --- | --- | --- | --- | --- |
| c0, b0 7, b, c, 18 to 1b, 1c, 41, 5, 7c, 7d, 7f | instrument, volumes, fine pitch, envelope, glide, loops, end | all | voices, unroll | done; c0 clears 18 to 1f (141 and 233) |
| e0 | bend | 15 | voices | done (317) |
| b0 8 | new notes are ignored | 16 | voices | done (318) |
| b0 a | pan | 3 (98, 99, 100) | - | skipped: only for noises without a place |
| b0 5b | share of the echo | 95, of them 0 in most | - | skipped: only for noises without a place |
| b0 d, 17, 7b | pitch, strength and length by chance | 6, 2, 4 | - | skipped: the same noise each time |
| b0 2, 3, 4 | vibrato | 4 | - | nothing to do: its depth is never set |
| beats of 80 instead of 75 | speed | 1 (94) | - | skipped, 7 percent slower than in the original |

Never used: regions for the end of a note, curves of the tone, tempo, all other controls.

## Codes in texts

Original: the functions MessageCmd_.., one for each. All 14,714 lines of people, rooms and scenes, counted by export_people.py (32,738 pages; a line that several scripts share counts each time).

| code | what | uses | exporter | state |
| --- | --- | --- | --- | --- |
| 0 to 5, 7, 10 | end, colour, size, place, pace, new line | all | export_people:pages, export_text_marks | done |
| 6 | number the scripts wait for | 12 or more | export_people | done |
| 14.0, 14.1 | who speaks, his live picture | 32,738, 308 | export_people, export_busts | done |
| 14.2, 14.3 | nothing: MessageCmd_SignA and _SignB only look the picture up | 19, 19 | - | nothing to do |
| 14.4 | expression | 10,345 | export_people | done |
| 14.c | picture of the eyes | 2, both in line 1 of room 9a, which no script says | export_people | done (1236) |
| 14.d | how long the live picture stays | 3 in scenes (407, 516), 5 in rooms, all of these "until it is taken away" | export_busts | done (busts.gd `_stay`, 1233) |
| 14.e | plate with the name | 32,738 | export_plates | done |
| 15.0, 15.5, 15.8 | wait, new page, noise and voice | all | export_people | done |
| 15.2, 15.4 | choice | 14, 212 | export_people, export_text_marks (answers of several lines) | done; 15.4 as clouds (`clouds.gd`); 15.2 (hand at given places, no sound when chosen) as a list on paper: menus of the makers in 416 to 802 |
| 15.3 | the button does not hurry the text | 17 | - | done: message.gd `_hurry_to`, text_firm.json (325) |
| 15.6 | name of a person, thing or a number | 25 | export_people | done |

Never used: 14.5 to 14.b, 14.f, 15.1, 15.7.

## Effects of attacks, things and abilities

Original: the numbers 1 to 130 (effects.md of radiata-decomp). Every number that is used is asked for somewhere in `effects.gd`, `fighter.gd`, `use.gd`, `bonus.gd`, `rewards.gd`, `links.gd` or `volty.gd`. What is known of 116 stands in differences.md (work notes, not in this repository).

## Values of a figure

Original: the piece RCAD, `Actor_SetUpParts` (fields.md of radiata-decomp, 5c). Compared in 288 persons and creatures: head, face, steps, shadow, row of throwing, camera of the live picture and distance for talking are exported. The same for all: heights count from the ground, shadow of the body, no walking while more than 45 degrees are left to turn. +8c and +90 are read by nobody.

## Attacks

Original: `Fighter_TakeHit` (2039b5f0), `Fighters_KeepTouchedBySwingFilter` (203b7740). All kinds, targets, elements, ways of damage and bits of a hit that occur are asked for. The angle of a blow is measured between the two parts that touch (313, done).
A striking part that is a box counts as a ball in `blows.gd` (persons 20 and 76, creatures 1077 and 1083). Bit 21 of a fighter's second word, "loaded but does not join in", is read by `fight.gd`: one on the disc, the Treeman of the lesson 500.7.

## Scripts of the story

From the lists of all forms in radiata-decomp (`docs/script-forms.csv`, for battle scripts `docs/fight-forms.csv`), compared by `tools/coverage.py`. Run it again when the port has changed; with `--check` it only says which numbers have neither a case nor a note.
The forms of each command were read as well, but only what is passed over is written down.

<!-- made by tools/coverage.py: begin -->

### Commands

Original: Script_Run (002c5990) with the table of the functions Cmd.. at 0037fef0.

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 0 | end | 1 | 18948 | scripts:295 | has a case |
| 1 | become_if | 2 | 274 | scripts:298 | has a case |
| 2 | jump | 2 | 205792 | scripts:313 | has a case |
| 3 | wait | 22 | 57469 | scripts:318 | has a case |
| 4 | start | 15 | 16619 | scripts:320 | has a case |
| 5 | end_if | 1 | 11558 | scripts:334 | has a case |
| 6 | scene | 1 | 730 | people:1751 | has a case |
| a | begin | 4 | 664 | people:1986, fight_scene:237 | has a case |
| b | stop | 5 | 1507 | scripts:338 | has a case |
| d | jump_table | 3 | 491 | scripts:351 | has a case |
| f | pause | 1 | 61880 | scripts:371 | has a case |
| 10 | flags | 5 | 35925 | scripts:373 | has a case |
| 11 | screen_state | 2 | 92 | people:2221, film:490 | has a case |
| 14 | set | 8 | 128448 | scripts:389 | has a case |
| 15 | own | 3 | 4034 | scripts:391 | has a case |
| 16 | fight_setup | 1 | 829 | people:1996 | has a case |
| 17 | fight_member | 1 | 4348 | people:1999 | has a case |
| 18 | party | 6 | 539 | people:2002 | has a case |
| 19 | items | 6 | 2928 | people:2005 | has a case |
| 1a | wear | 6 | 1765 | people:2008 | has a case |
| 1c | come_back | 4 | 531 | people:2027 | has a case |
| 1d | game_speed | 1 | 37 | film:496 | has a case |
| 1e | bundle | 1 | 341 | - | nothing to do: loads a bundle of files; here all are there at once |
| 20 | actor | 3 | 9983 | people:1951, fight_scene:259, film:499 | has a case |
| 21 | actor_away | 3 | 2667 | people:2349 | has a case |
| 22 | model | 10 | 28091 | people:2435 | has a case, passes over: bit 1, rests while he is out of the picture: 3 uses, only saves work (311) |
| 23 | motion | 27 | 38514 | people:2440 | has a case |
| 24 | motion_values | 6 | 5481 | people:2442 | has a case |
| 25 | motion_stop | 2 | 2095 | people:2485 | has a case |
| 26 | attach | 10 | 2861 | people:2461 | has a case |
| 27 | detach | 2 | 5266 | people:2491 | has a case |
| 28 | route | 10 | 6176 | people:2505 | has a case |
| 29 | route_stop | 3 | 11285 | people:2514 | has a case |
| 2a | move | 13 | 8138 | people:2519, film:503 | has a case |
| 2b | motion_place | 2 | 12280 | people:2493 | has a case |
| 2d | look_at | 34 | 38183 | people:2555, film:507 | has a case |
| 2f | body_bits | 2 | 17820 | people:2576 | has a case |
| 30 | place | 22 | 22698 | people:2601, film:510 | has a case bit 17 of the word would be a smooth curve, but the original lets it through nowhere: a straight line there too (310) |
| 31 | figure_values | 1 | 1893 | people:2495 | has a case, passes over: turning speed and "does not walk while more than this is left to turn": 389 uses, all give the leader the values he has anyway |
| 32 | colour | 4 | 10212 | people:2590 | has a case |
| 33 | eyes | 3 | 5829 | people:2557 | has a case |
| 34 | face | 1 | 10451 | people:2567 | has a case |
| 35 | leave_when | 2 | 3608 | people:2186 | has a case |
| 36 | actor_value | 2 | 1033 | people:2072 | has a case |
| 37 | actor_effect | 4 | 29 | film:514 | elsewhere: trails and feet beside movements: film.gd, missiles.gd, lasting.gd (85); the flat patch is never ordered |
| 39 | actor_list | 5 | 2308 | people:2034 | has a case |
| 3a | actor_tie | 1 | 4 | - | elsewhere: ties missiles and figures of films to each other: only in scripts beside movements (film.gd, tools/export_missiles.py) |
| 3b | hair_damping | 1 | 15418 | people:1747 | has a case |
| 40 | room_order | 3 | 645 | people:2048 | has a case |
| 41 | people_enter | 1 | 468 | - | nothing to do: people of the plan come in; here they are there at once |
| 42 | room_start | 3 | 185 | people:2054 | has a case |
| 43 | room_drop | 2 | 10 | people:2068 | has a case |
| 44 | room_switch | 6 | 1178 | people:2236 | has a case |
| 45 | room_motion | 8 | 4125 | people:2244 | has a case |
| 46 | room_part_stop | 2 | 14 | people:2274 | has a case |
| 47 | room_hide | 7 | 1770 | people:1942 | has a case bits 4 and 5, shadows of the lamps off: the three uses name no lamp, nothing happens there either (309) |
| 48 | floor | 4 | 331 | people:2321 | has a case |
| 4a | room_shake | 2 | 5 | people:2216 | has a case |
| 4b | room_speed | 1 | 42 | people:2274 | has a case |
| 4c | room_values | 3 | 1412 | people:2281 | has a case |
| 4d | object_fade | 2 | 100 | people:2267, title_stage:347 | has a case |
| 4e | room_ask | 1 | 4 | title_stage:349 | has a case |
| 4f | fade_walls_for | 2 | 57 | - | elsewhere: walls before the camera in fights: walls.gd takes them from data/battle/walls.json (119) |
| 50 | camera_use | 3 | 4893 | people:2098, fight_scene:247, film:517 | has a case |
| 51 | camera_mode | 9 | 5152 | people:2104, fight_scene:247 | has a case |
| 52 | camera_place | 7 | 6949 | people:2131, fight_scene:245, film:521 | has a case |
| 53 | camera_motion | 1 | 13 | people:2119 | has a case |
| 54 | camera_move | 10 | 842 | people:2150, fight_scene:247 | has a case |
| 55 | camera_look | 1 | 614 | people:2197, fight_scene:247 | has a case |
| 56 | camera_path | 14 | 834 | people:2223, fight_scene:247 | has a case |
| 57 | camera_shake | 3 | 68 | people:2176 | has a case |
| 58 | camera_shake_end | 2 | 15 | people:2181 | has a case |
| 59 | camera_track | 11 | 26955 | people:2287, fight_scene:247 | has a case |
| 5a | camera_focus | 8 | 5599 | people:1758, scene_show:82 | has a case |
| 60 | picture_load | 3 | 58 | people:1758, layers:117 | has a case |
| 61 | picture_order | 1 | 4 | people:1758, layers:120 | has a case |
| 62 | sprite | 3 | 81 | people:1758, layers:122 | has a case |
| 63 | sprite_clear | 10 | 81 | people:1758, layers:123 | has a case |
| 64 | flat_animation | 1 | 8 | people:1758, layers:135 | has a case |
| 65 | flat_animation_stop | 1 | 4 | people:1758, layers:136 | has a case |
| 66 | layer_order | 3 | 16 | people:1758, layers:140 | has a case |
| 67 | fade | 6 | 3773 | people:2302, scene_show:83, fight_scene:249, title_stage:354 | has a case kind 2, picture that grows through a mask: the one use, in room 81, only tells it that the new room is there (312) |
| 68 | screen_look | 2 | 90 | people:1758, scene_show:77, film:524 | has a case |
| 69 | layer_mode | 3 | 56 | people:1758, layers:143 | has a case |
| 6a | sprite_move | 3 | 131 | people:1758, layers:147 | has a case |
| 70 | music | 5 | 1326 | people:2361 | has a case |
| 71 | music_back_to | 3 | 1715 | people:2365 | has a case |
| 72 | music_clear | 3 | 1259 | people:2368 | has a case |
| 73 | music_volume | 2 | 88 | people:2371 | has a case |
| 74 | sound_set | 3 | 720 | people:2374 | has a case |
| 75 | sound | 4 | 13287 | people:2380 | has a case |
| 76 | sound_stop | 7 | 2218 | people:2391 | has a case |
| 78 | echo | 6 | 928 | people:2382 | has a case |
| 79 | listener | 6 | 861 | people:2385 | has a case |
| 7a | sound_mute | 2 | 58 | people:2388, film:526 | has a case |
| 7c | film | 1 | 12 | people:1758, scene_show:75, title_stage:357 | has a case |
| 7d | film_end | 1 | 2 | people:1758, scene_show:76 | has a case |
| 82 | vibration_stop | 1 | 5 | people:1771 | has a case |
| 83 | vibrate | 1 | 1119 | people:1775 | has a case |
| 89 | message | 11 | 15201 | people:1925 | has a case |
| 8a | black_bars | 4 | 3453 | people:2231 | has a case |
| 8b | portrait | 4 | 110 | people:1760 | has a case |
| 8e | text_place | 1 | 196 | - | nothing to do: text of the developers on the screen; no place found where the game shows it |
| 8f | text | 3 | 269 | - | nothing to do: the same |
| a0 | actor_order | 16 | 5972 | people:1977, film:529 | has a case |
| c0 | plan | 1 | 2294 | people:2326 | has a case |
| c1 | room_of | 3 | 3256 | people:2403 | has a case |
| c3 | reaction | 25 | 11319 | - | nothing to do: how he takes being spoken to; people.gd asks it for those of a scene |
| c4 | motion_packs | 2 | 1122 | people:2416 | has a case |
| c5 | wake_up | 3 | 365 | people:2013 | has a case |
| c7 | companion | 4 | 180 | people:2341 | has a case |
| d0 | fighter | 6 | 706 | fight_scene:253 | has a case |
| d1 | part_scale | 2 | 31 | - | elsewhere: size of a part, only in scripts beside movements of fights and films |
| d2 | fighter_list | 5 | 188 | film:531 | has a case |
| d3 | actor_copy | 1 | 56 | film:534 | has a case |
| d4 | gap_to_place | 1 | 28 | film:537 | has a case |
| d5 | effect | 4 | 654 | people:2051 | has a case |
| d6 | brain_order | 1 | 91 | fight_scene:256 | has a case |
| e0 | actor_note | 1 | 1491 | people:2017 | has a case |
| e1 | flag_group_ask | 3 | 337 | people:2021 | has a case |
| e2 | flag_group_set | 1 | 168 | people:2024 | has a case |
| f0 | label | 5 | 34724 | - | has a case a label: nothing to do when it is reached |

Never used on the disc: e, 1f, 2c, 2e, 38, 49, 80, 81, 88, a1, c2, c6, ff.

### Conditions

Original: Script_Condition (002ca180).

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 1 | flags | 2 | 35230 | scripts:526 | has a case |
| 2 | variable | 1 | 55865 | scripts:527 | has a case |
| 3 | buttons | 3 | 1182 | scripts:528 | has a case |
| 4 | clock | 1 | 795 | scripts:535 | has a case |
| 5 | answer | 1 | 305 | scripts:542 | has a case |
| 6 | near | 4 | 3191 | scripts:543 | has a case |
| 7 | actor value | 1 | 14986 | scripts:544 | has a case |
| 8 | group | 3 | 9804 | scripts:545 | has a case |
| 9 | facing | 4 | 2991 | scripts:546 | has a case |
| a | script | 5 | 36575 | scripts:547 | has a case |
| b | ground | 7 | 176 | scripts:556 | has a case |
| c | room | 2 | 203 | scripts:559 | has a case |
| d | day plan | 1 | 409 | scripts:563 | has a case |
| e | has a model | 1 | 14040 | scripts:564 | has a case |
| f | last fight | 1 | 57 | scripts:567 | has a case |
| 10 | things | 3 | 424 | scripts:576 | has a case |
| 11 | wall | 2 | 327 | scripts:575 | has a case |
| 12 | height | 1 | 65 | - | elsewhere: height above the ground: only in scripts of missiles and spells |
| 13 | hits landed | 1 | 87 | - | elsewhere: hits landed: the same |

Never used on the disc: 0.

### Waits

Original: Wait_GoesOn (002f36f0).

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 1 | time | 1 | 11875 | scripts:625 | has a case |
| 2 | loading | 12 | 13911 | scripts:626 | has a case |
| 3 | fade | 2 | 2351 | scripts:628 | has a case |
| 4 | message | 2 | 13692 | scripts:627 | has a case |
| 5 | camera | 2 | 616 | scripts:629 | has a case |
| 6 | actor | 8 | 23698 | scripts:630 | has a case |
| 7 | script | 2 | 909 | scripts:633 | has a case |
| 8 | vibration | 1 | 16 | scripts:635 | has a case |
| a | part of the room | 5 | 3804 | scripts:638 | has a case |
| b | film | 3 | 29 | scripts:631 | has a case |
| c | sprites | 1 | 26 | scripts:632 | has a case |
| d | music | 2 | 29 | scripts:636 | has a case |

Never used on the disc: 9.

### Values of somebody, asked

Original: the functions ActorValue_.., one for each number.

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 0 | hp | 1 | 11 | fight_scene:212, records:11 | has a case |
| 1 | max_hp | 1 | 930 | fight_scene:213, records:11 | has a case |
| 6 | money | 1 | 63 | records:11 | has a case |
| 7 | luk | 1 | 1 | records:11 | has a case |
| 8 | actor+30 | 1 | 6 | - | elsewhere: way walked: only thrown things that turn back (6 uses) |
| 9 | affection | 1 | 1187 | records:11 | has a case |
| a | guarded_hits_taken | 1 | 1 | fight_scene:214 | has a case |
| b | hits_taken | 1 | 17 | fight_scene:215 | has a case |
| c | ailment | 1 | 22 | records:11 | has a case |
| d | friend_now | 1 | 1423 | records:11 | has a case |
| e | ground_piece | 1 | 27 | people:1578 | has a case |
| f | spoken_to | 1 | 1363 | - | kept as written |
| 10 | kicked | 1 | 404 | - | kept as written |
| 11 | doing_now | 1 | 1350 | - | kept as written |
| 12 | own_story | 1 | 529 | - | kept as written |
| 16 | weapon | 1 | 9 | records:11 | has a case |
| 17 | worn_kind2 | 1 | 485 | records:11 | has a case |
| 18 | actor_bits | 1 | 3649 | people:1574 | has a case |
| 19 | room | 1 | 92 | people:1581 | has a case |
| 1a | who | 1 | 7397 | people:1582 | has a case |
| 1d | own_bits | 1 | 4573 | - | kept as written |
| 1e | duel_not_lost | 1 | 251 | - | kept as written |
| 1f | motion | 1 | 7475 | people:1583 | has a case |
| 20 | motion_kind | 1 | 370 | people:1586 | has a case |
| 21 | plan_percent | 1 | 172 | people:1589 | has a case |
| 26 | ground2 | 1 | 12 | people:1590 | has a case |
| 27 | ground3 | 1 | 44 | people:1590 | has a case |
| 28 | ground4 | 1 | 9 | people:1590 | has a case |
| 29 | ground5 | 1 | 27 | people:1590 | has a case |
| 2a | camera_area | 1 | 1 | people:1590 | has a case |
| 2b | items_carried | 1 | 2 | people:1591 | has a case |
| 2c | in_hurry | 1 | 792 | - | nothing to do: always 0 in the original too |
| 2d | own0 | 1 | 53 | - | kept as written |
| 2e | own1 | 1 | 13 | - | kept as written |
| 2f | own2 | 1 | 12 | - | kept as written |
| 30 | own3 | 1 | 10 | - | kept as written |
| 32 | target | 1 | 52 | - | elsewhere: target: only in scripts of attacks |
| 33 | spell_time | 1 | 24 | - | elsewhere: time of the big spell: only in scripts of attacks |
| 34 | motion_next | 1 | 26 | people:1583 | has a case |
| 35 | motion_next_kind | 1 | 24 | - | elsewhere: movement that waits: the same |
| 36 | spell_level | 1 | 50 | - | elsewhere: level of the spell: the same (missile_names.gd) |
| 37 | fighter_owner | 1 | 12 | - | elsewhere: whose missile it is: the same |
| 38 | is_woman | 1 | 10 | people:1592 | has a case |
| 39 | item_in_use | 1 | 4 | - | elsewhere: thing he is using: only in scripts of attacks |
| 3a | throw_row | 1 | 26 | - | elsewhere: row of throwing: only when friends throw each other (film.gd) |
| 3b | thrown_down | 1 | 216 | - | elsewhere: was thrown down: only in scripts of attacks |
| 3c | touched | 1 | 455 | people:1579 | has a case |
| 3d | route_percent | 1 | 407 | people:1593 | has a case |
| 3e | variant | 1 | 7 | fight_scene:216 | has a case |
| 3f | volty_percent | 1 | 20 | fight_scene:217, records:11 | has a case |
| 40 | model_kind | 1 | 47 | people:1594 | has a case |
| 41 | not_on_list | 1 | 661 | people:1595 | nothing to do: not on the list of the scene: always 0 here, and scripts of those stand still, so nobody asks |
| 42 | first_stolen | 1 | 11 | - | elsewhere: what was stolen from him: for the call of who lost it (148) |
| 43 | level | 1 | 322 | records:11 | has a case |
| 44 | experience | 1 | 22 | records:11 | has a case |
| 45 | motion_frame | 1 | 661 | people:1580 | has a case |
| 46 | order | 1 | 3 | fight_scene:218 | has a case |
| 47 | group_link | 1 | 1 | fight_scene:219 | has a case |
| 48 | won_once | 1 | 218 | records:11 | has a case |
| 4a | save_just_loaded | 1 | 398 | - | kept as written |

Never used on the disc: 2, 3, 4, 5, 13, 14, 15, 1b, 1c, 22, 23, 24, 25, 31, 49.

### Values of somebody, set

Original: the same functions.

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 0 | hp | 1 | 928 | fight_scene:227, records:11 | has a case |
| 1 | max_hp | 1 | 234 | records:11 | has a case |
| 3 | eva | 1 | 234 | records:11 | has a case |
| 6 | money | 1 | 36 | records:11 | has a case |
| 7 | luk | 1 | 234 | records:11 | has a case |
| 8 | actor+30 | 1 | 6 | - | kept as written |
| 9 | affection | 1 | 734 | records:11 | has a case |
| a | guarded_hits_taken | 1 | 2 | fight_scene:228 | has a case |
| b | hits_taken | 1 | 13 | fight_scene:229 | has a case |
| c | ailment | 1 | 2 | records:11 | has a case |
| d | friend_now | 1 | 532 | records:11 | has a case |
| f | spoken_to | 1 | 1967 | people:1619 | has a case |
| 10 | kicked | 1 | 511 | people:1619 | has a case |
| 11 | doing_now | 1 | 7845 | people:1623 | has a case |
| 12 | own_story | 1 | 709 | - | kept as written |
| 1d | own_bits | 1 | 3932 | - | kept as written |
| 1e | duel_not_lost | 1 | 2 | - | kept as written |
| 22 | group_flag | 1 | 1 | - | kept as written |
| 23 | counts_reset_nightly | 1 | 421 | - | kept as written |
| 2d | own0 | 1 | 40 | - | kept as written |
| 2e | own1 | 1 | 12 | - | kept as written |
| 2f | own2 | 1 | 8 | - | kept as written |
| 30 | own3 | 1 | 4 | - | kept as written |
| 3f | volty_percent | 1 | 43 | fight_scene:230, records:11 | has a case |
| 44 | experience | 1 | 87 | records:11 | has a case |
| 48 | won_once | 1 | 216 | records:11 | has a case |

Never used on the disc: 2, 4, 5, e, 13, 14, 15, 16, 17, 18, 19, 1a, 1b, 1c, 1f, 20, 21, 24, 25, 26, 27, 28, 29, 2a, 2b, 2c, 31, 32, 33, 34, 35, 36, 37, 38, 39, 3a, 3b, 3c, 3d, 3e, 40, 41, 42, 43, 45, 46, 47, 49, 4a.

### Battle scripts: changes of the state

Original: BattleScript_Run (203d8e60).

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 1 | start_again | 1 | 5522 | brain:562 | has a case |
| 2 | next_step | 1 | 4495 | brain:566 | has a case |
| 3 | step | 1 | 3516 | brain:569 | has a case |
| 4 | state | 1 | 7616 | brain:572 | has a case |
| 5 | state_by | 1 | 52 | brain:575 | has a case |

### Battle scripts: orders

Original: BattleScript_Run (203d8e60).

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 0 | end | 1 | 11874 | brain:560 | has a case |
| 6 | random | 1 | 5064 | brain:579 | has a case |
| a | fight_time | 1 | 453 | brain:581 | has a case |
| 12 | shared_table | 1 | 2 | brain:587 | has a case |
| 13 | which_attack | 1 | 359 | brain:589 | has a case |
| 14 | mode_for_order | 1 | 52 | brain:591 | has a case |
| 15 | choose_command | 1 | 195 | brain:594 | has a case |
| 16 | choose_link | 1 | 75 | brain:602 | has a case |
| 1000 | set | 1 | 24063 | brain:612 | has a case |
| 1001 | add | 1 | 62 | brain:614 | has a case |
| 1002 | sub | 1 | 412 | brain:616 | has a case |
| 1003 | mul | 1 | 1 | brain:618 | has a case |
| 1005 | and | 1 | 8672 | brain:623 | has a case |
| 1006 | or | 1 | 2002 | brain:625 | has a case |
| 1007 | compare | 1 | 44223 | brain:627 | has a case |
| 1009 | jump_if | 1 | 44571 | brain:629 | has a case |
| 100b | angle_between | 1 | 2 | brain:633 | has a case |
| 2000 | stop | 1 | 1932 | brain:637 | has a case |
| 2001 | walk_to | 1 | 1746 | brain:639 | has a case |
| 2002 | walk_to_point | 1 | 2 | brain:646 | has a case |
| 2003 | walk_way | 1 | 2 | brain:651 | has a case |
| 2004 | walk_forward | 1 | 15 | brain:654 | has a case |
| 2005 | attack | 1 | 466 | brain:657 | has a case |
| 2006 | turn_to | 1 | 1325 | brain:659 | has a case |
| 2008 | get_up | 1 | 94 | brain:662 | has a case |
| 2009 | act114 | 1 | 999 | brain:665 | has a case |
| 200a | throw_self_down | 1 | 53 | brain:670 | has a case |
| 200b | set_target | 1 | 4322 | brain:673 | has a case |
| 200c | get_target | 1 | 2398 | brain:675 | has a case |
| 200d | remember | 1 | 619 | brain:678 | has a case |
| 200f | guard | 1 | 3008 | brain:680 | has a case |
| 2014 | facing_of | 1 | 2 | brain:682 | has a case |
| 2015 | doing | 1 | 3666 | brain:688 | has a case |
| 2016 | ask | 1 | 6370 | brain:696 | has a case |
| 2017 | ask_average | 1 | 24 | brain:704 | has a case |
| 2018 | side_of | 1 | 791 | brain:709 | has a case |
| 201a | last_hit_taken | 1 | 346 | brain:724 | has a case |
| 201b | distance | 1 | 2511 | brain:726 | has a case |
| 201d | angle_front | 1 | 61 | brain:732 | has a case |
| 201f | search | 1 | 5947 | brain:739 | has a case |
| 2020 | order_of | 1 | 368 | brain:741 | has a case |
| 2021 | give_command | 1 | 29 | brain:749 | has a case |
| 2022 | order_done | 1 | 468 | brain:764 | has a case |
| 2023 | link | 1 | 39 | brain:758 | has a case |
| 2024 | fly_height | 1 | 26 | brain:755 | has a case |
| 2026 | watch | 1 | 47 | brain:770 | has a case |
| 2027 | watch_result | 1 | 27 | brain:777 | has a case |
| 2028 | mark_time | 1 | 52 | brain:785 | has a case |
| 2029 | chance_to_go_on | 1 | 489 | brain:789 | has a case |
| 202b | heal_percent | 1 | 1 | brain:793 | has a case |
| 202c | near_enough | 1 | 1 | brain:805 | has a case |
| 202d | cure | 1 | 2 | brain:799 | has a case |
| 3000 | way_point | 1 | 3 | brain:807 | has a case |
| 3001 | free_place | 1 | 1 | brain:814 | has a case |
| 3003 | nearest_edge | 1 | 14 | brain:816 | has a case |
| e001 | is_same | 1 | 52 | brain:818 | has a case |
| e002 | is_same_side | 1 | 346 | brain:821 | has a case |

Never used on the disc: 7, 8, 9, b, c, d, e, f, 10, 11, 1004, 1008, 100a, 2007, 200e, 2010, 2011, 2012, 2013, 2019, 201c, 201e, 2025, 202a, 3002, e000.

### Battle scripts: questions

Original: BattleScript_Answer (203db010).

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 0 | ask | 2 | 754 | brain:974 | has a case |
| 2 | ask | 1 | 189 | brain:979 | has a case |
| 3 | ask | 1 | 305 | brain:981 | has a case |
| 4 | ask | 1 | 18 | brain:983 | has a case |
| 5 | ask | 1 | 243 | brain:985 | has a case |
| 6 | ask | 1 | 305 | brain:987 | has a case |
| 7 | ask | 1 | 1191 | brain:991 | has a case |
| 8 | ask | 1 | 195 | brain:993 | has a case |
| 9 | ask | 1 | 75 | brain:1037 | has a case |
| a | ask | 1 | 248 | brain:995 | has a case |
| b | ask | 1 | 388 | brain:997 | has a case |
| c | ask | 1 | 200 | brain:999 | has a case |
| d | ask | 1 | 138 | brain:1001 | has a case |
| e | ask | 1 | 247 | brain:999 | has a case |
| f | ask | 1 | 138 | brain:1001 | has a case |
| 10 | ask | 1 | 3 | brain:1004 | has a case |
| 11 | ask | 1 | 359 | brain:1009 | has a case |
| 12 | ask | 1 | 4 | brain:1011 | has a case |
| 13 | ask | 1 | 2 | brain:1034 | has a case |
| 14 | ask | 1 | 195 | brain:1013 | has a case |
| 15 | ask | 1 | 52 | brain:1015 | has a case |
| 16 | ask | 1 | 291 | brain:1017 | has a case |
| 17 | ask | 1 | 291 | brain:1019 | has a case |
| 18 | ask | 1 | 291 | brain:1021 | has a case |
| 19 | ask | 1 | 195 | brain:1023 | has a case |
| 1a | ask | 1 | 4 | brain:1025 | has a case |
| 1b | ask | 1 | 18 | brain:1039 | has a case |
| 1c | ask | 1 | 41 | brain:1041 | has a case |
| 1d | ask | 1 | 14 | brain:1032 | has a case |

Never used on the disc: 1.

### Battle scripts: ways to look for somebody

Original: BattleScript_Answer (203db010), questions that search.

| number | name | forms used | uses | port | state |
| --- | --- | --- | --- | --- | --- |
| 0 | nearest | 1 | 1717 | brain:1072 | has a case |
| 1 | hp percent | 1 | 168 | brain:1074 | has a case |
| 2 | ailment | 1 | 87 | brain:1076 | has a case |
| 3 | mixed | 1 | 9 | brain:1083 | has a case |
| 4 | defence | 1 | 2 | brain:1089 | has a case |
| 6 | nearest | 1 | 220 | brain:1072 | has a case |
| 7 | hp | 1 | 1 | brain:1093 | has a case |
| a | one person | 1 | 5 | brain:1095 | has a case |
| b | aims at him | 1 | 208 | brain:1097 | has a case |
| d | friends | 1 | 257 | brain:1099 | has a case |
| e | own side | 1 | 49 | brain:1101 | has a case |
| f | enemies | 1 | 2175 | brain:1103 | has a case |
| 10 | least aimed at | 1 | 472 | brain:1105 | has a case |
| 11 | has order | 1 | 28 | brain:1114 | has a case |
| 12 | free to act | 1 | 22 | brain:1079 | has a case |
| 13 | watches for | 1 | 5 | brain:1116 | has a case |
| 14 | can help | 1 | 1 | brain:1118 | has a case |
| 15 | player | 1 | 507 | brain:1121 | has a case |
| 16 | direction | 1 | 2 | brain:1125 | has a case |
| 17 | in a link | 1 | 11 | brain:1081 | has a case |
| 18 | model | 1 | 1 | brain:1123 | has a case |

Never used on the disc: 5.

<!-- made by tools/coverage.py: end -->
