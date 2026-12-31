@echo off
rem CATALOG.cmd   a page with a picture, the number and the name of every figure and room. The first time takes a few minutes.
cd /d "%~dp0"
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& pause & exit /b 1
call "%~dp0local.cmd"
python tools\make_catalog.py %* || (pause & exit /b 1)
start "" "%~dp0data\catalog\index.html"
