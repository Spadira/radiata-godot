# What lies in data/

Everything in `data/` is made from your own disc by `SETUP.cmd`. It is the game's property: git ignores the folder, and nothing of it may be added to the repository or passed on.
Delete it and run `SETUP.cmd` again, and the same files come back. By hand: `python tools/export_NAME.py`, with the variables of `local.cmd` set. What each exporter needs, and every field in detail, stands at the top of its file.

Numbers are the game's own unless a line says otherwise: centimetres, heights growing **downwards**, time in 1/60 s. In the `.gltf` files 1 = 1 m and up is up.
Rooms have hexadecimal names (`a3`), figures the number of their file on the disc (`1083` = Jack, person n = file 1082 + n), further clothes `1083_1`, `1083_2`.
A set of movements is called `FILE_PART_NUMBER`: part 1 to 2 daily life and scenes, 3 fights, 4 victory and volty attack, 5 what the figure itself brings.

A script is a list of whole numbers, the words of the game's script language. "Read by" names files of `godot/port/` without `.gd`, unless a folder stands before them.

## Rooms, figures, movements

| What | Shape | Made by | Read by |
|---|---|---|---|
| `rooms/ID/room.gltf`, `.bin` | every object under its name on the disc | export_room | `godot/room` |
| `rooms/ID/room.json` | floor for the test program, doors, camera, counts for the tests | export_room | `godot/room`, `tests/check.py` |
| `rooms/ID/walk.json` | the whole floor in four layers (0 ground, 1 events, 2 camera, 3 zones) with walls and places, rails of the camera, walls that fade, doors with conditions and scripts, colour and fog (`air`) | export_walk | field, ground, rails, walls, air |
| `rooms/ID/motion.json` | what moves in the room: doors, wheels, water, sky, light over the day | export_walk | motion |
| `rooms.json` | room -> how the bridge knows it again when the running game names it | export_room | `godot/bridge` |
| `persons/FILE/person.gltf`, `.bin` | skeleton with the disc's names, meshes, faces as shapes | export_person | `godot/person` |
| `persons/FILE/person.json` | what is in it, what was left out | export_person | `godot/person`, moves |
| `persons/FILE/sides.json` | node of a mesh -> its materials that are drawn from both sides while it is solid and from their front only while its opacity is below 1; missing where a figure has none | export_person | `godot/person`, `Room.front_mixed` |
| `persons/FILE/depths.json`, `rooms/ID/depths.json` | node of a mesh (in rooms its name) -> its see-through materials that write their depth, so that what is drawn later behind them stays hidden; missing where there are none | export_person, export_room | `godot/person`, `godot/room`, `Room.writes_depth` |
| `persons/index.json` | figure -> how the bridge knows it again | export_person | `godot/bridge` |
| `textures/KEY.png` | each picture once, named after its content | export_room, export_person, export_effects | `godot/room`, `godot/person`, particles |
| `persons/FILE/layers.json`, `rooms/ID/layers.json` | mesh -> surface -> which of its corners are drawn again and how: fur, mirrors, second pictures; also what is lit by nothing, has its picture held at the border or shows what is behind it | export_person, export_room (`tools/layers.py`) | `godot/coats` |
| `moves/FILE.json`, `moves/FILE_PART_NUMBER.json(.gz)` | movement -> length and tracks (place, turn, size, face of a node over time) | export_walk, export_people, export_wild, export_battle, export_rewards, export_missiles, export_fight_show, export_fight_scenes, export_more_moves | moves, track |
| `moves_packed/NAME.moves` | the same as plain numbers; read in 2.5 ms instead of 30. Without it, or when it is older, the text is read | pack_moves | moves |
| `moves_axes/NAME.json` | movement -> node -> tracks that set one axis only (kinds 10 to 15): things of spells, titles | export_axes | axes, moves |
| `moves_hangs.json` | set -> movement -> node -> what the part hangs on from which time on (kinds 25 and 26): thrown weapons, hats, bells, books. Without it every part stays on what the figure's file says | export_hangs | hangs, moves |
| `moves_numbers.json` | set -> movement -> node -> numbers that scripts ask for ("is the hand at the cup yet?") | export_move_numbers | moves |
| `moves_hair.json` | set -> movement -> node of a hair -> how strictly it follows the movement (1 = the movement alone, 0 = free) | export_move_hair | moves |
| `blends.json`, `blends/*.png` | figure -> node -> pictures that change their colours (ice, stone, poison, blushing) | export_blends | stock, paint |
| `blend_moves.json` | figure -> when such a picture goes over by the figure's own movement (armour that glows) | export_blend_moves | own |
| `own_moves.json` | `own`: figure -> what it does without end by itself (wings that shimmer, rings that turn); `tints`, `first`, `rooms`: colours of parts of a mesh, by movement, before any, and in rooms | export_own | own |
| `room_values.json` | room -> what its movement changes in particles, wind and changing pictures; its pictures lie in `blends/` | export_room_values | room_values |
| `room_shapes.json` | room -> things that change their shape (stems of lifts, leaves as doors, flowers, steam, grass): how far each corner moves, and when. Without it they stay as the file has them | export_room_shapes | room_shapes, room_values |
| `surface_more.json` | room or figure -> how far pictures have slid at first, pictures that slide by the way to the camera (jewels), triangles of one colour, pictures on figures that slide in whole texels, how strong things glow in 21 rooms. Without it these stand still, begin at 0, are shaded softly and glow as everywhere | export_surface_more | surface_more |
| `room_order.json` | room -> its see-through parts: drawing layer, ball round each, order of its mixed surfaces where it has several | export_order | room_order |
| `place_tilts.json` | room -> numbered place -> angles round x and z, degrees; the few places that are not level (ends of slanting ladders). Without it he climbs those upright | export_place_tilts | field, ground |
| `seen_ground.json` | room -> grids of heights of the ground one sees, only where that is not the floor one walks on; [] = nobody makes a step there | export_seen_ground | seen_ground |
| `figure_order.json` | figure -> name of a node -> drawing layer, ball round its mesh, order of its mixed surfaces | export_order | figure_order |
| `wall_order.json` | the same for walls that are only see-through while they fade before the camera | export_order | room_order |
| `particle_lamps.json` | `colours`: room -> lamp -> red, green, blue; `bits`: room or figure -> source -> which lamps count for it | export_particle_lamps | particles, shadows |
| `particle_meshes.json` | room or figure -> meshes that particles are born on: place, corners, normals | export_particle_meshes | particles |
| `moving_pictures.json` | room -> things whose picture slides in whole texels (river edges, waterfalls, chains) or is a film (lava, rings in water, light through leaves), with the times | export_moving_pictures | pictures |
| `face_films.json` | figure -> lids that are pictures instead of moved corners: 63 animals and beasts | export_face_films | pictures, face |
| `sub_pictures.json` | room -> second cameras, the panes that show what they see, and what only they see | export_sub_pictures | sub_pictures |
| `warps.json` | room -> what bends the picture behind it: net, waves, colours and what moves them | export_warps | warp |
| `switched.json` | room -> parts hidden at first, with the opacity their node has; `figures`: file -> parts of people hidden at first | export_switched | motion |
| `flares.json` | room -> the lamp in the lens: place, colour, strength, its discs, rings and rays (186 and 187) | export_flares | lens_flare |
| `clear_air.json` | room -> meshes on which its fog never lies; `figures`: file -> such parts of people | export_clear_air | fog |
| `facing.json` | room or figure -> parts that turn to the camera or are seen from one side only | export_facing | facing |
| `near_far.json` | room -> things with a version for near and one for far: place, how deep in the picture the near one is seen, nodes of both | export_facing | facing |
| `lamps.json` | room -> its lamps, for shadows | export_lamps | shadows |
| `carried_lamps.json` | lamps that stand in the files of figures (`figures`), what movements say about them (`moves`), and the meshes of rooms only they reach (`rooms`: room -> `lit`, `unlit` -> node -> bits) and of people (`people`) | export_carried_lamps | carried_lamps, room_lamps |
| `room_lights.json` | room -> which lamps count for its parts (`parts`: node -> bits), beside them one key `figures` with the bits of people's meshes | export_room_lights | room_lamps |
| `lamps_first.json` | room -> nodes of the lamps that count before all others | export_lamps (`--first`: only this) | shadows |
| `shadow_balls.json` | figure -> ball round each mesh that has a shadow, for lamps that light every corner | export_lamps (`--balls`: only this) | shadows |
| `shadow_rises.json` | figure -> radius of each simple body itself, by which the light of its shadow begins higher | export_lamps (`--rises`: only this) | shadows |
| `shadow_bodies.json` | figure -> its simple bodies that throw the shadow | export_lamps | shadows |
| `particles/ROOM.json`, `particles/f_FIGURE.json` | sources of fire, smoke, dust, leaves, and their pictures | export_particles | particles |
| `figure_sparks.json` | set of movements -> movement -> node -> what it changes in the particles of a living figure | export_figure_sparks | mark_sparks |
| `story_sparks.json` | the same for things of the story | export_figure_sparks | mark_sparks |
| `particles_timed.json` | figure -> source -> what its living particles have born from another source | export_particles (`--widths`: only this and the next) | particles |
| `particles_widths.json` | room or figure -> source -> half the width of its lines or streaks, cm | export_particles (`--widths`) | particles |
| `effects.json` | CRC-32 of a picture in the game's memory -> its key in `textures/` | export_effects | `godot/effect` (bridge), export_particles |

