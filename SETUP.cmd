@echo off
rem SETUP.cmd         makes everything the game needs from your own disc, once: unpacks it and converts it into data\. Then PLAY.cmd starts the game.
rem SETUP.cmd a3 b4   for a test or for work on the port: converts only those rooms, and the figures if there are none yet.
rem NO_PAUSE=1 in the environment: does not wait for a key at the end or when it stops.
rem Each step reads what earlier ones wrote: docs\data.md, "In which order", before you move one.
rem here, in the folder of this file
cd /d "%~dp0"
rem your paths; without them nothing can be found
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& goto stopped
call "%~dp0local.cmd"
rem the tools print names of the game, also Japanese ones: without this Python stops when what it prints goes into a file
set PYTHONUTF8=1
rem is there a Python at all
where python >nul 2>&1 || (echo Python is missing: install Python 3 from python.org, with "Add to PATH".& goto stopped)
rem is everything there: says what is missing, and what will be left out
python tools\check_setup.py || goto stopped
if "%~1"=="" echo The whole game is made from your disc now. This takes long and needs nobody: leave this window open.
if not "%~1"=="" echo Only these rooms are converted: %*. For the whole game start SETUP.cmd without them.
rem the key of the scrambled files, read from your own disc and kept in data\disc_key.bin
call :run game_files\disc_key.py || goto stopped
rem your disc, unpacked: once; what is there already is passed over
if not exist "%RADIATA_DISC%\kods" call :run unpack_disc.py "%RADIATA_ISO%" "%RADIATA_DISC%" || goto stopped
rem which rooms: those named, else all
set ROOMS=%*
if "%ROOMS%"=="" set ROOMS=all
rem fog on lava, lamps, windows and walls of caves too, as in the original: 1 behind the = turns it on, for rooms, figures and the title
set RADIATA_FOG_ON_UNLIT=
rem rooms: things, pictures, floor, doors  (data\rooms, data\textures)
call :run export_room.py %ROOMS% || goto stopped
rem figures only if all rooms are made or there are none yet
set FIGURES=
if "%ROOMS%"=="all" set FIGURES=1
if not exist data\persons set FIGURES=1
rem figures: people, creatures, things they hold  (data\persons)
if defined FIGURES call :run export_person.py all others >nul || goto stopped
rem walking: floor, rails of the camera, what moves in a room, and movements of figures
if "%ROOMS%"=="all" (call :run export_walk.py || goto stopped) else (call :run export_walk.py %ROOMS% || goto stopped)
rem the movements once more if only some rooms were asked for and there are none
if not exist data\moves call :run export_walk.py || goto stopped
rem people: plans of the day, scripts, texts, further movements  (data\scripts, data\moves)
call :run export_people.py || goto stopped
rem the usual movements of outfits with bones of their own; reads which figures there are
call :run export_usual_moves.py || goto stopped
rem what people are called: who speaks
call :run export_names.py || goto stopped
rem shoes of those whose steps go by their clothes
call :run export_shoes.py || goto stopped
call :run export_body_bits.py || goto stopped
rem how people turn: from which angle they stop walking for it
call :run export_turning.py || goto stopped
rem how much room people take in other clothes than their first
call :run export_clothes_bodies.py || goto stopped
rem creatures and guards: how they behave
call :run export_wild.py || goto stopped
rem lamps and simple bodies, for shadows
call :run export_lamps.py || goto stopped
rem how far above a simple body the light of its shadow begins  (data\shadow_rises.json)
call :run export_lamps.py --rises || goto stopped
rem what turns to the camera or is seen from one side only
call :run export_facing.py || goto stopped
rem movements a figure makes all the time: wings, running water; tints
call :run export_own.py || goto stopped
rem hair and cloth: points, pieces, bodies they hang on  (data\hair)
call :run export_hair.py || goto stopped
call :run export_wind_tubes.py || goto stopped
rem pictures whose colours change
call :run export_blends.py || goto stopped
rem pictures in rooms that slide or change like a film: waterfalls, lava
call :run export_moving_pictures.py || goto stopped
rem lids of animals that are pictures
if defined FIGURES call :run export_face_films.py >nul || goto stopped
rem and pictures on figures that go with a movement
if defined FIGURES call :run export_figure_films.py || goto stopped
rem windows that show what a second camera sees
call :run export_sub_pictures.py || goto stopped
rem glass and hidden passages that bend the picture behind them, and parts that are not to be seen at first
call :run export_warps.py || goto stopped
call :run export_switched.py || goto stopped
call :run export_flares.py || goto stopped
call :run export_clear_air.py || goto stopped
rem signs and what is said in passing
call :run export_room_texts.py || goto stopped
rem whose name stands over a page of speech; reads which text files are there
call :run export_plates.py || goto stopped
rem live pictures of those who speak
call :run export_busts.py || goto stopped
rem marks inside the texts that scripts wait for, and how many lines each answer of a question has
call :run export_text_marks.py || goto stopped
rem fights: people, creatures, things, attacks, battle scripts  (data\battle)
call :run export_battle.py || goto stopped
rem movements that scripts lay over others
call :run export_laid_moves.py || goto stopped
rem experience, levels, what a fight brings, the page with the results
call :run export_rewards.py || goto stopped
rem the leader's commands
call :run export_commands.py || goto stopped
rem which commands everybody knows
call :run export_known.py || goto stopped
rem and what they are called
call :run export_command_names.py || goto stopped
rem and the short line that explains them in a fight
call :run export_command_notes.py || goto stopped
rem when a volty attack strikes
call :run export_blasts.py || goto stopped
rem what the films of the volty attacks need; reads what the line above wrote
call :run export_volty_films.py || goto stopped
rem arrows, thrown things, magic: how they fly
call :run export_missiles.py || goto stopped
rem and what becomes of them when the movement that has sent them is left; reads what the line above wrote
call :run export_missile_leaves.py || goto stopped
rem what fighters start on themselves; reads the scripts of all movements
call :run export_own_effects.py || goto stopped
rem figures somebody has beside him from the beginning and sends later; the bands some figures draw behind them
call :run export_kept_figures.py || goto stopped
call :run export_trails.py || goto stopped
call :run export_own_glides.py || goto stopped
rem feet of fighters that leave no prints for a while
call :run export_feet_off.py || goto stopped
rem figures of the link attacks, made like missiles
call :run export_link_figures.py || goto stopped
rem things used in fights: lights, powders, the flee ball
call :run export_used_things.py || goto stopped
call :run export_shape_sizes.py || goto stopped
rem big spells of mages
call :run export_spells.py || goto stopped
rem miracles of priests; reads what the spells wrote
call :run export_miracles.py || goto stopped
rem the name each miracle shows across the picture  (data\battle\miracle_names.json)
call :run export_miracle_names.py || goto stopped
rem bars, numbers, sparks, weapons in hands
call :run export_fight_show.py || goto stopped
rem where a staff lets its magic out; reads which weapon is held how
call :run export_magic_points.py || goto stopped
rem letters and pictures of windows and menus  (data\flat)
call :run export_screens.py || goto stopped
rem what is called out in a fight
call :run export_calls.py || goto stopped
rem the corner below what is spoken: a button goes on
call :run export_speech_mark.py || goto stopped
rem their paper in the right colours, and large pictures of friends
call :run export_sheets.py || goto stopped
rem the word PAUSE
call :run export_pause_word.py || goto stopped
rem order of things, places in links, large pictures of things
call :run export_menu_more.py || goto stopped
rem the title
call :run export_title.py || goto stopped
rem walls that vanish before the camera of a fight  (data\battle\walls.json)
call :run export_fight_walls.py || goto stopped
rem lessons and game over
call :run export_fight_scenes.py || goto stopped
rem prints, ripples and splashes of feet, and who tilts on slopes
call :run export_treads.py || goto stopped
rem rooms whose seen ground is not where one walks: feet make no steps there  (data\seen_ground.json)
call :run export_seen_ground.py || goto stopped
rem figures that attacks only show, and their bodies  (data\battle\shown.json); before the sparks, which need the list
call :run export_shown.py || goto stopped
rem in what order see-through parts are drawn, in rooms and on every figure made so far
call :run export_order.py || goto stopped
rem colours that attacks give those figures  (data\battle\looks.json); reads the lists of missiles and of what is shown
call :run export_looks.py || goto stopped
rem what those figures are heard like, and how they shake the picture  (data\orders)
call :run export_figure_orders.py || goto stopped
rem poses after a fight, food in hands, fighters that hide now and then
call :run export_beside_fights.py || goto stopped
rem signs at fighters: ailments, full gauge, healing, links  (data\battle\signs.json)
call :run export_signs.py || goto stopped
rem which parts of all those figures are seen though no movement names them; behind everything that writes looks of figures
call :run export_mark_seen.py || goto stopped
rem mask through which the room shows at the start of a fight  (data\battle\zoom_mask.png)
call :run export_fight_zoom.py || goto stopped
rem bodies and feet of creatures, for what their steps leave and sound like  (data\battle\feet.json)
call :run export_fighter_feet.py || goto stopped
rem particles of marks, missiles and miracles; reads the lists of all of them
call :run export_marks_more.py || goto stopped
rem texts of the menus
call :run export_menu.py || goto stopped
rem texts and pictures of the lessons
call :run export_lessons.py || goto stopped
rem pictures of scenes
call :run export_scene_pictures.py || goto stopped
rem the nine films, straight from the disc; need ffmpeg
call :run export_movies.py || goto stopped
rem texts of small windows
call :run export_windows.py || goto stopped
rem the maps
call :run export_maps.py || goto stopped
rem prices, books, abilities
call :run export_trade.py || goto stopped
rem order of the book of friends
call :run export_friends.py || goto stopped
rem who of the people is a woman; two friends come only then
call :run export_women.py || goto stopped
rem flights of a camera that lie in a room
call :run export_camera_ways.py || goto stopped
rem movements that are asked for and still missing; the last step that makes any
call :run export_more_moves.py || goto stopped
rem scripts beside the movements of people and figures: noises of their work, sparks  (data\orders); after all steps that make movements
call :run export_beside_moves.py --out data || goto stopped
rem parts of figures that are there only for a while; goes through all movements
call :run export_parts.py || goto stopped
rem the same for the movements in the own file of a figure: wings of beetles
call :run export_parts_own.py --out data || goto stopped
rem the same for effects that scenes and rooms bring as somebody: flashes, smoke, rings of light
call :run export_parts_story.py --out data || goto stopped
rem numbers in movements that scripts ask for
call :run export_move_numbers.py || goto stopped
rem how strictly hair and cloth follow a movement
call :run export_move_hair.py || goto stopped
rem what movements set one axis at a time: titles, rings, sparks
call :run export_axes.py || goto stopped
rem what parts hang on while a movement runs: a thrown weapon, a hat that is laid down
call :run export_hangs.py --out data || goto stopped
rem all movements once more in a form that is read fast
call :run pack_moves.py || goto stopped
rem music, voices, noises; without ffmpeg everything is silent. Once
set SOUND=
where ffmpeg >nul 2>&1 && set SOUND=1
if defined SOUND if not exist data\sound\noises.json call :run export_sound.py || goto stopped
rem what is spoken in Japanese, only with a Japanese disc as well (RADIATA_ISO_JAPAN); waits for nothing of the English sound
if defined RADIATA_ISO_JAPAN if defined SOUND if not exist data\sound\japanese.json call :run export_voices_japan.py --lines || echo The Japanese voices are tried once more below.
rem how many noises of one kind sound at once
if defined SOUND if not exist data\sound\limits.json call :run export_sound_limits.py || goto stopped
rem voices that take two or three of the four places  (data\sound\voice_places.json)
if defined SOUND if not exist data\sound\voice_places.json call :run export_voice_places.py --out data || goto stopped
rem noises that swell or go on for ever
if defined SOUND if not exist data\sound\swells.json call :run export_sound_swells.py || goto stopped
rem noises that play on instruments of the room
if defined SOUND if not exist data\sound\borrowed.json call :run export_sound_borrowed.py || goto stopped
rem the rest of the Japanese voices: cries, and the list of all; without them the game works all the same. VOICES.cmd does this alone
if defined RADIATA_ISO_JAPAN if defined SOUND if not exist data\sound\japanese.json call :run export_voices_japan.py || echo The Japanese voices were left out. SETUP.cmd goes on; VOICES.cmd tries them again.
rem every picture on the disc, for particles; once
if not exist data\effects.json call :run export_effects.py || goto stopped
rem fire, smoke, dust
call :run export_particles.py || goto stopped
rem what movements say about the flames and the breath of figures; reads which have some
call :run export_figure_sparks.py || goto stopped
call :run export_room_values.py || goto stopped
call :run export_room_shapes.py || goto stopped
call :run export_surface_more.py || goto stopped
call :run export_blend_moves.py || goto stopped
call :run export_part_slides.py || goto stopped
call :run export_particle_meshes.py || goto stopped
rem Which lamps of a room fall on particles: particle_lamps.json
call :run export_particle_lamps.py --out data || goto stopped
call :run export_room_lights.py || goto stopped
rem lamps that people carry about; needs room_lights.json  (data\carried_lamps.json)
call :run export_carried_lamps.py --out data || goto stopped
rem what an older motion.json lacks; writes an empty list if all are new
call :run export_motion_more.py || goto stopped
rem how wide the cameras of the rooms see
call :run export_angles.py || goto stopped
call :run export_place_tilts.py || goto stopped
rem which form the data has, for the finished program  (data\form.json); only when everything was made
if "%ROOMS%"=="all" call :run stamp_data.py --out data || goto stopped
rem an example of a mod, made from your own disc
if exist data\rooms\a3\room.gltf call :run make_example_mod.py || goto stopped
rem Godot looks at the project once
if not exist godot\.godot "%GODOT%" --headless --path godot --import >nul 2>&1
if "%ROOMS%"=="all" echo Done. Start the game with PLAY.cmd.
if not "%ROOMS%"=="all" echo Done with these rooms: %ROOMS%. PLAY.cmd with one of them behind it starts there. For the whole game start SETUP.cmd without rooms.
if not defined SOUND echo Music, voices, noises and films were left out: ffmpeg is not there.
if not defined NO_PAUSE pause
exit /b 0

rem one step: says its name and the time, runs it; 1 if it failed. On the error channel, so that it is seen where the rest is thrown away
:run
echo [%TIME:~0,8%] %1 1>&2
python tools\%* && exit /b 0
echo %1 did not finish; what is above says why. SETUP.cmd can be started again. 1>&2
exit /b 1

rem every way to stop ends here
:stopped
if not defined NO_PAUSE pause
exit /b 1
