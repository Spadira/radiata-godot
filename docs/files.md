# What is in which file

For somebody who wants to change something and asks where. The head of each file says more, and every function has a line above it.
What the checks (`*_check.gd` and the picture makers) do stands in [checks.md](checks.md), what the files of `data/` are in [data.md](data.md).

## The large pieces

    SETUP.cmd -> tools/export_*.py -> data/ -> godot/port  (the port)          <- mods/
                                          \-> godot/      (rooms, figures, and the bridge: draws what the running original sends)

* **`godot/port/`** plays the game by itself. `main.gd` makes a `PortField` (`field.gd`); everything else hangs on that.
* **`godot/*.gd`** loads rooms, figures and mods for both, and draws along with the original ([bridge.md](bridge.md)). The bridge needs the PC version of the original ([recomp](../recomp/README.md)).
* **`tools/`** makes `data/` from the disc, and the lists and models for mods.

A file of `godot/port/` holds the class with its name and `Port` before it (`link_choice.gd`: `PortLinkChoice`). Files called `..._page` are a page of the menus with its rules, `look_...` the drawing of that page as the original does it.
Where a comment names something like `Fighter_TakeHit`, that is the function of the original the rule was read from (radiata-decomp, here in [decomp](../decomp/README.md)).

## One round while walking

`field.gd`, `_physics_process`: 60 times a second. A page of the menu that is open stops all of it except the sound.

1. `ahead.step` orders what will be needed soon from other threads
2. a fight? then the round below, and nothing of this list
3. the stick (`pad`), the walking camera (`rails.follow`), walls near the camera (`walls.step`)
4. what is being said (`people.message.step`); the button for talking (`people.talk`)
5. who leads: the player (`jack.step`) or a script (`jack.live`). `jack.step` asks `doors` (a swinging door), `people.leader_aside` (who stands there), `ground.move` (walls and height)
6. the floor under him (`ground.under`): events (`people.floor_events`), a door (`_at_door`)
7. `state.step` moves the clock, `people.step` everybody else: their day, scripts (`scripts`), movements (`actor`, `beast`, `moves`), faces, steps, sound
8. night, a fight or the end that a script has asked for (`_between`, `to_title`)
9. what moves in the room (`motion.step`), the floor on it (`ground.follow`), particles, light and fog (`air`)
10. the poses of this round are kept (`_round_done`); a door that was taken leads into the next room (`enter`)

`_process` draws, as often as the screen wants: places and turns lie between the last two rounds, by the same share for everything.

## One round of a fight

`field.gd`, `_fight_round`, then `fight.gd`, `step`. A round is 1/60 s; the computer's fighters think in every second one, as on the console.

1. buttons of the additions (`_extra_buttons`), stick, guard, volty
2. the script beside the fight (`fight_scene.step`): lessons, game over
3. `fight.step`:
   * a volty attack (`blast`), the standstill of a hit or the sign of a link holds everything else
   * `played.step`: auto battle, spells that grow
   * for each fighter, one wholly before the next: effects, link, `brain.think`, orders; then being hit (`suffer`), a thing (`fight_thing`), the player's hand (`lead`) or his own script (`act`); what his movement sends off (`missiles.watch`); whom his blow meets (`strike_all`, which leads to `take` and `harm`)
   * all are pushed and pushed apart (`slide`), flyers held at their height, missiles moved, the camera turned
4. the small page of links (`link_choice.step`)
5. is it over? (`fight.end.step`); what was won so far (`rewards.collect`); numbers, sparks, bars (`fight_show.step`)
6. when it is over: `rewards.hand_out`, then `result_show` until a button is pressed, then back into the field (`_leave_fight`, `_between`) and on with the story

## godot/port/

"Used by" is counted from the code: the files of the game that name its class. `.gd` is left out. The words are the beginning of the head of each file.

### The frame: the clock, the room, what everything hangs on

| File | What it is for | Used by |
|---|---|---|
| field | The frame of everything: rooms, rounds (60 a second), buttons, pages, the ways into and out of fights; what is seen lies between the last two rounds | `godot/main`, ability_page, again, ahead, auto, box_page and 32 more |
| stock | Figures and rooms read ahead by other threads; each is read once, everybody gets a copy | `godot/main`, `godot/person`, `godot/room`, ahead, field, figure_films and 3 more |
| ahead | Looks what will be needed soon and has it read by other threads (stock.gd): the room behind a door, whoever is there, the figures of a fight | field |
| scene_ahead | The files of the scenes that may come next, read by another thread as soon as the room or the scene before names them | ahead |
| stage_ahead | Room, people and movements that a scene will bring, read by other threads as soon as its part is named | ahead |
| worn_ahead | The weapons people put on by their own scripts, read by other threads as soon as the person is | ahead |
| known | Tables read once and kept, those of a fight by another thread before the first one begins | ahead, band, beside, blows, bodies, calls and 29 more |
| warm | Draws every shader once in a hidden picture while the title stands, so that nothing stands still later | field, title |
| program | What only the finished program needs: its version, the form its data must have, and the word when it broke off the last time | home, title, main |
| state | What the game remembers: flags, variables and the clock | `godot/main`, again, air, bag, bonus, brain and 42 more |
| away | Pauses the game by itself while another window is in front or the controller in use is gone; setting "Auto pause" | field |
| auto | The autosave: after every change of room, and after a night, a fight or a scene, the game is saved by itself, into a place of its own beside the 36 (PortSave.AUTO) | field, save, title |
| save | Saved games: everything the port knows of a game, in a file of its own (JSON with a version number), one for each place | `godot/main`, auto, field, look_save, menu, people and 3 more |
| save_original | Reads a saved game of the original, as it lies on the memory card (docs/save-data.md of radiata-decomp), into the form of PortSave | save_page, title |
| extras | What this port adds to the original, one switch each | companion, companion_page, field, forge, look_status, played and 2 more |
| again | The game after its end: "Continue" or "Strong from Start" | field, save, save_page, title |
| days | What carries the story on: the night with everybody's plans for the next day, the groups of flags, the party, things, and what follows a fight | ahead, field, goods, party_choice, people, save |

### Walking and what a room does

| File | What it is for | Used by |
|---|---|---|
| jack | Who is led: from the stick to a place in the room, one round of 1/60 second at a time | actor, field, film, gait, people, sight and 2 more |
| areas | Scripts of the floor: whoever stands on an area with a number starts the script of the room with that number, round after round, with himself as its person | people |
| ground | The floor of a room and a step on it: Floor_Height and Floor_Move of the game (walking.md of radiata-decomp) | actor, brain, field, fight, fight_end, jack and 7 more |
| rails | The walking camera: every room has finished flights, and where he stands chooses the moment (camera.md of radiata-decomp) | field, people, shot, title_stage |
| walls | Walls that vanish when the camera comes near them (Room_FadeInFront, 002712b0) | field |
| motion | What moves in a room: its own motion (wheels, grass, water), parts that a script plays (doors, things that get kicked), and what follows the hour (sky) | air, doors, facing, field, ground, people and 2 more |
| room_values | What the own movement of a room changes beside places and colours | field, motion |
| room_shapes | Things of a room that change their shape: stems of lifts, leaves that serve as doors, flowers that close at night (Face_SetStrength 001eec30) | room, room_values, stock |
| surface_more | What files say about surfaces and the converted models leave out: how far pictures have slid at first, the glint of jewels, triangles of one colour | person, room, stock |
| air | Colour and fog of a room: from the head of its scene, and by the hour where the room has curves for that (Room_Load, Room_Update, Camera_StepRoomValues) | field, people, title_stage |
| facing | Parts of a room that heed the camera (Models_CullAll, Object_FaceCamera; tools/export_facing.py) | field, glow, mark, parts |
| figure_order | The same for figures, and one thing to draw for each mixed surface of a mesh (Mesh_SortPieces 0020b3d0; tools/export_order.py) | person, stock, room_order |
| room_order | The order in which the see-through parts of a room are drawn, as in the original (Renderer_OrderPicture 001f1830; tools/export_order.py) | field |
| glow | The soft glow of what is marked for it: fires, lava, magic circles, lamps (BrightGlow_Draw 001e0210) | actor, field, mark |
| room_lamps | Lamps of a room on its walls, its things and the people in it: up to four for each, by how far a corner is turned towards them (Mesh_SetLight 0020c770) | field |
| carried_lamps | Lamps that people carry about: they go into the list behind those of the room and shine as the movement says (Scene_Build 0023a480, Motion_SetValues 002203f0) | room_lamps, shadows |
| fog | The fog of a room on everything in it, also on what its light does not count for, and on particles (Scene_SetEachDrawn 00238eb0). One switch for all of it | `godot/person`, `godot/room`, particles, shadows, stock |
| lens_flare | A lamp in the lens: discs, rings and rays from the sun to the middle of the picture, rooms 186 and 187 (Flare_Draw 001dbbe0) | field |
| warp | Bends the picture behind it: the swirl round a passage of the shrine, tanks and glass vessels in a laboratory (WarpRipple_Draw 001c12d0, WarpWave_Draw 001bf8d0) | actor, field, glow, room_values |
| doors | Keeps Jack out of the swing of a door that opens while he stands beside it | field |
| bodies | Nobody walks through anybody: Body_PushOut of the game | fight, people, signs, wild |
| shadows | The shadows people throw on the ground: which lamps of the room count for somebody, how dark each makes their shadow and on which plane it lies | field |
| particles | Fire, smoke, dust, halos, leaves and spray of a room or a figure | band, field, glow, mark_sparks, room_values, shadows and 2 more |
| steps | The sound of feet: Steps_Update of the game | people |
| pictures | Pictures in a room that slide in whole texels (river edges, waterfalls, chains) or are films (lava, rings in water) | face, field, figure_films, motion |
| sub_pictures | Panes in a room that show what a second camera sees: leaves drifting behind the windows of the castle | field |
| seen_ground | The seen ground of a room as a grid of heights, by which feet come down (Room_SurfaceHeight 00272ed0, GridGround_HeightAt 001d8ec0 of the game) | people, steps |
| tread | What feet leave behind to be seen: dust, leaves, sand and splashes where a foot comes down, prints, ripples and rings in water, and the cloud and the thud when somebody lands | field, fight_show, link_lines, people, signs, steps |
| noise_orders | Commands 75 (a noise begins) and 76 (noises end) for whatever is no script of a scene: the scripts beside the movements of fighters, and the figures of a fight | calls, fight_orders, fight_show, figure_noises |

### People, scripts, scenes

