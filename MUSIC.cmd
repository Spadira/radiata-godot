@echo off
rem MUSIC.cmd   a list of all pieces of music: number, length, where it repeats, in which rooms it plays (docs/modding.md, "Music").
cd /d "%~dp0"
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& pause & exit /b 1
call "%~dp0local.cmd"
set PYTHONUTF8=1
python tools\music_list.py || (pause & exit /b 1)
start "" notepad "%~dp0data\music.txt"