## Scripts, people, texts: `scripts/`

| What | Shape | Made by | Read by |
|---|---|---|---|
| `plans.json` | person -> plan -> script whose labels are hours of the day | export_people | people |
| `nights.json` | number -> script of the night | export_people | days |
| `groups.json` | groups of flags dealt out again each night or at each door | export_people | days |
| `people/N.json` | plan -> kind (2 stays, 4 walks, 12 kicked, 13 talked to, `text`) -> number -> script. Plan 20 is the one of a fight | export_people | people, export_miracles |
| `rooms/ID.json` | the scripts of a room (doors, floor, start) | export_people | people |
| `text_answers.json` | script -> line -> page -> how many lines each answer of its question has, only where one has more than one | export_text_marks (`--answers`: only this) | people, message |
| `text_firm.json` | script -> line -> places from which on the button does not hurry the text, and does again | export_text_marks (`--firm`: only this) | people, message |
| `scenes/N.json` | scene file N: script -> words, and its lines | export_people | people |
| `room_texts/ID.json` | line -> speakers (person, the copy in the bits above 16) and pages: signs, locked doors. Line 0 is the name of the room | export_room_texts | people |
| `usual_moves.json` | figure of another outfit -> name of its own set of usual movements (`moves/FILE_1_OUTFIT.json`); who is missing uses the first outfit's | export_usual_moves | moves |
| `laid_moves.json` | figure -> number -> movement of its own that a script may lay over what it does: wandering pictures, glows, rings | export_laid_moves (after export_people) | laid_moves, mark_sparks |
| `plates.json` | text file -> pages with another name over them than the speaker's: where the page is, and the name; "" = none, a number = that speaker | export_plates | page_names |
| `figures.json` | person -> which clothes have a figure of their own | export_people | people |
| `heads.json` | figure -> limits of head and eyes, expressions | export_people | face |
| `bodies.json` | person -> how much room they take, reach for talking, sound of the steps | export_people | bodies |
| `leaning.json` | who tilts with sloping ground: animals, carts, large ones | export_treads | people |
| `jobs.json` | jobs of the guild | export_people | people |
| `wild/N.json`, `wild_bodies.json` | behaviour of creatures and guards; their shape and how fast they turn | export_wild | wild, bodies |
| `busts.json` | live portraits: where the camera stands, and for each page of a line how the speaker is shown | export_busts | busts |
| `text_marks.json` | marks inside the texts, by script and line: page, waits and letters before it, number | export_text_marks | people, message |
| `menu.json` | texts of menu, saving, title; explanations of things; names of abilities and rooms | export_menu | page, look |
| `menu_more.json` | order of things for SELECT, places in links, number of the large picture | export_menu_more | more |
| `friends_order.json` | person -> place in the fixed order of the book of friends, and inside his group | export_friends | friends_page, party_choice |
| `lessons.json` | what the book of lessons says: headlines for each kind of weapon, and the twenty lessons with their times | export_lessons | lessons_page |
| `../friends/women.json` | numbers of the people who are women | export_women | person_values |
| `../friends/camera_ways.json` | flights of a camera that lie in a room: the keys of place and target | export_camera_ways | people, shot |
| `trade.json` | prices, books, abilities, links, texts of shops | export_trade | bag, bonus, goods, combo, effects |
| `windows.json` | words of the small windows ("Obtained") | export_windows | plate, tell |
| `maps.json`, `areas.json` | places, signs and names of world, towns, floors; where in a room which place is | export_maps | map |
| `names.json` (in `data/` itself) | number of a person -> name; the catalogue uses it too | export_names | people |

