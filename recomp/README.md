# The recompilation

The original program of *Radiata Stories*, translated to C++ and run on a PC. Work in progress: test robots have played both sides of the story to the credits with it.
The Godot port in this repository does not need it; the two were compared with each other while the port was made.

| folder | what | licence |
|---|---|---|
| [engine](engine) | [PS2Recomp](https://github.com/ran-j/PS2Recomp) by ran-j and its contributors (taken at commit d74a3ce1), changed and extended for this game since 24 December 2026 | **GNU GPL version 3**, see [engine/LICENSE](engine/LICENSE) |
| [ps2recomp](ps2recomp) | the list of the game's functions: address and size | as the rest of this repository |

Begin with [engine/RADIATA.md](engine/RADIATA.md): what was added for the game, where we reach into it, how to test. [engine/HOOKS.md](engine/HOOKS.md) says what each hook is for, and
[../decomp/docs/recomp-engine.md](../decomp/docs/recomp-engine.md) is the log of the work. How the game itself works: [../decomp](../decomp/README.md).

## What is not in here

Nothing of the game. These parts are made on your own computer from your own disc, American edition, SLUS-21262; do not pass them on:

* the programs of the game (`input/`) and their translation (`engine/ps2xRuntime/src/runner/func_*`)
* the small programs of the vector units and their translation (`engine/vunative/gen`). Without them an interpreter does the work, which is slower
* the key of the scrambled files: the game works it out when it starts, and the tools read it from your disc

Also missing: FFmpeg, two fonts of PS2Recomp's Studio, and its ready-made libraries for the PS Vita.

## Building

For programmers. **Not tried yet from a fresh download**: only the steps marked with * were run in a copy of this repository. Needed: Windows, Visual Studio 2022 with the tools 14.34, CMake, Ninja,
Python, the Vulkan SDK, and the FFmpeg package named in `engine/ps2xRuntime/CMakeLists.txt` (`FFMPEG_PREBUILT_URL`), unpacked to `engine/thirdparty_ffmpeg` with `include` and `bin`.

1. `python decomp/tools/py/get_input.py YOUR.iso` * takes the programs out of your disc.
2. `python decomp/tools/py/recomp_banks.py` * writes what the recompiler needs for each of the four pictures of the memory, into `ps2recomp/banks`.
3. `engine/build_recomp.bat` builds the recompiler; run it with each `ps2recomp/banks/*/config.toml`.
4. `python decomp/tools/py/recomp_switch.py`, then `python decomp/tools/py/recomp_install.py` put the result into the engine.
5. `engine/configure.bat`, then `engine/build.bat`.
6. Set `RADIATA_ISO` to your image and start `engine/PLAY.bat`.

Some of the small tools in `engine` read an unpacked disc: put its folder where they say `path/to/extracted`.
