@echo off
rem The engine's mod loader against the converter, over all rooms (about 15 seconds). Needs local.cmd and data\rooms.
call "%~dp0..\local.cmd"
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" -vcvars_ver=14.34 >nul 2>nul
set E=%~dp0..\..\radiata-recomp\engine\ps2xRuntime
if not exist "%~dp0..\build" mkdir "%~dp0..\build"
cd /d "%~dp0..\build"
cl /nologo /std:c++20 /EHsc /O2 /fp:fast /DMODS_ALONE /I "%E%\include" "%~dp0engine_mods.cpp" "%E%\src\lib\player_mods.cpp" /Fe:modcheck.exe || exit /b 1
python "%~dp0check_engine_mods.py" modcheck.exe --disc "%RADIATA_DISC%"