| File | What it is for | Used by |
|---|---|---|
| people | The people and their days: People_Update, Person_Update, Person_KeepTime, Plan_NextPart, Person_EnterLeave of the game (field.md of radiata-decomp), and the commands of the scripts that move somebody | `godot/main`, ahead, areas, beside, blast, calls and 26 more |
| actor | Somebody who is moved by scripts: the usual movements of jack.gd, movements a script orders, a route of points, turning | areas, beast, beside, blast, blows, busts and 18 more |
| gait | How somebody in the field gets from the movement that runs to the one that is wanted: a first step, the end of a half step, a last step | actor, people, wild |
| hangs | What the parts of a figure hang on while a movement runs: a hat goes from the head to the hand and onto the table, a spear out of the hand into the air | moves |
| hair | Hair and cloth of one figure, hanging and swinging: locks, skirts, cloaks, tassels, ears, tails | field, moves, room_values |
| beast | Wild creatures, guards outside, copies of people with behaviour of their own: the movement itself carries them, wherever they look; they turn at a pace of their own towards a goal that may move | people, wild |
| wild | What lives outside: the behaviour of creatures, and whoever else a room places by its script 99. What they do stands in scripts of their own files (data/scripts/wild, tools/export_wild.py) | fight_scene, people |
| pull | A push that a script gives somebody, and going with somebody else (command 2a, ways 4 and 5; Push_Step, Mover_UpdateFollow of the game) | actor, people |
| scripts | The language of the scripts (docs/story-scripts.md and story-commands.md of radiata-decomp): Script_Run, Script_Start, Script_Condition, Wait_GoesOn | beside, calls, days, face, field, fight_scene and 12 more |
| face | Head, eyes and face of one figure: he looks at somebody, blinks, changes his expression and moves his mouth while he talks | actor, field, fight, film, moves, people |
| busts | The live picture of the one who speaks, at the left or right edge: a copy of the figure in the same movement, seen by a camera of its own | calls, people |
| moves | All movements of one figure out of data/moves/<file>.json, and playing them: Player_Advance and Player_Next of the game | actor, ahead, axes, beside, blast, face and 24 more |
| track | One value that moves over time: a place, a turn, a number | axes, figure_films, laid_moves, mark, mark_sparks, missile_shapes and 12 more |
| parts | Parts of somebody that are only there for a while: the stone and the star of a healing, food in a hand | actor, fight, film, laid_moves, people |
| part_slides | Parts of figures whose picture slides while they move, like the wings of a fairy and rings of wind | mark, parts |
| paints | Places on the graphics card for the pictures of rooms and figures: laid out ahead, painted over when nobody shows them any more, one picture for all who ask for the same file | `godot/room`, `godot/effect`, pictures, stock, warm, field |
| paint | Colour, opacity and size that scripts give to single parts of a figure or of the room, at once or over a time (commands 32 and 4d; ObjectFade_* and ObjectFades_Update of the game) | actor, fighter, laid_moves, people, scripts, signs |
| message | What somebody says, page by page | busts, calls, people |
| clouds | The answers of a talk as clouds: places, order, trembling letters, the bubbles that rise to the chosen one (MessageMarks_MakeBoxes, _Choose, _StepHands, Message_MakeChoices, Message_ChoiceColour) | speech |
| speech | How speech and questions look (Text_*, TextWindow_*, MessageMarks_*, Question_Update of the game) | message |
| question | A short question or a note over the page | again, box_page, exchange_page, forge_page, items_page, job_page and 10 more |
| plate | The small plates of the story: what was obtained (windows 10 and 24), who is a friend now (23), and the box with the leader's money that counts to a new amount (2) | look_make_room, people |
| place_sign | The name of a place, at the upper right when one comes in: a brush stroke opens from the left, the letters follow, both stand two seconds and fade | scene_show |
| tell | A few words for the player where the window of the original is not there yet: who is a friend now, what was obtained | field, people |
| scene_show | What a scene lays over the picture besides bars and speech: sprites (layers.gd), films, the old picture that fades over the new one, blur | people |
| layers | The flat pictures scripts put over the scene: three layers of fifty sprites, pictures for them, changes over a time, and moving pictures out of a file | scene_show |
| lens | Blur by distance (command 5a; Dof_DrawLayers, Dof_BlurAt, Dof_ChooseSize, Dof_BuildWeights): what is not at the distance of the lens' focus gets soft | scene_show |
| ghost | The look of a dream: only a share of each new picture counts, the rest is what stood there before (command 68, first bit) | scene_show |
| bars | The black bars above and below in scenes (window 25; BlackBars_Update): dark grey outside, black inside, with a soft edge | field |
| shot | The camera of the scenes: it stands where a script puts it, looks at a point or a person, and single values run along curves | field, fight_orders, film, people, result_show, scene_show |
| beside | The script that stands beside a movement on the disc: noises at certain times of it, sparks, a jump back in time (motion-scripts.md of the decompilation) | people |
| own | The movement that belongs to a figure itself and runs without end over whatever else it does: wings that shimmer, water that runs over a body, rings that turn | actor, field, fight, film, mark, motion and 2 more |
| laid_moves | Movements that belong to a figure itself, when a SCRIPT lays one of them over what he does: command 23 with place 7, as for the cogs in 424:5. Nothing runs here before that | moves |
| axes | A place, a turn or a size that a movement sets one axis at a time: kinds 10 to 15 of a track (Motion_SetValues), mostly in things of spells, rings, sparks and the titles of volty attacks | moves |
| arc | A throw that a script gives somebody (command 2a): kind 3 at an angle, coming to rest on the ground after some bounces; kind 6 ends at a place, as the falls into the holes of room 18a | actor, people |
| figure_films | Pictures on a figure that are films and that its movements play: the little men over somebody confused, what writhes on a monster, the smoke round Dwight | own |
| page_names | Whose name stands over a page of speech when it is not simply the speaker's: "Lucian", "Trio", three question marks, or none (MessageCmd_Plate) | people, wild |
| fade | The darkness, or another colour, over the whole picture | field, people |
| worn_deeds | What things worn do outside of fights besides adding to values: HP on the way, the names of person 45, the Magic Mirror | bonus, field, people, save |
| sight | Who is out of the picture: SightWatch_Update of the game | people |

### Fights: the rules

| File | What it is for | Used by |
|---|---|---|
| fight | A fight: who takes part, where they stand, and its camera (docs/battle-plan.md) | `godot/main`, ahead, calls, companion, days, enemy_card and 32 more |
| fight_data | What fights are made of, as tools/export_battle.py took it from the disc: people, creatures, things, attacks | fight, fight_menu, fight_values, menu, result_page, spell |
| fight_values | The numbers of one fighter: those he brings along and those worked out from them (Stats_FromEquipment, Stats_Compute) | fight, fighter, harm, look_status, menu, shop_page and 1 more |
| fighter | Somebody in a fight who goes where a stick or his battle script (brain.gd) says: one round of 1/60 s at a time | `godot/main`, ahead, blast, blows, brain, calls and 44 more |
| brain | Somebody in a fight who acts by a battle script from the disc: what he does stands in data/battle/scripts, this only follows it, one round of 1/60 s at a time | fight, fighter, links, orders, played |
| auto_mind | Auto battle: keeps Jack at it, so that he does not wait and guard as long as the script he borrows, never stands while he could strike, and never loses that script | brain, played |
| blows | What somebody can strike with: attacks, combo, the scripts of the movements (when a blow begins and ends, when the next may follow) and the shapes on the figure that strike and are struck | blast, brain, companion, field, fight, fight_show and 8 more |
| harm | What a blow does to somebody: miss, damage, critical hit, and how he takes it | brain, effects, fight, fight_show, fighter, joins and 10 more |
| throw | Being pushed or thrown: sliding on the ground, flying, landing, bouncing once. y grows downwards, one step is 1/60 s | actor, fighter, film, jack |
| missiles | What attacks send off in a fight: arrows, thrown things, magic balls and the bursts they leave | fight, helpers, link_deeds, links, miracle, missile_back and 4 more |
| miracle | What a priest's miracle does once it is let go | missiles |
| spell | The big spell of a staff and the miracles of priests | companion, fight, fighter, miracle, missiles, played and 1 more |
| spell_list | The spells the 36 mages learn with their level (docs/mage-spells.md beside the translated game) | companion, companion_page, field |
| helpers | The helper figures of commands | link_deeds, links, orders |
| effects | What is at work on somebody in a fight: his ailment, what he wears and can (percents of all kinds), and what hits, things and commands give him for a time | blast, brain, calls, fight, fight_menu, fight_pause and 9 more |
| volty | The volty gauge, 0 to 100, how it fills by hits, and the button for volty blow and volty attack | blast, brain, fight, fight_notes, fight_scene, fighter and 4 more |
| blast | A volty attack: everybody else stands still while the movement for it is made, its blows meet the target at the moments its script says, then the fight goes on | brain, field, fight, fighter, film |
| orders | The commands a leader gives in a fight and the orders his people have from them: the rule side, no pictures and no voices | fight, fight_menu, fighter, helpers, link_deeds, links and 2 more |
| lent_move | Fits a movement of one body to another, for spells and blows that somebody borrows; our own addition | played |
| links | Links in a fight, the rule side: a leader and two or three of his side stand in a formation and act with him | fight, fight_show, fighter, head_notes, link_choice, link_deeds and 2 more |
| flight | The movement of those who fly (502): they walk like everybody else, and are held at a height above the ground | brain, fight, fighter |
| fight_thing | Using a thing in a fight: he turns to the one it is for if it is thrown, makes the movement for it, and what the thing does begins | fight, fight_menu, fight_pause, thing_show, whom_page |
| thing_show | What a thing used in a fight does: the light that flies out of the hand to somebody and works when it touches him, the powder that is thrown, the Flee Ball, the Analysis Ball | fight, fight_thing |
| enemy_card | What the Analysis Ball tells of somebody in a fight: name, level, HP, element of his defence, and what his attacks can do to others | fight |
| head_notes | The one sign over the head of a fighter (window 16 of the original): "!" while a Box Link has its target inside, or what a command or a link gives him: more ATK, more DEF, faster, no ailment | fight_show |
| fight_end | When a fight is over, and how: the rules of command 16. FightEnd_Test, EndByNumber and EndByRule_Test of the game, and running away | `godot/main`, days, field, fight, practice, signs |
| fight_notes | How the one the player leads fights: what lessons and tests ask for as the end of a fight (rules 16 to 31 and 37) | fight, fighter |
| fight_scene | The scene script that runs beside a fight: game over and the three lessons (data/battle/scenes.json, tools/export_fight_scenes.py) | field |
| rewards | What a fight brings: collected while it goes on, handed out when it is won | field, fight |
| records | What everybody is and has become: HP, level, experience, money, ability | ability_page, again, bag, bonus, combo, companion and 20 more |
| grab | One fighter takes hold of another (effect 83 of a blow, in percent; seven creatures and people have such a blow) | effects, fighter |
| joins | Who joins a fight because the script of somebody's movement makes a fighter: those a creature calls for help, and the rider who gets off his beaten mount | fight |
| kept | Figures a fighter has beside him from the beginning and sends later: the four swords that float round Nyx | fight |
| pose | What the script beside a pose after a fight orders: most repeat their last stretch without end, some leave one out, and some change the face | result_show |
| cloak | Two fighters make themselves hard to see and come out again, over and over: Zerotone and Skypulsar | lasting |
| guard_flash | Who strikes right after a hit he has guarded flashes twice, with all he holds (Glow_Update) | fighter, lasting |
| light_size | Lights that heal or help are as large as the one they stand on, and who is reached by a flying one gets a light of his own around him | missile_back, missiles, thing_show |
| lasting | What fighters start on themselves without a hit, a thing or a command | brain, fight, fighter |
| link_deeds | What single links do beyond their formation, one small class for each | fight, links |
| theft | Stealing, effect 21 of a blow: an enemy takes a thing out of the leader's bag, one of Jack's side takes what the enemy would leave behind | effects, rewards |
| fight_orders | What the scripts beside the movements of fighters order besides blows and figures: the face (34), the end of noises (76) and shaking of the picture (57, 58) | fight_show, figure_noises |
| fight_clock | The time left in a practice fight: window 15, a figure with a hand and two numbers that hangs before the camera (FightActor_Load 203f1640) | field |
| ill_walk | How somebody in a fight stands and walks when an ailment is at work on him | fighter |
| missile_back | The ball that drains: when it has hit, it takes hold of him, comes out above him, flies back to the one who sent it, strikes him, stays with him and strikes once more | missiles |
| missile_flight | How a missile that flies turns, where its own script lets it begin, what ends it and what it does then: `turns`, `asks` and `ends` of its pattern in battle/missiles.json (tools/missile_ends.py) | missiles |
| missile_leaves | What becomes of a missile when the movement that has sent it is left | missiles |
| missile_names | Whom and where a row of battle/missiles.json means | missile_flight, missiles, played |
| missile_shapes | Where the striking shapes of a missile or a light are within its figure | missiles, shape_tree |
| shape_tree | The shapes of a figure as they hang together, and whether two figures touch: Shapes_HitShapes of the game, step by step | blows, fight, missile_shapes, missiles |
| round_way | The way round the room that Cepheid circles on: a closed curve through the places 160 to 179 of the room (RoundWay_Methods) | brain |
| order_doubt | The leader of a side complains when the fighter the player leads, who is not the leader himself, does not do what he was told: call c9 (hex), at most every 20 seconds; an order about somebody who has left the fight ends then | orders |
| practice | What the script beside a practice fight (scene 800.3, the book of lessons) does to the story | field, result_show |
| sway | Somebody led by hand works stick and buttons to get free, and one sees it: his body jerks a few centimetres to the side and back (PadBrain_Shake, PadBrain_UpdateShake) | fight |

### Fights: what is seen, and the buttons

