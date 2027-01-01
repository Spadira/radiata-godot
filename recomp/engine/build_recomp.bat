@echo off
rem Builds the recompiler into build_recomp\ ; CMake fetches the libraries it needs.
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" -vcvars_ver=14.34 >nul
if not exist build_recomp\build.ninja cmake -S . -B build_recomp -DPS2X_BUILD_RUNTIME=OFF -DPS2X_BUILD_RECOMP=ON -DPS2X_BUILD_ANALYZER=OFF -DPS2X_BUILD_TEST=OFF -DPS2X_BUILD_STUDIO=OFF -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build_recomp --target ps2_recomp -j 6
