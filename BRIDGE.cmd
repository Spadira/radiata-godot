@echo off
rem BRIDGE.cmd   the real game, and beside it Godot drawing the same moment. Play in the window of the game. docs\bridge.md
cd /d "%~dp0"
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& pause & exit /b 1
call "%~dp0local.cmd"
start "" "%GODOT%" --path "%~dp0godot" -- bridge
set PS2X_BRIDGE=5317
python "%RADIATA_PLAY%" %*