| File | What it is for | Used by |
|---|---|---|
| fight_show | What the player needs to read a fight, and what it sounds like: bars, numbers, sparks, noises, the mark on the target | ahead, field, hit_count, look_fight |
| fight_opening | The flight of the camera at the beginning of a fight, and how long everybody waits (script 1 of the scenes beside a fight) | field |
| fight_zoom | The way into a fight: the last picture stays, grows out of itself and dissolves, then the room of the fight comes through it (ZoomFade_Step, ZoomFadeDraw_BuildZoom) | field |
| refusals | When a button of a fight that is closed makes the noise for "not possible" (PadBrain_Update) | fight |
| blind_sight | What the player sees while the one he leads is blind: the whole picture in coarse blocks, under the bars and words of the fight (BlindMosaic_Begin, BlindMosaic_Update, Patch_Draw) | fight_show |
| fight_camera | What turns the camera of a fight by itself: the held target, L3 and R3, and the setting Battle Camera (BattleCamera_Input, BattleCamera_TurnTo) | fight |
| weapons | What a fighter holds: weapons and shields are figures of their own and hang on a node of his (Worn_Attach and Worn_Switch of the game) | fight, film, people |
| wind_tube | Wind in a tube, which a thing of a scene or a volty film carries: all hair inside is blown along it | actor, film, hair, people |
| mark | A figure that only shows something: the mark on the ground under the target, the spark of a hit | big_word, fight_clock, fight_scene, fight_show, film, link_lines and 5 more |
| mark_store | The figures attacks and spells send off, built one a round from the moment somebody begins to call, and kept for the next time when they can be made as good as new | missiles |
| node_look | How everything below a node looks, noted once and put back later: for figures that are used again | mark |
| kept_picture | The picture on the screen, copied by the graphics card itself to go slowly over the next one | fight_opening, fight_scene, fight_zoom, result_show, scene_show, title_stage, warm |
| sheets | The pictures the flat pages are cut from, kept for all pages together up to a limit; a whole pack can be read beforehand by another thread | flat, field, ahead |
| flat | The game's own bars, numbers and words over the picture: pieces cut from one sheet and moved by keys (PAF1; Animation_Step, Sprite_Write, PartBar_Set, PartNumber_Set of the game) | action_name, ailment_sign, calls, clock, enemy_card, field and 17 more |
| button_signs | Our own small signs of buttons in the pages for an Xbox controller and the keyboard, in the place of the game's | flat, look_friends |
| action_name | The strip at the right with the name of what is being used or ordered: it stands while one is asked for whom, and three seconds longer (ActionName_Open, _StartTime and _Update of the game) | fight_menu, fight_show |
| link_choice | The small page of links in a fight: a direction button opens it for three seconds, then each of the four directions begins the link that the menu page put on it | `godot/main`, field |
| fight_menu | The menu in a fight: a command for the companions, or a thing to use | commands_page, enemy_card, field, fight, fight_pause, link_choice and 2 more |
| look_fight | The menu in a fight as the game draws it: the picture grows dark behind the bars, dark paper with the list at the right, what is said of the line at the lower left | fight_menu |
| fight_pause | The big menu in the middle of a fight (triangle): when it opens, and what is done when it closes (PadBrain_Update, Fight_OpenMenu, PauseMenu_End, PauseMenu_UseInFight) | field, whom_page |
| result_show | What is seen after a fight: the winners, a camera that comes round them, and the page with what was won and who rose | field |
| result_page | The page after a fight as the game draws it: ResultExp, WonItems, ResultPeople, ResultRow, LevelNotice, AbilityNotice, SkillNotice, WeaponNotice, NewAbility and NewLink | exchange_page, fight_clock, result_show, warm |
| calls | What the party calls out in a fight: the leader his commands, the others their answers, and all of them what happens to them | effects, field, fighter, orders, spell, theft |
| ailment_sign | The small picture of an ailment beside the face of somebody in the bars of a fight: a dark tile with the sign on it, which trembles a little | fight_show |
| band | The trail between two parts of a figure, as behind a blade: a band through the places both have been at, the newest strongest | mark |
| big_word | One of the big words that come and go before the camera of a fight: "Ambushed!" when the party was caught from behind, and how a practice fight has ended (practice.gd) | field, practice, result_show |
| figure_noises | What is heard of the figures of a fight, and how they shake the picture: arrows that leave the bow, balls that burst, the hum of a light, falling stones | missiles |
| film | The film of a volty attack: a script of kind 2 in the file of the one who strikes shows doubles of him and his target on a black stage, with cameras and figures of its own; docs/_volty.md | ahead, beside, blast, field, fight |
| film_ahead | Has a film taken from the disc by a thread before it is played | scene_show, title_stage, stage_ahead, stock |
| film_pane | Draws the picture of a film over the whole screen, as MoviePictures_BuildList lays it: in forty strips, on a wide picture narrower, higher and stretched towards the edges | scene_show, title_stage |
| hit_count | How many hits the target of the one who is led has taken in a row: the large number at the left edge, from two on | fight_show |
| link_lines | The lines on the ground between the members of a link: figure 1089 (hexadecimal), red for Jack's side, blue for the others | fight, signs |
| loose_pieces | Parts of a figure that come loose and fall to the ground: the three little men over the head of somebody who is no longer confused | signs |
| mark_sparks | The particles of a figure that only shows something (mark.gd): a blow's white balls, fire and dust of spells | actor, film, mark, room_values |
| shot_ring | The camera of fights when a script uses it (command 51 kind 1): it stands on a circle round what it looks at and goes with it | film, people, shot |
| shown | What an attack only shows: the glow in the hands while a spell is made, circles on the ground, clouds, falling stones | fight |
| signs | Figures that show something at a fighter and go along with him: his ailment, healing, the flash of a just guard, the flames of a full gauge; and all that is seen of a link | ahead, fight |

### What the playtest added

| File | What it is for | Used by |
|---|---|---|
| played | What the playtest adds to fights: the lead goes to another of the party with L2 and R2, the computer leads in the player's place while he wants it to | field, fight, fight_show, lead_show |
| companion | What a companion can do while the player leads him: attacks and spells to choose from, what they cost (CP), healing and support, the ability he uses, ornaments | ability_page, companion_page, field, fight_pause, forge, look_status and 4 more |
| companion_page | Attacks, or healing and support, of a companion put into their places, in the manner of Jack's combo page (player_moves.cpp of the playtest) | look_companion, status_page |
| lead_show | The two signs of the playtest over a fight: the ring round somebody whose spell grows, and the green arrow over the one a healing is meant for (player_charge.cpp) | fight_show |
| lead_news | Who is led now, auto battle on or off: told in a fight on the bar the original tells something learned with (AbilityNotice of the results), as wide as its words | fight_show |
| forge | Two smiths strengthen the weapons of companions: Warc in the shop at the arena and Vladimir of the dwarves | field, fight, forge_page, menu, message, people and 1 more |
| forge_page | The smith's page, in the window of his shop: one line for each companion with a weapon (player_forge.cpp of the playtest) | field, look_forge |
| look_forge | The smith's list in the window of the shop: whose weapon, what the next step costs, how strong it is, and what it would become | forge_page |
| look_companion | A companion's attacks or support in the places of Jack's combo page | companion_page |
| turbo | The game runs faster while the player wants it: more rounds in a second, each of them as always | field, settings, sound, title |

### Things, shops, menus: the rules and pages

| File | What it is for | Used by |
|---|---|---|
| bag | What people carry, by the rules of the original (Items_Add, Items_Find): 100 places, ten more for the important things of the story | ability_page, again, bonus, box_page, brain, calls and 29 more |
| bonus | What the things somebody wears and their ability add to attack, defence, evasion, luck and HP for as long as they last (EffectOf_StatPlus_Start, EffectOf_AllStats_Start, EffectOf_DayNight_Start) | combo, companion, days, effects, field, fight and 9 more |
| goods | Buying and selling (Shop_FillList, Shop_Trade, Shop_PutOn) | again, box_page, field, forge, forge_page, look_forge and 4 more |
| use | Using a thing (MenuItemList_Collect, MenuItemWhom_CanUse, Item_WouldHelp, MenuItemWhom_Apply, Effect_Start with the source "thing") | days, items_page, look_whom, people, whom_page |
| combo | The leader's combo: up to five attacks for each kind of weapon, kept in flags (MenuStatusMoves_Load, _Add, _Store, MenuStatus_CheckMoves) | ability_page, combo_page, companion, days, look_combo, look_party_card and 2 more |
| more | Tables for the pages of the menu that came later: the order SELECT sorts things by, who stands where in a link, large pictures (tools/export_menu_more.py) | box_page, items_page, links, links_page, look_links, shop_page and 2 more |
| page | A page of the menus: one list has the cursor | ability_page, again, big_page, box_page, clock, combo_page and 46 more |
| veil | The dark between two pages: lies over the topmost one, hears every button and does nothing | field, fight_pause, menu, page, title |
| menu | The menu while walking: the entries at the left, the party beside them, as in the original (PauseMenu_FillList, PauseMenu_EntryState) | ability_page, bag, companion, enemy_card, field, fight_menu and 31 more |
| status_page | One of the party: values and what is worn (MenuStatusValues_Write, MenuStatusWorn_Load) | look_status, menu |
| items_page | What the leader carries, eight lines, in four tabs and a list of its own for the important things (MenuItemList_Collect); using, reading, throwing away (MenuItemUse_Pressed) | look_items, menu |
| whom_page | On whom a thing is used (MenuItemWhom_Pressed, MenuItemWhom_CanUse) | items_page, look_whom |
| how_many | How many? Left goes to the tens and right back to the ones, up and down change by that step | items_page, look_many, look_shop, shop_page |
| big_page | One thing, link or command seen big, with the longer words about it; Square opens it from the lists, any button closes it (MenuItemPicture_Write, MenuCommandHelp_Write, MenuLinkHelp_Write) | box_page, commands_page, items_page, links_page, look_big, shop_page and 2 more |
| combo_page | Attacks put together into the leader's combo (MenuMovesList_Pressed) | companion, look_combo, look_status, status_page, volty_page |
| ability_page | The leader's abilities, one of them in use (MenuAbilityList_Pressed, Ability_Choose) | look_ability, status_page |
| commands_page | The commands the leader has learned, for one or for the whole party (MenuStatusCommands_Pressed) | look_commands, status_page |
| volty_page | Volty Blow and Volty Blast of one of the party (MenuVolty_Pressed, MenuStatusVolty_Write): the leader has both, the second as question marks until it is learned; everybody else one | look_volty, status_page |
| links_page | The four buttons of the cross and the link each of them calls in a fight (MenuLinkCross_Step, MenuLinkList_Collect) | `godot/main`, link_choice, look_links, menu |
| person_values | What scripts ask of a person that stands neither in the record nor in the book of values | days, people |
| text_words | Words that are put into a text when its page is opened: the name of a person or thing, or a number (text command 15.6, MessageCmd_Insert, Message_GetName) | people |
| friends_page | The book of friends (window 22, FriendBook_Collect): everybody who has a group; the name once Jack has won them over, also when they have left again | look_friends, menu, page |
| shop_page | Buying and selling (window 7, kinds 8 and 9) | ability_page, box_page, field, forge_page, job_page, look_forge and 9 more |
| box_page | Shelf of books, library, phonograph, and handing something over (window 7, kinds 0 to 7; BoxPage_Step, Phonograph_Do) | field, look_box |
| reels | The rules of the lottery with four reels (window 12: Reels_Build, Reels_Step) | people, reels_page |
| reels_page | The lottery with four reels (window 12): confirm stops one reel after the other, and once more shows what came of it | field |
| swap_page | What was found with a full bag (window 24): new things at the left with "End" below them, own ones at the right | field, look_swap |
| exchange_page | After a fight, when something found had no room: won things and own ones change places, and what is left of the won ones at the end is lost (ResultPage_StepDiscard, WonDiscard, BagDiscard) | field, look_exchange, result_show, swap_page |
| job_page | The jobs of the guild (window 1): the list of all he has heard of, or the sheet of the one he has taken (JobPage_MakeParts, JobList_Pressed, JobList_WatchQuestions) | field, look_job |
| note | A short notice over a page, such as "Not enough money": a strip without answers (BoxNote_Build) | box_page, forge_page, look, look_note, shop_page, swap_page |
| read_page | A book or a letter is read, page by page (MenuReader_Read) | friends_picture, items_page, look_read |
| make_room_page | The party is full and somebody joins: who leaves? (window 20: PartyNote_MakePage, PartyPlaces_Pressed, PartyNote_WatchChoice) | field, look_make_room, people |
| save_page | The places for saved games: to save into one, or to load | again, field, look_save, menu, page, tell and 1 more |
| settings | The settings, reached from the title and the menu | `godot/main`, controls, field, fight_camera, forge_page, menu and 8 more |
| controls | What each button does, by the names of the thing the player has in hand just now | field, how_many, items_page, link_choice, look, settings and 1 more |
| map | The map of the world, of a town or of a building, with a hand that moves freely over it (MapMenu_*, MenuMap_*) | field, look_map, people |
| title | The start: go on, a new game, load | `godot/main`, field, menu, save |
| title_stage | What is seen and heard of the title: the firm's name, the poem with its pictures, the name of the game with the pen, and the film when nobody does anything | title |
| pause | Start: everything stands still until start is pressed again, or any other button that answers | field |
| skip | Skips a story scene or a film from the pause: its own scripts run to their end behind black, as far as the player is needed | field, pause |
| clock | The dial of twelve hours while L1 is held outside (FieldClock_Build, FieldClock_Step): the hand turns with the time of day, the picture changes at 6 and at 18 o'clock | tell |
| friends_picture | The large picture of the book of friends, once everybody is a friend (FriendBook_ShowPicture, FriendPicture_Build) | friends_page, look_friends_picture |
| lessons_page | The book of lessons for the kind of weapon the leader wears (window 17, WeaponBook_*): 20 of them; two flags each say hidden, open or done | field, look_lessons |
| party_choice | Who comes along (window 13, "List of Friends"): the rules without the page | look_party, party_page |
| party_page | The page "List of Friends" (window 13, PartyList_Step): the four places of the party at the left, the friends in the middle, the one under the cursor at the right | field, look_party |

### Menus: how the original draws them