`names.json` is only made by `CATALOG.cmd`; without it numbers stand in some places.

## Fights: `battle/`

| What | Shape | Made by | Read by |
|---|---|---|---|
| `persons.json`, `creatures.json` | what everybody begins with; creatures by variant | export_battle | fight_data, records |
| `things.json` | what weapons, clothes and ornaments do | export_battle | fight_data, days, records |
| `attacks/N.json` | attacks of person or creature N for each kind of weapon | export_battle | fight_data |
| `sets.json` | person -> sets of movements: kind, figure, weapon | export_battle | fight |
| `moves/F_3_N.json` | scripts beside the movements: when a blow begins, ends, may be followed | export_battle | blows |
| `moves/F_4_N.json` | the same for volty attacks | export_blasts | blast |
| `scripts/*.bin`, `scripts.json` | battle scripts as on the disc; whose is which | export_battle | brain, fight |
| `shapes.json`, `radius.json`, `build.json`, `percents.json` | striking and struck shapes, size on the ground, weight class, percentages | export_battle | fight, blows |
| `commands.json` | command -> price, whom, time, forbidding ailments, hits | export_commands | orders |
| `known.json` | file of attacks -> a word of bits: bit n set = obeys command n when somebody else gives it (Fighter_Order) | export_known | orders |
| `command_names.json` | command -> name and long explanation | export_command_names | fight_menu |
| `command_notes.json` | command -> short explanation; without it the long one is shown | export_command_notes | fight_menu |
| `held.json` | weapon -> its figures and the part of the body it hangs on | export_fight_show | weapons |
| `marks.json` | figures that only show something: turning to the camera, colours, sound | export_fight_show | mark |
| `own_effects.json` | effects fighters start on themselves at the beginning or at a time of a movement; their lasting looks, when others can walk through them, fades, places, jumps of the movement's time, rushes, who joins, leaves or changes his place | export_own_effects | lasting, joins |
| `feet_off.json` | movement of a fighter -> when his feet stop to leave prints and sounds and when they begin again: only the arms of the Trap Octopus | export_feet_off | lasting |
| `own_glides.json` | movement of a fighter -> where the script beside it moves him, and how fast: only the head of the Trap Octopus | export_own_glides | lasting |
| `../orders/figure_orders.json` | what the figures of a fight order besides flying: noises, their end, shaking of the camera and of the room; `own`: by their script, `moves`: by their movements | export_figure_orders | figure_noises |
| `../orders/figure_films.json` | pictures on figures that are films and go with a movement: `films`, `sets` (movement -> film -> track of its time), `own` (length of the movement that never ends) | export_figure_films | figure_films |
| `kept_figures.json`, `mark_2030.json` | figures a fighter has beside him from the beginning of a fight and sends later: only the four swords of Nyx | export_kept_figures | kept, missiles, mark |
| `mark_seen.json` | file of a figure of an attack, film or sign -> movement -> meshes it does not name and the model file does not hide, each with the names of those above it whose opacity counts too | export_mark_seen | mark |
| `trails.json` | figure of an attack -> the bands it draws behind it, from when, how solid its script makes them and with which movement it takes them away, and the pictures for them that `films.json` does not have | export_trails | missiles, band |
| `beside_fights.json` | `poses`: how the poses after a fight repeat their last stretch, and their faces; `hides`: food and stones that are gone from a hand once a movement is left; `cloaks`: fighters that hide now and then behind a skin that shows what is behind them | export_beside_fights | pose, parts, cloak |
| `missiles.json`, `missile_marks.json` | set -> movement -> what is sent when (below 0: when the movement begins, before the glide into it), for whom, from where, how turned and at which level of a spell; how each figure flies, strikes, ends | export_missiles | missiles, mark |
| `missile_leaves.json` | set -> movement -> place in the list of `missiles.json` -> how the figure goes when the movement is left, and what it is told later in the movement | export_missile_leaves (after every export_missiles) | missile_leaves |
| `link_figures.json` | the helper figures of four links (arrow, wave, whirl): figure -> how it flies, strikes and ends, as in `missiles.json` | export_link_figures | missiles |
| `missile_sizes.json` | set -> movement -> place in the list of `missiles.json` -> size of the figure, only where that is not 1 | export_missiles (`--sizes`: only this and the next) | missiles |
| `looks.json` | what makers do to the look of a figure: `sent`, `shown`: set -> movement -> place in the list -> colour or movement laid over; `bursts`, `own`: by the figure's own scripts; `laid`: those movements | export_looks (after export_missiles and export_shown) | missiles, shown, mark |
| `missile_begins.json` | set -> movement -> place in the list of `missiles.json` -> movement the sender lets the figure begin with | export_missiles | missiles |
| `shape_sizes.json` | `sizes`: file of a figure -> movement -> how its striking shapes grow and shrink (tracks 324 to 331); `rounds`, `bodies`: the balls round the shapes of each part, of figures and of people; `second`: who lays the movement with the sizes over the first one (4015); `acts`: the steps of a figure's own script before it waits for a hit | export_shape_sizes | missile_shapes, missiles |
| `walls.json` | room -> walls that vanish before the camera of a fight, in the form of `fade` in walk.json; only rooms whose start script asks for it then | export_fight_walls | walls |
| `zoom_mask.png` | the cloud through which a fight appears | export_fight_zoom | fight_zoom |
| `signs.json` | `marks`: how the figures at a fighter are coloured (ailments, full gauge, healing, links); `names`: how far the picture of the names of links is shifted for each | export_signs | signs, mark |
| `shown.json` | `sets`: set -> movement -> figures an attack only shows: when, where, how turned, how large, until when; `takes`: what a movement says of the figure the one before has made; `marks`: how they are coloured; `odd`: commands not understood | export_shown | shown, mark, mark_sparks |
| `part_slides.json` | set of movements -> movement -> parts whose picture slides, or of whose colour one axis changes | export_part_slides | part_slides |
| `mark_2009.json` | the flash where a kick meets somebody or a wall | export_treads | tread, mark |
| `marks_more.json` | figure -> what its movements change in its particles | export_marks_more | mark_sparks |
| `marks_films.json` | the same for figures that only the films of volty attacks show | export_marks_more | mark_sparks, film |
| `used_things.json`, `mark_F.json` | what the light or powder of a used thing strikes with, by the number of the thing; its figures, as in missiles.json; how their parts are coloured | export_used_things | thing_show, missiles, mark |
| `mark_tones.json` | file of a figure -> movement -> colour its script gives the whole figure: the light of a healing is green, golden, blue or red by it | export_used_things | mark |
| `feet.json` | creature -> its body and feet, for dust, rings, splashes and noises | export_fighter_feet | bodies |
| `magic_points.json` | staff -> where on it the magic comes out | export_magic_points | missiles |
| `spells.json` | big spells and miracles: whom, kind, script; when preparing counts | export_spells | spell |
| `miracles.json` | priest -> script -> wait, for whom, which figure | export_miracles | miracle, mark |
| `miracle_names.json` | priest -> script -> [u, v]: how far the picture of all names is shifted to show the name of this miracle | export_miracle_names | miracle |
| `parts.json` | parts of figures that are there only for a while | export_parts | parts |
| `parts_own.json` | the same for the movements in a figure's own file: wings of beetles in rooms | export_parts_own | parts |
| `parts_story.json` | the same for effects that scenes and rooms bring as somebody | export_parts_story | parts |
| `parts_story_turn.json` | file of such an effect -> part -> how it turns to the camera; what hangs on it turns along | export_parts_story | parts |
| `rewards.json` | curves of experience, growth, limits, words and cameras of the result page | export_rewards | rewards, records, result_show, menu |
| `attack_names.json` | person -> figure and weapon -> names of the attacks | export_rewards | combo_page, companion, result_show |
| `scenes.json`, `mark_2171.json`, `mark_2170.json`, `mark_2133.json` | scripts that run beside a fight; how the words of the game over and the numbers of the time left are coloured | export_fight_scenes | fight_scene, practice, fight_clock, mark |

