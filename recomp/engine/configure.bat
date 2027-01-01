@echo off
rem Needs Visual Studio 2022 with the tools 14.34, CMake and Ninja in the PATH, and FFmpeg in thirdparty_ffmpeg (see ..\README.md). CMake fetches raylib and Dear ImGui.
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" -vcvars_ver=14.34 >nul
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DPS2X_BUILD_RECOMP=OFF -DPS2X_BUILD_ANALYZER=OFF -DPS2X_BUILD_TEST=OFF -DPS2X_BUILD_STUDIO=OFF > configure.log 2>&1
