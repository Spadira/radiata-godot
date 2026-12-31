RADIATA STORIES, GODOT PORT  @VERSION@     work in progress

START       RadiataStories-Godot.exe
            The first start prepares the graphics for up to half a minute: the title stutters meanwhile. Later starts do not.
            Windows may warn of an unknown publisher: the program is not signed.
Windows 10 or 11, 64 bit. A graphics card with OpenGL 3.3; without it DirectX 11 is used by itself.

THE GAME'S DATA
            Nothing of the original game is in the program. Its data, about 4 GB, is made from your own disc (American edition, SLUS-21262)
            by SETUP.cmd of the project. It belongs into the folder "data" beside the program.
            If it lies somewhere else, write that folder into a file "data.txt" beside the program, on the first line.
            If the title says that the data is missing, incomplete or older than the program: run SETUP.cmd of the project again. Saved games stay.
            Do not pass on the folder "data".

SETTINGS AND SAVED GAMES
            %APPDATA%\Radiata Stories Port      (copy this into the address line of the Explorer)
              saves            your saved games and the autosaves. Copy this folder to keep them safe
              settings.json    what you have chosen in Settings
              card             saved games of the original, if you put some there
              logs             reports of the last five runs
            The first start copies what you have saved with PLAY.cmd of the project. From then on both keep their own.

A NEWER VERSION
            Close the game, then copy the new files over the old ones. Both RadiataStories-Godot files belong together: always replace both.
            Saved games, settings, "data", "data.txt" and "mods" are not among them and stay.
            To remove the game, delete its folder, and the folder above if you do not want to keep your saved games.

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
            It stops by itself             The next start says so. "Continue" goes on from the newest save. Please send the folder "logs"
            "Your video card drivers ..."  Install the newest driver of your graphics card from its maker. Over a remote desktop it may not start
            "Couldn't load project data"   RadiataStories-Godot.pck is missing beside the program, or is of another version
            Slow                           Settings, Render scale: 75 or 50
            Everything is silent           Settings, Master volume; or the data was made without ffmpeg

A fan project, not connected with or approved by tri-Ace or Square Enix. Radiata Stories belongs to its owners.
Made with Godot Engine; its licence and those of its parts are in LICENSES.txt.
