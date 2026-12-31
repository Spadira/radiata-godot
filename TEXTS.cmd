@echo off
rem TEXTS.cmd           a list of all texts of the game, to copy from (docs/modding.md, "Texts").
rem TEXTS.cmd WORDS     only shows the texts with these words.
cd /d "%~dp0"
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& pause & exit /b 1
call "%~dp0local.cmd"
set PYTHONUTF8=1
chcp 65001 >nul
if not "%~1"=="" python tools\text_list.py %* & exit /b
python tools\text_list.py || (pause & exit /b 1)
start "" notepad "%~dp0data\texts.txt"
