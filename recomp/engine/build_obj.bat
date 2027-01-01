@echo off
rem compiles the library only: possible while the game is still running (the exe itself is locked then)
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" -vcvars_ver=14.34 >nul
cmake --build build --target ps2_runtime -j 4 > build_obj.log 2>&1
