@echo off
rem MODEL.cmd persons/1083 my-mod   opens a figure (or rooms/a3: a room) in Blender. docs\modding.md
cd /d "%~dp0"
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& pause & exit /b 1
call "%~dp0local.cmd"
if "%~2"=="" echo Which model, and what is your mod called? Example: MODEL.cmd persons/1083 my-mod& pause & exit /b 1
if "%BLENDER%"=="" echo Set BLENDER in local.cmd (see local.cmd.example).& pause & exit /b 1
start "" "%BLENDER%" --python "%~dp0tools\blender_mod.py" -- %1 %2