## Pictures over the picture: `flat/`, `title/`, `films/`

| What | Shape | Made by | Read by |
|---|---|---|---|
| `flat/fight.json`, `fight_*.png`, `faces/N.png` | moving pictures of bars, numbers, the menu in a fight; small portraits | export_fight_show | flat, fight_show, look_fight |
| `flat/letters.png`, `.json`, `letters_edge.png` | the game's letters and their widths | export_screens, export_maps | letters, look_map |
| `flat/common`, `save`, `menu`, `screens` `.json` with `common_*.png`, `paper_*.png` | moving pictures of speech, saving, menu and all other windows; the sheets they are cut from | export_screens | look and its pages, speech, plate, result_page |
| `flat/sheet_*.png` | the paper of the menus in its right colours; taken before `paper_*` | export_sheets | flat |
| `flat/sign_pause.png` | the word PAUSE in four pictures side by side | export_pause_word | pause |
| `flat/friend_N.png`, `thing_N.png` | large pictures of people and things | export_sheets, export_menu_more | look_friends, look_big |
| `flat/icons.json` | thing -> small picture and its colours | export_screens | look, plate, result_page |
| `flat/scene_KIND_N.png`, `scene_moves_N.json` | what scenes lay over the picture | export_scene_pictures | layers |
| `films/N.ogv`, `long.json` | films 1 to 9 and their length | export_movies | scene_show, title_stage |
| `title/` | room 3de with its movement and pictures, `logo.png` | export_title | title_stage |

