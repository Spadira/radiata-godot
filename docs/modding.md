# Making a mod

A mod is a folder in `mods/`. Nothing is overwritten: delete the folder, or put `off-` in front of its name, and it is gone.
With several mods the later name in the alphabet wins.

Three programs show mods, and not all of them show everything:

* **The port** (`PLAY.cmd`): pictures, objects, models and music. They are always on, and read once: start it again after a change. There is no switch in it; put `off-` before the name of a folder, or take the folder away.
* **The room viewer** (`Godot --path godot -- room=a3`): one room with Jack standing in for a player, for a quick look. **M** switches the mods off and on. With `persons=1083_1` somebody else walks. It is the "Godot test" below.
* **The real game** in its PC version (`recomp`, to be built by yourself) ("the real game", `PLAY.bat` below): all of it, texts, prices and shops too.

**Pictures.** `mods/<name>/textures/<key>.png` replaces the picture `data/textures/<key>.png` in every room and on every figure that uses it.
Any size works. The key comes from the picture's content, so it stays the same for everybody with the same disc.

The menus, bars and letters of the port are pictures of another folder: `mods/<name>/textures/common_24_0.png` replaces `data/flat/common_24_0.png`, and so on by the name of the file. Keep the arrangement of the sheet, for pieces are cut from it by place.

**Objects.** `mods/<name>/rooms/<room>.json`:

    {
        "hide": ["EVA_bag_c01"],
        "move": {"EVA_ahiru-chan": {"by": [0, 0.5, 0], "turn": 90, "size": 4.0}}
    }

`by` is in units of 100 of the game's (Jack is about 1.6), `turn` in degrees, `size` a factor. The names are those the developers gave:
they are in `data/rooms/<room>/room.gltf`, which also opens in Blender. *kabe* = wall, *yuka* = floor, *kage* = shadow, *ahiru* = duck.

What hangs on an object moves with it (the books with the desk); a hidden object leaves it where it is. An object turns and grows about its own pivot.
Shadows painted on the floor are objects of their own (*shadow*, *kage*). Where Jack can walk does not change.

`mods/off-example-big-duck` does all three in Jack's room (a3): take `off-` out of its name to see it.

## Music

`mods/<name>/music/<number>.ogg` (or `.wav`, `.mp3`) plays in the real game in place of its piece of that number. Text behind the number is fine: `7 my town.ogg`.
**Which number plays where:** `MUSIC.cmd` writes and opens a list: length, where the piece repeats, the rooms. 29 is one of the fights, 52 the victory.
Switch it on with *Mods* in the game (menu, Settings, page Play); that also reads new files. The Godot port plays it too.

* The whole file repeats. If it should have a beginning that is heard only once, put a text file beside it, `7 my town.txt`, with the second to go back to: `12.5`; or `12.5 90` = at second 90 back to 12.5.
* The game keeps deciding when a piece starts, fades and ends, how loud it is, and adds the echo of the room. Pieces marked *once* are cut when the original would be over.
* About as loud as the original is right: many modern recordings are much louder. Any sampling rate, mono or stereo.
* Don't share music that isn't yours.

## Texts

`mods/<name>/texts/<any name>.txt` changes what people say and the texts of the menus in the real game. `TEXTS.cmd` writes and opens the list of
all of them (about a minute and a half); `TEXTS.cmd some words` shows only the texts with these words. Copy an entry with its number and write other words below it:

    [0123456789ab] anything may stand here
    First row
    second row
    ---
    This is on the next page.

* The number belongs to the original line. If the disc has the same line in several places, all of them change.
* **Rows of speech that are too long are broken, more than three make a new page,** and everything is centred. Pages may be added or left out. The voice stays the original's.
* `{14.4 ...}` and the like are commands: a face, a pause. They may be left out, but only those of the original line can be used. `{15.4 ...}` with the answers behind it has to stay, answers in the same order.
* Texts of the menus have one page and are not broken: about as long as the original is right.
* Letters: those of the English game. Accents are left out (*é* becomes *e*), a letter that does not exist is reported.
* `# ` at the beginning of a row is a note. Save as UTF-8.
* Switch it on with *Mods* in the game (menu, Settings, page Play). A saved file counts from the next line that is shown. A mistake is shown on the screen, and the original line stays.
* Not changed this way: names of people; names of things are in *Things and shops*. Not in Godot.
* The list is the game's own text: it stays on your PC. Don't share it.

## Things and shops

`mods/<name>/items.txt` changes prices and names of things, `mods/<name>/shops.txt` what a shop sells. `ITEMS.cmd` writes and opens lists of all things and all shops in this
form; `ITEMS.cmd some words` shows the things with these words and who sells them.

    [823 Herb Extract]            [112 Warc]
    name = Village Tea            only = 81 Iron Edge, 97
    price = 7                     add = 823
    sell = 3                      remove = 97

