@echo off
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" -vcvars_ver=14.34 >nul
cmake --build build --target ps2EntryRunner -j 4 > build.log 2>&1