## Sound: `sound/`

| What | Shape | Made by | Read by |
|---|---|---|---|
| `music/N.ogg` | 134 pieces | export_sound | sound |
| `flat/speech.json`, `speech_2c_0.png` | the corner that says a button goes on, the clouds of answers and their bubbles; without the clouds a question of a talk is on paper | export_speech_mark | speech, clouds |
| `speech/KEY.ogg` | spoken lines of scenes, KEY = group x 1000 + line | export_sound | sound |
| `voices/`, `voices2/KEY.ogg` | shouts, KEY = number x 10000 + person | export_sound | sound |
| `noises/*.ogg`, `noises.json` | steps, doors, weapons; which set has which, how loud, where it repeats | export_sound with noises | sound |
| `sound.json` | length and loop of the music; length, loudness and mouth of the voices | export_sound | sound |
| `japanese/`, `japanese.json` | the Japanese voices that differ, under the same numbers, with length, loudness, mouth, places and limits; only with a Japanese disc as well | export_voices_japan | sound, settings |

## Lists for people

`items.txt` and `shops.txt` (item_list), `texts.txt` (text_list), `music.txt` (music_list), `catalog/` (make_catalog): made by `ITEMS.cmd`, `TEXTS.cmd`, `MUSIC.cmd` and `CATALOG.cmd`, for making mods ([modding.md](modding.md)). The port does not read them.

