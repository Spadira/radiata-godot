RADIATA STORIES, FAN PORT FOR WINDOWS  @VERSION@     work in progress

WHAT YOU NEED
            Windows 10 or 11, 64 bit. A graphics card with OpenGL 3.3; without it DirectX 11 is used by itself.
            An image (.iso) of your own disc of Radiata Stories, American edition, SLUS-21262. No other edition works.
            If you want Japanese voices: an image of your own Japanese disc as well (SLPM-65800).
            About @SPACE@ GB of free room while Setup works, @STAY@ GB in the end.

START
            1.  Unpack the whole zip into a folder of your own, for example your Games folder. Do not start anything out of the zip itself.
            2.  Start "Radiata Stories Setup.exe", choose your disc image, press Start.
            3.  Let it work. @TIME@ You can use the computer meanwhile.
                You may press Stop, or switch off: start Setup again and it goes on.
            4.  Press "Play now" as soon as it can be pressed. Setup finishes the ending films, movement cache and optional voices while you play; leave it open until it says "Finished".
                Japanese voices can be chosen in the game's settings the next time you start the game after that.
                From then on start the game with "RadiataStories-Godot.exe"; Setup and the disc image are not needed any more.

            Windows may say "Windows protected your PC", because this is a free fan program without a bought signature. The first time choose
            "More info", then "Run anyway". Setup needs no administrator and changes nothing in Windows.
            The first start of the game prepares the graphics for up to half a minute: the title stutters meanwhile. Later starts do not.

WHAT SETUP DOES
            Nothing of the game is in this download. Setup reads your disc image and makes the game's data from it: rooms, figures, texts, music, films.
            Your image is only read. The data goes into the folder "data" in the place you chose; until it is whole, that folder is called "making".
            The data is made from your disc and belongs to its owners. Keep it for yourself: do not pass on the folder "data", nor the whole folder once it is in it.
            Setup sends nothing anywhere; it works without the internet.

            Japanese voices later: start Setup again, choose both images and the same place, press "Add voices".
            In the game: Settings, "Voice language".

SURROUND SOUND
            Configure your speakers for 5.1 or 7.1 in Windows before starting the game. Choose the matching surround option in Settings.
            Positioned voices and effects follow the listener. Music, films and menu sounds stay in front.
            Surround uses the layout reported by the audio device. A stereo device falls back to stereo and keeps your preference.
            If you change the speaker layout, restart the game. Use your receiver's bass management for the subwoofer crossover.

SETTINGS AND SAVED GAMES
            %APPDATA%\Radiata Stories Port      (copy this into the address line of the Explorer)
              saves            your saved games and the autosaves. Copy this folder to keep them safe
              settings.json    what you have chosen in Settings
              card             saved games of the original, if you put some there
              logs             reports of the last five runs

A NEWER VERSION
            Close the game. Unpack the new zip over the old folder and say yes to replacing.
            Saved games, settings, "data", "data.txt" and personal mods stay. The two disabled example folders are replaced.
            If the title says that the data is older than the program: start Setup once more.

REMOVING IT
            Delete the folder of the game, and the folder "data" if you put it somewhere else ("data.txt" says where).
            Your saved games lie in the folder above; delete that too if you do not want to keep them. Nothing else was put on your computer.

MODS        The folder "mods" beside the program, one folder for each mod. A name that begins with "off-" switches it off.

KEYS                                       Controller (Xbox)        Keyboard
            walk                           left stick               W A S D or arrows
            talk, open; strike             B                        E or Enter
            kick, go on; guard             A                        Space
            menu                           Y                        T or Escape
            volty blow                     X                        V
            map; hold the target           RB                       Tab
            hour; commands in a fight      LB                       C
            pause                          Menu                     P
            full screen                                             F11
            All of them: Settings, Controls. You can save anywhere from the menu.

IF SOMETHING IS WRONG
            Setup stops                    It says why. Start it again: it goes on where it was. What each step said is in "making\log"
            "python.exe" was taken away    Some virus scanners distrust new programs. Unpack the zip again and allow the folder.
                                           setup\SHA256SUMS.txt holds the check sum of every file; where each part comes from is in setup\licenses\PARTS.txt
            It stops by itself             The next start says so. "Continue" goes on from the newest save. Please send the folder "logs"
            "Your video card drivers ..."  Install the newest driver of your graphics card from its maker. Over a remote desktop it may not start
            "Couldn't load project data"   RadiataStories-Godot.pck is missing beside the program, or is of another version
            The data is not found          Was it moved? Write its new folder into "data.txt" beside the program, on the first line
            Slow                           Settings, Render scale: 75 or 50

WHOSE IT IS
            A fan project, not connected with or approved by tri-Ace or Square Enix. Radiata Stories belongs to its owners.
            The port is free, and not for sale: LICENSE.txt. Made with Godot Engine; its licence and those of its parts: LICENSES.txt.
            Setup uses Python, numpy, Pillow and FFmpeg, unchanged; FFmpeg stands under the LGPL. Their licences and sources: setup\licenses.

Mods and scene order

See MODDING.md and the two disabled examples in mods. Remove off- from a folder name to enable it, then restart. Use a separate save for testing. After setup finishes, run SCENE-MAP.cmd to explore scenes in story order with active mods.