| File | What it is for | Used by |
|---|---|---|
| look | What a page of the menus looks like in the game: moving pictures of its own packs, in the places the disc gives them (docs/widgets.md and menu.md of the decomp) | ability_page, again, big_page, box_page, combo_page, commands_page and 48 more |
| hand_trail | The thin dark streak behind the hand of the menus (HandTrail_Update) | look, flat |
| look_menu | The menu while walking: ground with the light of the hour, clock, the entries, the party (PauseMenu_FillList, MenuPersonCard_Write) | ailment_sign, look, look_items, look_lines, look_links, look_status and 4 more |
| look_status | Values, what is worn, the combo of one of the party (MenuStatusValues_Write, MenuStatusWorn_Load, MenuStatusMoves_Write) | look_ability, look_combo, look_commands, look_volty, look_whom, status_page |
| look_combo | Attacks to choose from at the left, the combo at the right, what the attack does above it (MenuMovesList_Write) | combo_page, look_companion |
| look_ability | The leader's abilities with five marks for their level (MenuAbilityList_WriteLine) | ability_page |
| look_commands | The box of the commands, grown over the page (MenuStatusCommands_Write) | commands_page |
| look_volty | The box of the volty attacks with what the attack does above it (MenuStatusVolty_Write, MenuMoveNote_Set) | volty_page |
| look_items | What the leader carries: tabs, a list on green paper, the important things on red (MenuItemList_WriteLine, MenuItems_Write) | items_page |
| look_whom | The party over the list of things: on whom it is used (MenuItemHeal_Write); beside the card the four values when the thing raises one (MenuItemRaise_Write) | whom_page |
| look_many | The label with a number beside the line of the list (HowMany_Write) | how_many |
| look_ask | A question over a page: the brown paper with the face | question |
| look_box | The list of a shelf, of the library, of the phonograph, or of what can be handed over, and the box with the words below it (BoxList_Build, BoxList_Write, BoxList_WriteExtra, BoxHelp_Write) | box_page |
| look_swap | The page for things found with a full bag: headline, new things, own things, explanation (GotSwap_MakePage, GotSwap_BuildNew, GotSwap_WriteNew, GotSwap_BuildOwn, GotSwap_WriteOwnLine) | swap_page |
| look_exchange | Won things and the bag beside each other over the fight that is out of focus (WonDiscard_Draw, BagDiscard_Draw, DiscardNote_Build, DiscardList_SetActive) | exchange_page |
| look_job | The list of the guild's jobs and the sheet of one of them, over the room (JobList_Write, JobList_WriteLine, JobDetail_Write) | job_page |
| look_note | The strip of a short notice, its words in the middle (BoxNote_Write) | note |
| look_big | The sheet with a large picture (ItemPicture_Build, ItemPicture_Update): the picture fades in within eight rounds | big_page |
| look_lines | A page of ours in the manner of the game: one sheet of paper, a caption, lines with what they are set to at the right | look_controls, page |
| look_links | The cross of the four buttons, below it the link on the one pointed at, and the list to choose from (MenuLinkCross_Write, MenuLinkShape_Write, MenuLinkList_Write) | links_page, look_big |
| look_friends | The book of friends (FriendBook_WriteList, FriendPortrait_Write, FriendCard_Write) | friends_page |
| look_shop | Buying and selling over the room (ShopList_WriteLine, ShopValues_Write, ShopPlaces_Write) | look_forge, shop_page |
| look_save | The places for saved games (SaveText_Write, SaveList_WriteLine): four of them seen at once | again, save_page |
| look_map | What the map looks like: its paper, the covers over regions one has not seen, the marks, the plate with a name (MenuMap_Build, TravelMap_MakePlaces, FloorMap_Build) | map |
| look_make_room | The four of the party, the card of the one at the hand, and the card of the one who comes (PartyPlaces_Write, PartyCard_Write, PartySide_Build, PartyPlate_Write) | make_room_page |
| letters | The game's own letters (tools/export_screens.py): 32 dots each, their widths, and a font of them for everything that is written with labels | flat, page, speech |
| look_controls | The page of the buttons: the sheet of the settings, with the small signs of L1 and R1 beside its caption | controls |
| look_friends_picture | Three upright sheets beside one another fill the picture (FriendPicture_WaitLoad), under a dark sheet that comes and goes | friends_picture |
| look_goes | Closed pages slide out before they are gone, and whether one still does (Widget_LeaveWith, Window_Update) | page, people |
| look_lessons | The sheet with the lessons (WeaponBook_Build, WeaponBook_Write, WeaponBook_WriteLine) | lessons_page |
| look_party | Who comes along, as the game draws it (window 13, PartyList_MakePage) | party_page |
| look_party_card | The card of one person beside the four places of the party: face, name, HP, level, values, ability | look_make_room, look_party |
| look_read | The page of a book or a letter and its arrows (MenuReader_Write) | look_friends_picture, read_page |
| look_reels | The four reels and the plate for a win (Reels_Build, Reels_ShowSign, ReelsWin_Build) | reels_page |

### Input and sound

| File | What it is for | Used by |
|---|---|---|
| pad | Buttons and sticks by the names of the original's controller, whatever the player has in hand: any controller, keyboard | `godot/main`, big_page, controls, field, how_many, items_page and 11 more |
| screen | How the picture lies in the window: broader than 4:3 shows more at both sides, narrower has black above and below | field, title |
| sound_guard | Keeps Godot from ending without a word when the loudness of a player changes | settings |
| sound | Music, voices and noises | calls, clock, fight_orders, fight_show, figure_noises, message and 6 more |

## godot/

| File | What it is for |
|---|---|
| `bridge.gd` | Draws what the running game shows: room, camera, and everybody in the pose the game worked out |
| `catalog.gd` | Takes a small picture of every figure and every room for tools/make_catalog.py: catalog=FOLDER, optional only=persons/1083,rooms/a3 |
| `coats.gd` | What the console draws over a mesh again: fur, shine and second pictures, and pictures that mirror what is around (vector program 0, codes c to 2c; vu1-meshes.md of radiata-decomp, section 8) |
| `effect.gd` | The particles of one carrier (halo of a lamp, fire, dust, a spell) as the running game hands them over: packet RDP1 in tools/bridge.py |
| `flare.gd` | Lens flare, as the game draws it (f_001dbbe0 in radiata-decomp): discs, rings and a star on the line from the light through the middle of the picture, added to it |
| `flat.gd` | Text, bars and menu pictures, flat over everything else, as the game draws them (docs/bridge.md, "Text and menus") |
| `glow.gd` | The soft glow over the whole picture, step by step like the game: the picture at 256 x 256, less a colour, doubled; halved again and again |
| `port/home.gd` | Where `data/` and `mods/` lie: beside `godot/`, or beside the finished program ([package.md](package.md)) |
| `main.gd` | The start: reads what stands behind `--` and begins the port (`title`, `walk=ROOM`), the bridge, the catalogue or a test |
| `models.gd` | Puts changed and new meshes of a mod into a figure or a room (docs/modding.md) |
| `mods.gd` | Reads the folders in mods/ |
| `mosaic.gd` | The picture in coarse blocks, as the game shows it while something clouds the player's sight (f_00306080 in radiata-decomp): a copy of the picture, 512 x 512, whose places lose their lowest bits |
| `person.gd` | One figure out of data/persons/<disc file>: 1083 is Jack, 1084 Ganz |
| `room.gd` | One room out of data/rooms/<id>, with the mods on top |
| `seats.gd` | What has a camera of its own, over the finished picture of the room: the black bars of a cutscene and the large figures of those who speak (docs/bridge.md, "Views of their own") |
| `shade.gd` | Shadows of figures |
| `trail.gd` | The trail of a spell or a weapon (f_003144e0 in radiata-decomp): a band between the places its two edges have been at, the newest strongest |
| `port/particles.gdshaderinc` | Particles of one source, worked out from what each was born with (docs/particles.md, docs/vu1-particles.md of radiata-decomp) |
| `port/particles_add.gdshader` | Particles, blended this way: add (see particles.gdshaderinc) |
| `port/particles_mix.gdshader` | Particles, blended this way: mix (see particles.gdshaderinc) |
| `port/particles_sub.gdshader` | Particles, blended this way: sub (see particles.gdshaderinc) |
| `over.gdshaderinc` | Opacity above 1. The console mixes with (colour - behind) x a + behind, and a goes from 0 to 255 / 128 |
| `room.gdshader` | The PS2 look: picture x painted light x 2, worked out in screen colours, no lamps |
| `room_clear.gdshader` | The same for what is see-through |
| `room_dark.gdshader` | Painted shadows: subtracted from what is behind them |
| `room_lift.gdshader` | Brightens what is behind it by its alpha (PS2 blend 49: glow on lava and water) |
| `room_light.gdshader` | Light: added to what is behind it |
| `shade.gdshader` | The body that throws a figure's shadow, seen from above, every corner moved along the light to the height of the map (shade.gd) |
| `surface.gdshaderinc` | How surfaces are drawn: what all of them share |

`bridge.gd`, `effect.gd`, `trail.gd`, `flare.gd`, `glow.gd`, `mosaic.gd`, `flat.gd` and `seats.gd` belong to the bridge ([bridge.md](bridge.md)); the port uses `room.gd`, `person.gd`, `mods.gd`, `models.gd`, `coats.gd`, `shade.gd` and the shaders.

## tools/

Each says at its top what it writes and what it needs; what the files of `data/` hold stands in [data.md](data.md). Nearly all are called by `SETUP.cmd`.

### Making `data/`