`hair/FIGURE.json`, `hair/index.json` and `hair/rooms.json` (export_hair, read by hair): points, pieces, walls and bodies of hair and cloth, and the even winds of rooms. `hair/tubes.json` (export_wind_tubes, read by wind_tube): winds in a tube of four things.

Beside older files stand `motion_more.json` (export_motion_more, read by motion: moving things with Japanese names, rates of particles), `camera_angles.json` (export_angles, read by field for rails and shot: how wide the cameras of the rooms see, where not the usual 33.4 degrees) and `battle/parts_more.json` (export_parts, read by parts: parts that are only coloured). `flat/calls.json` and `flat/calls_2c_2.png` (export_calls, read by calls) are the frame round somebody who calls out in a fight, and where the camera of his picture stands.

`scripts/clothes_bodies.json` (export_clothes_bodies, read by bodies): how much room people take in clothes whose figure has another shape than the first. `scripts/turning.json` (export_turning, read by bodies): how fast a figure turns at its own speed, and from how much left to turn on it does not walk on, radians. `scripts/shoes.json` (export_shoes, read by bodies): shoes of people whose steps go by their clothes. `sound/voice_places.json` (export_voice_places, read by sound): voices that take two or three of the four places. `orders/beside_moves.json` (export_beside_moves, read by beside): the scripts beside the movements of work and of scenes, by set and movement. `sound/limits.json` (export_sound_limits), `sound/swells.json` with `sound/swells/` (export_sound_swells), `sound/borrowed.json` with `sound/borrowed/` (export_sound_borrowed), all read by sound: how many of one kind sound at once, noises that swell, noises on instruments of the room.
`scripts/body_bits.json` (export_body_bits, read by bodies): what of the room counts for a figure before a script says otherwise: people, ground, walls, kicks. `scripts/shoes.json` (export_shoes, read by bodies): shoes of people whose steps go by their clothes. `sound/limits.json` (export_sound_limits), `sound/swells.json` with `sound/swells/` (export_sound_swells), `sound/borrowed.json` with `sound/borrowed/` (export_sound_borrowed), all read by sound: how many of one kind sound at once, noises that swell, noises on instruments of the room.

