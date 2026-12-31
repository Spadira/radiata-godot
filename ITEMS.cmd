@echo off
rem ITEMS.cmd           lists of all things and shops of the game, to copy from (docs/modding.md, "Things and shops").
rem ITEMS.cmd WORDS     only shows the things with these words, and who sells them.
cd /d "%~dp0"
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& pause & exit /b 1
call "%~dp0local.cmd"
set PYTHONUTF8=1
chcp 65001 >nul
if not "%~1"=="" python tools\item_list.py %* & exit /b
python tools\item_list.py || (pause & exit /b 1)
start "" notepad "%~dp0data\items.txt"
start "" notepad "%~dp0data\shops.txt"