* Only the numbers count; words behind them are for you.
* `only`: nothing but these things (`only = none`: nothing). `add` and `remove` change what the shop has at that point of the story.
* `price` up to 42000000, `sell` up to 20000000: the game cannot reckon with more.
* Names have up to 20 letters, those of the English game.
* **Nothing of it gets into a saved game,** except what you buy. Without the mod everything is as before.
* Switch it on with *Mods* (menu, Settings, page Play). A saved file counts the next time the shop's list is opened. A mistake is shown on the screen, and that entry is left out.
* The discount some things give still applies. Not in Godot.

## Which figure, which room?

`CATALOG.cmd` makes a page with a picture, the number and the name of every figure and room, and opens it (about two minutes the first time). Search for a name, a number or a part
(*duck*); a click copies the command for the next section.

**Every set of clothes is a model of its own**: Jack is `1083` to `1083_21`, and in his room at the start of the story he wears `1083_1`. A change to one does not show on the others.
Some fifty pictures of loose objects and effects are empty: nothing of them is seen from that side, or at rest.

## Models, with Blender

    MODEL.cmd persons/1083 my-mod        (or rooms/a3, Jack's room)

opens the model in Blender (5.2 or newer, its path is `BLENDER` in `local.cmd`). Change what you like, then press **Save to the mod** on the page *Radiata* of the side bar (N).
That writes `mods/my-mod/persons/1083.glb`. A running Godot, also one beside the real game (`BRIDGE.cmd`), shows it about a second later. **M** switches the mods off and on.

* **Only what you changed is saved**: changed and new objects, and the names of deleted ones. Everything else keeps coming from the disc. A changed mesh still contains the game's shape,
  so think before you share it; a new one is yours alone. `mods/off-example-hat` is such a mod (take `off-` away to see it; `tools/make_example_hat.py` made it, without Blender).
* **Change the shape** in edit mode, with as many points as you like. New points of a figure need weights for the bones like any others; Blender gives them some when you cut or extrude.
* **Something new on a figure**: parent it to a bone (select it, then the skeleton, pose mode, pick the bone, Ctrl+P > Bone). It then moves with the bone, and fades and glows with the figure.
* **Faces**: the head's shape keys are its expressions. Keep their names. In the real game every corner of your head follows the three corners of the original that are most like it, so it blinks, talks and frowns with any shape; changes to the shape keys themselves show in Godot only.
* **Another picture on a material**: choose another image in it; the way the game draws it stays. To change a picture everywhere, put it into `textures/` instead.
* **A material of your own**: its picture (or plain colour) counts, whether it is see-through, and whether both sides show. Shine does not; the game has none. Lamps of your own do not either: a room is lit by the lamps the disc has for it, on your things too when they stand in the place of one of the game's (same name).
* **Colours of the points** are the light painted into the model. New meshes get the neutral one.

Not possible yet: other movements (bones may not be added or moved), the body that throws the shadow, and where Jack can walk.
What the real game's own picture cannot show yet stands in the next section. The bodies of figures 1413 and 1241_1 bend wrongly after Blender, their bones stretch; the page warns.

## In the Godot test and in the real game

| | Godot test | Real game (`PLAY.bat`) |
|---|---|---|
| Switch | M | menu, Settings, page Play, Mods: on |
| Counts from | at once | the next door; edited files too. A loaded save shows the room as it was saved, until you leave and come back |
| Objects | yes | yes |
| Models | yes, rooms and figures | rooms and figures: changed, deleted and new objects, with pictures of your own, about a second after saving. Those pictures need a graphics card ("Drawn by" Vulkan or DirectX 12), but not the setting "Textures" |
| Pictures | yes, rooms and figures | yes, at once, when a graphics card draws: menu, Settings, page Picture, "Drawn by" Vulkan or DirectX 12 (the processor, normal setting, shows only the objects), and "Textures" not at 0. A picture in the engine's own `textures/replace` wins |
| Mistake in a file | in the window behind the game | a line at the top left, and `[mods]` in the log |

**Models in the real game.** *Save to the mod* also writes `mods/my-mod/engine/*.rmp`, which the running game takes over; `PLAY.bat` makes it for models that lack it or are newer. By hand:
`python tools/engine_convert.py mods/my-mod/persons/1083_1.glb`. It says what it had to leave out: see-through new objects (they are solid) and shadow bodies. A new object is sent together with a mesh of the game close by, or on the same bone; if the game hides that one, it is gone too. A corner follows its two strongest bones at most, as on the disc. If you take a model out of a mod, take its `.rmp` away too.

**Rounder figures by program.** `tools/smooth_figure.py` turns each triangle of a figure into four on a curved surface; how to call it stands at its top. Tried with Jack's first clothes
(`persons/1083_1`, 1,576 -> 6,304 triangles, pictures four times as large in each direction): all faces, the cloth and running work in the real game, at 60 pictures a second as before.
Sixteen times the triangles looks the same and falls to about 40, because the processor does the work of the console's vector unit. So four times is the measure for the real game, for one figure;
several rounded figures in one picture are not measured. What it cannot do: fingers that are one block stay one block, and hair stays the same number of locks. That takes hand work.

Known difference: an object turned inside one that is stretched unevenly comes out slightly different in the two (15 of about 34,400 in the test).
