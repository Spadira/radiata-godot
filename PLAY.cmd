@echo off
rem PLAY.cmd            the port itself, without the original program, from its title: new game, continue, load
rem PLAY.cmd ROOM       straight into a room, e.g. PLAY.cmd 1f5
rem here, in the folder of this file
cd /d "%~dp0"
rem the path of Godot
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& pause & exit /b 1
call "%~dp0local.cmd"
rem without a room: the title
if "%~1"=="" start "" "%GODOT%" --path "%~dp0godot" -- title=1 & exit /b
rem with one: walking there at once
start "" "%GODOT%" --path "%~dp0godot" -- walk=%1