| File | What it is for |
|---|---|
| `export_angles.py` | How wide the cameras of the rooms see: the angle in each camera object (piece RMAC of the model file, first number) |
| `export_axes.py` | Movements that set a part one axis at a time (kinds 10 to 15 of a track: place, turn as three angles, size), for every set in OUT/moves |
| `export_battle.py` | Everything the port needs for fights as data (docs/battle-plan.md, step 1) |
| `export_beside_moves.py` | The scripts that stand beside the movements of people and figures outside of fights: the noises of their work, sparks, the shaking of the controller, a jump in the time |
| `export_blasts.py` | When a volty attack strikes: data/battle/moves/F_4_N.json, the scripts beside the movements of kind 4 (Fight_LoadMotions) |
| `export_blend_moves.py` | When the colours of a figure's pictures go over into others by its movements: armour that glows and fades, wood that burns down. data/blend_moves.json {own: figure -> [length, {node |
| `export_blends.py` | data/blends.json + data/blends/*.png: pictures of figures whose colours can go over into others (blended palettes; Mesh_MakePictureMotions, PaletteBlend_Write of the game) |
| `export_body_bits.py` | data/scripts/body_bits.json: number of a person, creature or thing -> number of the clothes -> [bits of the body |
| `export_busts.py` | data/scripts/busts.json: the live pictures of those who speak (14.0, 14.1 of the texts; TalkPortrait_* of the game) |
| `export_calls.py` | data/flat/calls.json, calls_2c_2.png: the frame round the live picture of somebody who calls out in a fight (MessageMarks_ShowFrame), and "eyes" |
| `export_clothes_bodies.py` | How much room somebody takes in clothes whose figure has another shape than the first |
| `export_clear_air.py` | Parts of rooms and people on which the fog of the room never lies: sky, stars, clouds |
| `export_camera_ways.py` | The flights that cameras of a room have of their own and that a script can let run (command 53 (hex), camera_motion): data/friends/camera_ways.json, {room: {node: track as in motion.json |
| `export_command_names.py` | What the menu in a fight says of the leader's commands |
| `export_command_notes.py` | The short line with which the menu in a fight explains a command: data/battle/command_notes.json number of the command -> what is said of it |
| `export_commands.py` | The leader's commands as data: data/battle/commands.json number -> cost of the gauge, whom it is about |
| `export_effects.py` | Every picture on the disc, each once: particles (halos, fire, dust, sparks, spells) and trails may show any of them, also one that belongs to a figure |
| `export_face_films.py` | data/face_films.json + data/textures/*.png: lids and mouths of figures that are films of pictures instead of moved corners (most animals and beasts) |
| `export_facing.py` | What the entries of the scene tree say about the camera (+1c of an entry becomes +6c of the object, Models_CullAll 001f3da0, Object_FaceCamera) |
| `export_fight_scenes.py` | The scene scripts that run beside a fight (file 187 of the disc), into a new file: OUT/battle/scenes.json number of the scene (command 16; 0 is taken for 1) -> script -> {"": its words, "text" |
| `export_fight_show.py` | What is seen of a fight besides rooms and people: battle/held.json weapon or shield -> [figure, figure, name of the part of the body it is hung on] |
| `export_fight_walls.py` | Walls that vanish before the camera in a fight |
| `export_fight_zoom.py` | The mask through which the room shows at the start of a fight |
| `export_fighter_feet.py` | How creatures stand on the ground: whether they make steps, the kind of their shoes, whether they are silent |
| `export_flares.py` | Lens flares of the rooms 186 and 187: place, colour, discs, rings, rays |
| `export_figure_films.py` | Pictures on figures that are films and are moved by the figure's movements: the little men over somebody confused, a writhing picture on a monster |
| `export_figure_orders.py` | What the figures of a fight (missiles, lights, helpers, clouds) order besides flying: noises (75), their end (76), shaking of the camera (57, 58) and of the room (4a) |
| `export_figure_sparks.py` | What the movements of people and creatures say about the particles of their own bodies |
| `export_friends.py` | The two orders of the book of friends for the port: data/scripts/friends_order.json person -> [place in the fixed order (FriendBook_OrderTable), place inside his group (record +57)] |
| `export_hair.py` | Hair and cloth of the figures (skirts, cloaks, tassels, ears, tails) |
| `export_hangs.py` | What the parts of a figure hang on while a movement runs (kinds 25 and 26 of a track: a hat goes from the head to the hand and onto the table), for every set in DATA/moves |
| `export_kept_figures.py` | Figures a fighter keeps beside him from the beginning of a fight and sends later: the four swords of Nyx. Which part each hangs at, how fast it follows, and what each movement does with it |
| `export_known.py` | data/battle/known.json: the commands every fighter knows, {number of his file of attacks: word of bits} |
| `export_laid_moves.py` | The movements that belong to a figure itself (part 6 of a person's file): wandering pictures, glows, rings that turn |
| `export_lamps.py` | What the shadows of figures need (docs/light.md of radiata-decomp): OUT/lamps.json room -> its lamps |
| `export_lessons.py` | data/scripts/lessons.json: what the book of lessons of window 17 says, from the texts of script 3 of scene 800 |
| `export_link_figures.py` | The helper figures of the links: the arrow (108a hex), the wave of power (108d) and the whirl (108e) |
| `export_magic_points.py` | Where on a staff its magic comes out |
| `export_maps.py` | The three maps of the original (world, towns, buildings with floors), beside their pictures in data/flat (export_screens.py): data/scripts/maps.json {world |
| `export_marks_more.py` | What the movements of the figures that only show something say about their particles and sliding pictures |
| `export_menu.py` | The texts of the menu, of the page for saving and of the title for the port |
| `export_menu_more.py` | The rest the pages of the menu need: data/scripts/menu_more.json rank number of a thing -> its place in the order SELECT sorts by |
| `export_miracles.py` | What the miracles of priests do once they are let go |
| `export_miracle_names.py` | Which name the title of each miracle shows |
| `export_missile_leaves.py` | What the script beside a movement still says about the missile it has sent: how it goes when the movement is left, and what it is told later |
| `export_mark_seen.py` | Which meshes of the figures of attacks, films and signs are seen though no movement names them; runs behind the exports that write those |
| `export_looks.py` | Colours and laid-over movements of the figures attacks send off, leave behind and show |
| `export_missiles.py` | What attacks send off: arrows, thrown things, magic balls, bursts |
| `export_more_moves.py` | The sets of movements that scripts of scenes, rooms and people order and that are not among the exported ones yet: OUT/moves/1083_5_94.json. export_people.py makes them all |
| `export_motion_more.py` | What moves in rooms beside their motion.json: things with Japanese names, and how many particles a source gives a second (track "rate") |
| `export_move_hair.py` | How strictly hair and cloth follow a movement while it plays (kinds 279 and 280 of a track, Motion_SetValues 002203f0), for every set of movements in OUT/moves |
| `export_move_numbers.py` | The numbers movements hold for scripts (kinds 28 and 29 of a track; "is the hand at the cup yet?"), for every set of movements in OUT/moves |
| `export_movies.py` | The films inside scenes (command 7c) from your own disc, picture and sound, as the port plays them: FOLDER/N.ogv and FOLDER/long.json |
| `export_moving_pictures.py` | Pictures in rooms that slide in whole texels or change like a film |
| `export_names.py` | data/names.json: number of a figure -> the name of the person |
| `export_order.py` | In what order the see-through parts of rooms and figures are drawn (Mesh_ChooseLayer 0020b060, Mesh_Sphere 0020af40, Models_CullAll 001f3da0) |
| `export_own.py` | Movements that belong to the figure itself: wings that shimmer, water that runs over a body, rings that turn |
| `export_own_effects.py` | What fighters start on themselves, without a hit, a thing or a command: effects of source 14 (command d5 of the story language), and the lasting look that goes with them |
| `export_feet_off.py` | Fighters whose feet leave no prints and make no sound for a while (command 37 of kind ff): only the arms of the Trap Octopus, from when one is thrown down until it rises |
| `export_beside_fights.py` | What the scripts of fighters order beside a fight: how the poses behind it repeat and their faces, what is gone from a hand once a movement is left, who hides now and then |
| `export_own_glides.py` | Fighters who are moved by the script beside one of their own movements (command 30 without another actor and with a speed): only the head of the Trap Octopus, which sinks while it guards |
| `export_part_slides.py` | Parts of figures whose picture slides or of whose colour a movement changes one axis only |
| `export_particle_lamps.py` | Lamps on smoke, dust and leaves (Particles_SetLight 00201a70 and Lights_ForObject 001e55b0 of the original; docs/light.md and vu1-particles.md of radiata-decomp): OUT/particle_lamps.json colours |
| `export_particle_meshes.py` | The meshes particles are born on (sources of shape 11; Emitter_Emit 001f9220): OUT/particle_meshes.json room or f_FIGURE -> node of the mesh -> {place, up: as in particles/*.json, pieces |
| `export_particles.py` | Fire, smoke, dust, halos, falling leaves: every source of particles in the rooms and figures of the disc |
| `export_parts.py` | Parts of people that are only there for a while: the healing stone and star of a mage, food in a hand, wings. battle/parts.json {first |
| `export_parts_story.py` | The same for effects that scenes and rooms bring as somebody (persons 4001 to 4999): flashes, smoke, rings of light. Also what is hidden from the start and what is hidden with the part it hangs on |
| `export_parts_own.py` | Parts that come and go in the movements of a figure's own file (DATA/moves/FILE.json), which export_parts.py leaves out: the wings of a beetle that flies up (kinds 22 to 24 of a track) |
| `export_pause_word.py` | The word PAUSE four times side by side, 128 dots each, into data/flat/sign_pause.png (Time_DrawStandstill 002c4710) |
| `export_people.py` | Scripts and daily plans of the people, straight from the image of the disc |
| `export_person.py` | Turns figures (people, creatures, things they hold) into files Godot and Blender open |
| `export_place_tilts.py` | Numbered places of rooms that are not level: the file has three angles for each (Room_GetPlace 002735b0), walk.json only the one round the upright axis |
| `export_plates.py` | Whose name stands over a page of speech when it is not simply the speaker's: data/scripts/plates.json {file below data: [[keys that lead to the line .., page, name]]} |
| `export_rewards.py` | What the port needs when a fight is over (docs/rewards.md of radiata-decomp), into data/battle/ rewards.json curves of experience, growth of every person by level, limits of practice |
| `export_room.py` | Turns rooms of the unpacked disc into files Godot and Blender open |
| `export_room_lights.py` | Which lamps of a room light which of its things, and which meshes of people |
| `export_carried_lamps.py` | Lamps that stand in the files of figures, what movements say about them, and the meshes only they reach: data/carried_lamps.json |
| `export_room_texts.py` | What the scripts of the rooms say (signs, locked doors, somebody in passing): piece 6 of each room's file. data/scripts/room_texts/1f5.json: {line: [speakers, pages]} as in the files of the scenes |
| `export_room_values.py` | What the own movement of a room changes beside places, turns, sizes and colours (export_walk.py) |
| `export_room_shapes.py` | Things of rooms that change their shape: how far each corner moves, and the tracks that say when |
| `export_surface_more.py` | How far pictures have slid at first, pictures that slide by the way to the camera, triangles of one colour |
| `census.py` | Counts every field of the models in all rooms and figures and prints which values occur |
| `export_scene_pictures.py` | What story scenes put over their picture: data/flat/scene_KIND_NUMBER.png pictures scripts load (command 60) |
| `export_screens.py` | What the screens over the picture are made of, into data/flat/ (widgets.md, texts.md and drawing.md of radiata-decomp) |
| `export_seen_ground.py` | Rooms whose seen ground is not where one walks |
| `export_shape_sizes.py` | How large the striking shapes of missiles, blasts and lights are while their movements play, and which movements those are |
| `export_sheets.py` | The paper of the menus in its right colours, into data/flat/: sheet_1f_2c_2.png and so on, one for each paper_*.png that export_screens.py made |
| `export_shoes.py` | data/scripts/shoes.json: person -> number of his clothes -> [makes steps, kind of shoe, silent], only for people whose steps are not the same in all their clothes |
| `export_shown.py` | The figures an attack only shows: the glow in a hand while a spell is made, circles on the ground, clouds, falling stones |
| `export_signs.py` | The figures that show something at a fighter: his ailment, healing, the flash of a just guard, a full gauge, and all of a link |
| `export_sound.py` | Turns the game's music, voices and noises into OGG files Godot plays (docs/sound.md and docs/music-format.md of radiata-decomp explain both formats) |
| `export_sound_borrowed.py` | Noises of the set that is always there which play on instruments of the room's set |
| `export_sound_limits.py` | How many noises of one kind sound at once |
| `export_sound_swells.py` | The noises whose volume or pitch moves while a note sounds (steps that swell, wind, creaking) |
| `export_speech_mark.py` | data/flat/speech.json, speech_2c_0.png: the white corner that says "a button goes on" below what is spoken (MessageMarks_SetHand, animation 2 of picture pack 2), the clouds of answers and their bubbles (animations 3 and 4) |
| `export_spells.py` | The big spells of staffs and the miracles of priests |
| `export_sub_pictures.py` | Surfaces in rooms that show what a second camera sees: panes with drifting leaves in the castle, and one mirror |
| `export_switched.py` | Parts of rooms and people that are not to be seen at first |
| `export_text_marks.py` | data/scripts/text_marks.json: marks inside the texts that scripts wait for (text command 6, MessageCmd_Note; wait 4 with a number); text_firm.json: where the button does not hurry a text; text_answers.json: how many lines each answer of a question has |
| `export_title.py` | The title of the game, into data/title/: its room (3de) with movement and pictures, and the firm's name before it |
| `export_trade.py` | Prices, books, abilities and links for the port's shops and menu: data/scripts/trade.json things number -> [price, what one gets for it, its word |
| `export_trails.py` | The bands that blades and tails of missiles draw behind them (command 37) |
| `export_treads.py` | What feet leave on the ground (figure 4014, file 2010 of the disc): prints, ripples, splashes, the ring round who stands in water, and fragments; the flash of a kick (4013, file 2009) |
| `export_turning.py` | How fast a figure turns at its own speed, and from which angle on it stops for it |
| `export_used_things.py` | Things used in a fight as data: data/battle/used_things.json attacks number of the thing -> the attack its helper or the thrown thing makes |
| `export_usual_moves.py` | The usual movements of other clothes |
| `export_voice_places.py` | How much of the sound processor's memory a voice takes: it keeps single voices in four places of 64 KB, a longer one takes two or three beside each other (DiscVoice_ChooseSlot, DiscVoice_SlotsNeeded) |
| `export_voices_japan.py` | The Japanese voices from a Japanese disc, in a folder beside the English ones; lines, shouts, volty attacks and the cries in the sets of noises. `VOICES.cmd` starts it alone |
| `export_volty_films.py` | What the films of the volty attacks need beside the scripts export_people.py and export_blasts.py have written: data/battle/films.json with films "PERSON_NUMBER" -> {figure |
| `export_walk.py` | What walking needs beside the pictures, out of the unpacked disc |
| `export_warps.py` | What bends the picture behind it, and what the movement of its room changes in it |
| `export_wild.py` | What wild creatures, guards and things outside need, straight from the image of the disc; run it after export_people.py |
| `export_windows.py` | data/scripts/windows.json: the words of the windows of the story by number: "Obtained", "added to Friend List", the lines about money and things given |
| `export_wind_tubes.py` | Winds in a tube, which four things of scenes and volty films carry |
| `export_women.py` | Which people of the game are women: data/friends/women.json, a list of their numbers |
| `pack_moves.py` | The movements of data/moves once more in a form the port reads in a moment: data/moves_packed/NAME.moves (port/moves.gd) |
| `unpack_disc.py` | Unpacks rooms, figures and effects of your own disc into a folder, for all others |

### `game_files/`: the packed files of the disc

They come from the work on the original program (radiata-decomp) and know the files by the game's own numbers. `disc.py` here is another one than `tools/disc.py`: whoever needs it puts this folder first in the path.

| File | What it is for |
|---|---|
| `disc.py` | What is where on the disc, and every packed file taken apart down to its pieces; opens the scrambled ones too |
| `disc_key.py` | The key of the scrambled files, worked out from the player's own disc and kept in `data/disc_key.bin`; [data.md](data.md), "The key" |
| `rs.py` | Bytes of the start program by their address in the console, read from the disc image |
| `texts.py` | Everything people say and every text of the menus: letters, commands inside a text, changing one line |
| `music.py` | Unpacks the game's music |
| `sounds.py` | What is in a piece of music or a set of sounds; samples as WAV |
| `storyscript.py` | The scripts of the story in words |
| `shops.py` | Who sells what, for how much, and how that changes with the story |

### Shared by the others

| File | What it is for |
|---|---|
| `batch.py` | Writes batches of a mesh the way the disc holds them (docs/formats.md, Mesh): the way back from roomfile.batches() |
| `disc.py` | Reads what the unpacker of the disc left out: a figure's file holds one container ("Kods") per outfit, one behind the other, and only the first is in the extracted folder. outfits |
| `engine_model.py` | Models of mods for the engine's own picture: MOD/engine/*.rmp, read by player_models.cpp in the engine. originals(b) every batch of a graphics file |
| `flat.py` | Text, bars and menu pictures of the running game: the drawing layers of one object (type 157cf0), read out of its memory (docs/bridge.md, "Text and menus") |
| `layers.py` | What the console draws over a mesh again: fur, shine, second pictures; and pictures that mirror what is around (vu1-meshes.md of radiata-decomp, section 8) |
| `missile_ends.py` | What ends a missile, how it ends and how it turns, read from the figure's own script |
| `missile_rows.py` | What the pattern reader of export_missiles.py cannot see in a script that sends figures off: whom its variables name, at which level of a big spell a figure is sent, and where it is put |
| `named_check.py` | Is everything there that something names? Goes through all scripts, doors and tables of data/ and lists what is missing |
| `keep_fog.py` | Rooms of a newer export with the fog marks of an older one, for a few rooms that are converted anew while their neighbours stay |
| `make_button_signs.py` | Draws our own small signs of buttons into godot/port/pictures/button_signs.png and skip_signs.png; nothing in them is from the disc |
| `noises.py` | The game's noises (steps, doors, weapons, water): little scores played on the instruments of a sound set |
| `roomfile.py` | Reads the graphics of a room from an extracted disc: RMAC / FPS_ files (docs/formats.md) |
| `rooms.py` | Room number <-> folder of the unpacked disc (kods/NNNN_...) |
| `told.py` | What the exporters share: how many workers they take, that they stop at an option they do not know, and one line about what of the disc they pass over |

### Lists, models, reports

| File | What it is for |
|---|---|
| `blender_mod.py` | Change a figure or a room in Blender and save it as a mod (docs/modding.md) |
| `blows_flights.py` | Every flight of a body in the recordings of fights, as a list for blows_check.gd |
| `blows_walls.py` | How deep the original's fighters stand in walls and in each other, in every recording run/*.fr that has its json with the room |
| `bridge.py` | Sends what a saved state of the running original shows to Godot, as the running game does it |
| `check_setup.py` | Looks whether everything SETUP.cmd needs is there, before anything is converted, and says in plain words what is missing |
| `unread.py` | Which functions of the original have a verdict, are only named, or are in neither: docs/unread.md. With further files of verdicts behind it only the counts |
| `orders_count.py` | Every order beside the movements of fights, with its bits or, for conditions, variables, noises and strikes, what it asks for: how often it occurs, and whether the port acts on it, says why not, or reads over it |
| `coverage.py` | What of the numbers in the original's scripts this port acts on |
| `engine_convert.py` | Models of mods made ready for the picture of the running original |
| `hunt_starts.py` | Points of the story for godot/port/hunt.gd to start from |
| `item_list.py` | data/items.txt and data/shops.txt: all things with prices, and what every shop sells, in the form in which mods change them (docs/modding.md, "Things and shops") |
| `killed_saves.py` | Ends a program that saves, at any moment, and looks whether a saved game was lost |
| `make_catalog.py` | A page with a picture, the number and the name of every figure and room: data/catalog/index.html Makes only the pictures that are missing; `new` makes all of them again |
| `make_example_hat.py` | Writes mods/off-example-hat: a party hat for Jack |
| `make_example_mod.py` | Gives the example mod red bed linen: recolours YOUR converted picture of Jack's bed |
| `make_icon.py` | Draws the icon of the finished program, godot/port/pictures/program.ico |
| `make_program.py` | Makes the finished program: a folder with Radiata.exe that needs no Godot; the data stays outside (package.md) |
| `engine_licenses.gd` | Writes down the licences of Godot and of what is built into it, for the folder of the finished program |
| `stamp_data.py` | Writes the form of the data into data/form.json, so that the finished program can tell data that is too old |
| `compare_chapters.py` | Is everybody where the original's scripts want him at any point of the story, do the doors lead where they should, do the sellers carry what they should? Reads the scripts by itself and compares with what `day_film` (order `chapter`) has written |
| `music_list.py` | Writes data/music.txt: every piece of the game's music, how long it is, where it repeats, and in which rooms the story scripts start it |
| `smooth_figure.py` | Rounds a figure of the game by program, as a mod |
| `sweep_report.py` | What godot/port/sweep_check.gd found, as a list to read |
| `text_list.py` | Writes data/texts.txt: every line people say and every text of the menus, in the form that mods/<mod>/texts/*.txt has |

## Tests

Nothing here is part of the game. How to run them, and what each proves: [checks.md](checks.md).

### godot/port/: the checks

| File | What it looks at |
|---|---|
| after_over_check | Game over, and on from a saved game |
| after_fight_check | Has everybody in the room he comes back to after a fight been read while the result was up, also when an hour has begun meanwhile? |
| title_again_check | Lost and left fights back to the title and on again, with real keys, over and over |
| after_pose_check | Poses after a fight repeat and change the face, food goes from the hand of who is struck, Zerotone and Skypulsar hide and come out (pose.gd, parts.gd, cloak.gd) |
| ailments_check | What hits and things do to somebody for a time: ailments, death at once, Last Resort, critical hits, and what a hit of a volty attack leaves out |
| air_check | Colour and fog of rooms beside those of saved moments of the real game |
| answers_check | Every question of the disc: as many answers as the original counts, the pen before the first line of the chosen one, and the script hears that one |
| ask_check | Where the hand begins and stops in a question of window 9, and in the choice of a talk after it |
| auto_check | The autosave (auto.gd), without pictures |
| back_check | The room Jack comes back to after a fight: always the one the fight began in, whatever a script had noted before (command 1c; Fight_Enter 002c3700, step 2), even in a saved game |
| bag_check | A full bag and one more thing found: a won thing changes places with an own one, and nothing else in the bag may change |
| bands_check | The bands six missiles draw behind them: how many, from when, how solid, and whether the hit takes them away |
| beaten_check | Somebody with a battle script is beaten in the middle of something, at four moments, and the fight has to come to its end |
| behind_doors_check | Every door is gone through once in a new game at noon: the right room and place, ground under him, room to walk |
| beside_check | Does with the port what a recording did with the original, to lay both beside each other |
| blows_check | Flights of the original (tools/blows_flights.py makes the list from recordings) against throw.gd: speed and place record by record |
| blows_long | Long fights without a player, watched round by round for what a body must never do |
| bosses_check | Fights against bosses with rules of their own: the Archdemon, whom nobody can hit, and the Trap Octopus, whose arms come back |
| both_buttons_check | Circle and cross in the same round count as circle, in both orders |
| box_check | The pages of window 7 in all their kinds, with many things, with one and with none, and window 24, which hands over what lies in chests: notes one after another, then the page for what has no room |
| boxes_check | Do two figures touch, and where do missiles begin: the box tests of shape_tree.gd against the original's sums written out number by number, the guard |
| brain_check | The battle scripts against a recording of the original |
| bump_check | Lets Jack walk straight at somebody who stands: he must not get into them, and must get past when he walks at an angle |
| by_hand_check | Everything where the game waits for the player, with real presses of controller, stick and keyboard |
| by_hand_more_check | The same for a saved game, a damaged one, the mouse on the title, volty attacks and things on everybody |
| by_hand_pages_check | The same for the pages of every day: menu, shops, "Equip?" after buying, smiths, jobs, map, beds |
| calls_check | What is called out in a fight |
| camera_check | The walking camera in all rooms, measured |
| carried_check | Is what people hold and wear really there to be seen: every weapon in fights, rooms, volty doubles and live pictures, and the parts of all bodies |
| chain_run_check | A chain of scenes beside the main story, on foot out of a saved game: does the usual game come to set its flags? |
| check | Walks like a recording of the real game and says how far off it is |
| chests_back_check | Emptied chests, and all else that scripts move, seen again after each way back into the room; `ways=duel` for one way, `pictures=FOLDER` to look at them |
| chests_check | Every chest is kicked open once: what comes out, and that it stays open and empty |
| finds_check | Everything hidden in crates, trees and pots is kicked out once |
| closet_check | Room 209: from every place of the closet one gets out with stick and button alone |
| clouds_check | The clouds of answers: places against the original's table, order, colours, choosing with controller, stick, keyboard and mouse, whether every question of the disc fits; with a folder pictures of them |
| coats_check | Fur, shine and second pictures (PortCoats) |
| come_back_check | Where Jack stands when a scene or the end of a fight brings him into a room (command 1c Cmd1c_Return 002ca520, Room_Start 00274430, Field_AfterFight 00384b90, People_NewDay 00383720) |
| controls_check | Every page by keys, by a controller and by the mouse alone |
| dark_check | Does it get bright again? |
| day_after_check | The story goes on after a fight in the same room |
| day_check | Lets the people live in many rooms, without pictures, and looks for scripts that hang and people who get lost |
| day_film | A day in town as sheets of moving pictures, to look for what is not there |
| day_marks_check | The marks in the scripts of day plans (kind 2, a share of this part of the day) |
| door_check | Puts Jack in front of every door with a script of its own, presses the button for it and waits until he has gone through |
| door_rules_check | Doors with conditions: for each of them every condition is made to hold and not to hold, in all combinations, and the door has to lead where the first entry whose conditions all hold says |
| end_check | The end of both sides |
| ends_check | Fights with creatures, played to their end and back into the room |
| even_check | Does Jack glide evenly over the picture when more pictures are drawn than there are rounds? |
| evening_check | How much memory a long evening takes: the same round of rooms, fights, scenes and pages again and again, or every room once |
| film_pace_check | Whether films run evenly, read ahead and not, and to their last picture and sound |
| extras_check | What the playtest has added, by the buttons themselves, in played fights without pictures |
| face_clothes_check | Rules about heads and faces outside of fights: every figure has its own table |
| fade_check | Do fades from a colour begin at the full colour, do corners begin later where a scene says so, and does a film lie where it should? |
| feet_check | Does anybody float over the ground or sink into it? |
| feet_off_check | The feet of the arms of the Trap Octopus are off once one has been thrown down and on again while it rises |
| few_threads_check | Reading ahead on a computer with few threads does not stand still |
| fight_after_check | What is under way when a fight is decided |
| fight_ahead_check | What a fight and a scene need is read and built before their round |
| fight_bars_check | The bars of a fight and the strip with the name of an action, in a played fight of five |
| fight_check | The numbers of fighters against those of saved fights of the original |
| fight_end_check | The rules that end a fight, asked one by one, and running away |
| fight_faces_check | Faces in a fight against recordings of the original |
| fight_floor_check | The floor of a fight (people.gd bare_for_fight) |
| fight_look_check | The menu in a fight as it is drawn, in a real fight |
| fight_menu_check | The menu in a fight, by its own buttons, in a fight without pictures |
| fight_orders_check | What movements order besides blows (fight_orders.gd, figure_noises.gd) |
| fight_pairs_check | Scenes that order a fight, with one behind it: both come, and the autosave from before leads through the same |
| fight_pause_check | The big menu in the middle of a played fight, by its buttons |
| fight_press_check | The menu of a fight in a played one, by the button itself |
| fight_falls_check | Falls without a blow, throws when a link breaks, flyers who are held still, and who loses whom from sight |
| fight_film | Fights as sheets of moving pictures: links, their page, ailments, things, guards, spells, a lost fight; to look for what is not there or stays behind |
| fight_rules_check | Rules of fights that are read out of the original, one by one, in a real room without figures |
| fight_sounds_check | The noises a fight orders itself, beside those of its movements: how loud, from where, and when none |
| fight_walls_check | Walls that vanish before the camera of a fight |
| fight_speeds_check | How fast things are used, big spells let go and blows struck, also by the paralyzed |
| fight_walks_check | Walking to a place and to an attack, whom one aims at, the Guard Link, when the next blow may be asked for, the gauge |
| fight_ways_check | Small rules of a fight, one by one, in a real room without figures |
| fights_check | Does a fight begin in every room where somebody can be fought? All creatures of the room are called, one of each kind is met and kicked by Jack until its fight begins |
| figure_films_check | Films on figures that go with their movements (figure_films.gd): every figure of data/orders/figure_films.json plays every movement that names one |
| film_check | Every volty attack with its film, from the button to the end, in a real fight |
| find | For every Nth picture of a recording: which movement at which time gives that pose? |
| flare_check | A part of the lens flare that reaches past what the console can number is left out as a whole; flare.gd belongs to the window beside the running original |
| flight_check | Those who fly, and the walk up before a big spell |
| fog_check | The one switch of the fog: off nothing is changed, on every surface and source has it but those with mark 4 |
| fog_shots | Pictures of rooms with fog and Jack with his shadow, the same chance every time, to lay two copies of the project side by side |
| folders_check | Files of the converted data that are missing, damaged or come from another folder, and files that cannot be written |
| follow_check | Those the scripts lead, walking and striking, against a recording |
| freeze_check | Looks for fights that never end |
| friends_check | Everybody who can be a friend, three at a time, in a real fight beside Jack |
| friends_play_check | Friends and guests in their own scenes and scripts, played with the buttons |
| friends_run_check | Friends who take several days, won as a player wins them: on foot, by the hours, with nights slept |
| friends_talk_check | Talks that give or take something for good, played from their beginning with what a player has and once without it |
| duel_check | Duels after kicks and those agreed in a talk, from the kick to the words behind the fight |
| gait_check | How people get from standing into walking and back, movement by movement, beside the table of the original; and talk, kick, their clock |
| gauge_story_check | Fights of the story that a volty attack of the enemy is meant to end, each from its scene to the end of that scene |
| glow_check | Does everything glow that a room has marked for it (mark 1000 of its entries, facing.json)? Every such room is entered like in the game, then the soft glow is asked what it knows |
| facing_check | Do parts that are seen from their front only show the right side, by the whole matrix with their own second place and turn (rooms 20b and 325), and does a part that moves take its second turn along? `FACING=file` tries another facing.json |
| gone_and_high_check | An order about somebody who has left ends; walking to somebody high up; the smoke of the Box Link by the size of the one hit |
| grab_check | Who takes hold of whom (grab.gd) |
| grab_keys_check | Shakes a holder off with the real keys, in a real field |
| group_check | One group of creatures against the party of a saved run, ordered as often as wanted: who wins, in what time and with how much HP |
| guard_flash_check | The flash behind a guarded hit round by round, the defeated grow black as they fade, one who was freed glides, and fades by a script take their time (guard_flash.gd) |
| guides_check | What the guides of radiata-decomp say of the order of things, asked of the game itself |
| hair_check | Hair and cloth against the original |
| hair_moves_check | How strictly hair and cloth follow a movement, against values read out of the running original |
| hand_trail_check | The streak behind the hand beside what stood in the original's memory |
| hangs_check | What parts hang on while a movement runs, in every movement of data/moves_hangs.json |
| harm_check | Every hit of a recording again by our rules |
| head_check | Turns the heads of a few figures and measures how far the node LOOK really turned |
| head_notes_check | The sign over a head (head_notes.gd): which effect shows which, when it blinks, and that there is one place for all of them |
| heads_check | The leader of the party and the one the player leads: whom story, enemies and pictures mean |
| helpers_check | The helper figures of commands |
| helps_check | Who of the companions can cure what, whether to others, and what scripts do with it; the guard thrown open to lure an enemy; what a script hears of the one it has noted and of the members of its link |
| hidden_sparks_check | A source of particles that a script has hidden gives out nothing, and goes on when it is shown |
| hits_check | Who hears of a hit, and what comes of it (Fighter_TakeHit and what it calls) |
| honest_check | The story played by an honest player |
| hours_check | What goes by the hours played and by the clock |
| hp_check | Can anybody have more HP than his most? With more than 100 percent a companion finds no state in his script of the fight and stands still |
| ill_walk_check | How the ill walk and stand, who drops his orders when his leader is out, burning while a thing is used, and the number of a healing |
| ill_lesson_check | Jarvis' lesson about ailments (500.7) to its end, by a player who works stick and buttons when he is bound and by one who does nothing |
| items_check | Shops, things and the leader's pages without pictures |
| job_check | The page of the guild's jobs: order, marks, sheet, both questions, and Thanos' own script around it |
| job_saves_check | A game closed in the middle of a job of the guild can be gone on with, up to the reward |
| jobs_run_check | One job of the guild from the counter to the report and the reward, on foot, out of a saved game of the story robot |
| joins_check | Who joins or leaves in the middle of a fight, rushes, and guards and vanishing within an attack: riders of beaten mounts, calls for help, the Tsuchinoko, the Metal Tortoise, Aphelion |
| keeper_hours_check | When each of the keepers sells and where, over a whole day in steps of five minutes |
| kept_check | The four swords of Nyx: they hang at his parts, attack 25 sends them, attack 26 swings them, they go when he is beaten; the cloud of a Deathclover that is hit and its ailments, and what an attack still sends in the picture in which a hit breaks it off; with PIC=folder and a window it saves pictures |
| kick_check | Kicks everything that can be kicked in every nth room and counts what then moves; also counts what moves by itself |
| kick_hold_check | What a kick does to Jack himself |
| killed_saves | Saves without end, for the tool of the same name that ends it at any moment |
| known_check | Whether a companion obeys a command he has not learned |
| laid_check | The ring where one saves: its movements are laid over nothing, its stars come and go |
| left_check | Does the program stand it when a game is left at any moment, while other threads are at work? |
| leak_check | Does anything stay behind? Each action is done over and over; after the first times, when all stores are filled, no more objects may be added |
| lens_flare_check | Which rooms have a lamp in the lens, and whether what flare.gd is given is what the file says |
| lens_opening_check | Whether every opening of the lens that a scene orders stays between the two ends the original keeps it in |
| lesson_shows_check | The bars and the noise for "not possible" in the lessons, and how Jack stands there at the beginning |
| lesson_keys_check | The questions of the lesson about links, 513.8, answered as a player does it |
| light_size_check | Lights of healing take the size of whom they stand on, and the flying one leaves one (light_size.gd); who glides into standing in a lesson |
| link_deeds_check | What single links do beyond their formation (link_deeds.gd), each once against one enemy with very many HP. links_check.gd runs it with its own party |
| link_page_check | The page of the four links in a fight |
| link_rules_check | Single rules of the links and of volty attacks, each set up by hand |
| lent_moves_check | Do lent movements fit the body that gets them? |
| link_signs_check | Whom a link gives something has its sign over his head; how high a call is shown |
| links_check | Each of the ten links once, in a recorded fight with four of the party |
| load_check | Can every script be read? One that a change elsewhere has broken is found by nobody until it is used: a check then ends without a word, or runs for ever |
| look_check | The pages of the menu as they are drawn |
| magic_check | Missiles, spells and flyers against a recording of the original and against the rules |
| map_check | Does the map open with its button, know every area of every room, show names and floors, and take one from statue to statue? |
| mark_again_check | Signs, sparks and traces that are taken again: every movement behind every other gives what a new figure gives |
| mark_seen_check | Parts of figures of attacks, films and signs no movement names: they are seen unless the model file, or a movement before, hides them |
| mark_store_check | Figures of spells that are used again are as good as freshly built ones, property by property |
| menu_ways_check | When a button counts in the menus and where the hand begins, one case for each rule; the picture that grows dark between the pages |
| menu_check | The title and the menu, by their own buttons |
| menu_details_check | Small things of the menus as the original has them: noises of the maps, who leaves a full party, the paper of a link, the line of help, empty lists, question marks, the sign for no HP |
| menu_fight_check | In a fight the menu counts what commands have added; a gain of 0 HP is shown; each thing that heals every second shows its own number; a fight without consequences |
| auto_combo_check | The computer leads Jack: he strikes the combo the player has built to its end |
| japan_check | The Japanese voices and their line in the settings, with a small list of its own |
| auto_stand_check | The computer leads Jack: he never stands about for three seconds while he could strike |
| blast_holds_check | When companions use their volty attack by themselves: never while Jack leads the group, else from 30 seconds on |
| menu_in_link_check | The big menu in the middle of a link: every fighter is afterwards as he was |
| midnight_floor_check | A room made anew while he stands on a floor that rises or sinks: he stands on one afterwards and gets away |
| minds_check | How fighters make up their minds, as far as it differs for those the computer leads |
| miracle_check | Every miracle of every priest once, against the rule read from its script and its attack |
| leaves_check | Who is taken away: his message, and what hangs on him |
| queue_check | Orders that wait for the end of a movement, waits for it, and bodies of those who hang on somebody |
| way_missing_check | A way in the room has not leads to its middle |
| missile_leaves_check | The 18 attacks whose fire, beam or arrow goes when the attacker is broken off, and those that have been let go before and fly on |
| looks_check | Have the figures of attacks the colours their makers give them (lightning, slime, the glow of five mages, fire), does the wheel of wind of 301 fade in time, and what does the ball that drains look and sound like on each way (looks.json) |
| turned_check | How figures of attacks are turned: as a hand, a weapon or their maker, by three angles, once or in every round, before they are asked whom they touch; blasts as large as their target; figures whose movement ends sooner; fighters that grow dark as they fade; powder and Flee Ball in the hand |
| missile_places_check | Whom the figures an attack sends off are for, where they begin, and which of them a big spell sends at its level (tools/missile_rows.py, missile_names.gd, missile_back.gd) |
| mix_check | Reads pixels: is what is half see-through really mixed with what is behind it, without a pattern of dots? A creature, a person with hair and a weapon, a companion and a wall of the room |
| move_check | Which drawn parts of a room really move |
| moves_beside_check | The scripts beside movements outside of fights (beside.gd): do they do each thing in the round the disc says? |
| music_ways_check | The music on every way between two pieces, each gone once in play |
| near_far_check | Is only one version there of what a room has for near and for far? The camera is put close by, far away and behind |
| night_check | The night that begins by itself at 23:59, the picture of a clock over it, and the hour that waits while somebody talks |
| night_plans_check | Who keeps the plan a scene has ordered for him when a night follows |
| night_story_check | Goes the story on after a night? |
| nights_check | Who loses the plan a scene has ordered for him when the night comes right behind the order |
| opacity_check | Opacity up to 255 / 128 against the console's rule (over.gdshaderinc), on one leaf before a plain board: colour x a + behind x (1 - a), added, taken away, each cut to 0..255 |
| order_ends_check | Orders whose person has left the fight, an order after Play Dead, and whom a confused one aims at |
| over_check | What comes behind a fight: game over, a lost duel, HP that stay lost, the last scene, the three lessons |
| own_hands_check | Mouse, keyboard, controller and our own settings where they meet |
| pace_check | Are the letters of a text written as fast as in the original, one by one, and who moves the mouth meanwhile? |
| pad_clocks_check | What becomes of cross and square pressed before or during a flinch, of cross in a combo, of the stick on guard; how a volty blow glides in; how long the world stands behind a hit |
| pages_check | The rules of the pages by presses |
| pages_go_check | How long closed pages stay on the screen and how long the script waits for them |
| windows_play_check | The board of the guild, the bed and the menu in a game that runs by itself: after a page is left its script goes on |
| particles_check | Particles that need more than their own numbers (particles.gd) |
| party_check | Who comes along (window 13), without pictures |
| people_check | Compares where people stand with saved moments of the real game |
| people_rules_check | Small rules about people, walls and heads, each against what the functions of the original say |
| person_values_check | What scripts ask of people and their things, each against what the functions of the original say |
| phys_check | A robot that looks for faults of bodies outside fights, room by room, without pictures |
| pictures_check | Pictures in rooms that slide or are films |
| place_check | Places, figures, movements and camera of fights against saved fights of the original |
| play_check | The game from its title on, played with a made-up controller and keyboard |
| practice_check | The book of lessons (scene 800.3): for each kind of weapon all 20, chosen on the page and won one after the other, up to what is said and noted for all of them (800.7) |
| press_check | Which presses a page takes, one by one and in the same picture |
| stuck_check | No page may stay deaf |
| presses_check | No press is lost that the original hears: square with cross in a link, R1 always, very short ones, one that closed a page |
| put_down_check | Saved in a lift's shaft, loaded, and then whatever brings him back to the place noted for him |
| recruit_check | Can everybody become a friend? |
| reels_check | The lottery with four reels: how often one wins, and one game won, one lost and one left alone at each of the four sellers, through their own scripts |
| reload_check | Saving and loading everywhere: does every door open after loading as it did before, and is everybody still there? In each room that has doors, with states of the story in turn |
| result_check | Rules of the result after a fight: what a press does and when it counts, order of the notices, cards of new levels, an ability learned from a companion, exchanging things without room, a direction tapped within one round moves the list of things by one line |
| revived_check | Jack falls while a companion leads, and is brought back by a thing: the computer has to lead him again |
| reward_check | Levels, rewards and the ends of fights |
| room_check | Goes through every room at three hours of the day and lets its own scripts run: those that begin with the room, and at noon every script of its floor, one after another |
| room_lamps_check | Lamps on walls, things and people: sums worked out by hand for a few rooms; with `all` every room is opened |
| room_script_check | The start script of a room, in a fight and when it ends early; what somebody who is hidden does not do |
| room_sounds_check | The noises of a room without end in its fights, behind them, and under menu and map |
| room_shapes_check | Things of rooms that change their shape: has each its shapes, and do order, hour and the motion of the room set them at the right time |
| surface_more_check | Are flat triangles of one colour and in their places, pictures shifted or marked, and is the glint where the rule puts it |
| room_values_check | Lights that shine otherwise by night, wind that swells and falling stars: does the movement of a room change them at the right time (room_values.gd)? And the pictures of wings (part_slides.gd)? |
| rooms_check | Rooms with rules of their own, walked through with the stick and the buttons as in play (docs/_rooms.md) |
| route_height_check | Who the ground does not hold goes up and down with his way, who it holds passes under or over its points |
| same_check | What is read earlier or looked up less often is still the same |
| save_beside_check | Saved while a script runs beside the player, who is free to open the menu |
| safe_check | Whether one bad file, a second game or a pulled out controller can cost the player anything |
| skip_check | Whether the game after a skipped scene is the same as after a watched one, fourteen scenes twice each |
| save_check | Saving and loading, without pictures |
| scene_check | Plays scenes to their end with a button pressed now and then |
| scene_rules_check | Orders of scenes, each against what the functions of the original do with them |
| script_end_check | How scripts end from outside, what a mark in them does, the number by chance that is kept, and what goes with an ailment outside of fights |
| script_rules_check | Whom a battle script means, finds and hears of |
| shade_colour_check | The colour the ground of a street gives in its shade, and that nobody keeps it |
| shade_check | A body that throws its shadow only by the second lamp of a picture must not be seen by the eye of the player: shade.gd makes its copy for the first map too |
| shade_reach_check | Does the map of the shadows say how high a body is, how dark, and where its shadow ends |
| shadow_check | The lamps for the shadows of figures against saved moments of the real game |
| shadow_plane_check | On which level the shadow of a stretched body ends, against saved moments of the original |
| ghost_check | The look of a dream: the shot before melts away as fast as in the original, and nothing of it stays |
| shadow_corner_shots | Pictures of the shadows by lamps that light every corner by itself, without and with |
| shadow_place_check | The lamps for somebody's shadow are asked from the mesh, not from the feet |
| shapes_check | Bodies that are rectangles: a hundred thousand pairs by chance, compared with the separating axes, which know for sure whether two shapes touch |
| shop_hours_check | At every hour Jack walks up to each seller and speaks: where he is, and whether his shop opens |
| shouts_check | Single rules of what is called out, of miracles and of fleeing, each set up by hand |
| show_check | What is shown and heard of a fight that goes by itself |
| shown_check | Is every figure shown that the script of an ordinary attack makes? The scripts beside the movements of sets _3_ are read here once more, simply, and each figure they make must be a missile |
| sides_check | The choice of sides in 516.2 with real presses of controller, keyboard and mouse, each answer up to the scene that follows; cross tapped quickly through the talk does not choose in the first 18 rounds |
| sign_check | The name of a place on entering, and the words about the party |
| signs_check | Does every sign at a fighter (signs.gd) come, stay as long as it should and go again? Each of the nine ailments, the full gauge, healing, the flash of a just guard, coming back to life |
| skins_check | The skin of Zerotone and Skypulsar that shows what is behind it: the right way up, with see-through things, and at no cost while nobody sees it. Needs a window |
| mirror_check | Which point of its picture a mirror shows, against the numbers of the program of the disc. Needs a window |
| skins_shots | Pictures of both creatures as they were and as they are, and what the second view costs |
| slow_check | How many rounds take longer than 1/60 s in a fixed walk and a fight |
| smooth_check | Does everybody move evenly? |
| sound_check | Proves of music and noises what can be proved without ears |
| sound_wait_check | What the wait of sound_guard.gd costs, with the real driver of the sound |
| sound_rates_check | Noises and music at 30, 60 and 120 pictures a second and in turbo |
| sound_ways_check | What ends sounds and what keeps them: change of a room, night, a closed message, another voice |
| letters_check | Has every sign that the game can show a picture in its letters? |
| speaker_check | Lines said by a second figure of somebody: that figure moves its mouth, and the name is the person's |
| special_check | Things in rooms that answer a step, a button or a kick, each done once the way the player does it, with what came of it written out |
| scene_words_check | What single words of script commands do: sprites, moving pictures, colours of parts, following, values written by scripts, the ways of the opening of a fight |
| begun_beside_check | A fight ordered while the room changes, a door gets dark or in the night is refused; a scene in the room where he wakes goes on; the scene beside a fight is nobody's own |
| corner_and_sides_check | The corner below a spoken line climbs and drops at once; a live portrait changes sides without a gap; room for one digit before the amount on the plate of money |
| speech_check | Pictures of what somebody says, with one, two and three lines, and of questions |
| speed_check | How long everything takes |
| step_check | Walks like a recording of the real game (see check.gd) and lists the steps that would be heard |
| stock_check | Rooms and figures with fur or second pictures are asked for while their threads are still at it, as at a door he runs through |
| stutter_check | Where the picture stands still in real play: one way through rooms, a talk, the menu and a fight, each late picture with where its time went |
| story_check | A new game played by a robot |
| story_saves_check | A game closed anywhere in the story can be gone on with: from every autosave the same scene comes |
| stride_check | Jack led in a fight against a recording of the original with the same stick and buttons |
| sweep_check | Plays every script of every scene file and notes for each how it ends and what it asks for in vain |
| switched_check | Parts of rooms and figures that are hidden from the start, shown by a movement or a script |
| talk_check | Talks to everybody once, without pictures: does each script end, and is something said? |
| looks_up_check | Command 2d with bit 6: people and creatures turn up or down towards somebody |
| gap_check | Command d4 of the films: two bodies end up as far apart as it says, long creatures too |
| camera_lead_check | R1, Homing and L3 turn the camera by the point it looks at, not by the fighter |
| door_swing_check | A door that swings keeps Jack out of more room the longer it has swung |
| talk_clock_check | A person's own clock stands during a talk and runs while he turns back after it |
| thing_talk_check | Talks to every creature, guard, sign and thing a room places with a script for it |
| things_check | Kicks everything in the rooms that a kick starts something with, and then lets it happen |
| tilt_check | Who is turned about more than the upright axis: Jack on slanting ladders, persons a scene lays down or bends; turns that go evenly or begin and end softly |
| touch_check | A fight begins by touching |
| track_check | Checks how a value goes on outside its keys (port/track.gd) and the tracks of one axis (port/axes.gd) |
| trail_shots | Pictures of the trails behind missiles, each swung through a bow before the camera |
| turn_check | The turn that lies in a movement goes to the one who makes it, if the order says so (bit 2 of command 23; Player_Advance, Actor_ApplyWay) |
| used_check | Every thing that can be used in a fight, used once, without pictures |
| volty_check | Volty, ailments and effects |
| volty_start_check | When a volty attack may begin: by the pad only for who could strike, by a script out of whatever he is doing, at once for Jack's side, 300 rounds after the sign of a full gauge for the others; round by round before and behind the end of a blow, a dodge, a guard |
| waits_check | Do scripts wait for the right thing, and what comes with a message? |
| walk_same_check | Jack's single step against the original's, line by line |
| wall_check | Room 209 (Storeroom): Jack walks at the back wall of a closet from several sides and presses the button there, so that the script that examines it takes him over in full walk |
| warps_check | What bends the picture: lying flat it shows just what is behind it, bent it does not |
| way_check | The way that lies in a movement moves a person only if the order says so (bit 1 of command 23; Player_Next, Actors_AdvanceMotions) |
| week_check | Where everybody is on the days after real nights |
| wind_tube_check | Winds in a tube, figures with nothing but particles, orders to a held weapon |
| wild_check | Wild creatures against saved moments of the real game |
| window_check | What slides in comes back to the same place, at every size of the window; a controller pulled out; another program in front |
| world_check | Small rules of the world beside those of the original, each with made-up scripts or one source of particles |
| worn_check | What things worn do outside of fights (worn_deeds.gd): HP for the way with the Power Stone, the two names of person 45 by the hour and by her own plan, the flag of the Magic Mirror |
| zoom_check | The way into a fight (fight_zoom.gd) and the order of what is see-through (room_order.gd) |
| zoom_ways_check | Into a fight by the zoom (fight_zoom.gd), in every way a player can disturb it |

### godot/port/: robots, picture makers, recorders

| File | What it is for |
|---|---|
| friend_robot | Goes the ways on which somebody becomes a friend, for recruit_check.gd: speaks to people, kicks them, goes into rooms, takes things, lets nights pass |
| friend_ways | How each of the friends is won, as short orders for friend_robot.gd; the conditions are those of recruiting.csv of radiata-decomp, read in the scripts of the persons. person |
| hands | The hands of a player for tests: they hold a controller that is not there, or lie on the keyboard, and set nothing in the game itself |
| hair_look | Pictures of hair and cloth beside the original |
| hunt | A player who presses buttons by chance, to find what nobody has thought of |
| hunt_watch | What hunt.gd watches while it plays: script errors, places, people, pages, darkness, fights, numbers, the clock, saved games, memory |
| by_hand | A player who sees the game and presses buttons, and never sets anything in it: for the by_hand checks, the wanderers and window_check |
| by_hand_wander | A player who wanders through the game with real presses only and answers by chance; he must never sit in a dead end |
| window_wander | The same before a window that is really drawn, and restless: he changes its size, pulls the controller out, looks at another program, lets the game run faster |
| wishes_check | The pause while the player is away, autosaves of earlier games in the list, what the title tells of damaged files, the setting of the voices, the settings before a new game |
| ahead_near_check | What it costs to read people ahead, and what it spares, over many doors |
| as_original_check | When stick, kick and talk count, the middle pace, how the camera of a fight gets going |
| door_people_check | Doors other people go through on their way through the day: they open, are heard and shut |
| fight_small_check | Small rules of fights no other check asks for, the shortest case of each |
| framing | How high the picture of the game is: 448 of 480 lines, and where a place of the room is in it |
| framing_check | Whether the picture is cut so, for a sheet, a flat thing and what lies behind glass |
| hours | One program played for hours: how much there is of everything, every ten minutes of the game |
| long_evening | The same at the speed of play, with the time of every picture and what went on in the late ones |
| plate_check | One press with several things in reach: floor, person, door, and never two of them |
| second_game_check | Whether anything of a game before is left when another one begins in the same program |
| shadow_tone_check | The colour of flat shadows, and when one gets a map of its own |
| small_check | Small rules outside of fights no other check asks for, the shortest case of each |
| tones_check | Whether a surface comes out in the colour it asks for, from 0 to 255 |
| verdict | The last line of a check: how many cases and how many of them wrong, and NO VERDICT without a case |
| window_watch | Hears every error of the engine and of the scripts, and notes whether moving pictures come to rest where they did before |
| lesson_robot | For tests: goes through the lessons of the story with the buttons a player has |
| links_deeds_rec | What a link does after the leader's button, the original against ours |
| links_rec | A link of the original against ours |
| mark_look | Pictures of the movements of a mark, each at several moments, on a ground of one colour |
| memory_look | What the memory of a running room is made of |
| moment_shots | Saved moments of the original, looked at through the original's own camera |
| movie_shots | Watches films in the running game, from before their first picture until five seconds after their last |
| moving_shots | Pictures of single things in rooms, from close by, at several moments |
| page_list | What stands on the pages that are open, as a list: for laying it beside a state of the original (tests only) |
| page_shots | A picture of every page and window as full as it can get |
| people_shots | Figures alone on a plain ground, to be laid beside pictures of them |
| phys_shots | Jack is put somewhere, led by a stick, and photographed |
| result_trial | For checks: a fight in which there is as much to tell afterwards as in the state of the original it is laid beside |
| scene_shots | Pictures of moments of story scenes, without a player |
| skip_shots | Pictures of the pause with the sign for skipping, and of a scene or film skipped by real presses |
| sound_fight | Which noises and voices a fight orders |
| sound_record | Records what the port would send to the loudspeakers |
| sound_states | Puts the port into moments saved in the original and compares what sounds |
| sound_story | Lists every sound of the story, for a comparison with a recording of the original |
| thing_shots | Pictures of things used in a fight, to lay beside the original's |
| title_look | Pictures of the title as it runs |
| user_film | Plays from the title on as somebody at the keyboard does, by made-up key strokes, and takes pictures |
| walker | For tests: the legs of an honest player |

### tests/

| File | What it is for |
|---|---|
| `check.py` | Godot without a window: every converted room and figure (or only the rooms named) must load with exactly the objects, triangles and pictures the converter wrote |
| `check_batches.py` | Takes the batches of meshes on the disc apart and writes them again with tools/batch.py: they have to be the same to the byte |
| `check_doubled_cases.py` | Finds what joining two branches can leave behind and Godot does not report: the same case twice in one `match` (the second is never reached), and the same function twice in a file |
| `check_documented.py` | What is not explained yet: functions without a line above them, files of data/ on no page, programs without a head, dead links, names of files that are gone |
| `check_engine.py` | Exported models, turned back into batches for the real game, must show the triangles of the disc: none missing, none too many |
| `check_engine_mods.py` | The engine's mod loader (player_mods.cpp in radiata-recomp/engine) against the converter, over all rooms |
| `check_models.py` | The mods tests/make_mod.py made of persons/1083 and rooms/a3 must arrive in Godot as they left Blender |
| `check_noises.py` | The rules by which the original's sound driver reads the score of a noise, tried on small scores of our own |
| `check_text_codes.py` | Codes of a text that no line of the disc says, read from texts made here |
| `check_ring.py` | Nodes of the same name: a movement's tracks go to each in turn |
| `check_setup_steps.py` | Finds gaps in SETUP.cmd by reading, without converting anything |
| `make_mod.py` | Changes a model the way a person would in Blender; tests/check_models.py says what must come of it |
| `texts.py` | Own texts, tested without the game: builds the engine's player_texts.cpp alone |
| `check_engine_mods.cmd`, `engine_mods.cpp` | the mod loader of the PC version of the original, built and tried alone |

## setup/

The download for players ([setup.md](setup.md)).

| File | What it is for |
|---|---|
| `window.cpp`, `window.rc`, `window.manifest` | The window "Radiata Stories Setup" |
| `work.py` | What happens behind the window: looks at the images, runs the steps side by side, puts the data in its place |
| `batch.py` | Reads the steps out of SETUP.cmd |
| `step.py` | Starts one tool with the Python of the package |
| `order.json` | What each step needs before it, how long it takes and how much memory; measured |
| `trace.py` | Notes while a tool runs what it reads, writes and asks for |
| `measure.py` | Turns those notes into `order.json` |
| `disc.json` | By what an unchanged image is known |
| `check.py` | Looks through a finished zip for anything of the game, of this computer or of its owner |
| `check_pack.gd` | The part of it that looks into the packed file of the program |
| `README.txt`, `gpl-3.0.txt` | What lies in the zip for the player; a licence that belongs to ffmpeg |

## mods/

Your mods; the examples are switched off by `off-` before their name ([modding.md](modding.md)).

## Where do I change ...

| ... | |
|---|---|
| a button | `pad.gd` (`KEYS` and the controller), its name on the screen in `controls.gd`; what it does in `field.gd` (`_unhandled_input`) |
| a setting | `settings.gd`: usual value, values, a line in `LINES` |
| something the port adds | a switch in `extras.gd`; the rule in `played.gd` or a file of its own |
| a command of the scripts | `scripts.gd` for what concerns the script, `people.gd` (`command` and what it calls) for people, `scene_show.gd`, `layers.gd`, `shot.gd` for picture and camera |
| damage | `harm.gd`; the values that go in: `fight_values.gd`, `bonus.gd`, `effects.gd` |
| what enemies do | their script is data of the disc; `brain.gd` only follows it |
| the look of a page | `look_NAME.gd`; what it does: `NAME_page.gd` |