## In which order

Later exporters read what earlier ones wrote. What must come before what:

* rooms before `export_person.py others` and `export_walk.py`; figures before `export_face_films.py`; `export_people.py` before wild, busts, miracles
* `export_battle.py` before blasts, rewards, missiles, used_things, spells
* `export_spells.py` before miracles; `export_fight_show.py` before magic_points and screens
* `export_miracles.py` before miracle_names; missiles and `export_shown.py` before `export_looks.py`
* `export_fight_scenes.py`, `export_treads.py`, missiles, miracles, `export_kept_figures.py` and fight_show before `export_marks_more.py`, which goes through the figures of all of them
* whatever makes movements and `export_blends.py` before `export_part_slides.py`, `export_blend_moves.py` and `export_room_values.py`
* rooms before `export_room_shapes.py`; rooms, figures and `scripts/figures.json` before `export_surface_more.py`
* `export_screens.py` before sheets and scene_pictures
* rooms before `export_seen_ground.py`, which goes through all that are there
* whatever makes movements (more_moves the last of them) before beside_moves, parts, move_numbers, axes and pack_moves

`SETUP.cmd` keeps to this. Whoever adds an exporter puts it behind everything it reads, and tries it once with an empty `data/`: with an old one a wrong place is not noticed.

## The unpacked disc, and the films

`tools/unpack_disc.py` fills `RADIATA_DISC`: `kods/NUMBER_lbaSECTOR/` for every pack, with `_raw.bin` for packs that are looked up by the numbers of their pieces (movements), and `places.json`, where every file of the disc lies.
**Films are not unpacked.** `export_movies.py` reads the nine films inside scenes from the disc image itself, with their sound (film N is file N + 7), and needs ffmpeg. They are scrambled ("The key", below). A film that is in `data/films` already is left as it is.

## The key

The programs of the game (title, field, fight, menus) and its films are scrambled with one key of 16 bytes. **It stands nowhere in this repository, and must not:** `publish.py` refuses it in any spelling. It comes from each player's own disc.

* `tools/game_files/disc_key.py`, the first step of `SETUP.cmd`, works it out as the game itself does when it starts (`StartUp`, `Sound_GetDiscKey`): four numbers out of the program of the sound processor, each mixed with two numbers of the start program. It knows only where they lie.
* It tries the result on the scrambled program of the title: with one wrong bit that does not come out at its length. If it does not fit, the setup stops and says so.
* It writes `disc_key.bin` into `data/`. Do not pass that file on. Without it everything works it out again; it takes less than a second.
* Six of the steps need it: fight_zoom, menu, menu_more, pause_word, title, movies.

## Leftovers

A data folder that has been in use for a while may hold files no tool of this repository writes and nothing reads, such as `scripts/own_moves.json` (it lies in `data/` itself now), `jack-test/`, or `sound/log.txt`. They come from experiments and older versions and may be thrown away.
`hunt/` is no leftover: it holds the moments the robots begin from (`tools/hunt_starts.py`, `hunt.gd`, `by_hand_wander.gd`), with saved games of the original in `hunt/card/`. `battle/scripts_of_bundles.json` is written by `export_battle.py` and only read by people: which bundle of the disc has which battle script.
