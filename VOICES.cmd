@echo off
rem VOICES.cmd   adds the Japanese voices, from your own Japanese disc (RADIATA_ISO_JAPAN in local.cmd), to a game that is set up already. Text and everything else stay as they are.
cd /d "%~dp0"
if not exist local.cmd echo Copy local.cmd.example to local.cmd and set the paths first.& pause & exit /b 1
call "%~dp0local.cmd"
set PYTHONUTF8=1
echo This takes about five minutes.
python tools\export_voices_japan.py || (pause & exit /b 1)
echo Done. In the game: Settings, "Voice language".
pause
